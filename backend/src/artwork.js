'use strict';

const TMDB_BASE = 'https://api.themoviedb.org/3';
const TMDB_IMG_ORIGINAL = 'https://image.tmdb.org/t/p/original';
const TMDB_IMG_W780 = 'https://image.tmdb.org/t/p/w780';
const TMDB_IMG_W1280 = 'https://image.tmdb.org/t/p/w1280';
const FANART_TV_BASE = 'https://webservice.fanart.tv/v3/tv';

// Fast 0ms in-memory RAM cache (mirrors db.json artworkCache)
const artworkRamCache = new Map();
const inFlightRequests = new Map();

function getTmdbApiKey() {
  return (process.env.TMDB_API_KEY || '').trim();
}

function getFanartApiKey() {
  return (process.env.FANART_API_KEY || '').trim();
}

/**
 * Every external fetch has a strict 3.5s timeout via AbortSignal.timeout(3500)
 * so slow Fanart.tv or TMDB responses never stall the screen.
 */
async function fetchJsonWithTimeout(url, timeoutMs = 3500) {
  const signal =
    typeof AbortSignal !== 'undefined' && typeof AbortSignal.timeout === 'function'
      ? AbortSignal.timeout(timeoutMs)
      : (() => {
          const c = new AbortController();
          setTimeout(() => c.abort(), timeoutMs);
          return c.signal;
        })();

  try {
    const res = await fetch(url, {
      method: 'GET',
      headers: { Accept: 'application/json' },
      signal,
    });
    if (!res.ok) return null;
    return await res.json();
  } catch (_) {
    return null;
  }
}

/**
 * Clean anime title variants for TMDB search (strip Season/Part suffixes as fallbacks).
 */
function buildSearchCandidates(rawTitles = []) {
  const seen = new Set();
  const candidates = [];

  function pushTitle(t) {
    const clean = String(t || '')
      .replace(/\s+/g, ' ')
      .trim();
    if (!clean || clean.length < 2) return;
    const key = clean.toLowerCase();
    if (seen.has(key)) return;
    seen.add(key);
    candidates.push(clean);
  }

  for (const raw of rawTitles) {
    if (!raw) continue;
    pushTitle(raw);

    const stripped = String(raw)
      .replace(/\b(?:season|part|cour)\s*\d+\b/gi, '')
      .replace(/\b\d+(?:st|nd|rd|th)\s+season\b/gi, '')
      .replace(/\b(?:II|III|IV)\b$/g, '')
      .replace(/[:\-–—]\s*$/, '')
      .trim();
    if (stripped && stripped !== raw) {
      pushTitle(stripped);
    }

    if (String(raw).includes(':')) {
      const beforeColon = String(raw).split(':')[0].trim();
      if (beforeColon.length >= 3) {
        pushTitle(beforeColon);
      }
    }
  }

  return candidates;
}

/**
 * Score TMDB search result to prefer Animation (genre 16) and Japanese origin.
 */
function scoreTmdbCandidate(item, queryLower) {
  if (!item || typeof item !== 'object') return -999;
  let score = 0;
  const genres = Array.isArray(item.genre_ids) ? item.genre_ids : [];
  if (genres.includes(16)) score += 60;
  if (item.original_language === 'ja') score += 35;
  if (Array.isArray(item.origin_country) && item.origin_country.includes('JP')) {
    score += 25;
  }
  const names = [item.name, item.original_name, item.title, item.original_title]
    .filter(Boolean)
    .map((s) => String(s).toLowerCase().trim());

  if (names.some((n) => n === queryLower)) {
    score += 50;
  } else if (names.some((n) => n.includes(queryLower) || queryLower.includes(n))) {
    score += 20;
  }

  if (item.backdrop_path) score += 15;
  if (item.poster_path) score += 10;
  score += Math.min(20, Number(item.vote_count || 0) / 100);
  return score;
}

/**
 * 1) Search TMDB (/3/search/tv in parallel for top candidates, with fallback to /3/search/multi).
 */
async function findBestTmdbMatch(candidates, tmdbKey) {
  const topCandidates = candidates.slice(0, 2);
  const tvPromises = topCandidates.map((query) => {
    const tvUrl = `${TMDB_BASE}/search/tv?api_key=${encodeURIComponent(
      tmdbKey,
    )}&query=${encodeURIComponent(query)}&include_adult=false`;
    return fetchJsonWithTimeout(tvUrl, 3500).then((data) => ({
      query,
      results: Array.isArray(data?.results) ? data.results : [],
    }));
  });

  const tvSettled = await Promise.allSettled(tvPromises);
  for (const res of tvSettled) {
    if (res.status !== 'fulfilled') continue;
    const { query, results } = res.value;
    if (results.length === 0) continue;
    const qLower = query.toLowerCase();
    const ranked = results
      .map((item) => ({ item, score: scoreTmdbCandidate(item, qLower) }))
      .sort((a, b) => b.score - a.score);
    if (ranked[0].score >= 30 || results.length === 1) {
      return { match: ranked[0].item, mediaType: 'tv' };
    }
  }

  // Fallback to multi search for primary candidate (handles anime movies)
  const primaryQuery = candidates[0];
  if (primaryQuery) {
    const qLower = primaryQuery.toLowerCase();
    const multiUrl = `${TMDB_BASE}/search/multi?api_key=${encodeURIComponent(
      tmdbKey,
    )}&query=${encodeURIComponent(primaryQuery)}&include_adult=false`;
    const multiData = await fetchJsonWithTimeout(multiUrl, 3500);
    const multiResults = (Array.isArray(multiData?.results) ? multiData.results : []).filter(
      (r) => r.media_type === 'tv' || r.media_type === 'movie',
    );
    if (multiResults.length > 0) {
      const ranked = multiResults
        .map((item) => ({ item, score: scoreTmdbCandidate(item, qLower) }))
        .sort((a, b) => b.score - a.score);
      return {
        match: ranked[0].item,
        mediaType: ranked[0].item.media_type === 'movie' ? 'movie' : 'tv',
      };
    }
  }

  return null;
}

/**
 * Pick best transparent PNG logo from Fanart.tv response (hdtvlogo -> clearlogo).
 */
function pickFanartLogo(fanartData) {
  if (!fanartData || typeof fanartData !== 'object') return '';
  const pools = [
    Array.isArray(fanartData.hdtvlogo) ? fanartData.hdtvlogo : [],
    Array.isArray(fanartData.clearlogo) ? fanartData.clearlogo : [],
    Array.isArray(fanartData.hdmovielogo) ? fanartData.hdmovielogo : [],
    Array.isArray(fanartData.movielogo) ? fanartData.movielogo : [],
  ];

  for (const list of pools) {
    if (list.length === 0) continue;
    const valid = list.filter((item) => item && typeof item.url === 'string' && item.url.trim());
    if (valid.length === 0) continue;

    const scoreLang = (lang) => {
      const l = String(lang || '').toLowerCase();
      if (l === 'en') return 3;
      if (l === 'ja' || l === 'jp') return 2;
      if (l === '' || l === '00') return 1;
      return 0;
    };

    valid.sort((a, b) => {
      const langDiff = scoreLang(b.lang) - scoreLang(a.lang);
      if (langDiff !== 0) return langDiff;
      return Number(b.likes || 0) - Number(a.likes || 0);
    });

    return valid[0].url.trim();
  }
  return '';
}

/**
 * Pick best 4K/HD showbackground from Fanart.tv response.
 */
function pickFanartBackground(fanartData) {
  if (!fanartData || typeof fanartData !== 'object') return '';
  const pools = [
    Array.isArray(fanartData.showbackground) ? fanartData.showbackground : [],
    Array.isArray(fanartData.moviebackground) ? fanartData.moviebackground : [],
  ];
  for (const list of pools) {
    const valid = list.filter((item) => item && typeof item.url === 'string' && item.url.trim());
    if (valid.length === 0) continue;
    valid.sort((a, b) => Number(b.likes || 0) - Number(a.likes || 0));
    return valid[0].url.trim();
  }
  return '';
}

/**
 * Fallback: Pick best transparent PNG logo from TMDB /images endpoint.
 */
function pickTmdbLogo(imagesData) {
  const logos = Array.isArray(imagesData?.logos) ? imagesData.logos : [];
  if (logos.length === 0) return '';

  const pngLogos = logos.filter(
    (l) => l && typeof l.file_path === 'string' && !l.file_path.toLowerCase().endsWith('.svg'),
  );
  const pool = pngLogos.length > 0 ? pngLogos : logos.filter((l) => l && l.file_path);
  if (pool.length === 0) return '';

  const scoreLang = (iso) => {
    const l = String(iso || '').toLowerCase();
    if (l === 'en') return 4;
    if (l === 'ja') return 3;
    if (l === 'ru') return 2;
    if (!iso) return 1;
    return 0;
  };

  pool.sort((a, b) => {
    const langDiff = scoreLang(b.iso_639_1) - scoreLang(a.iso_639_1);
    if (langDiff !== 0) return langDiff;
    const voteDiff = Number(b.vote_average || 0) - Number(a.vote_average || 0);
    if (voteDiff !== 0) return voteDiff;
    return Number(b.width || 0) - Number(a.width || 0);
  });

  return `${TMDB_IMG_ORIGINAL}${pool[0].file_path}`;
}

/**
 * Main resolver:
 * 1. Checks RAM cache & db.json cache first -> 0ms instant return if found.
 * 2. Deduplicates concurrent in-flight requests for the same anime.
 * 3. Fetches TMDB external_ids, images, and season/1 in parallel via Promise.allSettled
 *    with AbortSignal.timeout(3500) on every request.
 */
async function resolveAnimeArtwork({
  db,
  mutateDb,
  animeId,
  queryTitles = [],
  forceRefresh = false,
}) {
  const cleanId = String(animeId || '').trim();

  // Fast 0ms RAM / db.json cache check by animeId first
  if (!forceRefresh && cleanId) {
    if (artworkRamCache.has(cleanId)) {
      return {
        cached: true,
        ...artworkRamCache.get(cleanId),
      };
    }
    const dbCached = db?.artworkCache?.[cleanId];
    if (dbCached && (dbCached.backdropUrl || dbCached.posterUrl)) {
      artworkRamCache.set(cleanId, dbCached);
      return {
        cached: true,
        ...dbCached,
      };
    }
  }

  const dbAnime =
    cleanId && Array.isArray(db?.animes)
      ? db.animes.find((a) => String(a.id) === cleanId)
      : null;

  const allRawTitles = [
    ...queryTitles,
    dbAnime?.englishTitle,
    dbAnime?.romajiTitle,
    dbAnime?.title,
    dbAnime?.titleRu,
    dbAnime?.titleKk,
  ].filter(Boolean);

  const candidates = buildSearchCandidates(allRawTitles);
  const cacheKey = cleanId || (candidates[0] ? candidates[0].toLowerCase() : '');

  if (!forceRefresh && cacheKey) {
    if (artworkRamCache.has(cacheKey)) {
      return {
        cached: true,
        ...artworkRamCache.get(cacheKey),
      };
    }
    const dbCached = db?.artworkCache?.[cacheKey];
    if (dbCached && (dbCached.backdropUrl || dbCached.posterUrl)) {
      artworkRamCache.set(cacheKey, dbCached);
      return {
        cached: true,
        ...dbCached,
      };
    }
  }

  if (!forceRefresh && cacheKey && inFlightRequests.has(cacheKey)) {
    return inFlightRequests.get(cacheKey);
  }

  const workPromise = (async () => {
    const tmdbKey = getTmdbApiKey();
    const fanartKey = getFanartApiKey();

    if (!tmdbKey || candidates.length === 0) {
      return {
        animeId: cleanId,
        tmdbId: null,
        tvdbId: null,
        logoUrl: '',
        backdropUrl: dbAnime?.coverUrl || '',
        posterUrl: dbAnime?.posterUrl || '',
        rating: Number(dbAnime?.rating || 0),
        episodeStills: [],
        episodeStillItems: [],
      };
    }

    // 1) TMDB Search (3.5s timeout)
    const found = await findBestTmdbMatch(candidates, tmdbKey);
    if (!found || !found.match) {
      return {
        animeId: cleanId,
        tmdbId: null,
        tvdbId: null,
        logoUrl: '',
        backdropUrl: dbAnime?.coverUrl || '',
        posterUrl: dbAnime?.posterUrl || '',
        rating: Number(dbAnime?.rating || 0),
        episodeStills: [],
        episodeStillItems: [],
      };
    }

    const { match, mediaType } = found;
    const tmdbId = match.id;
    const tmdbBackdrop = match.backdrop_path ? `${TMDB_IMG_ORIGINAL}${match.backdrop_path}` : '';
    const tmdbPoster = match.poster_path ? `${TMDB_IMG_W780}${match.poster_path}` : '';
    const tmdbRating = match.vote_average
      ? Number(Number(match.vote_average).toFixed(1))
      : Number(dbAnime?.rating || 0);

    // 2) Parallel fetch via Promise.allSettled: external_ids, images, and season/1 (each 3.5s timeout)
    const extUrl = `${TMDB_BASE}/${mediaType}/${tmdbId}/external_ids?api_key=${encodeURIComponent(
      tmdbKey,
    )}`;
    const imgUrl = `${TMDB_BASE}/${mediaType}/${tmdbId}/images?api_key=${encodeURIComponent(
      tmdbKey,
    )}&include_image_language=en,ja,ru,null`;
    const season1Url =
      mediaType === 'tv'
        ? `${TMDB_BASE}/tv/${tmdbId}/season/1?api_key=${encodeURIComponent(tmdbKey)}`
        : null;

    const [extSettled, imgSettled, season1Settled] = await Promise.allSettled([
      fetchJsonWithTimeout(extUrl, 3500),
      fetchJsonWithTimeout(imgUrl, 3500),
      season1Url ? fetchJsonWithTimeout(season1Url, 3500) : Promise.resolve(null),
    ]);

    const extData = extSettled.status === 'fulfilled' ? extSettled.value : null;
    const imgData = imgSettled.status === 'fulfilled' ? imgSettled.value : null;
    const season1Data = season1Settled.status === 'fulfilled' ? season1Settled.value : null;

    const tvdbId = extData?.tvdb_id ? Number(extData.tvdb_id) : null;

    // 3) Fanart.tv API call using tvdb_id (3.5s timeout)
    let fanartLogo = '';
    let fanartBackdrop = '';
    if (tvdbId && fanartKey) {
      const fanartUrl = `${FANART_TV_BASE}/${tvdbId}?api_key=${encodeURIComponent(fanartKey)}`;
      const fanartData = await fetchJsonWithTimeout(fanartUrl, 3500);
      if (fanartData) {
        fanartLogo = pickFanartLogo(fanartData);
        fanartBackdrop = pickFanartBackground(fanartData);
      }
    }

    const tmdbLogo = pickTmdbLogo(imgData);
    const logoUrl = fanartLogo || tmdbLogo || '';

    const tmdbBackdrops = (Array.isArray(imgData?.backdrops) ? imgData.backdrops : [])
      .filter((b) => b && b.file_path)
      .map((b) => `${TMDB_IMG_ORIGINAL}${b.file_path}`);

    const backdropUrl =
      fanartBackdrop || tmdbBackdrop || tmdbBackdrops[0] || dbAnime?.coverUrl || tmdbPoster || '';

    const posterUrl =
      tmdbPoster ||
      (Array.isArray(imgData?.posters) && imgData.posters[0]?.file_path
        ? `${TMDB_IMG_W780}${imgData.posters[0].file_path}`
        : '') ||
      dbAnime?.posterUrl ||
      '';

    // 4) First 3 episodes HD stills from /tv/{tmdb_id}/season/1
    const episodeStillItems = [];
    const rawEpisodes = Array.isArray(season1Data?.episodes) ? season1Data.episodes : [];
    for (const ep of rawEpisodes) {
      if (!ep || !ep.still_path) continue;
      const stillUrl = `${TMDB_IMG_W1280}${ep.still_path}`;
      episodeStillItems.push({
        episodeNumber: Number(ep.episode_number || episodeStillItems.length + 1),
        title: String(ep.name || `Episode ${ep.episode_number || episodeStillItems.length + 1}`).trim(),
        stillUrl,
        overview: String(ep.overview || '').trim(),
        voteAverage: ep.vote_average ? Number(Number(ep.vote_average).toFixed(1)) : tmdbRating,
      });
      if (episodeStillItems.length >= 3) break;
    }

    if (episodeStillItems.length < 3 && tmdbBackdrops.length > 0) {
      for (const bUrl of tmdbBackdrops) {
        if (episodeStillItems.some((item) => item.stillUrl === bUrl)) continue;
        const epNum = episodeStillItems.length + 1;
        episodeStillItems.push({
          episodeNumber: epNum,
          title: `Episode ${epNum}`,
          stillUrl: bUrl,
          overview: '',
          voteAverage: tmdbRating,
        });
        if (episodeStillItems.length >= 3) break;
      }
    }

    const episodeStills = episodeStillItems.map((item) => item.stillUrl);

    const artworkRecord = {
      animeId: cleanId,
      queriedTitle: candidates[0] || '',
      tmdbId,
      tvdbId,
      mediaType,
      logoUrl,
      backdropUrl,
      posterUrl,
      rating: tmdbRating,
      episodeStills,
      episodeStillItems,
      updatedAt: new Date().toISOString(),
    };

    // 5) Save to RAM cache immediately (0ms for next call) & persist asynchronously to db.json
    if (cacheKey) {
      artworkRamCache.set(cacheKey, artworkRecord);
    }
    if (cleanId) {
      artworkRamCache.set(cleanId, artworkRecord);
    }

    if (cacheKey && typeof mutateDb === 'function') {
      await mutateDb((state) => {
        if (!state.artworkCache || typeof state.artworkCache !== 'object') {
          state.artworkCache = {};
        }
        state.artworkCache[cacheKey] = artworkRecord;
        if (cleanId) {
          state.artworkCache[cleanId] = artworkRecord;
        }

        if (cleanId && Array.isArray(state.animes)) {
          const idx = state.animes.findIndex((a) => String(a.id) === cleanId);
          if (idx >= 0) {
            if (backdropUrl) state.animes[idx].coverUrl = backdropUrl;
            if (posterUrl) state.animes[idx].posterUrl = posterUrl;
            if (logoUrl) state.animes[idx].logoUrl = logoUrl;
            if (episodeStills.length > 0) state.animes[idx].episodeStills = episodeStills;
          }
        }
      });
    }

    return {
      cached: false,
      ...artworkRecord,
    };
  })();

  if (cacheKey) {
    inFlightRequests.set(cacheKey, workPromise);
  }
  try {
    return await workPromise;
  } finally {
    if (cacheKey) {
      inFlightRequests.delete(cacheKey);
    }
  }
}

module.exports = {
  resolveAnimeArtwork,
};
