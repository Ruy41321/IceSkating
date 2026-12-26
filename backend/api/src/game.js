'use strict';
// Game data: public leaderboards, the player's character and the internal routes used only by the dedicated game server.

const { transaction } = require('./db');
const { ApiError, str, int, bool } = require('./http');
const log = require('./log');

function paging(query) {
  const limit = Math.min(Math.max(Number.parseInt(query.limit, 10) || 10, 1), 100);
  const offset = Math.max(Number.parseInt(query.offset, 10) || 0, 0);
  return [limit, offset];
}

// Characters of the game (PlayerSkins.SKINS). A new one must be added here before the game offers it.
const SKINS = ['kid', 'girl', 'penguin', 'yeti'];

// Path of each leaderboard -> column of users it is ordered by. Same score, same position.
const LEADERBOARDS = {
  '/leaderboard': 'best_score', // Ranked: best streak
  '/leaderboard/levels': 'map_completed', // Career: levels completed
};

// The user's own place: position (null while the score is 0, as they are not listed) and the closest
// player with a higher score (null for the first). Undefined if the account no longer exists.
async function standing(pool, column, userId) {
  const { rows } = await pool.query(
    `SELECT u.${column} AS score, next.username, next.${column} AS next_score,
            (SELECT count(*)::int + 1 FROM users o WHERE o.${column} > u.${column}) AS position
       FROM users u
       LEFT JOIN LATERAL (
         SELECT o.username, o.${column} FROM users o WHERE o.${column} > u.${column}
          ORDER BY o.${column}, o.username LIMIT 1
       ) next ON true
      WHERE u.id = $1`,
    [userId],
  );
  const me = rows[0];
  if (!me) return undefined;
  return {
    position: me.score > 0 ? me.position : null,
    score: me.score,
    next: me.username ? { username: me.username, score: me.next_score } : null,
  };
}

// Public routes, mounted under /api/v1.
function registerPublic(router, pool, auth) {
  for (const [path, column] of Object.entries(LEADERBOARDS)) {
    // Anyone can read them; with a valid access token the answer also has "me", the caller's place.
    router.get(path, async (req, res) => {
      const { rows } = await pool.query(
        `SELECT RANK() OVER (ORDER BY ${column} DESC)::int AS position, username, skin, ${column}
           FROM users WHERE ${column} > 0
          ORDER BY ${column} DESC, username ASC LIMIT $1 OFFSET $2`,
        paging(req.query),
      );
      const userId = auth.accessTokenUser(req);
      res.json({ leaderboard: rows, me: userId ? await standing(pool, column, userId) : undefined });
    });
  }

  router.post('/users/me/skin', auth.requireAccessToken, async (req, res) => {
    const skin = str(req.body, 'skin', { max: 20 });
    if (!SKINS.includes(skin)) throw new ApiError(400, 'invalid_request', 'Unknown skin', { field: 'skin' });
    const { rowCount } = await pool.query('UPDATE users SET skin = $2 WHERE id = $1', [req.userId, skin]);
    if (rowCount === 0) throw new ApiError(401, 'invalid_token', 'Invalid token');
    res.status(204).end();
  });
}

const ID = { min: 1 };

// Records a completion. Career (counts=true): 409 if already completed, otherwise +1 completed
// map. Both modes keep the best score.
async function recordCompletion(pool, body, countsAsCareer) {
  const userId = int(body.user_id, 'user_id', ID);
  const mapId = int(body.map_id, 'map_id', ID);
  const strike = int(body.completation_strike, 'completation_strike', { min: 0 });

  return transaction(pool, async (db) => {
    const users = await db.query('SELECT username, map_completed, best_score FROM users WHERE id = $1 FOR UPDATE', [userId]);
    if (users.rows.length === 0) throw new ApiError(404, 'user_not_found', 'User not found');
    const maps = await db.query('SELECT map_name FROM maps WHERE id = $1', [mapId]);
    if (maps.rows.length === 0) throw new ApiError(404, 'map_not_found', 'Map not found');
    const user = users.rows[0];

    const inserted = await db.query(
      'INSERT INTO user_completed_maps (user_id, map_id) VALUES ($1, $2) ON CONFLICT DO NOTHING',
      [userId, mapId],
    );
    if (countsAsCareer && inserted.rowCount === 0) throw new ApiError(409, 'already_completed', 'Map already completed by this user');

    await db.query(
      'UPDATE users SET map_completed = map_completed + $2, best_score = GREATEST(best_score, $3) WHERE id = $1',
      [userId, countsAsCareer ? 1 : 0, strike],
    );
    log.info('Completion recorded', { userId, mapId, mode: countsAsCareer ? 'career' : 'ranked', strike });
    return {
      message: 'Map completion recorded',
      userId,
      mapId,
      userName: user.username,
      mapName: maps.rows[0].map_name,
      newCompletedCount: user.map_completed + (countsAsCareer ? 1 : 0),
      currentScore: strike,
      bestScore: Math.max(user.best_score, strike),
    };
  });
}

// Rows of tiles separated by newlines, as the game writes them (GlobalVariables.tile_mapping).
const GRID = { max: 4096, pattern: /^[MGTIEDB1-4]+(\n[MGTIEDB1-4]+)+$/ };

// Internal routes (game server only), mounted under /api/v1 on the internal listener.
function registerInternal(router, pool) {
  // A map completed by neither user. With target_moves (Career) one of the 5 whose minimum moves are
  // closest to it, so that two players do not get the same sequence; without it (Ranked) any of them.
  router.get('/maps/uncompleted', async (req, res) => {
    const difficulty = int(req.query.difficulty, 'difficulty', { min: 1, max: 5 });
    const userId1 = int(req.query.user_id1, 'user_id1', ID);
    const userId2 = int(req.query.user_id2, 'user_id2', ID);
    const targetMoves = req.query.target_moves === undefined ? null : int(req.query.target_moves, 'target_moves', { min: 1, max: 1000 });
    const { rows } = await pool.query(
      `SELECT id, map_name, grid FROM (
         SELECT m.id, m.map_name, m.grid FROM maps m
          WHERE m.difficulty = $1 AND m.grid IS NOT NULL
            AND NOT EXISTS (SELECT 1 FROM user_completed_maps c WHERE c.map_id = m.id AND c.user_id IN ($2, $3))
          ORDER BY abs(m.min_moves - $4::int), random() LIMIT 5
       ) closest ORDER BY random() LIMIT 1`,
      [difficulty, userId1, userId2, targetMoves],
    );
    if (rows.length === 0) throw new ApiError(404, 'map_not_found', 'No map found');
    res.json({ mapName: rows[0].map_name, mapId: rows[0].id, grid: rows[0].grid });
  });

  // Maps nobody has completed, for difficulty 1 to 5: they are new for any pair of players.
  router.get('/maps/reserve', async (req, res) => {
    const { rows } = await pool.query(
      `SELECT count(m.id)::int AS ready FROM generate_series(1, 5) AS level
         LEFT JOIN maps m ON m.difficulty = level AND m.grid IS NOT NULL
              AND NOT EXISTS (SELECT 1 FROM user_completed_maps c WHERE c.map_id = m.id)
        GROUP BY level ORDER BY level`,
    );
    res.json({ reserve: rows.map((row) => row.ready) });
  });

  router.post('/maps/new', async (req, res) => {
    const mapName = str(req.body, 'map_name', { min: 3, max: 100 });
    const difficulty = int(req.body.difficulty, 'difficulty', { min: 1, max: 5 });
    const minMoves = int(req.body.min_moves, 'min_moves', { min: 1, max: 1000 });
    const grid = str(req.body, 'grid', GRID);
    const { rows } = await pool.query(
      `INSERT INTO maps (map_name, difficulty, min_moves, grid) VALUES ($1, $2, $3, $4)
       ON CONFLICT (map_name) DO NOTHING RETURNING id`,
      [mapName, difficulty, minMoves, grid],
    );
    if (rows.length === 0) throw new ApiError(409, 'map_exists', 'A map with this name already exists');
    log.info('Map created', { mapId: rows[0].id, mapName, difficulty });
    res.status(201).json({ message: 'Map created', mapId: rows[0].id, mapName, difficulty });
  });

  router.post('/maps/update-stats', async (req, res) => {
    const mapName = str(req.body, 'map_name', { min: 1, max: 100 });
    const played = bool(req.body.incr_played, 'incr_played');
    const completed = bool(req.body.incr_completed, 'incr_completed');
    if (!played && !completed) throw new ApiError(400, 'invalid_request', 'At least one increment must be true');
    const { rowCount } = await pool.query(
      'UPDATE maps SET played_times = played_times + $2, completed_times = completed_times + $3 WHERE map_name = $1',
      [mapName, played ? 1 : 0, completed ? 1 : 0],
    );
    if (rowCount === 0) throw new ApiError(404, 'map_not_found', 'Map not found');
    res.json({ message: 'Map statistics updated', mapName, updatedFields: { played, completed } });
  });

  router.post('/maps/user-completed', async (req, res) => {
    res.status(201).json(await recordCompletion(pool, req.body, true));
  });

  router.post('/ranked/user-completed', async (req, res) => {
    res.status(201).json(await recordCompletion(pool, req.body, false));
  });

  router.post('/users/max-maps-completed', async (req, res) => {
    const ids = req.body?.user_ids;
    if (!Array.isArray(ids) || ids.length === 0 || ids.length > 16) {
      throw new ApiError(400, 'invalid_request', 'user_ids must be a non-empty array (max 16)');
    }
    const userIds = ids.map((id, i) => int(id, `user_ids[${i}]`, ID));
    const { rows } = await pool.query('SELECT COALESCE(MAX(map_completed), 0)::int AS max FROM users WHERE id = ANY($1::int[])', [userIds]);
    res.json({ max_maps_completed: rows[0].max, user_ids: userIds, count: userIds.length });
  });
}

module.exports = { registerPublic, registerInternal };
