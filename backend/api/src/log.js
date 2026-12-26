'use strict';
// Minimal structured logger: one JSON object per line on stdout/stderr, collected by Docker.

function write(level, message, fields) {
  const line = JSON.stringify({ time: new Date().toISOString(), level, message, ...fields });
  (level === 'error' ? process.stderr : process.stdout).write(line + '\n');
}

function errorFields(fields) {
  if (fields && fields.err instanceof Error) {
    const { err, ...rest } = fields;
    return { ...rest, error: err.message, stack: err.stack };
  }
  return fields;
}

module.exports = {
  info: (message, fields) => write('info', message, fields),
  warn: (message, fields) => write('warn', message, errorFields(fields)),
  error: (message, fields) => write('error', message, errorFields(fields)),
};
