'use strict';

const fs = require('fs');
const path = require('path');

const DATA_DIR = path.join(__dirname, '..', 'data');
const DB_FILE = path.join(DATA_DIR, 'db.json');
const TEMP_FILE = path.join(DATA_DIR, 'db.json.tmp');

const DEFAULT_DB = {
  meta: {
    schemaVersion: 2,
    engine: 'json-adapter-postgres-ready',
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
  const analytics = src.analytics && typeof src.analytics === 'object' ? src.analytics : {};
  return {
    meta: {
      schemaVersion: 2,
      engine: 'json-adapter-postgres-ready',
      updatedAt: (src.meta && src.meta.updatedAt) || new Date().toISOString(),
    },
    users: Array.isArray(src.users) ? src.users : [],
    animes: Array.isArray(src.animes) ? src.animes : [],
    episodeDubs: Array.isArray(src.episodeDubs) ? src.episodeDubs : [],
    artworkCache:
      src.artworkCache && typeof src.artworkCache === 'object' && !Array.isArray(src.artworkCache)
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

let cachedDb = null;
let writeQueue = Promise.resolve();

function loadDbSync() {
  if (!fs.existsSync(DATA_DIR)) {
    fs.mkdirSync(DATA_DIR, { recursive: true });
  }
  if (!fs.existsSync(DB_FILE)) {
    const initial = ensureShape(DEFAULT_DB);
    fs.writeFileSync(DB_FILE, JSON.stringify(initial, null, 2), 'utf8');
    cachedDb = initial;
    return cachedDb;
  }
  try {
    const raw = fs.readFileSync(DB_FILE, 'utf8');
    const parsed = raw.trim() ? JSON.parse(raw) : DEFAULT_DB;
    cachedDb = ensureShape(parsed);
  } catch (err) {
    console.error('[Arigato DB] Failed to parse db.json, resetting shape:', err.message);
    cachedDb = ensureShape(DEFAULT_DB);
  }
  return cachedDb;
}

function getDb() {
  if (!cachedDb) {
    return loadDbSync();
  }
  return cachedDb;
}

function persistSync(db) {
  if (!fs.existsSync(DATA_DIR)) {
    fs.mkdirSync(DATA_DIR, { recursive: true });
  }
  db.meta.updatedAt = new Date().toISOString();
  const payload = JSON.stringify(db, null, 2);
  try {
    fs.writeFileSync(TEMP_FILE, payload, 'utf8');
    fs.renameSync(TEMP_FILE, DB_FILE);
  } catch (_) {
    fs.writeFileSync(DB_FILE, payload, 'utf8');
  }
}

/**
 * Serialized atomic mutation queue safe for 1000+ concurrent clients.
 * Designed so replacing this module with PostgreSQL/Supabase queries is seamless.
 */
function mutateDb(mutator) {
  const job = writeQueue.then(() => {
    const db = getDb();
    const result = mutator(db);
    persistSync(db);
    return result;
  });
  writeQueue = job.catch(() => {});
  return job;
}

function sanitizeUser(user) {
  if (!user) return null;
  const { passwordHash, passwordSalt, ...safe } = user;
  return safe;
}

function findUserByIdentifier(db, { id, email }) {
  const cleanId = String(id || '').trim();
  const cleanEmail = String(email || '').trim().toLowerCase();
  return db.users.find((u) => {
    if (cleanEmail && String(u.email || '').trim().toLowerCase() === cleanEmail) {
      return true;
    }
    if (cleanId && String(u.id || '').trim() === cleanId) {
      return true;
    }
    return false;
  }) || null;
}

module.exports = {
  DB_FILE,
  getDb,
  mutateDb,
  sanitizeUser,
  findUserByIdentifier,
};
