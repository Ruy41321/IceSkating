'use strict';
// Configuration from the environment, validated once at startup: a deployment with a dangerous or
// incomplete configuration refuses to start and names the variable, instead of running badly.

function env(name, fallback) {
  const value = process.env[name];
  return value === undefined || value === '' ? fallback : value;
}

function intEnv(name, fallback) {
  const raw = env(name, undefined);
  if (raw === undefined) return fallback;
  const value = Number.parseInt(raw, 10);
  if (!Number.isFinite(value)) throw new Error(`${name} must be an integer`);
  return value;
}

function load() {
  const isProduction = env('NODE_ENV', 'production') === 'production';

  const config = {
    isProduction,
    publicPort: intEnv('PUBLIC_PORT', 3000),
    internalPort: intEnv('INTERNAL_PORT', 3001),
    // Comma-separated list for Express "trust proxy": the host's Caddy reaches the published port
    // through the Docker bridge gateway, so the Docker address ranges are trusted by default.
    trustedProxies: env('TRUSTED_PROXIES', 'loopback,172.16.0.0/12').split(',').map((s) => s.trim()).filter(Boolean),

    db: {
      host: env('POSTGRES_HOST', 'db'),
      port: intEnv('POSTGRES_PORT', 5432),
      database: env('POSTGRES_DB', 'iceskating'),
      user: env('POSTGRES_USER', 'iceskating'),
      password: env('POSTGRES_PASSWORD', undefined),
      max: intEnv('POSTGRES_POOL_SIZE', 10),
    },

    jwtSecret: env('JWT_SECRET', undefined),
    internalApiSecret: env('INTERNAL_API_SECRET', undefined),
    accessTokenTtlSeconds: intEnv('ACCESS_TOKEN_TTL_SECONDS', 15 * 60),
    refreshTokenTtlDays: intEnv('REFRESH_TOKEN_TTL_DAYS', 30),
    verifyEmailTtlHours: intEnv('VERIFY_EMAIL_TTL_HOURS', 24),
    passwordResetTtlMinutes: intEnv('PASSWORD_RESET_TTL_MINUTES', 60),
    unverifiedAccountTtlDays: intEnv('UNVERIFIED_ACCOUNT_TTL_DAYS', 7),

    // Origin used to build the links in the emails. Never taken from the request's Host header:
    // that header is chosen by the caller, who could otherwise pick the domain in someone's inbox.
    publicBaseUrl: env('PUBLIC_BASE_URL', undefined),

    mail: {
      transport: env('MAIL_TRANSPORT', 'smtp'), // smtp | log (development only)
      host: env('SMTP_HOST', undefined),
      port: intEnv('SMTP_PORT', 465),
      security: env('SMTP_SECURITY', 'tls'), // tls (implicit, port 465) | starttls | none (development only)
      username: env('SMTP_USERNAME', undefined),
      password: env('SMTP_PASSWORD', undefined),
      fromAddress: env('MAIL_FROM_ADDRESS', undefined),
      fromName: env('MAIL_FROM_NAME', 'Ice Skating'),
      timeoutSeconds: intEnv('MAIL_TIMEOUT_SECONDS', 20),
    },

    rateLimit: {
      globalPer15Min: intEnv('RATE_LIMIT_GLOBAL_PER_15MIN', 300),
      loginFailuresPer15Min: intEnv('RATE_LIMIT_LOGIN_FAILURES_PER_15MIN', 10),
      registerPerHour: intEnv('RATE_LIMIT_REGISTER_PER_HOUR', 5),
      tokenRedeemPer15Min: intEnv('RATE_LIMIT_TOKEN_REDEEM_PER_15MIN', 20),
      // Mail-sending routes: per client address, and per recipient (protects a stranger's inbox).
      mailPerIpPer15Min: intEnv('RATE_LIMIT_MAIL_PER_15MIN', 3),
      mailPerRecipientPer15Min: intEnv('RATE_LIMIT_MAIL_PER_RECIPIENT_PER_15MIN', 3),
    },
  };

  validate(config);
  return config;
}

function validate(config) {
  const errors = [];
  const secretOk = (s) => typeof s === 'string' && s.length >= 32;

  if (!config.db.password) errors.push('POSTGRES_PASSWORD is required');
  if (!secretOk(config.jwtSecret)) errors.push('JWT_SECRET must be at least 32 characters');
  if (!secretOk(config.internalApiSecret)) errors.push('INTERNAL_API_SECRET must be at least 32 characters');
  if (config.jwtSecret && config.jwtSecret === config.internalApiSecret) {
    errors.push('JWT_SECRET and INTERNAL_API_SECRET must be different');
  }

  let baseUrl;
  try {
    baseUrl = new URL(config.publicBaseUrl);
  } catch {
    errors.push('PUBLIC_BASE_URL must be an absolute URL (e.g. https://iceskating.example.com)');
  }
  if (baseUrl) {
    if (config.isProduction && baseUrl.protocol !== 'https:') errors.push('PUBLIC_BASE_URL must be https in production');
    config.publicBaseUrl = baseUrl.origin;
  }

  const mail = config.mail;
  if (!['smtp', 'log'].includes(mail.transport)) errors.push('MAIL_TRANSPORT must be "smtp" or "log"');
  if (mail.transport === 'log' && config.isProduction) {
    // The body of a reset message is a live credential: it must never end up in production logs.
    errors.push('MAIL_TRANSPORT=log is allowed only with NODE_ENV=development');
  }
  if (mail.transport === 'smtp') {
    if (!mail.host) errors.push('SMTP_HOST is required with MAIL_TRANSPORT=smtp');
    if (!mail.fromAddress) errors.push('MAIL_FROM_ADDRESS is required with MAIL_TRANSPORT=smtp');
    if (!['tls', 'starttls', 'none'].includes(mail.security)) errors.push('SMTP_SECURITY must be tls, starttls or none');
    if (mail.security === 'none' && config.isProduction) errors.push('SMTP_SECURITY=none is allowed only with NODE_ENV=development');
    if (config.isProduction && (!mail.username || !mail.password)) {
      errors.push('SMTP_USERNAME and SMTP_PASSWORD are required in production');
    }
  }

  if (errors.length > 0) {
    throw new Error(`Invalid configuration:\n  - ${errors.join('\n  - ')}`);
  }
}

module.exports = { load };
