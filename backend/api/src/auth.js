'use strict';
// Accounts: registration with email verification, login, rotating refresh tokens, password reset,
// account deletion.
//
// Rules (mirroring the Game Launcher backend):
// - passwords: Argon2id, hashed here over HTTPS; policy is length only (8-128).
// - access token: HS256 JWT, short-lived (ACCESS_TOKEN_TTL_SECONDS, 15 min by default).
// - refresh token: 256 random bits, only its SHA-256 stored, rotated on every use; replaying an
//   already rotated token revokes its whole family (login session).
// - email links: single-use, expiring, only their SHA-256 stored; opening the link's page does not
//   consume them (the page has a button that POSTs).
// - no account enumeration except registration (409 on taken username/email, deliberately):
//   login answers the same for unknown user and wrong password (with a dummy hash for timing),
//   reset request and resend always answer 202 and send nothing when there is nothing to send.
// - terms: no account becomes active without "at least 14 years old, EULA accepted, privacy policy
//   read" (acceptTerms). The game asks at registration; accounts created by older games, which do not
//   send the field, are asked on the page of the emailed link.

const crypto = require('node:crypto');
const argon2 = require('argon2');
const jwt = require('jsonwebtoken');
const rateLimit = require('express-rate-limit');
const { transaction } = require('./db');
const { ApiError, str } = require('./http');
const log = require('./log');

const USERNAME_PATTERN = /^[A-Za-z0-9_]{3,20}$/;
const EMAIL_PATTERN = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const PASSWORD_MIN = 8;
const PASSWORD_MAX = 128; // bounded so a huge "password" cannot become an Argon2 denial of service

// OWASP minimum for Argon2id (19 MiB, 2 passes): cheap enough for a small shared VPS.
const ARGON2_OPTIONS = { type: argon2.argon2id, memoryCost: 19456, timeCost: 2, parallelism: 1 };
// Version of public/eula.html and public/privacy.html (their data-version): change them together.
const TERMS_VERSION = '1.2';
const JWT_ISSUER = 'iceskating-api';
const JWT_AUDIENCE = 'iceskating';

const sha256 = (value) => crypto.createHash('sha256').update(value).digest();
const newToken = () => crypto.randomBytes(32).toString('base64url');

function limiter(windowMinutes, limit, message, extra = {}) {
  return rateLimit({
    windowMs: windowMinutes * 60 * 1000,
    limit,
    standardHeaders: 'draft-7',
    legacyHeaders: false,
    message: { error: message, code: 'rate_limited' },
    ...extra,
  });
}

// Per-recipient budget for outgoing mail, in memory (single-node deployment). Protects a
// stranger's inbox even when requests come from many addresses.
function createRecipientBudget(limit, windowMs) {
  const sent = new Map();
  return (email) => {
    const now = Date.now();
    const recent = (sent.get(email) || []).filter((t) => now - t < windowMs);
    if (recent.length >= limit) return false;
    recent.push(now);
    sent.set(email, recent);
    if (sent.size > 10000) for (const [key, times] of sent) if (times.every((t) => now - t >= windowMs)) sent.delete(key);
    return true;
  };
}

function createAuth({ pool, config, mailer }) {
  const rl = config.rateLimit;
  const limits = {
    login: limiter(15, rl.loginFailuresPer15Min, 'Too many failed login attempts, try again later', { skipSuccessfulRequests: true }),
    register: limiter(60, rl.registerPerHour, 'Too many accounts created, try again later'),
    redeem: limiter(15, rl.tokenRedeemPer15Min, 'Too many attempts, try again later'),
    mail: limiter(15, rl.mailPerIpPer15Min, 'Too many emails requested, try again later'),
  };
  const recipientBudget = createRecipientBudget(rl.mailPerRecipientPer15Min, 15 * 60 * 1000);
  const dummyHash = argon2.hash('not-a-real-password', ARGON2_OPTIONS);

  // ---------- helpers ----------

  function password(body, field) {
    return str(body, field, { min: PASSWORD_MIN, max: PASSWORD_MAX, trim: false });
  }

  function login(body) {
    return str(body, 'login', { min: 3, max: 254 }).toLowerCase();
  }

  async function findByLogin(db, value) {
    const { rows } = await db.query(
      'SELECT id, username, email, password_hash, email_verified_at FROM users WHERE lower(username) = $1 OR email = $1',
      [value],
    );
    return rows[0] || null;
  }

  async function profile(db, userId) {
    const { rows } = await db.query(
      `SELECT u.id, u.username, u.email, u.best_score, u.map_completed, u.skin,
              (SELECT count(*)::int + 1 FROM users o WHERE o.best_score > u.best_score) AS rank
         FROM users u WHERE u.id = $1`,
      [userId],
    );
    const u = rows[0];
    if (!u) return null;
    return { id: u.id, username: u.username, email: u.email, bestScore: u.best_score, mapsCompleted: u.map_completed, rank: u.rank, skin: u.skin };
  }

  function signAccessToken(user) {
    return jwt.sign({ username: user.username, typ: 'access' }, config.jwtSecret, {
      algorithm: 'HS256',
      subject: String(user.id),
      issuer: JWT_ISSUER,
      audience: JWT_AUDIENCE,
      expiresIn: config.accessTokenTtlSeconds,
    });
  }

  async function issueSession(db, userId, familyId = crypto.randomUUID()) {
    const refreshToken = newToken();
    await db.query(
      `INSERT INTO refresh_tokens (user_id, family_id, token_hash, expires_at)
       VALUES ($1, $2, $3, now() + make_interval(days => $4))`,
      [userId, familyId, sha256(refreshToken), config.refreshTokenTtlDays],
    );
    const user = await profile(db, userId);
    return {
      accessToken: signAccessToken(user),
      refreshToken,
      tokenType: 'Bearer',
      expiresIn: config.accessTokenTtlSeconds,
      user,
    };
  }

  // Creates a single-use link token, invalidating the user's earlier unused ones of that purpose.
  async function issueUserToken(db, userId, purpose, ttlMinutes) {
    const token = newToken();
    await db.query("UPDATE user_tokens SET used_at = now() WHERE user_id = $1 AND purpose = $2 AND used_at IS NULL", [userId, purpose]);
    await db.query(
      'INSERT INTO user_tokens (user_id, purpose, token_hash, expires_at) VALUES ($1, $2, $3, now() + make_interval(mins => $4))',
      [userId, purpose, sha256(token), ttlMinutes],
    );
    return token;
  }

  // Marks a link token used and returns its user id, or throws if unknown/used/expired.
  async function consumeUserToken(db, token, purpose) {
    const { rows } = await db.query(
      `UPDATE user_tokens SET used_at = now()
        WHERE token_hash = $1 AND purpose = $2 AND used_at IS NULL AND expires_at > now()
        RETURNING user_id`,
      [sha256(token), purpose],
    );
    if (rows.length === 0) throw new ApiError(400, 'invalid_or_expired_token', 'This link is invalid or has expired');
    return rows[0].user_id;
  }

  const termsRequired = () => new ApiError(403, 'terms_required', 'The EULA must be accepted and the privacy policy read');

  // Confirms the email of the account, which makes it active: the terms must have been accepted at
  // registration or now. When refused the caller's transaction rolls back, so the link stays valid.
  async function confirmEmail(db, userId, acceptTerms) {
    const { rows } = await db.query('SELECT email_verified_at, terms_version FROM users WHERE id = $1 FOR UPDATE', [userId]);
    if (rows[0].email_verified_at) return;
    if (!rows[0].terms_version) {
      if (acceptTerms !== true) throw termsRequired();
      await db.query('UPDATE users SET terms_version = $1, terms_accepted_at = now() WHERE id = $2', [TERMS_VERSION, userId]);
    }
    await db.query('UPDATE users SET email_verified_at = now() WHERE id = $1', [userId]);
  }

  // Sends without awaiting: the answer must not depend (even in timing) on whether a mail is sent.
  function sendInBackground(what, promise) {
    promise.catch((err) => log.error(`Sending ${what} failed`, { err }));
  }

  // ---------- middleware ----------

  // User id of a valid "Authorization: Bearer <access token>", null for anything else (missing,
  // expired, forged, malformed or wrong-issuer tokens alike).
  function accessTokenUser(req) {
    const match = /^Bearer\s+(\S+)$/i.exec(req.get('authorization') || '');
    if (!match) return null;
    try {
      const claims = jwt.verify(match[1], config.jwtSecret, { algorithms: ['HS256'], issuer: JWT_ISSUER, audience: JWT_AUDIENCE });
      return claims.typ === 'access' ? Number.parseInt(claims.sub, 10) : null;
    } catch {
      return null;
    }
  }

  // Refuses requests without a valid access token and sets req.userId.
  function requireAccessToken(req, res, next) {
    req.userId = accessTokenUser(req);
    next(req.userId ? undefined : new ApiError(401, 'invalid_token', 'Invalid token'));
  }

  // ---------- handlers ----------

  async function verifyHandler(req, res) {
    const user = await profile(pool, req.userId);
    if (!user) throw new ApiError(401, 'invalid_token', 'Invalid token');
    res.json({ valid: true, user });
  }

  // Public routes, mounted under /api/v1.
  function register(router) {
    router.post('/auth/register', limits.register, async (req, res) => {
      const username = str(req.body, 'username', { min: 3, max: 20, pattern: USERNAME_PATTERN });
      const email = str(req.body, 'email', { min: 3, max: 254, pattern: EMAIL_PATTERN }).toLowerCase();
      const pw = password(req.body, 'password');
      const lang = req.body.lang;
      const { acceptTerms } = req.body;
      if (acceptTerms !== undefined && acceptTerms !== true) throw termsRequired();
      const hash = await argon2.hash(pw, ARGON2_OPTIONS);

      let created;
      try {
        created = await transaction(pool, async (db) => {
          const { rows } = await db.query(
            `INSERT INTO users (username, email, password_hash, terms_version, terms_accepted_at)
             VALUES ($1, $2, $3, $4::text, CASE WHEN $4::text IS NOT NULL THEN now() END) RETURNING id, username, email`,
            [username, email, hash, acceptTerms ? TERMS_VERSION : null],
          );
          const token = await issueUserToken(db, rows[0].id, 'verify_email', config.verifyEmailTtlHours * 60);
          return { user: rows[0], token };
        });
      } catch (err) {
        if (err.code === '23505') {
          // Deliberately distinguishable: it is the only way someone can act on it.
          if (err.constraint === 'users_email_key') throw new ApiError(409, 'email_taken', 'Email already registered');
          throw new ApiError(409, 'username_taken', 'Username already exists');
        }
        throw err;
      }

      // Awaited so the answer can say whether the mail left; a failed send does not undo the
      // registration (resend exists for that).
      let verificationEmailSent = true;
      try {
        recipientBudget(created.user.email);
        await mailer.sendVerification(created.user, created.token, lang);
      } catch (err) {
        verificationEmailSent = false;
        log.error('Sending the verification email failed', { err, userId: created.user.id });
      }
      log.info('User registered', { userId: created.user.id, username: created.user.username });
      res.status(201).json({ verificationEmailSent, user: created.user });
    });

    router.post('/auth/login', limits.login, async (req, res) => {
      const value = login(req.body);
      const pw = password(req.body, 'password');
      const user = await findByLogin(pool, value);
      if (!user) {
        await argon2.verify(await dummyHash, pw); // same cost as a real check
        throw new ApiError(401, 'invalid_credentials', 'Invalid credentials');
      }
      if (!(await argon2.verify(user.password_hash, pw))) throw new ApiError(401, 'invalid_credentials', 'Invalid credentials');
      if (!user.email_verified_at) throw new ApiError(403, 'email_not_verified', 'Email address not verified yet');

      if (argon2.needsRehash(user.password_hash, ARGON2_OPTIONS)) {
        await pool.query('UPDATE users SET password_hash = $1 WHERE id = $2', [await argon2.hash(pw, ARGON2_OPTIONS), user.id]);
      }
      await pool.query('UPDATE users SET last_login_at = now() WHERE id = $1', [user.id]);
      log.info('Login', { userId: user.id });
      res.json(await issueSession(pool, user.id));
    });

    router.post('/auth/refresh', limits.redeem, async (req, res) => {
      const token = str(req.body, 'refreshToken', { min: 20, max: 128 });
      const session = await transaction(pool, async (db) => {
        const { rows } = await db.query(
          `SELECT r.id, r.user_id, r.family_id, r.revoked_at, r.expires_at <= now() AS expired, u.email_verified_at
             FROM refresh_tokens r JOIN users u ON u.id = r.user_id
            WHERE r.token_hash = $1 FOR UPDATE OF r`,
          [sha256(token)],
        );
        const row = rows[0];
        if (!row) return null;
        if (row.revoked_at) {
          // Replay of a rotated token: the family can no longer be trusted. (A token revoked by
          // logout or a password reset also lands here; its family has nothing left to revoke.)
          const { rowCount } = await db.query('UPDATE refresh_tokens SET revoked_at = now() WHERE family_id = $1 AND revoked_at IS NULL', [row.family_id]);
          if (rowCount > 0) log.warn('Refresh token reuse detected, session revoked', { userId: row.user_id });
          return null;
        }
        if (row.expired || !row.email_verified_at) return null;
        await db.query('UPDATE refresh_tokens SET revoked_at = now() WHERE id = $1', [row.id]);
        return issueSession(db, row.user_id, row.family_id);
      });
      if (!session) throw new ApiError(401, 'invalid_token', 'Invalid token');
      res.json(session);
    });

    router.post('/auth/logout', async (req, res) => {
      const token = typeof req.body?.refreshToken === 'string' ? req.body.refreshToken : '';
      if (token) {
        await pool.query(
          `UPDATE refresh_tokens SET revoked_at = now()
            WHERE family_id = (SELECT family_id FROM refresh_tokens WHERE token_hash = $1) AND revoked_at IS NULL`,
          [sha256(token)],
        );
      }
      res.status(204).end();
    });

    router.post('/auth/verify-email', limits.redeem, async (req, res) => {
      const token = str(req.body, 'token', { min: 20, max: 128 });
      await transaction(pool, async (db) => {
        const userId = await consumeUserToken(db, token, 'verify_email');
        await confirmEmail(db, userId, req.body.acceptTerms);
        log.info('Email verified', { userId });
      });
      res.json({ verified: true });
    });

    router.post('/auth/verify-email/resend', limits.mail, async (req, res) => {
      const value = login(req.body);
      const user = await findByLogin(pool, value);
      if (user && !user.email_verified_at && recipientBudget(user.email)) {
        const token = await issueUserToken(pool, user.id, 'verify_email', config.verifyEmailTtlHours * 60);
        sendInBackground('verification email', mailer.sendVerification(user, token, req.body.lang));
      }
      res.status(202).json({ message: 'If the account exists and is not verified yet, a new link has been sent' });
    });

    router.post('/auth/password-reset/request', limits.redeem, limits.mail, async (req, res) => {
      const value = login(req.body);
      const user = await findByLogin(pool, value);
      if (user && recipientBudget(user.email)) {
        const token = await issueUserToken(pool, user.id, 'password_reset', config.passwordResetTtlMinutes);
        sendInBackground('password reset email', mailer.sendPasswordReset(user, token, req.body.lang));
      }
      res.status(202).json({ message: 'If the account exists, a reset link has been sent' });
    });

    router.post('/auth/password-reset/confirm', limits.redeem, async (req, res) => {
      const token = str(req.body, 'token', { min: 20, max: 128 });
      const pw = password(req.body, 'newPassword');
      const hash = await argon2.hash(pw, ARGON2_OPTIONS);
      await transaction(pool, async (db) => {
        const userId = await consumeUserToken(db, token, 'password_reset');
        await confirmEmail(db, userId, req.body.acceptTerms); // the link proves ownership of the address
        await db.query('UPDATE users SET password_hash = $1 WHERE id = $2', [hash, userId]);
        // A reset is what someone does after a credential leaked: every session dies.
        await db.query('UPDATE refresh_tokens SET revoked_at = now() WHERE user_id = $1 AND revoked_at IS NULL', [userId]);
        await db.query("UPDATE user_tokens SET used_at = now() WHERE user_id = $1 AND purpose = 'password_reset' AND used_at IS NULL", [userId]);
        log.info('Password reset', { userId });
      });
      res.json({ reset: true });
    });

    // Permanent deletion of the caller's account: a valid access token plus the password again (a
    // stolen token alone is not enough). Completions, refresh tokens (so every session is revoked)
    // and email links go with the row (ON DELETE CASCADE); a leftover access token stops working at
    // once because /auth/verify finds no user. Wrong passwords count towards the failed-login limit.
    router.post('/auth/delete-account', limits.login, requireAccessToken, async (req, res) => {
      const pw = password(req.body, 'password');
      const { rows } = await pool.query('SELECT password_hash FROM users WHERE id = $1', [req.userId]);
      if (!rows[0]) throw new ApiError(401, 'invalid_token', 'Invalid token');
      if (!(await argon2.verify(rows[0].password_hash, pw))) throw new ApiError(401, 'invalid_credentials', 'Invalid credentials');
      await pool.query('DELETE FROM users WHERE id = $1', [req.userId]);
      log.info('Account deleted', { userId: req.userId });
      res.status(204).end();
    });

    router.get('/auth/verify', requireAccessToken, verifyHandler);
  }

  return { register, accessTokenUser, requireAccessToken, verifyHandler };
}

// Periodic housekeeping: expired links and sessions, and accounts never verified (frees the
// username and the address for someone who can actually receive mail there).
async function cleanup(pool, config) {
  await pool.query("DELETE FROM user_tokens WHERE expires_at < now() - interval '1 day'");
  await pool.query("DELETE FROM refresh_tokens WHERE expires_at < now() OR revoked_at < now() - interval '7 days'");
  const { rowCount } = await pool.query(
    'DELETE FROM users WHERE email_verified_at IS NULL AND created_at < now() - make_interval(days => $1)',
    [config.unverifiedAccountTtlDays],
  );
  if (rowCount > 0) log.info('Removed unverified accounts', { count: rowCount });
}

module.exports = { createAuth, cleanup };
