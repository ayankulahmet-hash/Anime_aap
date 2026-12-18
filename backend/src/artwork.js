'use strict';

const TMDB_BASE = 'https://api.themoviedb.org/3';
const TMDB_IMG_PREFIX = 'https://image.tmdb.org/t/p/';
const TMDB_IMG_ORIGINAL = 'https://image.tmdb.org/t/p/original';
const TMDB_IMG_W1280 = 'https://image.tmdb.org/t/p/w1280';
const TMDB_IMG_W500 = 'https://image.tmdb.org/t/p/w500';
const TMDB_IMG_W342 = 'https://image.tmdb.org/t/p/w342';
const FANART_TV_BASE = 'https://webservice.fanart.tv/v3/tv';
const FANART_MOVIE_BASE = 'https://webservice.fanart.tv/v3/movies';
const CACHE_SCHEMA_VERSION = 14;

function _normalizeCleanTitle(raw) {
  return String(raw || '')
    .toLowerCase()
    .replace(/\b(season\s*\d+|part\s*\d+|cour\s*\d+|\d+(st|nd|rd|th)\s*season|final\s*season|the\s*final|movie\s*\d*)\b/gi, ' ')
    .replace(/[^a-z0-9\u0400-\u04ff\u3040-\u30ff\u4e00-\u9fff]+/gi, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

function _titleSimilarity(a, b) {
  const ca = _normalizeCleanTitle(a);
  const cb = _normalizeCleanTitle(b);
  if (!ca || !cb) return 0;
  if (ca === cb || ca.includes(cb) || cb.includes(ca)) return 1.0;
  const ta = new Set(ca.split(' ').filter((t) => t.length >= 2));
  const tb = new Set(cb.split(' ').filter((t) => t.length >= 2));
  if (ta.size === 0 || tb.size === 0) return 0;
  let shared = 0;
  for (const t of ta) {
    if (tb.has(t)) shared++;
  }
  return shared / Math.min(ta.size, tb.size);
}

/**
 * Strict Anime Validation Guard for ANY TMDB /tv/{id}, /movie/{id}, or /search result:
 *   1) genres / genre_ids MUST include 16 (Animation)
 *   2) Country/Language MUST match AniList countryOfOrigin (JP/ja default; CN/zh; KR/ko)
 *   3) Format MUST match ('movie' for MOVIE, 'tv' for TV/TV_SHORT/OVA/ONA/SPECIAL)
 *   4) Year check (first_air_date / release_date vs seasonYear)
 *   5) Optional cleaned title similarity check (for TMDB search candidates)
 */
function isValidAnimeMatch(anilistMedia, tmdbData, tmdbType = 'tv', { requireTitleMatch = false } = {}) {
  if (!tmdbData || typeof tmdbData !== 'object') return false;

  // 1. Animation genre (16) is mandatory
  const genreIds = Array.isArray(tmdbData.genres)
    ? tmdbData.genres.map((g) => Number(g?.id))
    : Array.isArray(tmdbData.genre_ids)
      ? tmdbData.genre_ids.map((id) => Number(id))
      : [];
  if (!genreIds.includes(16)) return false;

  // 2. Country / Language check aligned with AniList countryOfOrigin
  const origin = String(anilistMedia?.countryOfOrigin || 'JP').toUpperCase();
  const origLang = String(tmdbData.original_language || '').toLowerCase();
  const originCountries = Array.isArray(tmdbData.origin_country)
    ? tmdbData.origin_country.map((c) => String(c).toUpperCase())
    : [];
  const prodCountries = Array.isArray(tmdbData.production_countries)
    ? tmdbData.production_countries.map((c) => String(c?.iso_3166_1 || '').toUpperCase())
    : [];
  const allCountries = new Set([...originCountries, ...prodCountries]);

  if (origin === 'CN') {
    if (!(origLang === 'zh' || allCountries.has('CN') || allCountries.has('TW') || allCountries.has('HK'))) {
      return false;
    }
  } else if (origin === 'KR') {
    if (!(origLang === 'ko' || allCountries.has('KR'))) {
      return false;
    }
  } else {
    if (!(origLang === 'ja' || allCountries.has('JP'))) {
      return false;
    }
  }

  // 3. Format check
  const alFormat = String(anilistMedia?.format || '').toUpperCase();
  if (alFormat === 'MOVIE' && tmdbType !== 'movie') return false;
  if (alFormat && alFormat !== 'MOVIE' && tmdbType === 'movie') return false;

  // 4. Year check
  const alYear = Number(anilistMedia?.seasonYear || anilistMedia?.year || 0);
  const rawDate = String(tmdbData.first_air_date || tmdbData.release_date || '').trim();
  const tmdbYear = rawDate.length >= 4 ? Number(rawDate.slice(0, 4)) : 0;
  if (alYear > 1950 && tmdbYear > 1950) {
    if (tmdbType === 'movie') {
      if (Math.abs(tmdbYear - alYear) > 2) return false;
    } else {
      // Multi-season TV series start year can be <= seasonYear (+2 tolerance)
      if (tmdbYear > alYear + 2) return false;
    }
  }

  // 5. Cleaned title similarity check (mandatory for search results)
  if (requireTitleMatch && anilistMedia) {
    const alTitles = [
      anilistMedia.titleEnglish,
      anilistMedia.titleRomaji,
      anilistMedia.englishTitle,
      anilistMedia.romajiTitle,
      anilistMedia.title,
    ].filter(Boolean);
    const tmdbTitles = [
      tmdbData.name,
      tmdbData.title,
      tmdbData.original_name,
      tmdbData.original_title,
    ].filter(Boolean);
    if (alTitles.length > 0 && tmdbTitles.length > 0) {
      let bestSim = 0;
      for (const a of alTitles) {
        for (const b of tmdbTitles) {
          bestSim = Math.max(bestSim, _titleSimilarity(a, b));
        }
      }
      if (bestSim < 0.35) return false;
    }
  }

  return true;
}

/**
 * Legacy alias for backward compatibility.
 */
function isJapaneseTmdbMedia(detailsData) {
  return isValidAnimeMatch({ countryOfOrigin: 'JP' }, detailsData, 'tv', { requireTitleMatch: false });
}

// Fast 0ms RAM caches keyed strictly by tmdbId + seasonNumber
const showMetaRamCache = new Map();
const artworkRamCache = new Map();
const inFlightRequests = new Map();

function isValidTmdbId(value) {
  const s = String(value ?? '').trim();
  return /^[1-9]\d*$/.test(s);
}

function getTmdbApiKey() {
  return (process.env.TMDB_API_KEY || '').trim();
}

function getFanartApiKey() {
  return (process.env.FANART_API_KEY || '').trim();
}

function isTmdbImageUrl(url) {
  if (typeof url !== 'string') return false;
  const trimmed = url.trim();
  return (
    trimmed.startsWith(TMDB_IMG_PREFIX) &&
    trimmed.length > TMDB_IMG_PREFIX.length + 5
  );
}

function isFanartImageUrl(url) {
  if (typeof url !== 'string') return false;
  const trimmed = url.trim().toLowerCase();
  return trimmed.startsWith('https://assets.fanart.tv/') || trimmed.includes('fanart.tv/');
}

function isOfficialTmdbOrFanartUrl(url) {
  return isTmdbImageUrl(url) || isFanartImageUrl(url);
}

function ensureTmdbUrl(url) {
  return isTmdbImageUrl(url) ? url.trim() : '';
}

function ensureOfficialUrl(url) {
  return isOfficialTmdbOrFanartUrl(url) ? url.trim() : '';
}

function isValidCacheEntry(entry, { needFull = false } = {}) {
  if (!entry || typeof entry !== 'object') return false;
  if (entry.cacheSchemaVersion !== CACHE_SCHEMA_VERSION) return false;
  if (!entry.tmdbId) return false;
  // Strictly TMDB for both backdropUrl and posterUrl (NEVER Fanart.tv for wallpapers!)
  if (!isTmdbImageUrl(entry.backdropUrl) || !isTmdbImageUrl(entry.posterUrl)) {
    return false;
  }
  if (entry.logoUrl && !isOfficialTmdbOrFanartUrl(entry.logoUrl)) {
    return false;
  }
  if (needFull && entry.fullResolved !== true) return false;
  if (
    needFull &&
    entry.mediaType === 'tv' &&
    (!Array.isArray(entry.seasons) || entry.seasons.length === 0)
  ) {
    return false;
  }
  return true;
}

function cleanSeasonDisplayName(rawName, seasonNumber) {
  const s = String(rawName || '')
    .replace(/\s+/g, ' ')
    .trim();
  if (!s) return `Season ${seasonNumber}`;
  return s;
}

async function fetchJsonWithTimeout(url, timeoutMs = 6000, retries = 2) {
  for (let attempt = 0; attempt <= retries; attempt += 1) {
    const signal =
      typeof AbortSignal !== 'undefined' && typeof AbortSignal.timeout === 'function'
        ? AbortSignal.timeout(timeoutMs)
        : (() => {
            const c = new AbortController();
            const t = setTimeout(() => c.abort(), timeoutMs);
            if (typeof t.unref === 'function') t.unref();
            return c.signal;
          })();

    try {
      const res = await fetch(url, {
        method: 'GET',
        headers: { Accept: 'application/json' },
        signal,
      });
      if (res.status === 404) return null;
      if (res.ok) return await res.json();
      if (res.status < 500 && res.status !== 429) return null;
    } catch (_) {
      // retry transient socket/timeout errors
    }
    if (attempt < retries) {
      await new Promise((r) => setTimeout(r, 300 * (attempt + 1)));
    }
  }
  return null;
}

/**
 * Primary transparent PNG logo from Fanart.tv (hdtvlogo / clearlogo, en -> ja priority).
 */
function pickFanartLogo(fanartData) {
  if (!fanartData || typeof fanartData !== 'object') return '';
  const pools = [
    Array.isArray(fanartData.hdtvlogo) ? fanartData.hdtvlogo : [],
    Array.isArray(fanartData.hdmovielogo) ? fanartData.hdmovielogo : [],
    Array.isArray(fanartData.clearlogo) ? fanartData.clearlogo : [],
    Array.isArray(fanartData.movielogo) ? fanartData.movielogo : [],
  ];

  // Pass 1: English ('en')
  for (const list of pools) {
    const enItems = list
      .filter(
        (item) =>
          item &&
          typeof item.url === 'string' &&
          item.url.trim() &&
          String(item.lang || '').toLowerCase() === 'en',
      )
      .sort((a, b) => Number(b.likes || 0) - Number(a.likes || 0));
    if (enItems.length > 0) {
      return ensureOfficialUrl(enItems[0].url.trim());
    }
  }

  // Pass 2: Japanese ('ja'/'jp') -> language-less -> any
  const langRank = (lang) => {
    const l = String(lang || '').toLowerCase();
    if (l === 'ja' || l === 'jp') return 3;
    if (l === '' || l === '00') return 2;
    return 1;
  };

  for (const list of pools) {
    const valid = list
      .filter((item) => item && typeof item.url === 'string' && item.url.trim())
      .sort((a, b) => {
        const diff = langRank(b.lang) - langRank(a.lang);
        if (diff !== 0) return diff;
        return Number(b.likes || 0) - Number(a.likes || 0);
      });
    if (valid.length > 0) {
      return ensureOfficialUrl(valid[0].url.trim());
    }
  }

  return '';
}

/**
 * Fallback transparent PNG logo from TMDB /images?include_image_language=null,en,ja (`original`).
 */
function pickTmdbLogo(imgData) {
  const logos = Array.isArray(imgData?.logos) ? imgData.logos : [];
  const pngs = logos.filter(
    (l) =>
      l &&
      typeof l.file_path === 'string' &&
      l.file_path.trim().startsWith('/') &&
      !l.file_path.toLowerCase().endsWith('.svg'),
  );
  if (pngs.length === 0) return '';

  const langRank = (iso) => {
    const l = String(iso || '').toLowerCase();
    if (l === 'en') return 3;
    if (l === 'ja') return 2;
    if (!l || l === 'null') return 1;
    return 0;
  };

  pngs.sort((a, b) => {
    const lr = langRank(b.iso_639_1) - langRank(a.iso_639_1);
    if (lr !== 0) return lr;
    const vr = Number(b.vote_average || 0) - Number(a.vote_average || 0);
    if (vr !== 0) return vr;
    return Number(b.width || 0) - Number(a.width || 0);
  });

  return ensureTmdbUrl(`${TMDB_IMG_W500}${pngs[0].file_path}`);
}

/**
 * Strictly TMDB HD/4K wallpapers (ZERO Fanart.tv backdrops, NEVER episode.still_path):
 *   - Index 0 (Season 1 / default): ALWAYS the official primary `tv.backdrop_path`
 *     (`https://image.tmdb.org/t/p/original{backdrop_path}`) from GET /3/tv/{tmdbId}!
 *   - Index 1..N (Season 2+): TMDB `/images?include_image_language=null,en,ja` `backdrops`
 *     with textless (`iso_639_1 === null`) and `width >= 1920` (4K 3840px first) prioritized!
 */
function buildClean4kWallpapers(detailsRu, detailsEn, imgData) {
  const rawBackdrops = Array.isArray(imgData?.backdrops) ? imgData.backdrops : [];
  const valid = rawBackdrops.filter(
    (b) => b && typeof b.file_path === 'string' && b.file_path.trim().startsWith('/'),
  );

  const primaryBackdropPath = String(
    detailsRu?.backdrop_path || detailsEn?.backdrop_path || '',
  ).trim();

  const by4kThenVotesDesc = (a, b) => {
    const a4k = Number(a.width || 0) >= 3840 ? 1 : 0;
    const b4k = Number(b.width || 0) >= 3840 ? 1 : 0;
    if (b4k !== a4k) return b4k - a4k;
    const wDiff = Number(b.width || 0) - Number(a.width || 0);
    if (wDiff !== 0) return wDiff;
    const cDiff = Number(b.vote_count || 0) - Number(a.vote_count || 0);
    if (cDiff !== 0) return cDiff;
    return Number(b.vote_average || 0) - Number(a.vote_average || 0);
  };

  const tier1Textless4kHd = valid
    .filter(
      (b) =>
        (b.iso_639_1 === null || b.iso_639_1 === '') && Number(b.width || 0) >= 1920,
    )
    .sort(by4kThenVotesDesc);

  const tier2Other4kHd = valid
    .filter(
      (b) =>
        b.iso_639_1 !== null && b.iso_639_1 !== '' && Number(b.width || 0) >= 1920,
    )
    .sort(by4kThenVotesDesc);

  const tier3TextlessOther = valid
    .filter(
      (b) =>
        (b.iso_639_1 === null || b.iso_639_1 === '') && Number(b.width || 0) < 1920,
    )
    .sort(by4kThenVotesDesc);

  const tier4Remaining = valid
    .filter(
      (b) =>
        b.iso_639_1 !== null && b.iso_639_1 !== '' && Number(b.width || 0) < 1920,
    )
    .sort(by4kThenVotesDesc);

  const ordered = [];
  const seenUrl = new Set();
  const pushItem = (entry) => {
    if (!entry || !entry.url || !isTmdbImageUrl(entry.url) || seenUrl.has(entry.url)) return;
    seenUrl.add(entry.url);
    ordered.push(entry);
  };

  // Index 0 (Season 1 / Hero / Main page): official TMDB primary backdrop_path in fast w1280
  if (primaryBackdropPath.startsWith('/')) {
    const matched = valid.find((b) => b.file_path === primaryBackdropPath);
    pushItem({
      url: `${TMDB_IMG_W1280}${primaryBackdropPath}`,
      originalUrl: `${TMDB_IMG_ORIGINAL}${primaryBackdropPath}`,
      iso_639_1: matched ? matched.iso_639_1 || null : null,
      width: Number(matched?.width || 1920),
      source: 'tmdb_primary',
    });
  }

  // Index 1..N (Season 2+): textless HD TMDB backdrops in w1280
  for (const b of tier1Textless4kHd) {
    pushItem({
      url: `${TMDB_IMG_W1280}${b.file_path}`,
      originalUrl: `${TMDB_IMG_ORIGINAL}${b.file_path}`,
      iso_639_1: null,
      width: Number(b.width || 0),
      source: 'tmdb',
    });
  }
  for (const b of tier2Other4kHd) {
    pushItem({
      url: `${TMDB_IMG_W1280}${b.file_path}`,
      originalUrl: `${TMDB_IMG_ORIGINAL}${b.file_path}`,
      iso_639_1: b.iso_639_1 || null,
      width: Number(b.width || 0),
      source: 'tmdb',
    });
  }
  for (const b of tier3TextlessOther) {
    pushItem({
      url: `${TMDB_IMG_W1280}${b.file_path}`,
      originalUrl: `${TMDB_IMG_ORIGINAL}${b.file_path}`,
      iso_639_1: null,
      width: Number(b.width || 0),
      source: 'tmdb',
    });
  }
  for (const b of tier4Remaining) {
    pushItem({
      url: `${TMDB_IMG_W1280}${b.file_path}`,
      originalUrl: `${TMDB_IMG_ORIGINAL}${b.file_path}`,
      iso_639_1: b.iso_639_1 || null,
      width: Number(b.width || 0),
      source: 'tmdb',
    });
  }

  return ordered;
}

function emptyArtworkResponse(cleanId, rating = 0, seasonNumber = 1) {
  return {
    animeId: cleanId,
    tmdbId: null,
    tvdbId: null,
    mediaType: 'tv',
    seasonNumber,
    seasonName: '',
    seasonOverview: '',
    episodeCount: 0,
    seasons: [],
    backdrops: [],
    backdropIso639: null,
    backdropWidth: 0,
    tmdbConfirmed: false,
    hasTmdbArtwork: false,
    logoUrl: '',
    backdropUrl: '',
    backdropW1280Url: '',
    posterUrl: '',
    posterW780Url: '',
    rating: Number(rating || 0),
    episodeStills: [],
    episodeStillItems: [],
  };
}

/**
 * Fetches and caches TMDB + Fanart.tv show/movie metadata directly by tmdbId:
 * - Official TV seasons (season_number >= 1 && episode_count > 0)
 * - Clean textless 4K wallpapers (TMDB backdrops iso_639_1 === null + Fanart.tv showbackground)
 * - Transparent PNG logo (Fanart.tv primary + TMDB logos fallback)
 */
async function fetchShowMeta({
  tmdbId,
  mediaType = 'tv',
  forceRefresh = false,
  skipFanart = false,
}) {
  const tmdbKey = getTmdbApiKey();
  const fanartKey = getFanartApiKey();
  const numId = Number(tmdbId || 0);
  if (!tmdbKey || !Number.isInteger(numId) || numId <= 0) return null;

  const mType = mediaType === 'movie' ? 'movie' : 'tv';
  const metaKey = `${mType}:${numId}`;
  if (!forceRefresh) {
    const hit = showMetaRamCache.get(metaKey);
    if (hit && Date.now() < hit.expiresAt && (skipFanart || hit.hasFanartChecked)) {
      return hit.data;
    }
  }

  const detailsRuUrl = `${TMDB_BASE}/${mType}/${numId}?api_key=${encodeURIComponent(
    tmdbKey,
  )}&language=ru-RU`;
  const detailsEnUrl = `${TMDB_BASE}/${mType}/${numId}?api_key=${encodeURIComponent(
    tmdbKey,
  )}&language=en-US`;
  const imgUrl = `${TMDB_BASE}/${mType}/${numId}/images?api_key=${encodeURIComponent(
    tmdbKey,
  )}&include_image_language=null,en,ja`;
  const extUrl =
    mType === 'tv' && !skipFanart
      ? `${TMDB_BASE}/tv/${numId}/external_ids?api_key=${encodeURIComponent(tmdbKey)}`
      : null;
  const movieFanartUrl =
    mType === 'movie' && !skipFanart && fanartKey
      ? `${FANART_MOVIE_BASE}/${numId}?api_key=${encodeURIComponent(fanartKey)}`
      : null;

  const [ruSettled, enSettled, imgSettled, extSettled, movieFanartSettled] =
    await Promise.allSettled([
      fetchJsonWithTimeout(detailsRuUrl, 6000, 2),
      fetchJsonWithTimeout(detailsEnUrl, 6000, 2),
      fetchJsonWithTimeout(imgUrl, 6000, 2),
      extUrl ? fetchJsonWithTimeout(extUrl, 5000, 1) : Promise.resolve(null),
      movieFanartUrl ? fetchJsonWithTimeout(movieFanartUrl, 5500, 1) : Promise.resolve(null),
    ]);

  const detailsRu = ruSettled.status === 'fulfilled' ? ruSettled.value : null;
  const detailsEn = enSettled.status === 'fulfilled' ? enSettled.value : null;
  const detailsData = detailsRu || detailsEn;
  const imgData = imgSettled.status === 'fulfilled' ? imgSettled.value : null;
  const extData = extSettled.status === 'fulfilled' ? extSettled.value : null;
  let fanartData = movieFanartSettled.status === 'fulfilled' ? movieFanartSettled.value : null;

  // Require real TMDB details AND strict Japanese Animation Guard (genre 16 + JP/ja)
  if (!detailsData) return null;
  if (!isJapaneseTmdbMedia(detailsEn || detailsRu)) return null;

  const tvdbId = Number(extData?.tvdb_id || 0) || null;
  if (!skipFanart && fanartKey && mType === 'tv' && tvdbId && !fanartData) {
    fanartData = await fetchJsonWithTimeout(
      `${FANART_TV_BASE}/${tvdbId}?api_key=${encodeURIComponent(fanartKey)}`,
      4500,
    );
  }

  const cleanWallpapers = buildClean4kWallpapers(detailsRu, detailsEn, imgData);
  const wallpaperUrls = cleanWallpapers.map((w) => w.url);
  // Fanart.tv is used ONLY for transparent PNG logos (hdtvlogo / clearlogo), NEVER for backdrops!
  const fanartLogo = pickFanartLogo(fanartData);
  const logoUrl = fanartLogo || pickTmdbLogo(imgData);

  const rawPosters = Array.isArray(imgData?.posters) ? imgData.posters : [];
  const firstImgPoster = rawPosters.find((p) => p?.file_path)?.file_path || '';
  // Official primary poster directly from GET /3/tv/{tmdb_id}?language=ru-RU (fallback en-US)
  const seriesPosterPath =
    detailsRu?.poster_path || detailsEn?.poster_path || firstImgPoster || '';
  const seriesPosterUrl = seriesPosterPath
    ? ensureTmdbUrl(`${TMDB_IMG_W500}${seriesPosterPath}`)
    : '';
  const seriesPosterThumbUrl = seriesPosterPath
    ? ensureTmdbUrl(`${TMDB_IMG_W342}${seriesPosterPath}`)
    : '';

  // Clean TMDB official TV seasons ONLY (season_number >= 1 && episode_count > 0)
  const rawSeasonsRu = Array.isArray(detailsRu?.seasons) ? detailsRu.seasons : [];
  const rawSeasonsEn = Array.isArray(detailsEn?.seasons) ? detailsEn.seasons : [];
  const enSeasonByNum = new Map();
  for (const s of rawSeasonsEn) {
    if (s && Number.isInteger(s.season_number)) {
      enSeasonByNum.set(s.season_number, s);
    }
  }

  const baseSeasons = rawSeasonsRu.length > 0 ? rawSeasonsRu : rawSeasonsEn;
  const officialSeasons = [];
  if (mType === 'tv') {
    const filtered = baseSeasons
      .filter((s) => s && Number(s.season_number) >= 1 && Number(s.episode_count) > 0)
      .sort((a, b) => Number(a.season_number) - Number(b.season_number));

    for (const s of filtered) {
      const sNum = Number(s.season_number);
      const enS = enSeasonByNum.get(sNum);
      const rawName = String(enS?.name || s.name || '').trim();
      // Season 1 uses primary official tv.poster_path; Season 2+ uses season.poster_path (fallback tv.poster_path)
      const sPosterPath =
        sNum === 1
          ? seriesPosterPath || s.poster_path || enS?.poster_path || ''
          : s.poster_path || enS?.poster_path || seriesPosterPath || '';
      const sPosterUrl = sPosterPath
        ? ensureTmdbUrl(`${TMDB_IMG_W500}${sPosterPath}`)
        : seriesPosterUrl;
      const sPosterThumbUrl = sPosterPath
        ? ensureTmdbUrl(`${TMDB_IMG_W342}${sPosterPath}`)
        : seriesPosterThumbUrl;
      const wpObj =
        cleanWallpapers.length > 0
          ? cleanWallpapers[(sNum - 1) % cleanWallpapers.length]
          : null;
      officialSeasons.push({
        seasonNumber: sNum,
        name: cleanSeasonDisplayName(rawName, sNum),
        episodeCount: Number(s.episode_count || 0),
        posterUrl: sPosterUrl,
        posterThumbUrl: sPosterThumbUrl,
        backdropUrl: wpObj ? ensureTmdbUrl(wpObj.url) : '',
        backdropOriginalUrl: wpObj?.originalUrl ? ensureTmdbUrl(wpObj.originalUrl) : '',
        backdropIso639: wpObj ? wpObj.iso_639_1 : null,
        backdropWidth: wpObj ? wpObj.width : 0,
        overview: String(s.overview || enS?.overview || '').trim(),
        airDate: String(s.air_date || enS?.air_date || '').trim(),
      });
    }
  }

  const meta = {
    tmdbId: numId,
    mediaType: mType,
    tvdbId,
    titleRu: String(detailsRu?.name || detailsRu?.title || '').trim(),
    titleEn: String(detailsEn?.name || detailsEn?.title || '').trim(),
    originalTitle: String(
      detailsEn?.original_name || detailsEn?.original_title || detailsRu?.original_name || '',
    ).trim(),
    overviewRu: String(detailsRu?.overview || '').trim(),
    overviewEn: String(detailsEn?.overview || '').trim(),
    rating: detailsData?.vote_average
      ? Number(Number(detailsData.vote_average).toFixed(1))
      : 0,
    firstAirDate: String(
      detailsData?.first_air_date || detailsData?.release_date || '',
    ).trim(),
    status: String(detailsData?.status || '').trim(),
    episodeRunTime:
      Array.isArray(detailsData?.episode_run_time) && detailsData.episode_run_time.length > 0
        ? Number(detailsData.episode_run_time[0]) || 24
        : Number(detailsData?.runtime || 24),
    genres: Array.isArray(detailsEn?.genres)
      ? detailsEn.genres.map((g) => String(g?.name || '').trim()).filter(Boolean)
      : [],
    seriesPosterUrl,
    cleanWallpapers,
    wallpapers: wallpaperUrls,
    logoUrl,
    seasons: officialSeasons,
  };

  showMetaRamCache.set(metaKey, {
    data: meta,
    hasFanartChecked: !skipFanart,
    expiresAt: Date.now() + 30 * 60 * 1000,
  });

  return meta;
}

/**
 * Resolves 100% TMDB + Fanart.tv artwork strictly by integer tmdbId and seasonNumber.
 */
async function resolveAnimeArtwork({
  db,
  mutateDb,
  animeId,
  tmdbId: explicitTmdbId = null,
  mediaType: explicitMediaType = null,
  seasonNumber: requestedSeason = null,
  forceRefresh = false,
  lightweight = false,
}) {
  const cleanId = String(explicitTmdbId || animeId || '').trim();
  if (!isValidTmdbId(cleanId)) {
    return emptyArtworkResponse(cleanId);
  }

  const tmdbId = Number(cleanId);
  const reqSeasonInt =
    requestedSeason !== null && requestedSeason !== undefined && Number(requestedSeason) >= 1
      ? Math.floor(Number(requestedSeason))
      : 1;

  const needFull = !lightweight;
  const cacheKey = `v14:${tmdbId}:${explicitMediaType || 'auto'}:s${reqSeasonInt}`;

  if (!forceRefresh) {
    const ramHit = artworkRamCache.get(cacheKey);
    if (isValidCacheEntry(ramHit, { needFull })) {
      return { cached: true, ...ramHit };
    }
    const dbCached = db?.artworkCache?.[cacheKey];
    if (isValidCacheEntry(dbCached, { needFull })) {
      artworkRamCache.set(cacheKey, dbCached);
      return { cached: true, ...dbCached };
    }
  }

  const inFlightKey = `${cacheKey}:${lightweight ? 'lite' : 'full'}`;
  if (!forceRefresh && inFlightRequests.has(inFlightKey)) {
    return inFlightRequests.get(inFlightKey);
  }

  const workPromise = (async () => {
    const tmdbKey = getTmdbApiKey();
    if (!tmdbKey) {
      return emptyArtworkResponse(cleanId, 0, reqSeasonInt);
    }

    let mediaType = explicitMediaType === 'movie' ? 'movie' : 'tv';
    let showMeta = await fetchShowMeta({
      tmdbId,
      mediaType,
      forceRefresh,
      skipFanart: false,
    });

    // If not found as TV and mediaType wasn't forced, check Movie
    if (!showMeta && !explicitMediaType) {
      mediaType = 'movie';
      showMeta = await fetchShowMeta({
        tmdbId,
        mediaType: 'movie',
        forceRefresh,
        skipFanart: false,
      });
    }

    if (!showMeta) {
      return emptyArtworkResponse(cleanId, 0, reqSeasonInt);
    }

    const officialSeasons = showMeta.seasons || [];
    let mappedSeason = 1;
    if (mediaType === 'tv') {
      if (officialSeasons.length > 0) {
        const hasReq = officialSeasons.some((s) => s.seasonNumber === reqSeasonInt);
        mappedSeason = hasReq ? reqSeasonInt : officialSeasons[0].seasonNumber;
      } else {
        mappedSeason = reqSeasonInt;
      }
    }

    const activeSeasonObj =
      officialSeasons.find((s) => s.seasonNumber === mappedSeason) || null;

    let seasonData = null;
    if (mediaType === 'tv' && (needFull || !activeSeasonObj?.posterUrl)) {
      seasonData =
        (await fetchJsonWithTimeout(
          `${TMDB_BASE}/tv/${tmdbId}/season/${mappedSeason}?api_key=${encodeURIComponent(
            tmdbKey,
          )}&language=ru-RU`,
          4500,
        )) ||
        (await fetchJsonWithTimeout(
          `${TMDB_BASE}/tv/${tmdbId}/season/${mappedSeason}?api_key=${encodeURIComponent(
            tmdbKey,
          )}&language=en-US`,
          4500,
        ));
    }

    // 1. Official TMDB Season Poster (w500 + lightweight w342 thumb):
    const posterUrl = ensureTmdbUrl(
      (seasonData?.poster_path ? `${TMDB_IMG_W500}${seasonData.poster_path}` : '') ||
        activeSeasonObj?.posterUrl ||
        showMeta.seriesPosterUrl ||
        '',
    );

    // 2. Strictly TMDB Wallpaper (ZERO Fanart.tv backdrops, NEVER still_path):
    //    - Season 1: ALWAYS official primary tv.backdrop_path (cleanWallpapers[0])
    //    - Season 2+: next unique textless 4K/FullHD TMDB backdrop (cleanWallpapers[(season - 1) % len])
    const cleanWallpapers = showMeta.cleanWallpapers || [];
    const chosenIndex = Math.max(0, reqSeasonInt - 1);
    const chosenWp =
      cleanWallpapers.length > 0
        ? cleanWallpapers[chosenIndex % cleanWallpapers.length]
        : null;
    const backdropUrl = chosenWp ? ensureTmdbUrl(chosenWp.url) : '';
    const backdropW1280Url = backdropUrl;

    // 3. Clean Season Episodes (or 1 Full Movie card for MOVIE format)
    const episodeStillItems = [];
    if (mediaType === 'movie') {
      episodeStillItems.push({
        episodeNumber: 1,
        title: '1-серия • Толық фильм',
        stillUrl: backdropUrl || posterUrl,
        overview: showMeta.overviewRu || showMeta.overviewEn || '',
        runtime: showMeta.episodeRunTime || 105,
        voteAverage: showMeta.rating,
      });
    } else {
      const rawEpisodes = Array.isArray(seasonData?.episodes) ? seasonData.episodes : [];
      for (const ep of rawEpisodes) {
        if (!ep) continue;
        const epNum = Number(ep.episode_number || episodeStillItems.length + 1);
        const stillPath = ep.still_path ? String(ep.still_path).trim() : '';
        const epVote = Number(ep.vote_average || 0);
        episodeStillItems.push({
          episodeNumber: epNum,
          title: String(ep.name || `${epNum}-серия`).trim(),
          stillUrl: stillPath
            ? ensureTmdbUrl(`${TMDB_IMG_W500}${stillPath}`)
            : backdropUrl,
          overview: String(ep.overview || '').trim(),
          runtime: Number(ep.runtime || showMeta.episodeRunTime || 24),
          voteAverage: epVote > 0 ? Number(epVote.toFixed(1)) : showMeta.rating,
        });
      }
    }

    const episodeStills = episodeStillItems
      .map((item) => item.stillUrl)
      .filter((u) => isTmdbImageUrl(u));

    const logoUrl = ensureOfficialUrl(showMeta.logoUrl || '');
    const hasTmdbArtwork = isTmdbImageUrl(backdropUrl) && isTmdbImageUrl(posterUrl);

    const artworkRecord = {
      cacheSchemaVersion: CACHE_SCHEMA_VERSION,
      fullResolved: needFull,
      animeId: String(tmdbId),
      tmdbId,
      tvdbId: showMeta.tvdbId,
      mediaType,
      titleRu: showMeta.titleRu || '',
      overviewRu: showMeta.overviewRu || '',
      overviewEn: showMeta.overviewEn || '',
      seasonNumber: mappedSeason,
      seasonName: activeSeasonObj?.name || cleanSeasonDisplayName(seasonData?.name, mappedSeason),
      seasonOverview: String(
        seasonData?.overview ||
          activeSeasonObj?.overview ||
          showMeta.overviewRu ||
          showMeta.overviewEn ||
          '',
      ).trim(),
      episodeCount:
        mediaType === 'movie'
          ? 1
          : episodeStillItems.length > 0
            ? episodeStillItems.length
            : activeSeasonObj?.episodeCount || 0,
      seasons: officialSeasons,
      backdrops: showMeta.wallpapers.slice(0, 12),
      backdropIso639: chosenWp ? chosenWp.iso_639_1 : null,
      backdropWidth: chosenWp ? chosenWp.width : 0,
      tmdbConfirmed: hasTmdbArtwork,
      hasTmdbArtwork,
      logoUrl,
      backdropUrl,
      backdropW1280Url,
      posterUrl,
      posterW780Url: posterUrl,
      rating: showMeta.rating,
      episodeStills,
      episodeStillItems,
      updatedAt: new Date().toISOString(),
    };

    if (hasTmdbArtwork) {
      const existingRam = artworkRamCache.get(cacheKey);
      if (!(lightweight && existingRam && isValidCacheEntry(existingRam, { needFull: true }))) {
        artworkRamCache.set(cacheKey, artworkRecord);
      }

      if (typeof mutateDb === 'function') {
        await mutateDb((state) => {
          if (!state.artworkCache || typeof state.artworkCache !== 'object') {
            state.artworkCache = {};
          }
          const existingDb = state.artworkCache[cacheKey];
          if (!(lightweight && existingDb && isValidCacheEntry(existingDb, { needFull: true }))) {
            state.artworkCache[cacheKey] = artworkRecord;
          }
        });
      }
    }

    return {
      cached: false,
      ...artworkRecord,
    };
  })();

  inFlightRequests.set(inFlightKey, workPromise);
  try {
    return await workPromise;
  } finally {
    inFlightRequests.delete(inFlightKey);
  }
}

async function resolveBatchAnimeArtwork({
  db,
  mutateDb,
  items = [],
  lightweight = true,
}) {
  const uniqueItems = [];
  const seen = new Set();
  for (const raw of items) {
    if (!raw || typeof raw !== 'object') continue;
    const id = String(raw.id || raw.tmdbId || raw.animeId || '').trim();
    if (!isValidTmdbId(id) || seen.has(id)) continue;
    seen.add(id);
    uniqueItems.push({
      id,
      mediaType: raw.mediaType === 'movie' || raw.format === 'MOVIE' ? 'movie' : null,
    });
  }

  const resultsMap = {};
  const chunkSize = 8;
  for (let i = 0; i < uniqueItems.length; i += chunkSize) {
    const chunk = uniqueItems.slice(i, i + chunkSize);
    const settled = await Promise.allSettled(
      chunk.map((entry) =>
        resolveAnimeArtwork({
          db,
          mutateDb,
          animeId: entry.id,
          mediaType: entry.mediaType,
          lightweight,
        }).then((art) => ({ id: entry.id, art })),
      ),
    );
    for (const s of settled) {
      if (s.status === 'fulfilled' && s.value?.art?.hasTmdbArtwork) {
        resultsMap[s.value.id] = s.value.art;
      }
    }
  }

  return resultsMap;
}

module.exports = {
  isValidTmdbId,
  isJapaneseTmdbMedia,
  isValidAnimeMatch,
  isTmdbImageUrl,
  isFanartImageUrl,
  isOfficialTmdbOrFanartUrl,
  ensureTmdbUrl,
  ensureOfficialUrl,
  fetchShowMeta,
  resolveAnimeArtwork,
  resolveBatchAnimeArtwork,
};
