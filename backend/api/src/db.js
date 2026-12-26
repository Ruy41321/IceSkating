'use strict';
// PostgreSQL pool and the versioned migration runner.
//
// Migrations are the files in ../migrations named NNNN_description.sql, applied in order, each in
// its own transaction, and recorded in schema_migrations. An advisory lock makes concurrent starts
// safe. Applied files must never be edited: add a new one instead.

const fs = require('node:fs');
const path = require('node:path');
const { Pool } = require('pg');
const log = require('./log');

const MIGRATIONS_DIR = path.join(__dirname, '..', 'migrations');
const MIGRATION_LOCK_ID = 7_001_2025; // arbitrary, unique to this application

function createPool(dbConfig) {
  const pool = new Pool(dbConfig);
  pool.on('error', (err) => log.error('Idle PostgreSQL client error', { err }));
  return pool;
}

async function waitForDatabase(pool, attempts = 30) {
  for (let i = 1; ; i++) {
    try {
      await pool.query('SELECT 1');
      return;
    } catch (err) {
      if (i >= attempts) throw err;
      log.warn('Database not ready, retrying', { attempt: i, error: err.message });
      await new Promise((resolve) => setTimeout(resolve, 2000));
    }
  }
}

async function migrate(pool) {
  const files = fs.readdirSync(MIGRATIONS_DIR).filter((f) => /^\d{4}_[\w-]+\.sql$/.test(f)).sort();
  const client = await pool.connect();
  try {
    await client.query('SELECT pg_advisory_lock($1)', [MIGRATION_LOCK_ID]);
    await client.query(`CREATE TABLE IF NOT EXISTS schema_migrations (
      version text PRIMARY KEY,
      applied_at timestamptz NOT NULL DEFAULT now()
    )`);
    const { rows } = await client.query('SELECT version FROM schema_migrations');
    const applied = new Set(rows.map((r) => r.version));

    for (const file of files) {
      const version = file.replace(/\.sql$/, '');
      if (applied.has(version)) continue;
      const sql = fs.readFileSync(path.join(MIGRATIONS_DIR, file), 'utf8');
      try {
        await client.query('BEGIN');
        await client.query(sql);
        await client.query('INSERT INTO schema_migrations (version) VALUES ($1)', [version]);
        await client.query('COMMIT');
        log.info('Migration applied', { version });
      } catch (err) {
        await client.query('ROLLBACK');
        throw new Error(`Migration ${file} failed: ${err.message}`);
      }
    }
  } finally {
    await client.query('SELECT pg_advisory_unlock($1)', [MIGRATION_LOCK_ID]).catch(() => {});
    client.release();
  }
}

// Runs fn(client) inside a transaction and returns its result.
async function transaction(pool, fn) {
  const client = await pool.connect();
  try {
    await client.query('BEGIN');
    const result = await fn(client);
    await client.query('COMMIT');
    return result;
  } catch (err) {
    await client.query('ROLLBACK').catch(() => {});
    throw err;
  } finally {
    client.release();
  }
}

module.exports = { createPool, waitForDatabase, migrate, transaction };
