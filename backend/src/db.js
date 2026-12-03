'use strict';

const fs = require('fs');
const path = require('path');
const { Pool } = require('pg');

const DATA_DIR = path.join(__dirname, '..', 'data');
const DB_FILE = path.join(DATA_DIR, 'db.json');

const DEFAULT_DB = {
  meta: {
    schemaVersion: 3,
    engine: 'postgresql',
    updatedAt: new Date().toISOString(),
  },
  users: [],
  animes: [],
  episodeDubs: [],
  artworkCache: {},
  bookmarks: [],
  history: [],
  notifications: [],
  analytics: {
    dailyVisits: {},
    dailyActiveUsers: {},
    monthlyTraffic: {},
    voiceoverCounts: {},
    languageCounts: { kk: 0, ru: 0, en: 0 },
  },
};

function ensureShape(raw) {
  const src = raw && typeof raw === 'object' ? raw : {};
  const analytics =
    src.analytics && typeof src.analytics === 'object' ? src.analytics : {};
  return {
    meta: {
      schemaVersion: 3,
      engine: 'postgresql',
      updatedAt: (src.meta && src.meta.updatedAt) || new Date().toISOString(),
    },
    users: Array.isArray(src.users) ? src.users : [],
    animes: Array.isArray(src.animes) ? src.animes : [],
    episodeDubs: Array.isArray(src.episodeDubs) ? src.episodeDubs : [],
    artworkCache:
      src.artworkCache &&
      typeof src.artworkCache === 'object' &&
      !Array.isArray(src.artworkCache)
        ? src.artworkCache
        : {},
    bookmarks: Array.isArray(src.bookmarks) ? src.bookmarks : [],
    history: Array.isArray(src.history) ? src.history : [],
    notifications: Array.isArray(src.notifications) ? src.notifications : [],
    analytics: {
      dailyVisits:
        analytics.dailyVisits && typeof analytics.dailyVisits === 'object'
          ? analytics.dailyVisits
          : {},
      dailyActiveUsers:
        analytics.dailyActiveUsers && typeof analytics.dailyActiveUsers === 'object'
          ? analytics.dailyActiveUsers
          : {},
      monthlyTraffic:
        analytics.monthlyTraffic && typeof analytics.monthlyTraffic === 'object'
          ? analytics.monthlyTraffic
          : {},
      voiceoverCounts:
        analytics.voiceoverCounts && typeof analytics.voiceoverCounts === 'object'
          ? analytics.voiceoverCounts
          : {},
      languageCounts: {
        kk: Number(analytics.languageCounts?.kk || 0),
        ru: Number(analytics.languageCounts?.ru || 0),
        en: Number(analytics.languageCounts?.en || 0),
      },
    },
  };
}

function getDatabaseUrl() {
  return String(process.env.DATABASE_URL || '').trim();
}

function isLocalDatabaseUrl(urlStr) {
  if (!urlStr) return true;
  try {
    const parsed = new URL(urlStr);
    const host = String(parsed.hostname || '').toLowerCase();
    return host === 'localhost' || host === '127.0.0.1' || host === '::1';
  } catch (_) {
    return /localhost|127\.0\.0\.1/i.test(urlStr);
  }
}

function parseDbHost(urlStr) {
  if (!urlStr) return 'localhost:5432/arigato';
  try {
    const parsed = new URL(urlStr);
    const host = parsed.hostname || 'localhost';
    const port = parsed.port || '5432';
    const dbName = String(parsed.pathname || '/arigato').replace(/^\/+/, '') || 'arigato';
    return `${host}:${port}/${dbName}`;
  } catch (_) {
    return 'localhost:5432/arigato';
  }
}

let pool = null;
let dbConnected = false;
let lastDbError = null;
let cachedDb = null;
let writeQueue = Promise.resolve();

function getPool() {
  if (pool) return pool;
  const connectionString = getDatabaseUrl();
  if (!connectionString) return null;

  const isLocal = isLocalDatabaseUrl(connectionString);
  pool = new Pool({
    connectionString,
    ssl: isLocal ? false : { rejectUnauthorized: false },
    max: 15,
    idleTimeoutMillis: 30000,
    connectionTimeoutMillis: 5000,
  });

  pool.on('error', (err) => {
    dbConnected = false;
    lastDbError = err.message;
    console.error('[Arigato PostgreSQL] Unexpected idle client error:', err.message);
  });

  return pool;
}

async function query(text, params = []) {
  const activePool = getPool();
  if (!activePool) {
    throw new Error('DATABASE_URL is not configured');
  }
  return activePool.query(text, params);
}

function getDbConnectionInfo() {
  return {
    database: 'PostgreSQL',
    dbHost: parseDbHost(getDatabaseUrl()),
    dbConnected,
  };
}

async function checkDbHealth() {
  const dbHost = parseDbHost(getDatabaseUrl());
  const activePool = getPool();
  if (!activePool) {
    dbConnected = false;
    return {
      database: 'PostgreSQL',
      dbHost,
      dbConnected: false,
    };
  }
  try {
    await activePool.query('SELECT 1');
    dbConnected = true;
    lastDbError = null;
    return {
      database: 'PostgreSQL',
      dbHost,
      dbConnected: true,
    };
  } catch (err) {
    dbConnected = false;
    lastDbError = err.message;
    return {
      database: 'PostgreSQL',
      dbHost,
      dbConnected: false,
      dbError: err.message,
    };
  }
}

function readLegacyJsonIfExists() {
  if (!fs.existsSync(DB_FILE)) return null;
  try {
    const raw = fs.readFileSync(DB_FILE, 'utf8');
    if (!raw.trim()) return null;
    return ensureShape(JSON.parse(raw));
  } catch (err) {
    console.error('[Arigato DB] Failed to parse legacy db.json:', err.message);
    return null;
  }
}

function toIsoDate(val) {
  if (!val) return new Date().toISOString();
  const d = new Date(val);
  return Number.isNaN(d.getTime()) ? new Date().toISOString() : d.toISOString();
}

function toSafeInt(val, fallback = 0) {
  const n = Number(val);
  return Number.isFinite(n) ? Math.round(n) : fallback;
}

function toSafeRating(val, fallback = 8.0) {
  const n = Number(val);
  if (!Number.isFinite(n) || n <= 0) return fallback;
  return Math.min(10.0, Math.max(0.0, Number(n.toFixed(1))));
}

/**
 * Creates all PostgreSQL tables and indexes automatically if they do not exist.
 */
async function createTablesAndIndexes(client) {
  await client.query(`
    CREATE TABLE IF NOT EXISTS users (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      email TEXT UNIQUE NOT NULL,
      password_hash TEXT,
      password_salt TEXT,
      auth_provider TEXT DEFAULT 'email',
      avatar_url TEXT,
      language TEXT DEFAULT 'kk',
      favorite_genres JSONB DEFAULT '[]'::jsonb,
      kodik_enabled BOOLEAN DEFAULT FALSE,
      is_banned BOOLEAN DEFAULT FALSE,
      role TEXT DEFAULT 'user',
      created_at TIMESTAMPTZ DEFAULT NOW(),
      last_login_at TIMESTAMPTZ DEFAULT NOW()
    );
  `);

  await client.query(`
    ALTER TABLE users ADD COLUMN IF NOT EXISTS password_salt TEXT;
  `);

  await client.query(`
    CREATE TABLE IF NOT EXISTS animes (
      id TEXT PRIMARY KEY,
      anilist_id INTEGER,
      title TEXT NOT NULL,
      title_kk TEXT,
      title_ru TEXT,
      description TEXT,
      description_kk TEXT,
      description_ru TEXT,
      genres JSONB DEFAULT '[]'::jsonb,
      poster_url TEXT,
      backdrop_url TEXT,
      rating NUMERIC(3,1) DEFAULT 8.0,
      episodes_count INTEGER DEFAULT 12,
      extra_json JSONB DEFAULT '{}'::jsonb,
      created_at TIMESTAMPTZ DEFAULT NOW()
    );
  `);

  await client.query(`
    ALTER TABLE animes ADD COLUMN IF NOT EXISTS extra_json JSONB DEFAULT '{}'::jsonb;
  `);

  await client.query(`
    CREATE TABLE IF NOT EXISTS bookmarks (
      id SERIAL PRIMARY KEY,
      user_email TEXT NOT NULL,
      anime_id TEXT NOT NULL,
      title TEXT,
      poster_url TEXT,
      status TEXT DEFAULT 'saved',
      anime_json JSONB DEFAULT '{}'::jsonb,
      created_at TIMESTAMPTZ DEFAULT NOW(),
      UNIQUE(user_email, anime_id)
    );
  `);

  await client.query(`
    ALTER TABLE bookmarks ADD COLUMN IF NOT EXISTS anime_json JSONB DEFAULT '{}'::jsonb;
  `);

  await client.query(`
    CREATE TABLE IF NOT EXISTS watch_history (
      id SERIAL PRIMARY KEY,
      user_email TEXT NOT NULL,
      anime_id TEXT NOT NULL,
      title TEXT,
      poster_url TEXT,
      episode INTEGER DEFAULT 1,
      position_seconds INTEGER DEFAULT 0,
      duration_seconds INTEGER DEFAULT 1440,
      voiceover TEXT DEFAULT 'AniLibria',
      language TEXT DEFAULT 'kk',
      watched_episodes JSONB DEFAULT '[]'::jsonb,
      anime_json JSONB DEFAULT '{}'::jsonb,
      updated_at TIMESTAMPTZ DEFAULT NOW(),
      UNIQUE(user_email, anime_id)
    );
  `);

  await client.query(`
    ALTER TABLE watch_history ADD COLUMN IF NOT EXISTS watched_episodes JSONB DEFAULT '[]'::jsonb;
    ALTER TABLE watch_history ADD COLUMN IF NOT EXISTS anime_json JSONB DEFAULT '{}'::jsonb;
  `);

  await client.query(`
    CREATE TABLE IF NOT EXISTS notifications (
      id SERIAL PRIMARY KEY,
      ext_id TEXT,
      title_kk TEXT NOT NULL,
      title_ru TEXT,
      title_en TEXT,
      body_kk TEXT,
      body_ru TEXT,
      body_en TEXT,
      tag TEXT,
      poster_url TEXT,
      anime_id TEXT,
      created_at TIMESTAMPTZ DEFAULT NOW()
    );
  `);

  await client.query(`
    ALTER TABLE notifications ADD COLUMN IF NOT EXISTS ext_id TEXT;
    ALTER TABLE notifications ADD COLUMN IF NOT EXISTS tag TEXT;
    ALTER TABLE notifications ADD COLUMN IF NOT EXISTS poster_url TEXT;
  `);

  await client.query(`
    CREATE TABLE IF NOT EXISTS analytics_events (
      id SERIAL PRIMARY KEY,
      event_type TEXT NOT NULL,
      user_email TEXT,
      anime_id TEXT,
      anime_title TEXT,
      voiceover TEXT,
      language TEXT,
      created_at TIMESTAMPTZ DEFAULT NOW()
    );
  `);

  await client.query(`
    CREATE TABLE IF NOT EXISTS app_kv (
      key TEXT PRIMARY KEY,
      value JSONB NOT NULL DEFAULT '{}'::jsonb,
      updated_at TIMESTAMPTZ DEFAULT NOW()
    );
  `);

  // Performance indexes
  await client.query(`
    CREATE INDEX IF NOT EXISTS idx_users_email ON users (email);
    CREATE INDEX IF NOT EXISTS idx_animes_anilist_id ON animes (anilist_id);
    CREATE INDEX IF NOT EXISTS idx_bookmarks_user_email ON bookmarks (user_email);
    CREATE INDEX IF NOT EXISTS idx_watch_history_user_updated ON watch_history (user_email, updated_at DESC);
    CREATE INDEX IF NOT EXISTS idx_notifications_created_at ON notifications (created_at DESC);
    CREATE INDEX IF NOT EXISTS idx_analytics_events_type_created ON analytics_events (event_type, created_at DESC);
  `);
}

function mapRowToUser(row) {
  const genres = Array.isArray(row.favorite_genres) ? row.favorite_genres : [];
  return {
    id: String(row.id),
    name: String(row.name || ''),
    username: String(row.name || ''),
    email: String(row.email || ''),
    passwordHash: row.password_hash || undefined,
    passwordSalt: row.password_salt || undefined,
    authProvider: String(row.auth_provider || 'email'),
    avatarUrl: String(row.avatar_url || ''),
    language: String(row.language || 'kk'),
    favoriteGenres: genres,
    kodikEnabled: Boolean(row.kodik_enabled),
    isBanned: Boolean(row.is_banned),
    role: String(row.role || 'user'),
    createdAt: row.created_at ? new Date(row.created_at).toISOString() : new Date().toISOString(),
    lastLoginAt: row.last_login_at
      ? new Date(row.last_login_at).toISOString()
      : new Date().toISOString(),
  };
}

function mapRowToAnime(row) {
  const extra = row.extra_json && typeof row.extra_json === 'object' ? row.extra_json : {};
  const genres = Array.isArray(row.genres) ? row.genres : [];
  return {
    ...extra,
    id: String(row.id),
    anilistId: row.anilist_id != null ? Number(row.anilist_id) : extra.anilistId || null,
    title: String(row.title || ''),
    titleKk: row.title_kk || extra.titleKk || undefined,
    titleRu: row.title_ru || extra.titleRu || undefined,
    synopsis: row.description || extra.synopsis || '',
    description: row.description || extra.description || '',
    descriptionKk: row.description_kk || extra.descriptionKk || undefined,
    descriptionRu: row.description_ru || extra.descriptionRu || undefined,
    genres,
    posterUrl: String(row.poster_url || ''),
    coverUrl: String(row.backdrop_url || row.poster_url || ''),
    backdropUrl: String(row.backdrop_url || row.poster_url || ''),
    rating: Number(row.rating ?? 8.0),
    episodes: String(row.episodes_count ?? 12),
    computedEpisodes: Number(row.episodes_count ?? 12),
    createdAt: row.created_at ? new Date(row.created_at).toISOString() : undefined,
  };
}

function mapRowToBookmark(row) {
  const extra = row.anime_json && typeof row.anime_json === 'object' ? row.anime_json : {};
  return {
    ...extra,
    id: String(row.anime_id),
    animeId: String(row.anime_id),
    userEmail: row.user_email === 'guest' ? '' : String(row.user_email || ''),
    title: String(row.title || extra.title || ''),
    posterUrl: String(row.poster_url || extra.posterUrl || ''),
    status: String(row.status || 'saved'),
    savedAt: row.created_at ? new Date(row.created_at).toISOString() : new Date().toISOString(),
    createdAt: row.created_at ? new Date(row.created_at).toISOString() : new Date().toISOString(),
  };
}

function mapRowToHistory(row) {
  const extra = row.anime_json && typeof row.anime_json === 'object' ? row.anime_json : {};
  const watchedEpisodes = Array.isArray(row.watched_episodes) ? row.watched_episodes : [];
  return {
    ...extra,
    animeId: String(row.anime_id),
    userEmail: row.user_email === 'guest' ? '' : String(row.user_email || ''),
    title: String(row.title || extra.title || ''),
    posterUrl: String(row.poster_url || extra.posterUrl || ''),
    episode: Number(row.episode || 1),
    episodeNumber: Number(row.episode || 1),
    positionSeconds: Number(row.position_seconds || 0),
    durationSeconds: Number(row.duration_seconds || 1440),
    voiceover: String(row.voiceover || 'AniLibria'),
    selectedVoiceover: String(extra.selectedVoiceover || row.voiceover || 'AniLibria'),
    selectedLanguage: String(row.language || 'kk'),
    language: String(row.language || 'kk'),
    watchedEpisodes,
    updatedAt: row.updated_at ? new Date(row.updated_at).toISOString() : new Date().toISOString(),
  };
}

function mapRowToNotification(row) {
  return {
    id: String(row.ext_id || `notif_${row.id}`),
    dbId: Number(row.id),
    title: String(row.title_kk || row.title_ru || row.title_en || ''),
    titleKk: String(row.title_kk || ''),
    titleRu: row.title_ru || null,
    titleEn: row.title_en || null,
    message: String(row.body_kk || row.body_ru || row.body_en || ''),
    bodyKk: row.body_kk || null,
    bodyRu: row.body_ru || null,
    bodyEn: row.body_en || null,
    tag: row.tag || 'Жаңалық',
    animeId: row.anime_id || null,
    posterUrl: row.poster_url || null,
    createdAt: row.created_at ? new Date(row.created_at).toISOString() : new Date().toISOString(),
  };
}

async function upsertSnapshotInTransaction(client, db, { replaceAll = false } = {}) {
  // 1. Users
  const userIds = [];
  for (const u of db.users || []) {
    const id = String(u.id || '').trim();
    const email = String(u.email || '').trim().toLowerCase();
    if (!id || !email) continue;
    userIds.push(id);
    await client.query(
      `
      INSERT INTO users (
        id, name, email, password_hash, password_salt, auth_provider,
        avatar_url, language, favorite_genres, kodik_enabled,
        is_banned, role, created_at, last_login_at
      )
      VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9::jsonb, $10, $11, $12, $13, $14)
      ON CONFLICT (id) DO UPDATE SET
        name = EXCLUDED.name,
        email = EXCLUDED.email,
        password_hash = EXCLUDED.password_hash,
        password_salt = EXCLUDED.password_salt,
        auth_provider = EXCLUDED.auth_provider,
        avatar_url = EXCLUDED.avatar_url,
        language = EXCLUDED.language,
        favorite_genres = EXCLUDED.favorite_genres,
        kodik_enabled = EXCLUDED.kodik_enabled,
        is_banned = EXCLUDED.is_banned,
        role = EXCLUDED.role,
        last_login_at = EXCLUDED.last_login_at
      `,
      [
        id,
        String(u.name || u.username || email.split('@')[0] || 'User').trim(),
        email,
        u.passwordHash || null,
        u.passwordSalt || null,
        String(u.authProvider || 'email'),
        String(u.avatarUrl || ''),
        String(u.language || 'kk'),
        JSON.stringify(Array.isArray(u.favoriteGenres) ? u.favoriteGenres : []),
        Boolean(u.kodikEnabled),
        Boolean(u.isBanned),
        String(u.role || 'user'),
        toIsoDate(u.createdAt),
        toIsoDate(u.lastLoginAt),
      ],
    );
  }
  if (replaceAll) {
    if (userIds.length > 0) {
      await client.query('DELETE FROM users WHERE NOT (id = ANY($1::text[]))', [userIds]);
    } else {
      await client.query('DELETE FROM users');
    }
  }

  // 2. Animes
  const animeIds = [];
  for (const a of db.animes || []) {
    const id = String(a.id || '').trim();
    if (!id) continue;
    animeIds.push(id);
    const alId = Number(a.anilistId || a.id || 0);
    await client.query(
      `
      INSERT INTO animes (
        id, anilist_id, title, title_kk, title_ru,
        description, description_kk, description_ru,
        genres, poster_url, backdrop_url, rating, episodes_count, extra_json, created_at
      )
      VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9::jsonb, $10, $11, $12, $13, $14::jsonb, $15)
      ON CONFLICT (id) DO UPDATE SET
        anilist_id = EXCLUDED.anilist_id,
        title = EXCLUDED.title,
        title_kk = EXCLUDED.title_kk,
        title_ru = EXCLUDED.title_ru,
        description = EXCLUDED.description,
        description_kk = EXCLUDED.description_kk,
        description_ru = EXCLUDED.description_ru,
        genres = EXCLUDED.genres,
        poster_url = EXCLUDED.poster_url,
        backdrop_url = EXCLUDED.backdrop_url,
        rating = EXCLUDED.rating,
        episodes_count = EXCLUDED.episodes_count,
        extra_json = EXCLUDED.extra_json
      `,
      [
        id,
        Number.isInteger(alId) && alId > 0 ? alId : null,
        String(a.title || a.englishTitle || a.romajiTitle || `Anime #${id}`),
        a.titleKk || null,
        a.titleRu || null,
        String(a.description || a.synopsis || ''),
        a.descriptionKk || null,
        a.descriptionRu || null,
        JSON.stringify(Array.isArray(a.genres) ? a.genres : []),
        String(a.posterUrl || ''),
        String(a.backdropUrl || a.coverUrl || a.posterUrl || ''),
        toSafeRating(a.rating, 8.0),
        Math.max(1, toSafeInt(a.computedEpisodes || a.episodes, 12)),
        JSON.stringify(a),
        toIsoDate(a.createdAt),
      ],
    );
  }
  if (replaceAll) {
    if (animeIds.length > 0) {
      await client.query('DELETE FROM animes WHERE NOT (id = ANY($1::text[]))', [animeIds]);
    } else {
      await client.query('DELETE FROM animes');
    }
  }

  // 3. Bookmarks
  const bookmarkPairs = [];
  for (const b of db.bookmarks || []) {
    const animeId = String(b.animeId || b.id || '').trim();
    if (!animeId) continue;
    const userEmail = String(b.userEmail || 'guest').trim().toLowerCase() || 'guest';
    bookmarkPairs.push(`${userEmail}::${animeId}`);
    await client.query(
      `
      INSERT INTO bookmarks (
        user_email, anime_id, title, poster_url, status, anime_json, created_at
      )
      VALUES ($1, $2, $3, $4, $5, $6::jsonb, $7)
      ON CONFLICT (user_email, anime_id) DO UPDATE SET
        title = EXCLUDED.title,
        poster_url = EXCLUDED.poster_url,
        status = EXCLUDED.status,
        anime_json = EXCLUDED.anime_json
      `,
      [
        userEmail,
        animeId,
        String(b.title || ''),
        String(b.posterUrl || ''),
        String(b.status || 'saved'),
        JSON.stringify(b),
        toIsoDate(b.savedAt || b.createdAt),
      ],
    );
  }
  if (replaceAll) {
    if (bookmarkPairs.length > 0) {
      await client.query(
        `DELETE FROM bookmarks WHERE NOT ((user_email || '::' || anime_id) = ANY($1::text[]))`,
        [bookmarkPairs],
      );
    } else {
      await client.query('DELETE FROM bookmarks');
    }
  }

  // 4. Watch History
  const historyPairs = [];
  for (const h of db.history || []) {
    const animeId = String(h.animeId || '').trim();
    if (!animeId) continue;
    const userEmail = String(h.userEmail || 'guest').trim().toLowerCase() || 'guest';
    historyPairs.push(`${userEmail}::${animeId}`);
    await client.query(
      `
      INSERT INTO watch_history (
        user_email, anime_id, title, poster_url, episode,
        position_seconds, duration_seconds, voiceover, language,
        watched_episodes, anime_json, updated_at
      )
      VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10::jsonb, $11::jsonb, $12)
      ON CONFLICT (user_email, anime_id) DO UPDATE SET
        title = EXCLUDED.title,
        poster_url = EXCLUDED.poster_url,
        episode = EXCLUDED.episode,
        position_seconds = EXCLUDED.position_seconds,
        duration_seconds = EXCLUDED.duration_seconds,
        voiceover = EXCLUDED.voiceover,
        language = EXCLUDED.language,
        watched_episodes = EXCLUDED.watched_episodes,
        anime_json = EXCLUDED.anime_json,
        updated_at = EXCLUDED.updated_at
      `,
      [
        userEmail,
        animeId,
        String(h.title || ''),
        String(h.posterUrl || ''),
        Math.max(1, toSafeInt(h.episodeNumber || h.episode, 1)),
        Math.max(0, toSafeInt(h.positionSeconds, 0)),
        Math.max(0, toSafeInt(h.durationSeconds, 1440)),
        String(h.voiceover || h.selectedVoiceover || 'AniLibria'),
        String(h.selectedLanguage || h.language || 'kk'),
        JSON.stringify(Array.isArray(h.watchedEpisodes) ? h.watchedEpisodes : []),
        JSON.stringify(h),
        toIsoDate(h.updatedAt),
      ],
    );
  }
  if (replaceAll) {
    if (historyPairs.length > 0) {
      await client.query(
        `DELETE FROM watch_history WHERE NOT ((user_email || '::' || anime_id) = ANY($1::text[]))`,
        [historyPairs],
      );
    } else {
      await client.query('DELETE FROM watch_history');
    }
  }

  // 5. Notifications
  if (replaceAll) {
    await client.query('DELETE FROM notifications');
  }
  for (const n of db.notifications || []) {
    const titleKk = String(n.titleKk || n.title || '').trim();
    if (!titleKk) continue;
    await client.query(
      `
      INSERT INTO notifications (
        ext_id, title_kk, title_ru, title_en,
        body_kk, body_ru, body_en, tag, poster_url, anime_id, created_at
      )
      VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)
      `,
      [
        String(n.id || `notif_${Date.now()}`),
        titleKk,
        n.titleRu || n.title || null,
        n.titleEn || n.title || null,
        n.bodyKk || n.message || null,
        n.bodyRu || n.message || null,
        n.bodyEn || n.message || null,
        n.tag || 'Жаңалық',
        n.posterUrl || null,
        n.animeId ? String(n.animeId) : null,
        toIsoDate(n.createdAt),
      ],
    );
  }

  // 6. Auxiliary KV store (artworkCache, episodeDubs, aggregate analytics)
  const kvEntries = [
    ['artworkCache', db.artworkCache || {}],
    ['episodeDubs', db.episodeDubs || []],
    ['analytics', db.analytics || DEFAULT_DB.analytics],
  ];
  for (const [k, v] of kvEntries) {
    await client.query(
      `
      INSERT INTO app_kv (key, value, updated_at)
      VALUES ($1, $2::jsonb, NOW())
      ON CONFLICT (key) DO UPDATE SET
        value = EXCLUDED.value,
        updated_at = NOW()
      `,
      [k, JSON.stringify(v)],
    );
  }
}

async function loadAllFromPostgres(activePool) {
  const [usersRes, animesRes, bookmarksRes, historyRes, notifsRes, kvRes] =
    await Promise.all([
      activePool.query('SELECT * FROM users ORDER BY created_at DESC'),
      activePool.query('SELECT * FROM animes ORDER BY created_at DESC'),
      activePool.query('SELECT * FROM bookmarks ORDER BY created_at DESC'),
      activePool.query('SELECT * FROM watch_history ORDER BY updated_at DESC'),
      activePool.query('SELECT * FROM notifications ORDER BY created_at DESC LIMIT 200'),
      activePool.query('SELECT key, value FROM app_kv'),
    ]);

  const kvMap = {};
  for (const row of kvRes.rows) {
    kvMap[row.key] = row.value;
  }

  return ensureShape({
    meta: {
      schemaVersion: 3,
      engine: 'postgresql',
      updatedAt: new Date().toISOString(),
    },
    users: usersRes.rows.map(mapRowToUser),
    animes: animesRes.rows.map(mapRowToAnime),
    bookmarks: bookmarksRes.rows.map(mapRowToBookmark),
    history: historyRes.rows.map(mapRowToHistory),
    notifications: notifsRes.rows.map(mapRowToNotification),
    artworkCache: kvMap.artworkCache || {},
    episodeDubs: kvMap.episodeDubs || [],
    analytics: kvMap.analytics || DEFAULT_DB.analytics,
  });
}

async function syncSnapshotToPostgres(db) {
  const activePool = getPool();
  if (!activePool || !dbConnected) return;
  const client = await activePool.connect();
  try {
    await client.query('BEGIN');
    await upsertSnapshotInTransaction(client, db, { replaceAll: true });
    await client.query('COMMIT');
  } catch (err) {
    await client.query('ROLLBACK').catch(() => {});
    console.error('[Arigato PostgreSQL] Transaction sync failed:', err.message);
  } finally {
    client.release();
  }
}

/**
 * Parameterized insert into analytics_events table.
 */
async function recordAnalyticsEvent({
  eventType,
  userEmail = null,
  animeId = null,
  animeTitle = null,
  voiceover = null,
  language = null,
}) {
  const activePool = getPool();
  if (!activePool || !dbConnected) return false;
  const cleanType = String(eventType || '').trim();
  if (!cleanType) return false;
  try {
    await activePool.query(
      `
      INSERT INTO analytics_events (
        event_type, user_email, anime_id, anime_title, voiceover, language, created_at
      )
      VALUES ($1, $2, $3, $4, $5, $6, NOW())
      `,
      [
        cleanType,
        userEmail ? String(userEmail).trim().toLowerCase() : null,
        animeId ? String(animeId).trim() : null,
        animeTitle ? String(animeTitle).trim() : null,
        voiceover ? String(voiceover).trim() : null,
        language ? String(language).trim() : null,
      ],
    );
    return true;
  } catch (err) {
    console.error('[Arigato PostgreSQL] Failed to record analytics event:', err.message);
    return false;
  }
}

/**
 * Initializes PostgreSQL schema, performs one-time migration from db.json when users table is empty,
 * and hydrates the in-memory read cache from PostgreSQL.
 */
async function initDatabase() {
  const dbUrl = getDatabaseUrl();
  const dbHost = parseDbHost(dbUrl);
  const activePool = getPool();

  if (!activePool) {
    dbConnected = false;
    console.warn('[Arigato PostgreSQL] DATABASE_URL is not set. Running with empty in-memory state.');
    cachedDb = ensureShape(readLegacyJsonIfExists() || DEFAULT_DB);
    return { database: 'PostgreSQL', dbHost, dbConnected: false };
  }

  let client = null;
  try {
    client = await activePool.connect();
    await client.query('SELECT 1');
    await createTablesAndIndexes(client);

    // One-time migration from backend/data/db.json if users table is empty
    const countRes = await client.query('SELECT COUNT(*)::int AS cnt FROM users');
    const userCount = Number(countRes.rows[0]?.cnt || 0);
    const legacyData = userCount === 0 ? readLegacyJsonIfExists() : null;

    if (userCount === 0 && legacyData) {
      console.log(
        `[Arigato PostgreSQL] Migrating legacy db.json -> PostgreSQL (${legacyData.users.length} users, ${legacyData.animes.length} animes, ${legacyData.bookmarks.length} bookmarks, ${legacyData.history.length} history, ${legacyData.notifications.length} notifications)...`,
      );
      await client.query('BEGIN');
      try {
        await upsertSnapshotInTransaction(client, legacyData, { replaceAll: false });

        // Migrate historical voiceover/language activity into analytics_events once
        for (const h of legacyData.history || []) {
          await client.query(
            `
            INSERT INTO analytics_events (
              event_type, user_email, anime_id, anime_title, voiceover, language, created_at
            )
            VALUES ($1, $2, $3, $4, $5, $6, $7)
            `,
            [
              'watch_migrated',
              h.userEmail ? String(h.userEmail).trim().toLowerCase() : null,
              h.animeId ? String(h.animeId).trim() : null,
              h.title ? String(h.title).trim() : null,
              h.voiceover || h.selectedVoiceover || 'AniLibria',
              h.selectedLanguage || h.language || 'kk',
              toIsoDate(h.updatedAt),
            ],
          );
        }

        await client.query('COMMIT');
        console.log('[Arigato PostgreSQL] Legacy db.json migration completed successfully.');
      } catch (migErr) {
        await client.query('ROLLBACK').catch(() => {});
        console.error('[Arigato PostgreSQL] Migration error:', migErr.message);
      }
    }

    dbConnected = true;
    lastDbError = null;
    cachedDb = await loadAllFromPostgres(activePool);
    console.log(
      `[Arigato PostgreSQL] Connected to ${dbHost} (users=${cachedDb.users.length}, animes=${cachedDb.animes.length}, bookmarks=${cachedDb.bookmarks.length}, history=${cachedDb.history.length})`,
    );
    return { database: 'PostgreSQL', dbHost, dbConnected: true };
  } catch (err) {
    dbConnected = false;
    lastDbError = err.message;
    console.warn(
      `[Arigato PostgreSQL] Could not connect to ${dbHost}: ${err.message}. Check DATABASE_URL in backend/.env.`,
    );
    if (!cachedDb) {
      cachedDb = ensureShape(readLegacyJsonIfExists() || DEFAULT_DB);
    }
    return {
      database: 'PostgreSQL',
      dbHost,
      dbConnected: false,
      error: err.message,
    };
  } finally {
    if (client) client.release();
  }
}

function getDb() {
  if (!cachedDb) {
    cachedDb = ensureShape(readLegacyJsonIfExists() || DEFAULT_DB);
  }
  return cachedDb;
}

/**
 * Serialized atomic mutation queue backed by PostgreSQL transactions.
 */
function mutateDb(mutator) {
  const job = writeQueue.then(async () => {
    const db = getDb();
    const result = await mutator(db);
    db.meta.updatedAt = new Date().toISOString();
    await syncSnapshotToPostgres(db);
    return result;
  });
  writeQueue = job.catch(() => {});
  return job;
}

async function closeDatabase() {
  if (pool) {
    const closing = pool;
    pool = null;
    dbConnected = false;
    await closing.end().catch(() => {});
  }
}

function sanitizeUser(user) {
  if (!user) return null;
  const { passwordHash, passwordSalt, ...safe } = user;
  const avatarUrl = String(safe.avatarUrl ?? safe.avatar_url ?? '');
  const favoriteGenres = Array.isArray(safe.favoriteGenres)
    ? safe.favoriteGenres
    : Array.isArray(safe.favorite_genres)
      ? safe.favorite_genres
      : [];
  const kodikEnabled = Boolean(safe.kodikEnabled ?? safe.kodik_enabled ?? false);
  const isBanned = Boolean(safe.isBanned ?? safe.is_banned ?? false);
  const authProvider = String(safe.authProvider ?? safe.auth_provider ?? 'email');
  const language = String(safe.language || 'kk');
  const role = String(safe.role || 'user');
  const createdAt = safe.createdAt ?? safe.created_at ?? null;
  const lastLoginAt = safe.lastLoginAt ?? safe.last_login_at ?? null;

  return {
    ...safe,
    avatarUrl,
    avatar_url: avatarUrl,
    favoriteGenres,
    favorite_genres: favoriteGenres,
    kodikEnabled,
    kodik_enabled: kodikEnabled,
    isBanned,
    is_banned: isBanned,
    authProvider,
    auth_provider: authProvider,
    language,
    role,
    createdAt,
    created_at: createdAt,
    lastLoginAt,
    last_login_at: lastLoginAt,
  };
}

function findUserByIdentifier(db, { id, email }) {
  const cleanId = String(id || '').trim();
  const cleanEmail = String(email || '').trim().toLowerCase();
  return (
    db.users.find((u) => {
      if (
        cleanEmail &&
        String(u.email || '').trim().toLowerCase() === cleanEmail
      ) {
        return true;
      }
      if (cleanId && String(u.id || '').trim() === cleanId) {
        return true;
      }
      return false;
    }) || null
  );
}

module.exports = {
  DB_FILE,
  getPool,
  query,
  initDatabase,
  checkDbHealth,
  getDbConnectionInfo,
  recordAnalyticsEvent,
  closeDatabase,
  getDb,
  mutateDb,
  sanitizeUser,
  findUserByIdentifier,
  getLastDbError: () => lastDbError,
};
