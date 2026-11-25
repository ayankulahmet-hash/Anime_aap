'use strict';

const dns = require('dns');
if (typeof dns.setDefaultResultOrder === 'function') {
  dns.setDefaultResultOrder('ipv4first');
}

require('dotenv').config({ path: require('path').join(__dirname, '.env') });

const fs = require('fs');
const crypto = require('crypto');
const path = require('path');
const express = require('express');
const cors = require('cors');

const { getDb, mutateDb, sanitizeUser, findUserByIdentifier } = require('./src/db');
const { initIdBridge, isValidAnilistId } = require('./src/id_bridge');
const {
  resolvePlaybackMapping,
  evaluateStrictPlayback,
} = require('./src/mapping_service');
const { aggregateEpisodeDubs } = require('./src/aggregator');
const { fetchAnimeVostEpisode } = require('./src/animevost');
const { fetchDreamCastEpisode } = require('./src/dreamcast');
const { fetchAllAnimeEpisodeStream } = require('./src/allanime');
const {
  resolveAniZoneBySlug,
  resolveExternalAnimeStream,
  handleGeneralProxy,
  handleHlsProxy,
  handleSubtitleProxy,
} = require('./src/external_stream');
const {
  isTmdbImageUrl,
  resolveAnimeArtwork,
  resolveBatchAnimeArtwork,
} = require('./src/artwork');
const {
  noCacheHeaders,
  extractCallerIdentity,
  enforceNotBanned,
  trackTraffic,
} = require('./src/middleware');

const app = express();
const PORT = process.env.PORT || 3000;

// Global CORS middleware for Chrome / Flutter Web (including OPTIONS preflight)
app.use((req, res, next) => {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader(
    'Access-Control-Allow-Methods',
    'GET, POST, PUT, PATCH, DELETE, HEAD, OPTIONS',
  );
  const reqHeaders = req.headers['access-control-request-headers'];
  res.setHeader(
    'Access-Control-Allow-Headers',
    reqHeaders
      ? `Content-Type, Authorization, Range, Cache-Control, Accept, X-User-Email, X-User-Id, ${reqHeaders}`
      : 'Content-Type, Authorization, Range, Cache-Control, Accept, Origin, X-Requested-With, X-User-Email, X-User-Id',
  );
  res.setHeader(
    'Access-Control-Expose-Headers',
    'Content-Length, Content-Range, Accept-Ranges, Content-Type',
  );
  if (req.method === 'OPTIONS') {
    return res.status(204).end();
  }
  return next();
});

app.use(
  cors({
    origin: '*',
    methods: ['GET', 'POST', 'PUT', 'PATCH', 'DELETE', 'HEAD', 'OPTIONS'],
    allowedHeaders: [
      'Content-Type',
      'Authorization',
      'Accept',
      'Cache-Control',
      'Range',
      'Origin',
      'X-Requested-With',
      'X-User-Email',
      'X-User-Id',
    ],
    exposedHeaders: [
      'Content-Length',
      'Content-Range',
      'Accept-Ranges',
      'Content-Type',
    ],
  }),
);
app.use(express.json({ limit: '4mb' }));
app.use('/public', express.static(path.join(__dirname, 'public')));

// 100% CORS-free general Media / Image / HLS & Subtitle Proxy (registered before analytics/no-cache middleware)
app.options('/api/proxy', handleGeneralProxy);
app.head('/api/proxy', handleGeneralProxy);
app.get('/api/proxy', handleGeneralProxy);
app.options('/api/image-proxy', handleGeneralProxy);
app.head('/api/image-proxy', handleGeneralProxy);
app.get('/api/image-proxy', handleGeneralProxy);
app.options('/api/proxy/hls', handleHlsProxy);
app.head('/api/proxy/hls', handleHlsProxy);
app.get('/api/proxy/hls', handleHlsProxy);
app.options('/api/proxy/subtitle', handleSubtitleProxy);
app.get('/api/proxy/subtitle', handleSubtitleProxy);

// API security, no-cache & traffic tracking
app.use('/api', noCacheHeaders, enforceNotBanned, trackTraffic);

// ---------------------------------------------------------------------------
// Password hashing helpers (Node built-in scrypt)
// ---------------------------------------------------------------------------
function hashPassword(password) {
  const salt = crypto.randomBytes(16).toString('hex');
  const derived = crypto.scryptSync(String(password), salt, 64).toString('hex');
  return { salt, hash: derived };
}

function verifyPassword(password, salt, expectedHash) {
  if (!password || !salt || !expectedHash) return false;
  try {
    const derived = crypto.scryptSync(String(password), salt, 64);
    const expectedBuf = Buffer.from(expectedHash, 'hex');
    if (derived.length !== expectedBuf.length) return false;
    return crypto.timingSafeEqual(derived, expectedBuf);
  } catch (_) {
    return false;
  }
}

// ---------------------------------------------------------------------------
// Root, Admin Page & Health
// ---------------------------------------------------------------------------
app.get('/', (req, res) => {
  res.json({
    service: 'Arigato Play Backend & Super Admin API',
    version: '2.0.0',
    adminPanel: '/admin',
    health: '/api/health',
  });
});

app.get('/admin', (req, res) => {
  res.sendFile(path.join(__dirname, 'public', 'admin.html'));
});

app.get('/api/health', (req, res) => {
  const db = getDb();
  res.json({
    success: true,
    status: 'ok',
    timestamp: new Date().toISOString(),
    counts: {
      users: db.users.length,
      animes: db.animes.length,
      bookmarks: db.bookmarks.length,
      history: db.history.length,
      notifications: db.notifications.length,
    },
  });
});

// ---------------------------------------------------------------------------
// 1. AUTHENTICATION, GOOGLE AUTH & BAN SYSTEM
// ---------------------------------------------------------------------------
async function handleEmailRegister(req, res) {
  const body = req.body || {};
  const email = String(body.email || '').trim().toLowerCase();
  const rawName = String(body.name || body.username || '').trim();
  const password = String(body.password || '');
  const avatarUrl = String(body.avatarUrl || body.photoUrl || '').trim();
  const favoriteGenres = Array.isArray(body.favoriteGenres)
    ? body.favoriteGenres.map((g) => String(g).trim()).filter(Boolean)
    : [];

  if (!email) {
    return res.status(400).json({
      success: false,
      error: 'Email өрісі міндетті',
    });
  }

  const nowIso = new Date().toISOString();
  const outcome = await mutateDb((db) => {
    const existing = findUserByIdentifier(db, { id: body.id, email });
    if (existing && existing.isBanned === true) {
      return { status: 403, banned: true };
    }

    let passwordFields = {};
    if (password.length > 0) {
      const { salt, hash } = hashPassword(password);
      passwordFields = { passwordSalt: salt, passwordHash: hash };
    }

    if (existing) {
      const updated = {
        ...existing,
        name: rawName || existing.name || email.split('@')[0],
        username: rawName || existing.username || existing.name || email.split('@')[0],
        email,
        avatarUrl: avatarUrl || existing.avatarUrl || '',
        favoriteGenres:
          favoriteGenres.length > 0
            ? favoriteGenres
            : existing.favoriteGenres || [],
        authProvider: existing.authProvider || 'email',
        lastLoginAt: nowIso,
        ...passwordFields,
      };
      const idx = db.users.findIndex((u) => u.id === existing.id);
      if (idx >= 0) db.users[idx] = updated;
      return { status: 200, user: updated };
    }

    const newUser = {
      id: String(body.id || '').trim() || `usr_${Date.now()}_${crypto.randomBytes(3).toString('hex')}`,
      name: rawName || email.split('@')[0],
      username: rawName || email.split('@')[0],
      email,
      avatarUrl,
      favoriteGenres,
      isBanned: false,
      role: 'user',
      authProvider: 'email',
      createdAt: body.registeredAt ? String(body.registeredAt) : nowIso,
      lastLoginAt: nowIso,
      ...passwordFields,
    };
    db.users.unshift(newUser);
    return { status: 201, user: newUser };
  });

  if (outcome.banned) {
    return res.status(403).json({
      success: false,
      code: 'USER_BANNED',
      isBanned: true,
      error: 'Сіздің аккаунтыңыз бұғатталған',
    });
  }

  return res.status(outcome.status).json({
    success: true,
    user: sanitizeUser(outcome.user),
    data: sanitizeUser(outcome.user),
  });
}

// POST /api/auth/register & compatibility POST /api/users/register
app.post('/api/auth/register', handleEmailRegister);
app.post('/api/users/register', handleEmailRegister);

// POST /api/auth/login
app.post('/api/auth/login', async (req, res) => {
  const body = req.body || {};
  const email = String(body.email || '').trim().toLowerCase();
  const password = String(body.password || '');

  if (!email) {
    return res.status(400).json({
      success: false,
      error: 'Email енгізіңіз',
    });
  }

  const dbSnapshot = getDb();
  const existing = findUserByIdentifier(dbSnapshot, { email });

  if (!existing) {
    return res.status(404).json({
      success: false,
      code: 'USER_NOT_FOUND',
      error: 'Мұндай email тіркелмеген',
    });
  }

  if (existing.isBanned === true) {
    return res.status(403).json({
      success: false,
      code: 'USER_BANNED',
      isBanned: true,
      error: 'Сіздің аккаунтыңыз бұғатталған',
    });
  }

  if (existing.passwordHash && password.length > 0) {
    const valid = verifyPassword(password, existing.passwordSalt, existing.passwordHash);
    if (!valid) {
      return res.status(401).json({
        success: false,
        code: 'INVALID_CREDENTIALS',
        error: 'Email немесе құпиясөз қате',
      });
    }
  }

  const nowIso = new Date().toISOString();
  const updated = await mutateDb((db) => {
    const idx = db.users.findIndex((u) => u.id === existing.id);
    if (idx < 0) return existing;
    db.users[idx] = {
      ...db.users[idx],
      lastLoginAt: nowIso,
    };
    return db.users[idx];
  });

  return res.json({
    success: true,
    user: sanitizeUser(updated),
    data: sanitizeUser(updated),
  });
});

// POST /api/auth/google
app.post('/api/auth/google', async (req, res) => {
  const body = req.body || {};
  const email = String(body.email || '').trim().toLowerCase();
  const rawName = String(body.name || body.username || '').trim();
  const avatarUrl = String(body.avatarUrl || body.photoUrl || '').trim();
  const favoriteGenres = Array.isArray(body.favoriteGenres)
    ? body.favoriteGenres.map((g) => String(g).trim()).filter(Boolean)
    : [];

  if (!email) {
    return res.status(400).json({
      success: false,
      error: 'Google email қажет',
    });
  }

  const nowIso = new Date().toISOString();
  const outcome = await mutateDb((db) => {
    const existing = findUserByIdentifier(db, { id: body.id, email });
    if (existing && existing.isBanned === true) {
      return { banned: true };
    }

    if (existing) {
      const updated = {
        ...existing,
        name: rawName || existing.name || email.split('@')[0],
        username: rawName || existing.username || email.split('@')[0],
        avatarUrl: avatarUrl || existing.avatarUrl || '',
        favoriteGenres:
          favoriteGenres.length > 0
            ? favoriteGenres
            : existing.favoriteGenres || [],
        authProvider: 'google',
        lastLoginAt: nowIso,
      };
      const idx = db.users.findIndex((u) => u.id === existing.id);
      if (idx >= 0) db.users[idx] = updated;
      return { user: updated };
    }

    const googleUser = {
      id: `usr_g_${Date.now()}_${crypto.randomBytes(3).toString('hex')}`,
      name: rawName || email.split('@')[0],
      username: rawName || email.split('@')[0],
      email,
      avatarUrl,
      favoriteGenres,
      isBanned: false,
      role: 'user',
      authProvider: 'google',
      createdAt: nowIso,
      lastLoginAt: nowIso,
    };
    db.users.unshift(googleUser);
    return { user: googleUser };
  });

  if (outcome.banned) {
    return res.status(403).json({
      success: false,
      code: 'USER_BANNED',
      isBanned: true,
      error: 'Сіздің аккаунтыңыз бұғатталған',
    });
  }

  return res.json({
    success: true,
    user: sanitizeUser(outcome.user),
    data: sanitizeUser(outcome.user),
  });
});

// GET /api/auth/status — checks whether active user is banned or valid
app.get('/api/auth/status', (req, res) => {
  const identity = extractCallerIdentity(req);
  const db = getDb();
  const user = findUserByIdentifier(db, identity);
  if (!user) {
    return res.json({
      success: true,
      registered: false,
      isBanned: false,
      user: null,
    });
  }
  return res.json({
    success: true,
    registered: true,
    isBanned: Boolean(user.isBanned),
    user: sanitizeUser(user),
  });
});

// GET /api/users
app.get('/api/users', (req, res) => {
  const db = getDb();
  const users = db.users.map(sanitizeUser);
  res.json({
    success: true,
    count: users.length,
    users,
    data: users,
  });
});

// ---------------------------------------------------------------------------
// 2. ANIME CATALOG CRUD (STRICT TMDB IMAGES ONLY)
// ---------------------------------------------------------------------------
app.get('/api/animes', async (req, res) => {
  const db = getDb();
  let list = db.animes.slice();

  const genreFilter = String(req.query.genre || '').trim().toLowerCase();
  const searchFilter = String(req.query.search || '').trim().toLowerCase();
  const onlyNew = String(req.query.isNew || '').toLowerCase() === 'true';

  if (genreFilter && genreFilter !== 'all') {
    list = list.filter(
      (a) =>
        Array.isArray(a.genres) &&
        a.genres.some((g) => String(g).toLowerCase() === genreFilter),
    );
  }

  if (onlyNew) {
    list = list.filter((a) => Boolean(a.isNew));
  }

  if (searchFilter) {
    list = list.filter((a) => {
      const hay = [
        a.englishTitle,
        a.title,
        a.romajiTitle,
        a.studio,
      ]
        .filter(Boolean)
        .join(' ')
        .toLowerCase();
      return hay.includes(searchFilter);
    });
  }

  // Resolve TMDB posters/backdrops + Fanart.tv logos for ALL catalog animes (AniList image only as null fallback)
  try {
    const artMap = await resolveBatchAnimeArtwork({
      db,
      mutateDb,
      items: list,
      lightweight: true,
    });
    list = list
      .filter((a) => isValidAnilistId(a.id))
      .map((a) => {
        const cleanId = String(a.id).trim();
        const art = artMap[cleanId];
        const cleanEnglish = String(a.englishTitle || '').trim();
        const cleanRomaji = String(a.romajiTitle || '').trim();
        const cleanTitle = cleanEnglish || cleanRomaji || String(a.title || '').trim();
        const tmdbPoster = isTmdbImageUrl(art?.posterUrl)
          ? art.posterUrl
          : isTmdbImageUrl(a.posterUrl)
            ? a.posterUrl
            : a.posterUrl || '';
        const tmdbBackdrop = isTmdbImageUrl(art?.backdropUrl)
          ? art.backdropUrl
          : isTmdbImageUrl(a.backdropUrl)
            ? a.backdropUrl
            : a.coverUrl || tmdbPoster;
        const fanartLogo =
          art?.logoUrl && String(art.logoUrl).includes('fanart.tv')
            ? art.logoUrl
            : a.logoUrl && String(a.logoUrl).includes('fanart.tv')
              ? a.logoUrl
              : '';
        const out = {
          ...a,
          id: cleanId,
          title: cleanTitle,
          englishTitle: cleanEnglish || cleanTitle,
          romajiTitle: cleanRomaji || cleanTitle,
          tmdbId: art?.tmdbId || a.tmdbId || null,
          tvdbId: art?.tvdbId || a.tvdbId || null,
          posterUrl: tmdbPoster,
          coverUrl: tmdbBackdrop,
          backdropUrl: tmdbBackdrop,
          logoUrl: fanartLogo,
          episodeStills:
            Array.isArray(art?.episodeStills) && art.episodeStills.length > 0
              ? art.episodeStills
              : a.episodeStills || [],
        };
        delete out.titleRu;
        delete out.titleKk;
        return out;
      });
  } catch (err) {
    console.error('[Arigato] Failed to enrich /api/animes with TMDB/Fanart artwork:', err.message);
    list = list.filter((a) => isValidAnilistId(a.id));
  }

  res.json({
    success: true,
    count: list.length,
    data: list,
  });
});

// POST /api/artwork/batch
// Parallel confirmed TMDB artwork resolution strictly by anilistId
app.post('/api/artwork/batch', async (req, res) => {
  const items = Array.isArray(req.body?.items) ? req.body.items : [];
  const lightweight = req.body?.lightweight !== false;
  if (items.length === 0) {
    return res.json({ success: true, count: 0, data: {}, items: {} });
  }
  try {
    const db = getDb();
    const resolvedMap = await resolveBatchAnimeArtwork({
      db,
      mutateDb,
      items: items.slice(0, 80),
      lightweight,
    });
    return res.json({
      success: true,
      count: Object.keys(resolvedMap).length,
      data: resolvedMap,
      items: resolvedMap,
    });
  } catch (err) {
    return res.status(500).json({
      success: false,
      error: 'TMDB пакеттік арт-жүктеу қатесі',
      details: err.message,
    });
  }
});

app.get('/api/animes/:id', (req, res) => {
  const db = getDb();
  const id = String(req.params.id || '').trim();
  if (!isValidAnilistId(id)) {
    return res.status(400).json({
      success: false,
      error: 'Жарамды anilistId (бүтін сан) қажет',
    });
  }
  const anime = db.animes.find((a) => String(a.id) === id);
  if (!anime) {
    return res.status(404).json({
      success: false,
      error: 'Anime not found',
    });
  }
  const cleanEnglish = String(anime.englishTitle || '').trim();
  const cleanRomaji = String(anime.romajiTitle || '').trim();
  const cleanTitle = cleanEnglish || cleanRomaji || String(anime.title || '').trim();
  const cleanAnime = {
    ...anime,
    id,
    title: cleanTitle,
    englishTitle: cleanEnglish || cleanTitle,
    romajiTitle: cleanRomaji || cleanTitle,
  };
  delete cleanAnime.titleRu;
  delete cleanAnime.titleKk;
  return res.json({
    success: true,
    data: cleanAnime,
  });
});

// GET /api/animes/:id/artwork
// All backdrops/posters/stills strictly from TMDB; all logos strictly from Fanart.tv
app.get('/api/animes/:id/artwork', async (req, res) => {
  const animeId = String(req.params.id || '').trim();
  if (!isValidAnilistId(animeId)) {
    return res.status(400).json({
      success: false,
      error: 'Жарамды anilistId (бүтін сан) қажет',
    });
  }
  const queryTitles = [
    req.query.englishTitle,
    req.query.romajiTitle,
    req.query.title,
  ].filter(Boolean);
  const forceRefresh = req.query.refresh === 'true' || req.query.refresh === '1';

  try {
    const db = getDb();
    const artwork = await resolveAnimeArtwork({
      db,
      mutateDb,
      animeId,
      queryTitles,
      forceRefresh,
    });
    return res.json({
      success: true,
      ...artwork,
      data: artwork,
    });
  } catch (err) {
    return res.status(500).json({
      success: false,
      error: 'TMDB/Fanart арт-деректерін жүктеу кезінде қате шықты',
      details: err.message,
    });
  }
});

// GET /api/animes/:id/seasons/:seasonNumber
app.get('/api/animes/:id/seasons/:seasonNumber', async (req, res) => {
  const animeId = String(req.params.id || '').trim();
  if (!isValidAnilistId(animeId)) {
    return res.status(400).json({
      success: false,
      error: 'Жарамды anilistId (бүтін сан) қажет',
    });
  }
  const forceRefresh = req.query.refresh === 'true' || req.query.refresh === '1';

  try {
    const db = getDb();
    const artwork = await resolveAnimeArtwork({
      db,
      mutateDb,
      animeId,
      forceRefresh,
    });
    return res.json({
      success: true,
      ...artwork,
      data: artwork,
    });
  } catch (err) {
    return res.status(500).json({
      success: false,
      error: 'Маусым деректерін жүктеу кезінде қате шықты',
      details: err.message,
    });
  }
});

// GET /api/stream/external?anilistId=...&episode=1&type=sub|dub|animevost
// Resolves AllAnime Sub/Dub or AnimeVost direct streams via 100% CORS-free proxy
app.get('/api/stream/external', async (req, res) => {
  const anilistId = String(req.query.anilistId || req.query.animeId || req.query.id || '').trim();
  const title = String(req.query.title || '').trim();
  const englishTitle = String(req.query.englishTitle || '').trim();
  const romajiTitle = String(req.query.romajiTitle || '').trim();
  const year = Number(req.query.year || 0) || null;
  const format = String(req.query.format || '').trim() || null;
  const totalEpisodes = Number(req.query.totalEpisodes || 0) || null;
  const episode = Math.max(1, Number(req.query.episode || 1) || 1);
  const rawType = String(req.query.type || 'sub').trim().toLowerCase();
  const type =
    rawType === 'animevost'
      ? 'animevost'
      : rawType === 'dreamcast' || rawType === 'sovetromantica'
        ? 'dreamcast'
        : rawType === 'dub'
          ? 'dub'
          : 'sub';

  if (!isValidAnilistId(anilistId)) {
    return res.status(400).json({
      success: false,
      status: 'none',
      unavailable: true,
      error: 'Бұл аниме әзірге қолжетімсіз',
    });
  }

  const proxyBaseUrl = `${req.protocol}://${req.get('host')}`;
  try {
    const mapping = await resolvePlaybackMapping({
      anilistId,
      englishTitle,
      romajiTitle,
      title,
      titles: [englishTitle, title, romajiTitle].filter(Boolean),
      year,
      format,
    });
    const playCheck = evaluateStrictPlayback(mapping, {
      episode,
      year,
      totalEpisodes,
    });
    if (!playCheck.allowed) {
      return res.status(404).json({
        success: false,
        status: 'none',
        unavailable: true,
        error: 'Бұл аниме әзірге қолжетімсіз',
      });
    }

    let stream = null;
    if (type === 'animevost') {
      const vost = mapping?.sources?.animevost || {};
      if (vost.id) {
        stream = await fetchAnimeVostEpisode({
          animevostId: vost.id,
          episodeNumber: Math.max(1, episode + Number(vost.episodeOffset || 0)),
          proxyBaseUrl,
        });
      }
    } else if (type === 'dreamcast' || type === 'sovetromantica') {
      const dc = mapping?.sources?.dreamcast || {};
      if (dc.url) {
        stream = await fetchDreamCastEpisode({
          releaseUrl: dc.url,
          episodeNumber: Math.max(1, episode + Number(dc.episodeOffset || 0)),
          proxyBaseUrl,
        });
      }
    } else {
      const allSrc = mapping?.sources?.allanime || {};
      const extSrc = mapping?.sources?.external || {};
      const targetEp = Math.max(
        1,
        episode + Number(allSrc.episodeOffset || extSrc.episodeOffset || 0),
      );
      stream = await fetchAllAnimeEpisodeStream({
        showId: allSrc.showId,
        anilistId,
        malId: mapping?.mal,
        englishTitle,
        romajiTitle,
        title,
        year,
        format,
        mappedExtSlug: type === 'dub' ? extSrc.dubId : extSrc.subId,
        episode: targetEp,
        translationType: type,
        proxyBaseUrl,
      });
    }

    if (!stream || !stream.videoUrl) {
      return res.status(404).json({
        success: false,
        status: playCheck.status,
        error: 'Бұл серияға сыртқы ағын табылмады',
      });
    }
    return res.json({
      success: true,
      status: playCheck.status,
      ...stream,
      data: stream,
    });
  } catch (err) {
    return res.status(500).json({
      success: false,
      error: 'Сыртқы ағынды алу кезінде қате шықты',
      details: err.message,
    });
  }
});

// GET /api/animes/:id/episodes?episode=1
// Strictly 4-voiceover aggregator bound to integer anilistId:
// 1) AniLibria, 2) AnimeVost, 3) Оригинал (Жапонша), 4) English Dub
app.get('/api/animes/:id/episodes', async (req, res) => {
  const animeId = String(req.params.id || '').trim();
  const episode = Math.max(1, Number(req.query.episode || 1) || 1);
  if (!isValidAnilistId(animeId)) {
    return res.status(400).json({
      success: false,
      animeId,
      episodeNumber: episode,
      status: 'none',
      unavailable: true,
      error: 'Бұл аниме әзірге қолжетімсіз',
      dubs: [],
      episodes: [],
    });
  }

  const englishTitle = String(req.query.englishTitle || '').trim();
  const romajiTitle = String(req.query.romajiTitle || '').trim();
  const title = String(req.query.title || '').trim();
  const queryTitles = [englishTitle, title, romajiTitle].filter(Boolean);
  const year = Number(req.query.year || 0) || null;
  const format = String(req.query.format || '').trim() || null;
  const totalEpisodes = Number(req.query.totalEpisodes || 0) || null;
  const proxyBaseUrl = `${req.protocol}://${req.get('host')}`;

  try {
    const db = getDb();
    const aggregated = await aggregateEpisodeDubs({
      db,
      animeId,
      episode,
      englishTitle,
      romajiTitle,
      title,
      queryTitles,
      year,
      format,
      totalEpisodes,
      proxyBaseUrl,
    });
    return res.json({
      success: true,
      ...aggregated,
    });
  } catch (err) {
    return res.status(500).json({
      success: false,
      error: 'Озвучкаларды жинау кезінде қате орын алды',
      details: err.message,
    });
  }
});

// POST /api/report-mapping — User reports wrong video mapping -> saved to backend/data/reports.json
const REPORTS_FILE_PATH = path.join(__dirname, 'data', 'reports.json');
let reportWriteQueue = Promise.resolve();

app.post('/api/report-mapping', async (req, res) => {
  const body = req.body || {};
  const anilistId = String(body.anilistId || body.animeId || '').trim();
  const episode = Math.max(1, Number(body.episode || body.episodeNumber || 1) || 1);
  const voiceover = String(body.voiceover || body.dubName || body.dubId || 'AniLibria').trim();

  if (!isValidAnilistId(anilistId)) {
    return res.status(400).json({
      success: false,
      error: 'Жарамды anilistId міндетті',
    });
  }

  const report = {
    anilistId,
    episode,
    voiceover,
    timestamp: new Date().toISOString(),
  };

  try {
    await (reportWriteQueue = reportWriteQueue.then(async () => {
      await fs.promises.mkdir(path.dirname(REPORTS_FILE_PATH), { recursive: true });
      let list = [];
      try {
        if (fs.existsSync(REPORTS_FILE_PATH)) {
          const raw = await fs.promises.readFile(REPORTS_FILE_PATH, 'utf8');
          const parsed = JSON.parse(raw);
          if (Array.isArray(parsed)) list = parsed;
        }
      } catch (_) {}
      list.push(report);
      const tmp = `${REPORTS_FILE_PATH}.tmp`;
      await fs.promises.writeFile(tmp, `${JSON.stringify(list, null, 2)}\n`, 'utf8');
      await fs.promises.rename(tmp, REPORTS_FILE_PATH);
    }));

    return res.status(201).json({
      success: true,
      message: 'Хабарлама жіберілді',
      data: report,
    });
  } catch (err) {
    return res.status(500).json({
      success: false,
      error: 'Хабарламаны сақтау кезінде қате шықты',
      details: err.message,
    });
  }
});

async function createOrUpsertAnime(req, res) {
  const body = req.body || {};
  const englishTitle = String(body.englishTitle || body.title || '').trim();
  const romajiTitle = String(body.romajiTitle || body.title || englishTitle).trim();
  const title = englishTitle || romajiTitle;
  if (!title) {
    return res.status(400).json({
      success: false,
      error: 'Аниме атауы (title) міндетті',
    });
  }

  const nowIso = new Date().toISOString();
  const id = String(body.id || '').trim() || String(Date.now());
  const genres = Array.isArray(body.genres)
    ? body.genres.map((g) => String(g).trim()).filter(Boolean)
    : String(body.genres || '')
      .split(',')
      .map((g) => g.trim())
      .filter(Boolean);

  const anime = await mutateDb((db) => {
    const existingIdx = db.animes.findIndex((a) => String(a.id) === id);
    const existing = existingIdx >= 0 ? db.animes[existingIdx] : null;
    const item = {
      id,
      title,
      englishTitle,
      romajiTitle,
      posterUrl: String(body.posterUrl || existing?.posterUrl || '').trim(),
      coverUrl: String(body.coverUrl || body.posterUrl || existing?.coverUrl || '').trim(),
      rating: Number(body.rating ?? existing?.rating ?? 8.5),
      year: String(body.year || existing?.year || new Date().getFullYear()),
      synopsis: String(body.synopsis || existing?.synopsis || '').trim(),
      episodes: Number(body.episodes ?? existing?.episodes ?? 12),
      genres: genres.length > 0 ? genres : existing?.genres || ['Action'],
      status: String(body.status || existing?.status || 'RELEASING').trim(),
      format: String(body.format || existing?.format || 'TV').trim(),
      duration: Number(body.duration ?? existing?.duration ?? 24),
      studio: String(body.studio || existing?.studio || 'Arigato Studio').trim(),
      views: Number(existing?.views ?? body.views ?? 0),
      isNew: body.isNew !== undefined ? Boolean(body.isNew) : true,
      createdAt: existing?.createdAt || nowIso,
    };

    if (existingIdx >= 0) {
      db.animes[existingIdx] = item;
    } else {
      db.animes.unshift(item);
    }
    return item;
  });

  return res.status(201).json({
    success: true,
    data: anime,
  });
}

app.post('/api/animes', createOrUpsertAnime);

// ---------------------------------------------------------------------------
// 3. BOOKMARKS (NO STALE CACHE + IMMEDIATE DB SYNC)
// ---------------------------------------------------------------------------
function getCallerBookmarkFilter(req) {
  const identity = extractCallerIdentity(req);
  return {
    userEmail: identity.email || null,
    userId: identity.id || null,
  };
}

app.get('/api/bookmarks', (req, res) => {
  const db = getDb();
  const { userEmail, userId } = getCallerBookmarkFilter(req);

  let items = db.bookmarks;
  if (userEmail || userId) {
    const userScoped = db.bookmarks.filter((b) => {
      const bEmail = String(b.userEmail || '').toLowerCase();
      const bUserId = String(b.userId || '');
      if (userEmail && bEmail === userEmail) return true;
      if (userId && bUserId === userId) return true;
      // Include legacy unscoped bookmarks so previously saved items stay visible
      if (!bEmail && !bUserId) return true;
      return false;
    });
    items = userScoped;
  }

  res.json({
    success: true,
    count: items.length,
    data: items,
  });
});

app.post('/api/bookmarks', async (req, res) => {
  const body = req.body || {};
  const animeId = String(body.animeId || body.id || '').trim();
  if (!isValidAnilistId(animeId)) {
    return res.status(400).json({
      success: false,
      error: 'Valid integer "animeId" (anilistId) is required',
    });
  }

  const identity = extractCallerIdentity(req);
  const nowIso = new Date().toISOString();

  const savedItem = await mutateDb((db) => {
    const item = {
      animeId,
      id: animeId,
      title: String(body.title || `Anime #${animeId}`).trim(),
      posterUrl: String(body.posterUrl || '').trim(),
      status: String(body.status || 'saved').trim(),
      userEmail: identity.email || undefined,
      userId: identity.id || undefined,
      savedAt: nowIso,
      ...(body.anime && typeof body.anime === 'object' ? { anime: body.anime } : {}),
    };

    const idx = db.bookmarks.findIndex((b) => String(b.animeId || b.id) === animeId);
    if (idx >= 0) {
      db.bookmarks[idx] = { ...db.bookmarks[idx], ...item };
    } else {
      db.bookmarks.unshift(item);
    }
    return item;
  });

  return res.status(201).json({
    success: true,
    data: savedItem,
  });
});

app.post('/api/bookmarks/toggle', async (req, res) => {
  const body = req.body || {};
  const animeId = String(body.animeId || body.id || '').trim();
  if (!isValidAnilistId(animeId)) {
    return res.status(400).json({
      success: false,
      error: 'Valid integer "animeId" (anilistId) is required',
    });
  }

  const identity = extractCallerIdentity(req);
  const nowIso = new Date().toISOString();

  const result = await mutateDb((db) => {
    const existingIdx = db.bookmarks.findIndex(
      (b) => String(b.animeId || b.id) === animeId,
    );

    const hasExplicitTarget = typeof body.isSaved === 'boolean';
    const shouldBeSaved = hasExplicitTarget ? body.isSaved : existingIdx < 0;

    if (!shouldBeSaved) {
      if (existingIdx >= 0) {
        db.bookmarks.splice(existingIdx, 1);
      }
      return { isSaved: false, count: db.bookmarks.length };
    }

    const item = {
      animeId,
      id: animeId,
      title: String(body.title || `Anime #${animeId}`).trim(),
      posterUrl: String(body.posterUrl || '').trim(),
      status: String(body.status || 'saved').trim(),
      userEmail: identity.email || undefined,
      userId: identity.id || undefined,
      savedAt: nowIso,
      ...(body.anime && typeof body.anime === 'object' ? { anime: body.anime } : {}),
    };

    if (existingIdx >= 0) {
      db.bookmarks[existingIdx] = { ...db.bookmarks[existingIdx], ...item };
    } else {
      db.bookmarks.unshift(item);
    }

    return { isSaved: true, count: db.bookmarks.length, item };
  });

  return res.json({
    success: true,
    isSaved: result.isSaved,
    animeId,
    count: result.count,
    ...(result.item ? { data: result.item } : {}),
  });
});

app.delete('/api/bookmarks/:animeId', async (req, res) => {
  const animeId = String(req.params.animeId).trim();
  const removed = await mutateDb((db) => {
    const before = db.bookmarks.length;
    db.bookmarks = db.bookmarks.filter((b) => String(b.animeId || b.id) !== animeId);
    return db.bookmarks.length < before;
  });

  if (!removed) {
    return res.status(404).json({
      success: false,
      error: 'Bookmark not found',
    });
  }

  return res.json({
    success: true,
    message: 'Bookmark deleted',
    animeId,
  });
});

app.delete('/api/bookmarks', async (req, res) => {
  await mutateDb((db) => {
    db.bookmarks = [];
  });
  return res.json({
    success: true,
    message: 'All bookmarks cleared',
  });
});

// ---------------------------------------------------------------------------
// 4. WATCH HISTORY & PLAYBACK ANALYTICS
// ---------------------------------------------------------------------------
app.get('/api/history', (req, res) => {
  const db = getDb();
  const sorted = db.history
    .slice()
    .sort((a, b) => String(b.updatedAt || '').localeCompare(String(a.updatedAt || '')));
  res.json({
    success: true,
    count: sorted.length,
    data: sorted,
  });
});

app.put('/api/history', async (req, res) => {
  const body = req.body || {};
  const animeId = String(body.animeId || body.id || '').trim();
  if (!isValidAnilistId(animeId)) {
    return res.status(400).json({
      success: false,
      error: 'Valid integer "animeId" (anilistId) is required',
    });
  }

  const identity = extractCallerIdentity(req);
  const nowIso = new Date().toISOString();
  const episodeNumber = Math.max(1, Number(body.episodeNumber ?? body.episode ?? 1) || 1);
  const positionSeconds = Math.max(0, Number(body.positionSeconds ?? 0) || 0);
  const durationSeconds = Math.max(0, Number(body.durationSeconds ?? 0) || 0);
  const selectedVoiceover =
    body.selectedVoiceover !== undefined
      ? body.selectedVoiceover
      : body.voiceover ?? null;
  const selectedLanguage = body.selectedLanguage ?? null;

  const entry = await mutateDb((db) => {
    const existingIdx = db.history.findIndex((h) => String(h.animeId) === animeId);
    const existing = existingIdx >= 0 ? db.history[existingIdx] : null;

    const watchedSet = new Set(
      Array.isArray(existing?.watchedEpisodes) ? existing.watchedEpisodes : [],
    );
    if (Array.isArray(body.watchedEpisodes)) {
      for (const ep of body.watchedEpisodes) {
        const n = Number(ep);
        if (Number.isFinite(n) && n > 0) watchedSet.add(n);
      }
    }
    if (durationSeconds > 0 && positionSeconds / durationSeconds >= 0.85) {
      watchedSet.add(episodeNumber);
    }

    const item = {
      animeId,
      title: String(body.title || existing?.title || `Anime #${animeId}`).trim(),
      posterUrl: String(body.posterUrl || existing?.posterUrl || '').trim(),
      episode: episodeNumber,
      episodeNumber,
      positionSeconds,
      durationSeconds,
      voiceover: selectedVoiceover ?? existing?.selectedVoiceover ?? null,
      selectedVoiceover: selectedVoiceover ?? existing?.selectedVoiceover ?? null,
      selectedLanguage: selectedLanguage ?? existing?.selectedLanguage ?? null,
      watchedEpisodes: Array.from(watchedSet).sort((a, b) => a - b),
      userEmail: identity.email || existing?.userEmail || undefined,
      userId: identity.id || existing?.userId || undefined,
      updatedAt: String(body.updatedAt || nowIso),
      ...(body.anime && typeof body.anime === 'object'
        ? { anime: body.anime }
        : existing?.anime
          ? { anime: existing.anime }
          : {}),
    };

    if (existingIdx >= 0) {
      db.history[existingIdx] = item;
    } else {
      db.history.unshift(item);
    }

    // Track analytics: increment views when new history entry or new episode starts
    const animeRecord = db.animes.find((a) => String(a.id) === animeId);
    const isNewWatchEvent =
      !existing ||
      existing.episodeNumber !== episodeNumber ||
      positionSeconds < existing.positionSeconds;

    if (animeRecord && isNewWatchEvent) {
      animeRecord.views = Number(animeRecord.views || 0) + 1;
    }

    const vo = String(item.selectedVoiceover || '').trim();
    if (vo && (!existing || existing.selectedVoiceover !== vo)) {
      db.analytics.voiceoverCounts[vo] = Number(db.analytics.voiceoverCounts[vo] || 0) + 1;
    }

    const lang = String(item.selectedLanguage || '').trim().toLowerCase();
    if (['kk', 'ru', 'en'].includes(lang) && (!existing || existing.selectedLanguage !== lang)) {
      db.analytics.languageCounts[lang] = Number(db.analytics.languageCounts[lang] || 0) + 1;
    }

    return item;
  });

  return res.json({
    success: true,
    data: entry,
  });
});

app.delete('/api/history/:animeId', async (req, res) => {
  const animeId = String(req.params.animeId).trim();
  const removed = await mutateDb((db) => {
    const before = db.history.length;
    db.history = db.history.filter((h) => String(h.animeId) !== animeId);
    return db.history.length < before;
  });
  if (!removed) {
    return res.status(404).json({ success: false, error: 'History item not found' });
  }
  return res.json({ success: true, message: 'History deleted', animeId });
});

app.delete('/api/history', async (req, res) => {
  await mutateDb((db) => {
    db.history = [];
  });
  return res.json({ success: true, message: 'All watch history cleared' });
});

// ---------------------------------------------------------------------------
// 5. PUBLIC NOTIFICATIONS & WATCH ANALYTICS
// ---------------------------------------------------------------------------
app.post('/api/analytics/watch', async (req, res) => {
  const body = req.body || {};
  const animeId = String(body.animeId || '').trim();
  const dubName = String(body.dubName || body.voiceover || body.dubId || '').trim();
  const dubId = String(body.dubId || '').trim();
  const lang = String(body.language || '').trim().toLowerCase();
  const episodeNumber = Math.max(1, Number(body.episodeNumber ?? 1) || 1);
  const positionSeconds = Math.max(0, Number(body.positionSeconds ?? 0) || 0);
  const durationSeconds = Math.max(0, Number(body.durationSeconds ?? 0) || 0);
  const identity = extractCallerIdentity(req);

  const recorded = await mutateDb((db) => {
    if (dubName) {
      db.analytics.voiceoverCounts[dubName] =
        Number(db.analytics.voiceoverCounts[dubName] || 0) + 1;
    }
    if (['kk', 'ru', 'en'].includes(lang)) {
      db.analytics.languageCounts[lang] =
        Number(db.analytics.languageCounts[lang] || 0) + 1;
    }
    if (animeId) {
      const animeRecord = db.animes.find((a) => String(a.id) === animeId);
      if (animeRecord) {
        animeRecord.views = Number(animeRecord.views || 0) + 1;
      }
      const histIdx = db.history.findIndex((h) => String(h.animeId) === animeId);
      if (histIdx >= 0) {
        db.history[histIdx] = {
          ...db.history[histIdx],
          episodeNumber,
          episode: episodeNumber,
          positionSeconds,
          ...(durationSeconds > 0 ? { durationSeconds } : {}),
          selectedVoiceover: dubId || dubName || db.history[histIdx].selectedVoiceover,
          voiceover: dubName || dubId || db.history[histIdx].voiceover,
          selectedLanguage: lang || db.history[histIdx].selectedLanguage,
          updatedAt: new Date().toISOString(),
        };
      } else if (body.title) {
        db.history.unshift({
          animeId,
          title: String(body.title).trim(),
          posterUrl: String(body.posterUrl || '').trim(),
          episode: episodeNumber,
          episodeNumber,
          positionSeconds,
          durationSeconds,
          voiceover: dubName || dubId,
          selectedVoiceover: dubId || dubName,
          selectedLanguage: lang || null,
          watchedEpisodes: [],
          userEmail: identity.email || undefined,
          updatedAt: new Date().toISOString(),
        });
      }
    }
    return { animeId, dubId, dubName, language: lang };
  });

  return res.json({ success: true, data: recorded });
});

app.get('/api/notifications', (req, res) => {
  const db = getDb();
  const items = db.notifications
    .slice()
    .sort((a, b) => String(b.createdAt || '').localeCompare(String(a.createdAt || '')));
  res.json({
    success: true,
    count: items.length,
    data: items,
  });
});

// ---------------------------------------------------------------------------
// 6. SUPER ADMIN ENDPOINTS (/api/admin/...)
// ---------------------------------------------------------------------------
const KZ_MONTHS = ['Қаң', 'Ақп', 'Нау', 'Сәу', 'Мам', 'Мау', 'Шіл', 'Там', 'Қыр', 'Қаз', 'Қар', 'Жел'];

app.get('/api/admin/stats', (req, res) => {
  const db = getDb();
  const now = new Date();
  const todayKey = now.toISOString().slice(0, 10);
  const currentYear = now.getUTCFullYear();

  const totalUsers = db.users.length;
  const bannedUsers = db.users.filter((u) => u.isBanned === true).length;
  const googleUsers = db.users.filter((u) => u.authProvider === 'google').length;
  const emailUsers = totalUsers - googleUsers;

  // DAU: unique users active today (from analytics + lastLoginAt today)
  const todaySet = new Set(
    Array.isArray(db.analytics.dailyActiveUsers[todayKey])
      ? db.analytics.dailyActiveUsers[todayKey]
      : [],
  );
  for (const u of db.users) {
    if (String(u.lastLoginAt || '').slice(0, 10) === todayKey) {
      todaySet.add(u.email || u.id);
    }
  }
  const dau = todaySet.size;

  // MAU: unique users active over past 30 days
  const thirtyDaysAgo = new Date(now.getTime() - 30 * 24 * 60 * 60 * 1000);
  const mauSet = new Set();
  for (const [dKey, list] of Object.entries(db.analytics.dailyActiveUsers)) {
    const dt = new Date(dKey);
    if (!Number.isNaN(dt.getTime()) && dt >= thirtyDaysAgo && Array.isArray(list)) {
      for (const item of list) mauSet.add(item);
    }
  }
  for (const u of db.users) {
    const dt = new Date(u.lastLoginAt || u.createdAt || 0);
    if (!Number.isNaN(dt.getTime()) && dt >= thirtyDaysAgo) {
      mauSet.add(u.email || u.id);
    }
  }
  const currentMonthKey = now.toISOString().slice(0, 7);
  const recordedCurrentMonthUnique = Number(
    db.analytics.monthlyTraffic[currentMonthKey]?.uniqueUsers || 0,
  );
  const mau = Math.max(mauSet.size, recordedCurrentMonthUnique);

  // Yearly 12-month traffic chart
  const yearlyTraffic = [];
  for (let m = 0; m < 12; m += 1) {
    const monthStr = String(m + 1).padStart(2, '0');
    const key = `${currentYear}-${monthStr}`;
    const stored = db.analytics.monthlyTraffic[key] || { visits: 0, uniqueUsers: 0 };
    const monthLogins = db.users.filter((u) =>
      String(u.lastLoginAt || u.createdAt || '').startsWith(key),
    ).length;
    yearlyTraffic.push({
      monthKey: key,
      label: KZ_MONTHS[m],
      visits: Number(stored.visits || 0),
      uniqueUsers: Math.max(Number(stored.uniqueUsers || 0), monthLogins),
    });
  }

  // Daily 14-day traffic chart
  const dailyTraffic = [];
  for (let i = 13; i >= 0; i -= 1) {
    const d = new Date(now.getTime() - i * 24 * 60 * 60 * 1000);
    const key = d.toISOString().slice(0, 10);
    const visits = Number(db.analytics.dailyVisits[key] || 0);
    const uniqueCount = Array.isArray(db.analytics.dailyActiveUsers[key])
      ? db.analytics.dailyActiveUsers[key].length
      : 0;
    dailyTraffic.push({
      dateKey: key,
      label: key.slice(5), // MM-DD
      visits,
      dau: uniqueCount,
    });
  }

  // Top Viewed Animes
  const historyCountsByAnime = {};
  for (const h of db.history) {
    const aid = String(h.animeId || '');
    if (aid) historyCountsByAnime[aid] = (historyCountsByAnime[aid] || 0) + 1;
  }

  const bookmarkCountsByAnime = {};
  const bookmarkMetaByAnime = {};
  for (const b of db.bookmarks) {
    const aid = String(b.animeId || b.id || '');
    if (aid) {
      bookmarkCountsByAnime[aid] = (bookmarkCountsByAnime[aid] || 0) + 1;
      bookmarkMetaByAnime[aid] = b;
    }
  }

  const animeMap = new Map(db.animes.map((a) => [String(a.id), a]));
  const topViewedAnimes = db.animes
    .map((a) => ({
      id: a.id,
      title: a.englishTitle || a.title || a.romajiTitle,
      englishTitle: a.englishTitle || a.title,
      posterUrl: a.posterUrl,
      rating: a.rating || 0,
      status: a.status || 'TV',
      views: Number(a.views || 0) + Number(historyCountsByAnime[a.id] || 0),
      historyWatchers: Number(historyCountsByAnime[a.id] || 0),
      bookmarkCount: Number(bookmarkCountsByAnime[a.id] || 0),
    }))
    .sort((a, b) => b.views - a.views)
    .slice(0, 10);

  // Top Bookmarked Animes (merges live bookmarks + catalog)
  const allBookmarkedIds = new Set([
    ...Object.keys(bookmarkCountsByAnime),
  ]);
  const topBookmarkedAnimes = Array.from(allBookmarkedIds)
    .map((aid) => {
      const cat = animeMap.get(aid);
      const bm = bookmarkMetaByAnime[aid];
      return {
        id: aid,
        title: cat?.englishTitle || cat?.title || cat?.romajiTitle || bm?.title || bm?.anime?.title || `Anime #${aid}`,
        posterUrl: cat?.posterUrl || bm?.posterUrl || bm?.anime?.posterUrl || '',
        rating: cat?.rating || bm?.anime?.rating || 8.5,
        bookmarkCount: bookmarkCountsByAnime[aid] || 0,
      };
    })
    .sort((a, b) => b.bookmarkCount - a.bookmarkCount)
    .slice(0, 10);

  // Language & Voiceover Analytics
  const langTotals = {
    kk: Number(db.analytics.languageCounts?.kk || 0),
    ru: Number(db.analytics.languageCounts?.ru || 0),
    en: Number(db.analytics.languageCounts?.en || 0),
  };
  const langSum = Math.max(1, langTotals.kk + langTotals.ru + langTotals.en);
  const languageBreakdown = [
    {
      code: 'kk',
      label: 'Қазақша (KK)',
      count: langTotals.kk,
      percent: Math.round((langTotals.kk / langSum) * 100),
    },
    {
      code: 'ru',
      label: 'Орысша (RU)',
      count: langTotals.ru,
      percent: Math.round((langTotals.ru / langSum) * 100),
    },
    {
      code: 'en',
      label: 'Ағылшынша (EN)',
      count: langTotals.en,
      percent: Math.round((langTotals.en / langSum) * 100),
    },
  ];

  const voEntries = Object.entries(db.analytics.voiceoverCounts || {});
  const voSum = Math.max(
    1,
    voEntries.reduce((acc, [, v]) => acc + Number(v || 0), 0),
  );
  const voiceoverBreakdown = voEntries
    .map(([name, count]) => ({
      name,
      count: Number(count || 0),
      percent: Math.round((Number(count || 0) / voSum) * 100),
    }))
    .sort((a, b) => b.count - a.count);

  const totalViews = db.animes.reduce((acc, a) => acc + Number(a.views || 0), 0);

  res.json({
    success: true,
    generatedAt: now.toISOString(),
    overview: {
      totalUsers,
      activeUsers: totalUsers - bannedUsers,
      bannedUsers,
      googleUsers,
      emailUsers,
      dau,
      mau,
      totalAnimes: db.animes.length,
      totalBookmarks: db.bookmarks.length,
      totalHistory: db.history.length,
      totalNotifications: db.notifications.length,
      totalViews,
    },
    yearlyTraffic,
    dailyTraffic,
    topViewedAnimes,
    topBookmarkedAnimes,
    languageBreakdown,
    voiceoverBreakdown,
    newAnimes: db.animes
      .slice()
      .sort((a, b) => String(b.createdAt || '').localeCompare(String(a.createdAt || '')))
      .slice(0, 12),
    recentNotifications: db.notifications.slice(0, 10),
  });
});

// GET /api/admin/users
app.get('/api/admin/users', (req, res) => {
  const db = getDb();
  const q = String(req.query.q || '').trim().toLowerCase();
  let users = db.users.map(sanitizeUser);
  if (q) {
    users = users.filter(
      (u) =>
        String(u.email || '').toLowerCase().includes(q) ||
        String(u.name || '').toLowerCase().includes(q) ||
        String(u.username || '').toLowerCase().includes(q),
    );
  }
  users.sort((a, b) =>
    String(b.lastLoginAt || b.createdAt || '').localeCompare(
      String(a.lastLoginAt || a.createdAt || ''),
    ),
  );
  res.json({
    success: true,
    count: users.length,
    data: users,
  });
});

// POST /api/admin/users/:id/ban
app.post('/api/admin/users/:id/ban', async (req, res) => {
  const identifier = decodeURIComponent(String(req.params.id || '')).trim();
  const explicitBan = req.body && typeof req.body.isBanned === 'boolean'
    ? req.body.isBanned
    : null;
  const reason = String(req.body?.reason || '').trim();

  const updated = await mutateDb((db) => {
    const user = findUserByIdentifier(db, { id: identifier, email: identifier });
    if (!user) return null;

    const nextBanned = explicitBan !== null ? explicitBan : !Boolean(user.isBanned);
    user.isBanned = nextBanned;
    user.bannedAt = nextBanned ? new Date().toISOString() : null;
    user.banReason = nextBanned ? reason || 'Админ шешімімен бұғатталды' : null;
    return user;
  });

  if (!updated) {
    return res.status(404).json({
      success: false,
      error: 'Қолданушы табылмады',
    });
  }

  return res.json({
    success: true,
    message: updated.isBanned
      ? 'Қолданушы бұғатталды'
      : 'Қолданушы бұғаттан шығарылды',
    user: sanitizeUser(updated),
  });
});

// GET/POST/DELETE /api/admin/animes
app.get('/api/admin/animes', (req, res) => {
  const db = getDb();
  res.json({
    success: true,
    count: db.animes.length,
    data: db.animes,
  });
});

app.post('/api/admin/animes', createOrUpsertAnime);

// GET /api/admin/dubs — list all admin-added custom voiceover links
app.get('/api/admin/dubs', (req, res) => {
  const db = getDb();
  const animeMap = new Map(db.animes.map((a) => [String(a.id), a]));
  const items = (db.episodeDubs || [])
    .slice()
    .sort((a, b) => String(b.createdAt || '').localeCompare(String(a.createdAt || '')))
    .map((d) => ({
      ...d,
      animeTitle:
        d.animeTitle ||
        animeMap.get(String(d.animeId))?.englishTitle ||
        animeMap.get(String(d.animeId))?.title ||
        animeMap.get(String(d.animeId))?.romajiTitle ||
        `Anime #${d.animeId}`,
    }));
  res.json({ success: true, count: items.length, data: items });
});

// POST /api/admin/animes/:id/episodes — add or update a custom voiceover stream (.mp4 / .m3u8)
app.post('/api/admin/animes/:id/episodes', async (req, res) => {
  const animeId = String(req.params.id || '').trim();
  const body = req.body || {};
  const dubName = String(body.dubName || body.name || '').trim();
  const videoUrl = String(body.videoUrl || body.url || '').trim();
  const episodeNumber = Math.max(0, Number(body.episodeNumber ?? body.episode ?? 1) || 1);
  const language = String(body.language || 'kk').trim().toLowerCase();
  const kind = String(body.kind || 'dub').trim().toLowerCase();
  const subtitleUrl = body.subtitleUrl ? String(body.subtitleUrl).trim() : null;

  if (!animeId || !dubName || !videoUrl) {
    return res.status(400).json({
      success: false,
      error: 'animeId, dubName және videoUrl (.mp4/.m3u8) міндетті',
    });
  }

  const dubSlug = dubName
    .toLowerCase()
    .replace(/[^\p{L}\p{N}]+/gu, '_')
    .replace(/^_|_$/g, '');
  const dubId = String(body.dubId || '').trim() || `custom_${dubSlug || Date.now()}`;

  const entry = await mutateDb((db) => {
    const animeRecord = db.animes.find((a) => String(a.id) === animeId);
    const animeTitle =
      String(body.animeTitle || '').trim() ||
      animeRecord?.englishTitle ||
      animeRecord?.title ||
      animeRecord?.romajiTitle ||
      `Anime #${animeId}`;

    const existingIdx = db.episodeDubs.findIndex(
      (d) =>
        String(d.animeId) === animeId &&
        Number(d.episodeNumber) === episodeNumber &&
        String(d.dubName).toLowerCase() === dubName.toLowerCase(),
    );

    const record = {
      id: existingIdx >= 0 ? db.episodeDubs[existingIdx].id : `dub_${Date.now()}_${crypto.randomBytes(2).toString('hex')}`,
      animeId,
      animeTitle,
      episodeNumber,
      dubId,
      dubName,
      language,
      kind,
      videoUrl,
      subtitleUrl,
      qualities: { HD: videoUrl },
      createdAt: new Date().toISOString(),
    };

    if (existingIdx >= 0) {
      db.episodeDubs[existingIdx] = record;
    } else {
      db.episodeDubs.unshift(record);
    }
    return record;
  });

  return res.status(201).json({
    success: true,
    data: entry,
  });
});

app.delete('/api/admin/animes/:id/episodes/:dubEntryId', async (req, res) => {
  const animeId = String(req.params.id || '').trim();
  const dubEntryId = String(req.params.dubEntryId || '').trim();
  const removed = await mutateDb((db) => {
    const before = db.episodeDubs.length;
    db.episodeDubs = db.episodeDubs.filter(
      (d) => !(String(d.animeId) === animeId && String(d.id) === dubEntryId),
    );
    return db.episodeDubs.length < before;
  });
  if (!removed) {
    return res.status(404).json({ success: false, error: 'Озвучка жазбасы табылмады' });
  }
  return res.json({ success: true, id: dubEntryId });
});

app.delete('/api/admin/animes/:id', async (req, res) => {
  const id = String(req.params.id || '').trim();
  const removed = await mutateDb((db) => {
    const before = db.animes.length;
    db.animes = db.animes.filter((a) => String(a.id) !== id);
    return db.animes.length < before;
  });
  if (!removed) {
    return res.status(404).json({ success: false, error: 'Аниме табылмады' });
  }
  return res.json({ success: true, id });
});

// GET/POST/DELETE /api/admin/notifications
app.get('/api/admin/notifications', (req, res) => {
  const db = getDb();
  res.json({
    success: true,
    count: db.notifications.length,
    data: db.notifications,
  });
});

app.post('/api/admin/notifications', async (req, res) => {
  const body = req.body || {};
  const title = String(body.title || '').trim();
  const message = String(body.message || body.description || '').trim();

  if (!title || !message) {
    return res.status(400).json({
      success: false,
      error: 'Хабарлама тақырыбы мен мәтіні міндетті',
    });
  }

  const notification = await mutateDb((db) => {
    const item = {
      id: `notif_${Date.now()}_${crypto.randomBytes(2).toString('hex')}`,
      title,
      message,
      tag: String(body.tag || 'Жаңалық').trim(),
      animeId: body.animeId ? String(body.animeId).trim() : null,
      posterUrl: body.posterUrl ? String(body.posterUrl).trim() : null,
      createdAt: new Date().toISOString(),
    };
    db.notifications.unshift(item);
    if (db.notifications.length > 200) {
      db.notifications = db.notifications.slice(0, 200);
    }
    return item;
  });

  return res.status(201).json({
    success: true,
    data: notification,
  });
});

app.delete('/api/admin/notifications/:id', async (req, res) => {
  const id = String(req.params.id || '').trim();
  const removed = await mutateDb((db) => {
    const before = db.notifications.length;
    db.notifications = db.notifications.filter((n) => String(n.id) !== id);
    return db.notifications.length < before;
  });
  if (!removed) {
    return res.status(404).json({ success: false, error: 'Хабарлама табылмады' });
  }
  return res.json({ success: true, id });
});

// ---------------------------------------------------------------------------
// 404 Fallback & Start
// ---------------------------------------------------------------------------
app.use((req, res) => {
  res.status(404).json({
    success: false,
    error: `Endpoint ${req.method} ${req.originalUrl} not found`,
  });
});

getDb();
initIdBridge();

app.listen(PORT, '0.0.0.0', () => {
  console.log('');
  console.log('==========================================================');
  console.log('  Arigato Play Backend & Super Admin v2.0 is running!');
  console.log(`  API Base:     http://localhost:${PORT}/api`);
  console.log(`  Super Admin:  http://localhost:${PORT}/admin`);
  console.log('==========================================================');
  console.log('');
});
