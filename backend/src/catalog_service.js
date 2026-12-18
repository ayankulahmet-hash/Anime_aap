'use strict';

const fs = require('fs');
const path = require('path');
const {
  fetchShowMeta,
  resolveAnimeArtwork,
  isJapaneseTmdbMedia,
  isTmdbImageUrl,
  isOfficialTmdbOrFanartUrl,
  ensureTmdbUrl,
  ensureOfficialUrl,
} = require('./artwork');
const {
  fetchAniListCatalogPage,
  fetchAniListMediaById,
  buildFranchiseItems,
  resolveTmdbIdForAniListItem,
  fetchAniListMetaForTmdb,
} = require('./anilist_meta_service');
const {
  lookupKkTitleOverride,
  fetchShikimoriRussianText,
  translateText,
  translateDisplayBatch,
  getCachedKkDisplay,
} = require('./translator');

const TMDB_BASE = 'https://api.themoviedb.org/3';
const TMDB_IMG_W342 = 'https://image.tmdb.org/t/p/w342';
const TMDB_IMG_W500 = 'https://image.tmdb.org/t/p/w500';
const TMDB_IMG_W1280 = 'https://image.tmdb.org/t/p/w1280';
const TMDB_IMG_ORIGINAL = 'https://image.tmdb.org/t/p/original';
const ANILIST_GRAPHQL_ENDPOINT = 'https://graphql.anilist.co';
const CATALOG_CACHE_PATH = path.join(__dirname, '..', 'data', 'catalog_home_cache.json');
const HOME_CACHE_TTL_MS = 6 * 60 * 60 * 1000; // 6 hours RAM + disk TTL
const QUERY_CACHE_TTL_MS = 60 * 60 * 1000; // 1 hour RAM TTL

/**
 * Canonical AniList Genre Mapper (kk / ru / en -> official AniList English genre).
 */
const CANONICAL_GENRE_MAP = {
  // Action
  action: 'Action',
  экшен: 'Action',
  экшн: 'Action',
  боевик: 'Action',
  // Adventure
  adventure: 'Adventure',
  'шытырман оқиға': 'Adventure',
  шытырман: 'Adventure',
  приключения: 'Adventure',
  // Comedy
  comedy: 'Comedy',
  комедия: 'Comedy',
  // Drama
  drama: 'Drama',
  драма: 'Drama',
  // Fantasy
  fantasy: 'Fantasy',
  фэнтези: 'Fantasy',
  // Romance
  romance: 'Romance',
  романтика: 'Romance',
  // Sci-Fi
  'sci-fi': 'Sci-Fi',
  scifi: 'Sci-Fi',
  'sci fi': 'Sci-Fi',
  'science fiction': 'Sci-Fi',
  'ғылыми фантастика': 'Sci-Fi',
  фантастика: 'Sci-Fi',
  // Slice of Life
  'slice of life': 'Slice of Life',
  'slice-of-life': 'Slice of Life',
  'күнделікті өмір': 'Slice of Life',
  повседневность: 'Slice of Life',
  // Sports
  sports: 'Sports',
  sport: 'Sports',
  спорт: 'Sports',
  // Supernatural
  supernatural: 'Supernatural',
  мистика: 'Supernatural',
  'тылсым күштер': 'Supernatural',
  тылсым: 'Supernatural',
  сверхъестественное: 'Supernatural',
  // Thriller
  thriller: 'Thriller',
  триллер: 'Thriller',
  'детектив және триллер': 'Thriller',
  'детектив и триллер': 'Thriller',
  // Horror
  horror: 'Horror',
  қорқынышты: 'Horror',
  ужасы: 'Horror',
  хоррор: 'Horror',
  // Mystery
  mystery: 'Mystery',
  детектив: 'Mystery',
  тайна: 'Mystery',
  құпия: 'Mystery',
  // Psychological
  psychological: 'Psychological',
  психологиялық: 'Psychological',
  психология: 'Psychological',
  // Mecha
  mecha: 'Mecha',
  меха: 'Mecha',
  // Music
  music: 'Music',
  музыка: 'Music',
  музыкалық: 'Music',
  // Extra AniList genres
  'mahou shoujo': 'Mahou Shoujo',
  'сиқырлы қыздар': 'Mahou Shoujo',
  'махо-сёдзё': 'Mahou Shoujo',
  ecchi: 'Ecchi',
  этти: 'Ecchi',
  экчи: 'Ecchi',
};

function normalizeCanonicalGenre(rawGenre) {
  const trimmed = String(rawGenre || '').trim();
  if (!trimmed) return '';
  const lowered = trimmed.toLowerCase().replace(/\s+/g, ' ');
  if (lowered === 'all' || lowered === 'барлығы' || lowered === 'все') {
    return '';
  }
  return CANONICAL_GENRE_MAP[lowered] || trimmed;
}

function stripHtmlDescription(raw) {
  return String(raw || '')
    .replace(/<br\s*\/?>/gi, '\n')
    .replace(/<\/?[^>]+(>|$)/g, '')
    .replace(/&quot;/g, '"')
    .replace(/&#039;/g, "'")
    .replace(/&amp;/g, '&')
    .replace(/\n{3,}/g, '\n\n')
    .trim();
}

function mapRawAniListMediaToCard(node, fallbackGenre = null) {
  if (!node || !node.id) return null;
  const anilistId = Number(node.id);
  if (!Number.isInteger(anilistId) || anilistId <= 0) return null;

  const titleEn = String(node.title?.english || '').trim();
  const titleRomaji = String(node.title?.romaji || '').trim();
  const primaryTitle = titleEn || titleRomaji || `Anime #${anilistId}`;
  const posterUrl = String(
    node.coverImage?.extraLarge || node.coverImage?.large || '',
  )
    .trim()
    .replace(/^http:\/\//i, 'https://');
  if (!posterUrl) return null;

  const bannerUrl = String(node.bannerImage || '')
    .trim()
    .replace(/^http:\/\//i, 'https://');
  const coverUrl = bannerUrl || posterUrl;
  const rawScore = Number(node.averageScore || 0);
  const rating = rawScore > 0 ? Number((rawScore / 10).toFixed(1)) : 7.5;
  const formatRaw = String(node.format || 'TV').toUpperCase();
  const format = ['TV', 'TV_SHORT', 'MOVIE', 'OVA', 'SPECIAL', 'ONA'].includes(formatRaw)
    ? formatRaw
    : 'TV';
  const mediaType = format === 'MOVIE' ? 'movie' : 'tv';
  const epCount =
    mediaType === 'movie'
      ? 1
      : Number(node.episodes || 0) > 0
        ? Number(node.episodes)
        : 12;
  const genres = Array.isArray(node.genres) && node.genres.length > 0
    ? node.genres.map((g) => String(g || '').trim()).filter(Boolean)
    : fallbackGenre
      ? [fallbackGenre]
      : ['Anime'];
  const nextAiring = node.nextAiringEpisode?.episode
    ? {
        episode: Number(node.nextAiringEpisode.episode),
        airingAt: Number(node.nextAiringEpisode.airingAt || 0),
        timeUntilAiring: Number(node.nextAiringEpisode.timeUntilAiring || 0),
      }
    : null;

  return {
    id: String(anilistId),
    anilistId,
    idMal: Number(node.idMal || 0) || null,
    tmdbId: null,
    tmdbSeasonNumber: 1,
    mediaType,
    title: primaryTitle,
    englishTitle: primaryTitle,
    romajiTitle: titleRomaji || primaryTitle,
    titleEn: primaryTitle,
    titleRomaji: titleRomaji || primaryTitle,
    posterUrl,
    coverUrl,
    backdropUrl: coverUrl,
    logoUrl: '',
    rating,
    year: node.seasonYear ? String(node.seasonYear).slice(0, 4) : '',
    synopsis: stripHtmlDescription(node.description) || primaryTitle,
    episodes: String(epCount),
    computedEpisodes: epCount,
    genres,
    status: nextAiring ? 'RELEASING' : String(node.status || 'FINISHED').toUpperCase(),
    nextAiring,
    format,
    duration: Number(node.duration || 0) || (mediaType === 'movie' ? 105 : 24),
    studio: 'AniList',
  };
}

/**
 * Direct AniList GraphQL Genre Query:
 * Page(page: $page, perPage: $perPage) { media(genre_in: [$genre], type: ANIME, isAdult: false, sort: POPULARITY_DESC) }
 * Fast, reliable fallback guaranteeing 20-30 anime with posters for every canonical genre.
 */
async function fetchAniListGenreFallback(rawGenre, { page = 1, perPage = 30 } = {}) {
  const canonicalGenre = normalizeCanonicalGenre(rawGenre);
  if (!canonicalGenre) {
    return { items: [], hasNextPage: false, page: 1 };
  }
  const pageNum = Math.max(1, Number(page) || 1);
  const perPageNum = Math.min(35, Math.max(12, Number(perPage) || 30));

  const query = `
    query ($genre: String!, $page: Int, $perPage: Int) {
      Page(page: $page, perPage: $perPage) {
        pageInfo {
          hasNextPage
          currentPage
        }
        media(
          genre_in: [$genre],
          type: ANIME,
          isAdult: false,
          sort: POPULARITY_DESC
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

  try {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 8500);
    let resp;
    try {
      resp = await fetch(ANILIST_GRAPHQL_ENDPOINT, {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          Accept: 'application/json',
          'User-Agent': 'ArigatoPlay/2.0',
        },
        body: JSON.stringify({
          query,
          variables: {
            genre: canonicalGenre,
            page: pageNum,
            perPage: perPageNum,
          },
        }),
        signal: controller.signal,
      });
    } finally {
      clearTimeout(timer);
    }

    if (resp.ok) {
      const json = await resp.json();
      const rawMedia = json?.data?.Page?.media;
      if (Array.isArray(rawMedia) && rawMedia.length > 0) {
        const items = [];
        const seen = new Set();
        for (const node of rawMedia) {
          const card = mapRawAniListMediaToCard(node, canonicalGenre);
          if (!card || seen.has(card.id)) continue;
          seen.add(card.id);
          items.push(card);
        }
        return {
          items,
          hasNextPage: Boolean(json?.data?.Page?.pageInfo?.hasNextPage),
          page: pageNum,
        };
      }
    }
  } catch (err) {
    console.warn(`[Catalog] Direct AniList genre query failed for "${canonicalGenre}": ${err.message}`);
  }

  // Secondary fallback via fetchAniListCatalogPage (which includes Jikan backup)
  try {
    const fallback = await fetchAniListCatalogPage({
      sort: ['POPULARITY_DESC'],
      genre: canonicalGenre,
      formatIn: ['TV', 'MOVIE', 'OVA', 'SPECIAL', 'ONA'],
      page: pageNum,
      perPage: perPageNum,
    });
    const items = [];
    const seen = new Set();
    for (const al of fallback.items || []) {
      const primaryId = String(al.anilistId || al.idMal || '').trim();
      if (!primaryId || seen.has(primaryId)) continue;
      if (!al.posterUrl) continue;
      seen.add(primaryId);
      const titleEn = al.titleEnglish || al.titleRomaji || `Anime #${primaryId}`;
      const fallbackBg = al.bannerImage || al.posterUrl;
      items.push({
        id: primaryId,
        anilistId: al.anilistId || null,
        idMal: al.idMal || null,
        tmdbId: null,
        tmdbSeasonNumber: 1,
        mediaType: al.format === 'MOVIE' ? 'movie' : 'tv',
        title: titleEn,
        englishTitle: titleEn,
        romajiTitle: al.titleRomaji || titleEn,
        titleEn,
        titleRomaji: al.titleRomaji || titleEn,
        posterUrl: al.posterUrl,
        coverUrl: fallbackBg,
        backdropUrl: fallbackBg,
        logoUrl: '',
        rating: al.rating && al.rating > 0 ? al.rating : 7.5,
        year: String(al.seasonYear || '').slice(0, 4),
        synopsis: al.description || titleEn,
        episodes: String(al.episodes || 12),
        computedEpisodes: al.episodes || 12,
        genres: al.genres && al.genres.length > 0 ? al.genres : [canonicalGenre],
        status: al.nextAiring ? 'RELEASING' : al.status || 'FINISHED',
        nextAiring: al.nextAiring || null,
        format: al.format || 'TV',
        duration: al.duration || 24,
        studio: 'AniList',
      });
    }
    return {
      items,
      hasNextPage: Boolean(fallback.hasNextPage),
      page: pageNum,
    };
  } catch (_) {
    return { items: [], hasNextPage: false, page: pageNum };
  }
}

const HOME_GENRE_CONFIGS = [
  { key: 'Romance', title: 'Романтика', sort: ['POPULARITY_DESC'] },
  { key: 'Action', title: 'Экшн', sort: ['POPULARITY_DESC'] },
  { key: 'Fantasy', title: 'Фэнтези', sort: ['POPULARITY_DESC'] },
  { key: 'Drama', title: 'Драма', sort: ['SCORE_DESC'], averageScoreGreater: 75 },
  { key: 'Comedy', title: 'Комедия', sort: ['POPULARITY_DESC'] },
  { key: 'Sci-Fi', title: 'Ғылыми фантастика', sort: ['POPULARITY_DESC'] },
  { key: 'Adventure', title: 'Шытырман оқиға', sort: ['POPULARITY_DESC'] },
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

const searchCache = new Map();
const genreCache = new Map();
const tmdbBasicRamCache = new Map(); // `${mediaType}:${tmdbId}` -> { data, expiresAt }
let homeFeedMemoryCache = null;
let homeFeedInFlight = null;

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

async function fetchTmdb(endpointPath, params = {}, timeoutMs = 6000, retries = 1) {
  const key = getTmdbKey();
  if (!key) return null;
  const qs = new URLSearchParams({ api_key: key });
  for (const [k, v] of Object.entries(params)) {
    if (v !== null && v !== undefined && String(v).trim() !== '') {
      qs.set(k, String(v).trim());
    }
  }
  const url = `${TMDB_BASE}${endpointPath}?${qs.toString()}`;
  for (let attempt = 0; attempt <= retries; attempt += 1) {
    try {
      const res = await fetch(url, {
        signal: createTimeoutSignal(timeoutMs),
        headers: { Accept: 'application/json' },
      });
      if (res.status === 404) return null;
      if (res.ok) return await res.json();
      if (res.status < 500 && res.status !== 429) return null;
    } catch (_) {}
    if (attempt < retries) {
      await new Promise((r) => setTimeout(r, 300 * (attempt + 1)));
    }
  }
  return null;
}

/**
 * Fetches basic official TMDB details (`ru-RU` + `en-US`) for a card and enforces
 * the strict Japanese Animation Guard (genre 16 + origin JP / original_language ja).
 */
async function fetchVerifiedJapaneseTmdbBasic(tmdbId, mediaType = 'tv') {
  const mType = mediaType === 'movie' ? 'movie' : 'tv';
  const cacheKey = `${mType}:${tmdbId}`;
  const cached = tmdbBasicRamCache.get(cacheKey);
  if (cached && Date.now() < cached.expiresAt) {
    return cached.data;
  }

  const [ruData, enData] = await Promise.all([
    fetchTmdb(`/${mType}/${tmdbId}`, { language: 'ru-RU' }, 5500, 1),
    fetchTmdb(`/${mType}/${tmdbId}`, { language: 'en-US' }, 5500, 1),
  ]);

  const ref = enData || ruData;
  if (!ref || !isJapaneseTmdbMedia(ref)) {
    tmdbBasicRamCache.set(cacheKey, { data: null, expiresAt: Date.now() + 60 * 60 * 1000 });
    return null;
  }

  const posterPath = String(ruData?.poster_path || enData?.poster_path || '').trim();
  const backdropPath = String(ruData?.backdrop_path || enData?.backdrop_path || '').trim();
  if (!posterPath.startsWith('/')) {
    tmdbBasicRamCache.set(cacheKey, { data: null, expiresAt: Date.now() + 30 * 60 * 1000 });
    return null;
  }

  // Primary backdrop_path in fast w1280 (original kept separately as backdropOriginalUrl, never loaded by default)
  let resolvedBackdropUrl = backdropPath.startsWith('/')
    ? ensureTmdbUrl(`${TMDB_IMG_W1280}${backdropPath}`)
    : '';
  let resolvedBackdropOriginalUrl = backdropPath.startsWith('/')
    ? ensureTmdbUrl(`${TMDB_IMG_ORIGINAL}${backdropPath}`)
    : '';
  if (!resolvedBackdropUrl) {
    const imgData = await fetchTmdb(`/${mType}/${tmdbId}/images`, {
      include_image_language: 'null,en,ja',
    }, 4500, 0);
    const bgs = Array.isArray(imgData?.backdrops) ? imgData.backdrops : [];
    const bestBg =
      bgs.find((b) => (b.iso_639_1 === null || b.iso_639_1 === '') && Number(b.width || 0) >= 1280) ||
      bgs[0];
    if (bestBg?.file_path) {
      resolvedBackdropUrl = ensureTmdbUrl(`${TMDB_IMG_W1280}${bestBg.file_path}`);
      resolvedBackdropOriginalUrl = ensureTmdbUrl(`${TMDB_IMG_ORIGINAL}${bestBg.file_path}`);
    } else {
      resolvedBackdropUrl = ensureTmdbUrl(`${TMDB_IMG_W1280}${posterPath}`);
      resolvedBackdropOriginalUrl = ensureTmdbUrl(`${TMDB_IMG_ORIGINAL}${posterPath}`);
    }
  }

  const out = {
    tmdbId: Number(ref.id),
    mediaType: mType,
    posterUrl: ensureTmdbUrl(`${TMDB_IMG_W500}${posterPath}`),
    posterThumbUrl: ensureTmdbUrl(`${TMDB_IMG_W342}${posterPath}`),
    backdropUrl: resolvedBackdropUrl,
    backdropOriginalUrl: resolvedBackdropOriginalUrl,
    titleEn: String(enData?.name || enData?.title || ruData?.name || ruData?.title || '').trim(),
    titleRu: String(ruData?.name || ruData?.title || enData?.name || enData?.title || '').trim(),
    originalTitle: String(ref.original_name || ref.original_title || '').trim(),
    overviewRu: String(ruData?.overview || '').trim(),
    overviewEn: String(enData?.overview || '').trim(),
    voteAverage: Number(ref.vote_average || 0) > 0 ? Number(Number(ref.vote_average).toFixed(1)) : 0,
    year: String(ref.first_air_date || ref.release_date || '').slice(0, 4),
    episodes: Number(ref.number_of_episodes || 0) || (mType === 'movie' ? 1 : 12),
    duration:
      Array.isArray(ref.episode_run_time) && ref.episode_run_time.length > 0
        ? Number(ref.episode_run_time[0]) || 24
        : Number(ref.runtime || (mType === 'movie' ? 105 : 24)),
    status: String(ref.status || '').toLowerCase().includes('returning') ? 'RELEASING' : 'FINISHED',
    genres: Array.isArray(enData?.genres)
      ? enData.genres
          .map((g) => TMDB_GENRE_NAMES[Number(g?.id)] || String(g?.name || '').trim())
          .filter((g) => g && g !== 'Animation')
      : [],
  };

  tmdbBasicRamCache.set(cacheKey, { data: out, expiresAt: Date.now() + 60 * 60 * 1000 });
  return out;
}

function normalizeTitleForDedup(raw) {
  return String(raw || '')
    .toLowerCase()
    .replace(/[×✕]/g, 'x')
    .replace(/[^a-z0-9а-яё]+/gi, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

function mapTmdbStatus(raw) {
  const s = String(raw || '').toLowerCase();
  if (s.includes('returning') || s.includes('production')) return 'RELEASING';
  return 'FINISHED';
}

/**
 * Combines 100% IMAGELESS AniList metadata (rating = averageScore/10, genres, nextAiring)
 * with 100% TMDB artwork (w780 poster, original backdrop) + Fanart.tv PNG logo (when enrichFull=true).
 */
async function buildCardFromAniListItem(
  alItem,
  { enrichFull = false, fallbackGenre = null, allowAnilistFallbackBackdrop = false } = {},
) {
  const bridge = await resolveTmdbIdForAniListItem(alItem);
  const mediaType =
    bridge?.mediaType === 'movie' || alItem.format === 'MOVIE' ? 'movie' : 'tv';
  const primaryId = String(alItem.anilistId || bridge?.tmdbId || '');

  // Rare standalone OVA/Special not indexed on TMDB: use AniList coverImage + bannerImage fallback ONLY when allowed (e.g. search)
  if (!bridge || !bridge.tmdbId) {
    if (!allowAnilistFallbackBackdrop || !alItem.posterUrl) return null;
    const titleEn = alItem.titleEnglish || alItem.titleRomaji;
    const fallbackBg = alItem.bannerImage || alItem.posterUrl;
    return {
      id: primaryId,
      anilistId: alItem.anilistId || null,
      idMal: alItem.idMal || null,
      tmdbId: null,
      tmdbSeasonNumber: 1,
      mediaType,
      title: titleEn,
      englishTitle: titleEn,
      romajiTitle: alItem.titleRomaji || titleEn,
      titleEn,
      titleRomaji: alItem.titleRomaji || titleEn,
      titleRu: titleEn,
      posterUrl: alItem.posterUrl,
      coverUrl: fallbackBg,
      backdropUrl: fallbackBg,
      logoUrl: '',
      rating: alItem.rating && alItem.rating > 0 ? alItem.rating : 7.5,
      year: String(alItem.seasonYear || '').slice(0, 4),
      synopsis: alItem.description || titleEn,
      episodes: String(alItem.episodes || 1),
      computedEpisodes: alItem.episodes || 1,
      genres: alItem.genres.length > 0 ? alItem.genres : [fallbackGenre || 'Anime'],
      status: alItem.nextAiring ? 'RELEASING' : alItem.status || 'FINISHED',
      nextAiring: alItem.nextAiring || null,
      format:
        alItem.format && ['TV', 'MOVIE', 'OVA', 'SPECIAL', 'ONA'].includes(alItem.format)
          ? alItem.format
          : 'OVA',
      duration: alItem.duration || 24,
      studio: 'AniList',
    };
  }

  const tmdbId = Number(bridge.tmdbId);

  if (enrichFull) {
    const meta = await fetchShowMeta({ tmdbId, mediaType, skipFanart: false });
    if (!meta) return null; // Enforces strict Japanese Animation Guard!
    // Poster: AniList coverImage.extraLarge primary (NEVER overwritten by TMDB shared poster!)
    const posterUrl = alItem.posterUrl || ensureTmdbUrl(meta.seriesPosterUrl || meta.seasons?.[0]?.posterUrl || '');
    // Backdrop: TMDB w1280 primary -> AniList bannerImage -> AniList coverImage.extraLarge fallback
    const backdropUrl =
      ensureTmdbUrl(meta.wallpapers?.[0] || '') ||
      alItem.bannerImage ||
      alItem.posterUrl ||
      '';
    if (!posterUrl || !backdropUrl) return null;

    const titleEn = alItem.titleEnglish || alItem.titleRomaji || meta.titleEn;
    const titleRu = meta.titleRu || titleEn;
    const rating =
      alItem.rating && alItem.rating > 0
        ? alItem.rating
        : meta.rating > 0
          ? meta.rating
          : 8.0;
    const genres =
      alItem.genres.length > 0
        ? alItem.genres
        : meta.genres.length > 0
          ? meta.genres
          : fallbackGenre
            ? [fallbackGenre]
            : ['Anime'];
    const epCount =
      mediaType === 'movie'
        ? 1
        : alItem.episodes || meta.seasons?.[0]?.episodeCount || 12;

    return {
      id: primaryId,
      anilistId: alItem.anilistId || null,
      idMal: alItem.idMal || null,
      tmdbId,
      tmdbSeasonNumber: bridge.tmdbSeasonNumber || 1,
      tvdbId: meta.tvdbId || null,
      mediaType,
      title: titleEn || titleRu,
      englishTitle: titleEn || titleRu,
      romajiTitle: alItem.titleRomaji || titleEn,
      titleEn: titleEn || titleRu,
      titleRomaji: alItem.titleRomaji || titleEn,
      titleRu,
      posterUrl,
      coverUrl: backdropUrl,
      backdropUrl,
      logoUrl: ensureOfficialUrl(meta.logoUrl || ''),
      rating,
      year: String(alItem.seasonYear || meta.firstAirDate || '').slice(0, 4),
      synopsis: alItem.description || meta.overviewEn || meta.overviewRu || titleEn,
      episodes: String(epCount),
      computedEpisodes: epCount,
      seasonCount: mediaType === 'movie' ? 1 : Math.max(1, meta.seasons?.length || 1),
      seasons: meta.seasons || [],
      genres,
      status: alItem.nextAiring ? 'RELEASING' : alItem.status || mapTmdbStatus(meta.status),
      nextAiring: alItem.nextAiring || null,
      format:
        alItem.format && ['TV', 'MOVIE', 'OVA', 'SPECIAL', 'ONA'].includes(alItem.format)
          ? alItem.format
          : mediaType === 'movie'
            ? 'MOVIE'
            : 'TV',
      duration: alItem.duration || meta.episodeRunTime || 24,
      studio: 'AniList',
    };
  }

  // Verified Japanese TMDB basic fetch: TMDB provides 4K original backdropUrl; AniList provides unique coverImage.extraLarge posterUrl!
  const tmdbBasic = await fetchVerifiedJapaneseTmdbBasic(tmdbId, mediaType);
  if (!tmdbBasic) {
    if (!allowAnilistFallbackBackdrop || !alItem.posterUrl) return null;
    const titleEn = alItem.titleEnglish || alItem.titleRomaji;
    const fallbackBg = alItem.bannerImage || alItem.posterUrl;
    return {
      id: primaryId,
      anilistId: alItem.anilistId || null,
      idMal: alItem.idMal || null,
      tmdbId: null,
      tmdbSeasonNumber: 1,
      mediaType,
      title: titleEn,
      englishTitle: titleEn,
      romajiTitle: alItem.titleRomaji || titleEn,
      titleEn,
      titleRomaji: alItem.titleRomaji || titleEn,
      titleRu: titleEn,
      posterUrl: alItem.posterUrl,
      coverUrl: fallbackBg,
      backdropUrl: fallbackBg,
      logoUrl: '',
      rating: alItem.rating && alItem.rating > 0 ? alItem.rating : 7.5,
      year: String(alItem.seasonYear || '').slice(0, 4),
      synopsis: alItem.description || titleEn,
      episodes: String(alItem.episodes || 1),
      computedEpisodes: alItem.episodes || 1,
      genres: alItem.genres.length > 0 ? alItem.genres : [fallbackGenre || 'Anime'],
      status: alItem.nextAiring ? 'RELEASING' : alItem.status || 'FINISHED',
      nextAiring: alItem.nextAiring || null,
      format:
        alItem.format && ['TV', 'MOVIE', 'OVA', 'SPECIAL', 'ONA'].includes(alItem.format)
          ? alItem.format
          : 'OVA',
      duration: alItem.duration || 24,
      studio: 'AniList',
    };
  }

  const titleEn = alItem.titleEnglish || alItem.titleRomaji || tmdbBasic.titleEn;
  const titleRu = tmdbBasic.titleRu || titleEn;
  const posterUrl = alItem.posterUrl || tmdbBasic.posterUrl;
  if (!posterUrl) return null;
  const backdropUrl = tmdbBasic.backdropUrl || alItem.bannerImage || alItem.posterUrl || '';
  const rating =
    alItem.rating && alItem.rating > 0
      ? alItem.rating
      : tmdbBasic.voteAverage > 0
        ? tmdbBasic.voteAverage
        : 7.5;
  const genres =
    alItem.genres.length > 0
      ? alItem.genres
      : tmdbBasic.genres.length > 0
        ? tmdbBasic.genres
        : fallbackGenre
          ? [fallbackGenre]
          : ['Anime'];

  return {
    id: primaryId,
    anilistId: alItem.anilistId || null,
    idMal: alItem.idMal || null,
    tmdbId,
    tmdbSeasonNumber: bridge.tmdbSeasonNumber || 1,
    mediaType,
    title: titleEn || titleRu,
    englishTitle: titleEn || titleRu,
    romajiTitle: alItem.titleRomaji || titleEn,
    titleEn: titleEn || titleRu,
    titleRomaji: alItem.titleRomaji || titleEn,
    titleRu,
    posterUrl,
    coverUrl: backdropUrl,
    backdropUrl,
    logoUrl: '',
    rating,
    year: String(alItem.seasonYear || tmdbBasic.year || '').slice(0, 4),
    synopsis: alItem.description || tmdbBasic.overviewEn || tmdbBasic.overviewRu || titleEn,
    episodes: String(mediaType === 'movie' ? 1 : alItem.episodes || tmdbBasic.episodes || 12),
    computedEpisodes: mediaType === 'movie' ? 1 : alItem.episodes || tmdbBasic.episodes || 12,
    genres,
    status: alItem.nextAiring ? 'RELEASING' : alItem.status || tmdbBasic.status,
    nextAiring: alItem.nextAiring || null,
    format:
      alItem.format && ['TV', 'MOVIE', 'OVA', 'SPECIAL', 'ONA'].includes(alItem.format)
        ? alItem.format
        : mediaType === 'movie'
          ? 'MOVIE'
          : 'TV',
    duration: alItem.duration || tmdbBasic.duration || (mediaType === 'movie' ? 105 : 24),
    studio: 'AniList',
  };
}

/**
 * Collects `targetCount` unique Japanese Anime cards from IMAGELESS AniList GraphQL,
 * bound strictly to TMDB via ARM + Japanese Animation Guard, with ZERO cross-row duplicate tmdbId!
 */
async function collectUniqueAniListAnimes({
  sort = ['POPULARITY_DESC'],
  genre = null,
  formatIn = ['TV'],
  averageScoreGreater = null,
  targetCount = 16,
  shownTmdbIds = new Set(),
  shownTitles = new Set(),
  enrichFull = false,
  requireFanartLogo = false,
  fallbackGenre = null,
  maxPages = 5,
}) {
  const collected = [];
  const localSeenTmdb = new Set();

  for (let page = 1; page <= maxPages && collected.length < targetCount; page += 1) {
    const { items: alItems, hasNextPage } = await fetchAniListCatalogPage({
      sort,
      genre,
      formatIn,
      averageScoreGreater,
      page,
      perPage: 40,
    });
    if (!alItems || alItems.length === 0) break;

    const chunkSize = enrichFull ? 5 : 8;
    for (let i = 0; i < alItems.length && collected.length < targetCount; i += chunkSize) {
      const chunk = alItems.slice(i, i + chunkSize);
      const settled = await Promise.allSettled(
        chunk.map((al) =>
          buildCardFromAniListItem(al, {
            enrichFull,
            fallbackGenre: fallbackGenre || genre,
          }),
        ),
      );
      for (const s of settled) {
        if (collected.length >= targetCount) break;
        if (s.status !== 'fulfilled' || !s.value) continue;
        const card = s.value;
        if (!String(card.posterUrl || '').trim()) continue;
        if (shownTmdbIds.has(card.tmdbId) || localSeenTmdb.has(card.tmdbId)) continue;
        const normTitle = normalizeTitleForDedup(card.englishTitle || card.title);
        if (normTitle && shownTitles.has(normTitle)) continue;
        if (requireFanartLogo && !String(card.logoUrl || '').includes('fanart.tv')) {
          continue;
        }
        localSeenTmdb.add(card.tmdbId);
        shownTmdbIds.add(card.tmdbId);
        if (normTitle) shownTitles.add(normTitle);
        collected.push(card);
      }
    }

    if (!hasNextPage) break;
  }

  return collected;
}

function optimizeTmdbUrlSize(url, size) {
  const s = String(url || '').trim();
  if (!s.startsWith('https://image.tmdb.org/t/p/')) return s;
  return s.replace(/^https:\/\/image\.tmdb\.org\/t\/p\/[^/]+\//, `https://image.tmdb.org/t/p/${size}/`);
}

function normalizeCatalogItemImageSizes(item) {
  if (!item || typeof item !== 'object') return item;
  const posterUrl = optimizeTmdbUrlSize(item.posterUrl, 'w500');
  const posterThumbUrl = optimizeTmdbUrlSize(item.posterThumbUrl || item.posterUrl, 'w342');
  const backdropUrl = optimizeTmdbUrlSize(item.backdropUrl || item.coverUrl, 'w1280');
  const logoUrl = String(item.logoUrl || '').startsWith('https://image.tmdb.org/t/p/')
    ? optimizeTmdbUrlSize(item.logoUrl, 'w500')
    : item.logoUrl;
  return {
    ...item,
    posterUrl,
    posterThumbUrl,
    backdropUrl,
    coverUrl: backdropUrl,
    ...(logoUrl ? { logoUrl } : {}),
  };
}

const CATALOG_HOME_SCHEMA_VERSION = 8;

function readDiskHomeCache() {
  try {
    if (!fs.existsSync(CATALOG_CACHE_PATH)) return null;
    const stat = fs.statSync(CATALOG_CACHE_PATH);
    if (Date.now() - stat.mtimeMs > HOME_CACHE_TTL_MS) return null;
    const parsed = JSON.parse(fs.readFileSync(CATALOG_CACHE_PATH, 'utf8'));
    if (
      parsed &&
      parsed.schemaVersion === CATALOG_HOME_SCHEMA_VERSION &&
      Array.isArray(parsed.hero) &&
      parsed.hero.length >= 4 &&
      Array.isArray(parsed.rows)
    ) {
      const cleanList = (arr) =>
        Array.isArray(arr)
          ? arr
              .map(normalizeCatalogItemImageSizes)
              .filter((it) => it && String(it.posterUrl || '').trim().length > 0)
          : [];
      return {
        ...parsed,
        hero: cleanList(parsed.hero),
        popular: cleanList(parsed.popular),
        topRated: cleanList(parsed.topRated),
        movies: cleanList(parsed.movies),
        spotlights: cleanList(parsed.spotlights),
        rows: parsed.rows.map((r) => ({
          ...r,
          items: cleanList(r.items),
        })),
      };
    }
  } catch (_) {}
  return null;
}

async function writeDiskHomeCache(payload) {
  try {
    await fs.promises.mkdir(path.dirname(CATALOG_CACHE_PATH), { recursive: true });
    const tmp = `${CATALOG_CACHE_PATH}.tmp`;
    await fs.promises.writeFile(tmp, JSON.stringify(payload, null, 2), 'utf8');
    await fs.promises.rename(tmp, CATALOG_CACHE_PATH);
  } catch (_) {}
}

/**
 * 3-Pillar Home Catalog:
 * - Lists, Sorting, Ratings (averageScore/10), nextAiring: 100% IMAGELESS AniList GraphQL (Jikan fallback)
 * - Posters (w780) & 4K Backdrops (original): 100% TMDB (strict Japanese Animation Guard)
 * - Transparent PNG Logos: 100% Fanart.tv (hdtvlogo / clearlogo)
 * - Global Set<int> shownTmdbIds: ZERO cross-row duplicate animes!
 */
function hasCyrillicText(str) {
  return /[а-яёА-ЯЁәғқңөұүһіӘҒҚҢӨҰҮҺІ]/.test(String(str || ''));
}

function attachNonBlockingDisplayFields(item, lang = 'kk') {
  if (!item || typeof item !== 'object') return item;
  const safeLang = String(lang || 'kk').trim().toLowerCase();
  const titleEn = String(item.englishTitle || item.titleEn || item.title || '').trim();
  const titleRomaji = String(item.romajiTitle || item.titleRomaji || titleEn).trim();
  const titleRu = String(item.titleRu || '').trim();
  const descEn = String(item.synopsis || '').trim();
  const descRu = String(item.descriptionRu || item.overviewRu || '').trim();

  const titleKk =
    String(item.titleKk || '').trim() ||
    lookupKkTitleOverride(titleEn, titleRomaji, titleRu) ||
    getCachedKkDisplay(titleRu || titleEn, { isTitle: true }) ||
    '';
  const descKk =
    String(item.descriptionKk || '').trim() ||
    getCachedKkDisplay(descRu || descEn) ||
    '';

  const displayTitle =
    safeLang === 'en'
      ? titleEn || titleRomaji
      : safeLang === 'ru'
        ? titleRu || titleEn || titleRomaji
        : titleKk || titleRu || titleEn || titleRomaji;

  const displayDescription =
    safeLang === 'en'
      ? descEn || descRu
      : safeLang === 'ru'
        ? descRu || descEn
        : descKk || descRu || descEn;

  return {
    ...item,
    titleRu: titleRu || titleEn,
    ...(titleKk ? { titleKk } : {}),
    ...(descRu ? { descriptionRu: descRu } : {}),
    ...(descKk ? { descriptionKk: descKk } : {}),
    displayTitle,
    displayDescription,
  };
}

async function resolveDetailLocalization({
  lang = 'kk',
  englishTitle = '',
  romajiTitle = '',
  tmdbTitleRu = '',
  tmdbOverviewRu = '',
  englishSynopsis = '',
  malId = null,
}) {
  const safeLang = String(lang || 'kk').trim().toLowerCase();
  let titleRu = String(tmdbTitleRu || '').trim();
  let descriptionRu = String(tmdbOverviewRu || '').trim();

  // If TMDB lacked Russian title or overview, fetch ONLY text from Shikimori (3s timeout, RAM cached)
  if ((!titleRu || !hasCyrillicText(titleRu) || !descriptionRu || !hasCyrillicText(descriptionRu)) && malId) {
    const shiki = await fetchShikimoriRussianText(malId).catch(() => ({
      titleRu: '',
      descriptionRu: '',
    }));
    if ((!titleRu || !hasCyrillicText(titleRu)) && shiki.titleRu) {
      titleRu = shiki.titleRu;
    }
    if ((!descriptionRu || !hasCyrillicText(descriptionRu)) && shiki.descriptionRu) {
      descriptionRu = shiki.descriptionRu;
    }
  }

  const baseEnTitle = String(englishTitle || romajiTitle || '').trim();
  const baseEnDesc = String(englishSynopsis || '').trim();
  if (!titleRu) titleRu = baseEnTitle;
  if (!descriptionRu) descriptionRu = baseEnDesc;

  let titleKk =
    lookupKkTitleOverride(englishTitle, romajiTitle, titleRu) ||
    getCachedKkDisplay(titleRu || baseEnTitle, { isTitle: true }) ||
    '';
  let descriptionKk = getCachedKkDisplay(descriptionRu || baseEnDesc) || '';

  if (safeLang === 'kk') {
    const [resolvedTitleKk, resolvedDescKk] = await Promise.all([
      titleKk
        ? Promise.resolve(titleKk)
        : translateText(titleRu || baseEnTitle, {
            sourceLang: hasCyrillicText(titleRu) ? 'ru' : 'en',
            targetLang: 'kk',
            isTitle: true,
          }),
      descriptionKk
        ? Promise.resolve(descriptionKk)
        : translateText(descriptionRu || baseEnDesc, {
            sourceLang: hasCyrillicText(descriptionRu) ? 'ru' : 'en',
            targetLang: 'kk',
            isTitle: false,
          }),
    ]);
    titleKk = resolvedTitleKk || titleRu;
    descriptionKk = resolvedDescKk || descriptionRu;
  }

  const displayTitle =
    safeLang === 'en'
      ? baseEnTitle
      : safeLang === 'ru'
        ? titleRu || baseEnTitle
        : titleKk || titleRu || baseEnTitle;

  const displayDescription =
    safeLang === 'en'
      ? baseEnDesc || descriptionRu
      : safeLang === 'ru'
        ? descriptionRu || baseEnDesc
        : descriptionKk || descriptionRu || baseEnDesc;

  return {
    titleRu,
    titleKk,
    descriptionRu,
    descriptionKk,
    displayTitle,
    displayDescription,
  };
}

async function localizeDetailExtrasForKk({
  lang = 'kk',
  animeId = '',
  epStillItems = [],
  franchiseItems = [],
  seasons = [],
}) {
  if (String(lang || '').trim().toLowerCase() !== 'kk') {
    return { epStillItems, franchiseItems, seasons };
  }

  const genericEpRegex = /^(?:episode\s*\d+|серия\s*\d+|\d+[\s-]*(?:серия|бөлім)|1-серия\s*•\s*толық\s*фильм)$/iu;
  const genericSeasonRegex = /^(?:season\s*\d+|сезон\s*\d+|\d+[\s-]*(?:сезон|маусым))$/iu;

  const batchItems = [];
  const epIndex = new Map();
  const frIndex = new Map();
  const sIndex = new Map();

  for (let i = 0; i < epStillItems.length && batchItems.length < 20; i += 1) {
    const t = String(epStillItems[i]?.title || '').trim();
    if (!t || genericEpRegex.test(t)) continue;
    const key = `al:${animeId}:ep:${i}`;
    batchItems.push({ key, text: t, isTitle: true });
    epIndex.set(i, key);
  }

  for (let i = 0; i < franchiseItems.length && batchItems.length < 24; i += 1) {
    const t = String(franchiseItems[i]?.title || '').trim();
    if (!t || genericSeasonRegex.test(t)) continue;
    const key = `al:${animeId}:fr:${i}`;
    batchItems.push({ key, text: t, isTitle: true });
    frIndex.set(i, key);
  }

  for (let i = 0; i < seasons.length && batchItems.length < 25; i += 1) {
    const t = String(seasons[i]?.name || seasons[i]?.title || '').trim();
    if (!t || genericSeasonRegex.test(t)) continue;
    const key = `al:${animeId}:season:${i}`;
    batchItems.push({ key, text: t, isTitle: true });
    sIndex.set(i, key);
  }

  if (batchItems.length === 0) {
    return { epStillItems, franchiseItems, seasons };
  }

  const translated = await translateDisplayBatch({ targetLang: 'kk', items: batchItems }).catch(
    () => ({}),
  );

  const nextEps = epStillItems.map((ep, idx) => {
    const k = epIndex.get(idx);
    const val = k ? String(translated[k] || '').trim() : '';
    return val ? { ...ep, title: val, titleKk: val } : ep;
  });

  const nextFr = franchiseItems.map((fr, idx) => {
    const k = frIndex.get(idx);
    const val = k ? String(translated[k] || '').trim() : '';
    return val ? { ...fr, titleKk: val, displayTitle: val } : fr;
  });

  const nextSeasons = seasons.map((s, idx) => {
    const k = sIndex.get(idx);
    const val = k ? String(translated[k] || '').trim() : '';
    return val ? { ...s, titleKk: val, nameKk: val } : s;
  });

  return { epStillItems: nextEps, franchiseItems: nextFr, seasons: nextSeasons };
}

async function getHomeCatalog({ forceRefresh = false, lang = 'kk' } = {}) {
  const applyLang = (payload) => ({
    ...payload,
    hero: (payload.hero || []).map((it) => attachNonBlockingDisplayFields(it, lang)),
    rows: (payload.rows || []).map((r) => ({
      ...r,
      items: (r.items || []).map((it) => attachNonBlockingDisplayFields(it, lang)),
    })),
  });

  if (!forceRefresh && homeFeedMemoryCache && Date.now() < homeFeedMemoryCache.expiresAt) {
    return applyLang(homeFeedMemoryCache.data);
  }

  if (!forceRefresh) {
    const diskHit = readDiskHomeCache();
    if (diskHit) {
      homeFeedMemoryCache = {
        data: diskHit,
        expiresAt: Date.now() + HOME_CACHE_TTL_MS,
      };
      return applyLang(diskHit);
    }
  }

  if (!forceRefresh && homeFeedInFlight) {
    return homeFeedInFlight;
  }

  homeFeedInFlight = (async () => {
    const shownTmdbIds = new Set();
    const shownTitles = new Set();

    // 1. Hero 4K Showcase (5 trending hits with TMDB original backdrop + Fanart.tv PNG logo + AniList rating)
    const hero = await collectUniqueAniListAnimes({
      sort: ['TRENDING_DESC', 'POPULARITY_DESC'],
      formatIn: ['TV'],
      averageScoreGreater: 75,
      targetCount: 5,
      shownTmdbIds,
      shownTitles,
      enrichFull: true,
      requireFanartLogo: true,
      maxPages: 3,
    });

    // 2. "Қазір танымал" (16 unique, TRENDING_DESC + POPULARITY_DESC)
    const popular = await collectUniqueAniListAnimes({
      sort: ['TRENDING_DESC', 'POPULARITY_DESC'],
      formatIn: ['TV'],
      targetCount: 16,
      shownTmdbIds,
      shownTitles,
      maxPages: 4,
    });

    // 3. "Жоғары рейтингті" (16 unique, SCORE_DESC & averageScore > 75)
    const topRated = await collectUniqueAniListAnimes({
      sort: ['SCORE_DESC'],
      formatIn: ['TV'],
      averageScoreGreater: 75,
      targetCount: 16,
      shownTmdbIds,
      shownTitles,
      maxPages: 4,
    });

    // 4. "Аниме фильмдер" (16 unique movies, POPULARITY_DESC)
    const movies = await collectUniqueAniListAnimes({
      sort: ['POPULARITY_DESC'],
      formatIn: ['MOVIE'],
      targetCount: 16,
      shownTmdbIds,
      shownTitles,
      maxPages: 4,
    });

    // 5. Genre rows (16 unique each, ZERO cross-row duplicate tmdbId!)
    const rows = [];
    for (const cfg of HOME_GENRE_CONFIGS) {
      const items = await collectUniqueAniListAnimes({
        sort: cfg.sort,
        genre: cfg.key,
        formatIn: ['TV'],
        averageScoreGreater: cfg.averageScoreGreater || null,
        targetCount: 16,
        shownTmdbIds,
        shownTitles,
        fallbackGenre: cfg.key,
        maxPages: 4,
      });
      if (items.length > 0) {
        rows.push({
          genreKey: cfg.key,
          title: cfg.title,
          items,
        });
      }
    }

    // 6. Spotlights (3 unique high-rated picks with Fanart.tv PNG logos)
    const spotlights = await collectUniqueAniListAnimes({
      sort: ['SCORE_DESC'],
      formatIn: ['TV'],
      averageScoreGreater: 80,
      targetCount: 3,
      shownTmdbIds,
      shownTitles,
      enrichFull: true,
      requireFanartLogo: true,
      maxPages: 4,
    });

    const payload = {
      schemaVersion: CATALOG_HOME_SCHEMA_VERSION,
      generatedAt: new Date().toISOString(),
      totalUniqueFranchises: shownTmdbIds.size,
      hero,
      popular,
      topRated,
      movies,
      rows,
      spotlights,
    };

    homeFeedMemoryCache = {
      data: payload,
      expiresAt: Date.now() + HOME_CACHE_TTL_MS,
    };
    await writeDiskHomeCache(payload);
    return payload;
  })();

  try {
    return await homeFeedInFlight;
  } finally {
    homeFeedInFlight = null;
  }
}

/**
 * Live Search & Genre Filter:
 * - Primary: IMAGELESS AniList GraphQL (Jikan fallback) -> ARM/TMDB bridge -> TMDB w780/original images + AniList averageScore/10
 * - Cyrillic queries (e.g. "атака титанов", "наруто"): TMDB ru-RU search (strict Japanese Animation Guard) + AniList rating enrichment
 */
async function searchCatalog({
  query = '',
  genre = '',
  format = '',
  year = null,
  page = 1,
  limit = 18,
}) {
  const cleanQ = String(query || '').trim();
  const cleanGenre = normalizeCanonicalGenre(genre);
  const cleanFormat = String(format || '').trim().toUpperCase();
  const pageNum = Math.max(1, Number(page) || 1);
  const limitNum = Math.min(35, Math.max(1, Number(limit) || 24));
  const rawFmt = String(format || '').trim().toUpperCase();
  const normalizedFormat =
    rawFmt === 'OVA_ONA' || rawFmt === 'OVA/ONA' ? 'OVA' : rawFmt === 'ALL' ? '' : rawFmt;

  const cacheKey = `v3|${cleanQ.toLowerCase()}|${cleanGenre}|${normalizedFormat}|${year || ''}|${pageNum}|${limitNum}`;
  const hit = searchCache.get(cacheKey);
  if (hit && Date.now() < hit.expiresAt) {
    return hit.data;
  }

  const items = [];
  const seenKeys = new Set(); // `al:{anilistId}` or `${mediaType}:${tmdbId}`
  const seenAnilistIds = new Set();
  let hasNextPage = false;

  const matchesFormatFilter = (item) => {
    if (!normalizedFormat) return true;
    const f = String(item.format || '').toUpperCase();
    if (normalizedFormat === 'TV') return f === 'TV' || f === 'TV_SHORT';
    if (normalizedFormat === 'MOVIE') return f === 'MOVIE' || item.mediaType === 'movie';
    if (normalizedFormat === 'OVA') return f === 'OVA' || f === 'SPECIAL' || f === 'ONA';
    return true;
  };

  if (cleanQ) {
    const anilistFormats =
      normalizedFormat === 'MOVIE'
        ? ['MOVIE']
        : normalizedFormat === 'TV'
          ? ['TV', 'TV_SHORT']
          : normalizedFormat === 'OVA'
            ? ['OVA', 'SPECIAL', 'ONA']
            : ['TV', 'MOVIE', 'OVA', 'SPECIAL', 'ONA', 'TV_SHORT'];

    const isCyrillic = /[а-яё]/i.test(cleanQ);

    // 1. Run TMDB /search/multi (ru-RU + en-US) AND AniList GraphQL search IN PARALLEL!
    const [multiRu, multiEn, alResInitial] = await Promise.all([
      fetchTmdb('/search/multi', {
        query: cleanQ,
        language: 'ru-RU',
        include_adult: 'false',
        page: String(pageNum),
      }),
      fetchTmdb('/search/multi', {
        query: cleanQ,
        language: 'en-US',
        include_adult: 'false',
        page: String(pageNum),
      }),
      !isCyrillic
        ? fetchAniListCatalogPage({
            sort: ['SEARCH_MATCH', 'POPULARITY_DESC'],
            genre: cleanGenre || null,
            formatIn: anilistFormats,
            search: cleanQ,
            seasonYear: year && Number(year) > 1900 ? Number(year) : null,
            page: pageNum,
            perPage: 25,
          })
        : Promise.resolve({ items: [], hasNextPage: false }),
    ]);

    const ruList = Array.isArray(multiRu?.results) ? multiRu.results : [];
    const enList = Array.isArray(multiEn?.results) ? multiEn.results : [];
    const ruByKey = new Map();
    const enByKey = new Map();
    const multiKeys = [];

    for (const r of ruList) {
      if (!r || (r.media_type !== 'tv' && r.media_type !== 'movie')) continue;
      const k = `${r.media_type}:${Number(r.id)}`;
      ruByKey.set(k, r);
      if (!multiKeys.includes(k)) multiKeys.push(k);
    }
    for (const r of enList) {
      if (!r || (r.media_type !== 'tv' && r.media_type !== 'movie')) continue;
      const k = `${r.media_type}:${Number(r.id)}`;
      enByKey.set(k, r);
      if (!multiKeys.includes(k)) multiKeys.push(k);
    }

    const validTmdbMulti = multiKeys
      .map((k) => {
        const ru = ruByKey.get(k);
        const en = enByKey.get(k);
        const ref = en || ru;
        if (!ref || !isJapaneseTmdbMedia(ref)) return null;
        const mType = ref.media_type === 'movie' ? 'movie' : 'tv';
        if (normalizedFormat === 'MOVIE' && mType !== 'movie') return null;
        if (normalizedFormat === 'TV' && mType !== 'tv') return null;
        if (normalizedFormat === 'OVA') return null;
        return {
          key: k,
          tmdbId: Number(ref.id),
          mediaType: mType,
          ru,
          en,
          ref,
          score: Number(ref.vote_count || 0) * 2 + Number(ref.popularity || 0) * 12,
        };
      })
      .filter(Boolean)
      .sort((a, b) => b.score - a.score);

    // If user searched in Cyrillic (e.g. "атака титанов"), also query AniList with the matched English title
    // so final movies, OVAs, Specials and AniList ratings are merged seamlessly!
    let alRes = alResInitial;
    if (isCyrillic && validTmdbMulti.length > 0) {
      const topEnTitle = String(
        validTmdbMulti[0].en?.name ||
          validTmdbMulti[0].en?.title ||
          validTmdbMulti[0].ref?.original_name ||
          '',
      ).trim();
      if (topEnTitle.length >= 2) {
        alRes = await fetchAniListCatalogPage({
          sort: ['SEARCH_MATCH', 'POPULARITY_DESC'],
          genre: cleanGenre || null,
          formatIn: anilistFormats,
          search: topEnTitle,
          seasonYear: year && Number(year) > 1900 ? Number(year) : null,
          page: pageNum,
          perPage: 25,
        });
      }
    }

    hasNextPage =
      Number(multiRu?.total_pages || 1) > pageNum ||
      Number(multiEn?.total_pages || 1) > pageNum ||
      Boolean(alRes?.hasNextPage);

    // 2. Verified TMDB multi cards (TV series + final/compilation Movies!)
    const tmdbCardsSettled = await Promise.allSettled(
      validTmdbMulti.slice(0, 18).map(async (c) => {
        const basic = await fetchVerifiedJapaneseTmdbBasic(c.tmdbId, c.mediaType);
        if (!basic) return null;
        const alMeta = await fetchAniListMetaForTmdb(c.tmdbId, {
          titleHint: basic.titleEn,
          mediaType: c.mediaType,
        }).catch(() => null);
        const fmt = c.mediaType === 'movie' ? 'MOVIE' : 'TV';
        return {
          id: String(alMeta?.anilistId || c.tmdbId),
          tmdbId: c.tmdbId,
          anilistId: alMeta?.anilistId || null,
          mediaType: c.mediaType,
          title: alMeta?.titleEnglish || basic.titleEn || basic.titleRu,
          englishTitle: alMeta?.titleEnglish || basic.titleEn || basic.titleRu,
          romajiTitle: alMeta?.titleRomaji || basic.originalTitle || basic.titleEn,
          titleEn: alMeta?.titleEnglish || basic.titleEn || basic.titleRu,
          titleRomaji: alMeta?.titleRomaji || basic.originalTitle || basic.titleEn,
          titleRu: basic.titleRu || basic.titleEn,
          // Unique AniList coverImage.extraLarge poster primary!
          posterUrl: alMeta?.posterUrl || basic.posterUrl,
          coverUrl: basic.backdropUrl || alMeta?.bannerImage || '',
          backdropUrl: basic.backdropUrl || alMeta?.bannerImage || '',
          logoUrl: '',
          rating: alMeta?.rating || basic.voteAverage || 7.5,
          year: alMeta?.seasonYear || basic.year,
          synopsis: alMeta?.description || basic.overviewEn || basic.overviewRu || basic.titleRu,
          episodes: String(c.mediaType === 'movie' ? 1 : alMeta?.episodes || basic.episodes || 12),
          computedEpisodes: c.mediaType === 'movie' ? 1 : alMeta?.episodes || basic.episodes || 12,
          genres: alMeta?.genres?.length
            ? alMeta.genres
            : basic.genres.length
              ? basic.genres
              : ['Anime'],
          status: alMeta?.status || basic.status,
          nextAiring: alMeta?.nextAiring || null,
          format: fmt,
          duration: alMeta?.duration || basic.duration || (c.mediaType === 'movie' ? 105 : 24),
          studio: 'AniList',
          _rankScore: c.score + (c.mediaType === 'tv' ? 3000 : 800),
        };
      }),
    );

    const mergedPool = [];
    for (const s of tmdbCardsSettled) {
      if (s.status !== 'fulfilled' || !s.value) continue;
      const card = s.value;
      if (!matchesFormatFilter(card)) continue;
      const dedupKey = card.anilistId
        ? `al:${card.anilistId}`
        : `${card.mediaType}:${card.tmdbId}`;
      if (seenKeys.has(dedupKey)) continue;
      seenKeys.add(dedupKey);
      if (card.anilistId) seenAnilistIds.add(card.anilistId);
      mergedPool.push(card);
    }

    // 3. AniList GraphQL cards (adds Final Season, Season 2/3, No Regrets, Lost Girls, OVAs, Specials & Movies — each with its OWN unique s4.anilist.co poster!)
    const alItems = Array.isArray(alRes?.items) ? alRes.items : [];
    const alChunkSize = 8;
    for (let i = 0; i < Math.min(28, alItems.length); i += alChunkSize) {
      const chunk = alItems.slice(i, i + alChunkSize);
      const settled = await Promise.allSettled(
        chunk.map((al) =>
          buildCardFromAniListItem(al, {
            enrichFull: false,
            fallbackGenre: cleanGenre || null,
            allowAnilistFallbackBackdrop: true,
          }),
        ),
      );
      for (const s of settled) {
        if (s.status !== 'fulfilled' || !s.value) continue;
        const card = s.value;
        if (!matchesFormatFilter(card)) continue;
        if (card.anilistId && seenAnilistIds.has(card.anilistId)) continue;
        const dedupKey = card.anilistId
          ? `al:${card.anilistId}`
          : `${card.mediaType}:${card.tmdbId}`;
        if (seenKeys.has(dedupKey)) continue;
        seenKeys.add(dedupKey);
        if (card.anilistId) seenAnilistIds.add(card.anilistId);
        mergedPool.push({
          ...card,
          _rankScore:
            (card.format === 'TV' ? 2500 : card.format === 'MOVIE' ? 1200 : 800) +
            Number(card.rating || 0) * 100,
        });
      }
    }

    mergedPool.sort((a, b) => Number(b._rankScore || 0) - Number(a._rankScore || 0));
    for (const card of mergedPool.slice(0, limitNum)) {
      const cleanCard = { ...card };
      delete cleanCard._rankScore;
      items.push(cleanCard);
    }
  } else {
    const formatIn =
      normalizedFormat === 'MOVIE'
        ? ['MOVIE']
        : normalizedFormat === 'TV'
          ? ['TV']
          : normalizedFormat === 'OVA'
            ? ['OVA', 'SPECIAL', 'ONA']
            : ['TV', 'MOVIE', 'OVA', 'SPECIAL'];

    const { items: alItems, hasNextPage: alHasNext } = await fetchAniListCatalogPage({
      sort: ['POPULARITY_DESC'],
      genre: cleanGenre || null,
      formatIn,
      search: null,
      seasonYear: year && Number(year) > 1900 ? Number(year) : null,
      page: pageNum,
      perPage: Math.min(40, limitNum + 12),
    });
    hasNextPage = alHasNext;

    const chunkSize = 8;
    for (let i = 0; i < alItems.length && items.length < limitNum; i += chunkSize) {
      const chunk = alItems.slice(i, i + chunkSize);
      const settled = await Promise.allSettled(
        chunk.map((al) =>
          buildCardFromAniListItem(al, {
            enrichFull: false,
            fallbackGenre: cleanGenre || null,
            allowAnilistFallbackBackdrop: true,
          }),
        ),
      );
      for (const s of settled) {
        if (items.length >= limitNum) break;
        if (s.status !== 'fulfilled' || !s.value) continue;
        const card = s.value;
        if (!matchesFormatFilter(card)) continue;
        const dedupKey = card.anilistId
          ? `al:${card.anilistId}`
          : card.tmdbId
            ? `${card.mediaType}:${card.tmdbId}`
            : `id:${card.id}`;
        if (seenKeys.has(dedupKey)) continue;
        seenKeys.add(dedupKey);
        items.push(card);
      }
    }

    if (cleanGenre && !normalizedFormat && !year && items.length < 12) {
      const fallbackRes = await fetchAniListGenreFallback(cleanGenre, {
        page: pageNum,
        perPage: Math.max(30, limitNum),
      });
      for (const card of fallbackRes.items) {
        if (items.length >= limitNum) break;
        const dedupKey = card.anilistId ? `al:${card.anilistId}` : `id:${card.id}`;
        if (seenKeys.has(dedupKey)) continue;
        seenKeys.add(dedupKey);
        items.push(card);
      }
      hasNextPage = hasNextPage || fallbackRes.hasNextPage;
    }
  }

  const result = { items, hasNextPage, page: pageNum };
  if (items.length > 0) {
    searchCache.set(cacheKey, {
      data: result,
      expiresAt: Date.now() + QUERY_CACHE_TTL_MS,
    });
  }
  return result;
}

async function getGenreCatalog({ genre, page = 1, limit = 30 }) {
  const canonicalGenre = normalizeCanonicalGenre(genre);
  if (!canonicalGenre) {
    return { items: [], hasNextPage: false, page: Math.max(1, Number(page) || 1) };
  }
  const pageNum = Math.max(1, Number(page) || 1);
  const limitNum = Math.min(35, Math.max(12, Number(limit) || 30));
  const key = `v2:${canonicalGenre}:${pageNum}:${limitNum}`;
  const hit = genreCache.get(key);
  if (hit && hit.data.items.length > 0 && Date.now() < hit.expiresAt) {
    return hit.data;
  }

  // Fast, direct AniList GraphQL genre query (20-30 anime with posters in ~300-600ms)
  const result = await fetchAniListGenreFallback(canonicalGenre, {
    page: pageNum,
    perPage: limitNum,
  });

  if (result.items.length > 0) {
    genreCache.set(key, {
      data: result,
      expiresAt: Date.now() + QUERY_CACHE_TTL_MS,
    });
  }
  return result;
}

/**
 * Resolves TMDB + Fanart.tv artwork accepting EITHER `anilistId` (primary) OR `tmdbId` (fallback).
 */
async function resolveArtworkByAnyId({
  db,
  mutateDb,
  id,
  mediaType = null,
  seasonNumber = null,
  forceRefresh = false,
}) {
  const cleanId = String(id || '').trim();
  const numId = Number(cleanId);
  if (!Number.isInteger(numId) || numId <= 0) return null;

  // 1. Try treating `id` as AniList ID first (ARM source=anilist + AniList GraphQL)
  const alMedia = await fetchAniListMediaById(numId).catch(() => null);
  if (alMedia) {
    const bridge = await resolveTmdbIdForAniListItem(alMedia).catch(() => null);
    if (bridge && bridge.tmdbId) {
      const resolvedMediaType =
        mediaType || (alMedia.format === 'MOVIE' ? 'movie' : bridge.mediaType || 'tv');
      const resolvedSeason =
        resolvedMediaType === 'movie'
          ? 1
          : seasonNumber && seasonNumber >= 1
            ? seasonNumber
            : bridge.tmdbSeasonNumber || 1;
      const art = await resolveAnimeArtwork({
        db,
        mutateDb,
        animeId: String(bridge.tmdbId),
        mediaType: resolvedMediaType,
        seasonNumber: resolvedSeason,
        forceRefresh,
        lightweight: false,
      });
      if (art && art.hasTmdbArtwork) {
        return {
          ...art,
          animeId: cleanId,
          anilistId: alMedia.anilistId,
          tmdbId: bridge.tmdbId,
        };
      }
    }
  }

  // 2. Fallback: treat `id` directly as TMDB ID
  const fallbackArt = await resolveAnimeArtwork({
    db,
    mutateDb,
    animeId: cleanId,
    mediaType,
    seasonNumber,
    forceRefresh,
    lightweight: false,
  });
  return fallbackArt;
}

/**
 * Full Anime Franchise Detail — Strict 3-Role Architecture:
 *   1) AniList GraphQL (0% images): title, description, rating (averageScore/10), year, genres, nextAiring, `franchiseItems` (TV Seasons + Movies!)
 *   2) TMDB API (100% images ONLY): per-season/per-movie posterUrl (w780), 4K backdropUrl (original), episodeStillItems (w780)
 *   3) Fanart.tv API (100% PNG logos ONLY): logoUrl (hdtvlogo/clearlogo, TMDB logos fallback)
 * Supports BOTH `anilistId` (primary, e.g. 16498) AND legacy `tmdbId` (e.g. 1429).
 */
async function getAnimeCatalogDetail({
  db,
  mutateDb,
  id,
  seasonNumber = null,
  mediaType = null,
  lang = 'kk',
}) {
  const cleanId = String(id || '').trim();
  const numId = Number(cleanId);
  if (!Number.isInteger(numId) || numId <= 0) return null;

  // Path A: Primary AniList ID lookup (`GET /api/animes/:anilistId`)
  const alMedia = await fetchAniListMediaById(numId).catch(() => null);
  if (alMedia) {
    const bridge = await resolveTmdbIdForAniListItem(alMedia).catch(() => null);
    if (bridge && bridge.tmdbId) {
      const targetMediaType =
        mediaType || (alMedia.format === 'MOVIE' ? 'movie' : bridge.mediaType || 'tv');

      // Walk AniList `relations` graph for full franchise (chronological TV Seasons + related Movies)
      const franchiseItems = await buildFranchiseItems(alMedia.anilistId).catch(() => []);

      // Determine exact TMDB season number for this AniList entry
      let targetSeason = 1;
      if (targetMediaType !== 'movie') {
        if (seasonNumber && Number(seasonNumber) >= 1) {
          targetSeason = Number(seasonNumber);
        } else if (bridge.tmdbSeasonNumber && bridge.tmdbSeasonNumber >= 1) {
          targetSeason = bridge.tmdbSeasonNumber;
        } else {
          const matchedSeason = franchiseItems.find(
            (f) => f.type === 'SEASON' && f.anilistId === alMedia.anilistId,
          );
          if (matchedSeason && matchedSeason.seasonNumber >= 1) {
            targetSeason = matchedSeason.seasonNumber;
          }
        }
      }

      const artwork = await resolveAnimeArtwork({
        db,
        mutateDb,
        animeId: String(bridge.tmdbId),
        mediaType: targetMediaType,
        seasonNumber: targetSeason,
        lightweight: false,
      });

      if (artwork && artwork.hasTmdbArtwork) {
        const displayTitle = alMedia.titleEnglish || alMedia.titleRomaji || `Anime #${alMedia.anilistId}`;
        const rating =
          alMedia.rating && alMedia.rating > 0
            ? alMedia.rating
            : artwork.rating > 0
              ? artwork.rating
              : 8.0;
        const epCount =
          targetMediaType === 'movie'
            ? 1
            : alMedia.episodes || artwork.episodeCount || 12;

        // Ensure episodeStillItems length respects AniList's season episode count when split-cour
        let epStillItems = Array.isArray(artwork.episodeStillItems)
          ? artwork.episodeStillItems.slice()
          : [];
        if (targetMediaType === 'movie') {
          epStillItems = [
            {
              episodeNumber: 1,
              title: '1-серия • Толық фильм',
              stillUrl: artwork.backdropUrl || artwork.posterUrl,
              overview: alMedia.description || '',
              runtime: alMedia.duration || 105,
              voteAverage: rating,
            },
          ];
        } else if (epStillItems.length === 0 && epCount > 0) {
          epStillItems = Array.from({ length: epCount }, (_, idx) => ({
            episodeNumber: idx + 1,
            title: `${idx + 1}-серия`,
            stillUrl: artwork.backdropUrl,
            overview: '',
            runtime: alMedia.duration || 24,
            voteAverage: rating,
          }));
        }

        const activeFranchiseEntry = franchiseItems.find(
          (f) => f.anilistId === alMedia.anilistId,
        );
        const [loc, extras] = await Promise.all([
          resolveDetailLocalization({
            lang,
            englishTitle: alMedia.titleEnglish || displayTitle,
            romajiTitle: alMedia.titleRomaji || displayTitle,
            tmdbTitleRu: artwork.titleRu || '',
            tmdbOverviewRu: artwork.overviewRu || artwork.seasonOverview || '',
            englishSynopsis: alMedia.description || artwork.overviewEn || displayTitle,
            malId: alMedia.idMal || null,
          }),
          localizeDetailExtrasForKk({
            lang,
            animeId: String(alMedia.anilistId),
            epStillItems,
            franchiseItems,
            seasons: artwork.seasons || [],
          }),
        ]);
        epStillItems = extras.epStillItems;
        const localizedFranchiseItems = extras.franchiseItems;
        const localizedSeasons = extras.seasons;

        return {
          id: String(alMedia.anilistId),
          anilistId: alMedia.anilistId,
          idMal: alMedia.idMal || null,
          tmdbId: bridge.tmdbId,
          tvdbId: artwork.tvdbId,
          mediaType: targetMediaType,
          // Role 1: AniList metadata (NEVER overwritten!)
          title: displayTitle,
          englishTitle: alMedia.titleEnglish || displayTitle,
          romajiTitle: alMedia.titleRomaji || displayTitle,
          titleEn: alMedia.titleEnglish || displayTitle,
          titleRomaji: alMedia.titleRomaji || displayTitle,
          // Display-only localized fields (ru / kk)
          titleRu: loc.titleRu,
          ...(loc.titleKk ? { titleKk: loc.titleKk } : {}),
          descriptionRu: loc.descriptionRu,
          ...(loc.descriptionKk ? { descriptionKk: loc.descriptionKk } : {}),
          displayTitle: loc.displayTitle,
          displayDescription: loc.displayDescription,
          rating,
          anilistRating: alMedia.rating || null,
          year: alMedia.seasonYear || '',
          synopsis: alMedia.description || displayTitle,
          episodes: String(epCount),
          computedEpisodes: epCount,
          genres: alMedia.genres.length > 0 ? alMedia.genres : ['Anime'],
          status: alMedia.nextAiring ? 'RELEASING' : alMedia.status || 'FINISHED',
          nextAiring: alMedia.nextAiring || null,
          format: alMedia.format || (targetMediaType === 'movie' ? 'MOVIE' : 'TV'),
          duration: alMedia.duration || (targetMediaType === 'movie' ? 105 : 24),
          // Role 2: Unique AniList coverImage.extraLarge poster + 100% TMDB 4K original backdrop (AniList bannerImage fallback ONLY if TMDB missing)
          posterUrl: alMedia.posterUrl || artwork.posterUrl,
          coverUrl: artwork.backdropUrl || alMedia.bannerImage || alMedia.posterUrl || '',
          backdropUrl: artwork.backdropUrl || alMedia.bannerImage || alMedia.posterUrl || '',
          backdrops: artwork.backdrops || [],
          episodeStillItems: epStillItems,
          episodeStills: epStillItems.map((e) => e.stillUrl).filter(Boolean),
          // Role 3: 100% Fanart.tv PNG logo (TMDB logos fallback)
          logoUrl: artwork.logoUrl,
          // Franchise (TV Seasons + Related Movies)
          seasonNumber: activeFranchiseEntry?.seasonNumber || targetSeason,
          seasonName: activeFranchiseEntry?.title || displayTitle,
          franchiseItems: localizedFranchiseItems,
          seasons: localizedSeasons,
          studio: 'AniList',
        };
      }
    }

    // Rare standalone OVA/Special not present on TMDB: still open cleanly using AniList coverImage + bannerImage fallback!
    if (alMedia.posterUrl) {
      const franchiseItems = await buildFranchiseItems(alMedia.anilistId).catch(() => []);
      const displayTitle = alMedia.titleEnglish || alMedia.titleRomaji || `Anime #${alMedia.anilistId}`;
      const fallbackBg = alMedia.bannerImage || alMedia.posterUrl;
      const epCount = alMedia.format === 'MOVIE' ? 1 : alMedia.episodes || 1;
      const epItems = Array.from({ length: epCount }, (_, idx) => ({
        episodeNumber: idx + 1,
        title: alMedia.format === 'MOVIE' ? '1-серия • Толық фильм' : `${idx + 1}-серия`,
        stillUrl: fallbackBg,
        overview: '',
        runtime: alMedia.duration || 24,
        voteAverage: alMedia.rating || 7.5,
      }));
      const loc = await resolveDetailLocalization({
        lang,
        englishTitle: alMedia.titleEnglish || displayTitle,
        romajiTitle: alMedia.titleRomaji || displayTitle,
        tmdbTitleRu: '',
        tmdbOverviewRu: '',
        englishSynopsis: alMedia.description || displayTitle,
        malId: alMedia.idMal || null,
      });
      return {
        id: String(alMedia.anilistId),
        anilistId: alMedia.anilistId,
        idMal: alMedia.idMal || null,
        tmdbId: null,
        tvdbId: null,
        mediaType: alMedia.format === 'MOVIE' ? 'movie' : 'tv',
        title: displayTitle,
        englishTitle: alMedia.titleEnglish || displayTitle,
        romajiTitle: alMedia.titleRomaji || displayTitle,
        titleEn: alMedia.titleEnglish || displayTitle,
        titleRomaji: alMedia.titleRomaji || displayTitle,
        titleRu: loc.titleRu,
        ...(loc.titleKk ? { titleKk: loc.titleKk } : {}),
        descriptionRu: loc.descriptionRu,
        ...(loc.descriptionKk ? { descriptionKk: loc.descriptionKk } : {}),
        displayTitle: loc.displayTitle,
        displayDescription: loc.displayDescription,
        rating: alMedia.rating || 7.5,
        anilistRating: alMedia.rating || null,
        year: alMedia.seasonYear || '',
        synopsis: alMedia.description || displayTitle,
        episodes: String(epCount),
        computedEpisodes: epCount,
        genres: alMedia.genres.length > 0 ? alMedia.genres : ['Anime'],
        status: alMedia.nextAiring ? 'RELEASING' : alMedia.status || 'FINISHED',
        nextAiring: alMedia.nextAiring || null,
        format: alMedia.format || 'OVA',
        duration: alMedia.duration || 24,
        posterUrl: alMedia.posterUrl,
        coverUrl: fallbackBg,
        backdropUrl: fallbackBg,
        backdrops: fallbackBg ? [fallbackBg] : [],
        episodeStillItems: epItems,
        episodeStills: epItems.map((e) => e.stillUrl),
        logoUrl: '',
        seasonNumber: 1,
        seasonName: displayTitle,
        franchiseItems,
        seasons: [],
        studio: 'AniList',
      };
    }
  }

  // Path B: Backward-compatible TMDB ID lookup (e.g. old bookmarks passing tmdbId like 1429 or 46298)
  const artwork = await resolveAnimeArtwork({
    db,
    mutateDb,
    animeId: cleanId,
    mediaType,
    seasonNumber: seasonNumber || 1,
    lightweight: false,
  });
  if (!artwork || !artwork.tmdbId) return null;

  const meta = await fetchShowMeta({
    tmdbId: artwork.tmdbId,
    mediaType: artwork.mediaType,
    skipFanart: false,
  });

  const displayEn = meta?.titleEn || `Anime #${artwork.tmdbId}`;
  const alMeta = await fetchAniListMetaForTmdb(artwork.tmdbId, {
    titleHint: displayEn,
    mediaType: artwork.mediaType,
  }).catch(() => null);

  const franchiseItems = alMeta?.anilistId
    ? await buildFranchiseItems(alMeta.anilistId).catch(() => [])
    : [];

  const titleFinal = alMeta?.titleEnglish || alMeta?.titleRomaji || displayEn;
  const rating =
    alMeta?.rating && alMeta.rating > 0
      ? alMeta.rating
      : artwork.rating > 0
        ? artwork.rating
        : 8.0;

  const loc = await resolveDetailLocalization({
    lang,
    englishTitle: alMeta?.titleEnglish || titleFinal,
    romajiTitle: alMeta?.titleRomaji || meta?.originalTitle || titleFinal,
    tmdbTitleRu: meta?.titleRu || '',
    tmdbOverviewRu: meta?.overviewRu || artwork.seasonOverview || '',
    englishSynopsis: alMeta?.description || meta?.overviewEn || titleFinal,
    malId: alMeta?.idMal || null,
  });

  return {
    id: String(alMeta?.anilistId || artwork.tmdbId),
    anilistId: alMeta?.anilistId || null,
    idMal: alMeta?.idMal || null,
    tmdbId: artwork.tmdbId,
    tvdbId: artwork.tvdbId,
    mediaType: artwork.mediaType,
    title: titleFinal,
    englishTitle: alMeta?.titleEnglish || titleFinal,
    romajiTitle: alMeta?.titleRomaji || meta?.originalTitle || titleFinal,
    titleEn: alMeta?.titleEnglish || titleFinal,
    titleRomaji: alMeta?.titleRomaji || meta?.originalTitle || titleFinal,
    titleRu: loc.titleRu,
    ...(loc.titleKk ? { titleKk: loc.titleKk } : {}),
    descriptionRu: loc.descriptionRu,
    ...(loc.descriptionKk ? { descriptionKk: loc.descriptionKk } : {}),
    displayTitle: loc.displayTitle,
    displayDescription: loc.displayDescription,
    posterUrl: alMeta?.posterUrl || artwork.posterUrl,
    coverUrl: artwork.backdropUrl || alMeta?.bannerImage || alMeta?.posterUrl || '',
    backdropUrl: artwork.backdropUrl || alMeta?.bannerImage || alMeta?.posterUrl || '',
    logoUrl: artwork.logoUrl,
    rating,
    anilistRating: alMeta?.rating || null,
    year: alMeta?.seasonYear || String(meta?.firstAirDate || '').slice(0, 4),
    synopsis: alMeta?.description || meta?.overviewEn || titleFinal,
    episodes: String(alMeta?.episodes || artwork.episodeCount || 1),
    computedEpisodes: alMeta?.episodes || artwork.episodeCount || 1,
    seasonNumber: artwork.seasonNumber,
    seasonName: artwork.seasonName,
    franchiseItems,
    seasons: artwork.seasons || [],
    episodeStillItems: artwork.episodeStillItems || [],
    episodeStills: artwork.episodeStills || [],
    backdrops: artwork.backdrops || [],
    genres: alMeta?.genres?.length ? alMeta.genres : meta?.genres || ['Anime'],
    status: alMeta?.nextAiring
      ? 'RELEASING'
      : alMeta?.status || mapTmdbStatus(meta?.status),
    nextAiring: alMeta?.nextAiring || null,
    format: artwork.mediaType === 'movie' ? 'MOVIE' : 'TV',
    duration: alMeta?.duration || meta?.episodeRunTime || 24,
    studio: 'AniList',
  };
}

module.exports = {
  HOME_GENRE_CONFIGS,
  normalizeCanonicalGenre,
  fetchAniListGenreFallback,
  getHomeCatalog,
  searchCatalog,
  getGenreCatalog,
  getAnimeCatalogDetail,
  resolveArtworkByAnyId,
};
