'use strict';

const path = require('path');
const { Pool } = require('pg');

const DATA_DIR = path.join(__dirname, '..', 'data');
const DB_FILE = path.join(DATA_DIR, 'db.json');

const RAM_CACHE_TTL_MS = 30 * 60 * 1000; // 30 minutes
const RAM_CACHE_MAX_ITEMS = 200;

/**
 * Bounded in-memory TTL cache (Map, TTL 30 min, max 200 entries).
 * Used for ALL catalog, AniList/Shikimori, TMDB/Fanart, and Kodik caches —
 * ZERO writes to PostgreSQL!
 */
class BoundedTtlCache {
  constructor(maxItems = RAM_CACHE_MAX_ITEMS, ttlMs = RAM_CACHE_TTL_MS) {
    this.maxItems = maxItems;
    this.ttlMs = ttlMs;
    this.map = new Map();
  }

  get(key) {
    const k = String(key);
    const entry = this.map.get(k);
    if (!entry) return undefined;
    if (Date.now() > entry.expiresAt) {
      this.map.delete(k);
      return undefined;
    }
    // LRU touch
    this.map.delete(k);
    this.map.set(k, entry);
    return entry.value;
  }

  set(key, value) {
    const k = String(key);
    if (this.map.has(k)) this.map.delete(k);
    this.map.set(k, { value, expiresAt: Date.now() + this.ttlMs });
    while (this.map.size > this.maxItems) {
      const oldestKey = this.map.keys().next().value;
      if (oldestKey === undefined) break;
      this.map.delete(oldestKey);
    }
    return value;
  }

  has(key) {
    return this.get(key) !== undefined;
  }

  delete(key) {
    return this.map.delete(String(key));
  }

  keys() {
    const now = Date.now();
    const valid = [];
    for (const [k, entry] of this.map.entries()) {
      if (now > entry.expiresAt) {
        this.map.delete(k);
      } else {
        valid.push(k);
      }
    }
    return valid;
  }

  clear() {
    this.map.clear();
  }
}

const artworkRamCache = new BoundedTtlCache(RAM_CACHE_MAX_ITEMS, RAM_CACHE_TTL_MS);

// Plain object proxy over BoundedTtlCache so legacy db.artworkCache[key] callers
// stay 100% RAM-only (TTL 30m, max 200 items) with ZERO PostgreSQL writes.
const artworkCacheProxy = new Proxy(
  {},
  {
    get(_target, prop) {
      if (typeof prop === 'symbol') return undefined;
      return artworkRamCache.get(prop);
    },
    set(_target, prop, value) {
      if (typeof prop === 'symbol') return true;
      artworkRamCache.set(prop, value);
      return true;
    },
    deleteProperty(_target, prop) {
      if (typeof prop === 'symbol') return true;
      artworkRamCache.delete(prop);
      return true;
    },
    has(_target, prop) {
      if (typeof prop === 'symbol') return false;
      return artworkRamCache.has(prop);
    },
    ownKeys() {
      return artworkRamCache.keys();
    },
    getOwnPropertyDescriptor(_target, prop) {
      if (typeof prop === 'symbol' || !artworkRamCache.has(prop)) return undefined;
      return {
        enumerable: true,
        configurable: true,
        value: artworkRamCache.get(prop),
      };
    },
  },
);

// Pure RAM stores for catalog metadata & custom dub overrides (NOT stored in PostgreSQL)
const ramStore = {
  animes: [],
  episodeDubs: [],
  artworkCache: artworkCacheProxy,
  // Used ONLY when DATABASE_URL is absent (unit tests / offline dev)
  fallbackUsers: [],
  fallbackLibrary: [],
  fallbackNotifications: [],
  fallbackReports: [],
  fallbackTransactions: [],
};

function getDatabaseUrl() {
  return String(process.env.DATABASE_URL || '').trim();
}

function isPostgresConfigured() {
  return getDatabaseUrl().length > 0;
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
  if (!urlStr) return 'not-configured';
  try {
    const parsed = new URL(urlStr);
    const host = parsed.hostname || 'localhost';
    const port = parsed.port || '5432';
    const dbName = String(parsed.pathname || '/postgres').replace(/^\/+/, '') || 'postgres';
    return `${host}:${port}/${dbName}`;
  } catch (_) {
    return 'postgresql';
  }
}

let pool = null;
let dbConnected = false;
let lastDbError = null;
let ramQueue = Promise.resolve();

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
    connectionTimeoutMillis: 8000,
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

function toIsoDate(val) {
  if (!val) return new Date().toISOString();
  const d = new Date(val);
  return Number.isNaN(d.getTime()) ? new Date().toISOString() : d.toISOString();
}

function toSafeInt(val, fallback = 0) {
  const n = Number(val);
  return Number.isFinite(n) ? Math.round(n) : fallback;
}

/**
 * Strictly 4 lightweight PostgreSQL tables:
 *   1) users
 *   2) user_library (unified bookmarks + watch history, FK -> users(id) ON DELETE CASCADE)
 *   3) notifications
 *   4) video_reports
 * ZERO app_kv, ZERO animes, ZERO analytics_events tables!
 */
async function createTablesAndIndexes(client) {
  await client.query(`
    CREATE TABLE IF NOT EXISTS users (
      id TEXT PRIMARY KEY,
      name TEXT NOT NULL,
      email TEXT UNIQUE NOT NULL,
      password_hash TEXT,
      password_salt TEXT,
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
    ALTER TABLE users ADD COLUMN IF NOT EXISTS has_subscription BOOLEAN DEFAULT FALSE;
    ALTER TABLE users ADD COLUMN IF NOT EXISTS plan TEXT DEFAULT 'free';
    ALTER TABLE users ADD COLUMN IF NOT EXISTS plan_started_at TIMESTAMPTZ;
    ALTER TABLE users ADD COLUMN IF NOT EXISTS plan_expires_at TIMESTAMPTZ;
    ALTER TABLE users ADD COLUMN IF NOT EXISTS plan_auto_renew BOOLEAN DEFAULT FALSE;
    ALTER TABLE users ADD COLUMN IF NOT EXISTS ai_requests_today INTEGER DEFAULT 0;
    ALTER TABLE users ADD COLUMN IF NOT EXISTS ai_requests_date TEXT DEFAULT '';
    ALTER TABLE users ADD COLUMN IF NOT EXISTS read_notification_ids JSONB DEFAULT '[]'::jsonb;
    ALTER TABLE users ADD COLUMN IF NOT EXISTS deleted_notification_ids JSONB DEFAULT '[]'::jsonb;
  `);

  await client.query(`
    CREATE TABLE IF NOT EXISTS user_library (
      id SERIAL PRIMARY KEY,
      user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      anime_id TEXT NOT NULL,
      title TEXT,
      poster_url TEXT,
      is_saved BOOLEAN DEFAULT FALSE,
      episode INTEGER DEFAULT 1,
      position_seconds INTEGER DEFAULT 0,
      duration_seconds INTEGER DEFAULT 0,
      voiceover TEXT DEFAULT 'AniLibria',
      watched_episodes JSONB DEFAULT '[]'::jsonb,
      watch_status TEXT DEFAULT 'watching',
      updated_at TIMESTAMPTZ DEFAULT NOW(),
      UNIQUE(user_id, anime_id)
    );
  `);

  await client.query(`
    ALTER TABLE user_library ADD COLUMN IF NOT EXISTS watch_status TEXT DEFAULT 'watching';
  `);

  await client.query(`
    CREATE TABLE IF NOT EXISTS subscription_transactions (
      id SERIAL PRIMARY KEY,
      user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      user_email TEXT NOT NULL,
      plan TEXT NOT NULL,
      billing_cycle TEXT DEFAULT 'monthly',
      amount_kzt INTEGER DEFAULT 0,
      receipt_code TEXT NOT NULL,
      status TEXT DEFAULT 'completed',
      is_demo BOOLEAN DEFAULT TRUE,
      created_at TIMESTAMPTZ DEFAULT NOW()
    );
    CREATE INDEX IF NOT EXISTS idx_sub_tx_user_created
      ON subscription_transactions (user_id, created_at DESC);
  `);

  await client.query(`
    CREATE TABLE IF NOT EXISTS notifications (
      id SERIAL PRIMARY KEY,
      title_kk TEXT NOT NULL,
      title_ru TEXT,
      title_en TEXT,
      body_kk TEXT,
      body_ru TEXT,
      body_en TEXT,
      anime_id TEXT,
      created_at TIMESTAMPTZ DEFAULT NOW()
    );
  `);

  await client.query(`
    CREATE TABLE IF NOT EXISTS video_reports (
      id SERIAL PRIMARY KEY,
      user_id TEXT,
      user_email TEXT,
      anime_id TEXT NOT NULL,
      anime_title TEXT,
      episode INTEGER DEFAULT 1,
      voiceover TEXT,
      reason TEXT,
      status TEXT DEFAULT 'open',
      created_at TIMESTAMPTZ DEFAULT NOW()
    );
  `);

  await client.query(`
    CREATE INDEX IF NOT EXISTS idx_users_email ON users (LOWER(email));
    CREATE INDEX IF NOT EXISTS idx_user_library_user_saved ON user_library (user_id, is_saved);
    CREATE INDEX IF NOT EXISTS idx_user_library_user_updated ON user_library (user_id, updated_at DESC);
    CREATE INDEX IF NOT EXISTS idx_notifications_created_at ON notifications (created_at DESC);
    CREATE INDEX IF NOT EXISTS idx_video_reports_status_created ON video_reports (status, created_at DESC);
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
    authProvider: 'email',
    avatarUrl: String(row.avatar_url || ''),
    language: String(row.language || 'kk'),
    favoriteGenres: genres,
    kodikEnabled: Boolean(row.kodik_enabled),
    isBanned: Boolean(row.is_banned),
    role: String(row.role || 'user'),
    plan: String(row.plan || 'free').toLowerCase(),
    hasSubscription:
      row.has_subscription != null
        ? Boolean(row.has_subscription)
        : String(row.plan || 'free').toLowerCase() !== 'free',
    planStartedAt: row.plan_started_at
      ? new Date(row.plan_started_at).toISOString()
      : null,
    planExpiresAt: row.plan_expires_at ? new Date(row.plan_expires_at).toISOString() : null,
    planAutoRenew: Boolean(row.plan_auto_renew),
    aiRequestsToday: Number(row.ai_requests_today || 0),
    aiRequestsDate: String(row.ai_requests_date || ''),
    readNotificationIds: Array.isArray(row.read_notification_ids)
      ? row.read_notification_ids
      : [],
    deletedNotificationIds: Array.isArray(row.deleted_notification_ids)
      ? row.deleted_notification_ids
      : [],
    createdAt: row.created_at ? new Date(row.created_at).toISOString() : new Date().toISOString(),
    lastLoginAt: row.last_login_at
      ? new Date(row.last_login_at).toISOString()
      : new Date().toISOString(),
  };
}

function mapLibraryRowToBookmark(row, userEmail = '') {
  return {
    id: String(row.anime_id),
    animeId: String(row.anime_id),
    userId: String(row.user_id),
    userEmail: String(userEmail || ''),
    title: String(row.title || ''),
    posterUrl: String(row.poster_url || ''),
    status: 'saved',
    watchStatus: String(row.watch_status || 'planned'),
    savedAt: row.updated_at ? new Date(row.updated_at).toISOString() : new Date().toISOString(),
    createdAt: row.updated_at ? new Date(row.updated_at).toISOString() : new Date().toISOString(),
  };
}

function mapLibraryRowToHistory(row, userEmail = '') {
  const watchedEpisodes = Array.isArray(row.watched_episodes) ? row.watched_episodes : [];
  const watchStatus = String(row.watch_status || 'watching');
  return {
    animeId: String(row.anime_id),
    userId: String(row.user_id),
    userEmail: String(userEmail || ''),
    title: String(row.title || ''),
    posterUrl: String(row.poster_url || ''),
    episode: Number(row.episode || 1),
    episodeNumber: Number(row.episode || 1),
    positionSeconds: Number(row.position_seconds || 0),
    durationSeconds: Number(row.duration_seconds || 0),
    voiceover: String(row.voiceover || 'AniLibria'),
    selectedVoiceover: String(row.voiceover || 'AniLibria'),
    watchStatus,
    isCompleted: watchStatus === 'completed',
    watchedEpisodes,
    updatedAt: row.updated_at ? new Date(row.updated_at).toISOString() : new Date().toISOString(),
  };
}

function mapRowToNotification(row) {
  return {
    id: String(row.id),
    dbId: Number(row.id),
    title: String(row.title_kk || row.title_ru || row.title_en || ''),
    titleKk: String(row.title_kk || ''),
    titleRu: row.title_ru || null,
    titleEn: row.title_en || null,
    message: String(row.body_kk || row.body_ru || row.body_en || ''),
    bodyKk: row.body_kk || null,
    bodyRu: row.body_ru || null,
    bodyEn: row.body_en || null,
    animeId: row.anime_id || null,
    createdAt: row.created_at ? new Date(row.created_at).toISOString() : new Date().toISOString(),
  };
}

function mapRowToReport(row) {
  return {
    id: Number(row.id),
    userId: row.user_id || null,
    userEmail: row.user_email || null,
    animeId: String(row.anime_id || ''),
    animeTitle: String(row.anime_title || ''),
    episode: Number(row.episode || 1),
    voiceover: String(row.voiceover || ''),
    reason: String(row.reason || ''),
    status: String(row.status || 'open'),
    createdAt: row.created_at ? new Date(row.created_at).toISOString() : new Date().toISOString(),
  };
}

// ---------------------------------------------------------------------------
// 1. USERS TABLE (DIRECT PARAMETERIZED SQL)
// ---------------------------------------------------------------------------
async function listUsersSql() {
  if (!isPostgresConfigured()) {
    return ramStore.fallbackUsers.slice();
  }
  const activePool = getPool();
  if (!activePool) return [];
  const res = await activePool.query('SELECT * FROM users ORDER BY created_at DESC');
  dbConnected = true;
  lastDbError = null;
  return res.rows.map(mapRowToUser);
}

async function findUserByIdentifierSql({ id, email }) {
  const cleanId = String(id || '').trim();
  const cleanEmail = String(email || '').trim().toLowerCase();
  if (!cleanId && !cleanEmail) return null;

  if (!isPostgresConfigured()) {
    return (
      ramStore.fallbackUsers.find(
        (u) =>
          (cleanEmail && String(u.email || '').toLowerCase() === cleanEmail) ||
          (cleanId && String(u.id || '') === cleanId),
      ) || null
    );
  }

  const activePool = getPool();
  if (!activePool) return null;
  try {
    const res = await activePool.query(
      `
      SELECT * FROM users
      WHERE ($1 <> '' AND LOWER(email) = $1)
         OR ($2 <> '' AND id = $2)
      LIMIT 1
      `,
      [cleanEmail, cleanId],
    );
    dbConnected = true;
    lastDbError = null;
    return res.rows.length > 0 ? mapRowToUser(res.rows[0]) : null;
  } catch (err) {
    dbConnected = false;
    lastDbError = err.message;
    console.error('[Arigato PostgreSQL] findUserByIdentifierSql failed:', err.message);
    return null;
  }
}

async function insertUserDirect(userObj) {
  if (!isPostgresConfigured()) {
    const existing = await findUserByIdentifierSql({ email: userObj.email });
    if (existing) {
      return existing.isBanned ? { banned: true } : { duplicate: true };
    }
    ramStore.fallbackUsers.unshift(userObj);
    return { user: userObj };
  }

  const activePool = getPool();
  if (!activePool) throw new Error('PostgreSQL pool unavailable');

  const id = String(userObj.id || '').trim();
  const email = String(userObj.email || '').trim().toLowerCase();
  const name = String(userObj.name || userObj.username || '').trim();
  const res = await activePool.query(
    `
    INSERT INTO users (
      id, name, email, password_hash, password_salt,
      avatar_url, language, favorite_genres, kodik_enabled,
      is_banned, role, created_at, last_login_at
    )
    VALUES ($1, $2, $3, $4, $5, $6, $7, $8::jsonb, $9, FALSE, $10, $11, $12)
    RETURNING *
    `,
    [
      id,
      name,
      email,
      userObj.passwordHash || null,
      userObj.passwordSalt || null,
      String(userObj.avatarUrl || ''),
      String(userObj.language || 'kk'),
      JSON.stringify(Array.isArray(userObj.favoriteGenres) ? userObj.favoriteGenres : []),
      userObj.kodikEnabled !== false,
      String(userObj.role || 'user'),
      toIsoDate(userObj.createdAt),
      toIsoDate(userObj.lastLoginAt),
    ],
  );
  dbConnected = true;
  lastDbError = null;
  return { user: mapRowToUser(res.rows[0]) };
}

async function updateUserLastLoginSql(userId) {
  const cleanId = String(userId || '').trim();
  if (!cleanId) return null;

  if (!isPostgresConfigured()) {
    const idx = ramStore.fallbackUsers.findIndex((u) => u.id === cleanId);
    if (idx < 0) return null;
    ramStore.fallbackUsers[idx] = {
      ...ramStore.fallbackUsers[idx],
      lastLoginAt: new Date().toISOString(),
    };
    return ramStore.fallbackUsers[idx];
  }

  const activePool = getPool();
  if (!activePool) return null;
  const res = await activePool.query(
    `UPDATE users SET last_login_at = NOW() WHERE id = $1 RETURNING *`,
    [cleanId],
  );
  dbConnected = true;
  lastDbError = null;
  return res.rows.length > 0 ? mapRowToUser(res.rows[0]) : null;
}

async function updateUserProfileDirect({
  id,
  email,
  name,
  hasAvatar = false,
  avatarUrl = '',
  language = '',
  favoriteGenres = null,
  kodikEnabled = null,
}) {
  const cleanId = String(id || '').trim();
  const cleanEmail = String(email || '').trim().toLowerCase();

  const existing = await findUserByIdentifierSql({ id: cleanId, email: cleanEmail });
  if (!existing) return { notFound: true };
  if (existing.isBanned === true) return { banned: true };

  const nextName = name && !name.includes('@') ? name : existing.name;
  const nextAvatar = hasAvatar ? avatarUrl : existing.avatarUrl;
  const nextLang = ['kk', 'ru', 'en'].includes(language) ? language : existing.language;
  const nextGenres = Array.isArray(favoriteGenres) ? favoriteGenres : existing.favoriteGenres;
  const nextKodik =
    typeof kodikEnabled === 'boolean' ? kodikEnabled : Boolean(existing.kodikEnabled);

  if (!isPostgresConfigured()) {
    const updated = {
      ...existing,
      name: nextName,
      username: nextName,
      avatarUrl: nextAvatar,
      language: nextLang,
      favoriteGenres: nextGenres,
      kodikEnabled: nextKodik,
    };
    const idx = ramStore.fallbackUsers.findIndex((u) => u.id === existing.id);
    if (idx >= 0) ramStore.fallbackUsers[idx] = updated;
    return { user: updated };
  }

  const activePool = getPool();
  if (!activePool) throw new Error('PostgreSQL pool unavailable');
  const res = await activePool.query(
    `
    UPDATE users
    SET
      name = $2,
      avatar_url = $3,
      language = $4,
      favorite_genres = $5::jsonb,
      kodik_enabled = $6
    WHERE id = $1
    RETURNING *
    `,
    [
      existing.id,
      nextName,
      nextAvatar,
      nextLang,
      JSON.stringify(Array.isArray(nextGenres) ? nextGenres : []),
      nextKodik,
    ],
  );
  dbConnected = true;
  lastDbError = null;
  return { user: res.rows.length > 0 ? mapRowToUser(res.rows[0]) : existing };
}

async function setUserBanStatusSql(identifier, explicitBan = null) {
  const clean = String(identifier || '').trim();
  if (!clean) return null;
  const existing = await findUserByIdentifierSql({ id: clean, email: clean });
  if (!existing) return null;
  const nextBanned = typeof explicitBan === 'boolean' ? explicitBan : !Boolean(existing.isBanned);

  if (!isPostgresConfigured()) {
    const updated = { ...existing, isBanned: nextBanned };
    const idx = ramStore.fallbackUsers.findIndex((u) => u.id === existing.id);
    if (idx >= 0) ramStore.fallbackUsers[idx] = updated;
    return updated;
  }

  const activePool = getPool();
  if (!activePool) throw new Error('PostgreSQL pool unavailable');
  const res = await activePool.query(
    `UPDATE users SET is_banned = $2 WHERE id = $1 RETURNING *`,
    [existing.id, nextBanned],
  );
  dbConnected = true;
  lastDbError = null;
  return res.rows.length > 0 ? mapRowToUser(res.rows[0]) : null;
}

// ---------------------------------------------------------------------------
// 2. USER_LIBRARY TABLE (UNIFIED BOOKMARKS + WATCH HISTORY, STRICT user_id FK)
// ---------------------------------------------------------------------------
async function resolveAuthenticatedUserSql(identity) {
  if (!identity) return null;
  const email = String(identity.email || '').trim().toLowerCase();
  const id = String(identity.id || '').trim();
  if (!email && !id) return null;
  return findUserByIdentifierSql({ id, email });
}

async function getUserSavedLibrarySql(user) {
  if (!user || !user.id) return [];

  if (!isPostgresConfigured()) {
    return ramStore.fallbackLibrary
      .filter((r) => r.user_id === user.id && r.is_saved === true)
      .map((r) => mapLibraryRowToBookmark(r, user.email));
  }

  const activePool = getPool();
  if (!activePool) return [];
  const res = await activePool.query(
    `
    SELECT * FROM user_library
    WHERE user_id = $1 AND is_saved = TRUE
    ORDER BY updated_at DESC
    `,
    [user.id],
  );
  dbConnected = true;
  lastDbError = null;
  return res.rows.map((r) => mapLibraryRowToBookmark(r, user.email));
}

async function upsertUserBookmarkSql(user, item) {
  if (!user || !user.id) return null;
  const animeId = String(item.animeId || item.id || '').trim();
  if (!animeId) return null;
  const title = String(item.title || `Anime #${animeId}`).trim();
  const posterUrl = String(item.posterUrl || '').trim();

  if (!isPostgresConfigured()) {
    const idx = ramStore.fallbackLibrary.findIndex(
      (r) => r.user_id === user.id && r.anime_id === animeId,
    );
    const now = new Date().toISOString();
    if (idx >= 0) {
      ramStore.fallbackLibrary[idx] = {
        ...ramStore.fallbackLibrary[idx],
        title: title || ramStore.fallbackLibrary[idx].title,
        poster_url: posterUrl || ramStore.fallbackLibrary[idx].poster_url,
        is_saved: true,
        updated_at: now,
      };
      return mapLibraryRowToBookmark(ramStore.fallbackLibrary[idx], user.email);
    }
    const row = {
      user_id: user.id,
      anime_id: animeId,
      title,
      poster_url: posterUrl,
      is_saved: true,
      episode: 1,
      position_seconds: 0,
      duration_seconds: 0,
      voiceover: 'AniLibria',
      watched_episodes: [],
      updated_at: now,
    };
    ramStore.fallbackLibrary.unshift(row);
    return mapLibraryRowToBookmark(row, user.email);
  }

  const activePool = getPool();
  if (!activePool) throw new Error('PostgreSQL pool unavailable');
  const res = await activePool.query(
    `
    INSERT INTO user_library (user_id, anime_id, title, poster_url, is_saved, updated_at)
    VALUES ($1, $2, $3, $4, TRUE, NOW())
    ON CONFLICT (user_id, anime_id) DO UPDATE SET
      is_saved = TRUE,
      title = COALESCE(NULLIF(EXCLUDED.title, ''), user_library.title),
      poster_url = COALESCE(NULLIF(EXCLUDED.poster_url, ''), user_library.poster_url),
      updated_at = NOW()
    RETURNING *
    `,
    [user.id, animeId, title, posterUrl],
  );
  dbConnected = true;
  lastDbError = null;
  return res.rows.length > 0 ? mapLibraryRowToBookmark(res.rows[0], user.email) : null;
}

async function toggleUserBookmarkSql(user, item, explicitTarget) {
  if (!user || !user.id) return { isSaved: false, count: 0 };
  const animeId = String(item.animeId || item.id || '').trim();
  if (!animeId) return { isSaved: false, count: 0 };
  const title = String(item.title || `Anime #${animeId}`).trim();
  const posterUrl = String(item.posterUrl || '').trim();

  if (!isPostgresConfigured()) {
    const idx = ramStore.fallbackLibrary.findIndex(
      (r) => r.user_id === user.id && r.anime_id === animeId,
    );
    const existing = idx >= 0 ? ramStore.fallbackLibrary[idx] : null;
    const nextSaved =
      typeof explicitTarget === 'boolean' ? explicitTarget : !(existing?.is_saved === true);

    if (!nextSaved) {
      if (existing) {
        if (Number(existing.position_seconds || 0) <= 0 && (!existing.watched_episodes || existing.watched_episodes.length === 0)) {
          ramStore.fallbackLibrary.splice(idx, 1);
        } else {
          ramStore.fallbackLibrary[idx] = { ...existing, is_saved: false };
        }
      }
      const cnt = ramStore.fallbackLibrary.filter(
        (r) => r.user_id === user.id && r.is_saved === true,
      ).length;
      return { isSaved: false, count: cnt };
    }
    const saved = await upsertUserBookmarkSql(user, item);
    const cnt = ramStore.fallbackLibrary.filter(
      (r) => r.user_id === user.id && r.is_saved === true,
    ).length;
    return { isSaved: true, count: cnt, item: saved };
  }

  const activePool = getPool();
  if (!activePool) throw new Error('PostgreSQL pool unavailable');

  const existingRes = await activePool.query(
    `SELECT * FROM user_library WHERE user_id = $1 AND anime_id = $2 LIMIT 1`,
    [user.id, animeId],
  );
  const existing = existingRes.rows[0] || null;
  const nextSaved =
    typeof explicitTarget === 'boolean' ? explicitTarget : !(existing?.is_saved === true);

  let savedBookmark = null;
  if (!nextSaved) {
    if (existing) {
      const pos = Number(existing.position_seconds || 0);
      const watchedCount = Array.isArray(existing.watched_episodes)
        ? existing.watched_episodes.length
        : 0;
      if (pos <= 0 && watchedCount === 0) {
        await activePool.query(
          `DELETE FROM user_library WHERE user_id = $1 AND anime_id = $2`,
          [user.id, animeId],
        );
      } else {
        await activePool.query(
          `UPDATE user_library SET is_saved = FALSE, updated_at = NOW() WHERE user_id = $1 AND anime_id = $2`,
          [user.id, animeId],
        );
      }
    }
  } else {
    savedBookmark = await upsertUserBookmarkSql(user, { animeId, title, posterUrl });
  }

  const countRes = await activePool.query(
    `SELECT COUNT(*)::int AS cnt FROM user_library WHERE user_id = $1 AND is_saved = TRUE`,
    [user.id],
  );
  dbConnected = true;
  lastDbError = null;
  return {
    isSaved: nextSaved,
    count: Number(countRes.rows[0]?.cnt || 0),
    ...(savedBookmark ? { item: savedBookmark } : {}),
  };
}

async function deleteUserBookmarkSql(user, animeId) {
  if (!user || !user.id) return false;
  const cleanAnimeId = String(animeId || '').trim();
  if (!cleanAnimeId) return false;

  if (!isPostgresConfigured()) {
    const idx = ramStore.fallbackLibrary.findIndex(
      (r) => r.user_id === user.id && r.anime_id === cleanAnimeId && r.is_saved === true,
    );
    if (idx < 0) return false;
    const row = ramStore.fallbackLibrary[idx];
    if (Number(row.position_seconds || 0) <= 0) {
      ramStore.fallbackLibrary.splice(idx, 1);
    } else {
      ramStore.fallbackLibrary[idx] = { ...row, is_saved: false };
    }
    return true;
  }

  const activePool = getPool();
  if (!activePool) return false;
  const existingRes = await activePool.query(
    `SELECT position_seconds, watched_episodes FROM user_library WHERE user_id = $1 AND anime_id = $2 AND is_saved = TRUE LIMIT 1`,
    [user.id, cleanAnimeId],
  );
  if (existingRes.rows.length === 0) return false;
  const row = existingRes.rows[0];
  const watchedCount = Array.isArray(row.watched_episodes) ? row.watched_episodes.length : 0;
  if (Number(row.position_seconds || 0) <= 0 && watchedCount === 0) {
    await activePool.query(
      `DELETE FROM user_library WHERE user_id = $1 AND anime_id = $2`,
      [user.id, cleanAnimeId],
    );
  } else {
    await activePool.query(
      `UPDATE user_library SET is_saved = FALSE, updated_at = NOW() WHERE user_id = $1 AND anime_id = $2`,
      [user.id, cleanAnimeId],
    );
  }
  return true;
}

async function clearUserBookmarksSql(user) {
  if (!user || !user.id) return 0;

  if (!isPostgresConfigured()) {
    ramStore.fallbackLibrary = ramStore.fallbackLibrary
      .map((r) => (r.user_id === user.id ? { ...r, is_saved: false } : r))
      .filter((r) => r.user_id !== user.id || Number(r.position_seconds || 0) > 0);
    return 1;
  }

  const activePool = getPool();
  if (!activePool) return 0;
  await activePool.query(
    `UPDATE user_library SET is_saved = FALSE WHERE user_id = $1 AND is_saved = TRUE`,
    [user.id],
  );
  const delRes = await activePool.query(
    `DELETE FROM user_library WHERE user_id = $1 AND is_saved = FALSE AND position_seconds <= 0 AND jsonb_array_length(COALESCE(watched_episodes, '[]'::jsonb)) = 0`,
    [user.id],
  );
  return delRes.rowCount || 0;
}

async function getUserHistoryLibrarySql(user) {
  if (!user || !user.id) return [];

  if (!isPostgresConfigured()) {
    return ramStore.fallbackLibrary
      .filter(
        (r) =>
          r.user_id === user.id &&
          (Number(r.position_seconds || 0) > 0 ||
            (Array.isArray(r.watched_episodes) && r.watched_episodes.length > 0)),
      )
      .sort((a, b) => String(b.updated_at || '').localeCompare(String(a.updated_at || '')))
      .map((r) => mapLibraryRowToHistory(r, user.email));
  }

  const activePool = getPool();
  if (!activePool) return [];
  const res = await activePool.query(
    `
    SELECT * FROM user_library
    WHERE user_id = $1
      AND (position_seconds > 0 OR jsonb_array_length(COALESCE(watched_episodes, '[]'::jsonb)) > 0)
    ORDER BY updated_at DESC
    `,
    [user.id],
  );
  dbConnected = true;
  lastDbError = null;
  return res.rows.map((r) => mapLibraryRowToHistory(r, user.email));
}

/**
 * Pure 5-minute completion rule (shared across Series & Movies):
 * - Normal episode/movie (duration >= 420s / 7 min): completed when remaining <= 300s (5 min).
 * - Short OVA/special (< 420s): completed when >= 85% watched.
 * When completed: positionSeconds resets to 0, episode is added to watchedEpisodes,
 * movies or last episode transition watchStatus -> 'completed', otherwise episode advances to next.
 */
function evaluateWatchProgress({
  episodeNumber,
  positionSeconds,
  durationSeconds,
  totalEpisodes = 0,
  isMovie = false,
  existingWatched = [],
  existingWatchStatus = 'watching',
}) {
  const ep = Math.max(1, toSafeInt(episodeNumber, 1));
  const pos = Math.max(0, toSafeInt(positionSeconds, 0));
  const dur = Math.max(0, toSafeInt(durationSeconds, 0));
  const total = Math.max(0, toSafeInt(totalEpisodes, 0));
  const movieFlag = Boolean(isMovie) || total === 1;

  const watchedSet = new Set(
    (Array.isArray(existingWatched) ? existingWatched : [])
      .map((n) => Number(n))
      .filter((n) => Number.isFinite(n) && n > 0),
  );

  let isEpisodeCompleted = false;
  if (dur >= 420) {
    const remaining = Math.max(0, dur - pos);
    isEpisodeCompleted = remaining <= 300;
  } else if (dur > 0) {
    isEpisodeCompleted = pos / dur >= 0.85;
  }

  let nextEpisode = ep;
  let nextPosition = pos;
  let nextWatchStatus = existingWatchStatus || 'watching';

  if (isEpisodeCompleted) {
    watchedSet.add(ep);
    nextPosition = 0; // Never persist old timestamp on completed episode/movie
    if (movieFlag || (total > 0 && ep >= total)) {
      nextWatchStatus = 'completed';
      nextEpisode = ep;
    } else {
      nextEpisode = ep + 1;
      if (nextWatchStatus !== 'completed') {
        nextWatchStatus = 'watching';
      }
    }
  } else if (pos > 0 && nextWatchStatus === 'planned') {
    nextWatchStatus = 'watching';
  }

  const sortedWatched = Array.from(watchedSet).sort((a, b) => a - b);
  return {
    isEpisodeCompleted,
    episode: nextEpisode,
    positionSeconds: nextPosition,
    durationSeconds: dur,
    watchStatus: nextWatchStatus,
    watchedEpisodes: sortedWatched,
  };
}

/**
 * Upserts watch progress into `user_library` (ON CONFLICT (user_id, anime_id) DO UPDATE).
 * Applies the 5-minute completion rule and throttles SQL writes when delta < 15s.
 */
async function upsertUserHistorySql(user, payload) {
  if (!user || !user.id) return null;
  const animeId = String(payload.animeId || payload.id || '').trim();
  if (!animeId) return null;

  const episodeNumber = Math.max(1, toSafeInt(payload.episodeNumber ?? payload.episode, 1));
  const positionSeconds = Math.max(0, toSafeInt(payload.positionSeconds, 0));
  const durationSeconds = Math.max(0, toSafeInt(payload.durationSeconds, 0));
  const totalEpisodes = Math.max(0, toSafeInt(payload.totalEpisodes ?? payload.episodes, 0));
  const isMovie =
    Boolean(payload.isMovie) ||
    String(payload.format || '').toUpperCase() === 'MOVIE';
  const voiceover = String(
    payload.selectedVoiceover || payload.voiceover || 'AniLibria',
  ).trim();
  const title = String(payload.title || '').trim();
  const posterUrl = String(payload.posterUrl || '').trim();

  if (!isPostgresConfigured()) {
    const idx = ramStore.fallbackLibrary.findIndex(
      (r) => r.user_id === user.id && r.anime_id === animeId,
    );
    const existing = idx >= 0 ? ramStore.fallbackLibrary[idx] : null;
    const mergedInitialWatched = [
      ...(Array.isArray(existing?.watched_episodes) ? existing.watched_episodes : []),
      ...(Array.isArray(payload.watchedEpisodes) ? payload.watchedEpisodes : []),
    ];
    const evalRes = evaluateWatchProgress({
      episodeNumber,
      positionSeconds,
      durationSeconds,
      totalEpisodes,
      isMovie,
      existingWatched: mergedInitialWatched,
      existingWatchStatus: existing?.watch_status || 'watching',
    });

    if (
      existing &&
      !evalRes.isEpisodeCompleted &&
      Number(existing.episode || 1) === evalRes.episode &&
      String(existing.voiceover || '') === voiceover &&
      evalRes.watchedEpisodes.length === (existing.watched_episodes || []).length &&
      Math.abs(evalRes.positionSeconds - Number(existing.position_seconds || 0)) < 15
    ) {
      return mapLibraryRowToHistory(existing, user.email);
    }
    const nextRow = {
      user_id: user.id,
      anime_id: animeId,
      title: title || existing?.title || `Anime #${animeId}`,
      poster_url: posterUrl || existing?.poster_url || '',
      is_saved: Boolean(existing?.is_saved),
      watch_status: evalRes.watchStatus,
      episode: evalRes.episode,
      position_seconds: evalRes.positionSeconds,
      duration_seconds:
        evalRes.durationSeconds > 0
          ? evalRes.durationSeconds
          : Number(existing?.duration_seconds || 0),
      voiceover,
      watched_episodes: evalRes.watchedEpisodes,
      updated_at: new Date().toISOString(),
    };
    if (idx >= 0) ramStore.fallbackLibrary[idx] = nextRow;
    else ramStore.fallbackLibrary.unshift(nextRow);
    return mapLibraryRowToHistory(nextRow, user.email);
  }

  const activePool = getPool();
  if (!activePool) throw new Error('PostgreSQL pool unavailable');

  const existingRes = await activePool.query(
    `SELECT * FROM user_library WHERE user_id = $1 AND anime_id = $2 LIMIT 1`,
    [user.id, animeId],
  );
  const existing = existingRes.rows[0] || null;
  const existingWatched = Array.isArray(existing?.watched_episodes)
    ? existing.watched_episodes
    : [];
  const mergedInitialWatched = [
    ...existingWatched,
    ...(Array.isArray(payload.watchedEpisodes) ? payload.watchedEpisodes : []),
  ];

  const evalRes = evaluateWatchProgress({
    episodeNumber,
    positionSeconds,
    durationSeconds,
    totalEpisodes,
    isMovie,
    existingWatched: mergedInitialWatched,
    existingWatchStatus: existing?.watch_status || 'watching',
  });

  // 15-second throttle: skip redundant SQL UPDATE when not completed and delta < 15s
  if (
    existing &&
    !evalRes.isEpisodeCompleted &&
    Number(existing.episode || 1) === evalRes.episode &&
    String(existing.voiceover || 'AniLibria') === voiceover &&
    evalRes.watchedEpisodes.length === existingWatched.length &&
    String(existing.watch_status || 'watching') === evalRes.watchStatus &&
    Math.abs(evalRes.positionSeconds - Number(existing.position_seconds || 0)) < 15
  ) {
    return mapLibraryRowToHistory(existing, user.email);
  }

  const res = await activePool.query(
    `
    INSERT INTO user_library (
      user_id, anime_id, title, poster_url, is_saved, watch_status,
      episode, position_seconds, duration_seconds, voiceover, watched_episodes, updated_at
    )
    VALUES ($1, $2, $3, $4, FALSE, $5, $6, $7, $8, $9, $10::jsonb, NOW())
    ON CONFLICT (user_id, anime_id) DO UPDATE SET
      title = COALESCE(NULLIF(EXCLUDED.title, ''), user_library.title),
      poster_url = COALESCE(NULLIF(EXCLUDED.poster_url, ''), user_library.poster_url),
      watch_status = EXCLUDED.watch_status,
      episode = EXCLUDED.episode,
      position_seconds = EXCLUDED.position_seconds,
      duration_seconds = CASE
        WHEN EXCLUDED.duration_seconds > 0 THEN EXCLUDED.duration_seconds
        ELSE user_library.duration_seconds
      END,
      voiceover = EXCLUDED.voiceover,
      watched_episodes = EXCLUDED.watched_episodes,
      updated_at = NOW()
    RETURNING *
    `,
    [
      user.id,
      animeId,
      title || existing?.title || `Anime #${animeId}`,
      posterUrl || existing?.poster_url || '',
      evalRes.watchStatus,
      evalRes.episode,
      evalRes.positionSeconds,
      evalRes.durationSeconds,
      voiceover,
      JSON.stringify(evalRes.watchedEpisodes),
    ],
  );
  dbConnected = true;
  lastDbError = null;
  return res.rows.length > 0 ? mapLibraryRowToHistory(res.rows[0], user.email) : null;
}

/**
 * Manually toggles an episode's watched checkmark (✓) in user_library.watched_episodes.
 */
async function toggleEpisodeWatchedSql(user, { animeId, episodeNumber, title = '', posterUrl = '', totalEpisodes = 0, isMovie = false }) {
  if (!user || !user.id) return null;
  const cleanAnimeId = String(animeId || '').trim();
  const ep = Math.max(1, toSafeInt(episodeNumber, 1));
  if (!cleanAnimeId) return null;

  if (!isPostgresConfigured()) {
    const idx = ramStore.fallbackLibrary.findIndex(
      (r) => r.user_id === user.id && r.anime_id === cleanAnimeId,
    );
    const existing = idx >= 0 ? ramStore.fallbackLibrary[idx] : null;
    const set = new Set((existing?.watched_episodes || []).map((n) => Number(n)).filter((n) => n > 0));
    let isNowWatched;
    if (set.has(ep)) {
      set.delete(ep);
      isNowWatched = false;
    } else {
      set.add(ep);
      isNowWatched = true;
    }
    const sorted = Array.from(set).sort((a, b) => a - b);
    const nextStatus =
      (Boolean(isMovie) || (totalEpisodes > 0 && sorted.length >= totalEpisodes)) && isNowWatched
        ? 'completed'
        : existing?.watch_status || 'watching';
    const nextRow = {
      user_id: user.id,
      anime_id: cleanAnimeId,
      title: title || existing?.title || `Anime #${cleanAnimeId}`,
      poster_url: posterUrl || existing?.poster_url || '',
      is_saved: Boolean(existing?.is_saved),
      watch_status: nextStatus,
      episode: Number(existing?.episode || ep),
      position_seconds: isNowWatched && Number(existing?.episode || ep) === ep ? 0 : Number(existing?.position_seconds || 0),
      duration_seconds: Number(existing?.duration_seconds || 0),
      voiceover: String(existing?.voiceover || 'AniLibria'),
      watched_episodes: sorted,
      updated_at: new Date().toISOString(),
    };
    if (idx >= 0) ramStore.fallbackLibrary[idx] = nextRow;
    else ramStore.fallbackLibrary.unshift(nextRow);
    return { isWatched: isNowWatched, entry: mapLibraryRowToHistory(nextRow, user.email) };
  }

  const activePool = getPool();
  if (!activePool) throw new Error('PostgreSQL pool unavailable');
  const existingRes = await activePool.query(
    `SELECT * FROM user_library WHERE user_id = $1 AND anime_id = $2 LIMIT 1`,
    [user.id, cleanAnimeId],
  );
  const existing = existingRes.rows[0] || null;
  const set = new Set(
    (Array.isArray(existing?.watched_episodes) ? existing.watched_episodes : [])
      .map((n) => Number(n))
      .filter((n) => n > 0),
  );
  let isNowWatched;
  if (set.has(ep)) {
    set.delete(ep);
    isNowWatched = false;
  } else {
    set.add(ep);
    isNowWatched = true;
  }
  const sorted = Array.from(set).sort((a, b) => a - b);
  const nextStatus =
    (Boolean(isMovie) || (totalEpisodes > 0 && sorted.length >= totalEpisodes)) && isNowWatched
      ? 'completed'
      : existing?.watch_status || 'watching';
  const nextPos =
    isNowWatched && Number(existing?.episode || ep) === ep
      ? 0
      : Number(existing?.position_seconds || 0);

  const res = await activePool.query(
    `
    INSERT INTO user_library (
      user_id, anime_id, title, poster_url, is_saved, watch_status,
      episode, position_seconds, duration_seconds, voiceover, watched_episodes, updated_at
    )
    VALUES ($1, $2, $3, $4, FALSE, $5, $6, $7, 0, 'AniLibria', $8::jsonb, NOW())
    ON CONFLICT (user_id, anime_id) DO UPDATE SET
      title = COALESCE(NULLIF(EXCLUDED.title, ''), user_library.title),
      poster_url = COALESCE(NULLIF(EXCLUDED.poster_url, ''), user_library.poster_url),
      watch_status = EXCLUDED.watch_status,
      position_seconds = EXCLUDED.position_seconds,
      watched_episodes = EXCLUDED.watched_episodes,
      updated_at = NOW()
    RETURNING *
    `,
    [
      user.id,
      cleanAnimeId,
      title || existing?.title || `Anime #${cleanAnimeId}`,
      posterUrl || existing?.poster_url || '',
      nextStatus,
      Number(existing?.episode || ep),
      nextPos,
      JSON.stringify(sorted),
    ],
  );
  return {
    isWatched: isNowWatched,
    entry: res.rows.length > 0 ? mapLibraryRowToHistory(res.rows[0], user.email) : null,
  };
}

async function deleteUserHistorySql(user, animeId) {
  if (!user || !user.id) return false;
  const cleanAnimeId = String(animeId || '').trim();
  if (!cleanAnimeId) return false;

  if (!isPostgresConfigured()) {
    const idx = ramStore.fallbackLibrary.findIndex(
      (r) => r.user_id === user.id && r.anime_id === cleanAnimeId,
    );
    if (idx < 0) return false;
    if (ramStore.fallbackLibrary[idx].is_saved) {
      ramStore.fallbackLibrary[idx] = {
        ...ramStore.fallbackLibrary[idx],
        position_seconds: 0,
        duration_seconds: 0,
        watched_episodes: [],
      };
    } else {
      ramStore.fallbackLibrary.splice(idx, 1);
    }
    return true;
  }

  const activePool = getPool();
  if (!activePool) return false;
  const existingRes = await activePool.query(
    `SELECT is_saved FROM user_library WHERE user_id = $1 AND anime_id = $2 LIMIT 1`,
    [user.id, cleanAnimeId],
  );
  if (existingRes.rows.length === 0) return false;
  if (existingRes.rows[0].is_saved === true) {
    await activePool.query(
      `UPDATE user_library SET position_seconds = 0, duration_seconds = 0, watched_episodes = '[]'::jsonb, updated_at = NOW() WHERE user_id = $1 AND anime_id = $2`,
      [user.id, cleanAnimeId],
    );
  } else {
    await activePool.query(
      `DELETE FROM user_library WHERE user_id = $1 AND anime_id = $2`,
      [user.id, cleanAnimeId],
    );
  }
  return true;
}

async function clearUserHistorySql(user) {
  if (!user || !user.id) return 0;

  if (!isPostgresConfigured()) {
    ramStore.fallbackLibrary = ramStore.fallbackLibrary
      .map((r) =>
        r.user_id === user.id
          ? { ...r, position_seconds: 0, duration_seconds: 0, watched_episodes: [] }
          : r,
      )
      .filter((r) => r.user_id !== user.id || r.is_saved === true);
    return 1;
  }

  const activePool = getPool();
  if (!activePool) return 0;
  await activePool.query(
    `UPDATE user_library SET position_seconds = 0, duration_seconds = 0, watched_episodes = '[]'::jsonb WHERE user_id = $1`,
    [user.id],
  );
  const delRes = await activePool.query(
    `DELETE FROM user_library WHERE user_id = $1 AND is_saved = FALSE`,
    [user.id],
  );
  return delRes.rowCount || 0;
}

// ---------------------------------------------------------------------------
// 3. NOTIFICATIONS TABLE (DIRECT PARAMETERIZED SQL)
// ---------------------------------------------------------------------------
async function listNotificationsSql() {
  if (!isPostgresConfigured()) {
    return ramStore.fallbackNotifications.slice();
  }
  const activePool = getPool();
  if (!activePool) return [];
  const res = await activePool.query(
    `SELECT * FROM notifications ORDER BY created_at DESC LIMIT 200`,
  );
  dbConnected = true;
  lastDbError = null;
  return res.rows.map(mapRowToNotification);
}

async function createNotificationSql({
  titleKk,
  titleRu = null,
  titleEn = null,
  bodyKk = null,
  bodyRu = null,
  bodyEn = null,
  animeId = null,
}) {
  if (!isPostgresConfigured()) {
    const item = {
      id: String(Date.now()),
      title: titleKk,
      titleKk,
      titleRu,
      titleEn,
      message: bodyKk || '',
      bodyKk,
      bodyRu,
      bodyEn,
      animeId,
      createdAt: new Date().toISOString(),
    };
    ramStore.fallbackNotifications.unshift(item);
    return item;
  }

  const activePool = getPool();
  if (!activePool) throw new Error('PostgreSQL pool unavailable');
  const res = await activePool.query(
    `
    INSERT INTO notifications (title_kk, title_ru, title_en, body_kk, body_ru, body_en, anime_id, created_at)
    VALUES ($1, $2, $3, $4, $5, $6, $7, NOW())
    RETURNING *
    `,
    [titleKk, titleRu, titleEn, bodyKk, bodyRu, bodyEn, animeId],
  );
  dbConnected = true;
  lastDbError = null;
  return mapRowToNotification(res.rows[0]);
}

async function deleteNotificationSql(id) {
  const numId = Number(String(id || '').replace(/^notif_/, ''));
  if (!Number.isInteger(numId) || numId <= 0) return false;

  if (!isPostgresConfigured()) {
    const before = ramStore.fallbackNotifications.length;
    ramStore.fallbackNotifications = ramStore.fallbackNotifications.filter(
      (n) => String(n.id) !== String(id) && Number(n.dbId) !== numId,
    );
    return ramStore.fallbackNotifications.length < before;
  }

  const activePool = getPool();
  if (!activePool) return false;
  const res = await activePool.query(`DELETE FROM notifications WHERE id = $1`, [numId]);
  return (res.rowCount || 0) > 0;
}

// ---------------------------------------------------------------------------
// 4. VIDEO_REPORTS TABLE (DIRECT PARAMETERIZED SQL)
// ---------------------------------------------------------------------------
async function createVideoReportSql({
  userId = null,
  userEmail = null,
  animeId,
  animeTitle = '',
  episode = 1,
  voiceover = '',
  reason = '',
}) {
  const cleanAnimeId = String(animeId || '').trim();
  const cleanEpisode = Math.max(1, toSafeInt(episode, 1));
  const cleanReason = String(reason || '').trim() || 'Видео ойнамайды';

  if (!isPostgresConfigured()) {
    const item = {
      id: ramStore.fallbackReports.length + 1,
      userId: userId || null,
      userEmail: userEmail || null,
      animeId: cleanAnimeId,
      animeTitle: String(animeTitle || '').trim(),
      episode: cleanEpisode,
      voiceover: String(voiceover || '').trim(),
      reason: cleanReason,
      status: 'open',
      createdAt: new Date().toISOString(),
    };
    ramStore.fallbackReports.unshift(item);
    return item;
  }

  const activePool = getPool();
  if (!activePool) throw new Error('PostgreSQL pool unavailable');
  const res = await activePool.query(
    `
    INSERT INTO video_reports (
      user_id, user_email, anime_id, anime_title, episode, voiceover, reason, status, created_at
    )
    VALUES ($1, $2, $3, $4, $5, $6, $7, 'open', NOW())
    RETURNING *
    `,
    [
      userId ? String(userId).trim() : null,
      userEmail ? String(userEmail).trim().toLowerCase() : null,
      cleanAnimeId,
      String(animeTitle || '').trim(),
      cleanEpisode,
      String(voiceover || '').trim(),
      cleanReason,
    ],
  );
  dbConnected = true;
  lastDbError = null;
  return mapRowToReport(res.rows[0]);
}

async function listVideoReportsSql() {
  if (!isPostgresConfigured()) {
    return ramStore.fallbackReports.slice();
  }
  const activePool = getPool();
  if (!activePool) return [];
  const res = await activePool.query(`
    SELECT * FROM video_reports
    ORDER BY CASE WHEN status = 'open' THEN 0 ELSE 1 END, created_at DESC
    LIMIT 200
  `);
  dbConnected = true;
  lastDbError = null;
  return res.rows.map(mapRowToReport);
}

async function updateVideoReportStatusSql(id, status = 'resolved') {
  const numId = Number(id);
  if (!Number.isInteger(numId) || numId <= 0) return null;
  const cleanStatus = ['open', 'resolved'].includes(String(status).toLowerCase())
    ? String(status).toLowerCase()
    : 'resolved';

  if (!isPostgresConfigured()) {
    const idx = ramStore.fallbackReports.findIndex((r) => Number(r.id) === numId);
    if (idx < 0) return null;
    ramStore.fallbackReports[idx] = { ...ramStore.fallbackReports[idx], status: cleanStatus };
    return ramStore.fallbackReports[idx];
  }

  const activePool = getPool();
  if (!activePool) return null;
  const res = await activePool.query(
    `UPDATE video_reports SET status = $2 WHERE id = $1 RETURNING *`,
    [numId, cleanStatus],
  );
  return res.rows.length > 0 ? mapRowToReport(res.rows[0]) : null;
}

async function deleteVideoReportSql(id) {
  const numId = Number(id);
  if (!Number.isInteger(numId) || numId <= 0) return false;

  if (!isPostgresConfigured()) {
    const before = ramStore.fallbackReports.length;
    ramStore.fallbackReports = ramStore.fallbackReports.filter((r) => Number(r.id) !== numId);
    return ramStore.fallbackReports.length < before;
  }

  const activePool = getPool();
  if (!activePool) return false;
  const res = await activePool.query(`DELETE FROM video_reports WHERE id = $1`, [numId]);
  return (res.rowCount || 0) > 0;
}

// ---------------------------------------------------------------------------
// 5. REAL-TIME ADMIN STATS (DIRECT COUNT(*) & GROUP BY ON 4 CORE TABLES ONLY)
// ---------------------------------------------------------------------------
async function getAdminStatsSql(kzMonths) {
  const now = new Date();
  const currentYear = now.getUTCFullYear();

  if (!isPostgresConfigured()) {
    const users = ramStore.fallbackUsers;
    const lib = ramStore.fallbackLibrary;
    const savedCount = lib.filter((r) => r.is_saved).length;
    const watchedCount = lib.filter((r) => Number(r.position_seconds || 0) > 0).length;
    return {
      success: true,
      generatedAt: now.toISOString(),
      overview: {
        totalUsers: users.length,
        activeUsers: users.filter((u) => !u.isBanned).length,
        bannedUsers: users.filter((u) => u.isBanned).length,
        googleUsers: 0,
        emailUsers: users.length,
        dau: 0,
        mau: users.length,
        totalAnimes: ramStore.animes.length,
        totalBookmarks: savedCount,
        totalHistory: watchedCount,
        totalNotifications: ramStore.fallbackNotifications.length,
        totalViews: watchedCount,
        openReports: ramStore.fallbackReports.filter((r) => r.status === 'open').length,
      },
      yearlyTraffic: kzMonths.map((label, idx) => ({
        monthKey: `${currentYear}-${String(idx + 1).padStart(2, '0')}`,
        label,
        visits: 0,
        uniqueUsers: 0,
      })),
      dailyTraffic: Array.from({ length: 14 }, (_, i) => {
        const d = new Date(now.getTime() - (13 - i) * 86400000);
        const key = d.toISOString().slice(0, 10);
        return { dateKey: key, label: key.slice(5), visits: 0, dau: 0 };
      }),
      topViewedAnimes: [],
      topBookmarkedAnimes: [],
      languageBreakdown: [
        { code: 'kk', label: 'Қазақша (KK)', count: 0, percent: 0 },
        { code: 'ru', label: 'Орысша (RU)', count: 0, percent: 0 },
        { code: 'en', label: 'Ағылшынша (EN)', count: 0, percent: 0 },
      ],
      voiceoverBreakdown: [],
      newAnimes: ramStore.animes.slice(0, 12),
      recentNotifications: ramStore.fallbackNotifications.slice(0, 10),
    };
  }

  const activePool = getPool();
  if (!activePool) throw new Error('PostgreSQL pool unavailable');

  const [
    userAggRes,
    libAggRes,
    notifAndReportCountsRes,
    yearlyLibRes,
    yearlyUsersRes,
    dailyLibRes,
    dailyUsersRes,
    topViewedRes,
    topBookmarkedRes,
    voiceoverRes,
    langUsersRes,
    recentNotifsRes,
  ] = await Promise.all([
    activePool.query(`
      SELECT
        COUNT(*)::int AS total_users,
        COUNT(*) FILTER (WHERE is_banned = TRUE)::int AS banned_users,
        COUNT(*) FILTER (WHERE COALESCE(last_login_at, created_at) >= CURRENT_DATE)::int AS dau_users,
        COUNT(*) FILTER (WHERE COALESCE(last_login_at, created_at) >= NOW() - INTERVAL '30 days')::int AS mau_users
      FROM users
    `),
    activePool.query(`
      SELECT
        COUNT(*) FILTER (WHERE is_saved = TRUE)::int AS total_bookmarks,
        COUNT(*) FILTER (WHERE position_seconds > 0 OR jsonb_array_length(COALESCE(watched_episodes, '[]'::jsonb)) > 0)::int AS total_history,
        COUNT(DISTINCT user_id) FILTER (WHERE updated_at >= CURRENT_DATE)::int AS dau_lib,
        COUNT(DISTINCT user_id) FILTER (WHERE updated_at >= NOW() - INTERVAL '30 days')::int AS mau_lib
      FROM user_library
    `),
    activePool.query(`
      SELECT
        (SELECT COUNT(*)::int FROM notifications) AS total_notifications,
        (SELECT COUNT(*)::int FROM video_reports WHERE status = 'open') AS open_reports
    `),
    activePool.query(
      `
      SELECT
        TO_CHAR(updated_at AT TIME ZONE 'UTC', 'YYYY-MM') AS month_key,
        COUNT(*)::int AS visits,
        COUNT(DISTINCT user_id)::int AS unique_users
      FROM user_library
      WHERE EXTRACT(YEAR FROM updated_at AT TIME ZONE 'UTC') = $1
      GROUP BY month_key
      `,
      [currentYear],
    ),
    activePool.query(
      `
      SELECT
        TO_CHAR(COALESCE(last_login_at, created_at) AT TIME ZONE 'UTC', 'YYYY-MM') AS month_key,
        COUNT(*)::int AS logins
      FROM users
      WHERE EXTRACT(YEAR FROM COALESCE(last_login_at, created_at) AT TIME ZONE 'UTC') = $1
      GROUP BY month_key
      `,
      [currentYear],
    ),
    activePool.query(`
      SELECT
        TO_CHAR(updated_at AT TIME ZONE 'UTC', 'YYYY-MM-DD') AS day_key,
        COUNT(*)::int AS visits,
        COUNT(DISTINCT user_id)::int AS dau
      FROM user_library
      WHERE updated_at >= NOW() - INTERVAL '14 days'
      GROUP BY day_key
    `),
    activePool.query(`
      SELECT
        TO_CHAR(COALESCE(last_login_at, created_at) AT TIME ZONE 'UTC', 'YYYY-MM-DD') AS day_key,
        COUNT(*)::int AS dau
      FROM users
      WHERE COALESCE(last_login_at, created_at) >= NOW() - INTERVAL '14 days'
      GROUP BY day_key
    `),
    activePool.query(`
      SELECT
        anime_id AS id,
        COALESCE(NULLIF(MAX(title), ''), 'Anime #' || anime_id) AS title,
        COALESCE(MAX(poster_url), '') AS poster_url,
        COUNT(*) FILTER (WHERE position_seconds > 0 OR jsonb_array_length(COALESCE(watched_episodes, '[]'::jsonb)) > 0)::int AS views,
        COUNT(*) FILTER (WHERE is_saved = TRUE)::int AS bookmark_count
      FROM user_library
      WHERE position_seconds > 0 OR jsonb_array_length(COALESCE(watched_episodes, '[]'::jsonb)) > 0
      GROUP BY anime_id
      ORDER BY views DESC
      LIMIT 10
    `),
    activePool.query(`
      SELECT
        anime_id AS id,
        COALESCE(NULLIF(MAX(title), ''), 'Anime #' || anime_id) AS title,
        COALESCE(MAX(poster_url), '') AS poster_url,
        COUNT(*)::int AS bookmark_count
      FROM user_library
      WHERE is_saved = TRUE
      GROUP BY anime_id
      ORDER BY bookmark_count DESC
      LIMIT 10
    `),
    activePool.query(`
      SELECT
        COALESCE(NULLIF(TRIM(voiceover), ''), 'AniLibria') AS name,
        COUNT(*)::int AS count
      FROM user_library
      WHERE position_seconds > 0 OR jsonb_array_length(COALESCE(watched_episodes, '[]'::jsonb)) > 0
      GROUP BY name
      ORDER BY count DESC
    `),
    activePool.query(`
      SELECT
        LOWER(COALESCE(NULLIF(TRIM(language), ''), 'kk')) AS code,
        COUNT(*)::int AS count
      FROM users
      GROUP BY code
    `),
    activePool.query(`SELECT * FROM notifications ORDER BY created_at DESC LIMIT 10`),
  ]);

  dbConnected = true;
  lastDbError = null;

  const uAgg = userAggRes.rows[0] || {};
  const lAgg = libAggRes.rows[0] || {};
  const nrAgg = notifAndReportCountsRes.rows[0] || {};

  const totalUsers = Number(uAgg.total_users || 0);
  const bannedUsers = Number(uAgg.banned_users || 0);
  const dau = Math.max(Number(uAgg.dau_users || 0), Number(lAgg.dau_lib || 0));
  const mau = Math.max(Number(uAgg.mau_users || 0), Number(lAgg.mau_lib || 0));

  const yearlyLibMap = new Map(yearlyLibRes.rows.map((r) => [r.month_key, r]));
  const yearlyUsersMap = new Map(yearlyUsersRes.rows.map((r) => [r.month_key, Number(r.logins || 0)]));
  const yearlyTraffic = [];
  for (let m = 0; m < 12; m += 1) {
    const key = `${currentYear}-${String(m + 1).padStart(2, '0')}`;
    const w = yearlyLibMap.get(key);
    const logins = yearlyUsersMap.get(key) || 0;
    yearlyTraffic.push({
      monthKey: key,
      label: kzMonths[m],
      visits: Number(w?.visits || 0) + logins,
      uniqueUsers: Math.max(Number(w?.unique_users || 0), logins),
    });
  }

  const dailyLibMap = new Map(dailyLibRes.rows.map((r) => [r.day_key, r]));
  const dailyUsersMap = new Map(dailyUsersRes.rows.map((r) => [r.day_key, Number(r.dau || 0)]));
  const dailyTraffic = [];
  for (let i = 13; i >= 0; i -= 1) {
    const d = new Date(now.getTime() - i * 86400000);
    const key = d.toISOString().slice(0, 10);
    const w = dailyLibMap.get(key);
    const uDau = dailyUsersMap.get(key) || 0;
    dailyTraffic.push({
      dateKey: key,
      label: key.slice(5),
      visits: Number(w?.visits || 0) + uDau,
      dau: Math.max(Number(w?.dau || 0), uDau),
    });
  }

  const topViewedAnimes = topViewedRes.rows.map((r) => ({
    id: String(r.id),
    title: String(r.title || `Anime #${r.id}`),
    englishTitle: String(r.title || `Anime #${r.id}`),
    posterUrl: String(r.poster_url || ''),
    rating: 8.5,
    status: 'TV',
    views: Number(r.views || 0),
    historyWatchers: Number(r.views || 0),
    bookmarkCount: Number(r.bookmark_count || 0),
  }));

  const topBookmarkedAnimes = topBookmarkedRes.rows.map((r) => ({
    id: String(r.id),
    title: String(r.title || `Anime #${r.id}`),
    posterUrl: String(r.poster_url || ''),
    rating: 8.5,
    bookmarkCount: Number(r.bookmark_count || 0),
  }));

  const langTotals = { kk: 0, ru: 0, en: 0 };
  for (const r of langUsersRes.rows) {
    if (r.code === 'kk' || r.code === 'ru' || r.code === 'en') {
      langTotals[r.code] = Number(r.count || 0);
    }
  }
  const langSum = Math.max(1, langTotals.kk + langTotals.ru + langTotals.en);
  const languageBreakdown = [
    { code: 'kk', label: 'Қазақша (KK)', count: langTotals.kk, percent: Math.round((langTotals.kk / langSum) * 100) },
    { code: 'ru', label: 'Орысша (RU)', count: langTotals.ru, percent: Math.round((langTotals.ru / langSum) * 100) },
    { code: 'en', label: 'Ағылшынша (EN)', count: langTotals.en, percent: Math.round((langTotals.en / langSum) * 100) },
  ];

  const voSum = Math.max(
    1,
    voiceoverRes.rows.reduce((acc, r) => acc + Number(r.count || 0), 0),
  );
  const voiceoverBreakdown = voiceoverRes.rows.map((r) => ({
    name: String(r.name || 'AniLibria'),
    count: Number(r.count || 0),
    percent: Math.round((Number(r.count || 0) / voSum) * 100),
  }));

  const totalHistory = Number(lAgg.total_history || 0);

  return {
    success: true,
    generatedAt: now.toISOString(),
    overview: {
      totalUsers,
      activeUsers: Math.max(0, totalUsers - bannedUsers),
      bannedUsers,
      googleUsers: 0,
      emailUsers: totalUsers,
      dau,
      mau,
      totalAnimes: ramStore.animes.length,
      totalBookmarks: Number(lAgg.total_bookmarks || 0),
      totalHistory,
      totalNotifications: Number(nrAgg.total_notifications || 0),
      totalViews: totalHistory,
      openReports: Number(nrAgg.open_reports || 0),
    },
    yearlyTraffic,
    dailyTraffic,
    topViewedAnimes,
    topBookmarkedAnimes,
    languageBreakdown,
    voiceoverBreakdown,
    newAnimes: ramStore.animes.slice(0, 12),
    recentNotifications: recentNotifsRes.rows.map(mapRowToNotification),
  };
}

// ---------------------------------------------------------------------------
// 6. INIT & COMPATIBILITY RAM ADAPTER (ZERO DB WRITES FOR CATALOG/ARTWORK)
// ---------------------------------------------------------------------------
async function initDatabase() {
  const dbUrl = getDatabaseUrl();
  const dbHost = parseDbHost(dbUrl);
  const activePool = getPool();

  if (!activePool) {
    dbConnected = false;
    console.warn('[Arigato PostgreSQL] DATABASE_URL is not set. Running in RAM fallback mode.');
    return { database: 'PostgreSQL', dbHost, dbConnected: false };
  }

  let client = null;
  try {
    client = await activePool.connect();
    await client.query('SELECT 1');
    await createTablesAndIndexes(client);

    const liveCounts = await client.query(`
      SELECT
        (SELECT COUNT(*)::int FROM users) AS users,
        (SELECT COUNT(*)::int FROM user_library) AS library,
        (SELECT COUNT(*)::int FROM notifications) AS notifications,
        (SELECT COUNT(*)::int FROM video_reports) AS reports
    `);
    const c = liveCounts.rows[0] || {};
    dbConnected = true;
    lastDbError = null;
    console.log(
      `[Arigato PostgreSQL] Connected to ${dbHost} (4 tables: users=${c.users || 0}, user_library=${c.library || 0}, notifications=${c.notifications || 0}, video_reports=${c.reports || 0})`,
    );
    return { database: 'PostgreSQL', dbHost, dbConnected: true };
  } catch (err) {
    dbConnected = false;
    lastDbError = err.message;
    console.warn(
      `[Arigato PostgreSQL] Could not connect to ${dbHost}: ${err.message}. Check DATABASE_URL in backend/.env.`,
    );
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

/**
 * Lightweight RAM-only catalog/cache container for TMDB/Fanart/catalog helpers.
 * NEVER writes to PostgreSQL!
 */
async function getDb() {
  return {
    animes: ramStore.animes,
    episodeDubs: ramStore.episodeDubs,
    artworkCache: ramStore.artworkCache,
  };
}

/**
 * RAM-only mutation queue for catalog/artwork/custom-dubs cache (NEVER writes to PostgreSQL).
 */
function mutateDb(mutator) {
  const job = ramQueue.then(async () => {
    const view = {
      animes: ramStore.animes,
      episodeDubs: ramStore.episodeDubs,
      artworkCache: ramStore.artworkCache,
    };
    const result = await mutator(view);
    ramStore.animes = Array.isArray(view.animes) ? view.animes.slice(0, RAM_CACHE_MAX_ITEMS) : [];
    ramStore.episodeDubs = Array.isArray(view.episodeDubs) ? view.episodeDubs : [];
    return result;
  });
  ramQueue = job.catch(() => {});
  return job;
}

async function getHealthCountsSql() {
  if (!isPostgresConfigured()) {
    return {
      users: ramStore.fallbackUsers.length,
      userLibrary: ramStore.fallbackLibrary.length,
      notifications: ramStore.fallbackNotifications.length,
      videoReports: ramStore.fallbackReports.length,
    };
  }
  const activePool = getPool();
  if (!activePool) {
    return { users: 0, userLibrary: 0, notifications: 0, videoReports: 0 };
  }
  try {
    const res = await activePool.query(`
      SELECT
        (SELECT COUNT(*)::int FROM users) AS users,
        (SELECT COUNT(*)::int FROM user_library) AS user_library,
        (SELECT COUNT(*)::int FROM notifications) AS notifications,
        (SELECT COUNT(*)::int FROM video_reports) AS video_reports
    `);
    const r = res.rows[0] || {};
    return {
      users: Number(r.users || 0),
      userLibrary: Number(r.user_library || 0),
      notifications: Number(r.notifications || 0),
      videoReports: Number(r.video_reports || 0),
    };
  } catch (_) {
    return { users: 0, userLibrary: 0, notifications: 0, videoReports: 0 };
  }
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
  const language = String(safe.language || 'kk');
  const role = String(safe.role || 'user');
  const effectivePlan = getEffectivePlan(safe);
  const hasSubscription = effectivePlan !== 'free';
  const planStartedAt = safe.planStartedAt ?? safe.plan_started_at ?? null;
  const planExpiresAt = hasSubscription ? (safe.planExpiresAt ?? safe.plan_expires_at ?? null) : null;
  const planAutoRenew = hasSubscription && Boolean(safe.planAutoRenew ?? safe.plan_auto_renew ?? false);
  const quota = computeAiQuotaFromUser(safe);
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
    language,
    role,
    hasSubscription,
    has_subscription: hasSubscription,
    plan: effectivePlan,
    planStartedAt,
    plan_started_at: planStartedAt,
    planExpiresAt,
    plan_expires_at: planExpiresAt,
    planAutoRenew,
    plan_auto_renew: planAutoRenew,
    aiDailyLimit: quota.limit,
    aiRequestsToday: quota.used,
    aiRemainingToday: quota.remaining,
    aiUnlimited: Boolean(quota.unlimited),
    ai_unlimited: Boolean(quota.unlimited),
    createdAt,
    created_at: createdAt,
    lastLoginAt,
    last_login_at: lastLoginAt,
  };
}

const PLAN_AI_LIMITS = {
  free: 5,
  plus: 30,
  pro: 100,
};

function todayYmd() {
  return new Date().toISOString().slice(0, 10);
}

function getEffectivePlan(user) {
  const rawPlan = String(user?.plan || 'free').trim().toLowerCase();
  if (!['free', 'plus', 'pro'].includes(rawPlan) || rawPlan === 'free') {
    return 'free';
  }
  const exp = user?.planExpiresAt || user?.plan_expires_at;
  if (exp) {
    const expMs = new Date(exp).getTime();
    if (Number.isFinite(expMs) && expMs < Date.now()) {
      return 'free';
    }
  }
  return rawPlan;
}

function getAiDailyLimitForPlan(plan) {
  return PLAN_AI_LIMITS[String(plan || 'free').toLowerCase()] ?? 5;
}

function isVerifiedAdminUser(user) {
  if (!user || user.isBanned === true || user.is_banned === true) return false;
  const role = String(user.role || '').trim().toLowerCase();
  if (role !== 'admin') return false;
  const allowedAdminEmail = String(process.env.ADMIN_EMAIL || '').trim().toLowerCase();
  const userEmail = String(user.email || '').trim().toLowerCase();
  if (allowedAdminEmail && userEmail !== allowedAdminEmail) return false;
  return true;
}

function computeAiQuotaFromUser(user) {
  const plan = getEffectivePlan(user);
  const today = todayYmd();
  if (isVerifiedAdminUser(user)) {
    return {
      plan,
      limit: 999999,
      used: 0,
      remaining: 999999,
      unlimited: true,
      date: today,
    };
  }
  const limit = getAiDailyLimitForPlan(plan);
  const savedDate = String(user?.aiRequestsDate ?? user?.ai_requests_date ?? '');
  const used = savedDate === today ? Math.max(0, Number(user?.aiRequestsToday ?? user?.ai_requests_today ?? 0)) : 0;
  return {
    plan,
    limit,
    used,
    remaining: Math.max(0, limit - used),
    unlimited: false,
    date: today,
  };
}

function mapRowToTransaction(row) {
  return {
    id: Number(row.id),
    userId: String(row.user_id || ''),
    userEmail: String(row.user_email || ''),
    plan: String(row.plan || 'free'),
    billingCycle: String(row.billing_cycle || 'monthly'),
    amountKzt: Number(row.amount_kzt || 0),
    receiptCode: String(row.receipt_code || ''),
    status: String(row.status || 'completed'),
    isDemo: Boolean(row.is_demo ?? true),
    createdAt: row.created_at ? new Date(row.created_at).toISOString() : new Date().toISOString(),
  };
}

async function activateUserSubscriptionSql({
  user,
  plan,
  billingCycle = 'monthly',
  amountKzt = 0,
  isDemo = true,
  autoRenew = true,
  durationDays = null,
}) {
  const cleanPlan = ['free', 'plus', 'pro'].includes(String(plan || '').toLowerCase())
    ? String(plan).toLowerCase()
    : 'free';
  const cleanCycle = billingCycle === 'yearly' ? 'yearly' : 'monthly';
  const days =
    cleanPlan === 'free'
      ? 0
      : Number(durationDays) > 0
        ? Number(durationDays)
        : cleanCycle === 'yearly'
          ? 365
          : 30;
  const expiresAt =
    cleanPlan === 'free'
      ? null
      : new Date(Date.now() + days * 24 * 60 * 60 * 1000).toISOString();
  const receiptCode = `${isDemo ? 'DEMO' : 'ADMIN'}-${Date.now().toString(36).toUpperCase()}-${Math.floor(1000 + Math.random() * 9000)}`;

  if (!isPostgresConfigured()) {
    const idx = ramStore.fallbackUsers.findIndex((u) => u.id === user.id || u.email === user.email);
    if (idx >= 0) {
      ramStore.fallbackUsers[idx] = {
        ...ramStore.fallbackUsers[idx],
        hasSubscription: cleanPlan !== 'free',
        plan: cleanPlan,
        planStartedAt: cleanPlan === 'free' ? null : new Date().toISOString(),
        planExpiresAt: expiresAt,
        planAutoRenew: cleanPlan === 'free' ? false : Boolean(autoRenew),
      };
    }
    const tx = {
      id: ramStore.fallbackTransactions.length + 1,
      userId: user.id,
      userEmail: user.email,
      plan: cleanPlan,
      billingCycle: cleanCycle,
      amountKzt: Math.max(0, Number(amountKzt) || 0),
      receiptCode,
      status: 'completed',
      isDemo: Boolean(isDemo),
      createdAt: new Date().toISOString(),
    };
    ramStore.fallbackTransactions.unshift(tx);
    return {
      user: idx >= 0 ? ramStore.fallbackUsers[idx] : { ...user, plan: cleanPlan, planExpiresAt: expiresAt },
      transaction: tx,
    };
  }

  const activePool = getPool();
  const updatedRes = await activePool.query(
    `
    UPDATE users
    SET has_subscription = $1,
        plan = $2,
        plan_started_at = CASE WHEN $1 THEN NOW() ELSE NULL END,
        plan_expires_at = $3,
        plan_auto_renew = $4
    WHERE id = $5
    RETURNING *
    `,
    [cleanPlan !== 'free', cleanPlan, expiresAt, cleanPlan === 'free' ? false : Boolean(autoRenew), user.id],
  );
  const txRes = await activePool.query(
    `
    INSERT INTO subscription_transactions
      (user_id, user_email, plan, billing_cycle, amount_kzt, receipt_code, status, is_demo)
    VALUES ($1, $2, $3, $4, $5, $6, 'completed', $7)
    RETURNING *
    `,
    [
      user.id,
      user.email,
      cleanPlan,
      cleanCycle,
      Math.max(0, Number(amountKzt) || 0),
      receiptCode,
      Boolean(isDemo),
    ],
  );
  return {
    user: updatedRes.rows.length > 0 ? mapRowToUser(updatedRes.rows[0]) : user,
    transaction: mapRowToTransaction(txRes.rows[0]),
  };
}

async function listSubscriptionTransactionsSql({ userId = '', limit = 50 } = {}) {
  const safeLimit = Math.min(200, Math.max(1, Number(limit) || 50));
  if (!isPostgresConfigured()) {
    const filtered = userId
      ? ramStore.fallbackTransactions.filter((t) => t.userId === userId)
      : ramStore.fallbackTransactions;
    return filtered.slice(0, safeLimit);
  }
  const activePool = getPool();
  const res = userId
    ? await activePool.query(
        'SELECT * FROM subscription_transactions WHERE user_id = $1 ORDER BY created_at DESC LIMIT $2',
        [userId, safeLimit],
      )
    : await activePool.query(
        'SELECT * FROM subscription_transactions ORDER BY created_at DESC LIMIT $1',
        [safeLimit],
      );
  return res.rows.map(mapRowToTransaction);
}

async function getAdminSubscriptionsSummarySql({ planFilter = '' } = {}) {
  const users = await listUsersSql();
  const cleanFilter = String(planFilter || '').trim().toLowerCase();
  let freeCount = 0;
  let plusCount = 0;
  let proCount = 0;
  for (const u of users) {
    const p = getEffectivePlan(u);
    if (p === 'pro') proCount += 1;
    else if (p === 'plus') plusCount += 1;
    else freeCount += 1;
  }
  const filteredUsers = cleanFilter && ['free', 'plus', 'pro'].includes(cleanFilter)
    ? users.filter((u) => getEffectivePlan(u) === cleanFilter)
    : users;
  const transactions = await listSubscriptionTransactionsSql({ limit: 80 });
  const totalRevenueKzt = transactions.reduce(
    (sum, t) => sum + (t.status === 'completed' ? Number(t.amountKzt || 0) : 0),
    0,
  );
  return {
    kpi: {
      freeCount,
      plusCount,
      proCount,
      totalTransactions: transactions.length,
      totalRevenueKzt,
    },
    users: filteredUsers.map(sanitizeUser),
    transactions,
  };
}

async function consumeAiQuotaSql(user) {
  const quota = computeAiQuotaFromUser(user);
  if (quota.unlimited) {
    return { allowed: true, ...quota };
  }
  if (quota.remaining <= 0) {
    return { allowed: false, ...quota };
  }
  const nextUsed = quota.used + 1;
  const today = quota.date;

  if (!isPostgresConfigured()) {
    const idx = ramStore.fallbackUsers.findIndex((u) => u.id === user.id || u.email === user.email);
    if (idx >= 0) {
      ramStore.fallbackUsers[idx].aiRequestsToday = nextUsed;
      ramStore.fallbackUsers[idx].aiRequestsDate = today;
    }
    return {
      allowed: true,
      plan: quota.plan,
      limit: quota.limit,
      used: nextUsed,
      remaining: Math.max(0, quota.limit - nextUsed),
      date: today,
    };
  }

  const activePool = getPool();
  await activePool.query(
    `
    UPDATE users
    SET ai_requests_today = $1,
        ai_requests_date = $2
    WHERE id = $3
    `,
    [nextUsed, today, user.id],
  );
  return {
    allowed: true,
    plan: quota.plan,
    limit: quota.limit,
    used: nextUsed,
    remaining: Math.max(0, quota.limit - nextUsed),
    date: today,
  };
}

function findUserByIdentifier(db, { id, email }) {
  const cleanId = String(id || '').trim();
  const cleanEmail = String(email || '').trim().toLowerCase();
  const list = (db && Array.isArray(db.users)) ? db.users : ramStore.fallbackUsers;
  return (
    list.find((u) => {
      if (cleanEmail && String(u.email || '').trim().toLowerCase() === cleanEmail) return true;
      if (cleanId && String(u.id || '').trim() === cleanId) return true;
      return false;
    }) || null
  );
}

async function setUserWatchStatusSql(user, { animeId, title, posterUrl, watchStatus }) {
  const cleanId = String(animeId || '').trim();
  const validStatuses = ['watching', 'planned', 'completed', 'dropped'];
  const cleanStatus = validStatuses.includes(String(watchStatus || '').trim().toLowerCase())
    ? String(watchStatus).trim().toLowerCase()
    : 'planned';
  if (!isPostgresConfigured()) {
    const idx = ramStore.fallbackLibrary.findIndex(
      (r) => r.user_id === user.id && r.anime_id === cleanId,
    );
    if (idx >= 0) {
      ramStore.fallbackLibrary[idx].is_saved = true;
      ramStore.fallbackLibrary[idx].watch_status = cleanStatus;
      ramStore.fallbackLibrary[idx].updated_at = new Date().toISOString();
    } else {
      ramStore.fallbackLibrary.unshift({
        user_id: user.id,
        anime_id: cleanId,
        title: String(title || `Anime #${cleanId}`).trim(),
        poster_url: String(posterUrl || '').trim(),
        is_saved: true,
        watch_status: cleanStatus,
        episode: 1,
        position_seconds: 0,
        duration_seconds: 0,
        voiceover: 'AniLibria',
        watched_episodes: [],
        updated_at: new Date().toISOString(),
      });
    }
    return { animeId: cleanId, watchStatus: cleanStatus };
  }
  const activePool = getPool();
  await activePool.query(
    `
    INSERT INTO user_library (user_id, anime_id, title, poster_url, is_saved, watch_status, updated_at)
    VALUES ($1, $2, $3, $4, TRUE, $5, NOW())
    ON CONFLICT (user_id, anime_id) DO UPDATE SET
      is_saved = TRUE,
      watch_status = EXCLUDED.watch_status,
      title = CASE WHEN EXCLUDED.title <> '' THEN EXCLUDED.title ELSE user_library.title END,
      poster_url = CASE WHEN EXCLUDED.poster_url <> '' THEN EXCLUDED.poster_url ELSE user_library.poster_url END,
      updated_at = NOW()
    `,
    [
      user.id,
      cleanId,
      String(title || '').trim(),
      String(posterUrl || '').trim(),
      cleanStatus,
    ],
  );
  return { animeId: cleanId, watchStatus: cleanStatus };
}

module.exports = {
  DB_FILE,
  BoundedTtlCache,
  isPostgresConfigured,
  getPool,
  query,
  initDatabase,
  checkDbHealth,
  getDbConnectionInfo,
  getHealthCountsSql,
  // 1) users
  listUsersSql,
  findUserByIdentifierSql,
  insertUserDirect,
  updateUserLastLoginSql,
  updateUserProfileDirect,
  setUserBanStatusSql,
  // 2) user_library
  resolveAuthenticatedUserSql,
  getUserSavedLibrarySql,
  upsertUserBookmarkSql,
  toggleUserBookmarkSql,
  deleteUserBookmarkSql,
  clearUserBookmarksSql,
  getUserHistoryLibrarySql,
  evaluateWatchProgress,
  upsertUserHistorySql,
  toggleEpisodeWatchedSql,
  deleteUserHistorySql,
  clearUserHistorySql,
  // 3) notifications
  listNotificationsSql,
  createNotificationSql,
  deleteNotificationSql,
  // 4) video_reports
  createVideoReportSql,
  listVideoReportsSql,
  updateVideoReportStatusSql,
  deleteVideoReportSql,
  setUserWatchStatusSql,
  // 5) subscriptions & AI quota
  PLAN_AI_LIMITS,
  isVerifiedAdminUser,
  getEffectivePlan,
  getAiDailyLimitForPlan,
  computeAiQuotaFromUser,
  activateUserSubscriptionSql,
  listSubscriptionTransactionsSql,
  getAdminSubscriptionsSummarySql,
  consumeAiQuotaSql,
  // Stats & RAM catalog cache
  getAdminStatsSql,
  getDb,
  mutateDb,
  closeDatabase,
  sanitizeUser,
  findUserByIdentifier,
  getLastDbError: () => lastDbError,
};
