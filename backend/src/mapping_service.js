'use strict';

const fs = require('fs');
const path = require('path');
const { isValidAnilistId, getBridgeByAnilistId } = require('./id_bridge');
const { searchAnimeVostRelease } = require('./animevost');
const { searchDreamCastRelease } = require('./dreamcast');
const { findAllAnimeShow } = require('./allanime');

const MAPPING_FILE_PATH = path.join(__dirname, '..', 'data', 'anime_mapping.json');
const NEGATIVE_TTL_MS = 2 * 60 * 1000; // 2-minute transient RAM cooldown; NEVER persisted forever

let mappingStore = null;
let writeQueue = Promise.resolve();
const inFlightResolutions = new Map();
const negativeLookupRam = new Map();

function ensureLoaded() {
  if (mappingStore !== null) return mappingStore;
  let cleanedStaleNone = false;
  try {
    if (fs.existsSync(MAPPING_FILE_PATH)) {
      const raw = fs.readFileSync(MAPPING_FILE_PATH, 'utf8');
      const parsed = JSON.parse(raw);
      if (parsed && typeof parsed === 'object' && !Array.isArray(parsed)) {
        // Purge any stale "none" entries so valid anime are never permanently blocked
        for (const [k, v] of Object.entries(parsed)) {
          if (!v || v.status === 'none') {
            delete parsed[k];
            cleanedStaleNone = true;
          }
        }
        mappingStore = parsed;
        if (cleanedStaleNone) {
          saveMappingStoreAsync();
        }
        return mappingStore;
      }
    }
  } catch (err) {
    console.warn('[MappingService] Failed to parse anime_mapping.json:', err.message);
  }
  mappingStore = {};
  return mappingStore;
}

function saveMappingStoreAsync() {
  const storeRef = ensureLoaded();
  const cleanCopy = {};
  for (const [k, v] of Object.entries(storeRef)) {
    if (v && v.status !== 'none') {
      cleanCopy[k] = v;
    }
  }
  const snapshot = JSON.stringify(cleanCopy, null, 2);
  writeQueue = writeQueue
    .then(async () => {
      await fs.promises.mkdir(path.dirname(MAPPING_FILE_PATH), { recursive: true });
      const tmp = `${MAPPING_FILE_PATH}.tmp`;
      await fs.promises.writeFile(tmp, `${snapshot}\n`, 'utf8');
      await fs.promises.rename(tmp, MAPPING_FILE_PATH);
    })
    .catch((err) => {
      console.error('[MappingService] Failed to save anime_mapping.json:', err.message);
    });
  return writeQueue;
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

function normalizeTitle(v) {
  return String(v || '')
    .toLowerCase()
    .replace(/[^\p{L}\p{N}\s]+/gu, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

function cleanAnimeTitleForSearch(raw) {
  return String(raw || '')
    .replace(/\s*\((?:tv|тв|\d{4})\)\s*/gi, ' ')
    .replace(
      /\s*[:\-–—]?\s*(?:\d+(?:st|nd|rd|th)?\s+season|season\s+\d+|part\s+\d+|cour\s+\d+)\b.*$/i,
      '',
    )
    .replace(/[^\p{L}\p{N}\s]+/gu, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

function extractSeasonNum(title) {
  const s = String(title || '').toLowerCase();
  let m = s.match(/\b(?:season|сезон|s)\s*(\d+)\b/);
  if (m) return Number(m[1]);
  m = s.match(/\b(\d+)(?:st|nd|rd|th)\s+season\b/);
  if (m) return Number(m[1]);
  return 1;
}

function scoreStrictTitleSimilarity(candidateTitles, targetTitles) {
  let best = 0;
  for (const tRaw of targetTitles) {
    const nt = normalizeTitle(tRaw);
    if (!nt) continue;
    const tSeason = extractSeasonNum(tRaw);
    const tWords = nt.split(' ').filter((w) => w.length >= 2);
    if (tWords.length === 0) continue;
    const tSet = new Set(tWords);

    for (const cRaw of candidateTitles) {
      const nc = normalizeTitle(cRaw);
      if (!nc) continue;
      const cSeason = extractSeasonNum(cRaw);
      if (tSeason !== cSeason) continue;

      if (nt === nc) return 1.0;

      const cWords = nc.split(' ').filter((w) => w.length >= 2);
      if (cWords.length === 0) continue;
      const cSet = new Set(cWords);
      let overlap = 0;
      for (const w of tSet) {
        if (cSet.has(w)) overlap += 1;
      }
      const precision = overlap / cSet.size;
      const recall = overlap / tSet.size;
      if (precision > 0 && recall > 0) {
        const f1 = (2 * precision * recall) / (precision + recall);
        if (f1 > best) best = f1;
      }
    }
  }
  return best;
}

function isFormatCompatible(targetFormat, candidateFormat) {
  const tf = String(targetFormat || '').trim().toUpperCase();
  const cf = String(candidateFormat || '').trim().toUpperCase();
  if (!tf || !cf) return true;

  const targetIsMovie = tf === 'MOVIE';
  const candIsMovie = cf === 'MOVIE' || cf.includes('FILM');
  if (targetIsMovie !== candIsMovie) return false;

  const targetIsOvaSpecial = tf === 'OVA' || tf === 'SPECIAL';
  const candIsOvaSpecial = cf === 'OVA' || cf === 'SPECIAL' || cf === 'TV SPECIAL';
  if (targetIsOvaSpecial !== candIsOvaSpecial) return false;

  return true;
}

function isLibriaBlocked(release) {
  if (!release || typeof release !== 'object') return false;
  if (release.is_blocked_by_geo === true || release.is_blocked_by_copyrights === true) {
    return true;
  }
  if (release.blocked && typeof release.blocked === 'object') {
    const b = release.blocked;
    if (
      b.blocked === true ||
      b.bakanim === true ||
      b.is_blocked_by_geo === true ||
      b.is_blocked_by_copyrights === true
    ) {
      return true;
    }
  }
  return false;
}

async function fetchJsonSafe(url, timeoutMs = 4500, headers = {}) {
  try {
    const res = await fetch(url, {
      signal: createTimeoutSignal(timeoutMs),
      headers: {
        'User-Agent': 'ArigatoPlayBackend/2.0',
        Accept: 'application/json',
        ...headers,
      },
    });
    if (!res.ok) return null;
    return await res.json();
  } catch (_) {
    return null;
  }
}

/**
 * Returns TMDB ({ type, id, season }) and TVDB (thetvdb_id) mapping for ANY anime
 * via anime_mapping.json + Fribb/Kometa id_bridge.js (preserving season: 0 for OVA/Specials!).
 */
async function getConfirmedTmdbMapping(anilistId) {
  if (!isValidAnilistId(anilistId)) return null;
  const cleanId = String(anilistId).trim();
  const store = ensureLoaded();
  const manual = store[cleanId];
  const bridge = await getBridgeByAnilistId(cleanId);

  const parseSeason = (val) => {
    if (val === null || val === undefined || val === '') return null;
    const n = Number(val);
    return Number.isInteger(n) && n >= 0 ? n : null;
  };

  if (manual?.tmdb && Number(manual.tmdb.id) > 0) {
    const mType = manual.tmdb.type === 'movie' ? 'movie' : 'tv';
    const manualSeason = parseSeason(manual.tmdb.season);
    const bridgeSeason = parseSeason(bridge?.tmdb?.season);
    const resolvedSeason =
      mType === 'movie' ? 1 : manualSeason !== null ? manualSeason : bridgeSeason;
    return {
      anilistId: cleanId,
      tmdb: {
        type: mType,
        id: Number(manual.tmdb.id),
        season: resolvedSeason,
      },
      mal: Number(manual.mal || bridge?.malId || 0) || null,
      tvdbId: Number(manual.tvdb || bridge?.tvdbId || 0) || null,
      format: manual?.meta?.format || bridge?.type || null,
    };
  }

  if (bridge?.tmdb && Number(bridge.tmdb.id) > 0) {
    const bType = bridge.tmdb.type === 'movie' ? 'movie' : 'tv';
    return {
      anilistId: cleanId,
      tmdb: {
        type: bType,
        id: Number(bridge.tmdb.id),
        season: bType === 'movie' ? 1 : parseSeason(bridge.tmdb.season),
      },
      mal: bridge.malId || null,
      tvdbId: bridge.tvdbId || null,
      format: bridge.type || null,
    };
  }

  if (bridge?.tvdbId || bridge?.malId) {
    return {
      anilistId: cleanId,
      tmdb: null,
      mal: bridge.malId || null,
      tvdbId: bridge.tvdbId || null,
      format: bridge.type || null,
    };
  }

  return null;
}

/**
 * Auto-saves resolved { tmdb: { type, id, season }, tvdb, mal, status: "auto" }
 * into anime_mapping.json without ever overwriting an existing "verified" status or sources.
 */
async function saveAutoArtworkMapping({ anilistId, tmdb, tvdbId = null, malId = null }) {
  if (!isValidAnilistId(anilistId) || !tmdb || !Number(tmdb.id)) return;
  const cleanId = String(anilistId).trim();
  const store = ensureLoaded();
  const existing = store[cleanId];

  const normalizedTmdb = {
    type: tmdb.type === 'movie' ? 'movie' : 'tv',
    id: Number(tmdb.id),
    season:
      tmdb.type === 'movie'
        ? 1
        : Number.isInteger(Number(tmdb.season)) && Number(tmdb.season) >= 0
          ? Number(tmdb.season)
          : 1,
  };

  if (existing && typeof existing === 'object') {
    let changed = false;
    if (!existing.tmdb || !existing.tmdb.id) {
      existing.tmdb = normalizedTmdb;
      changed = true;
    } else if (
      existing.status !== 'verified' &&
      existing.tmdb.season !== normalizedTmdb.season
    ) {
      existing.tmdb.season = normalizedTmdb.season;
      changed = true;
    }
    if (!existing.tvdb && tvdbId) {
      existing.tvdb = Number(tvdbId);
      changed = true;
    }
    if (!existing.mal && malId) {
      existing.mal = Number(malId);
      changed = true;
    }
    if (changed) {
      store[cleanId] = existing;
      await saveMappingStoreAsync();
    }
    return;
  }

  store[cleanId] = {
    tmdb: normalizedTmdb,
    tvdb: tvdbId ? Number(tvdbId) : null,
    mal: malId ? Number(malId) : null,
    sources: {},
    status: 'auto',
  };
  await saveMappingStoreAsync();
}

/**
 * AniLibria discovery:
 * - Searches sequentially using englishTitle, romajiTitle, cleaned title, and Shikimori Russian title.
 * - Allows +/- 1 year tolerance.
 * - NEVER rejects a release due to episode count mismatch (ongoing / partially dubbed releases supported).
 */
async function discoverAniLibriaRelease({
  malId,
  englishTitle = '',
  romajiTitle = '',
  title = '',
  year = null,
  format = null,
}) {
  const orderedQueries = [];
  const seen = new Set();
  const pushQ = (q) => {
    const s = String(q || '').replace(/\s+/g, ' ').trim();
    if (!s || s.length < 2) return;
    const k = s.toLowerCase();
    if (!seen.has(k)) {
      seen.add(k);
      orderedQueries.push(s);
    }
  };

  pushQ(englishTitle);
  pushQ(romajiTitle);
  pushQ(title);
  pushQ(cleanAnimeTitleForSearch(englishTitle));
  pushQ(cleanAnimeTitleForSearch(romajiTitle));
  pushQ(cleanAnimeTitleForSearch(title));

  if (malId && Number(malId) > 0) {
    const shiki = await fetchJsonSafe(`https://shikimori.one/api/animes/${Number(malId)}`, 3500);
    if (shiki?.russian) {
      pushQ(shiki.russian);
      pushQ(cleanAnimeTitleForSearch(shiki.russian));
    }
    if (shiki?.name) pushQ(shiki.name);
  }

  const allCandidates = [];
  const seenIds = new Set();

  // Sequential check in order: englishTitle -> romajiTitle -> cleaned title -> Russian title
  for (const q of orderedQueries.slice(0, 5)) {
    const data = await fetchJsonSafe(
      `https://anilibria.top/api/v1/app/search/releases?query=${encodeURIComponent(q)}`,
      4500,
    );
    const list = Array.isArray(data) ? data : Array.isArray(data?.value) ? data.value : [];
    for (const item of list) {
      if (!item || !item.id || seenIds.has(item.id) || isLibriaBlocked(item)) continue;
      seenIds.add(item.id);
      allCandidates.push(item);
    }

    // Immediate match if exact MAL ID + compatible format/year is already found
    if (malId && Number(malId) > 0) {
      const exactMal = allCandidates.find((item) => {
        const candMal = Number(item?.mal?.id || item?.shikimori?.id || 0);
        if (candMal !== Number(malId)) return false;
        if (!isFormatCompatible(format, item?.type?.value || '')) return false;
        if (year && item.year && Math.abs(Number(year) - Number(item.year)) > 1) return false;
        return true;
      });
      if (exactMal) {
        return {
          releaseId: Number(exactMal.id),
          alias: exactMal.alias ? String(exactMal.alias) : null,
          episodeOffset: 0,
          year: exactMal.year ? Number(exactMal.year) : null,
          matchedBy: 'mal_id',
        };
      }
    }
  }

  if (allCandidates.length === 0) return null;

  // Score by title similarity + format + (+/- 1 year) — NO episode count rejection!
  let best = null;
  let bestScore = 0;
  for (const item of allCandidates) {
    const candMal = Number(item?.mal?.id || item?.shikimori?.id || 0);
    if (malId && candMal > 0 && candMal !== Number(malId)) {
      continue;
    }
    if (!isFormatCompatible(format, item?.type?.value || '')) continue;

    if (year && item.year && Math.abs(Number(year) - Number(item.year)) > 1) {
      continue;
    }

    const candTitles = [
      item?.name?.english,
      item?.name?.alternative,
      item?.name?.main,
      cleanAnimeTitleForSearch(item?.name?.english || ''),
      cleanAnimeTitleForSearch(item?.name?.main || ''),
    ].filter(Boolean);
    const sim = scoreStrictTitleSimilarity(candTitles, orderedQueries);
    if (sim < 0.78) continue;

    let totalScore = sim;
    if (year && item.year && Number(year) === Number(item.year)) totalScore += 0.12;
    if (totalScore > bestScore) {
      bestScore = totalScore;
      best = item;
    }
  }

  if (!best) return null;
  return {
    releaseId: Number(best.id),
    alias: best.alias ? String(best.alias) : null,
    episodeOffset: 0,
    year: best.year ? Number(best.year) : null,
    matchedBy: 'title_year',
  };
}

/**
 * Resolves (or enriches) the mapping record for an integer anilistId across:
 * - AniLibria
 * - AnimeVost
 * - AllAnime (sub & dub)
 * Never caches "none" permanently.
 */
async function resolvePlaybackMapping({
  anilistId,
  englishTitle = '',
  romajiTitle = '',
  title = '',
  titles = [],
  year = null,
  format = null,
  forceRefresh = false,
}) {
  if (!isValidAnilistId(anilistId)) {
    return { status: 'none', sources: {} };
  }

  const cleanId = String(anilistId).trim();
  const store = ensureLoaded();
  const existing = store[cleanId];

  const effEnglish = String(englishTitle || titles[0] || '').trim();
  const effRomaji = String(romajiTitle || titles[2] || '').trim();
  const effTitle = String(title || titles[1] || effEnglish || effRomaji).trim();
  const parsedYear = Number(year || 0) > 1900 ? Number(year) : null;

  // If existing verified/auto mapping already has animevost, dreamcast & allanime slots checked, return fast
  if (
    existing &&
    !forceRefresh &&
    (existing.status === 'verified' || existing.status === 'auto') &&
    existing.sources?.animevost !== undefined &&
    existing.sources?.dreamcast !== undefined &&
    existing.sources?.allanime !== undefined
  ) {
    return existing;
  }

  if (!existing && !forceRefresh) {
    const negExpiresAt = negativeLookupRam.get(cleanId);
    if (negExpiresAt && Date.now() < negExpiresAt) {
      return { status: 'none', sources: {} };
    }
  }

  if (inFlightResolutions.has(cleanId)) {
    return inFlightResolutions.get(cleanId);
  }

  const work = (async () => {
    const bridge = await getBridgeByAnilistId(cleanId);
    const malId = existing?.mal || bridge?.malId || null;
    const tmdbObj = existing?.tmdb || bridge?.tmdb || null;
    const effectiveFormat = format || existing?.meta?.format || bridge?.type || null;

    const needLibria = !existing || existing.sources?.anilibria === undefined;
    const needVost = !existing || existing.sources?.animevost === undefined;
    const needDreamCast = !existing || existing.sources?.dreamcast === undefined;
    const needAllAnime = !existing || existing.sources?.allanime === undefined;

    const [libriaHit, vostHit, dreamCastHit, allAnimeHit] = await Promise.all([
      needLibria
        ? discoverAniLibriaRelease({
            malId,
            englishTitle: effEnglish,
            romajiTitle: effRomaji,
            title: effTitle,
            year: parsedYear,
            format: effectiveFormat,
          })
        : Promise.resolve(null),
      needVost
        ? searchAnimeVostRelease({
            englishTitle: effEnglish,
            romajiTitle: effRomaji,
            title: effTitle,
            malId,
            year: parsedYear,
            format: effectiveFormat,
          })
        : Promise.resolve(null),
      needDreamCast
        ? searchDreamCastRelease({
            englishTitle: effEnglish,
            romajiTitle: effRomaji,
            title: effTitle,
            malId,
            year: parsedYear,
            format: effectiveFormat,
          })
        : Promise.resolve(null),
      needAllAnime
        ? findAllAnimeShow({
            anilistId: cleanId,
            malId,
            englishTitle: effEnglish,
            romajiTitle: effRomaji,
            title: effTitle,
            year: parsedYear,
            format: effectiveFormat,
          })
        : Promise.resolve(null),
    ]);

    if (existing && (existing.status === 'verified' || existing.status === 'auto')) {
      existing.sources = {
        anilibria: existing.sources?.anilibria || {
          releaseId: libriaHit?.releaseId ?? null,
          alias: libriaHit?.alias ?? null,
          episodeOffset: 0,
        },
        animevost:
          existing.sources?.animevost !== undefined
            ? existing.sources.animevost
            : { id: vostHit?.id ?? null, episodeOffset: 0 },
        dreamcast:
          existing.sources?.dreamcast !== undefined
            ? existing.sources.dreamcast
            : {
                id: dreamCastHit?.id ?? null,
                url: dreamCastHit?.url ?? null,
                episodeOffset: 0,
              },
        allanime:
          existing.sources?.allanime !== undefined
            ? existing.sources.allanime
            : { showId: allAnimeHit?.showId ?? null, episodeOffset: 0 },
        external: existing.sources?.external || {
          subId: null,
          dubId: null,
          episodeOffset: 0,
        },
      };
      store[cleanId] = existing;
      await saveMappingStoreAsync();
      return existing;
    }

    const hasAnySource = Boolean(
      libriaHit?.releaseId ||
        libriaHit?.alias ||
        vostHit?.id ||
        dreamCastHit?.id ||
        allAnimeHit?.showId,
    );

    if (!hasAnySource) {
      // Short RAM-only negative cache (2 min) — NEVER write "none" into anime_mapping.json!
      negativeLookupRam.set(cleanId, Date.now() + NEGATIVE_TTL_MS);
      return {
        tmdb: tmdbObj,
        mal: malId,
        sources: {
          anilibria: { releaseId: null, alias: null, episodeOffset: 0 },
          animevost: { id: null, episodeOffset: 0 },
          dreamcast: { id: null, url: null, episodeOffset: 0 },
          allanime: { showId: null, episodeOffset: 0 },
          external: { subId: null, dubId: null, episodeOffset: 0 },
        },
        status: 'none',
      };
    }

    const record = {
      tmdb: tmdbObj,
      mal: malId,
      sources: {
        anilibria: {
          releaseId: libriaHit?.releaseId ?? null,
          alias: libriaHit?.alias ?? null,
          episodeOffset: 0,
        },
        animevost: {
          id: vostHit?.id ?? null,
          episodeOffset: 0,
        },
        dreamcast: {
          id: dreamCastHit?.id ?? null,
          url: dreamCastHit?.url ?? null,
          episodeOffset: 0,
        },
        allanime: {
          showId: allAnimeHit?.showId ?? null,
          episodeOffset: 0,
        },
        external: {
          subId: null,
          dubId: null,
          episodeOffset: 0,
        },
      },
      meta: {
        year:
          libriaHit?.year ||
          vostHit?.year ||
          dreamCastHit?.year ||
          allAnimeHit?.year ||
          parsedYear ||
          null,
        format: effectiveFormat || null,
      },
      status: 'auto',
    };

    store[cleanId] = record;
    negativeLookupRam.delete(cleanId);
    await saveMappingStoreAsync();
    return record;
  })();

  inFlightResolutions.set(cleanId, work);
  try {
    return await work;
  } finally {
    inFlightResolutions.delete(cleanId);
  }
}

/**
 * Playback check:
 * - verified -> allowed directly
 * - auto -> allowed if year is within +/- 1 (NEVER rejected for episode count differences!)
 * - none -> unavailable
 */
function evaluateStrictPlayback(mapping, { year = null } = {}) {
  if (!mapping || typeof mapping !== 'object') {
    return {
      allowed: false,
      status: 'none',
      error: 'Бұл аниме әзірге қолжетімсіз',
    };
  }

  const status = String(mapping.status || 'none').toLowerCase();
  if (status === 'none') {
    return {
      allowed: false,
      status: 'none',
      error: 'Бұл аниме әзірге қолжетімсіз',
    };
  }

  const lib = mapping.sources?.anilibria || {};
  const vost = mapping.sources?.animevost || {};
  const dc = mapping.sources?.dreamcast || {};
  const all = mapping.sources?.allanime || {};
  const ext = mapping.sources?.external || {};
  const hasMappedSource = Boolean(
    lib.releaseId ||
      lib.alias ||
      vost.id ||
      dc.id ||
      dc.url ||
      all.showId ||
      ext.subId ||
      ext.dubId,
  );

  if (!hasMappedSource) {
    return {
      allowed: false,
      status: 'none',
      error: 'Бұл аниме әзірге қолжетімсіз',
    };
  }

  if (status === 'verified') {
    return { allowed: true, status: 'verified', error: null };
  }

  if (status === 'auto') {
    const reqYear = Number(year || 0);
    const metaYear = Number(mapping.meta?.year || 0);
    if (reqYear > 1900 && metaYear > 1900 && Math.abs(reqYear - metaYear) > 1) {
      return {
        allowed: false,
        status: 'none',
        error: 'Бұл аниме әзірге қолжетімсіз',
      };
    }
    return { allowed: true, status: 'auto', error: null };
  }

  return {
    allowed: false,
    status: 'none',
    error: 'Бұл аниме әзірге қолжетімсіз',
  };
}

function getMappingSnapshot(anilistId) {
  if (!isValidAnilistId(anilistId)) return null;
  const store = ensureLoaded();
  return store[String(anilistId).trim()] || null;
}

module.exports = {
  isValidAnilistId,
  getConfirmedTmdbMapping,
  saveAutoArtworkMapping,
  resolvePlaybackMapping,
  evaluateStrictPlayback,
  getMappingSnapshot,
};
