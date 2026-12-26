'use strict';
// Ice Skating API: one process, two listeners.
//
// - Public listener (PUBLIC_PORT, published on the host's loopback and reached through Caddy):
//   accounts, leaderboards, the email-link pages, the privacy policy and the EULA.
// - Internal listener (INTERNAL_PORT, never published, reachable only on the Docker network):
//   the game server's routes. Every request must also carry X-Internal-Token = INTERNAL_API_SECRET,
//   so being on the Docker network alone is not enough to write to the database.

const crypto = require('node:crypto');
const path = require('node:path');
const express = require('express');
const helmet = require('helmet');
const rateLimit = require('express-rate-limit');
const { load } = require('./config');
const { createPool, waitForDatabase, migrate } = require('./db');
const { createMailer } = require('./mailer');
const { createAuth, cleanup } = require('./auth');
const game = require('./game');
const { errorHandler, notFound, ApiError } = require('./http');
const log = require('./log');

const PUBLIC_DIR = path.join(__dirname, '..', 'public');

function health(pool) {
  return async (req, res) => {
    try {
      await pool.query('SELECT 1');
      res.json({ status: 'ok', timestamp: new Date().toISOString() });
    } catch {
      res.status(503).json({ status: 'unavailable', code: 'database_unavailable' });
    }
  };
}

function baseApp(config) {
  const app = express();
  app.disable('x-powered-by');
  app.set('trust proxy', config.trustedProxies);
  app.use(helmet());
  app.use(express.json({ limit: '16kb' }));
  return app;
}

function createPublicApp({ config, pool, auth }) {
  const app = baseApp(config);
  app.use(rateLimit({
    windowMs: 15 * 60 * 1000,
    limit: config.rateLimit.globalPer15Min,
    standardHeaders: 'draft-7',
    legacyHeaders: false,
    message: { error: 'Too many requests, try again later', code: 'rate_limited' },
  }));

  // Email-link landing pages: they carry a single-use token, so nothing may cache them.
  const page = (file) => (req, res) => {
    res.set('Cache-Control', 'no-store');
    res.sendFile(path.join(PUBLIC_DIR, file));
  };
  app.get('/verify-email', page('verify-email.html'));
  app.get('/password-reset', page('password-reset.html'));
  app.get('/privacy', (req, res) => res.sendFile(path.join(PUBLIC_DIR, 'privacy.html')));
  app.get('/eula', (req, res) => res.sendFile(path.join(PUBLIC_DIR, 'eula.html')));
  app.use('/auth-ui', express.static(PUBLIC_DIR, { index: false, maxAge: '1h' }));

  const api = express.Router();
  api.get('/health', health(pool));
  auth.register(api);
  game.registerPublic(api, pool, auth);
  app.use('/api/v1', api);

  app.use(notFound);
  app.use(errorHandler(log));
  return app;
}

function createInternalApp({ config, pool, auth }) {
  const app = baseApp(config);
  const expected = Buffer.from(config.internalApiSecret);

  const api = express.Router();
  api.get('/health', health(pool));
  api.use((req, res, next) => {
    const given = Buffer.from(req.get('x-internal-token') || '');
    if (given.length !== expected.length || !crypto.timingSafeEqual(given, expected)) {
      return next(new ApiError(401, 'unauthorized', 'Unauthorized'));
    }
    next();
  });
  api.get('/auth/verify', auth.requireAccessToken, auth.verifyHandler);
  game.registerInternal(api, pool);
  app.use('/api/v1', api);

  app.use(notFound);
  app.use(errorHandler(log));
  return app;
}

async function start() {
  const config = load();
  const pool = createPool(config.db);
  await waitForDatabase(pool);
  await migrate(pool);

  const mailer = createMailer(config);
  const auth = createAuth({ pool, config, mailer });
  const servers = [
    createPublicApp({ config, pool, auth }).listen(config.publicPort, '0.0.0.0'),
    createInternalApp({ config, pool, auth }).listen(config.internalPort, '0.0.0.0'),
  ];
  log.info('API started', { publicPort: config.publicPort, internalPort: config.internalPort, production: config.isProduction });

  const runCleanup = () => cleanup(pool, config).catch((err) => log.error('Cleanup failed', { err }));
  runCleanup();
  const cleanupTimer = setInterval(runCleanup, 60 * 60 * 1000);

  const shutdown = (signal) => {
    log.info('Shutting down', { signal });
    clearInterval(cleanupTimer);
    Promise.all(servers.map((s) => new Promise((resolve) => s.close(resolve))))
      .then(() => pool.end())
      .finally(() => process.exit(0));
    setTimeout(() => process.exit(0), 10000).unref();
  };
  process.on('SIGTERM', shutdown);
  process.on('SIGINT', shutdown);
}

start().catch((err) => {
  log.error('API failed to start', { err });
  process.exit(1);
});
