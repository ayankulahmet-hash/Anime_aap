'use strict';

const fs = require('fs');
const path = require('path');
const { isJapaneseTmdbMedia, isValidAnimeMatch } = require('./artwork');

const ANILIST_GRAPHQL_URL = 'https://graphql.anilist.co';
const JIKAN_BASE = 'https://api.jikan.moe/v4';
const ARM_BASE = 'https://arm.haglund.dev/api/v2';
const TMDB_BASE = 'https://api.themoviedb.org/3';
const BRIDGE_CACHE_PATH = path.join(__dirname, '..', 'data', 'id_bridge_cache.json');
const BRIDGE_SCHEMA_VERSION = 2;
const UNMATCHED_TTL_MS = 18 * 60 * 60 * 1000; // 18 hours TTL for unmatched entries

const META_TTL_MS = 30 * 60 * 1000; // 30 minutes
const PAGE_TTL_MS = 15 * 60 * 1000; // 15 minutes
const FRANCHISE_TTL_MS = 60 * 60 * 1000; // 60 minutes

// Persistent Fribb/ARM ID bridge cache: al:{id} / mal:{id} -> { tmdbId, mediaType, tmdbSeasonNumber }
let bridgeDiskMap = null;
let bridgeSaveTimer = null;

// In-memory caches
const anilistPageCache = new Map();
const anilistMediaByIdCache = new Map(); // anilistId -> { data, expiresAt }
const franchiseCache = new Map(); // anilistId -> { items, expiresAt }
const tmdbAnilistMetaCache = new Map(); // tmdbId -> { data, expiresAt }
const tmdbAnilistMetaInFlight = new Map();
const tmdbToAnilistIdsCache = new Map(); // tmdbId -> { ids, expiresAt }

// Gentle AniList concurrency limiter (prevents 429 bursts)
let anilistQueue = Promise.resolve();
let lastAnilistAt = 0;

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

function loadBridgeMap() {
  if (bridgeDiskMap) return bridgeDiskMap;
  try {
    if (fs.existsSync(BRIDGE_CACHE_PATH)) {
      const parsed = JSON.parse(fs.readFileSync(BRIDGE_CACHE_PATH, 'utf8'));
      if (parsed && typeof parsed === 'object' && parsed._schemaVersion === BRIDGE_SCHEMA_VERSION) {
        bridgeDiskMap = parsed;
        return bridgeDiskMap;
      }
      // Auto-purge stale pre-v2 bridge cache on schemaVersion mismatch
      console.log(`[ID Bridge] Upgrading cache schema -> v${BRIDGE_SCHEMA_VERSION} (clearing stale entries)`);
    }
  } catch (_) {}
  bridgeDiskMap = { _schemaVersion: BRIDGE_SCHEMA_VERSION };
  return bridgeDiskMap;
}

function saveBridgeEntry(key, value) {
  const map = loadBridgeMap();
  map[key] = value;
  if (bridgeSaveTimer) return;
  bridgeSaveTimer = setTimeout(() => {
    bridgeSaveTimer = null;
    try {
      fs.mkdirSync(path.dirname(BRIDGE_CACHE_PATH), { recursive: true });
      const tmp = `${BRIDGE_CACHE_PATH}.tmp`;
      fs.writeFileSync(tmp, JSON.stringify(map, null, 2), 'utf8');
      fs.renameSync(tmp, BRIDGE_CACHE_PATH);
    } catch (_) {}
  }, 800);
  if (typeof bridgeSaveTimer.unref === 'function') bridgeSaveTimer.unref();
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
        const retryAfter = Number(res.headers.get('retry-after') || 1);
        await new Promise((r) => setTimeout(r, Math.min(3500, Math.max(800, retryAfter * 1000))));
        continue;
      }
      if (res.status < 500) return null;
    } catch (_) {}
    if (attempt < retries) {
      await new Promise((r) => setTimeout(r, 350 * (attempt + 1)));
    }
  }
  return null;
}

/**
 * Rate-paced 100% IMAGELESS AniList GraphQL request helper.
 * STRICT RULE: Never write or request any image fields!
 */
function queryAniListImageless(query, variables = {}) {
  const run = async () => {
    const now = Date.now();
    const wait = Math.max(0, 140 - (now - lastAnilistAt));
    if (wait > 0) await new Promise((r) => setTimeout(r, wait));
    lastAnilistAt = Date.now();
    return fetchJson(ANILIST_GRAPHQL_URL, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ query, variables }),
      timeoutMs: 9000,
      retries: 2,
    });
  };
  const task = anilistQueue.then(run, run);
  anilistQueue = task.catch(() => null);
  return task;
}

function normalizeHttpsUrl(raw) {
  const s = String(raw || '').trim();
  if (!s) return '';
  return s.replace(/^http:\/\//i, 'https://');
}

function cleanDescription(raw) {
  return String(raw || '')
    .replace(/<[^>]+>/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

function parseAniListMediaNode(m) {
  if (!m || !m.id) return null;
  const ep = m.nextAiringEpisode;
  const nextAiring =
    ep && Number(ep.episode) > 0 && Number(ep.airingAt) > 0
      ? {
          episode: Number(ep.episode),
          airingAt: Number(ep.airingAt),
          timeUntilAiring: Math.max(
            0,
            Number(ep.timeUntilAiring ?? Number(ep.airingAt) - Math.floor(Date.now() / 1000)),
          ),
        }
      : null;

  const relations = Array.isArray(m.relations?.edges)
    ? m.relations.edges
        .filter((e) => e && e.node && e.node.id && String(e.node.type || 'ANIME').toUpperCase() === 'ANIME')
        .map((e) => ({
          relationType: String(e.relationType || '').toUpperCase(),
          node: {
            anilistId: Number(e.node.id),
            idMal: Number(e.node.idMal || 0) || null,
            format: String(e.node.format || '').toUpperCase(),
            status: String(e.node.status || 'FINISHED').toUpperCase(),
            seasonYear: e.node.seasonYear ? Number(e.node.seasonYear) : null,
            episodes: Number(e.node.episodes || 0) || null,
            duration: Number(e.node.duration || 0) || null,
            averageScore: Number(e.node.averageScore || 0) || null,
            rating:
              Number(e.node.averageScore || 0) > 0
                ? Number((Number(e.node.averageScore) / 10).toFixed(1))
                : null,
            titleEnglish: String(e.node.title?.english || '').trim(),
            titleRomaji: String(e.node.title?.romaji || '').trim(),
            posterUrl: normalizeHttpsUrl(
              e.node.coverImage?.extraLarge || e.node.coverImage?.large || '',
            ),
            posterColor: String(e.node.coverImage?.color || '').trim(),
            bannerImage: normalizeHttpsUrl(e.node.bannerImage || ''),
          },
        }))
    : [];

  return {
    anilistId: Number(m.id),
    idMal: Number(m.idMal || 0) || null,
    titleEnglish: String(m.title?.english || '').trim(),
    titleRomaji: String(m.title?.romaji || '').trim(),
    posterUrl: normalizeHttpsUrl(m.coverImage?.extraLarge || m.coverImage?.large || ''),
    posterColor: String(m.coverImage?.color || '').trim(),
    bannerImage: normalizeHttpsUrl(m.bannerImage || ''),
    description: cleanDescription(m.description),
    averageScore: Number(m.averageScore || 0) || null,
    rating: Number(m.averageScore || 0) > 0 ? Number((Number(m.averageScore) / 10).toFixed(1)) : null,
    popularity: Number(m.popularity || 0),
    trending: Number(m.trending || 0),
    seasonYear: m.seasonYear ? String(m.seasonYear) : '',
    seasonYearNum: m.seasonYear ? Number(m.seasonYear) : null,
    format: String(m.format || 'TV').toUpperCase(),
    status: String(m.status || 'FINISHED').toUpperCase(),
    episodes: Number(m.episodes || 0) || null,
    duration: Number(m.duration || 0) || null,
    genres: Array.isArray(m.genres) ? m.genres.map((g) => String(g).trim()).filter(Boolean) : [],
    nextAiring,
    relations,
  };
}

/**
 * Fetches a single AniList anime node WITH relations (100% IMAGELESS — ZERO image fields!).
 */
async function fetchAniListMediaById(anilistId, { forceRefresh = false } = {}) {
  const numId = Number(anilistId || 0);
  if (!Number.isInteger(numId) || numId <= 0) return null;

  if (!forceRefresh) {
    const hit = anilistMediaByIdCache.get(numId);
    if (hit && Date.now() < hit.expiresAt) {
      const data = hit.data;
      if (!data) return null;
      if (data.nextAiring && data.nextAiring.airingAt > 0) {
        const rem = Math.max(0, data.nextAiring.airingAt - Math.floor(Date.now() / 1000));
        return {
          ...data,
          nextAiring: rem > 0 ? { ...data.nextAiring, timeUntilAiring: rem } : null,
        };
      }
      return data;
    }
  }

  const query = `
    query ($id: Int) {
      Media(id: $id, type: ANIME) {
        id
        idMal
        title {
          romaji
          english
        }
        coverImage {
          extraLarge
          large
          color
        }
        bannerImage
        description(asHtml: false)
        averageScore
        popularity
        trending
        seasonYear
        format
        status
        episodes
        duration
        genres
        nextAiringEpisode {
          airingAt
          timeUntilAiring
          episode
        }
        relations {
          edges {
            relationType
            node {
              id
              idMal
              type
              format
              status
              seasonYear
              episodes
              duration
              averageScore
              coverImage {
                extraLarge
                large
                color
              }
              bannerImage
              title {
                romaji
                english
              }
            }
          }
        }
      }
    }
  `;

  const resp = await queryAniListImageless(query, { id: numId });
  const parsed = parseAniListMediaNode(resp?.data?.Media);
  anilistMediaByIdCache.set(numId, {
    data: parsed,
    expiresAt: Date.now() + META_TTL_MS,
  });
  return parsed;
}

function isPromotionalOrShortClip(node) {
  if (!node) return true;
  const fmt = String(node.format || '').toUpperCase();
  if (fmt === 'MUSIC' || fmt === 'PV' || fmt === 'CM') return true;
  const title = `${node.titleEnglish || ''} ${node.titleRomaji || ''}`.toLowerCase();
  if (/\b(pv|cm|commercial|music video|recap cm|teaser|trailer)\b/i.test(title)) {
    return true;
  }
  if (fmt === 'MOVIE' && node.duration && Number(node.duration) > 0 && Number(node.duration) < 28) {
    return true;
  }
  return false;
}

/**
 * Walks AniList `relations` graph (100% IMAGELESS) from any season or movie of a franchise
 * and builds the unified `franchiseItems` list:
 *   1) Chronological TV Seasons (`PREQUEL` / `SEQUEL` chain -> `type: 'SEASON'`, `1-маусым`, `2-маусым`...)
 *   2) Related Full Movies (`PARENT`, `SIDE_STORY`, `SUMMARY`, `ALTERNATIVE`, `SEQUEL`, `PREQUEL` with `format === 'MOVIE'` -> `type: 'MOVIE'`, `badge: 'Фильм'`)
 * Excludes PV, CM, MUSIC and short promotional clips.
 */
async function buildFranchiseItems(rootAnilistId, { forceRefresh = false } = {}) {
  const numId = Number(rootAnilistId || 0);
  if (!Number.isInteger(numId) || numId <= 0) return [];

  if (!forceRefresh) {
    const hit = franchiseCache.get(numId);
    if (hit && Date.now() < hit.expiresAt) {
      return hit.items;
    }
  }

  const startMedia = await fetchAniListMediaById(numId, { forceRefresh });
  if (!startMedia) return [];

  // BFS along main franchise spine (TV PREQUEL/SEQUEL + SPECIAL finale bridges + PARENT/ALTERNATIVE/SUMMARY from a Movie)
  const visited = new Map(); // anilistId -> full media object
  const movieNodes = new Map(); // anilistId -> movie node summary
  const sideStoryNodes = new Map(); // anilistId -> side story node summary
  const queue = [startMedia];
  visited.set(startMedia.anilistId, startMedia);

  if (startMedia.format === 'MOVIE' && !isPromotionalOrShortClip(startMedia)) {
    movieNodes.set(startMedia.anilistId, startMedia);
  }

  const MAX_VISITS = 14;
  let head = 0;

  while (head < queue.length && visited.size < MAX_VISITS) {
    const cur = queue[head++];
    const edges = Array.isArray(cur.relations) ? cur.relations : [];

    for (const edge of edges) {
      const rel = edge.relationType;
      const node = edge.node;
      if (!node || !node.anilistId || isPromotionalOrShortClip(node)) continue;

      // Collect related full-length Movies
      if (
        node.format === 'MOVIE' &&
        ['PARENT', 'SIDE_STORY', 'SUMMARY', 'ALTERNATIVE', 'SEQUEL', 'PREQUEL'].includes(rel)
      ) {
        if (!movieNodes.has(node.anilistId)) {
          movieNodes.set(node.anilistId, node);
        }
      } else if (
        rel === 'SIDE_STORY' &&
        ['TV', 'OVA', 'ONA', 'SPECIAL'].includes(node.format)
      ) {
        if (!sideStoryNodes.has(node.anilistId)) {
          sideStoryNodes.set(node.anilistId, node);
        }
      }

      // Walk main chronological spine:
      // - TV <-> TV via PREQUEL / SEQUEL
      // - TV <-> SPECIAL via SEQUEL / PREQUEL (e.g. AoT Final Chapters Special -> THE LAST ATTACK movie!)
      // - MOVIE -> TV via PARENT / ALTERNATIVE / SUMMARY / PREQUEL / SEQUEL
      const shouldTraverse =
        ((cur.format === 'TV' || cur.format === 'TV_SHORT') &&
          (rel === 'PREQUEL' || rel === 'SEQUEL') &&
          (node.format === 'TV' || node.format === 'SPECIAL')) ||
        (cur.format === 'SPECIAL' &&
          (rel === 'PREQUEL' || rel === 'SEQUEL' || rel === 'ALTERNATIVE') &&
          (node.format === 'TV' || node.format === 'SPECIAL' || node.format === 'MOVIE')) ||
        (cur.format === 'MOVIE' &&
          ['PARENT', 'ALTERNATIVE', 'SUMMARY', 'PREQUEL', 'SEQUEL'].includes(rel) &&
          node.format === 'TV');

      if (shouldTraverse && !visited.has(node.anilistId) && visited.size < MAX_VISITS) {
        const nextFull = await fetchAniListMediaById(node.anilistId);
        if (nextFull) {
          visited.set(nextFull.anilistId, nextFull);
          queue.push(nextFull);
          if (nextFull.format === 'MOVIE' && !isPromotionalOrShortClip(nextFull)) {
            movieNodes.set(nextFull.anilistId, nextFull);
          }
        }
      }
    }
  }

  // Extract main TV seasons in strict topological/chronological order (PREQUEL -> SEQUEL)
  const tvMap = new Map();
  for (const m of visited.values()) {
    if (m.format === 'TV') {
      tvMap.set(m.anilistId, m);
    }
  }

  // Order TV seasons by PREQUEL/SEQUEL chain (fallback: seasonYear ASC, anilistId ASC)
  const tvList = Array.from(tvMap.values()).sort((a, b) => {
    const ya = Number(a.seasonYearNum || a.seasonYear || 9999);
    const yb = Number(b.seasonYearNum || b.seasonYear || 9999);
    if (ya !== yb) return ya - yb;
    return a.anilistId - b.anilistId;
  });

  // Refine order with explicit SEQUEL edges if two seasons aired in the same year
  const orderedTv = [];
  const placed = new Set();
  // Find root(s) with no TV PREQUEL in tvMap
  const hasTvPrequel = (m) =>
    (m.relations || []).some(
      (e) => e.relationType === 'PREQUEL' && tvMap.has(e.node.anilistId),
    );
  const roots = tvList.filter((m) => !hasTvPrequel(m));
  const walkFrom = (node) => {
    if (!node || placed.has(node.anilistId)) return;
    placed.add(node.anilistId);
    orderedTv.push(node);
    const nextTvEdges = (node.relations || [])
      .filter((e) => e.relationType === 'SEQUEL' && tvMap.has(e.node.anilistId))
      .map((e) => tvMap.get(e.node.anilistId))
      .sort((a, b) => Number(a.seasonYearNum || 9999) - Number(b.seasonYearNum || 9999));
    for (const nxt of nextTvEdges) {
      walkFrom(nxt);
    }
  };
  for (const r of roots) walkFrom(r);
  for (const m of tvList) walkFrom(m);

  // Build final season items
  const seasonItems = orderedTv.map((m, idx) => {
    const num = idx + 1;
    const cleanTitle = m.titleEnglish || m.titleRomaji || `Season ${num}`;
    return {
      anilistId: m.anilistId,
      idMal: m.idMal || null,
      type: 'SEASON',
      format: 'TV',
      seasonNumber: num,
      label: `${num}-маусым`,
      badge: `${num}-маусым`,
      title: cleanTitle,
      englishTitle: m.titleEnglish || cleanTitle,
      romajiTitle: m.titleRomaji || cleanTitle,
      year: m.seasonYear ? String(m.seasonYear) : '',
      episodesCount: m.episodes || 12,
      duration: m.duration || 24,
      rating: m.rating || null,
      posterUrl: m.posterUrl || '',
      bannerImage: m.bannerImage || '',
    };
  });

  // Build final movie items sorted by release year
  const sortedMovies = Array.from(movieNodes.values()).sort((a, b) => {
    const ya = Number(a.seasonYearNum || a.seasonYear || 9999);
    const yb = Number(b.seasonYearNum || b.seasonYear || 9999);
    if (ya !== yb) return ya - yb;
    return a.anilistId - b.anilistId;
  });

  const movieItems = sortedMovies.map((m) => {
    const cleanTitle = m.titleEnglish || m.titleRomaji || 'Anime Movie';
    return {
      anilistId: m.anilistId,
      idMal: m.idMal || null,
      type: 'MOVIE',
      format: 'MOVIE',
      seasonNumber: 0,
      label: 'Фильм',
      badge: 'Фильм',
      title: cleanTitle,
      englishTitle: m.titleEnglish || cleanTitle,
      romajiTitle: m.titleRomaji || cleanTitle,
      year: m.seasonYear ? String(m.seasonYear) : '',
      episodesCount: 1,
      duration: m.duration || 105,
      rating: m.rating || null,
      posterUrl: m.posterUrl || '',
      bannerImage: m.bannerImage || '',
    };
  });

  const sideStoryItems = Array.from(sideStoryNodes.values())
    .filter((m) => !tvMap.has(m.anilistId) && !movieNodes.has(m.anilistId))
    .sort((a, b) => {
      const ya = Number(a.seasonYearNum || a.seasonYear || 9999);
      const yb = Number(b.seasonYearNum || b.seasonYear || 9999);
      if (ya !== yb) return ya - yb;
      return a.anilistId - b.anilistId;
    })
    .map((m) => {
      const cleanTitle = m.titleEnglish || m.titleRomaji || 'Side Story';
      return {
        anilistId: m.anilistId,
        idMal: m.idMal || null,
        type: 'SIDE_STORY',
        format: m.format || 'OVA',
        seasonNumber: 0,
        label: 'Қосымша бөлім',
        badge: 'Side Story',
        title: cleanTitle,
        englishTitle: m.titleEnglish || cleanTitle,
        romajiTitle: m.titleRomaji || cleanTitle,
        year: m.seasonYear ? String(m.seasonYear) : '',
        episodesCount: m.episodes || 1,
        duration: m.duration || 24,
        rating: m.rating || null,
        posterUrl: m.posterUrl || '',
        bannerImage: m.bannerImage || '',
      };
    });

  const franchiseItems = [...seasonItems, ...movieItems, ...sideStoryItems];

  // Cache for every member of the franchise so switching seasons/movies is 0ms!
  const expiresAt = Date.now() + FRANCHISE_TTL_MS;
  for (const item of franchiseItems) {
    franchiseCache.set(item.anilistId, { items: franchiseItems, expiresAt });
  }
  franchiseCache.set(numId, { items: franchiseItems, expiresAt });

  return franchiseItems;
}

/**
 * Fetches an IMAGELESS page of anime from AniList GraphQL (with Jikan v4 fallback).
 * Strictly requests ONLY text & numeric fields — ZERO image fields!
 */
async function fetchAniListCatalogPage({
  sort = ['POPULARITY_DESC'],
  genre = null,
  formatIn = ['TV'],
  search = null,
  averageScoreGreater = null,
  seasonYear = null,
  page = 1,
  perPage = 35,
}) {
  const cacheKey = JSON.stringify({
    sort,
    genre,
    formatIn,
    search: search ? search.toLowerCase() : null,
    averageScoreGreater,
    seasonYear,
    page,
    perPage,
  });

  const cached = anilistPageCache.get(cacheKey);
  if (cached && Date.now() < cached.expiresAt) {
    return cached.data;
  }

  const query = `
    query (
      $page: Int,
      $perPage: Int,
      $sort: [MediaSort],
      $genre: String,
      $formatIn: [MediaFormat],
      $search: String,
      $scoreGreater: Int,
      $seasonYear: Int
    ) {
      Page(page: $page, perPage: $perPage) {
        pageInfo {
          hasNextPage
          currentPage
        }
        media(
          type: ANIME,
          isAdult: false,
          countryOfOrigin: JP,
          sort: $sort,
          genre: $genre,
          format_in: $formatIn,
          search: $search,
          averageScore_greater: $scoreGreater,
          seasonYear: $seasonYear
        ) {
          id
          idMal
          title {
            romaji
            english
          }
          coverImage {
            extraLarge
            large
            color
          }
          bannerImage
          description(asHtml: false)
          averageScore
          popularity
          trending
          seasonYear
          format
          status
          episodes
          duration
          genres
          nextAiringEpisode {
            airingAt
            timeUntilAiring
            episode
          }
        }
      }
    }
  `;

  const variables = {
    page,
    perPage,
    sort,
    ...(genre ? { genre } : {}),
    ...(Array.isArray(formatIn) && formatIn.length > 0 ? { formatIn } : {}),
    ...(search ? { search } : {}),
    ...(averageScoreGreater ? { scoreGreater: averageScoreGreater } : {}),
    ...(seasonYear ? { seasonYear: Number(seasonYear) } : {}),
  };

  let items = [];
  let hasNextPage = false;

  const resp = await queryAniListImageless(query, variables);
  const rawMedia = resp?.data?.Page?.media;
  if (Array.isArray(rawMedia)) {
    hasNextPage = Boolean(resp?.data?.Page?.pageInfo?.hasNextPage);
    items = rawMedia.map(parseAniListMediaNode).filter(Boolean);
  } else {
    // Resilient Fallback: Jikan API v4 (STRICTLY IMAGELESS)
    const jikanParams = new URLSearchParams({
      sfw: 'true',
      page: String(page),
      limit: String(Math.min(25, perPage)),
      ...(search ? { q: search } : {}),
      ...(formatIn && formatIn.includes('MOVIE') && !formatIn.includes('TV') ? { type: 'movie' } : { type: 'tv' }),
      ...(sort.includes('SCORE_DESC') ? { order_by: 'score', sort: 'desc' } : { order_by: 'popularity', sort: 'asc' }),
    });
    const jResp = await fetchJson(`${JIKAN_BASE}/anime?${jikanParams.toString()}`, {
      timeoutMs: 4500,
      retries: 0,
      headers: { 'User-Agent': 'ArigatoPlay/2.0' },
    });
    const jList = Array.isArray(jResp?.data) ? jResp.data : [];
    hasNextPage = Boolean(jResp?.pagination?.has_next_page);
    items = jList.map((j) => ({
      anilistId: 0,
      idMal: Number(j.mal_id || 0) || null,
      titleEnglish: String(j.title_english || '').trim(),
      titleRomaji: String(j.title || '').trim(),
      description: cleanDescription(j.synopsis),
      averageScore: Number(j.score || 0) > 0 ? Math.round(Number(j.score) * 10) : null,
      rating: Number(j.score || 0) > 0 ? Number(Number(j.score).toFixed(1)) : null,
      popularity: Number(j.members || 0),
      trending: 0,
      seasonYear: j.year ? String(j.year) : '',
      format: String(j.type || 'TV').toUpperCase() === 'MOVIE' ? 'MOVIE' : 'TV',
      status: String(j.status || '').toLowerCase().includes('airing') ? 'RELEASING' : 'FINISHED',
      episodes: Number(j.episodes || 0) || null,
      duration: 24,
      genres: Array.isArray(j.genres) ? j.genres.map((g) => String(g?.name || '').trim()).filter(Boolean) : [],
      nextAiring: null,
      relations: [],
    }));
  }

  const out = { items, hasNextPage };
  if (items.length > 0) {
    anilistPageCache.set(cacheKey, { data: out, expiresAt: Date.now() + PAGE_TTL_MS });
  }
  return out;
}

function stripSeasonSuffix(raw) {
  return String(raw || '')
    .replace(/\s*[:\-–]\s*(?:Season|Part|Cour|Arc|Chapter)\s*\d+.*$/i, '')
    .replace(/\s+(?:Season|Part|Cour)\s+\d+.*$/i, '')
    .replace(/\s+\d+(?:st|nd|rd|th)\s+Season.*$/i, '')
    .replace(/\s+(?:Final Season|The Final Season).*$/i, '')
    .replace(/\s+(?:II|III|IV|V)\s*$/i, '')
    .trim();
}

/**
 * Resolves an AniList/MAL item -> exact verified Japanese Anime `{ tmdbId, mediaType, tmdbSeasonNumber }`
 * via: 1) Persistent Fribb/ARM cache -> 2) ARM API (`source=anilist`, then `source=myanimelist`) -> 3) TMDB search
 */
async function resolveTmdbIdForAniListItem(alItem) {
  if (!alItem) return null;
  const fallbackMediaType = alItem.format === 'MOVIE' ? 'movie' : 'tv';
  const bridgeMap = loadBridgeMap();

  const alKey = alItem.anilistId ? `al:${alItem.anilistId}` : null;
  const malKey = alItem.idMal ? `mal:${alItem.idMal}` : null;

  const readCachedEntry = (key) => {
    if (!key || bridgeMap[key] === undefined) return undefined;
    const hit = bridgeMap[key];
    if (hit === null) return undefined; // Force re-check of legacy permanent null
    if (hit && hit.unmatched) {
      if (Date.now() < Number(hit.expiresAt || 0)) return null;
      return undefined; // TTL expired -> retry
    }
    return hit;
  };

  const cachedAl = readCachedEntry(alKey);
  if (cachedAl !== undefined) return cachedAl;
  const cachedMal = readCachedEntry(malKey);
  if (cachedMal !== undefined) return cachedMal;

  let resolvedTmdbId = null;
  let resolvedMediaType = fallbackMediaType;
  let resolvedSeasonNum = null;

  const parseArmPayload = (arm) => {
    const tid = Number(arm?.themoviedb || 0);
    if (!Number.isInteger(tid) || tid <= 0) return false;
    resolvedTmdbId = tid;
    const armMedia = String(arm?.media || '').toUpperCase();
    if (armMedia === 'MOVIE' || alItem.format === 'MOVIE') {
      resolvedMediaType = 'movie';
    } else if (armMedia === 'TV') {
      resolvedMediaType = 'tv';
    }
    const sNum = Number(arm?.['themoviedb-season'] || arm?.['thetvdb-season'] || 0);
    if (Number.isInteger(sNum) && sNum >= 1) {
      resolvedSeasonNum = sNum;
    }
    return true;
  };

  // 1. PRIMARY: ARM API by exact AniList ID (`source=anilist&id={anilistId}`)
  if (alItem.anilistId) {
    const arm = await fetchJson(
      `${ARM_BASE}/ids?source=anilist&id=${encodeURIComponent(alItem.anilistId)}`,
      { timeoutMs: 4500, retries: 1 },
    );
    parseArmPayload(arm);
  }

  // 2. SECONDARY: ARM API by MAL ID (`source=myanimelist&id={idMal}`)
  if (!resolvedTmdbId && alItem.idMal) {
    const arm = await fetchJson(
      `${ARM_BASE}/ids?source=myanimelist&id=${encodeURIComponent(alItem.idMal)}`,
      { timeoutMs: 4500, retries: 1 },
    );
    parseArmPayload(arm);
  }

  // Verify ARM-resolved TMDB ID against TMDB details using strict isValidAnimeMatch
  const tmdbKey = getTmdbKey();
  if (resolvedTmdbId && tmdbKey) {
    const verifyEndpoint = resolvedMediaType === 'movie' ? `/movie/${resolvedTmdbId}` : `/tv/${resolvedTmdbId}`;
    const details = await fetchJson(
      `${TMDB_BASE}${verifyEndpoint}?api_key=${encodeURIComponent(tmdbKey)}&language=en-US`,
      { timeoutMs: 4500, retries: 1 },
    );
    if (!details || !isValidAnimeMatch(alItem, details, resolvedMediaType, { requireTitleMatch: false })) {
      console.warn(`[ID Bridge] Rejected mismatched TMDB ${resolvedMediaType}/${resolvedTmdbId} for AniList #${alItem.anilistId}`);
      resolvedTmdbId = null;
    }
  }

  // 3. Fallback: TMDB /search/tv or /search/movie strictly filtered via isValidAnimeMatch
  if (!resolvedTmdbId && tmdbKey) {
    const endpoint = resolvedMediaType === 'movie' ? '/search/movie' : '/search/tv';
    const terms = Array.from(
      new Set(
        [
          alItem.titleEnglish,
          alItem.titleRomaji,
          stripSeasonSuffix(alItem.titleEnglish),
          stripSeasonSuffix(alItem.titleRomaji),
        ]
          .map((s) => String(s || '').trim())
          .filter((s) => s.length >= 2),
      ),
    ).slice(0, 2);

    for (const term of terms) {
      const data = await fetchJson(
        `${TMDB_BASE}${endpoint}?api_key=${encodeURIComponent(tmdbKey)}&query=${encodeURIComponent(
          term,
        )}&language=en-US&include_adult=false&page=1`,
        { timeoutMs: 5000, retries: 1 },
      );
      const matches = (Array.isArray(data?.results) ? data.results : []).filter(
        (r) => isValidAnimeMatch(alItem, r, resolvedMediaType, { requireTitleMatch: true }),
      );
      if (matches.length > 0) {
        matches.sort(
          (a, b) =>
            Number(b.vote_count || 0) * 2 +
            Number(b.popularity || 0) * 10 -
            (Number(a.vote_count || 0) * 2 + Number(a.popularity || 0) * 10),
        );
        resolvedTmdbId = Number(matches[0].id);
        break;
      }
    }
  }

  const entry = resolvedTmdbId
    ? {
        tmdbId: resolvedTmdbId,
        tmdbType: resolvedMediaType,
        mediaType: resolvedMediaType,
        tmdbSeasonNumber: resolvedSeasonNum,
      }
    : {
        tmdbId: null,
        unmatched: true,
        expiresAt: Date.now() + UNMATCHED_TTL_MS,
      };
  if (alKey) saveBridgeEntry(alKey, entry);
  if (malKey) saveBridgeEntry(malKey, entry);
  return resolvedTmdbId ? entry : null;
}

/**
 * Fetches 100% IMAGELESS AniList metadata for a given `tmdbId` (used for legacy tmdbId lookups).
 */
async function fetchAniListMetaForTmdb(tmdbId, { titleHint = '', mediaType = 'tv', forceRefresh = false } = {}) {
  const numId = Number(tmdbId || 0);
  if (!Number.isInteger(numId) || numId <= 0) return null;

  if (!forceRefresh) {
    const hit = tmdbAnilistMetaCache.get(numId);
    if (hit && Date.now() < hit.expiresAt) {
      const data = hit.data;
      if (!data) return null;
      if (data.nextAiring && data.nextAiring.airingAt > 0) {
        const rem = Math.max(0, data.nextAiring.airingAt - Math.floor(Date.now() / 1000));
        return {
          ...data,
          nextAiring: rem > 0 ? { ...data.nextAiring, timeUntilAiring: rem } : null,
        };
      }
      return data;
    }
  }

  if (!forceRefresh && tmdbAnilistMetaInFlight.has(numId)) {
    return tmdbAnilistMetaInFlight.get(numId);
  }

  const work = (async () => {
    let anilistIds = [];
    const cachedIds = tmdbToAnilistIdsCache.get(numId);
    if (cachedIds && Date.now() < cachedIds.expiresAt) {
      anilistIds = cachedIds.ids;
    } else {
      const armList = await fetchJson(
        `${ARM_BASE}/themoviedb?id=${encodeURIComponent(numId)}`,
        { timeoutMs: 4500, retries: 1 },
      );
      if (Array.isArray(armList)) {
        const filtered = armList.filter((x) => {
          if (mediaType === 'movie') return !x.media || x.media === 'MOVIE';
          return !x.media || x.media === 'TV' || x.media === 'ONA';
        });
        const src = filtered.length > 0 ? filtered : armList;
        anilistIds = Array.from(
          new Set(
            src
              .map((x) => Number(x.anilist || 0))
              .filter((id) => Number.isInteger(id) && id > 0),
          ),
        );
      }

      if (anilistIds.length === 0 && mediaType === 'tv') {
        const tmdbKey = getTmdbKey();
        if (tmdbKey) {
          const ext = await fetchJson(
            `${TMDB_BASE}/tv/${numId}/external_ids?api_key=${encodeURIComponent(tmdbKey)}`,
            { timeoutMs: 4000, retries: 0 },
          );
          const tvdbId = Number(ext?.tvdb_id || 0);
          if (tvdbId > 0) {
            const armTvdb = await fetchJson(
              `${ARM_BASE}/thetvdb?id=${encodeURIComponent(tvdbId)}`,
              { timeoutMs: 4500, retries: 1 },
            );
            if (Array.isArray(armTvdb)) {
              anilistIds = Array.from(
                new Set(
                  armTvdb
                    .filter((x) => x.media === 'TV' || x.media === 'ONA')
                    .map((x) => Number(x.anilist || 0))
                    .filter((id) => Number.isInteger(id) && id > 0),
                ),
              );
            }
          }
        }
      }

      tmdbToAnilistIdsCache.set(numId, {
        ids: anilistIds,
        expiresAt: Date.now() + 12 * 60 * 60 * 1000,
      });
    }

    let mediaList = [];
    if (anilistIds.length === 1) {
      const q = `
        query ($id: Int) {
          Media(id: $id, type: ANIME) {
            id idMal title { romaji english }
            coverImage { extraLarge large color } bannerImage
            description(asHtml: false)
            averageScore popularity status episodes duration seasonYear genres
            nextAiringEpisode { airingAt timeUntilAiring episode }
          }
        }
      `;
      const resp = await queryAniListImageless(q, { id: anilistIds[0] });
      if (resp?.data?.Media) mediaList = [resp.data.Media];
    } else if (anilistIds.length > 1) {
      const q = `
        query ($ids: [Int]) {
          Page(perPage: 25) {
            media(id_in: $ids, type: ANIME) {
              id idMal title { romaji english }
              coverImage { extraLarge large color } bannerImage
              description(asHtml: false)
              averageScore popularity status episodes duration seasonYear genres
              nextAiringEpisode { airingAt timeUntilAiring episode }
            }
          }
        }
      `;
      const resp = await queryAniListImageless(q, { ids: anilistIds.slice(0, 25) });
      if (Array.isArray(resp?.data?.Page?.media)) {
        mediaList = resp.data.Page.media;
      }
    } else if (titleHint && String(titleHint).trim().length >= 2) {
      const q = `
        query ($search: String) {
          Media(search: $search, type: ANIME, sort: [SEARCH_MATCH, POPULARITY_DESC]) {
            id idMal title { romaji english }
            coverImage { extraLarge large color } bannerImage
            description(asHtml: false)
            averageScore popularity status episodes duration seasonYear genres
            nextAiringEpisode { airingAt timeUntilAiring episode }
          }
        }
      `;
      const resp = await queryAniListImageless(q, { search: String(titleHint).trim() });
      if (resp?.data?.Media) mediaList = [resp.data.Media];
    }

    let result = null;
    if (mediaList.length > 0) {
      const byPop = mediaList
        .slice()
        .sort((a, b) => Number(b.popularity || 0) - Number(a.popularity || 0));
      const primary = byPop.find((m) => Number(m.averageScore || 0) > 0) || byPop[0];

      const airingEntry = mediaList
        .filter((m) => m?.nextAiringEpisode && Number(m.nextAiringEpisode.airingAt) > 0)
        .sort((a, b) => {
          const aRel = a.status === 'RELEASING' ? 1 : 0;
          const bRel = b.status === 'RELEASING' ? 1 : 0;
          if (bRel !== aRel) return bRel - aRel;
          return Number(a.nextAiringEpisode.airingAt) - Number(b.nextAiringEpisode.airingAt);
        })[0];

      const ep = airingEntry?.nextAiringEpisode;
      const nextAiring =
        ep && Number(ep.episode) > 0 && Number(ep.airingAt) > 0
          ? {
              episode: Number(ep.episode),
              airingAt: Number(ep.airingAt),
              timeUntilAiring: Math.max(
                0,
                Number(ep.timeUntilAiring ?? Number(ep.airingAt) - Math.floor(Date.now() / 1000)),
              ),
            }
          : null;

      result = {
        anilistId: Number(primary.id || 0) || null,
        idMal: Number(primary.idMal || 0) || null,
        averageScore: Number(primary.averageScore || 0) || null,
        rating:
          Number(primary.averageScore || 0) > 0
            ? Number((Number(primary.averageScore) / 10).toFixed(1))
            : null,
        titleEnglish: String(primary.title?.english || '').trim(),
        titleRomaji: String(primary.title?.romaji || '').trim(),
        posterUrl: normalizeHttpsUrl(
          primary.coverImage?.extraLarge || primary.coverImage?.large || '',
        ),
        posterColor: String(primary.coverImage?.color || '').trim(),
        bannerImage: normalizeHttpsUrl(primary.bannerImage || ''),
        description: cleanDescription(primary.description),
        seasonYear: primary.seasonYear ? String(primary.seasonYear) : '',
        episodes: Number(primary.episodes || 0) || null,
        duration: Number(primary.duration || 0) || null,
        genres: Array.isArray(primary.genres)
          ? primary.genres.map((g) => String(g).trim()).filter(Boolean)
          : [],
        status: nextAiring ? 'RELEASING' : String(primary.status || 'FINISHED').toUpperCase(),
        nextAiring,
      };
    }

    tmdbAnilistMetaCache.set(numId, {
      data: result,
      expiresAt: Date.now() + META_TTL_MS,
    });
    return result;
  })();

  tmdbAnilistMetaInFlight.set(numId, work);
  try {
    return await work;
  } finally {
    tmdbAnilistMetaInFlight.delete(numId);
  }
}

const anilistImagesByIdCache = new Map(); // anilistId -> { posterUrl, bannerImage, color, expiresAt }

/**
 * Batch-fetches AniList coverImage & bannerImage for a list of anilistIds
 * (used to repair missing/broken Continue Watching posters).
 */
async function fetchAniListImagesByIds(anilistIds = []) {
  const result = new Map();
  const missing = [];
  const now = Date.now();

  for (const rawId of Array.isArray(anilistIds) ? anilistIds : []) {
    const id = Number(rawId || 0);
    if (!Number.isInteger(id) || id <= 0) continue;
    const hit = anilistImagesByIdCache.get(id);
    if (hit && now < hit.expiresAt) {
      result.set(id, hit);
    } else if (!missing.includes(id)) {
      missing.push(id);
    }
  }

  if (missing.length > 0) {
    const query = `
      query ($ids: [Int]) {
        Page(perPage: 50) {
          media(id_in: $ids, type: ANIME) {
            id
            coverImage {
              extraLarge
              large
              color
            }
            bannerImage
          }
        }
      }
    `;
    const resp = await queryAniListImageless(query, { ids: missing.slice(0, 50) });
    const list = Array.isArray(resp?.data?.Page?.media) ? resp.data.Page.media : [];
    for (const m of list) {
      const id = Number(m?.id || 0);
      if (!Number.isInteger(id) || id <= 0) continue;
      const entry = {
        posterUrl: normalizeHttpsUrl(m.coverImage?.extraLarge || m.coverImage?.large || ''),
        bannerImage: normalizeHttpsUrl(m.bannerImage || ''),
        color: String(m.coverImage?.color || '').trim(),
        expiresAt: now + META_TTL_MS,
      };
      anilistImagesByIdCache.set(id, entry);
      result.set(id, entry);
    }
  }

  return result;
}

module.exports = {
  fetchAniListCatalogPage,
  fetchAniListMediaById,
  fetchAniListImagesByIds,
  buildFranchiseItems,
  resolveTmdbIdForAniListItem,
  fetchAniListMetaForTmdb,
};
