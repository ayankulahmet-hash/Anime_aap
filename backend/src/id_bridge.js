'use strict';

const fs = require('fs');
const path = require('path');

const FRIBB_FULL_URL =
  'https://raw.githubusercontent.com/Fribb/anime-lists/master/anime-list-full.json';
const KOMETA_IDS_URL =
  'https://raw.githubusercontent.com/Kometa-Team/Anime-IDs/master/anime_ids.json';

const FRIBB_CACHE_PATH = path.join(__dirname, '..', 'data', 'fribb_anime_list_full.json');
const KOMETA_CACHE_PATH = path.join(__dirname, '..', 'data', 'kometa_anime_ids.json');
const REFRESH_INTERVAL_MS = 24 * 60 * 60 * 1000; // 24 hours
const TMDB_BASE = 'https://api.themoviedb.org/3';
const ANILIST_GRAPHQL_URL = 'https://graphql.anilist.co';

const anilistBridgeMap = new Map();
const anilistMetaCache = new Map();
let initialized = false;
let refreshPromise = null;
let refreshTimer = null;
let lastLoadedAt = null;

function isValidAnilistId(value) {
  const s = String(value ?? '').trim();
  return /^[1-9]\d*$/.test(s);
}

function createTimeoutSignal(ms) {
  if (typeof AbortSignal !== 'undefined' && typeof AbortSignal.timeout === 'function') {
    return AbortSignal.timeout(ms);
  }
  const c = new AbortController();
  const t = setTimeout(() => c.abort(), ms);
  if (typeof t.unref === 'function') t.unref();
  return c.signal;
}

function parsePositiveInt(val) {
  if (typeof val === 'number' && Number.isInteger(val) && val > 0) return val;
  const s = String(val ?? '').trim();
  if (!s) return null;
  const first = s.split(',')[0].trim();
  const n = Number(first);
  return Number.isInteger(n) && n > 0 ? n : null;
}

function parseNonNegativeSeason(val) {
  if (val === null || val === undefined || val === '') return null;
  const n = Number(val);
  return Number.isInteger(n) && n >= 0 ? n : null;
}

function normalizeFribbTmdb(entry) {
  const raw = entry?.themoviedb_id;
  const mediaTypeUpper = String(entry?.type || '').trim().toUpperCase();
  const rawTmdbSeason = parseNonNegativeSeason(entry?.season?.tmdb);
  const rawTvdbSeason = parseNonNegativeSeason(entry?.season?.tvdb);
  const explicitSeason = rawTmdbSeason !== null ? rawTmdbSeason : rawTvdbSeason;

  if (raw && typeof raw === 'object') {
    const tvId = parsePositiveInt(raw.tv);
    if (tvId) {
      return { type: 'tv', id: tvId, season: explicitSeason };
    }
    const movieId = parsePositiveInt(raw.movie);
    if (movieId) {
      return { type: 'movie', id: movieId, season: 1 };
    }
    return null;
  }

  const numId = parsePositiveInt(raw);
  if (numId) {
    const tmdbType = mediaTypeUpper === 'MOVIE' ? 'movie' : 'tv';
    return {
      type: tmdbType,
      id: numId,
      season: tmdbType === 'movie' ? 1 : explicitSeason,
    };
  }

  return null;
}

function populateMapFromSources(fribbArr, kometaObj) {
  const nextMap = new Map();

  // 1. Fribb anime-list-full.json
  if (Array.isArray(fribbArr)) {
    for (const item of fribbArr) {
      if (!item || typeof item !== 'object') continue;
      const anilistId = parsePositiveInt(item.anilist_id);
      if (!anilistId) continue;

      const malId = parsePositiveInt(item.mal_id);
      const tvdbId = parsePositiveInt(item.thetvdb_id ?? item.tvdb_id);
      const tmdb = normalizeFribbTmdb(item);

      nextMap.set(anilistId, {
        anilistId,
        malId,
        tvdbId,
        thetvdbId: tvdbId,
        type: String(item.type || '').trim().toUpperCase() || null,
        tmdb,
      });
    }
  }

  // 2. Kometa Anime-IDs anime_ids.json (enriches tvdb_id, tvdb_season, mal_id, tmdb_movie_id/tmdb_show_id)
  if (kometaObj && typeof kometaObj === 'object' && !Array.isArray(kometaObj)) {
    for (const entry of Object.values(kometaObj)) {
      if (!entry || typeof entry !== 'object') continue;
      const anilistId = parsePositiveInt(entry.anilist_id);
      if (!anilistId) continue;

      const kMal = parsePositiveInt(entry.mal_id);
      const kTvdb = parsePositiveInt(entry.tvdb_id);
      const kSeason = parseNonNegativeSeason(entry.tvdb_season);
      const kTmdbMovie = parsePositiveInt(entry.tmdb_movie_id);
      const kTmdbShow = parsePositiveInt(entry.tmdb_show_id);

      const prev = nextMap.get(anilistId);
      if (!prev) {
        let tmdb = null;
        if (kTmdbShow) {
          tmdb = { type: 'tv', id: kTmdbShow, season: kSeason };
        } else if (kTmdbMovie) {
          tmdb = { type: 'movie', id: kTmdbMovie, season: 1 };
        }
        nextMap.set(anilistId, {
          anilistId,
          malId: kMal,
          tvdbId: kTvdb,
          thetvdbId: kTvdb,
          type: kTmdbMovie ? 'MOVIE' : null,
          tmdb,
        });
      } else {
        if (!prev.malId && kMal) prev.malId = kMal;
        if (!prev.tvdbId && kTvdb) {
          prev.tvdbId = kTvdb;
          prev.thetvdbId = kTvdb;
        }
        if (!prev.tmdb) {
          if (kTmdbShow) {
            prev.tmdb = { type: 'tv', id: kTmdbShow, season: kSeason };
          } else if (kTmdbMovie) {
            prev.tmdb = { type: 'movie', id: kTmdbMovie, season: 1 };
          }
        } else if (
          prev.tmdb.type === 'tv' &&
          prev.tmdb.season === null &&
          kSeason !== null
        ) {
          prev.tmdb.season = kSeason;
        }
      }
    }
  }

  if (nextMap.size > 0) {
    anilistBridgeMap.clear();
    for (const [k, v] of nextMap.entries()) {
      anilistBridgeMap.set(k, v);
    }
    lastLoadedAt = new Date().toISOString();
  }
  return nextMap.size;
}

function readJsonFileSafe(filePath) {
  try {
    if (!fs.existsSync(filePath)) return null;
    const raw = fs.readFileSync(filePath, 'utf8');
    if (!raw) return null;
    return JSON.parse(raw);
  } catch (err) {
    console.warn(`[IdBridge] Cache read warning (${path.basename(filePath)}):`, err.message);
    return null;
  }
}

function loadCachedBridgeSync() {
  const fribb = readJsonFileSafe(FRIBB_CACHE_PATH);
  const kometa = readJsonFileSafe(KOMETA_CACHE_PATH);
  if (!fribb && !kometa) return false;
  return populateMapFromSources(fribb, kometa) > 0;
}

function isFileFresh(filePath) {
  try {
    if (!fs.existsSync(filePath)) return false;
    const stat = fs.statSync(filePath);
    return Date.now() - stat.mtimeMs < REFRESH_INTERVAL_MS && stat.size > 1024;
  } catch (_) {
    return false;
  }
}

function isCacheFresh() {
  return isFileFresh(FRIBB_CACHE_PATH) && isFileFresh(KOMETA_CACHE_PATH);
}

async function downloadAndCacheFile(url, cachePath) {
  try {
    const res = await fetch(url, {
      signal: createTimeoutSignal(30000),
      headers: {
        'User-Agent': 'ArigatoPlayBackend/2.0',
        Accept: 'application/json',
      },
    });
    if (!res.ok) throw new Error(`HTTP ${res.status}`);
    const text = await res.text();
    const parsed = JSON.parse(text);
    await fs.promises.mkdir(path.dirname(cachePath), { recursive: true });
    const tmpPath = `${cachePath}.tmp`;
    await fs.promises.writeFile(tmpPath, text, 'utf8');
    await fs.promises.rename(tmpPath, cachePath);
    return parsed;
  } catch (err) {
    console.warn(`[IdBridge] Download failed for ${path.basename(cachePath)}:`, err.message);
    return readJsonFileSafe(cachePath);
  }
}

async function refreshIdBridge({ force = false } = {}) {
  if (!force && isCacheFresh() && anilistBridgeMap.size > 0) {
    return anilistBridgeMap.size;
  }
  if (refreshPromise) return refreshPromise;

  refreshPromise = (async () => {
    try {
      const [fribb, kometa] = await Promise.all([
        force || !isFileFresh(FRIBB_CACHE_PATH)
          ? downloadAndCacheFile(FRIBB_FULL_URL, FRIBB_CACHE_PATH)
          : Promise.resolve(readJsonFileSafe(FRIBB_CACHE_PATH)),
        force || !isFileFresh(KOMETA_CACHE_PATH)
          ? downloadAndCacheFile(KOMETA_IDS_URL, KOMETA_CACHE_PATH)
          : Promise.resolve(readJsonFileSafe(KOMETA_CACHE_PATH)),
      ]);
      const count = populateMapFromSources(fribb, kometa);
      if (count === 0 && anilistBridgeMap.size === 0) {
        loadCachedBridgeSync();
      }
      return anilistBridgeMap.size;
    } finally {
      refreshPromise = null;
    }
  })();

  return refreshPromise;
}

function initIdBridge() {
  if (!initialized) {
    initialized = true;
    loadCachedBridgeSync();

    if (!isCacheFresh() || anilistBridgeMap.size === 0) {
      refreshIdBridge({ force: anilistBridgeMap.size === 0 }).catch(() => {});
    }

    refreshTimer = setInterval(() => {
      refreshIdBridge({ force: true }).catch(() => {});
    }, REFRESH_INTERVAL_MS);
    if (refreshTimer && typeof refreshTimer.unref === 'function') {
      refreshTimer.unref();
    }
  }
  return anilistBridgeMap.size;
}

async function getBridgeByAnilistId(anilistId) {
  if (!isValidAnilistId(anilistId)) return null;
  if (!initialized) {
    initIdBridge();
  }
  const numId = Number(String(anilistId).trim());
  if (anilistBridgeMap.size === 0 && refreshPromise) {
    await refreshPromise;
  } else if (anilistBridgeMap.size === 0 && !isCacheFresh()) {
    await refreshIdBridge({ force: true });
  }
  return anilistBridgeMap.get(numId) || null;
}

// ---------------------------------------------------------------------------
// Tier 2: Smart Auto-Search for new/ongoing anime or missing TMDB season
// ---------------------------------------------------------------------------
async function fetchAnilistMeta(anilistId) {
  const numId = parsePositiveInt(anilistId);
  if (!numId) return null;
  const cached = anilistMetaCache.get(numId);
  if (cached && Date.now() < cached.expiresAt) return cached.data;

  try {
    const res = await fetch(ANILIST_GRAPHQL_URL, {
      method: 'POST',
      signal: createTimeoutSignal(4500),
      headers: {
        'Content-Type': 'application/json',
        Accept: 'application/json',
      },
      body: JSON.stringify({
        query: `query ($id: Int) {
          Media(id: $id, type: ANIME) {
            id
            idMal
            format
            seasonYear
            startDate { year }
            episodes
            title { romaji english }
          }
        }`,
        variables: { id: numId },
      }),
    });
    if (!res.ok) return null;
    const json = await res.json();
    const media = json?.data?.Media;
    if (!media) return null;
    const data = {
      id: media.id,
      malId: parsePositiveInt(media.idMal),
      format: String(media.format || '').trim().toUpperCase() || null,
      year: parsePositiveInt(media.seasonYear || media.startDate?.year),
      episodes: parsePositiveInt(media.episodes),
      romajiTitle: String(media.title?.romaji || '').trim(),
      englishTitle: String(media.title?.english || '').trim(),
    };
    anilistMetaCache.set(numId, { data, expiresAt: Date.now() + 6 * 60 * 60 * 1000 });
    return data;
  } catch (_) {
    return null;
  }
}

function stripSeasonSuffix(raw) {
  return String(raw || '')
    .replace(/\s*\((?:tv|тв|\d{4})\)\s*/gi, ' ')
    .replace(
      /\s*[:\-–—]?\s*(?:\d+(?:st|nd|rd|th)?\s+season|season\s+\d+|part\s+\d+|cour\s+\d+|ova|specials?|the\s+final\s+season)\b.*$/i,
      '',
    )
    .replace(/\s+/g, ' ')
    .trim();
}

function extractSeasonHint(raw) {
  const s = String(raw || '').toLowerCase();
  if (/\b(?:ova|oad|special)\b/.test(s)) return 0;
  let m = s.match(/\bseason\s*(\d+)\b/);
  if (m) return Number(m[1]);
  m = s.match(/\b(\d+)(?:st|nd|rd|th)\s+season\b/);
  if (m) return Number(m[1]);
  return null;
}

async function fetchTmdbJson(url, timeoutMs = 4000) {
  try {
    const res = await fetch(url, {
      signal: createTimeoutSignal(timeoutMs),
      headers: { Accept: 'application/json' },
    });
    if (!res.ok) return null;
    return await res.json();
  } catch (_) {
    return null;
  }
}

function pickSeasonFromTmdbSeasons(seasons, { format, year, episodes, titles = [] }) {
  if (!Array.isArray(seasons) || seasons.length === 0) return 1;
  const fmt = String(format || '').toUpperCase();

  // OVA / SPECIAL -> season_number = 0
  if (fmt === 'OVA' || fmt === 'SPECIAL') {
    const hasZero = seasons.some((s) => Number(s?.season_number) === 0);
    if (hasZero) return 0;
  }

  const regularSeasons = seasons.filter((s) => Number(s?.season_number) >= 1);
  if (regularSeasons.length === 0) return 1;

  // Match by AniList seasonYear vs TMDB air_date year (±1 year)
  if (year && year > 1900) {
    let best = null;
    let bestScore = -1;
    const hint = titles.map(extractSeasonHint).find((h) => h !== null && h >= 1) ?? null;

    for (const s of regularSeasons) {
      const sNum = Number(s.season_number);
      const airYear = Number(String(s.air_date || '').slice(0, 4) || 0);
      if (airYear > 1900 && Math.abs(airYear - year) <= 1) {
        let score = airYear === year ? 10 : 6;
        if (hint !== null && sNum === hint) score += 5;
        if (episodes && Number(s.episode_count) === episodes) score += 3;
        if (score > bestScore) {
          bestScore = score;
          best = sNum;
        }
      }
    }
    if (best !== null) return best;
  }

  // Fallback to season hint in title if available
  const hint = titles.map(extractSeasonHint).find((h) => h !== null && h >= 0) ?? null;
  if (hint !== null && seasons.some((s) => Number(s?.season_number) === hint)) {
    return hint;
  }

  return Number(regularSeasons[0].season_number) || 1;
}

/**
 * Tier 2 Smart Auto-Search:
 * Resolves TMDB { type, id, season } and tvdbId for any anime missing from Fribb/Kometa
 * or missing a season number.
 */
async function smartResolveTmdbSeason({
  anilistId,
  existingTmdb = null,
  existingTvdbId = null,
  tmdbKey = '',
  queryTitles = [],
  format = null,
  year = null,
}) {
  const key = String(tmdbKey || process.env.TMDB_API_KEY || '').trim();
  if (!key) return null;

  const meta = await fetchAnilistMeta(anilistId);
  const effFormat = String(format || meta?.format || '').toUpperCase();
  const effYear = parsePositiveInt(year || meta?.year);
  const effEpisodes = meta?.episodes || null;
  const effMal = meta?.malId || null;

  // Ordered search titles: romajiTitle -> englishTitle -> cleaned base title
  const rawTitles = [
    meta?.romajiTitle,
    meta?.englishTitle,
    ...queryTitles,
  ].filter(Boolean);

  const searchQueries = [];
  const seenQ = new Set();
  const pushQ = (q) => {
    const clean = String(q || '').replace(/\s+/g, ' ').trim();
    if (clean.length < 2) return;
    const k = clean.toLowerCase();
    if (!seenQ.has(k)) {
      seenQ.add(k);
      searchQueries.push(clean);
    }
  };
  for (const t of rawTitles) pushQ(t);
  for (const t of rawTitles) pushQ(stripSeasonSuffix(t));

  let tmdbTarget = existingTmdb && existingTmdb.id ? { ...existingTmdb } : null;
  let tvdbId = parsePositiveInt(existingTvdbId);

  // If we don't have tmdbId yet, try TMDB /find/{tvdbId} first
  if (!tmdbTarget && tvdbId) {
    const findData = await fetchTmdbJson(
      `${TMDB_BASE}/find/${encodeURIComponent(String(tvdbId))}?api_key=${encodeURIComponent(
        key,
      )}&external_source=tvdb_id`,
      3500,
    );
    if (effFormat === 'MOVIE' && findData?.movie_results?.[0]?.id) {
      tmdbTarget = { type: 'movie', id: Number(findData.movie_results[0].id), season: 1 };
    } else if (findData?.tv_results?.[0]?.id) {
      tmdbTarget = { type: 'tv', id: Number(findData.tv_results[0].id), season: null };
    } else if (findData?.movie_results?.[0]?.id) {
      tmdbTarget = { type: 'movie', id: Number(findData.movie_results[0].id), season: 1 };
    }
  }

  // If still missing tmdbId, strictly search TMDB movie (for MOVIE) or tv (for TV/OVA/SPECIAL)
  if (!tmdbTarget && searchQueries.length > 0) {
    const isMovie = effFormat === 'MOVIE';
    const mediaType = isMovie ? 'movie' : 'tv';

    for (const q of searchQueries.slice(0, 4)) {
      const url = `${TMDB_BASE}/search/${mediaType}?api_key=${encodeURIComponent(
        key,
      )}&query=${encodeURIComponent(q)}&include_adult=false`;
      const data = await fetchTmdbJson(url, 3500);
      const results = Array.isArray(data?.results) ? data.results : [];
      const hit = results.find((r) => {
        const genres = Array.isArray(r?.genre_ids) ? r.genre_ids : [];
        if (!genres.includes(16)) return false;
        if (!isMovie && String(r?.original_language || '').toLowerCase() !== 'ja') {
          return false;
        }
        return Boolean(r.backdrop_path || r.poster_path);
      });
      if (hit?.id) {
        tmdbTarget = {
          type: mediaType,
          id: Number(hit.id),
          season: isMovie ? 1 : null,
        };
        break;
      }
    }
  }

  if (!tmdbTarget || !tmdbTarget.id) return null;

  // Resolve exact season_number for TV / OVA / SPECIAL when missing
  if (tmdbTarget.type === 'tv' && tmdbTarget.season === null) {
    const [tvDetails, extIds] = await Promise.all([
      fetchTmdbJson(
        `${TMDB_BASE}/tv/${tmdbTarget.id}?api_key=${encodeURIComponent(key)}`,
        3500,
      ),
      !tvdbId
        ? fetchTmdbJson(
            `${TMDB_BASE}/tv/${tmdbTarget.id}/external_ids?api_key=${encodeURIComponent(key)}`,
            3000,
          )
        : Promise.resolve(null),
    ]);
    if (!tvdbId && extIds?.tvdb_id) {
      tvdbId = parsePositiveInt(extIds.tvdb_id);
    }
    tmdbTarget.season = pickSeasonFromTmdbSeasons(tvDetails?.seasons || [], {
      format: effFormat,
      year: effYear,
      episodes: effEpisodes,
      titles: rawTitles,
    });
  } else if (tmdbTarget.type === 'tv' && !tvdbId) {
    const extIds = await fetchTmdbJson(
      `${TMDB_BASE}/tv/${tmdbTarget.id}/external_ids?api_key=${encodeURIComponent(key)}`,
      3000,
    );
    if (extIds?.tvdb_id) {
      tvdbId = parsePositiveInt(extIds.tvdb_id);
    }
  }

  return {
    tmdb: {
      type: tmdbTarget.type === 'movie' ? 'movie' : 'tv',
      id: Number(tmdbTarget.id),
      season:
        tmdbTarget.type === 'movie'
          ? 1
          : parseNonNegativeSeason(tmdbTarget.season) ?? 1,
    },
    tvdbId,
    malId: effMal,
  };
}

function getIdBridgeStats() {
  return {
    entries: anilistBridgeMap.size,
    lastLoadedAt,
    cacheFiles: [FRIBB_CACHE_PATH, KOMETA_CACHE_PATH],
  };
}

module.exports = {
  isValidAnilistId,
  initIdBridge,
  refreshIdBridge,
  getBridgeByAnilistId,
  smartResolveTmdbSeason,
  getIdBridgeStats,
};
