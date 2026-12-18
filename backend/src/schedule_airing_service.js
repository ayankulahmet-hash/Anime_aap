'use strict';

const fs = require('fs');
const path = require('path');

const TMDB_BASE = 'https://api.themoviedb.org/3';
const TMDB_IMG_PREFIX = 'https://image.tmdb.org/t/p/';
const TMDB_IMG_W342 = 'https://image.tmdb.org/t/p/w342';
const TMDB_IMG_W500 = 'https://image.tmdb.org/t/p/w500';
const TMDB_IMG_W1280 = 'https://image.tmdb.org/t/p/w1280';
const JIKAN_BASE = 'https://api.jikan.moe/v4';
const ARM_BASE = 'https://arm.haglund.dev/api/v2';
const ANILIST_GRAPHQL_URL = 'https://graphql.anilist.co';

const SCHEDULE_CACHE_PATH = path.join(__dirname, '..', 'data', 'schedule_cache.json');
const SCHEDULE_SCHEMA_VERSION = 2;
const SCHEDULE_TTL_MS = 12 * 60 * 60 * 1000; // 12 hours RAM + disk TTL
const NEXT_AIRING_TTL_MS = 30 * 60 * 1000; // 30 minutes
const ARM_CACHE_TTL_MS = 12 * 60 * 60 * 1000; // 12 hours
const JIKAN_RATE_LIMIT_MS = 350;

const VALID_DAYS = [
  'monday',
  'tuesday',
  'wednesday',
  'thursday',
  'friday',
  'saturday',
  'sunday',
];

const TMDB_GENRE_NAMES = {
  16: 'Animation',
  10759: 'Action',
  10765: 'Fantasy',
  18: 'Drama',
  35: 'Comedy',
  9648: 'Mystery',
  10749: 'Romance',
  28: 'Action',
  12: 'Adventure',
  14: 'Fantasy',
  878: 'Sci-Fi',
};

// RAM caches
const dayScheduleCache = new Map(); // day -> { items, expiresAt }
const dayScheduleInFlight = new Map();
const malToTmdbCache = new Map(); // malId -> { tmdbId, anilistId, expiresAt }
const tmdbToAnilistCache = new Map(); // tmdbId -> { anilistIds, expiresAt }
const nextAiringCache = new Map(); // tmdbId -> { value, expiresAt }
const nextAiringInFlight = new Map();

let lastJikanCallAt = 0;
let jikanQueue = Promise.resolve();

function getTmdbKey() {
  return (process.env.TMDB_API_KEY || '').trim();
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

async function fetchJson(url, { method = 'GET', headers = {}, body = null, timeoutMs = 8000, retries = 1 } = {}) {
  for (let attempt = 0; attempt <= retries; attempt += 1) {
    try {
      const res = await fetch(url, {
        method,
        headers: { Accept: 'application/json', ...headers },
        body,
        signal: createTimeoutSignal(timeoutMs),
      });
      if (res.status === 404) return null;
      if (res.ok) return await res.json();
      if (res.status === 429 && attempt < retries) {
        await new Promise((r) => setTimeout(r, 700 * (attempt + 1)));
        continue;
      }
      if (res.status < 500) return null;
    } catch (_) {
      // retry transient errors
    }
    if (attempt < retries) {
      await new Promise((r) => setTimeout(r, 350 * (attempt + 1)));
    }
  }
  return null;
}

/**
 * Sequential 350ms rate-limited Jikan v4 fetcher.
 */
function fetchJikanRateLimited(url) {
  const run = async () => {
    const now = Date.now();
    const wait = Math.max(0, JIKAN_RATE_LIMIT_MS - (now - lastJikanCallAt));
    if (wait > 0) {
      await new Promise((r) => setTimeout(r, wait));
    }
    lastJikanCallAt = Date.now();
    return fetchJson(url, {
      timeoutMs: 4000,
      retries: 0,
      headers: { 'User-Agent': 'ArigatoPlay/2.0' },
    });
  };
  const task = jikanQueue.then(run, run);
  jikanQueue = task.catch(() => null);
  return task;
}

let anilistWeeklyRawCache = null; // { byDay, expiresAt }

/**
 * 100% IMAGELESS AniList GraphQL 7-day Japanese TV airing schedule fallback
 * used automatically when Jikan API v4 is unreachable/timed out on the host network.
 * Requests ZERO image fields!
 */
async function fetchAnilistImagelessDayEntries(targetDay) {
  if (anilistWeeklyRawCache && Date.now() < anilistWeeklyRawCache.expiresAt) {
    return anilistWeeklyRawCache.byDay[targetDay] || [];
  }

  const nowSec = Math.floor(Date.now() / 1000);
  const weekEndSec = nowSec + 7 * 86400;
  const query = `
    query ($page: Int, $start: Int, $end: Int) {
      Page(page: $page, perPage: 50) {
        pageInfo { hasNextPage }
        airingSchedules(airingAt_greater: $start, airingAt_lesser: $end, sort: TIME) {
          airingAt
          episode
          media {
            id
            idMal
            isAdult
            format
            countryOfOrigin
            status
            averageScore
            episodes
            title {
              english
              romaji
            }
            coverImage {
              extraLarge
              large
              color
            }
            bannerImage
          }
        }
      }
    }
  `;

  const byDay = Object.fromEntries(VALID_DAYS.map((d) => [d, []]));
  const seenPerDay = Object.fromEntries(VALID_DAYS.map((d) => [d, new Set()]));
  const jsDayToName = [
    'sunday',
    'monday',
    'tuesday',
    'wednesday',
    'thursday',
    'friday',
    'saturday',
  ];

  for (let page = 1; page <= 4; page += 1) {
    const resp = await fetchJson(ANILIST_GRAPHQL_URL, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        query,
        variables: { page, start: nowSec, end: weekEndSec },
      }),
      timeoutMs: 8000,
      retries: 1,
    });
    const list = Array.isArray(resp?.data?.Page?.airingSchedules)
      ? resp.data.Page.airingSchedules
      : [];
    for (const row of list) {
      const m = row?.media;
      if (!m || m.isAdult) continue;
      if (String(m.countryOfOrigin || '').toUpperCase() !== 'JP') continue;
      const fmt = String(m.format || '').toUpperCase();
      if (fmt !== 'TV' && fmt !== 'TV_SHORT') continue;
      const airingAt = Number(row.airingAt || 0);
      if (airingAt <= 0) continue;

      // Compute weekday & HH:mm in JST (UTC+9) and Almaty (UTC+5)
      const jstDate = new Date((airingAt + 9 * 3600) * 1000);
      const almatyDate = new Date((airingAt + 5 * 3600) * 1000);
      const dayName = jsDayToName[almatyDate.getUTCDay()];
      const key = m.idMal || m.id;
      if (!dayName || !key || seenPerDay[dayName].has(key)) continue;
      seenPerDay[dayName].add(key);

      const jstHHMM = `${String(jstDate.getUTCHours()).padStart(2, '0')}:${String(
        jstDate.getUTCMinutes(),
      ).padStart(2, '0')}`;
      const almatyHHMM = `${String(almatyDate.getUTCHours()).padStart(2, '0')}:${String(
        almatyDate.getUTCMinutes(),
      ).padStart(2, '0')}`;

      byDay[dayName].push({
        malId: Number(m.idMal || 0),
        anilistId: Number(m.id || 0),
        title: String(m.title?.romaji || m.title?.english || '').trim(),
        titleEnglish: String(m.title?.english || m.title?.romaji || '').trim(),
        posterUrl: String(m.coverImage?.extraLarge || m.coverImage?.large || '')
          .trim()
          .replace(/^http:\/\//i, 'https://'),
        bannerImage: String(m.bannerImage || '')
          .trim()
          .replace(/^http:\/\//i, 'https://'),
        score: Number(m.averageScore || 0) > 0 ? Number((Number(m.averageScore) / 10).toFixed(1)) : 0,
        episodes: Number(m.episodes || 0),
        year: String(almatyDate.getUTCFullYear()),
        broadcastDay: dayName,
        broadcastTimeJst: jstHHMM,
        broadcastTimeAlmatyOverride: almatyHHMM,
        nextAiring: {
          episode: Number(row.episode || 1),
          airingAt,
          timeUntilAiring: Math.max(0, airingAt - nowSec),
        },
      });
    }
    if (!resp?.data?.Page?.pageInfo?.hasNextPage) break;
  }

  for (const d of VALID_DAYS) {
    byDay[d].sort((a, b) => Number(b.score || 0) - Number(a.score || 0));
    byDay[d] = byDay[d].slice(0, 15);
  }

  anilistWeeklyRawCache = {
    byDay,
    expiresAt: Date.now() + SCHEDULE_TTL_MS,
  };
  return byDay[targetDay] || [];
}

function readDiskScheduleCache() {
  try {
    if (!fs.existsSync(SCHEDULE_CACHE_PATH)) return { _schemaVersion: SCHEDULE_SCHEMA_VERSION };
    const parsed = JSON.parse(fs.readFileSync(SCHEDULE_CACHE_PATH, 'utf8'));
    if (
      parsed &&
      typeof parsed === 'object' &&
      Number(parsed._schemaVersion || 0) === SCHEDULE_SCHEMA_VERSION
    ) {
      return parsed;
    }
  } catch (_) {}
  return { _schemaVersion: SCHEDULE_SCHEMA_VERSION };
}

async function writeDiskScheduleDay(day, items) {
  try {
    const existing = readDiskScheduleCache();
    existing._schemaVersion = SCHEDULE_SCHEMA_VERSION;
    existing[day] = {
      items,
      updatedAt: Date.now(),
    };
    await fs.promises.mkdir(path.dirname(SCHEDULE_CACHE_PATH), { recursive: true });
    const tmp = `${SCHEDULE_CACHE_PATH}.tmp`;
    await fs.promises.writeFile(tmp, JSON.stringify(existing, null, 2), 'utf8');
    await fs.promises.rename(tmp, SCHEDULE_CACHE_PATH);
  } catch (_) {}
}

/**
 * Converts JST (UTC+9) HH:mm string to Almaty time (UTC+5, i.e., -4 hours).
 */
function convertJstToAlmatyTime(jstTime) {
  const m = String(jstTime || '').trim().match(/^(\d{1,2}):(\d{2})$/);
  if (!m) return '';
  let hours = Number(m[1]) - 4;
  const mins = m[2];
  if (hours < 0) hours += 24;
  return `${String(hours).padStart(2, '0')}:${mins}`;
}

function isJapaneseTmdbTv(item) {
  if (!item || !item.id) return false;
  const genres = Array.isArray(item.genre_ids)
    ? item.genre_ids
    : Array.isArray(item.genres)
      ? item.genres.map((g) => Number(g?.id))
      : [];
  if (!genres.includes(16)) return false;
  const origLang = String(item.original_language || '').toLowerCase();
  const countries = Array.isArray(item.origin_country)
    ? item.origin_country.map((c) => String(c).toUpperCase())
    : [];
  return origLang === 'ja' || countries.includes('JP');
}

/**
 * Maps MAL/AniList ID -> TMDB ID using ARM API (primary) + TMDB /search/tv (fallback).
 */
async function resolveTmdbIdForMal({ malId, anilistId = null, title, titleEnglish }) {
  const cleanMal = Number(malId || 0);
  const cleanAl = Number(anilistId || 0);
  if (cleanMal > 0) {
    const cached = malToTmdbCache.get(cleanMal);
    if (cached && Date.now() < cached.expiresAt) {
      return cached;
    }

    // 1. Primary: ARM API by MAL ID
    const armData = await fetchJson(
      `${ARM_BASE}/ids?source=myanimelist&id=${encodeURIComponent(cleanMal)}`,
      { timeoutMs: 4500, retries: 1 },
    );
    const armTmdb = Number(armData?.themoviedb || 0);
    const armAnilist = Number(armData?.anilist || cleanAl || 0) || null;
    if (Number.isInteger(armTmdb) && armTmdb > 0) {
      const entry = {
        tmdbId: armTmdb,
        anilistId: armAnilist,
        expiresAt: Date.now() + ARM_CACHE_TTL_MS,
      };
      malToTmdbCache.set(cleanMal, entry);
      return entry;
    }
  }

  if (cleanAl > 0) {
    const armAl = await fetchJson(
      `${ARM_BASE}/ids?source=anilist&id=${encodeURIComponent(cleanAl)}`,
      { timeoutMs: 4500, retries: 1 },
    );
    const armTmdb = Number(armAl?.themoviedb || 0);
    if (Number.isInteger(armTmdb) && armTmdb > 0) {
      const entry = {
        tmdbId: armTmdb,
        anilistId: cleanAl,
        expiresAt: Date.now() + ARM_CACHE_TTL_MS,
      };
      if (cleanMal > 0) malToTmdbCache.set(cleanMal, entry);
      return entry;
    }
  }

  // 2. Fallback: TMDB /search/tv filtered strictly to Japanese anime (genre 16 + ja/JP)
  const tmdbKey = getTmdbKey();
  if (!tmdbKey) return { tmdbId: null, anilistId: null };

  const searchTerms = Array.from(
    new Set(
      [titleEnglish, title]
        .map((s) =>
          String(s || '')
            .replace(/\s*\(TV\)\s*$/i, '')
            .replace(/\s+(?:Season|Part|Cour)\s+\d+.*$/i, '')
            .replace(/\s+\d+(?:st|nd|rd|th)\s+Season.*$/i, '')
            .trim(),
        )
        .filter((s) => s.length >= 2),
    ),
  );

  for (const term of searchTerms) {
    const data = await fetchJson(
      `${TMDB_BASE}/search/tv?api_key=${encodeURIComponent(tmdbKey)}&query=${encodeURIComponent(
        term,
      )}&language=en-US&include_adult=false&page=1`,
      { timeoutMs: 5000, retries: 1 },
    );
    const results = Array.isArray(data?.results) ? data.results : [];
    const animeMatches = results.filter(isJapaneseTmdbTv);
    if (animeMatches.length > 0) {
      // Pick highest vote_count + popularity match
      animeMatches.sort(
        (a, b) =>
          Number(b.vote_count || 0) * 2 +
          Number(b.popularity || 0) * 10 -
          (Number(a.vote_count || 0) * 2 + Number(a.popularity || 0) * 10),
      );
      const tmdbId = Number(animeMatches[0].id);
      const entry = {
        tmdbId,
        anilistId: null,
        expiresAt: Date.now() + ARM_CACHE_TTL_MS,
      };
      if (cleanMal > 0) malToTmdbCache.set(cleanMal, entry);
      return entry;
    }
  }

  if (cleanMal > 0) {
    malToTmdbCache.set(cleanMal, {
      tmdbId: null,
      anilistId: null,
      expiresAt: Date.now() + 60 * 60 * 1000,
    });
  }
  return { tmdbId: null, anilistId: null };
}

/**
 * Fetches strictly TMDB high-res w780 poster & original 4K/HD backdrop for a schedule item.
 * NEVER reads any image URL from Jikan or AniList!
 */
async function enrichScheduleItemFromTmdb(tmdbId) {
  const tmdbKey = getTmdbKey();
  if (!tmdbKey || !Number.isInteger(tmdbId) || tmdbId <= 0) return null;

  const [ruData, enData, imgData] = await Promise.all([
    fetchJson(
      `${TMDB_BASE}/tv/${tmdbId}?api_key=${encodeURIComponent(tmdbKey)}&language=ru-RU`,
      { timeoutMs: 5500, retries: 1 },
    ),
    fetchJson(
      `${TMDB_BASE}/tv/${tmdbId}?api_key=${encodeURIComponent(tmdbKey)}&language=en-US`,
      { timeoutMs: 5500, retries: 1 },
    ),
    fetchJson(
      `${TMDB_BASE}/tv/${tmdbId}/images?api_key=${encodeURIComponent(
        tmdbKey,
      )}&include_image_language=null,en,ja`,
      { timeoutMs: 5500, retries: 1 },
    ),
  ]);

  const ref = ruData || enData;
  if (!ref || !ref.id) return null;

  const posterPath = String(ruData?.poster_path || enData?.poster_path || '').trim();
  if (!posterPath.startsWith('/')) return null;

  // Prefer highest-res textless 4K/FullHD backdrop from /images, fallback primary tv.backdrop_path
  const rawBackdrops = Array.isArray(imgData?.backdrops) ? imgData.backdrops : [];
  const clean4k = rawBackdrops
    .filter(
      (b) =>
        b &&
        typeof b.file_path === 'string' &&
        b.file_path.startsWith('/') &&
        (b.iso_639_1 === null || b.iso_639_1 === '') &&
        Number(b.width || 0) >= 1920,
    )
    .sort((a, b) => {
      const wDiff = Number(b.width || 0) - Number(a.width || 0);
      if (wDiff !== 0) return wDiff;
      return Number(b.vote_count || 0) - Number(a.vote_count || 0);
    });

  const bestBackdropPath =
    (clean4k[0] && clean4k[0].file_path) ||
    String(ruData?.backdrop_path || enData?.backdrop_path || '').trim();

  const posterUrl = `${TMDB_IMG_W500}${posterPath}`;
  const posterThumbUrl = `${TMDB_IMG_W342}${posterPath}`;
  const backdropUrl = bestBackdropPath.startsWith('/')
    ? `${TMDB_IMG_W1280}${bestBackdropPath}`
    : '';

  const titleEn = String(enData?.name || ruData?.name || '').trim();
  const titleRu = String(ruData?.name || titleEn).trim();
  const originalTitle = String(
    enData?.original_name || ruData?.original_name || titleEn,
  ).trim();

  const genres = Array.isArray(enData?.genres)
    ? enData.genres
        .map((g) => TMDB_GENRE_NAMES[Number(g?.id)] || String(g?.name || '').trim())
        .filter((g) => g && g !== 'Animation')
    : [];

  return {
    tmdbId: Number(ref.id),
    titleEn,
    titleRu,
    originalTitle,
    posterUrl,
    posterThumbUrl,
    backdropUrl,
    rating: Number(ref.vote_average || 0) > 0 ? Number(Number(ref.vote_average).toFixed(1)) : 0,
    year: String(ref.first_air_date || '').slice(0, 4),
    overview: String(ruData?.overview || enData?.overview || '').trim(),
    genres: genres.length > 0 ? genres : ['Anime'],
    episodes: Number(ref.number_of_episodes || 12) || 12,
  };
}

/**
 * Fetches a single weekday's ongoing anime schedule from Jikan v4 (IMAGELESS)
 * and binds every item strictly to TMDB w780 poster & original backdrop.
 */
async function getDaySchedule(dayInput, { forceRefresh = false } = {}) {
  const day = String(dayInput || '').trim().toLowerCase();
  if (!VALID_DAYS.includes(day)) {
    throw new Error(`Invalid schedule day: ${dayInput}`);
  }

  if (!forceRefresh) {
    const ramHit = dayScheduleCache.get(day);
    if (ramHit && Date.now() < ramHit.expiresAt) {
      return ramHit.items;
    }

    const disk = readDiskScheduleCache();
    const diskEntry = disk[day];
    if (
      diskEntry &&
      Array.isArray(diskEntry.items) &&
      diskEntry.items.length > 0 &&
      Date.now() - Number(diskEntry.updatedAt || 0) < SCHEDULE_TTL_MS
    ) {
      const validDisk = diskEntry.items
        .filter(
          (it) =>
            it &&
            typeof it.posterUrl === 'string' &&
            /^https?:\/\//i.test(it.posterUrl),
        )
        .map((it) => {
          const cleanPoster = it.posterUrl.replace(/^http:\/\//i, 'https://');
          const cleanBackdrop =
            typeof it.backdropUrl === 'string'
              ? it.backdropUrl.replace(/^http:\/\//i, 'https://')
              : '';
          return {
            ...it,
            posterUrl: cleanPoster.startsWith(TMDB_IMG_PREFIX)
              ? cleanPoster.replace(/^https:\/\/image\.tmdb\.org\/t\/p\/[^/]+\//, `${TMDB_IMG_W500}/`)
              : cleanPoster,
            posterThumbUrl: cleanPoster.startsWith(TMDB_IMG_PREFIX)
              ? cleanPoster.replace(/^https:\/\/image\.tmdb\.org\/t\/p\/[^/]+\//, `${TMDB_IMG_W342}/`)
              : cleanPoster,
            backdropUrl: cleanBackdrop.startsWith(TMDB_IMG_PREFIX)
              ? cleanBackdrop.replace(/^https:\/\/image\.tmdb\.org\/t\/p\/[^/]+\//, `${TMDB_IMG_W1280}/`)
              : cleanBackdrop || cleanPoster,
          };
        });
      if (validDisk.length > 0) {
        dayScheduleCache.set(day, {
          items: validDisk,
          expiresAt: Number(diskEntry.updatedAt) + SCHEDULE_TTL_MS,
        });
        return validDisk;
      }
    }
  }

  if (!forceRefresh && dayScheduleInFlight.has(day)) {
    return dayScheduleInFlight.get(day);
  }

  const work = (async () => {
    const jikanResp = await fetchJikanRateLimited(
      `${JIKAN_BASE}/schedules?filter=${encodeURIComponent(day)}&sfw=true&limit=15`,
    );
    const rawList = Array.isArray(jikanResp?.data) ? jikanResp.data : [];

    // Extract strictly non-image fields from Jikan! NEVER touch item.images!
    let cleanJikanEntries = rawList
      .filter((item) => item && Number(item.mal_id) > 0)
      .map((item) => ({
        malId: Number(item.mal_id),
        anilistId: null,
        title: String(item.title || '').trim(),
        titleEnglish: String(item.title_english || '').trim(),
        score: Number(item.score || 0),
        episodes: Number(item.episodes || 0),
        year: item.year ? String(item.year) : '',
        broadcastDay: String(item.broadcast?.day || day).trim(),
        broadcastTimeJst: String(item.broadcast?.time || '').trim(),
        broadcastTimeAlmatyOverride: '',
        nextAiring: null,
      }));

    // Resilient fallback if Jikan API v4 is unreachable/blocked on host network:
    // Use 100% IMAGELESS AniList GraphQL airingSchedules -> still bound strictly to TMDB w780/original!
    if (cleanJikanEntries.length === 0) {
      cleanJikanEntries = await fetchAnilistImagelessDayEntries(day);
    }

    // Map MAL/AniList -> TMDB and enrich in parallel chunks of 4 (gentle on ARM + TMDB)
    const enrichedItems = [];
    const seenTmdb = new Set();
    const chunkSize = 4;

    for (let i = 0; i < cleanJikanEntries.length; i += chunkSize) {
      const chunk = cleanJikanEntries.slice(i, i + chunkSize);
      const settled = await Promise.allSettled(
        chunk.map(async (entry) => {
          const mapped = await resolveTmdbIdForMal({
            malId: entry.malId,
            anilistId: entry.anilistId,
            title: entry.title,
            titleEnglish: entry.titleEnglish,
          });
          if (!mapped?.tmdbId) return null;

          const tmdbMeta = await enrichScheduleItemFromTmdb(mapped.tmdbId);
          const resolvedPoster = entry.posterUrl || tmdbMeta?.posterUrl || '';
          if (!resolvedPoster) return null;
          const resolvedBackdrop =
            tmdbMeta?.backdropUrl || entry.bannerImage || resolvedPoster;

          const almatyTime =
            entry.broadcastTimeAlmatyOverride ||
            convertJstToAlmatyTime(entry.broadcastTimeJst);
          const rating =
            tmdbMeta?.rating > 0
              ? tmdbMeta.rating
              : entry.score > 0
                ? Number(entry.score.toFixed(1))
                : 7.5;

          return {
            id: String(mapped.anilistId || entry.anilistId || tmdbMeta?.tmdbId || ''),
            tmdbId: tmdbMeta?.tmdbId || mapped.tmdbId || null,
            malId: entry.malId,
            anilistId: mapped.anilistId || entry.anilistId || null,
            mediaType: 'tv',
            title: tmdbMeta?.titleEn || tmdbMeta?.titleRu || entry.titleEnglish || entry.title,
            englishTitle: tmdbMeta?.titleEn || entry.titleEnglish || entry.title,
            romajiTitle: tmdbMeta?.originalTitle || entry.title,
            titleEn: tmdbMeta?.titleEn || entry.titleEnglish || entry.title,
            titleRomaji: tmdbMeta?.originalTitle || entry.title,
            titleRu: tmdbMeta?.titleRu || tmdbMeta?.titleEn || entry.title,
            posterUrl: resolvedPoster,
            coverUrl: resolvedBackdrop,
            backdropUrl: resolvedBackdrop,
            rating,
            year: tmdbMeta?.year || entry.year,
            synopsis: tmdbMeta?.overview || tmdbMeta?.titleRu || entry.title,
            episodes: String(entry.episodes || tmdbMeta?.episodes || 12),
            computedEpisodes: entry.episodes || tmdbMeta?.episodes || 12,
            genres: tmdbMeta?.genres || ['Anime'],
            status: 'RELEASING',
            nextAiring: entry.nextAiring || null,
            format: 'TV',
            scheduleDay: day,
            broadcastDay: entry.broadcastDay,
            broadcastTimeJst: entry.broadcastTimeJst,
            broadcastTimeAlmaty: almatyTime || entry.broadcastTimeJst,
            studio: 'TMDB',
          };
        }),
      );

      for (const s of settled) {
        if (s.status !== 'fulfilled' || !s.value) continue;
        if (seenTmdb.has(s.value.tmdbId)) continue;
        seenTmdb.add(s.value.tmdbId);
        enrichedItems.push(s.value);
      }
    }

    dayScheduleCache.set(day, {
      items: enrichedItems,
      expiresAt: Date.now() + SCHEDULE_TTL_MS,
    });
    if (enrichedItems.length > 0) {
      await writeDiskScheduleDay(day, enrichedItems);
    }
    return enrichedItems;
  })();

  dayScheduleInFlight.set(day, work);
  try {
    return await work;
  } finally {
    dayScheduleInFlight.delete(day);
  }
}

/**
 * Fetches full 7-day schedule sequentially (respecting Jikan 350ms rate limit).
 */
async function getFullWeeklySchedule({ forceRefresh = false } = {}) {
  const result = {};
  for (const day of VALID_DAYS) {
    result[day] = await getDaySchedule(day, { forceRefresh });
  }
  return result;
}

/**
 * Resolves AniList IDs for a TMDB ID using ARM API (primary) + TMDB external_ids/tvdb fallback.
 */
async function resolveAnilistIdsForTmdb(tmdbId, mediaType = 'tv') {
  const numId = Number(tmdbId || 0);
  if (!Number.isInteger(numId) || numId <= 0) return [];

  const cached = tmdbToAnilistCache.get(numId);
  if (cached && Date.now() < cached.expiresAt) {
    return cached.anilistIds;
  }

  const anilistIds = [];
  const pushId = (id) => {
    const n = Number(id || 0);
    if (Number.isInteger(n) && n > 0 && !anilistIds.includes(n)) {
      anilistIds.push(n);
    }
  };

  // 1. ARM API by themoviedb ID
  const armByTmdb = await fetchJson(
    `${ARM_BASE}/themoviedb?id=${encodeURIComponent(numId)}`,
    { timeoutMs: 4500, retries: 1 },
  );
  if (Array.isArray(armByTmdb)) {
    const tvEntries = armByTmdb.filter(
      (x) => !x.media || x.media === 'TV' || x.media === 'ONA' || mediaType === 'movie',
    );
    const sourceList = tvEntries.length > 0 ? tvEntries : armByTmdb;
    // Push newest (largest) AniList IDs first so latest airing season is prioritized
    sourceList
      .slice()
      .sort((a, b) => Number(b.anilist || 0) - Number(a.anilist || 0))
      .forEach((x) => pushId(x.anilist));
  }

  // 2. Fallback via TMDB external_ids -> tvdb_id -> ARM thetvdb
  if (anilistIds.length === 0 && mediaType === 'tv') {
    const tmdbKey = getTmdbKey();
    if (tmdbKey) {
      const ext = await fetchJson(
        `${TMDB_BASE}/tv/${numId}/external_ids?api_key=${encodeURIComponent(tmdbKey)}`,
        { timeoutMs: 4000, retries: 0 },
      );
      const tvdbId = Number(ext?.tvdb_id || 0);
      if (tvdbId > 0) {
        const armByTvdb = await fetchJson(
          `${ARM_BASE}/thetvdb?id=${encodeURIComponent(tvdbId)}`,
          { timeoutMs: 4500, retries: 1 },
        );
        if (Array.isArray(armByTvdb)) {
          armByTvdb
            .filter((x) => x.media === 'TV' || x.media === 'ONA')
            .sort((a, b) => Number(b.anilist || 0) - Number(a.anilist || 0))
            .slice(0, 15)
            .forEach((x) => pushId(x.anilist));
        }
      }
    }
  }

  tmdbToAnilistCache.set(numId, {
    anilistIds,
    expiresAt: Date.now() + ARM_CACHE_TTL_MS,
  });
  return anilistIds;
}

/**
 * AniList GraphQL — 100% IMAGELESS next episode airing timer.
 * STRICTLY requests ONLY: id, status, episodes, nextAiringEpisode { airingAt timeUntilAiring episode }.
 * Cached for 30 minutes per tmdbId.
 */
async function getNextAiringForTmdb(tmdbId, { titleHint = '', mediaType = 'tv', forceRefresh = false } = {}) {
  const numId = Number(tmdbId || 0);
  if (!Number.isInteger(numId) || numId <= 0 || mediaType === 'movie') return null;

  if (!forceRefresh) {
    const hit = nextAiringCache.get(numId);
    if (hit && Date.now() < hit.expiresAt) {
      if (!hit.value) return null;
      const remaining = Math.max(0, hit.value.airingAt - Math.floor(Date.now() / 1000));
      if (remaining > 0) {
        return {
          episode: hit.value.episode,
          airingAt: hit.value.airingAt,
          timeUntilAiring: remaining,
        };
      }
    }
  }

  if (!forceRefresh && nextAiringInFlight.has(numId)) {
    return nextAiringInFlight.get(numId);
  }

  const work = (async () => {
    const anilistIds = await resolveAnilistIdsForTmdb(numId, mediaType);
    let nextAiring = null;

    if (anilistIds.length === 1) {
      const query = `
        query ($id: Int) {
          Media(id: $id, type: ANIME) {
            id
            status
            episodes
            nextAiringEpisode {
              airingAt
              timeUntilAiring
              episode
            }
          }
        }
      `;
      const resp = await fetchJson(ANILIST_GRAPHQL_URL, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ query, variables: { id: anilistIds[0] } }),
        timeoutMs: 5500,
        retries: 1,
      });
      const ep = resp?.data?.Media?.nextAiringEpisode;
      if (ep && Number(ep.episode) > 0 && Number(ep.airingAt) > 0) {
        nextAiring = {
          episode: Number(ep.episode),
          airingAt: Number(ep.airingAt),
          timeUntilAiring: Math.max(
            0,
            Number(ep.timeUntilAiring ?? Number(ep.airingAt) - Math.floor(Date.now() / 1000)),
          ),
        };
      }
    } else if (anilistIds.length > 1) {
      const query = `
        query ($ids: [Int]) {
          Page(perPage: 20) {
            media(id_in: $ids, type: ANIME) {
              id
              status
              episodes
              nextAiringEpisode {
                airingAt
                timeUntilAiring
                episode
              }
            }
          }
        }
      `;
      const resp = await fetchJson(ANILIST_GRAPHQL_URL, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ query, variables: { ids: anilistIds.slice(0, 20) } }),
        timeoutMs: 5500,
        retries: 1,
      });
      const list = Array.isArray(resp?.data?.Page?.media) ? resp.data.Page.media : [];
      const releasing = list
        .filter((m) => m && m.nextAiringEpisode && Number(m.nextAiringEpisode.airingAt) > 0)
        .sort((a, b) => {
          const aRel = a.status === 'RELEASING' ? 1 : 0;
          const bRel = b.status === 'RELEASING' ? 1 : 0;
          if (bRel !== aRel) return bRel - aRel;
          return Number(a.nextAiringEpisode.airingAt) - Number(b.nextAiringEpisode.airingAt);
        });
      const ep = releasing[0]?.nextAiringEpisode;
      if (ep && Number(ep.episode) > 0 && Number(ep.airingAt) > 0) {
        nextAiring = {
          episode: Number(ep.episode),
          airingAt: Number(ep.airingAt),
          timeUntilAiring: Math.max(
            0,
            Number(ep.timeUntilAiring ?? Number(ep.airingAt) - Math.floor(Date.now() / 1000)),
          ),
        };
      }
    }

    // Fallback for brand-new ongoing anime not yet indexed in ARM: imageless AniList RELEASING title lookup
    const cleanTitle = String(titleHint || '').trim();
    if (!nextAiring && cleanTitle.length >= 2 && anilistIds.length === 0) {
      const query = `
        query ($search: String) {
          Media(search: $search, type: ANIME, status: RELEASING) {
            id
            status
            episodes
            nextAiringEpisode {
              airingAt
              timeUntilAiring
              episode
            }
          }
        }
      `;
      const resp = await fetchJson(ANILIST_GRAPHQL_URL, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ query, variables: { search: cleanTitle } }),
        timeoutMs: 5000,
        retries: 0,
      });
      const ep = resp?.data?.Media?.nextAiringEpisode;
      if (ep && Number(ep.episode) > 0 && Number(ep.airingAt) > 0) {
        nextAiring = {
          episode: Number(ep.episode),
          airingAt: Number(ep.airingAt),
          timeUntilAiring: Math.max(
            0,
            Number(ep.timeUntilAiring ?? Number(ep.airingAt) - Math.floor(Date.now() / 1000)),
          ),
        };
      }
    }

    nextAiringCache.set(numId, {
      value: nextAiring,
      expiresAt: Date.now() + NEXT_AIRING_TTL_MS,
    });
    return nextAiring;
  })();

  nextAiringInFlight.set(numId, work);
  try {
    return await work;
  } finally {
    nextAiringInFlight.delete(numId);
  }
}

module.exports = {
  VALID_DAYS,
  getDaySchedule,
  getFullWeeklySchedule,
  getNextAiringForTmdb,
};
