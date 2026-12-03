'use strict';

const path = require('path');
const { Pool } = require('pg');

const DATA_DIR = path.join(__dirname, '..', 'data');
const DB_FILE = path.join(DATA_DIR, 'db.json');

function createEmptyDb() {
  return {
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
}

function ensureAnalyticsShape(rawAnalytics) {
  const analytics =
    rawAnalytics && typeof rawAnalytics === 'object' ? rawAnalytics : {};
  return {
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
  };
}

function ensureShape(raw) {
  const src = raw && typeof raw === 'object' ? raw : {};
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
    analytics: ensureAnalyticsShape(src.analytics),
  };
}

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
let writeQueue = Promise.resolve();
let analyticsQueue = Promise.resolve();
// Used ONLY when DATABASE_URL is completely absent (never touches db.json)
let memoryFallbackDb = createEmptyDb();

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
      banned_at TIMESTAMPTZ,
      ban_reason TEXT,
      role TEXT DEFAULT 'user',
      created_at TIMESTAMPTZ DEFAULT NOW(),
      last_login_at TIMESTAMPTZ DEFAULT NOW()
    );
  `);

  await client.query(`
    ALTER TABLE users ADD COLUMN IF NOT EXISTS password_salt TEXT;
    ALTER TABLE users ADD COLUMN IF NOT EXISTS banned_at TIMESTAMPTZ;
    ALTER TABLE users ADD COLUMN IF NOT EXISTS ban_reason TEXT;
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
    bannedAt: row.banned_at ? new Date(row.banned_at).toISOString() : null,
    banReason: row.ban_reason || null,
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

/**
 * Persists ONLY the sections that actually changed during a mutation,
 * so concurrent Supabase Table Editor edits on unrelated tables are never overwritten.
 */
async function syncChangedSectionsInTransaction(client, db, changed) {
  // 1. Users
  if (changed.users) {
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
          is_banned, banned_at, ban_reason, role, created_at, last_login_at
        )
        VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9::jsonb, $10, $11, $12, $13, $14, $15, $16)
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
          banned_at = EXCLUDED.banned_at,
          ban_reason = EXCLUDED.ban_reason,
          role = EXCLUDED.role,
          last_login_at = EXCLUDED.last_login_at
        `,
        [
          id,
          String(u.name || u.username || '').trim() || 'User',
          email,
          u.passwordHash || null,
          u.passwordSalt || null,
          String(u.authProvider || 'email'),
          String(u.avatarUrl || ''),
          String(u.language || 'kk'),
          JSON.stringify(Array.isArray(u.favoriteGenres) ? u.favoriteGenres : []),
          Boolean(u.kodikEnabled),
          Boolean(u.isBanned),
          u.bannedAt ? toIsoDate(u.bannedAt) : null,
          u.banReason ? String(u.banReason) : null,
          String(u.role || 'user'),
          toIsoDate(u.createdAt),
          toIsoDate(u.lastLoginAt),
        ],
      );
    }
    if (userIds.length > 0) {
      await client.query('DELETE FROM users WHERE NOT (id = ANY($1::text[]))', [userIds]);
    } else {
      await client.query('DELETE FROM users');
    }
  }

  // 2. Animes
  if (changed.animes) {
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
    if (animeIds.length > 0) {
      await client.query('DELETE FROM animes WHERE NOT (id = ANY($1::text[]))', [animeIds]);
    } else {
      await client.query('DELETE FROM animes');
    }
  }

  // 3. Bookmarks
  if (changed.bookmarks) {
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
  if (changed.history) {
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
  if (changed.notifications) {
    await client.query('DELETE FROM notifications');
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
  }

  // 6. Auxiliary KV store (only changed keys)
  const kvEntries = [];
  if (changed.artworkCache) kvEntries.push(['artworkCache', db.artworkCache || {}]);
  if (changed.episodeDubs) kvEntries.push(['episodeDubs', db.episodeDubs || []]);
  if (changed.analytics) kvEntries.push(['analytics', ensureAnalyticsShape(db.analytics)]);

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

/**
 * Always reads fresh live rows directly from PostgreSQL tables (ZERO stale cache).
 */
async function loadAllFromPostgres(queryable) {
  const [usersRes, animesRes, bookmarksRes, historyRes, notifsRes, kvRes] =
    await Promise.all([
      queryable.query('SELECT * FROM users ORDER BY created_at DESC'),
      queryable.query('SELECT * FROM animes ORDER BY created_at DESC'),
      queryable.query('SELECT * FROM bookmarks ORDER BY created_at DESC'),
      queryable.query('SELECT * FROM watch_history ORDER BY updated_at DESC'),
      queryable.query('SELECT * FROM notifications ORDER BY created_at DESC LIMIT 200'),
      queryable.query('SELECT key, value FROM app_kv'),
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
    analytics: ensureAnalyticsShape(kvMap.analytics),
  });
}

/**
 * Direct single-row live SQL lookup in `users` table (ZERO in-memory cache).
 */
async function findUserByIdentifierSql({ id, email }) {
  const cleanId = String(id || '').trim();
  const cleanEmail = String(email || '').trim().toLowerCase();
  if (!cleanId && !cleanEmail) return null;

  if (!isPostgresConfigured()) {
    return findUserByIdentifier(memoryFallbackDb, { id: cleanId, email: cleanEmail });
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

/**
 * Direct single-row INSERT into PostgreSQL `users` table (no full-table rewrite, no db.json).
 */
async function insertUserDirect(userObj) {
  if (!isPostgresConfigured()) {
    const existing = findUserByIdentifier(memoryFallbackDb, { email: userObj.email });
    if (existing) {
      return existing.isBanned ? { banned: true } : { duplicate: true };
    }
    memoryFallbackDb.users.unshift(userObj);
    return { user: userObj };
  }

  const activePool = getPool();
  if (!activePool) {
    throw new Error('PostgreSQL pool unavailable');
  }

  const id = String(userObj.id || '').trim();
  const email = String(userObj.email || '').trim().toLowerCase();
  const name = String(userObj.name || userObj.username || '').trim();
  const res = await activePool.query(
    `
    INSERT INTO users (
      id, name, email, password_hash, password_salt, auth_provider,
      avatar_url, language, favorite_genres, kodik_enabled,
      is_banned, role, created_at, last_login_at
    )
    VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9::jsonb, $10, FALSE, $11, $12, $13)
    RETURNING *
    `,
    [
      id,
      name,
      email,
      userObj.passwordHash || null,
      userObj.passwordSalt || null,
      String(userObj.authProvider || 'email'),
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

/**
 * Direct single-row UPDATE on PostgreSQL `users` table (never creates accounts, no db.json).
 */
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

  if (!isPostgresConfigured()) {
    const existing = findUserByIdentifier(memoryFallbackDb, { id: cleanId, email: cleanEmail });
    if (!existing) return { notFound: true };
    if (existing.isBanned === true) return { banned: true };
    const updated = {
      ...existing,
      ...(name && !name.includes('@') ? { name, username: name } : {}),
      ...(hasAvatar ? { avatarUrl } : {}),
      ...(['kk', 'ru', 'en'].includes(language) ? { language } : {}),
      ...(Array.isArray(favoriteGenres) ? { favoriteGenres } : {}),
      ...(typeof kodikEnabled === 'boolean' ? { kodikEnabled } : {}),
    };
    const idx = memoryFallbackDb.users.findIndex((u) => u.id === existing.id);
    if (idx >= 0) memoryFallbackDb.users[idx] = updated;
    return { user: updated };
  }

  const activePool = getPool();
  if (!activePool) {
    throw new Error('PostgreSQL pool unavailable');
  }

  const existing = await findUserByIdentifierSql({ id: cleanId, email: cleanEmail });
  if (!existing) return { notFound: true };
  if (existing.isBanned === true) return { banned: true };

  const nextName = name && !name.includes('@') ? name : existing.name;
  const nextAvatar = hasAvatar ? avatarUrl : existing.avatarUrl;
  const nextLang = ['kk', 'ru', 'en'].includes(language) ? language : existing.language;
  const nextGenres = Array.isArray(favoriteGenres) ? favoriteGenres : existing.favoriteGenres;
  const nextKodik =
    typeof kodikEnabled === 'boolean' ? kodikEnabled : Boolean(existing.kodikEnabled);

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

/**
 * Atomic analytics update touching ONLY `app_kv` key='analytics' directly in PostgreSQL.
 * Never reads or writes `users`, `bookmarks`, `watch_history`, `notifications`, or `animes`.
 */
function updateAnalyticsDirect(updater) {
  const job = analyticsQueue.then(async () => {
    if (!isPostgresConfigured()) {
      const res = await updater(memoryFallbackDb.analytics);
      return res;
    }
    const activePool = getPool();
    if (!activePool) return null;

    const client = await activePool.connect();
    try {
      await client.query('BEGIN');
      const existing = await client.query(
        `SELECT value FROM app_kv WHERE key = 'analytics' FOR UPDATE`,
      );
      const analytics = ensureAnalyticsShape(existing.rows[0]?.value);
      const result = await updater(analytics);
      await client.query(
        `
        INSERT INTO app_kv (key, value, updated_at)
        VALUES ('analytics', $1::jsonb, NOW())
        ON CONFLICT (key) DO UPDATE SET
          value = EXCLUDED.value,
          updated_at = NOW()
        `,
        [JSON.stringify(analytics)],
      );
      await client.query('COMMIT');
      dbConnected = true;
      lastDbError = null;
      return result;
    } catch (err) {
      await client.query('ROLLBACK').catch(() => {});
      console.error('[Arigato PostgreSQL] updateAnalyticsDirect failed:', err.message);
      return null;
    } finally {
      client.release();
    }
  });
  analyticsQueue = job.catch(() => {});
  return job;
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
  if (!activePool || !isPostgresConfigured()) return false;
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
 * Initializes PostgreSQL schema strictly with ZERO seeding from backend/data/db.json.
 */
async function initDatabase() {
  const dbUrl = getDatabaseUrl();
  const dbHost = parseDbHost(dbUrl);
  const activePool = getPool();

  if (!activePool) {
    dbConnected = false;
    console.warn('[Arigato PostgreSQL] DATABASE_URL is not set. Running with empty in-memory state (db.json disabled).');
    memoryFallbackDb = createEmptyDb();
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
        (SELECT COUNT(*)::int FROM animes) AS animes,
        (SELECT COUNT(*)::int FROM bookmarks) AS bookmarks,
        (SELECT COUNT(*)::int FROM watch_history) AS history,
        (SELECT COUNT(*)::int FROM notifications) AS notifications
    `);
    const counts = liveCounts.rows[0] || {};

    dbConnected = true;
    lastDbError = null;
    console.log(
      `[Arigato PostgreSQL] Connected to ${dbHost} (live SQL, no db.json seed: users=${counts.users || 0}, animes=${counts.animes || 0}, bookmarks=${counts.bookmarks || 0}, history=${counts.history || 0}, notifications=${counts.notifications || 0})`,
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
 * Always returns LIVE data directly from PostgreSQL when DATABASE_URL is configured.
 * Zero stale in-memory cache; never reads or writes db.json.
 */
async function getDb() {
  if (!isPostgresConfigured()) {
    return memoryFallbackDb;
  }
  const activePool = getPool();
  if (!activePool) {
    return createEmptyDb();
  }
  try {
    const fresh = await loadAllFromPostgres(activePool);
    dbConnected = true;
    lastDbError = null;
    return fresh;
  } catch (err) {
    dbConnected = false;
    lastDbError = err.message;
    console.error('[Arigato PostgreSQL] Live getDb() query failed:', err.message);
    return createEmptyDb();
  }
}

/**
 * Serialized atomic mutation directly against live PostgreSQL tables.
 * Loads fresh SQL rows inside the transaction before running `mutator(db)`,
 * then writes ONLY the modified sections back to PostgreSQL (never writes db.json).
 */
function mutateDb(mutator) {
  const job = writeQueue.then(async () => {
    if (!isPostgresConfigured()) {
      const result = await mutator(memoryFallbackDb);
      memoryFallbackDb.meta.updatedAt = new Date().toISOString();
      return result;
    }

    const activePool = getPool();
    if (!activePool) {
      throw new Error('PostgreSQL pool unavailable');
    }

    const client = await activePool.connect();
    try {
      await client.query('BEGIN');
      const db = await loadAllFromPostgres(client);

      const before = {
        users: JSON.stringify(db.users),
        animes: JSON.stringify(db.animes),
        bookmarks: JSON.stringify(db.bookmarks),
        history: JSON.stringify(db.history),
        notifications: JSON.stringify(db.notifications),
        artworkCache: JSON.stringify(db.artworkCache),
        episodeDubs: JSON.stringify(db.episodeDubs),
        analytics: JSON.stringify(db.analytics),
      };

      const result = await mutator(db);
      db.meta.updatedAt = new Date().toISOString();

      const changed = {
        users: JSON.stringify(db.users) !== before.users,
        animes: JSON.stringify(db.animes) !== before.animes,
        bookmarks: JSON.stringify(db.bookmarks) !== before.bookmarks,
        history: JSON.stringify(db.history) !== before.history,
        notifications: JSON.stringify(db.notifications) !== before.notifications,
        artworkCache: JSON.stringify(db.artworkCache) !== before.artworkCache,
        episodeDubs: JSON.stringify(db.episodeDubs) !== before.episodeDubs,
        analytics: JSON.stringify(db.analytics) !== before.analytics,
      };

      const hasAnyChange = Object.values(changed).some(Boolean);
      if (hasAnyChange) {
        await syncChangedSectionsInTransaction(client, db, changed);
      }

      await client.query('COMMIT');
      dbConnected = true;
      lastDbError = null;
      return result;
    } catch (err) {
      await client.query('ROLLBACK').catch(() => {});
      console.error('[Arigato PostgreSQL] mutateDb transaction failed:', err.message);
      throw err;
    } finally {
      client.release();
    }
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
    (db.users || []).find((u) => {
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
  isPostgresConfigured,
  getPool,
  query,
  initDatabase,
  checkDbHealth,
  getDbConnectionInfo,
  recordAnalyticsEvent,
  updateAnalyticsDirect,
  findUserByIdentifierSql,
  insertUserDirect,
  updateUserProfileDirect,
  closeDatabase,
  getDb,
  mutateDb,
  sanitizeUser,
  findUserByIdentifier,
  getLastDbError: () => lastDbError,
};
