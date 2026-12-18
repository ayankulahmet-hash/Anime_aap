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

const {
  initDatabase,
  checkDbHealth,
  getHealthCountsSql,
  listUsersSql,
  findUserByIdentifierSql,
  insertUserDirect,
  updateUserLastLoginSql,
  updateUserProfileDirect,
  setUserBanStatusSql,
  resolveAuthenticatedUserSql,
  getUserSavedLibrarySql,
  upsertUserBookmarkSql,
  toggleUserBookmarkSql,
  deleteUserBookmarkSql,
  clearUserBookmarksSql,
  getUserHistoryLibrarySql,
  upsertUserHistorySql,
  toggleEpisodeWatchedSql,
  deleteUserHistorySql,
  clearUserHistorySql,
  listNotificationsSql,
  createNotificationSql,
  deleteNotificationSql,
  createVideoReportSql,
  listVideoReportsSql,
  updateVideoReportStatusSql,
  deleteVideoReportSql,
  setUserWatchStatusSql,
  PLAN_AI_LIMITS,
  isVerifiedAdminUser,
  computeAiQuotaFromUser,
  activateUserSubscriptionSql,
  listSubscriptionTransactionsSql,
  getAdminSubscriptionsSummarySql,
  consumeAiQuotaSql,
  getAdminStatsSql,
  getDb,
  mutateDb,
  sanitizeUser,
} = require('./src/db');
const {
  isValidAnilistId,
  resolvePlaybackMapping,
  evaluateStrictPlayback,
  getSavedAniLibriaMapping,
  persistAniLibriaReleaseIds,
} = require('./src/mapping_service');
const { aggregateEpisodeDubs } = require('./src/aggregator');
const { fetchAnimeVostEpisode } = require('./src/animevost');
const { fetchAniListImagesByIds } = require('./src/anilist_meta_service');
const { fetchAllAnimeEpisodeStream } = require('./src/allanime');
const { resolveAniLibriaStream } = require('./src/sources/anilibria');
const { resolveAnimeVostStream } = require('./src/sources/animevost');
const { resolveAllAnimeSubAndDub } = require('./src/sources/allanime');
const { resolveSovetRomanticaStreams } = require('./src/sources/sovetromantica');
const { resolveAnifyMiruroStreams } = require('./src/sources/anify_miruro');
const { withTimeout, POSITIVE_TTL_MS } = require('./src/sources/helpers');
const { fetchKodikStudios } = require('./src/kodik');
const { fetchAniListMediaById } = require('./src/anilist_meta_service');
const {
  resolveAniZoneBySlug,
  resolveExternalAnimeStream,
  handleGeneralProxy,
  handleImageProxy,
  handleHlsProxy,
  handleSubtitleProxy,
} = require('./src/external_stream');
const {
  isTmdbImageUrl,
  resolveAnimeArtwork,
  resolveBatchAnimeArtwork,
} = require('./src/artwork');
const {
  normalizeCanonicalGenre,
  fetchAniListGenreFallback,
  getHomeCatalog,
  searchCatalog,
  getGenreCatalog,
  getAnimeCatalogDetail,
  resolveArtworkByAnyId,
} = require('./src/catalog_service');
const { translateDisplayBatch } = require('./src/translator');
const { preFilterPrompt, generateAiRecommendation } = require('./src/ai_assistant');
const {
  signJwt,
  createRateLimiter,
  createAuthMiddlewares,
} = require('./src/auth_jwt');
const {
  VALID_DAYS,
  getDaySchedule,
  getFullWeeklySchedule,
  getNextAiringForTmdb,
} = require('./src/schedule_airing_service');
const {
  noCacheHeaders,
  extractCallerIdentity,
  enforceNotBanned,
  trackTraffic,
} = require('./src/middleware');

const app = express();
const PORT = process.env.PORT || 3000;

const { requireAuth, requireAdmin } = createAuthMiddlewares({
  findUserByIdentifierSql,
});

const authRateLimiter = createRateLimiter({
  windowMs: 15 * 60 * 1000,
  maxRequests: 20,
  keyPrefix: 'auth',
  message: 'Тым көп кіру/тіркелу әрекеті. 15 минуттан кейін қайталаңыз.',
});

const sensitiveRateLimiter = createRateLimiter({
  windowMs: 60 * 1000,
  maxRequests: 90,
  keyPrefix: 'sensitive',
  message: 'Сұраныс шегінен астыңыз. 1 минуттан кейін қайталаңыз.',
});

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

// Flutter Web release static hosting (backend/public/app)
const WEB_BUILD_DIR = path.join(__dirname, 'public', 'app');
const WEB_INDEX_HTML = path.join(WEB_BUILD_DIR, 'index.html');
const WEB_NO_CACHE_FILES = new Set([
  'index.html',
  'flutter_bootstrap.js',
  'flutter_service_worker.js',
  'version.json',
  'main.dart.js',
]);
const webStaticMiddleware = express.static(WEB_BUILD_DIR, {
  setHeaders: (res, filePath) => {
    const baseName = path.basename(filePath).toLowerCase();
    if (WEB_NO_CACHE_FILES.has(baseName)) {
      res.setHeader('Cache-Control', 'no-cache, no-store, must-revalidate');
      res.setHeader('Pragma', 'no-cache');
      res.setHeader('Expires', '0');
    }
  },
});
app.use((req, res, next) => {
  if (
    req.path.startsWith('/api') ||
    req.path.startsWith('/admin') ||
    req.path.startsWith('/public') ||
    !fs.existsSync(WEB_BUILD_DIR)
  ) {
    return next();
  }
  return webStaticMiddleware(req, res, next);
});

// 100% CORS-free general Media / Image / HLS & Subtitle Proxy (registered before analytics/no-cache middleware)
app.options('/api/proxy', handleGeneralProxy);
app.head('/api/proxy', handleGeneralProxy);
app.get('/api/proxy', handleGeneralProxy);
app.options('/api/image-proxy', handleImageProxy);
app.head('/api/image-proxy', handleImageProxy);
app.get('/api/image-proxy', handleImageProxy);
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
  if (fs.existsSync(WEB_INDEX_HTML)) {
    return res.sendFile(WEB_INDEX_HTML);
  }
  return res.json({
    service: 'Arigato Play Backend & Super Admin API',
    version: '2.0.0',
    adminPanel: '/admin',
    health: '/api/health',
  });
});

app.get('/admin', (req, res) => {
  res.sendFile(path.join(__dirname, 'public', 'admin.html'));
});

app.get('/api/health', async (req, res) => {
  const [health, counts] = await Promise.all([checkDbHealth(), getHealthCountsSql()]);
  res.json({
    success: true,
    status: 'ok',
    database: health.database,
    dbHost: health.dbHost,
    dbConnected: health.dbConnected,
    tables: ['users', 'user_library', 'notifications', 'video_reports'],
    timestamp: new Date().toISOString(),
    counts,
  });
});

// ---------------------------------------------------------------------------
// 1. AUTHENTICATION, STRICT LOGIN / REGISTER SEPARATION & BAN SYSTEM
// ---------------------------------------------------------------------------
async function handleEmailRegister(req, res) {
  try {
    const body = req.body || {};
    const email = String(body.email || '').trim().toLowerCase();
    const rawName = String(body.name || body.username || '').trim();
    const password = String(body.password || '');
    const avatarUrl = String(body.avatarUrl || body.photoUrl || '').trim();
    const language = String(body.language || 'kk').trim().toLowerCase();
    const favoriteGenres = Array.isArray(body.favoriteGenres)
      ? body.favoriteGenres.map((g) => String(g).trim()).filter(Boolean)
      : [];

    if (!email || !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) {
      return res.status(400).json({
        success: false,
        code: 'INVALID_EMAIL',
        message: 'Email өрісі дұрыс толтырылуы керек',
        error: 'Email өрісі дұрыс толтырылуы керек',
      });
    }

    if (!rawName || rawName.toLowerCase() === email || rawName.includes('@')) {
      return res.status(400).json({
        success: false,
        code: 'NAME_REQUIRED',
        message: 'Аты-жөніңізді енгізіңіз',
        error: 'Аты-жөніңізді енгізіңіз',
      });
    }

    if (password.length < 6) {
      return res.status(400).json({
        success: false,
        code: 'PASSWORD_TOO_SHORT',
        message: 'Құпиясөз кемінде 6 таңбадан тұруы керек',
        error: 'Құпиясөз кемінде 6 таңбадан тұруы керек',
      });
    }

    const existing = await findUserByIdentifierSql({ email });
    if (existing) {
      if (existing.isBanned === true) {
        return res.status(403).json({
          success: false,
          code: 'USER_BANNED',
          isBanned: true,
          message: 'Сіздің аккаунтыңыз бұғатталған',
          error: 'Сіздің аккаунтыңыз бұғатталған',
        });
      }
      return res.status(409).json({
        success: false,
        code: 'ALREADY_REGISTERED',
        message: 'Бұл почта бұрын тіркелген',
        error: 'Бұл почта бұрын тіркелген',
      });
    }

    const nowIso = new Date().toISOString();
    const { salt, hash } = hashPassword(password);
    const newUser = {
      id:
        String(body.id || '').trim() ||
        `usr_${Date.now()}_${crypto.randomBytes(3).toString('hex')}`,
      name: rawName,
      username: rawName,
      email,
      avatarUrl,
      language: ['kk', 'ru', 'en'].includes(language) ? language : 'kk',
      favoriteGenres,
      kodikEnabled: true,
      isBanned: false,
      role: 'user',
      authProvider: 'email',
      createdAt: body.registeredAt ? String(body.registeredAt) : nowIso,
      lastLoginAt: nowIso,
      passwordSalt: salt,
      passwordHash: hash,
    };

    const inserted = await insertUserDirect(newUser);
    if (inserted.banned) {
      return res.status(403).json({
        success: false,
        code: 'USER_BANNED',
        isBanned: true,
        message: 'Сіздің аккаунтыңыз бұғатталған',
        error: 'Сіздің аккаунтыңыз бұғатталған',
      });
    }
    if (inserted.duplicate) {
      return res.status(409).json({
        success: false,
        code: 'ALREADY_REGISTERED',
        message: 'Бұл почта бұрын тіркелген',
        error: 'Бұл почта бұрын тіркелген',
      });
    }

    const safeUser = sanitizeUser(inserted.user);
    const token = signJwt({
      sub: safeUser.id,
      email: safeUser.email,
      role: safeUser.role || 'user',
    });
    return res.status(201).json({
      success: true,
      token,
      user: safeUser,
      data: safeUser,
    });
  } catch (err) {
    if (err && err.code === '23505') {
      return res.status(409).json({
        success: false,
        code: 'ALREADY_REGISTERED',
        message: 'Бұл почта бұрын тіркелген',
        error: 'Бұл почта бұрын тіркелген',
      });
    }
    console.error('[Arigato Auth] POST /api/auth/register failed:', err);
    return res.status(500).json({
      success: false,
      code: 'REGISTER_FAILED',
      message: 'Тіркелу кезінде серверлік қате орын алды',
      error: err?.message || 'Internal server error',
    });
  }
}

// Existing authenticated user profile metadata sync (avatar, language, favoriteGenres)
// Strictly uses JWT req.authUser — never trusts spoofed email headers or allows editing another user!
async function handleProfileUpdate(req, res) {
  try {
    const body = req.body || {};
    const authUser = req.authUser;
    if (!authUser) {
      return res.status(401).json({
        success: false,
        code: 'AUTH_REQUIRED',
        message: 'Авторизация токені қажет',
        error: 'Authorization Bearer token is required',
      });
    }
    const targetId = String(authUser.id || '').trim();
    const email = String(authUser.email || '').trim().toLowerCase();

    const rawName = String(body.name || body.username || '').trim();
    const hasAvatar = typeof body.avatarUrl === 'string' || typeof body.photoUrl === 'string';
    const avatarUrl = String(body.avatarUrl ?? body.photoUrl ?? '').trim();
    const language = String(body.language || '').trim().toLowerCase();
    const rawGenres = body.favoriteGenres ?? body.favorite_genres;
    const favoriteGenres = Array.isArray(rawGenres)
      ? rawGenres.map((g) => String(g).trim()).filter(Boolean)
      : null;
    const kodikEnabled =
      typeof body.kodikEnabled === 'boolean'
        ? body.kodikEnabled
        : typeof body.kodik_enabled === 'boolean'
          ? body.kodik_enabled
          : null;

    const outcome = await updateUserProfileDirect({
      id: targetId,
      email,
      name: rawName,
      hasAvatar,
      avatarUrl,
      language,
      favoriteGenres,
      kodikEnabled,
    });

    if (outcome.notFound) {
      return res.status(404).json({
        success: false,
        code: 'USER_NOT_FOUND',
        message: 'Мұндай аккаунт табылмады',
        error: 'Мұндай аккаунт табылмады',
      });
    }
    if (outcome.banned) {
      return res.status(403).json({
        success: false,
        code: 'USER_BANNED',
        isBanned: true,
        message: 'Сіздің аккаунтыңыз бұғатталған',
        error: 'Сіздің аккаунтыңыз бұғатталған',
      });
    }

    const safeUser = sanitizeUser(outcome.user);
    return res.json({
      success: true,
      user: safeUser,
      data: safeUser,
    });
  } catch (err) {
    console.error('[Arigato Auth] Profile update failed:', err);
    return res.status(500).json({
      success: false,
      code: 'PROFILE_UPDATE_FAILED',
      message: 'Профильді жаңарту кезінде қате орын алды',
      error: err?.message || 'Internal server error',
    });
  }
}

// POST /api/auth/register — strict new user registration ONLY (rate-limited)
app.post('/api/auth/register', authRateLimiter, handleEmailRegister);
// PUT/PATCH /api/users/:id/profile & /api/users/profile — JWT-protected profile updates ONLY
app.put('/api/users/:id/profile', sensitiveRateLimiter, requireAuth, handleProfileUpdate);
app.patch('/api/users/:id/profile', sensitiveRateLimiter, requireAuth, handleProfileUpdate);
app.patch('/api/users/profile', sensitiveRateLimiter, requireAuth, handleProfileUpdate);
app.put('/api/users/profile', sensitiveRateLimiter, requireAuth, handleProfileUpdate);
app.post('/api/users/profile', sensitiveRateLimiter, requireAuth, handleProfileUpdate);
app.post('/api/users/register', sensitiveRateLimiter, requireAuth, handleProfileUpdate);

// POST /api/auth/login — strict existing account login ONLY (rate-limited, returns signed JWT)
app.post('/api/auth/login', authRateLimiter, async (req, res) => {
  const body = req.body || {};
  const email = String(body.email || '').trim().toLowerCase();
  const password = String(body.password || '');

  if (!email || !password) {
    return res.status(401).json({
      success: false,
      code: 'INVALID_CREDENTIALS',
      message: 'Мұндай аккаунт табылмады немесе құпиясөз қате',
      error: 'Мұндай аккаунт табылмады немесе құпиясөз қате',
    });
  }

  const existing = await findUserByIdentifierSql({ email });

  if (!existing) {
    return res.status(404).json({
      success: false,
      code: 'INVALID_CREDENTIALS',
      message: 'Мұндай аккаунт табылмады немесе құпиясөз қате',
      error: 'Мұндай аккаунт табылмады немесе құпиясөз қате',
    });
  }

  if (existing.isBanned === true) {
    return res.status(403).json({
      success: false,
      code: 'USER_BANNED',
      isBanned: true,
      message: 'Сіздің аккаунтыңыз бұғатталған',
      error: 'Сіздің аккаунтыңыз бұғатталған',
    });
  }

  if (
    !existing.passwordHash ||
    !existing.passwordSalt ||
    !verifyPassword(password, existing.passwordSalt, existing.passwordHash)
  ) {
    return res.status(401).json({
      success: false,
      code: 'INVALID_CREDENTIALS',
      message: 'Мұндай аккаунт табылмады немесе құпиясөз қате',
      error: 'Мұндай аккаунт табылмады немесе құпиясөз қате',
    });
  }

  const updated = (await updateUserLastLoginSql(existing.id)) || existing;
  const safeUser = sanitizeUser(updated);
  const token = signJwt({
    sub: safeUser.id,
    email: safeUser.email,
    role: safeUser.role || 'user',
  });

  return res.json({
    success: true,
    token,
    user: safeUser,
    data: safeUser,
  });
});

// POST /api/auth/google — DISABLED (503 Service Unavailable, never creates accounts)
app.post('/api/auth/google', (req, res) => {
  return res.status(503).json({
    success: false,
    code: 'FEATURE_UNAVAILABLE',
    error: 'Бұл функция қазір жұмыс істемейді',
  });
});

// GET /api/auth/status — strictly verifies Bearer JWT and returns current user status
app.get('/api/auth/status', requireAuth, async (req, res) => {
  const safeUser = sanitizeUser(req.authUser);
  return res.json({
    success: true,
    registered: true,
    isBanned: false,
    is_banned: false,
    user: safeUser,
  });
});

// GET /api/users — ADMIN ONLY
app.get('/api/users', sensitiveRateLimiter, requireAdmin, async (req, res) => {
  try {
    const rows = await listUsersSql();
    const users = rows.map(sanitizeUser);
    return res.json({
      success: true,
      count: users.length,
      users,
      data: users,
    });
  } catch (err) {
    return res.status(500).json({ success: false, error: err.message });
  }
});

// ---------------------------------------------------------------------------
// 2. ANIME CATALOG CRUD (STRICT TMDB IMAGES ONLY)
// ---------------------------------------------------------------------------
app.get('/api/animes', async (req, res) => {
  const db = await getDb();
  let list = db.animes.slice();

  const rawGenre = String(req.query.genre || '').trim();
  const canonicalGenre = normalizeCanonicalGenre(rawGenre);
  const genreFilter = canonicalGenre.toLowerCase();
  const onlyNew = String(req.query.isNew || '').toLowerCase() === 'true';
  const pageNum = Math.max(1, Number(req.query.page || 1) || 1);
  const limitNum = Math.min(35, Math.max(1, Number(req.query.limit || 30) || 30));

  if (genreFilter && genreFilter !== 'all') {
    list = list.filter(
      (a) =>
        Array.isArray(a.genres) &&
        a.genres.some(
          (g) => normalizeCanonicalGenre(g).toLowerCase() === genreFilter,
        ),
    );
  }

  if (onlyNew) {
    list = list.filter((a) => Boolean(a.isNew));
  }

  const searchFilter = String(req.query.search || req.query.q || '').trim();
  if (searchFilter) {
    try {
      const searchRes = await searchCatalog({
        query: searchFilter,
        genre: canonicalGenre,
        format: String(req.query.format || '').trim(),
        year: Number(req.query.year || 0) || null,
        page: pageNum,
        limit: Math.min(30, limitNum),
      });
      return res.json({
        success: true,
        count: searchRes.items.length,
        hasNextPage: searchRes.hasNextPage,
        items: searchRes.items,
        data: searchRes.items,
      });
    } catch (err) {
      return res.status(500).json({
        success: false,
        error: 'TMDB іздеу қатесі',
        details: err.message,
      });
    }
  }

  // Resolve TMDB posters/backdrops + Fanart.tv logos for cached local animes
  if (list.length > 0) {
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
  }

  // AniList GraphQL Fallback: if genre is requested and internal cache has < 12 anime,
  // load top 30 anime for that canonical genre directly from AniList GraphQL with posters!
  let hasNextPage = false;
  if (canonicalGenre && !onlyNew && list.length < 12) {
    try {
      const alFallback = await fetchAniListGenreFallback(canonicalGenre, {
        page: pageNum,
        perPage: Math.max(30, limitNum),
      });
      hasNextPage = Boolean(alFallback.hasNextPage);
      const seenIds = new Set(list.map((a) => String(a.anilistId || a.id)));
      for (const item of alFallback.items) {
        const key = String(item.anilistId || item.id);
        if (seenIds.has(key)) continue;
        seenIds.add(key);
        list.push(item);
      }
    } catch (err) {
      console.warn(`[Arigato] /api/animes genre fallback failed for "${canonicalGenre}": ${err.message}`);
    }
  }

  res.json({
    success: true,
    genre: canonicalGenre || undefined,
    count: list.length,
    hasNextPage,
    items: list,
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
    const db = await getDb();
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

// GET /api/schedule?day={monday|tuesday|...|sunday} — Jikan v4 imageless schedule + 100% TMDB w780/original artwork
app.get('/api/schedule', async (req, res) => {
  const rawDay = String(req.query.day || '').trim().toLowerCase();
  const forceRefresh = req.query.refresh === 'true' || req.query.refresh === '1';

  try {
    if (rawDay) {
      if (!VALID_DAYS.includes(rawDay)) {
        return res.status(400).json({
          success: false,
          error: `Жарамды күн қажет: ${VALID_DAYS.join(', ')}`,
        });
      }
      const items = await getDaySchedule(rawDay, { forceRefresh });
      return res.json({
        success: true,
        day: rawDay,
        count: items.length,
        items,
        data: items,
      });
    }

    const days = await getFullWeeklySchedule({ forceRefresh });
    return res.json({
      success: true,
      days,
      data: days,
    });
  } catch (err) {
    return res.status(500).json({
      success: false,
      error: 'Апталық онгоинг кестесін жүктеу кезінде қате шықты',
      details: err.message,
    });
  }
});

// 30-minute in-memory cache for GET /api/animes/new-releases
let _newReleasesCache = { data: null, expiresAt: 0 };
const NEW_RELEASES_TTL_MS = 30 * 60 * 1000;

app.get('/api/animes/new-releases', async (req, res) => {
  const forceRefresh = req.query.refresh === 'true' || req.query.refresh === '1';
  const now = Date.now();
  const nowSec = Math.floor(now / 1000);
  const sevenDaysAgoSec = nowSec - 7 * 86400;
  if (!forceRefresh && _newReleasesCache.data && now < _newReleasesCache.expiresAt) {
    const freshOnly = _newReleasesCache.data.filter(
      (i) => Number(i.airingAt || 0) >= sevenDaysAgoSec,
    );
    return res.json({
      success: true,
      cached: true,
      count: freshOnly.length,
      data: freshOnly,
    });
  }

  const query = `
    query ($afterSec: Int, $beforeSec: Int) {
      Page(page: 1, perPage: 40) {
        airingSchedules(airingAt_greater: $afterSec, airingAt_lesser: $beforeSec, sort: TIME_DESC) {
          episode
          airingAt
          media {
            id
            isAdult
            title { romaji english }
            coverImage { extraLarge large color }
            bannerImage
            episodes
            format
            averageScore
            genres
          }
        }
      }
    }
  `;

  try {
    const response = await fetch('https://graphql.anilist.co', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Accept: 'application/json',
      },
      body: JSON.stringify({
        query,
        variables: {
          afterSec: sevenDaysAgoSec,
          beforeSec: nowSec,
        },
      }),
    });

    if (!response.ok) {
      throw new Error(`AniList HTTP ${response.status}`);
    }

    const payload = await response.json();
    const schedules = payload?.data?.Page?.airingSchedules || [];
    const seenIds = new Set();
    const items = [];

    for (const entry of schedules) {
      const media = entry?.media;
      if (!media || !media.id) continue;
      if (media.isAdult === true) continue;
      const airingAt = Number(entry.airingAt || 0);
      if (airingAt < sevenDaysAgoSec || airingAt > nowSec) continue;
      const genres = Array.isArray(media.genres) ? media.genres : [];
      if (genres.some((g) => String(g).toLowerCase() === 'hentai')) continue;

      const anilistId = String(media.id);
      if (seenIds.has(anilistId)) continue;
      seenIds.add(anilistId);

      const englishTitle = String(media.title?.english || '').trim();
      const romajiTitle = String(media.title?.romaji || '').trim();
      const title = englishTitle || romajiTitle || `Anime #${anilistId}`;
      const posterUrl = String(
        media.coverImage?.extraLarge || media.coverImage?.large || '',
      )
        .trim()
        .replace(/^http:\/\//i, 'https://');
      // Official horizontal anime banner (bannerImage) -> fallback HD coverImage (never blank episode stills)
      const backdropUrl = String(media.bannerImage || posterUrl)
        .trim()
        .replace(/^http:\/\//i, 'https://');
      const score =
        typeof media.averageScore === 'number' && media.averageScore > 0
          ? Number((media.averageScore / 10).toFixed(1))
          : 0;

      items.push({
        anilistId: Number(media.id),
        id: anilistId,
        title,
        englishTitle,
        romajiTitle,
        episode: Number(entry.episode || 1),
        airingAt,
        posterUrl,
        backdropUrl,
        score,
        format: String(media.format || 'TV'),
        episodes: media.episodes ? Number(media.episodes) : null,
        genres,
      });
    }

    _newReleasesCache = {
      data: items,
      expiresAt: Date.now() + NEW_RELEASES_TTL_MS,
    };

    return res.json({
      success: true,
      cached: false,
      count: items.length,
      data: items,
    });
  } catch (err) {
    if (_newReleasesCache.data) {
      return res.json({
        success: true,
        cached: true,
        stale: true,
        count: _newReleasesCache.data.length,
        data: _newReleasesCache.data,
      });
    }
    return res.status(502).json({
      success: false,
      error: 'Жаңа шыққан серияларды жүктеу мүмкін болмады',
      details: err.message,
    });
  }
});

app.get('/api/animes/:id', async (req, res) => {
  const db = await getDb();
  const id = String(req.params.id || '').trim();
  const seasonRaw = Number(req.query.season || 0);
  const season = Number.isInteger(seasonRaw) && seasonRaw >= 1 ? seasonRaw : null;
  const mediaType =
    req.query.mediaType === 'movie'
      ? 'movie'
      : req.query.mediaType === 'tv'
        ? 'tv'
        : null;
  if (!isValidAnilistId(id)) {
    return res.status(400).json({
      success: false,
      error: 'Жарамды tmdbId (бүтін сан) қажет',
    });
  }

  const lang = String(req.query.lang || 'kk').trim().toLowerCase();

  try {
    const detail = await getAnimeCatalogDetail({
      db,
      mutateDb,
      id,
      seasonNumber: season,
      mediaType,
      lang,
    });
    if (detail) {
      return res.json({
        success: true,
        ...detail,
        data: detail,
      });
    }
  } catch (_) {}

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
  const nextAiring = await getNextAiringForTmdb(Number(id), {
    titleHint: cleanTitle,
  }).catch(() => null);
  const cleanAnime = {
    ...anime,
    id,
    tmdbId: Number(id),
    title: cleanTitle,
    englishTitle: cleanEnglish || cleanTitle,
    romajiTitle: cleanRomaji || cleanTitle,
    nextAiring,
  };
  return res.json({
    success: true,
    ...cleanAnime,
    data: cleanAnime,
  });
});

// POST /api/translate/display — On-demand UI display-only batch translation (max 25 items, RAM cache only)
app.post('/api/translate/display', async (req, res) => {
  try {
    const body = req.body || {};
    const targetLang = String(body.targetLang || 'kk').trim().toLowerCase();
    const items = Array.isArray(body.items) ? body.items.slice(0, 25) : [];
    if (!['kk', 'ru'].includes(targetLang)) {
      return res.status(400).json({
        success: false,
        error: 'targetLang must be "kk" or "ru"',
      });
    }
    const translations = await translateDisplayBatch({ targetLang, items });
    return res.json({
      success: true,
      targetLang,
      count: Object.keys(translations).length,
      translations,
    });
  } catch (err) {
    return res.status(500).json({
      success: false,
      error: 'Аударма қызметінің қатесі',
      details: err.message,
    });
  }
});

// ---------------------------------------------------------------------------
// 1.5 100% TMDB + FANART.TV CATALOG ENDPOINTS (ZERO LEGACY APIS!)
// ---------------------------------------------------------------------------
app.get('/api/catalog/home', async (req, res) => {
  const forceRefresh = req.query.refresh === 'true' || req.query.refresh === '1';
  const lang = String(req.query.lang || 'kk').trim().toLowerCase();
  try {
    const payload = await getHomeCatalog({ forceRefresh, lang });
    return res.json({
      success: true,
      ...payload,
      data: payload,
    });
  } catch (err) {
    return res.status(500).json({
      success: false,
      error: 'Басты бет каталогын жүктеу кезінде қате шықты',
      details: err.message,
    });
  }
});

app.get('/api/catalog/search', async (req, res) => {
  const query = String(req.query.q || req.query.search || '').trim();
  const genre = normalizeCanonicalGenre(String(req.query.genre || '').trim());
  const format = String(req.query.format || '').trim();
  const status = String(req.query.status || '').trim();
  const year = Number(req.query.year || 0) || null;
  const page = Math.max(1, Number(req.query.page || 1) || 1);
  const limit = Math.min(30, Math.max(1, Number(req.query.limit || 18) || 18));

  try {
    const result = await searchCatalog({
      query,
      genre,
      format,
      status,
      year,
      page,
      limit,
    });
    return res.json({
      success: true,
      count: result.items.length,
      hasNextPage: result.hasNextPage,
      page: result.page,
      items: result.items,
      data: result.items,
    });
  } catch (err) {
    return res.status(500).json({
      success: false,
      error: 'Іздеу кезінде қате шықты',
      details: err.message,
    });
  }
});

app.get('/api/catalog/genre/:genre', async (req, res) => {
  const rawGenre = decodeURIComponent(String(req.params.genre || '').trim());
  const genre = normalizeCanonicalGenre(rawGenre);
  const page = Math.max(1, Number(req.query.page || 1) || 1);
  const limit = Math.min(35, Math.max(1, Number(req.query.limit || 30) || 30));
  try {
    const result = await getGenreCatalog({ genre, page, limit });
    return res.json({
      success: true,
      genre,
      count: result.items.length,
      hasNextPage: result.hasNextPage,
      page: result.page,
      items: result.items,
      data: result.items,
    });
  } catch (err) {
    return res.status(500).json({
      success: false,
      error: 'Жанр каталогын жүктеу кезінде қате шықты',
      details: err.message,
    });
  }
});

app.get('/api/catalog/anime/:id', async (req, res) => {
  const id = String(req.params.id || '').trim();
  const seasonRaw = Number(req.query.season || 0);
  const season = Number.isInteger(seasonRaw) && seasonRaw >= 1 ? seasonRaw : null;
  const mediaType =
    req.query.mediaType === 'movie'
      ? 'movie'
      : req.query.mediaType === 'tv'
        ? 'tv'
        : null;
  const lang = String(req.query.lang || 'kk').trim().toLowerCase();
  if (!isValidAnilistId(id)) {
    return res.status(400).json({
      success: false,
      error: 'Жарамды бүтін сан ID қажет',
    });
  }
  try {
    const db = await getDb();
    const detail = await getAnimeCatalogDetail({
      db,
      mutateDb,
      id,
      seasonNumber: season,
      mediaType,
      lang,
    });
    if (!detail) {
      return res.status(404).json({
        success: false,
        error: 'Аниме табылмады',
      });
    }
    return res.json({
      success: true,
      data: detail,
    });
  } catch (err) {
    return res.status(500).json({
      success: false,
      error: 'Аниме деректерін жүктеу кезінде қате шықты',
      details: err.message,
    });
  }
});

// GET /api/animes/:id/artwork?season=1
// All backdrops/posters/stills strictly from TMDB/Fanart; official TMDB seasons included
app.get('/api/animes/:id/artwork', async (req, res) => {
  const animeId = String(req.params.id || '').trim();
  if (!isValidAnilistId(animeId)) {
    return res.status(400).json({
      success: false,
      error: 'Жарамды бүтін сан ID қажет',
    });
  }
  const queryTitles = [
    req.query.englishTitle,
    req.query.romajiTitle,
    req.query.title,
  ].filter(Boolean);
  const seasonParam = Number(req.query.season || req.query.seasonNumber || 0);
  const seasonNumber = Number.isInteger(seasonParam) && seasonParam >= 1 ? seasonParam : null;
  const mediaType = req.query.mediaType === 'movie' ? 'movie' : null;
  const forceRefresh = req.query.refresh === 'true' || req.query.refresh === '1';

  try {
    const db = await getDb();
    const artwork = await resolveArtworkByAnyId({
      db,
      mutateDb,
      id: animeId,
      mediaType,
      seasonNumber,
      forceRefresh,
    });
    return res.json({
      success: true,
      ...(artwork || {}),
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
  const seasonNumber = Math.max(1, Number(req.params.seasonNumber || 1) || 1);
  if (!isValidAnilistId(animeId)) {
    return res.status(400).json({
      success: false,
      error: 'Жарамды бүтін сан ID қажет',
    });
  }
  const forceRefresh = req.query.refresh === 'true' || req.query.refresh === '1';

  try {
    const db = await getDb();
    const artwork = await resolveAnimeArtwork({
      db,
      mutateDb,
      animeId,
      seasonNumber,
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
        englishTitle: englishTitle || mapping?.meta?.englishTitle || '',
        romajiTitle: romajiTitle || mapping?.meta?.romajiTitle || '',
        title: title || mapping?.meta?.englishTitle || mapping?.meta?.romajiTitle || '',
        year: year || mapping?.meta?.year || null,
        format: format || mapping?.meta?.format || null,
        mappedExtSlug: type === 'dub' ? extSrc.dubId : extSrc.subId,
        episode: targetEp,
        translationType: type === 'dub' ? 'dub' : 'sub',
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

// ---------------------------------------------------------------------------
// UNIFIED DYNAMIC STREAMS ENDPOINT (30-min RAM cache, max 300 entries, ZERO DB writes)
// GET /api/animes/:anilistId/streams?episode=1&fast=1|0&extra=1|0&includeKodik=false
// ---------------------------------------------------------------------------
const STREAMS_CACHE_TTL_MS = POSITIVE_TTL_MS; // 30 minutes
const STREAMS_CACHE_MAX_ENTRIES = 300;
const SOURCE_RACE_TIMEOUT_MS = 3800;
const episodeStreamsCache = new Map(); // `${anilistId}:${episode}` -> { value: tracks, expiresAt }
const episodeFastStreamsCache = new Map(); // `${anilistId}:${episode}` -> { value: fastTracks, expiresAt }
const episodeKodikCache = new Map(); // `${anilistId}:${episode}` -> { value: kodikStudios, expiresAt }

function getMapCache(cache, key) {
  const entry = cache.get(key);
  if (!entry) return null;
  if (Date.now() > entry.expiresAt) {
    cache.delete(key);
    return null;
  }
  return entry.value;
}

function setMapCache(cache, key, value, ttlMs = STREAMS_CACHE_TTL_MS) {
  if (cache.has(key)) cache.delete(key);
  cache.set(key, {
    value,
    expiresAt: Date.now() + ttlMs,
  });
  while (cache.size > STREAMS_CACHE_MAX_ENTRIES) {
    const firstKey = cache.keys().next().value;
    if (!firstKey) break;
    cache.delete(firstKey);
  }
}

function mergePlayableTracks(...trackLists) {
  const merged = [];
  const seenIds = new Set();
  for (const list of trackLists) {
    if (!Array.isArray(list)) continue;
    for (const track of list) {
      if (!track || typeof track.url !== 'string' || !track.url.trim()) continue;
      const id = String(track.id || '').trim();
      if (!id || seenIds.has(id)) continue;
      seenIds.add(id);
      merged.push(track);
    }
  }
  return merged;
}

function getProxyBaseUrlFromReq(req) {
  const fwdProto = String(req.headers['x-forwarded-proto'] || '').split(',')[0].trim();
  const fwdHost = String(req.headers['x-forwarded-host'] || '').split(',')[0].trim();
  return `${fwdProto || req.protocol}://${fwdHost || req.get('host')}`;
}

app.get('/api/animes/:anilistId/streams', async (req, res) => {
  const t0 = Date.now();
  const rawAnilistId = String(req.params.anilistId || '').trim();
  const episode = Math.max(1, Number(req.query.episode || 1) || 1);
  if (!isValidAnilistId(rawAnilistId)) {
    return res.status(400).json({
      success: false,
      anilistId: Number(rawAnilistId) || 0,
      episode,
      tracks: [],
      kodikStudios: [],
      error: 'Жарамсыз anilistId',
    });
  }

  const anilistIdNum = Number(rawAnilistId);
  const fastMode = req.query.fast === '1' || String(req.query.fast || '').toLowerCase() === 'true';
  const extraMode = req.query.extra === '1' || String(req.query.extra || '').toLowerCase() === 'true';
  const includeKodik = String(req.query.includeKodik || 'false').toLowerCase() === 'true';
  const forceRefresh = String(req.query.refresh || 'false').toLowerCase() === 'true';
  const proxyBaseUrl = getProxyBaseUrlFromReq(req);
  const cacheKey = `${anilistIdNum}:${episode}`;

  try {
    // 1. Instant RAM cache hit (full cache satisfies fast, extra, and full modes!)
    const fullCachedTracks = !forceRefresh ? getMapCache(episodeStreamsCache, cacheKey) : null;
    const fastCachedKodik =
      includeKodik && !forceRefresh ? getMapCache(episodeKodikCache, cacheKey) : null;
    if (fullCachedTracks && (!includeKodik || fastCachedKodik)) {
      return res.json({
        success: true,
        anilistId: anilistIdNum,
        episode,
        mode: fastMode ? 'fast' : (extraMode ? 'extra' : 'full'),
        cached: true,
        hasMoreSources: false,
        elapsedMs: Date.now() - t0,
        tracks: fullCachedTracks,
        kodikStudios: includeKodik ? fastCachedKodik : [],
      });
    }

    if (fastMode && !forceRefresh && !includeKodik) {
      const fastCachedTracks = getMapCache(episodeFastStreamsCache, cacheKey);
      if (fastCachedTracks) {
        return res.json({
          success: true,
          anilistId: anilistIdNum,
          episode,
          mode: 'fast',
          cached: true,
          hasMoreSources: true,
          elapsedMs: Date.now() - t0,
          tracks: fastCachedTracks,
          kodikStudios: [],
        });
      }
    }

    let romaji = String(req.query.romaji || req.query.romajiTitle || '').trim();
    let english = String(req.query.english || req.query.englishTitle || '').trim();
    let russian = String(req.query.russian || req.query.russianTitle || '').trim();
    let title = String(req.query.title || '').trim();
    let malId = Number(req.query.malId || req.query.mal_id || 0) || null;
    let year = Number(req.query.year || 0) || null;
    let format = String(req.query.format || '').trim() || null;
    let totalEpisodes = Number(req.query.totalEpisodes || 0) || null;
    let synonyms = [];

    // Enrich metadata from RAM catalog cache (0ms)
    const db = await getDb();
    const localAnime = Array.isArray(db?.animes)
      ? db.animes.find((a) => String(a.id) === rawAnilistId) || null
      : null;

    if (localAnime) {
      if (!romaji) romaji = String(localAnime.romajiTitle || '').trim();
      if (!english) english = String(localAnime.englishTitle || '').trim();
      if (!title) title = String(localAnime.title || '').trim();
      if (!malId && Number(localAnime.malId || localAnime.idMal || 0) > 0) {
        malId = Number(localAnime.malId || localAnime.idMal);
      }
      if (!year && Number(localAnime.year || 0) > 1900) {
        year = Number(localAnime.year);
      }
      if (!format && localAnime.format) {
        format = String(localAnime.format).trim();
      }
      if (!totalEpisodes && Number(localAnime.episodes || 0) > 0) {
        totalEpisodes = Number(localAnime.episodes);
      }
    }

    // Only fetch AniList metadata if critical titles/malId are missing (tight timeout in fastMode)
    const hasBaseTitle = Boolean(romaji || english || title);
    if (!hasBaseTitle || (!fastMode && (!romaji || !english || !malId || !year))) {
      const alMedia = await withTimeout(
        fetchAniListMediaById(anilistIdNum),
        fastMode ? 1500 : 2800,
        null,
      );
      if (alMedia) {
        if (!romaji) romaji = String(alMedia.title?.romaji || '').trim();
        if (!english) english = String(alMedia.title?.english || '').trim();
        if (!malId && Number(alMedia.idMal || 0) > 0) malId = Number(alMedia.idMal);
        if (!year && Number(alMedia.seasonYear || 0) > 1900) year = Number(alMedia.seasonYear);
        if (!format && alMedia.format) format = String(alMedia.format).trim();
        if (!totalEpisodes && Number(alMedia.episodes || 0) > 0) {
          totalEpisodes = Number(alMedia.episodes);
        }
        if (Array.isArray(alMedia.synonyms)) {
          synonyms = alMedia.synonyms.map((s) => String(s || '').trim()).filter(Boolean);
        }
      }
    }

    // Optional Kodik studios in parallel
    let kodikStudios = [];
    let kodikPromise = null;
    if (includeKodik) {
      const cachedKodik = !forceRefresh ? getMapCache(episodeKodikCache, cacheKey) : null;
      if (cachedKodik) {
        kodikStudios = cachedKodik;
      } else {
        kodikPromise = withTimeout(
          fetchKodikStudios({
            malId,
            episode,
            russian,
            english,
            romaji,
            title,
            synonyms,
          }),
          SOURCE_RACE_TIMEOUT_MS,
          [],
        );
      }
    }

    const adminOverrides = (db?.episodeDubs || [])
      .filter(
        (d) =>
          String(d.animeId) === rawAnilistId &&
          (Number(d.episodeNumber) === episode || Number(d.episodeNumber) === 0) &&
          typeof d.videoUrl === 'string' &&
          d.videoUrl.trim().length > 0,
      )
      .map((entry) => {
        const entryId = String(entry.dubId || 'custom').trim();
        const cleanUrl = String(entry.videoUrl).trim();
        return {
          id: entryId,
          label: String(entry.dubName || entryId).trim(),
          lang: String(entry.language || 'ru').trim(),
          type: /\.m3u8(\?|$)/i.test(cleanUrl) ? 'hls' : 'mp4',
          url: cleanUrl,
          qualities: [{ label: 'Auto', url: cleanUrl }],
          subtitles: [],
          isCustom: true,
        };
      });

    const savedLibria = !forceRefresh ? getSavedAniLibriaMapping(anilistIdNum) : null;
    const sourcesStatus = {};
    let tracks = [];

    const runFastSources = async () => {
      const [libriaRes, vostRes] = await Promise.allSettled([
        withTimeout(
          resolveAniLibriaStream({
            anilistId: anilistIdNum,
            malId,
            episode,
            romaji,
            english,
            russian,
            title,
            synonyms,
            year,
            format,
            totalEpisodes,
            mappedReleaseId: savedLibria?.releaseId || null,
            mappedReleaseIds: savedLibria?.releaseIds || null,
            mappedAlias: savedLibria?.alias || null,
            proxyBaseUrl,
          }),
          SOURCE_RACE_TIMEOUT_MS,
          null,
        ),
        withTimeout(
          resolveAnimeVostStream({
            anilistId: anilistIdNum,
            malId,
            episode,
            romaji,
            english,
            russian,
            title,
            synonyms,
            year,
            format,
            proxyBaseUrl,
          }),
          SOURCE_RACE_TIMEOUT_MS,
          null,
        ),
      ]);

      const found = [];
      if (libriaRes.status === 'fulfilled' && libriaRes.value?.url) {
        found.push(libriaRes.value);
        sourcesStatus.anilibria = 'ok';
        if (
          Array.isArray(libriaRes.value.releaseIds) &&
          libriaRes.value.releaseIds.length > 0
        ) {
          persistAniLibriaReleaseIds(anilistIdNum, {
            releaseIds: libriaRes.value.releaseIds,
            alias: libriaRes.value.alias || null,
            meta: { malId, english, romaji, russian, year, format },
          });
        }
      } else {
        sourcesStatus.anilibria = 'miss';
      }

      if (vostRes.status === 'fulfilled' && vostRes.value?.url) {
        found.push(vostRes.value);
        sourcesStatus.animevost = 'ok';
      } else {
        sourcesStatus.animevost = 'miss';
      }
      return found;
    };

    const runExtraSources = async () => {
      const [sovetRes, allAnimeRes, anifyRes] = await Promise.allSettled([
        withTimeout(
          resolveSovetRomanticaStreams({
            anilistId: anilistIdNum,
            malId,
            episode,
            romaji,
            english,
            russian,
            title,
            synonyms,
            year,
            proxyBaseUrl,
          }),
          SOURCE_RACE_TIMEOUT_MS,
          { dub: null, sub: null, skipped: true },
        ),
        withTimeout(
          resolveAllAnimeSubAndDub({
            anilistId: anilistIdNum,
            malId,
            episode,
            romaji,
            english,
            title,
            year,
            format,
            proxyBaseUrl,
          }),
          SOURCE_RACE_TIMEOUT_MS,
          null,
        ),
        withTimeout(
          resolveAnifyMiruroStreams({
            anilistId: anilistIdNum,
            episode,
            proxyBaseUrl,
          }),
          SOURCE_RACE_TIMEOUT_MS,
          { sub: null, dub: null, skipped: true },
        ),
      ]);

      const found = [];
      if (sovetRes.status === 'fulfilled' && sovetRes.value) {
        if (sovetRes.value.dub?.url) found.push(sovetRes.value.dub);
        if (sovetRes.value.sub?.url) found.push(sovetRes.value.sub);
        sourcesStatus.sovetromantica =
          sovetRes.value.dub?.url || sovetRes.value.sub?.url
            ? 'ok'
            : sovetRes.value.skipped
              ? 'skipped'
              : 'miss';
      } else {
        sourcesStatus.sovetromantica = 'miss';
      }

      if (allAnimeRes.status === 'fulfilled' && allAnimeRes.value) {
        if (allAnimeRes.value.sub?.url) found.push(allAnimeRes.value.sub);
        if (allAnimeRes.value.dub?.url) found.push(allAnimeRes.value.dub);
        sourcesStatus.allanime =
          allAnimeRes.value.sub?.url || allAnimeRes.value.dub?.url ? 'ok' : 'miss';
      } else {
        sourcesStatus.allanime = 'miss';
      }

      if (anifyRes.status === 'fulfilled' && anifyRes.value) {
        if (anifyRes.value.sub?.url) found.push(anifyRes.value.sub);
        if (anifyRes.value.dub?.url) found.push(anifyRes.value.dub);
        sourcesStatus.anify_miruro =
          anifyRes.value.sub?.url || anifyRes.value.dub?.url
            ? 'ok'
            : anifyRes.value.skipped
              ? 'skipped'
              : 'miss';
      } else {
        sourcesStatus.anify_miruro = 'skipped';
      }
      return found;
    };

    if (fastMode) {
      const fastTracks = await runFastSources();
      tracks = mergePlayableTracks(adminOverrides, fastTracks);
      if (tracks.length > 0) {
        setMapCache(episodeFastStreamsCache, cacheKey, tracks);
      }
    } else if (extraMode) {
      const existingFast = !forceRefresh
        ? getMapCache(episodeFastStreamsCache, cacheKey) || []
        : [];
      const extraTracks = await runExtraSources();
      tracks = mergePlayableTracks(adminOverrides, existingFast, extraTracks);
      if (tracks.length > 0) {
        setMapCache(episodeStreamsCache, cacheKey, tracks);
      }
    } else {
      // Full parallel mode: ALL 5 sources simultaneously!
      const [fastTracks, extraTracks] = await Promise.all([
        runFastSources(),
        runExtraSources(),
      ]);
      tracks = mergePlayableTracks(adminOverrides, fastTracks, extraTracks);
      if (tracks.length > 0) {
        setMapCache(episodeFastStreamsCache, cacheKey, mergePlayableTracks(adminOverrides, fastTracks));
        setMapCache(episodeStreamsCache, cacheKey, tracks);
      }
    }

    if (kodikPromise) {
      try {
        kodikStudios = (await kodikPromise) || [];
        if (kodikStudios.length > 0) {
          setMapCache(episodeKodikCache, cacheKey, kodikStudios);
        }
      } catch (_) {
        kodikStudios = [];
      }
    }

    return res.json({
      success: true,
      anilistId: anilistIdNum,
      episode,
      mode: fastMode ? 'fast' : (extraMode ? 'extra' : 'full'),
      cached: false,
      hasMoreSources: fastMode,
      elapsedMs: Date.now() - t0,
      sourcesStatus,
      tracks,
      kodikStudios: includeKodik ? kodikStudios : [],
    });
  } catch (err) {
    return res.status(500).json({
      success: false,
      anilistId: anilistIdNum,
      episode,
      tracks: [],
      kodikStudios: [],
      error: 'Ағындарды іздеу кезінде қате орын алды',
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
    const db = await getDb();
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

// ---------------------------------------------------------------------------
// ANISKIP API v2 (Opening / Ending Skip Timestamps) — 24h RAM Cache
// GET /api/animes/:anilistId/skip-times/:episode
// ---------------------------------------------------------------------------
const ANISKIP_CACHE_TTL_MS = 24 * 60 * 60 * 1000; // 24 hours
const aniskipCache = new Map(); // `${anilistId}:${episode}` -> { data, expiresAt }

async function resolveMalIdForAnilist(anilistId) {
  const numId = Number(anilistId || 0);
  if (!Number.isInteger(numId) || numId <= 0) return null;

  try {
    const media = await fetchAniListMediaById(numId);
    if (media && Number(media.idMal || 0) > 0) {
      return Number(media.idMal);
    }
  } catch (_) {}

  try {
    const res = await fetch(
      `https://arm.haglund.dev/api/v2/ids?source=anilist&id=${numId}`,
      {
        signal: AbortSignal.timeout(5000),
        headers: { Accept: 'application/json', 'User-Agent': 'ArigatoPlayBackend/2.0' },
      },
    );
    if (res.ok) {
      const data = await res.json();
      const mal = Number(data?.myanimelist || 0);
      if (mal > 0) return mal;
    }
  } catch (_) {}

  return null;
}

app.get('/api/animes/:anilistId/skip-times/:episode', async (req, res) => {
  const anilistId = String(req.params.anilistId || '').trim();
  const episode = Math.max(1, Number(req.params.episode || 1) || 1);

  if (!isValidAnilistId(anilistId)) {
    return res.json({
      success: true,
      anilistId,
      malId: null,
      episode,
      op: null,
      ed: null,
    });
  }

  const cacheKey = `${anilistId}:${episode}`;
  const cached = aniskipCache.get(cacheKey);
  if (cached && Date.now() < cached.expiresAt) {
    return res.json(cached.data);
  }

  let op = null;
  let ed = null;
  let malId = null;

  try {
    malId = await resolveMalIdForAnilist(anilistId);
    if (malId) {
      const url = `https://api.aniskip.com/v2/skip-times/${malId}/${episode}?types[]=op&types[]=ed&episodeLength=0`;
      const skipRes = await fetch(url, {
        signal: AbortSignal.timeout(6000),
        headers: {
          Accept: 'application/json',
          'User-Agent': 'ArigatoPlayBackend/2.0',
        },
      });
      if (skipRes.ok) {
        const json = await skipRes.json();
        const results = Array.isArray(json?.results) ? json.results : [];
        for (const item of results) {
          const type = String(item?.skipType || '').toLowerCase();
          const startTime = Number(item?.interval?.startTime);
          const endTime = Number(item?.interval?.endTime);
          if (!Number.isFinite(startTime) || !Number.isFinite(endTime) || endTime <= startTime) {
            continue;
          }
          if (type === 'op' && !op) {
            op = { startTime, endTime };
          } else if (type === 'ed' && !ed) {
            ed = { startTime, endTime };
          }
        }
      }
    }
  } catch (_) {}

  const payload = {
    success: true,
    anilistId,
    malId,
    episode,
    op,
    ed,
  };

  aniskipCache.set(cacheKey, {
    data: payload,
    expiresAt: Date.now() + ANISKIP_CACHE_TTL_MS,
  });

  return res.json(payload);
});

// POST /api/reports & legacy /api/report-mapping — Save video reports into PostgreSQL `video_reports`
async function handleCreateVideoReport(req, res) {
  try {
    const body = req.body || {};
    const identity = extractCallerIdentity(req);
    const animeId = String(body.animeId || body.anilistId || '').trim();
    const animeTitle = String(body.animeTitle || body.title || '').trim();
    const episode = Math.max(1, Number(body.episode || body.episodeNumber || 1) || 1);
    const voiceover = String(body.voiceover || body.dubName || body.dubId || 'AniLibria').trim();
    const reason = String(body.reason || body.message || '').trim() || 'Видео ойнамайды';

    if (!animeId) {
      return res.status(400).json({
        success: false,
        error: 'animeId міндетті',
      });
    }

    const user = await resolveAuthenticatedUserSql(identity).catch(() => null);
    const report = await createVideoReportSql({
      userId: user?.id || String(body.userId || identity.id || '').trim() || null,
      userEmail: user?.email || String(body.userEmail || identity.email || '').trim().toLowerCase() || null,
      animeId,
      animeTitle: animeTitle || `Anime #${animeId}`,
      episode,
      voiceover,
      reason,
    });

    return res.status(201).json({
      success: true,
      message: 'Шағым сәтті жіберілді',
      data: report,
    });
  } catch (err) {
    console.error('[Arigato] POST /api/reports failed:', err.message);
    return res.status(500).json({
      success: false,
      error: 'Шағымды сақтау кезінде қате шықты',
      details: err.message,
    });
  }
}

app.post('/api/reports', handleCreateVideoReport);
app.post('/api/report-mapping', handleCreateVideoReport);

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

app.post('/api/animes', sensitiveRateLimiter, requireAdmin, createOrUpsertAnime);

// ---------------------------------------------------------------------------
// 3. BOOKMARKS (100% PER-USER SQL ISOLATION — STRICT BEARER JWT AUTH)
// ---------------------------------------------------------------------------
app.get('/api/bookmarks', requireAuth, async (req, res) => {
  try {
    const items = await getUserSavedLibrarySql(req.authUser);
    return res.json({
      success: true,
      count: items.length,
      data: items,
    });
  } catch (err) {
    console.error('[Arigato] GET /api/bookmarks failed:', err.message);
    return res.status(500).json({
      success: false,
      error: 'Сақталғандарды жүктеу кезінде қате орын алды',
    });
  }
});

app.post('/api/bookmarks', requireAuth, async (req, res) => {
  try {
    const body = req.body || {};
    const animeId = String(body.animeId || body.id || '').trim();
    if (!isValidAnilistId(animeId)) {
      return res.status(400).json({
        success: false,
        error: 'Valid integer "animeId" (anilistId) is required',
      });
    }

    const user = req.authUser;

    const savedItem = await upsertUserBookmarkSql(user, {
      animeId,
      title: String(body.title || `Anime #${animeId}`).trim(),
      posterUrl: String(body.posterUrl || '').trim(),
    });

    return res.status(201).json({
      success: true,
      data: savedItem,
    });
  } catch (err) {
    console.error('[Arigato] POST /api/bookmarks failed:', err.message);
    return res.status(500).json({
      success: false,
      error: 'Сақтау кезінде қате орын алды',
    });
  }
});

app.post('/api/bookmarks/toggle', requireAuth, async (req, res) => {
  try {
    const body = req.body || {};
    const animeId = String(body.animeId || body.id || '').trim();
    if (!isValidAnilistId(animeId)) {
      return res.status(400).json({
        success: false,
        error: 'Valid integer "animeId" (anilistId) is required',
      });
    }

    const user = req.authUser;

    const result = await toggleUserBookmarkSql(
      user,
      {
        animeId,
        title: String(body.title || `Anime #${animeId}`).trim(),
        posterUrl: String(body.posterUrl || '').trim(),
      },
      typeof body.isSaved === 'boolean' ? body.isSaved : undefined,
    );

    return res.json({
      success: true,
      isSaved: result.isSaved,
      animeId,
      count: result.count,
      ...(result.item ? { data: result.item } : {}),
    });
  } catch (err) {
    console.error('[Arigato] POST /api/bookmarks/toggle failed:', err.message);
    return res.status(500).json({
      success: false,
      error: 'Сақтау күйін өзгерту кезінде қате орын алды',
    });
  }
});

app.patch('/api/bookmarks/:animeId/status', requireAuth, async (req, res) => {
  try {
    const animeId = String(req.params.animeId || '').trim();
    if (!isValidAnilistId(animeId)) {
      return res.status(400).json({ success: false, error: 'Valid animeId required' });
    }
    const body = req.body || {};
    const result = await setUserWatchStatusSql(req.authUser, {
      animeId,
      title: String(body.title || '').trim(),
      posterUrl: String(body.posterUrl || '').trim(),
      watchStatus: String(body.watchStatus || 'planned').trim().toLowerCase(),
    });
    return res.json({
      success: true,
      ...result,
    });
  } catch (err) {
    return res.status(500).json({ success: false, error: err.message });
  }
});

app.delete('/api/bookmarks/:animeId', requireAuth, async (req, res) => {
  try {
    const animeId = String(req.params.animeId).trim();
    const removed = await deleteUserBookmarkSql(req.authUser, animeId);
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
  } catch (err) {
    return res.status(500).json({ success: false, error: err.message });
  }
});

app.delete('/api/bookmarks', requireAuth, async (req, res) => {
  try {
    await clearUserBookmarksSql(req.authUser);
    return res.json({
      success: true,
      message: 'All bookmarks cleared',
    });
  } catch (err) {
    return res.status(500).json({ success: false, error: err.message });
  }
});

// ---------------------------------------------------------------------------
// 4. WATCH HISTORY (100% PER-USER SQL ISOLATION — STRICT BEARER JWT AUTH)
// ---------------------------------------------------------------------------
function isBrokenOrLocalPosterUrl(url) {
  const s = String(url || '').trim();
  if (!s) return true;
  if (/^https?:\/\/(localhost|127\.0\.0\.1)/i.test(s)) return true;
  if (s.includes('/api/image-proxy')) return true;
  return !/^https?:\/\//i.test(s);
}

async function enrichHistoryPosterUrls(items) {
  if (!Array.isArray(items) || items.length === 0) return items;
  const needsEnrich = items.some((it) => isBrokenOrLocalPosterUrl(it.posterUrl));
  if (!needsEnrich) {
    return items.map((it) => ({
      ...it,
      posterUrl: String(it.posterUrl || '').trim().replace(/^http:\/\//i, 'https://'),
    }));
  }

  let catalogIndex = new Map();
  try {
    const home = await getHomeCatalog({ forceRefresh: false, lang: 'en' }).catch(() => ({}));
    const add = (arr) => {
      if (!Array.isArray(arr)) return;
      for (const a of arr) {
        if (!a || !a.id) continue;
        const best = String(a.bannerUrl || a.backdropUrl || a.posterUrl || a.coverUrl || '')
          .trim()
          .replace(/^http:\/\//i, 'https://');
        if (best && !isBrokenOrLocalPosterUrl(best)) {
          catalogIndex.set(String(a.id), best);
        }
      }
    };
    add(home?.hero);
    add(home?.popular);
    add(home?.topRated);
    add(home?.movies);
    add(home?.spotlights);
    if (Array.isArray(home?.rows)) {
      for (const r of home.rows) add(r?.items);
    }
  } catch (_) {}

  const missingAnilistIds = [];
  const prelim = items.map((it) => {
    let url = String(it.posterUrl || '').trim().replace(/^http:\/\//i, 'https://');
    if (isBrokenOrLocalPosterUrl(url)) {
      const fromCat = catalogIndex.get(String(it.animeId || ''));
      if (fromCat) {
        url = fromCat;
      } else {
        url = '';
        const numId = Number(it.animeId || 0);
        if (Number.isInteger(numId) && numId > 0 && !missingAnilistIds.includes(numId)) {
          missingAnilistIds.push(numId);
        }
      }
    }
    return { ...it, posterUrl: url };
  });

  if (missingAnilistIds.length > 0) {
    try {
      const alImgMap = await fetchAniListImagesByIds(missingAnilistIds);
      for (let i = 0; i < prelim.length; i += 1) {
        if (!prelim[i].posterUrl) {
          const hit = alImgMap.get(Number(prelim[i].animeId || 0));
          const best = String(hit?.bannerImage || hit?.posterUrl || '').trim();
          if (best) {
            prelim[i] = { ...prelim[i], posterUrl: best };
          }
        }
      }
    } catch (_) {}
  }

  return prelim;
}

app.get('/api/history', requireAuth, async (req, res) => {
  try {
    const rawItems = await getUserHistoryLibrarySql(req.authUser);
    const items = await enrichHistoryPosterUrls(rawItems);
    return res.json({
      success: true,
      count: items.length,
      data: items,
    });
  } catch (err) {
    console.error('[Arigato] GET /api/history failed:', err.message);
    return res.status(500).json({
      success: false,
      error: 'Көру тарихын жүктеу кезінде қате орын алды',
    });
  }
});

app.put('/api/history', requireAuth, async (req, res) => {
  try {
    const body = req.body || {};
    const animeId = String(body.animeId || body.id || '').trim();
    if (!isValidAnilistId(animeId)) {
      return res.status(400).json({
        success: false,
        error: 'Valid integer "animeId" (anilistId) is required',
      });
    }

    const entry = await upsertUserHistorySql(req.authUser, {
      ...body,
      animeId,
    });

    return res.json({
      success: true,
      data: entry,
    });
  } catch (err) {
    console.error('[Arigato] PUT /api/history failed:', err.message);
    return res.status(500).json({
      success: false,
      error: 'Көру тарихын сақтау кезінде қате орын алды',
    });
  }
});

app.post('/api/library/:animeId/episodes/:episode/toggle', requireAuth, async (req, res) => {
  try {
    const animeId = String(req.params.animeId || '').trim();
    const episodeNumber = Math.max(1, parseInt(req.params.episode, 10) || 1);
    if (!isValidAnilistId(animeId)) {
      return res.status(400).json({
        success: false,
        error: 'Valid integer "animeId" is required',
      });
    }
    const body = req.body || {};
    const result = await toggleEpisodeWatchedSql(req.authUser, {
      animeId,
      episodeNumber,
      title: String(body.title || ''),
      posterUrl: String(body.posterUrl || ''),
      totalEpisodes: Number(body.totalEpisodes || 0),
      isMovie: Boolean(body.isMovie),
    });
    return res.json({
      success: true,
      isWatched: Boolean(result?.isWatched),
      data: result?.entry || null,
    });
  } catch (err) {
    console.error('[Arigato] POST /api/library/:animeId/episodes/:episode/toggle failed:', err.message);
    return res.status(500).json({ success: false, error: err.message });
  }
});

app.delete('/api/history/:animeId', requireAuth, async (req, res) => {
  try {
    const animeId = String(req.params.animeId).trim();
    const removed = await deleteUserHistorySql(req.authUser, animeId);
    if (!removed) {
      return res.status(404).json({ success: false, error: 'History item not found' });
    }
    return res.json({ success: true, message: 'History deleted', animeId });
  } catch (err) {
    return res.status(500).json({ success: false, error: err.message });
  }
});

app.delete('/api/history', requireAuth, async (req, res) => {
  try {
    await clearUserHistorySql(req.authUser);
    return res.json({ success: true, message: 'All watch history cleared' });
  } catch (err) {
    return res.status(500).json({ success: false, error: err.message });
  }
});

// ---------------------------------------------------------------------------
// 5. PUBLIC NOTIFICATIONS & WATCH SYNC (JWT-PROTECTED SYNC)
// ---------------------------------------------------------------------------
app.post('/api/analytics/watch', requireAuth, async (req, res) => {
  try {
    const body = req.body || {};
    const animeId = String(body.animeId || '').trim();
    const dubName = String(body.dubName || body.voiceover || body.dubId || '').trim();
    const dubId = String(body.dubId || '').trim();
    const lang = String(body.language || '').trim().toLowerCase();
    const user = req.authUser;

    // Бөлек analytics_events кестесі жоқ — тек тіркелген қолданушының user_library жазбасын жаңартамыз
    if (user && isValidAnilistId(animeId)) {
      await upsertUserHistorySql(user, {
        animeId,
        title: String(body.title || '').trim(),
        posterUrl: String(body.posterUrl || '').trim(),
        episodeNumber: Math.max(1, Number(body.episodeNumber ?? body.episode ?? 1) || 1),
        positionSeconds: Math.max(0, Number(body.positionSeconds ?? 0) || 0),
        durationSeconds: Math.max(0, Number(body.durationSeconds ?? 0) || 0),
        selectedVoiceover: dubName || dubId || 'AniLibria',
      });
    }

    return res.json({
      success: true,
      data: { animeId, dubId, dubName, language: lang },
    });
  } catch (err) {
    console.error('[Arigato] POST /api/analytics/watch failed:', err.message);
    return res.status(500).json({ success: false, error: err.message });
  }
});

app.get('/api/notifications', async (req, res) => {
  try {
    const items = await listNotificationsSql();
    return res.json({
      success: true,
      count: items.length,
      data: items,
    });
  } catch (err) {
    return res.status(500).json({ success: false, error: err.message });
  }
});

// ---------------------------------------------------------------------------
// 6. SUPER ADMIN ENDPOINTS (/api/admin/...)
// ---------------------------------------------------------------------------
const KZ_MONTHS = ['Қаң', 'Ақп', 'Нау', 'Сәу', 'Мам', 'Мау', 'Шіл', 'Там', 'Қыр', 'Қаз', 'Қар', 'Жел'];

// Нақты уақыттағы SQL COUNT(*) және GROUP BY статистикасы (бөлек analytics кестесінсіз)
// ---------------------------------------------------------------------------
// 5.5. SUBSCRIPTIONS (DEMO CHECKOUT) & AI ASSISTANT (JWT-PROTECTED)
// ---------------------------------------------------------------------------
const SUBSCRIPTION_PLANS = {
  free: {
    id: 'free',
    monthlyKzt: 0,
    yearlyKzt: 0,
    aiDailyLimit: PLAN_AI_LIMITS.free,
  },
  plus: {
    id: 'plus',
    monthlyKzt: 990,
    yearlyKzt: 9500,
    yearlyDiscountPercent: 20,
    aiDailyLimit: PLAN_AI_LIMITS.plus,
  },
  pro: {
    id: 'pro',
    monthlyKzt: 1990,
    yearlyKzt: 19100,
    yearlyDiscountPercent: 20,
    aiDailyLimit: PLAN_AI_LIMITS.pro,
  },
};

app.get('/api/subscription/plans', (_req, res) => {
  return res.json({
    success: true,
    isDemoMode: true,
    plans: Object.values(SUBSCRIPTION_PLANS),
  });
});

app.get('/api/subscription/me', requireAuth, async (req, res) => {
  try {
    const safeUser = sanitizeUser(req.authUser);
    const quota = computeAiQuotaFromUser(req.authUser);
    const transactions = await listSubscriptionTransactionsSql({
      userId: req.authUser.id,
      limit: 20,
    });
    return res.json({
      success: true,
      plan: safeUser.plan,
      planExpiresAt: safeUser.planExpiresAt,
      planAutoRenew: safeUser.planAutoRenew,
      quota,
      user: safeUser,
      transactions,
    });
  } catch (err) {
    return res.status(500).json({ success: false, error: err.message });
  }
});

app.post('/api/subscription/demo-checkout', sensitiveRateLimiter, requireAuth, async (req, res) => {
  try {
    const body = req.body || {};
    const planId = String(body.plan || '').trim().toLowerCase();
    const billingCycle = String(body.billingCycle || 'monthly').trim().toLowerCase() === 'yearly'
      ? 'yearly'
      : 'monthly';
    const planDef = SUBSCRIPTION_PLANS[planId];
    if (!planDef) {
      return res.status(400).json({
        success: false,
        code: 'INVALID_PLAN',
        message: 'Жарамсыз тариф таңдалды (free / plus / pro)',
      });
    }
    const amountKzt = billingCycle === 'yearly' ? planDef.yearlyKzt : planDef.monthlyKzt;
    const result = await activateUserSubscriptionSql({
      user: req.authUser,
      plan: planId,
      billingCycle,
      amountKzt,
      isDemo: true,
      autoRenew: planId !== 'free',
    });
    const safeUser = sanitizeUser(result.user);
    return res.json({
      success: true,
      isDemo: true,
      user: safeUser,
      transaction: result.transaction,
      quota: computeAiQuotaFromUser(result.user),
    });
  } catch (err) {
    console.error('[Arigato Subscription] demo-checkout failed:', err.message);
    return res.status(500).json({ success: false, error: err.message });
  }
});

const adminAiRateLimiter = createRateLimiter({
  windowMs: 15 * 60 * 1000,
  maxRequests: 240,
  keyPrefix: 'ai_admin',
});

function aiRouteRateLimiter(req, res, next) {
  if (isVerifiedAdminUser(req.authUser)) {
    return adminAiRateLimiter(req, res, next);
  }
  return sensitiveRateLimiter(req, res, next);
}

app.get('/api/ai/quota', requireAuth, aiRouteRateLimiter, (req, res) => {
  const quota = computeAiQuotaFromUser(req.authUser);
  return res.json({
    success: true,
    ...quota,
  });
});

app.post('/api/ai/recommend', requireAuth, aiRouteRateLimiter, async (req, res) => {
  try {
    const body = req.body || {};
    const prompt = String(body.prompt || body.message || '').trim();
    const lang = String(body.lang || req.authUser.language || 'kk').trim().toLowerCase();
    if (!prompt) {
      return res.status(400).json({
        success: false,
        code: 'EMPTY_PROMPT',
        message: 'Сұрағыңызды жазыңыз',
      });
    }

    // Layer-1 Server Pre-Filter (runs BEFORE Gemini API and BEFORE deducting daily quota)
    const preCheck = preFilterPrompt(prompt, lang);
    if (preCheck.action === 'block' || preCheck.action === 'greeting') {
      const currentQuota = computeAiQuotaFromUser(req.authUser);
      console.log(`[Arigato AI] Served via prefilter-${preCheck.reason} (quota preserved)`);
      return res.json({
        success: true,
        reply: preCheck.reply,
        provider: `prefilter-${preCheck.reason}`,
        blocked: preCheck.action === 'block',
        recommendations: [],
        quota: currentQuota,
      });
    }

    const currentQuota = computeAiQuotaFromUser(req.authUser);
    if (!currentQuota.unlimited && currentQuota.remaining <= 0) {
      return res.status(429).json({
        success: false,
        code: 'AI_LIMIT_REACHED',
        message: 'Бүгінгі AI сұраныс лимиті аяқталды. Тарифті жаңартыңыз.',
        quota: currentQuota,
      });
    }

    const [homeData, savedItems, historyItems] = await Promise.all([
      getHomeCatalog({ forceRefresh: false, lang }).catch(() => ({})),
      getUserSavedLibrarySql(req.authUser).catch(() => []),
      getUserHistoryLibrarySql(req.authUser).catch(() => []),
    ]);

    const aiRes = await generateAiRecommendation({
      prompt,
      lang,
      homeData,
      savedItems,
      historyItems,
      favoriteGenres: req.authUser.favoriteGenres || [],
    });

    const hasValidReply = Boolean(aiRes && String(aiRes.reply || '').trim().length > 0);
    const updatedQuota = hasValidReply
      ? await consumeAiQuotaSql(req.authUser)
      : currentQuota;

    return res.json({
      success: true,
      reply: aiRes.reply,
      provider: aiRes.provider,
      recommendations: aiRes.recommendations,
      quota: updatedQuota,
    });
  } catch (err) {
    console.error('[Arigato AI] /api/ai/recommend failed:', err.message);
    return res.status(500).json({
      success: false,
      error: 'AI көмекші уақытша қолжетімсіз',
    });
  }
});

// Strict JWT Admin guard for ALL /api/admin/* endpoints
app.use('/api/admin', sensitiveRateLimiter, requireAdmin);

app.get('/api/admin/subscriptions', async (req, res) => {
  try {
    const planFilter = String(req.query.plan || '').trim().toLowerCase();
    const summary = await getAdminSubscriptionsSummarySql({ planFilter });
    return res.json({
      success: true,
      ...summary,
    });
  } catch (err) {
    return res.status(500).json({ success: false, error: err.message });
  }
});

app.post('/api/admin/users/:id/plan', async (req, res) => {
  try {
    const targetId = String(req.params.id || '').trim();
    const body = req.body || {};
    const planId = String(body.plan || 'free').trim().toLowerCase();
    const billingCycle = String(body.billingCycle || 'monthly').trim().toLowerCase() === 'yearly'
      ? 'yearly'
      : 'monthly';
    if (!SUBSCRIPTION_PLANS[planId]) {
      return res.status(400).json({ success: false, error: 'Invalid plan (free/plus/pro)' });
    }
    const targetUser = await findUserByIdentifierSql({ id: targetId, email: targetId });
    if (!targetUser) {
      return res.status(404).json({ success: false, error: 'User not found' });
    }
    const result = await activateUserSubscriptionSql({
      user: targetUser,
      plan: planId,
      billingCycle,
      amountKzt: 0,
      isDemo: false,
      autoRenew: false,
      durationDays: Number(body.durationDays) || (planId === 'free' ? 0 : 30),
    });
    return res.json({
      success: true,
      user: sanitizeUser(result.user),
      transaction: result.transaction,
    });
  } catch (err) {
    return res.status(500).json({ success: false, error: err.message });
  }
});

app.get('/api/admin/stats', async (req, res) => {
  try {
    const stats = await getAdminStatsSql(KZ_MONTHS);
    return res.json(stats);
  } catch (err) {
    console.error('[Arigato Admin] GET /api/admin/stats failed:', err.message);
    return res.status(500).json({
      success: false,
      error: 'Статистиканы жүктеу кезінде қате орын алды',
    });
  }
});

// GET /api/admin/users
app.get('/api/admin/users', async (req, res) => {
  try {
    const q = String(req.query.q || '').trim().toLowerCase();
    const rawUsers = await listUsersSql();
    let users = await Promise.all(
      rawUsers.map(async (rawUser) => {
        const clean = sanitizeUser(rawUser);
        let savedCount = 0;
        let watchedEpisodesCount = 0;
        try {
          const [saved, history] = await Promise.all([
            getUserSavedLibrarySql(rawUser),
            getUserHistoryLibrarySql(rawUser),
          ]);
          savedCount = Array.isArray(saved) ? saved.length : 0;
          if (Array.isArray(history)) {
            for (const h of history) {
              if (Array.isArray(h.watchedEpisodes)) {
                watchedEpisodesCount += h.watchedEpisodes.length;
              }
            }
          }
        } catch (_) {}
        return {
          ...clean,
          savedCount,
          watchedEpisodesCount,
        };
      }),
    );
    if (q) {
      users = users.filter(
        (u) =>
          String(u.email || '').toLowerCase().includes(q) ||
          String(u.name || '').toLowerCase().includes(q) ||
          String(u.username || '').toLowerCase().includes(q),
      );
    }
    return res.json({
      success: true,
      count: users.length,
      data: users,
    });
  } catch (err) {
    return res.status(500).json({ success: false, error: err.message });
  }
});

// POST /api/admin/users/:id/ban
app.post('/api/admin/users/:id/ban', async (req, res) => {
  try {
    const identifier = decodeURIComponent(String(req.params.id || '')).trim();
    const explicitBan = req.body && typeof req.body.isBanned === 'boolean'
      ? req.body.isBanned
      : null;

    const updated = await setUserBanStatusSql(identifier, explicitBan);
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
  } catch (err) {
    return res.status(500).json({ success: false, error: err.message });
  }
});

// GET/POST/DELETE /api/admin/animes
app.get('/api/admin/animes', async (req, res) => {
  const db = await getDb();
  res.json({
    success: true,
    count: db.animes.length,
    data: db.animes,
  });
});

app.post('/api/admin/animes', createOrUpsertAnime);

// GET /api/admin/dubs — list all admin-added custom voiceover links
app.get('/api/admin/dubs', async (req, res) => {
  const db = await getDb();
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

// GET/POST/DELETE /api/admin/notifications (PostgreSQL `notifications` table)
app.get('/api/admin/notifications', async (req, res) => {
  try {
    const items = await listNotificationsSql();
    return res.json({
      success: true,
      count: items.length,
      data: items,
    });
  } catch (err) {
    return res.status(500).json({ success: false, error: err.message });
  }
});

app.post('/api/admin/notifications', async (req, res) => {
  try {
    const body = req.body || {};
    const titleKk = String(body.titleKk || body.title_kk || body.title || '').trim();
    const titleRu = String(body.titleRu || body.title_ru || '').trim() || null;
    const titleEn = String(body.titleEn || body.title_en || '').trim() || null;
    const bodyKk = String(body.bodyKk || body.body_kk || body.message || body.description || '').trim();
    const bodyRu = String(body.bodyRu || body.body_ru || '').trim() || null;
    const bodyEn = String(body.bodyEn || body.body_en || '').trim() || null;

    if (!titleKk || !bodyKk) {
      return res.status(400).json({
        success: false,
        error: 'Хабарлама тақырыбы мен мәтіні міндетті',
      });
    }

    const notification = await createNotificationSql({
      titleKk,
      titleRu,
      titleEn,
      bodyKk,
      bodyRu,
      bodyEn,
      animeId: body.animeId ? String(body.animeId).trim() : null,
    });

    return res.status(201).json({
      success: true,
      data: notification,
    });
  } catch (err) {
    return res.status(500).json({ success: false, error: err.message });
  }
});

app.delete('/api/admin/notifications/:id', async (req, res) => {
  try {
    const id = String(req.params.id || '').trim();
    const removed = await deleteNotificationSql(id);
    if (!removed) {
      return res.status(404).json({ success: false, error: 'Хабарлама табылмады' });
    }
    return res.json({ success: true, id });
  } catch (err) {
    return res.status(500).json({ success: false, error: err.message });
  }
});

// GET/PATCH/DELETE /api/admin/reports (PostgreSQL `video_reports` table)
app.get('/api/admin/reports', async (req, res) => {
  try {
    const items = await listVideoReportsSql();
    return res.json({
      success: true,
      count: items.length,
      data: items,
    });
  } catch (err) {
    console.error('[Arigato Admin] GET /api/admin/reports failed:', err.message);
    return res.status(500).json({
      success: false,
      error: 'Шағымдарды жүктеу кезінде қате орын алды',
    });
  }
});

app.patch('/api/admin/reports/:id', async (req, res) => {
  try {
    const id = String(req.params.id || '').trim();
    const status = String(req.body?.status || 'resolved').trim().toLowerCase();
    const updated = await updateVideoReportStatusSql(id, status);
    if (!updated) {
      return res.status(404).json({ success: false, error: 'Шағым табылмады' });
    }
    return res.json({
      success: true,
      message: updated.status === 'resolved' ? 'Шағым шешілді деп белгіленді' : 'Мәртебе жаңартылды',
      data: updated,
    });
  } catch (err) {
    return res.status(500).json({ success: false, error: err.message });
  }
});

app.delete('/api/admin/reports/:id', async (req, res) => {
  try {
    const id = String(req.params.id || '').trim();
    const removed = await deleteVideoReportSql(id);
    if (!removed) {
      return res.status(404).json({ success: false, error: 'Шағым табылмады' });
    }
    return res.json({ success: true, id });
  } catch (err) {
    return res.status(500).json({ success: false, error: err.message });
  }
});

// ---------------------------------------------------------------------------
// Flutter Web SPA Fallback (/api/* және /admin-нен басқа барлық GET сұраныстар)
// ---------------------------------------------------------------------------
app.use((req, res, next) => {
  if (
    req.method === 'GET' &&
    !req.path.startsWith('/api') &&
    !req.path.startsWith('/admin') &&
    !req.path.startsWith('/public') &&
    fs.existsSync(WEB_INDEX_HTML)
  ) {
    res.setHeader('Cache-Control', 'no-cache, no-store, must-revalidate');
    res.setHeader('Pragma', 'no-cache');
    res.setHeader('Expires', '0');
    return res.sendFile(WEB_INDEX_HTML);
  }
  return next();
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

async function startServer() {
  const dbStatus = await initDatabase();

  app.listen(PORT, '0.0.0.0', () => {
    console.log('');
    console.log('==========================================================');
    console.log('  Arigato Play Backend & Super Admin v2.0 is running!');
    console.log(`  API Base:     http://localhost:${PORT}/api`);
    console.log(`  Super Admin:  http://localhost:${PORT}/admin`);
    console.log(
      `  Database:     ${dbStatus.database} (${dbStatus.dbHost}) [${dbStatus.dbConnected ? 'CONNECTED' : 'NOT CONNECTED'}]`,
    );
    console.log('==========================================================');
    console.log('');
  });
}

startServer().catch((err) => {
  console.error('[Arigato Backend] Fatal startup error:', err);
  process.exit(1);
});
