'use strict';
// Small HTTP helpers shared by the routers.

class ApiError extends Error {
  constructor(status, code, message, extra) {
    super(message);
    this.status = status;
    this.code = code;
    this.extra = extra;
  }
}

function errorHandler(log) {
  // eslint-disable-next-line no-unused-vars
  return (err, req, res, next) => {
    if (err instanceof ApiError) {
      return res.status(err.status).json({ error: err.message, code: err.code, ...err.extra });
    }
    if (err.type === 'entity.parse.failed' || err.type === 'entity.too.large') {
      return res.status(400).json({ error: 'Invalid request body', code: 'invalid_request' });
    }
    log.error('Unhandled error', { err, method: req.method, path: req.path });
    res.status(500).json({ error: 'Internal server error', code: 'server_error' });
  };
}

function notFound(req, res) {
  res.status(404).json({ error: 'Endpoint not found', code: 'not_found' });
}

// Validation helpers: each returns the cleaned value or throws a 400.
function invalid(field, message) {
  return new ApiError(400, 'invalid_request', message, { field });
}

function str(body, field, { min = 1, max = 256, pattern, trim = true } = {}) {
  let value = body ? body[field] : undefined;
  if (typeof value !== 'string') throw invalid(field, `${field} is required`);
  if (trim) value = value.trim();
  if (value.length < min || value.length > max) throw invalid(field, `${field} must be ${min}-${max} characters`);
  if (pattern && !pattern.test(value)) throw invalid(field, `${field} has an invalid format`);
  return value;
}

function int(value, field, { min = -2147483648, max = 2147483647 } = {}) {
  const n = typeof value === 'string' && /^-?\d+$/.test(value) ? Number(value) : value;
  if (!Number.isInteger(n) || n < min || n > max) throw invalid(field, `${field} must be an integer between ${min} and ${max}`);
  return n;
}

function bool(value, field) {
  if (typeof value !== 'boolean') throw invalid(field, `${field} must be a boolean`);
  return value;
}

module.exports = { ApiError, errorHandler, notFound, str, int, bool };
