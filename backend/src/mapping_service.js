'use strict';

const fs = require('fs');
const path = require('path');

const { searchAnimeVostRelease } = require('./animevost');
const { findAllAnimeShow } = require('./allanime');
const {
  resolveRussianTitle,
  stripSeasonSuffix,
  extractSeasonNumber,
} = require('./sources/helpers');
const {
  isFormatCompatible: isLibriaFormatCompatible,
  scoreAniLibriaCandidate,
} = require('./sources/anilibria');
const { fetchShowMeta } = require('./artwork');
const {
  fetchAniListMediaById,
  resolveTmdbIdForAniListItem,
} = require('./anilist_meta_service');

const MAPPING_FILE_PATH = path.join(__dirname, '..', 'data', 'anime_mapping.json');
const ANILIBRIA_MATCH_SCHEMA_VERSION = 2;
const PLAYBACK_CACHE_TTL_MS = 30 * 60 * 1000; // 30 minutes RAM cache
const NEGATIVE_TTL_MS = 15 * 60 * 1000; // Max 15 minutes in RAM (never persisted to disk as "none")

const ANILIBRIA_V1_BASES = [
  'https://aniliberty.top/api/v1',
  'https://anilibria.top/api/v1',
];
const ANILIBRIA_V3_BASE = 'https://api.anilibria.tv/v3';

const playbackRamCache = new Map();
const inFlightResolutions = new Map();
const negativeLookupRam = new Map();

let diskMappingStore = null;
let diskWriteQueue = Promise.resolve();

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

function loadDiskMappings() {
  if (diskMappingStore) return diskMappingStore;
  const cleaned = {};
  let hadStale = false;
  try {
    if (fs.existsSync(MAPPING_FILE_PATH)) {
      const raw = fs.readFileSync(MAPPING_FILE_PATH, 'utf8');
      const parsed = JSON.parse(raw);
      if (parsed && typeof parsed === 'object' && !Array.isArray(parsed)) {
        const fileSchemaVersion = Number(parsed._schemaVersion || parsed.anilibriaMatchVersion || 0);
        if (fileSchemaVersion < ANILIBRIA_MATCH_SCHEMA_VERSION) {
          hadStale = true;
        }
        for (const [key, entry] of Object.entries(parsed)) {
          if (key === '_schemaVersion' || key === 'anilibriaMatchVersion') continue;
          if (!isValidAnilistId(key) || !entry || typeof entry !== 'object') {
            hadStale = true;
            continue;
          }
          if (entry.status === 'none') {
            hadStale = true;
            continue;
          }
          const src = entry.sources && typeof entry.sources === 'object' ? { ...entry.sources } : {};
          const lib = src.anilibria;
          if (lib && typeof lib === 'object') {
            const hasLibData = Boolean(
              lib.releaseId ||
                (Array.isArray(lib.releaseIds) && lib.releaseIds.length > 0) ||
                lib.alias,
            );
            const libVer = Number(lib.anilibriaMatchVersion || 0);
            if (
              hasLibData &&
              entry.status !== 'verified' &&
              libVer < ANILIBRIA_MATCH_SCHEMA_VERSION
            ) {
              // Invalidate stale / unverified AniLibria guesses from older matcher versions
              src.anilibria = {
                releaseId: null,
                releaseIds: [],
                alias: null,
                episodeOffset: 0,
                anilibriaMatchVersion: ANILIBRIA_MATCH_SCHEMA_VERSION,
              };
              hadStale = true;
            }
          }
          const hasValidSource = Boolean(
            src.anilibria?.releaseId ||
              (Array.isArray(src.anilibria?.releaseIds) &&
                src.anilibria.releaseIds.length > 0) ||
              src.anilibria?.alias ||
              src.animevost?.id ||
              src.allanime?.showId,
          );
          if (!hasValidSource) {
            hadStale = true;
            continue;
          }
          cleaned[key] = { ...entry, sources: src };
        }
      }
    }
  } catch (_) {}

  diskMappingStore = cleaned;
  if (hadStale) {
    schedulePersistDiskMappings();
  }
  return diskMappingStore;
}

function schedulePersistDiskMappings() {
  const payload = {
    _schemaVersion: ANILIBRIA_MATCH_SCHEMA_VERSION,
    ...(diskMappingStore || {}),
  };
  const snapshot = JSON.stringify(payload, null, 2);
  diskWriteQueue = diskWriteQueue
    .then(async () => {
      await fs.promises.mkdir(path.dirname(MAPPING_FILE_PATH), { recursive: true });
      const tmp = `${MAPPING_FILE_PATH}.tmp`;
      await fs.promises.writeFile(tmp, `${snapshot}\n`, 'utf8');
      await fs.promises.rename(tmp, MAPPING_FILE_PATH);
    })
    .catch(() => {});
  return diskWriteQueue;
}

function saveMappingRecordToDisk(cleanId, record) {
  if (!isValidAnilistId(cleanId) || !record || record.status === 'none') return;
  const store = loadDiskMappings();
  store[cleanId] = {
    ...record,
    updatedAt: new Date().toISOString(),
  };
  schedulePersistDiskMappings();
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
    .replace(/[:\-–—]+/g, ' ')
    .replace(/\b(?:tv|тв)\b/gi, ' ')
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
 * AniLibria discovery via https://aniliberty.top/api/v1 (primary) +
 * https://anilibria.top/api/v1 & https://api.anilibria.tv/v3 (fallbacks).
 * Searches englishTitle, romajiTitle, russianTitle, and cleaned titles with +/-1 year tolerance.
 * Never rejects valid releases due to partial episode counts.
 */
async function discoverAniLibriaRelease({
  englishTitle = '',
  romajiTitle = '',
  russianTitle = '',
  title = '',
  synonyms = [],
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
  pushQ(russianTitle);
  pushQ(title);
  pushQ(cleanAnimeTitleForSearch(englishTitle));
  pushQ(cleanAnimeTitleForSearch(romajiTitle));
  pushQ(cleanAnimeTitleForSearch(russianTitle));
  for (const syn of Array.isArray(synonyms) ? synonyms.slice(0, 2) : []) {
    pushQ(syn);
  }

  const allCandidates = [];
  const seenIds = new Set();

  // 1. Primary: AniLiberty v1 (with fallback to anilibria.top v1)
  for (const base of ANILIBRIA_V1_BASES) {
    let baseResponded = false;
    for (const q of orderedQueries.slice(0, 5)) {
      const data = await fetchJsonSafe(
        `${base}/app/search/releases?query=${encodeURIComponent(q)}`,
        4500,
      );
      if (data !== null) baseResponded = true;
      const list = Array.isArray(data)
        ? data
        : Array.isArray(data?.data)
          ? data.data
          : Array.isArray(data?.value)
            ? data.value
            : [];
      for (const item of list) {
        if (!item || !item.id || seenIds.has(item.id) || isLibriaBlocked(item)) continue;
        seenIds.add(item.id);
        allCandidates.push({
          id: Number(item.id),
          alias: item.alias ? String(item.alias) : null,
          year: item.year ? Number(item.year) : null,
          type: item?.type?.value || '',
          titles: [
            item?.name?.english,
            item?.name?.alternative,
            item?.name?.main,
            cleanAnimeTitleForSearch(item?.name?.english || ''),
            cleanAnimeTitleForSearch(item?.name?.main || ''),
          ].filter(Boolean),
        });
      }
    }
    if (baseResponded && allCandidates.length > 0) break;
  }

  // 2. Fallback: legacy api.anilibria.tv/v3/title/search
  if (allCandidates.length === 0) {
    for (const q of orderedQueries.slice(0, 3)) {
      const v3 = await fetchJsonSafe(
        `${ANILIBRIA_V3_BASE}/title/search?search=${encodeURIComponent(q)}&limit=10`,
        4500,
      );
      const list = Array.isArray(v3?.list) ? v3.list : [];
      for (const item of list) {
        if (!item || !item.id || seenIds.has(item.id) || isLibriaBlocked(item)) continue;
        seenIds.add(item.id);
        allCandidates.push({
          id: Number(item.id),
          alias: item.code ? String(item.code) : null,
          year: Number(item?.season?.year || 0) || null,
          type: item?.type?.string || item?.type?.full_string || '',
          titles: [
            item?.names?.en,
            item?.names?.ru,
            item?.names?.alternative,
            cleanAnimeTitleForSearch(item?.names?.en || ''),
            cleanAnimeTitleForSearch(item?.names?.ru || ''),
          ].filter(Boolean),
        });
      }
      if (allCandidates.length > 0) break;
    }
  }

  if (allCandidates.length === 0) return null;

  const parsedYear = Number(year || 0) > 1900 ? Number(year) : null;
  const targetSeason = extractSeasonNumber(englishTitle || romajiTitle || russianTitle || title);
  const baseTargetTitles = Array.from(
    new Set(
      [
        stripSeasonSuffix(englishTitle),
        stripSeasonSuffix(romajiTitle),
        stripSeasonSuffix(russianTitle),
        stripSeasonSuffix(title),
        englishTitle,
        romajiTitle,
        russianTitle,
      ]
        .map((t) => String(t || '').trim())
        .filter((t) => t.length >= 2),
    ),
  );
  const matchedArcs = [];
  let best = null;
  let bestScore = 0;

  for (const item of allCandidates) {
    if (!isLibriaFormatCompatible(format, item.type, item.titles, orderedQueries)) continue;

    const totalScore = scoreAniLibriaCandidate({
      candidateTitles: item.titles,
      targetTitles: orderedQueries,
      baseTargetTitles,
      candidateYear: item.year || 0,
      targetYear: parsedYear,
      targetSeason,
    });
    if (totalScore < 0.85) continue;

    const joinedTitles = item.titles.join(' ').toLowerCase();
    const rangeMatch = joinedTitles.match(/[\[(]\s*(\d+)\s*[-–—]\s*\d+\s*[\])]/);
    const rangeStart = rangeMatch ? Number(rangeMatch[1]) : 0;

    matchedArcs.push({
      ...item,
      rangeStart,
      score: totalScore,
    });

    if (totalScore > bestScore) {
      bestScore = totalScore;
      best = item;
    }
  }

  if (!best) return null;

  matchedArcs.sort((a, b) => {
    if (a.rangeStart !== b.rangeStart && (a.rangeStart > 0 || b.rangeStart > 0)) {
      if (a.rangeStart > 0 && b.rangeStart > 0) return a.rangeStart - b.rangeStart;
      return a.rangeStart > 0 ? -1 : 1;
    }
    if (a.year && b.year && a.year !== b.year) return a.year - b.year;
    return a.id - b.id;
  });

  const releaseIds = Array.from(new Set(matchedArcs.map((m) => Number(m.id)).filter((n) => n > 0)));
  const primary = matchedArcs[0] || best;

  return {
    releaseId: Number(primary.id),
    releaseIds,
    alias: primary.alias ? String(primary.alias) : null,
    episodeOffset: 0,
    year: primary.year ? Number(primary.year) : null,
    anilibriaMatchVersion: ANILIBRIA_MATCH_SCHEMA_VERSION,
  };
}

/**
 * Resolves voiceover mappings (AniLibria, AnimeVost, AllAnime) for an AniList ID,
 * persisting valid mappings in backend/data/anime_mapping.json.
 */
async function resolvePlaybackMapping({
  anilistId,
  seasonNumber = 1,
  englishTitle = '',
  romajiTitle = '',
  russianTitle = '',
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
  const sNum = Math.max(1, Number(seasonNumber) || 1);
  const cacheKey = `${cleanId}:s${sNum}`;

  if (!forceRefresh) {
    const cached = playbackRamCache.get(cacheKey);
    if (cached && Date.now() < cached.expiresAt) {
      return cached.record;
    }
    if (sNum === 1) {
      const diskStore = loadDiskMappings();
      const diskHit = diskStore[cleanId];
      if (diskHit && diskHit.status !== 'none') {
        const hasAllPrimary = Boolean(
          (diskHit.sources?.anilibria?.releaseId || diskHit.sources?.anilibria?.alias) ||
            diskHit.sources?.animevost?.id ||
            diskHit.sources?.allanime?.showId,
        );
        if (hasAllPrimary) {
          playbackRamCache.set(cacheKey, {
            record: diskHit,
            expiresAt: Date.now() + PLAYBACK_CACHE_TTL_MS,
          });
          return diskHit;
        }
      }
    }
    const negExpiresAt = negativeLookupRam.get(cacheKey);
    if (negExpiresAt && Date.now() < negExpiresAt) {
      return { status: 'none', sources: {} };
    }
  }

  if (inFlightResolutions.has(cacheKey)) {
    return inFlightResolutions.get(cacheKey);
  }

  const work = (async () => {
    // 1. Resolve canonical AniList metadata first (primary key is anilistId)
    const anilistMeta = await fetchAniListMediaById(Number(cleanId)).catch(() => null);

    // 2. Optionally fetch Russian title from TMDB (non-blocking if unavailable)
    let tmdbTitleRu = '';
    let resolvedTmdb = null;
    if (!russianTitle && anilistMeta) {
      try {
        resolvedTmdb = await resolveTmdbIdForAniListItem(anilistMeta);
        if (resolvedTmdb?.tmdbId) {
          const tmdbMeta = await fetchShowMeta({
            tmdbId: resolvedTmdb.tmdbId,
            mediaType: resolvedTmdb.mediaType || (anilistMeta.format === 'MOVIE' ? 'movie' : 'tv'),
            skipFanart: true,
          });
          tmdbTitleRu = String(tmdbMeta?.titleRu || '').trim();
        }
      } catch (_) {}
    }

    const baseEn = String(
      englishTitle ||
        anilistMeta?.titleEnglish ||
        titles[0] ||
        title ||
        anilistMeta?.titleRomaji ||
        '',
    ).trim();
    const baseRom = String(
      romajiTitle ||
        anilistMeta?.titleRomaji ||
        titles[2] ||
        baseEn,
    ).trim();
    const synonyms = Array.isArray(anilistMeta?.synonyms) ? anilistMeta.synonyms : [];
    const malId = Number(anilistMeta?.idMal || 0) || null;
    const shikimoriRu = !russianTitle && !tmdbTitleRu && malId
      ? await resolveRussianTitle({ malId, synonyms }).catch(() => '')
      : '';
    const baseRu = String(russianTitle || shikimoriRu || tmdbTitleRu || '').trim();

    const seasonSuffixEn = sNum > 1 && baseEn ? `${baseEn} Season ${sNum}` : baseEn;
    const seasonSuffixRu = sNum > 1 && baseRu ? `${baseRu} ${sNum} сезон` : baseRu;
    const effYear =
      Number(year || 0) ||
      Number(anilistMeta?.seasonYearNum || anilistMeta?.seasonYear || 0) ||
      null;
    const effFormat = String(format || anilistMeta?.format || 'TV').trim().toUpperCase();

    const [libriaHit, vostHit, allAnimeHit] = await Promise.all([
      discoverAniLibriaRelease({
        englishTitle: seasonSuffixEn,
        romajiTitle: baseRom,
        russianTitle: seasonSuffixRu,
        title: baseEn,
        synonyms,
        year: effYear,
        format: effFormat,
      }),
      searchAnimeVostRelease({
        englishTitle: seasonSuffixEn,
        romajiTitle: baseRom,
        russianTitle: seasonSuffixRu,
        title: baseEn,
        year: effYear,
        format: effFormat,
      }),
      findAllAnimeShow({
        anilistId: cleanId,
        malId,
        englishTitle: seasonSuffixEn,
        romajiTitle: baseRom,
        title: baseEn,
        year: effYear,
        format: effFormat,
      }),
    ]);

    const hasAnySource = Boolean(
      libriaHit?.releaseId ||
        libriaHit?.alias ||
        vostHit?.id ||
        allAnimeHit?.showId,
    );

    if (!hasAnySource) {
      negativeLookupRam.set(cacheKey, Date.now() + NEGATIVE_TTL_MS);
      return { status: 'none', sources: {} };
    }

    const record = {
      anilistId: Number(cleanId),
      mal: malId,
      tmdb: resolvedTmdb?.tmdbId
        ? {
            type: resolvedTmdb.mediaType || (effFormat === 'MOVIE' ? 'movie' : 'tv'),
            id: Number(resolvedTmdb.tmdbId),
            season: sNum,
          }
        : null,
      sources: {
        anilibria: {
          releaseId: libriaHit?.releaseId ?? null,
          releaseIds: Array.isArray(libriaHit?.releaseIds)
            ? libriaHit.releaseIds
            : libriaHit?.releaseId
              ? [Number(libriaHit.releaseId)]
              : [],
          alias: libriaHit?.alias ?? null,
          episodeOffset: 0,
          anilibriaMatchVersion: ANILIBRIA_MATCH_SCHEMA_VERSION,
        },
        animevost: {
          id: vostHit?.id ?? null,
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
        englishTitle: baseEn,
        romajiTitle: baseRom,
        russianTitle: baseRu || null,
        year: effYear,
        format: effFormat,
      },
      status: 'auto',
    };

    playbackRamCache.set(cacheKey, {
      record,
      expiresAt: Date.now() + PLAYBACK_CACHE_TTL_MS,
    });
    if (sNum === 1) {
      saveMappingRecordToDisk(cleanId, record);
    }
    return record;
  })();

  inFlightResolutions.set(cacheKey, work);
  try {
    return await work;
  } finally {
    inFlightResolutions.delete(cacheKey);
  }
}

function evaluateStrictPlayback(mapping) {
  if (!mapping || typeof mapping !== 'object' || mapping.status === 'none') {
    return {
      allowed: false,
      status: 'none',
      error: 'Бұл аниме әзірге қолжетімсіз',
    };
  }
  const lib = mapping.sources?.anilibria || {};
  const vost = mapping.sources?.animevost || {};
  const all = mapping.sources?.allanime || {};
  const ext = mapping.sources?.external || {};
  const hasAny = Boolean(
    lib.releaseId ||
      (Array.isArray(lib.releaseIds) && lib.releaseIds.length > 0) ||
      lib.alias ||
      vost.id ||
      all.showId ||
      ext.subId ||
      ext.dubId,
  );
  if (!hasAny) {
    return {
      allowed: false,
      status: 'none',
      error: 'Бұл аниме әзірге қолжетімсіз',
    };
  }
  return { allowed: true, status: mapping.status || 'auto', error: null };
}

function getSavedAniLibriaMapping(anilistId) {
  const cleanId = String(anilistId || '').trim();
  if (!isValidAnilistId(cleanId)) return null;
  const store = loadDiskMappings();
  const entry = store[cleanId];
  if (!entry || entry.status === 'none') return null;
  const lib = entry.sources?.anilibria;
  if (!lib || typeof lib !== 'object') return null;
  if (
    entry.status !== 'verified' &&
    Number(lib.anilibriaMatchVersion || 0) < ANILIBRIA_MATCH_SCHEMA_VERSION
  ) {
    return null;
  }
  const releaseIds = Array.isArray(lib.releaseIds)
    ? lib.releaseIds.map((n) => Number(n)).filter((n) => Number.isInteger(n) && n > 0)
    : [];
  const releaseId = Number(lib.releaseId || 0) || releaseIds[0] || null;
  const alias = lib.alias ? String(lib.alias).trim() : null;
  if (!releaseId && releaseIds.length === 0 && !alias) return null;
  return { releaseId, releaseIds, alias };
}

function persistAniLibriaReleaseIds(
  anilistId,
  { releaseIds = [], alias = null, meta = {} } = {},
) {
  const cleanId = String(anilistId || '').trim();
  if (!isValidAnilistId(cleanId)) return;
  const cleanIds = Array.from(
    new Set(
      (Array.isArray(releaseIds) ? releaseIds : [])
        .map((n) => Number(n))
        .filter((n) => Number.isInteger(n) && n > 0),
    ),
  );
  if (cleanIds.length === 0) return;

  const store = loadDiskMappings();
  const existing = store[cleanId] && store[cleanId].status !== 'none'
    ? store[cleanId]
    : null;
  const prevLib = existing?.sources?.anilibria || {};
  const nextRecord = {
    anilistId: Number(cleanId),
    mal: existing?.mal || Number(meta.malId || 0) || null,
    tmdb: existing?.tmdb || null,
    sources: {
      ...(existing?.sources || {}),
      anilibria: {
        ...prevLib,
        releaseId: cleanIds[0],
        releaseIds: cleanIds,
        alias: alias || prevLib.alias || null,
        episodeOffset: Number(prevLib.episodeOffset || 0),
        anilibriaMatchVersion: ANILIBRIA_MATCH_SCHEMA_VERSION,
      },
      animevost: existing?.sources?.animevost || { id: null, episodeOffset: 0 },
      allanime: existing?.sources?.allanime || { showId: null, episodeOffset: 0 },
      external: existing?.sources?.external || {
        subId: null,
        dubId: null,
        episodeOffset: 0,
      },
    },
    meta: {
      ...(existing?.meta || {}),
      englishTitle: meta.english || existing?.meta?.englishTitle || '',
      romajiTitle: meta.romaji || existing?.meta?.romajiTitle || '',
      russianTitle: meta.russian || existing?.meta?.russianTitle || null,
      year: meta.year || existing?.meta?.year || null,
      format: meta.format || existing?.meta?.format || 'TV',
    },
    status: existing?.status || 'auto',
  };
  saveMappingRecordToDisk(cleanId, nextRecord);
  playbackRamCache.set(`${cleanId}:s1`, {
    record: nextRecord,
    expiresAt: Date.now() + PLAYBACK_CACHE_TTL_MS,
  });
}

function clearNoneEntriesFromDisk() {
  diskMappingStore = null;
  playbackRamCache.clear();
  negativeLookupRam.clear();
  loadDiskMappings();
  return schedulePersistDiskMappings();
}

module.exports = {
  MAPPING_FILE_PATH,
  ANILIBRIA_MATCH_SCHEMA_VERSION,
  isValidAnilistId,
  resolvePlaybackMapping,
  evaluateStrictPlayback,
  getSavedAniLibriaMapping,
  persistAniLibriaReleaseIds,
  clearNoneEntriesFromDisk,
};
