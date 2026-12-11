'use strict';

require('dotenv').config();
const express = require('express');
const { Pool } = require('pg');

const PORT = parseInt(process.env.PORT || '3000', 10);

const pool = new Pool({
  host: process.env.DB_HOST,
  port: parseInt(process.env.DB_PORT || '5432', 10),
  user: process.env.DB_USER,
  password: process.env.DB_PASSWORD,
  database: process.env.DB_NAME,
  ssl: process.env.DB_SSL === 'false' ? false : { rejectUnauthorized: false },
  max: 5,
  connectionTimeoutMillis: 5000,
});

pool.on('error', (err) => console.error('Unexpected PG pool error:', err.message));

const app = express();
app.use(express.json());

// ALB health check: must not depend on the DB so a DB blip doesn't flap targets.
app.get('/health', (_req, res) => res.status(200).json({ status: 'healthy', version: '1.2.0' }));

app.get('/items', async (_req, res) => {
  try {
    const { rows } = await pool.query('SELECT id, name, created_at FROM items ORDER BY id DESC LIMIT 100');
    res.json(rows);
  } catch (err) {
    console.error(err);
    res.status(500).json({ error: 'database error' });
  }
});

app.post('/items', async (req, res) => {
  const name = typeof req.body?.name === 'string' ? req.body.name.trim() : '';
  if (!name || name.length > 255) {
    return res.status(400).json({ error: 'name is required (max 255 chars)' });
  }
  try {
    const { rows } = await pool.query(
      'INSERT INTO items (name) VALUES ($1) RETURNING id, name, created_at',
      [name]
    );
    res.status(201).json(rows[0]);
  } catch (err) {
    console.error(err);
    res.status(500).json({ error: 'database error' });
  }
});

async function initDb(retries = 10) {
  for (let i = 1; i <= retries; i++) {
    try {
      await pool.query(`
        CREATE TABLE IF NOT EXISTS items (
          id SERIAL PRIMARY KEY,
          name VARCHAR(255) NOT NULL,
          created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
        )`);
      console.log('items table ready');
      return;
    } catch (err) {
      console.error(`DB init attempt ${i}/${retries} failed: ${err.message}`);
      await new Promise((r) => setTimeout(r, 5000));
    }
  }
  console.error('DB init failed; /items will return 500 until the DB is reachable');
}

// Listen first so /health is up immediately; init the table in the background.
app.listen(PORT, () => {
  console.log(`API listening on ${PORT}`);
  initDb();
});

process.on('SIGTERM', () => pool.end().finally(() => process.exit(0)));
