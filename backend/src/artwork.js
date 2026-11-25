'use strict';

const {
  isValidAnilistId,
  getConfirmedTmdbMapping,
  saveAutoArtworkMapping,
} = require('./mapping_service');
const { smartResolveTmdbSeason } = require('./id_bridge');

const TMDB_BASE = 'https://api.themoviedb.org/3';
const TMDB_IMG_ORIGINAL = 'https://image.tmdb.org/t/p/original';
const TMDB_IMG_W1280 = 'https://image.tmdb.org/t/p/w1280';
const TMDB_IMG_W780 = 'https://image.tmdb.org/t/p/w780';
const TMDB_IMG_W500 = 'https://image.tmdb.org/t/p/w500';
const FANART_TV_BASE = 'https://webservice.fanart.tv/v3/tv';
const FANART_MOVIE_BASE = 'https://webservice.fanart.tv/v3/movies';
const CACHE_SCHEMA_VERSION = 6;

// Fast 0ms in-memory RAM cache keyed strictly by integer anilistId
const artworkRamCache = new Map();
const inFlightRequests = new Map();

function getTmdbApiKey() {
  return (process.env.TMDB_API_KEY || '').trim();
}

function getFanartApiKey() {
  return (process.env.FANART_API_KEY || '').trim();
}

function isTmdbImageUrl(url) {
  return typeof url === 'string' && url.trim().startsWith('https://image.tmdb.org/t/p/');
}

function isFanartLogoUrl(url) {
  return typeof url === 'string' && url.trim().includes('fanart.tv/');
}

function isValidCacheEntry(entry, { needFull = false } = {}) {
  if (!entry || typeof entry !== 'object') return false;
  if (entry.cacheSchemaVersion !== CACHE_SCHEMA_VERSION) return false;
  if (!entry.tmdbId) return false;
  if (!isTmdbImageUrl(entry.backdropUrl) && !isTmdbImageUrl(entry.posterUrl)) {
    return false;
  }
  if (needFull && entry.fullResolved !== true) return false;
  return true;
}

function cleanSeasonSubtitle(rawName, seasonNumber) {
  const s = String(rawName || '')
    .replace(/\s+/g, ' ')
    .trim();
  if (!s) return '';
  if (seasonNumber === 0) return s;
  const genericRegex = new RegExp(
    `^(?:season\\s*${seasonNumber}|series\\s*${seasonNumber}|сезон\\s*${seasonNumber}|${seasonNumber}(?:st|nd|rd|th)?\\s*season|${seasonNumber}[\\s-]*(?:сезон|маусым))$`,
    'i',
  );
  if (genericRegex.test(s)) return '';
  return s;
}

async function fetchJsonWithTimeout(url, timeoutMs = 4500) {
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
    if (!res.ok) return null;
    return await res.json();
  } catch (_) {
    return null;
  }
}

/**
 * Picks clean PNG logo from Fanart.tv response (en -> ja -> language-less/any).
 */
function pickFanartLogo(fanartData) {
  if (!fanartData || typeof fanartData !== 'object') return '';
  const pools = [
    Array.isArray(fanartData.hdtvlogo) ? fanartData.hdtvlogo : [],
    Array.isArray(fanartData.hdmovielogo) ? fanartData.hdmovielogo : [],
    Array.isArray(fanartData.clearlogo) ? fanartData.clearlogo : [],
    Array.isArray(fanartData.movielogo) ? fanartData.movielogo : [],
  ];

  // Pass 1: Prefer English ('en')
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
      return enItems[0].url.trim();
    }
  }

  // Pass 2: Prefer Japanese ('ja'/'jp'), then language-less, then any
  const scoreFallbackLang = (lang) => {
    const l = String(lang || '').toLowerCase();
    if (l === 'ja' || l === 'jp') return 3;
    if (l === '' || l === '00') return 2;
    return 1;
  };

  for (const list of pools) {
    const valid = list
      .filter((item) => item && typeof item.url === 'string' && item.url.trim())
      .sort((a, b) => {
        const diff = scoreFallbackLang(b.lang) - scoreFallbackLang(a.lang);
        if (diff !== 0) return diff;
        return Number(b.likes || 0) - Number(a.likes || 0);
      });
    if (valid.length > 0) {
      return valid[0].url.trim();
    }
  }

  return '';
}

/**
 * Fallback PNG logo selector from TMDB /images?include_image_language=en,ja,null
 * when Fanart.tv does not have a logo.
 */
function pickTmdbLogo(imgData) {
  const logos = Array.isArray(imgData?.logos) ? imgData.logos : [];
  const pngs = logos.filter(
    (l) =>
      l &&
      typeof l.file_path === 'string' &&
      l.file_path.trim() &&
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

  return `${TMDB_IMG_W500}${pngs[0].file_path}`;
}

function emptyArtworkResponse(cleanId, rating = 0, seasonNumber = 1) {
  return {
    animeId: cleanId,
    tmdbId: null,
    tvdbId: null,
    seasonNumber,
    seasonName: '',
    seasonOverview: '',
    episodeCount: 0,
    seasons: [],
    backdrops: [],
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
 * Resolves season-accurate artwork strictly keyed by integer anilistId:
 * 1) Season-specific TMDB Poster (GET /tv/{tmdb_id}/season/{season} -> w780)
 * 2) Unique per-season TMDB 4K/HD Backdrop:
 *    - Season 1 (or Movie): main /tv/{tmdb_id} 4K backdrop_path
 *    - Season >= 2 or Season 0 (OVA/Special): highest-rated 16:9 episode still from that season
 *      (in original resolution), or distinct indexed backdrop from /tv/{tmdb_id}/images
 * 3) Transparent PNG Logo: Fanart.tv primary (en -> ja) + TMDB PNG logos fallback
 * 4) Episode Stills: strictly from the selected TMDB season (w780)
 */
async function resolveAnimeArtwork({
  db,
  mutateDb,
  animeId,
  queryTitles = [],
  forceRefresh = false,
  lightweight = false,
}) {
  const cleanId = String(animeId || '').trim();
  if (!isValidAnilistId(cleanId)) {
    return emptyArtworkResponse(cleanId);
  }

  const needFull = !lightweight;
  const cacheKey = `v6:${cleanId}`;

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
    const dbAnime = Array.isArray(db?.animes)
      ? db.animes.find((a) => String(a.id) === cleanId)
      : null;

    const tmdbKey = getTmdbApiKey();
    const fanartKey = getFanartApiKey();
    if (!tmdbKey) {
      return emptyArtworkResponse(cleanId, dbAnime?.rating, 1);
    }

    // Tier 1: anime_mapping.json + Fribb + Kometa
    const bridgeInfo = await getConfirmedTmdbMapping(cleanId);
    let tmdbTarget = bridgeInfo?.tmdb || null;
    let tvdbId = bridgeInfo?.tvdbId || null;
    let malId = bridgeInfo?.mal || null;

    // Tier 2: Smart Auto-Search if missing tmdbId OR missing season number on TV/OVA
    const needsTier2 =
      !tmdbTarget ||
      !tmdbTarget.id ||
      (tmdbTarget.type === 'tv' &&
        (tmdbTarget.season === null || tmdbTarget.season === undefined));

    if (needsTier2) {
      const titlesToTry = [
        ...queryTitles,
        dbAnime?.romajiTitle,
        dbAnime?.englishTitle,
        dbAnime?.title,
      ].filter(Boolean);

      const smart = await smartResolveTmdbSeason({
        anilistId: cleanId,
        existingTmdb: tmdbTarget,
        existingTvdbId: tvdbId,
        tmdbKey,
        queryTitles: titlesToTry,
        format: bridgeInfo?.format || dbAnime?.format || null,
        year: dbAnime?.year || null,
      });

      if (smart?.tmdb?.id) {
        tmdbTarget = smart.tmdb;
        if (!tvdbId && smart.tvdbId) tvdbId = smart.tvdbId;
        if (!malId && smart.malId) malId = smart.malId;
        await saveAutoArtworkMapping({
          anilistId: cleanId,
          tmdb: tmdbTarget,
          tvdbId,
          malId,
        });
      }
    }

    if (!tmdbTarget || !tmdbTarget.id) {
      return emptyArtworkResponse(cleanId, dbAnime?.rating, 1);
    }

    const mediaType = tmdbTarget.type === 'movie' ? 'movie' : 'tv';
    const tmdbId = Number(tmdbTarget.id);
    const mappedSeason =
      mediaType === 'movie'
        ? 1
        : Number.isInteger(Number(tmdbTarget.season)) && Number(tmdbTarget.season) >= 0
          ? Number(tmdbTarget.season)
          : 1;

    const detailsUrl = `${TMDB_BASE}/${mediaType}/${tmdbId}?api_key=${encodeURIComponent(tmdbKey)}`;
    const imgUrl = `${TMDB_BASE}/${mediaType}/${tmdbId}/images?api_key=${encodeURIComponent(
      tmdbKey,
    )}&include_image_language=en,ja,null`;
    // Always fetch season endpoint for TV (including season 0, 1, 2, 3...) for exact season poster + stills!
    const seasonUrl =
      mediaType === 'tv'
        ? `${TMDB_BASE}/tv/${tmdbId}/season/${mappedSeason}?api_key=${encodeURIComponent(tmdbKey)}`
        : null;
    const extUrl =
      mediaType === 'tv' && !tvdbId
        ? `${TMDB_BASE}/tv/${tmdbId}/external_ids?api_key=${encodeURIComponent(tmdbKey)}`
        : null;

    const immediateFanartUrl =
      fanartKey && mediaType === 'movie'
        ? `${FANART_MOVIE_BASE}/${tmdbId}?api_key=${encodeURIComponent(fanartKey)}`
        : fanartKey && mediaType === 'tv' && tvdbId
          ? `${FANART_TV_BASE}/${tvdbId}?api_key=${encodeURIComponent(fanartKey)}`
          : null;

    const [detailsSettled, imgSettled, seasonSettled, extSettled, fanartSettled] =
      await Promise.allSettled([
        fetchJsonWithTimeout(detailsUrl, 4500),
        fetchJsonWithTimeout(imgUrl, 4500),
        seasonUrl ? fetchJsonWithTimeout(seasonUrl, 4500) : Promise.resolve(null),
        extUrl ? fetchJsonWithTimeout(extUrl, 3500) : Promise.resolve(null),
        immediateFanartUrl
          ? fetchJsonWithTimeout(immediateFanartUrl, 4500)
          : Promise.resolve(null),
      ]);

    const detailsData = detailsSettled.status === 'fulfilled' ? detailsSettled.value : null;
    const imgData = imgSettled.status === 'fulfilled' ? imgSettled.value : null;
    const seasonData = seasonSettled.status === 'fulfilled' ? seasonSettled.value : null;
    const extData = extSettled.status === 'fulfilled' ? extSettled.value : null;
    let fanartData = fanartSettled.status === 'fulfilled' ? fanartSettled.value : null;

    if (!detailsData && !imgData && !seasonData) {
      return emptyArtworkResponse(cleanId, dbAnime?.rating, mappedSeason);
    }

    if (!tvdbId && extData?.tvdb_id) {
      tvdbId = Number(extData.tvdb_id) || null;
    }

    if (!fanartData && fanartKey && mediaType === 'tv' && tvdbId) {
      fanartData = await fetchJsonWithTimeout(
        `${FANART_TV_BASE}/${tvdbId}?api_key=${encodeURIComponent(fanartKey)}`,
        4000,
      );
    }

    // Persist auto-discovered tvdbId / season mapping into anime_mapping.json if not yet saved
    if (!needsTier2 && tvdbId) {
      saveAutoArtworkMapping({
        anilistId: cleanId,
        tmdb: { type: mediaType, id: tmdbId, season: mappedSeason },
        tvdbId,
        malId,
      }).catch(() => {});
    }

    // Logo: Fanart.tv primary (en -> ja), TMDB PNG logos fallback
    const fanartLogo = pickFanartLogo(fanartData);
    const logoUrl = fanartLogo || pickTmdbLogo(imgData);

    const tmdbRating = detailsData?.vote_average
      ? Number(Number(detailsData.vote_average).toFixed(1))
      : Number(dbAnime?.rating || 0);

    // 1. Season-specific TMDB Poster (w780 primary!)
    const rawPosters = Array.isArray(imgData?.posters) ? imgData.posters : [];
    const firstImgPosterPath = rawPosters.find((p) => p?.file_path)?.file_path || '';
    const chosenPosterPath =
      seasonData?.poster_path || detailsData?.poster_path || firstImgPosterPath || '';
    const posterW780Url = chosenPosterPath ? `${TMDB_IMG_W780}${chosenPosterPath}` : '';
    const posterUrl = posterW780Url;

    // 2. TMDB Backdrops pool (/tv/{id} main + /tv/{id}/images backdrops)
    const primaryBackdropPath = detailsData?.backdrop_path || '';
    const rawBackdrops = Array.isArray(imgData?.backdrops) ? imgData.backdrops : [];
    const sortedBackdrops = [...rawBackdrops]
      .filter((b) => b && b.file_path)
      .sort((a, b) => {
        const wDiff =
          (Number(b.width || 0) >= 1280 ? 1 : 0) - (Number(a.width || 0) >= 1280 ? 1 : 0);
        if (wDiff !== 0) return wDiff;
        const vDiff = Number(b.vote_average || 0) - Number(a.vote_average || 0);
        if (vDiff !== 0) return vDiff;
        return Number(b.vote_count || 0) - Number(a.vote_count || 0);
      });

    const backdropPaths = [];
    const seenBgPath = new Set();
    const pushBgPath = (fp) => {
      const cleanFp = String(fp || '').trim();
      if (cleanFp && !seenBgPath.has(cleanFp)) {
        seenBgPath.add(cleanFp);
        backdropPaths.push(cleanFp);
      }
    };
    if (primaryBackdropPath) pushBgPath(primaryBackdropPath);
    for (const b of sortedBackdrops) {
      pushBgPath(b.file_path);
    }

    const backdropsPool = backdropPaths.map((fp) => `${TMDB_IMG_ORIGINAL}${fp}`);

    // 3. Season-specific Episode Stills (w780) + highest-rated 16:9 still for S2+ / OVA backdrop
    const episodeStillItems = [];
    const rawEpisodes = Array.isArray(seasonData?.episodes) ? seasonData.episodes : [];
    const ratedSeasonStills = [];

    for (const ep of rawEpisodes) {
      if (!ep) continue;
      const epNum = Number(ep.episode_number || episodeStillItems.length + 1);
      const stillPath = ep.still_path ? String(ep.still_path).trim() : '';
      const epVote = Number(ep.vote_average || 0);
      const epVoteCount = Number(ep.vote_count || 0);
      if (stillPath) {
        ratedSeasonStills.push({
          stillPath,
          voteAverage: epVote,
          voteCount: epVoteCount,
        });
      }
      episodeStillItems.push({
        episodeNumber: epNum,
        title: String(ep.name || `Episode ${epNum}`).trim(),
        stillUrl: stillPath ? `${TMDB_IMG_W780}${stillPath}` : '',
        overview: String(ep.overview || '').trim(),
        voteAverage: epVote > 0 ? Number(epVote.toFixed(1)) : tmdbRating,
      });
    }

    ratedSeasonStills.sort((a, b) => {
      if (b.voteAverage !== a.voteAverage) return b.voteAverage - a.voteAverage;
      return b.voteCount - a.voteCount;
    });
    const bestSeasonStillPath =
      ratedSeasonStills.find((s) => s.stillPath !== primaryBackdropPath)?.stillPath ||
      ratedSeasonStills[0]?.stillPath ||
      '';

    // 4. Unique Per-Season Backdrop Selection:
    // - Season 1 (or Movie): main 4K backdrop_path
    // - Season >= 2 or Season 0 (OVA): highest-rated 16:9 episode still from that season (original),
    //   or distinct indexed backdrop from /images
    let chosenBackdropPath = '';
    if (mediaType === 'movie' || mappedSeason === 1) {
      chosenBackdropPath = primaryBackdropPath || backdropPaths[0] || bestSeasonStillPath || '';
    } else if (bestSeasonStillPath) {
      chosenBackdropPath = bestSeasonStillPath;
    } else if (backdropPaths.length > 1) {
      const idx =
        mappedSeason === 0
          ? backdropPaths.length - 1
          : (mappedSeason - 1) % backdropPaths.length;
      chosenBackdropPath = backdropPaths[idx];
    } else {
      chosenBackdropPath = backdropPaths[0] || '';
    }

    const backdropUrl = chosenBackdropPath ? `${TMDB_IMG_ORIGINAL}${chosenBackdropPath}` : '';
    const backdropW1280Url = chosenBackdropPath ? `${TMDB_IMG_W1280}${chosenBackdropPath}` : '';
    const fallbackStillW780 = chosenBackdropPath ? `${TMDB_IMG_W780}${chosenBackdropPath}` : '';

    for (const item of episodeStillItems) {
      if (!item.stillUrl && fallbackStillW780) {
        item.stillUrl = fallbackStillW780;
      }
    }

    const episodeStills = episodeStillItems
      .map((item) => item.stillUrl)
      .filter((u) => isTmdbImageUrl(u));
    const hasTmdbArtwork = isTmdbImageUrl(backdropUrl) || isTmdbImageUrl(posterUrl);

    const artworkRecord = {
      cacheSchemaVersion: CACHE_SCHEMA_VERSION,
      fullResolved: needFull,
      animeId: cleanId,
      tmdbId,
      tvdbId,
      mediaType,
      seasonNumber: mappedSeason,
      seasonName: cleanSeasonSubtitle(seasonData?.name, mappedSeason),
      seasonOverview: String(seasonData?.overview || '').trim(),
      episodeCount: rawEpisodes.length,
      seasons: [],
      backdrops: backdropsPool.slice(0, 12),
      tmdbConfirmed: hasTmdbArtwork,
      hasTmdbArtwork,
      logoUrl,
      backdropUrl,
      backdropW1280Url,
      posterUrl,
      posterW780Url,
      rating: tmdbRating,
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

          if (Array.isArray(state.animes)) {
            const idx = state.animes.findIndex((a) => String(a.id) === cleanId);
            if (idx >= 0) {
              if (posterUrl) state.animes[idx].posterUrl = posterUrl;
              if (backdropUrl) {
                state.animes[idx].coverUrl = backdropUrl;
                state.animes[idx].backdropUrl = backdropUrl;
              }
              state.animes[idx].logoUrl = logoUrl || '';
              if (episodeStills.length > 0) {
                state.animes[idx].episodeStills = episodeStills;
              }
            }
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
    const id = String(raw.id || raw.animeId || '').trim();
    if (!isValidAnilistId(id) || seen.has(id)) continue;
    seen.add(id);
    const titles = [raw.romajiTitle, raw.englishTitle, raw.title].filter(Boolean);
    uniqueItems.push({ id, titles });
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
          queryTitles: entry.titles,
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
  isTmdbImageUrl,
  isFanartLogoUrl,
  resolveAnimeArtwork,
  resolveBatchAnimeArtwork,
};
