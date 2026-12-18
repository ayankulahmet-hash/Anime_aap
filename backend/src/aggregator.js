'use strict';

const {
  ANILIBRIA_MATCH_SCHEMA_VERSION,
  isValidAnilistId,
  resolvePlaybackMapping,
  evaluateStrictPlayback,
} = require('./mapping_service');
const { fetchAnimeVostEpisode } = require('./animevost');
const { fetchAllAnimeEpisodeStream } = require('./allanime');
const { resolveAniLibriaStream } = require('./sources/anilibria');

const ANILIBRIA_V1_BASES = [
  'https://aniliberty.top/api/v1',
  'https://anilibria.top/api/v1',
];
const ANILIBRIA_V3_BASE = 'https://api.anilibria.tv/v3';

function normalizeStr(v) {
  return String(v || '')
    .toLowerCase()
    .replace(/[^\p{L}\p{N}\s]+/gu, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

async function fetchJsonWithTimeout(url, options = {}, timeoutMs = 5000) {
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
      ...options,
      signal,
      headers: {
        'User-Agent': 'ArigatoPlayBackend/2.0',
        Accept: 'application/json',
        ...(options.headers || {}),
      },
    });
    if (!res.ok) return null;
    return await res.json();
  } catch (_) {
    return null;
  }
}

function isReleaseBlocked(release) {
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

/**
 * 1. AniLibria HLS (.m3u8) fetcher by mapped releaseId or alias
 * Primary: https://aniliberty.top/api/v1
 * Fallback: https://anilibria.top/api/v1 -> https://api.anilibria.tv/v3
 * Prioritizes 1080p (hls_1080 / fhd) -> 720p -> 480p.
 */
async function fetchMappedAniLibriaEpisode({ releaseId, alias, episodeNumber }) {
  const targetRef = releaseId ? String(releaseId).trim() : String(alias || '').trim();
  if (!targetRef) return null;

  // Primary & mirror v1 API
  for (const base of ANILIBRIA_V1_BASES) {
    const releaseUrl = `${base}/anime/releases/${encodeURIComponent(targetRef)}`;
    const release = await fetchJsonWithTimeout(releaseUrl, {}, 5000);
    if (!release || isReleaseBlocked(release)) continue;

    const epList = Array.isArray(release.episodes) ? release.episodes : [];
    if (epList.length === 0) continue;

    const matchedEp = epList.find((e) => {
      const ord = Number(e?.ordinal ?? e?.sort_order);
      return Number.isFinite(ord) && ord === episodeNumber;
    });
    if (!matchedEp) return null;

    const qualities = {};
    const hls1080 = String(matchedEp.hls_1080 || '').trim();
    const hls720 = String(matchedEp.hls_720 || '').trim();
    const hls480 = String(matchedEp.hls_480 || '').trim();
    if (hls1080) qualities['1080p'] = hls1080;
    if (hls720) qualities['720p'] = hls720;
    if (hls480) qualities['480p'] = hls480;

    const videoUrl = qualities['1080p'] || qualities['720p'] || qualities['480p'];
    if (!videoUrl) return null;

    const episodeNumbers = epList
      .map((e) => Number(e?.ordinal ?? e?.sort_order))
      .filter((n) => Number.isFinite(n) && n > 0)
      .sort((a, b) => a - b);

    const opStart =
      typeof matchedEp?.opening?.start === 'number' ? matchedEp.opening.start : null;
    const opEnd =
      typeof matchedEp?.opening?.stop === 'number' ? matchedEp.opening.stop : null;

    return {
      id: 'anilibria_ru',
      name: 'AniLibria',
      language: 'ru',
      kind: 'dub',
      flag: '🇷🇺',
      provider: 'anilibria',
      videoUrl,
      qualities,
      subtitles: [],
      headers: {},
      opStart,
      opEnd,
      isDirectSource: true,
      isCustom: false,
      episodes: episodeNumbers,
    };
  }

  // Fallback: AniLibria v3 API
  const v3Param = releaseId
    ? `id=${encodeURIComponent(String(releaseId).trim())}`
    : `code=${encodeURIComponent(String(alias || '').trim())}`;
  const v3Release = await fetchJsonWithTimeout(`${ANILIBRIA_V3_BASE}/title?${v3Param}`, {}, 5000);
  if (!v3Release || isReleaseBlocked(v3Release)) return null;

  const host = String(v3Release?.player?.host || 'cache.libria.fun').replace(/^https?:\/\//i, '').replace(/\/+$/, '');
  const listObj = v3Release?.player?.list;
  if (!listObj || typeof listObj !== 'object') return null;

  const matchedV3 = listObj[String(episodeNumber)] || null;
  if (!matchedV3 || !matchedV3.hls) return null;

  const toAbs = (p) => {
    const s = String(p || '').trim();
    if (!s) return '';
    if (/^https?:\/\//i.test(s)) return s;
    return `https://${host}${s.startsWith('/') ? s : `/${s}`}`;
  };

  const qualities = {};
  const fhd = toAbs(matchedV3.hls.fhd);
  const hd = toAbs(matchedV3.hls.hd);
  const sd = toAbs(matchedV3.hls.sd);
  if (fhd) qualities['1080p'] = fhd;
  if (hd) qualities['720p'] = hd;
  if (sd) qualities['480p'] = sd;

  const videoUrl = qualities['1080p'] || qualities['720p'] || qualities['480p'];
  if (!videoUrl) return null;

  const episodeNumbers = Object.keys(listObj)
    .map((k) => Number(k))
    .filter((n) => Number.isFinite(n) && n > 0)
    .sort((a, b) => a - b);

  const skips = matchedV3.skips || {};
  const opArr = Array.isArray(skips.opening) ? skips.opening : [];
  const opStart = typeof opArr[0] === 'number' ? opArr[0] : null;
  const opEnd = typeof opArr[1] === 'number' ? opArr[1] : null;

  return {
    id: 'anilibria_ru',
    name: 'AniLibria',
    language: 'ru',
    kind: 'dub',
    flag: '🇷🇺',
    provider: 'anilibria',
    videoUrl,
    qualities,
    subtitles: [],
    headers: {},
    opStart,
    opEnd,
    isDirectSource: true,
    isCustom: false,
    episodes: episodeNumbers,
  };
}

function mapCustomEntryToCanonicalId(entry) {
  const idLower = String(entry?.dubId || '').toLowerCase().trim();
  const nameNorm = normalizeStr(entry?.dubName || '');
  const langLower = String(entry?.language || '').toLowerCase().trim();

  if (idLower === 'anilibria_ru' || nameNorm === 'anilibria') {
    return 'anilibria_ru';
  }
  if (idLower === 'animevost_ru' || nameNorm === 'animevost') {
    return 'animevost_ru';
  }
  if (
    idLower === 'original_sub' ||
    idLower === 'japanese_original' ||
    idLower === 'consumet_sub' ||
    nameNorm.includes('оригинал') ||
    nameNorm.includes('жапонша') ||
    (langLower === 'ja' && (nameNorm.includes('original') || nameNorm.includes('sub')))
  ) {
    return 'original_sub';
  }
  if (
    idLower === 'english_dub' ||
    idLower === 'consumet_dub' ||
    nameNorm === 'english dub' ||
    (langLower === 'en' && nameNorm.includes('english'))
  ) {
    return 'english_dub';
  }
  return null;
}

/**
 * Strictly 4-Voiceover Clean Ad-Free Aggregator:
 *  1) AniLibria (anilibria_ru) — default
 *  2) AnimeVost (animevost_ru)
 *  3) Оригинал (Жапонша) (original_sub — AllAnime sub)
 *  4) English Dub (english_dub — AllAnime dub)
 */
async function aggregateEpisodeDubs({
  db,
  animeId,
  episode = 1,
  englishTitle = '',
  romajiTitle = '',
  title = '',
  queryTitles = [],
  year = null,
  format = null,
  totalEpisodes = null,
  proxyBaseUrl = '',
}) {
  const cleanId = String(animeId || '').trim();
  const epNum = Math.max(1, Number(episode) || 1);

  if (!isValidAnilistId(cleanId)) {
    return {
      animeId: cleanId,
      episodeNumber: epNum,
      status: 'none',
      unavailable: true,
      error: 'Бұл аниме әзірге қолжетімсіз',
      dubs: [],
      episodes: [],
    };
  }

  const animeRecord = Array.isArray(db?.animes)
    ? db.animes.find((a) => String(a.id) === cleanId) || null
    : null;

  const effEnglish = String(
    englishTitle || queryTitles[0] || animeRecord?.englishTitle || '',
  ).trim();
  const effRomaji = String(
    romajiTitle || queryTitles[2] || animeRecord?.romajiTitle || '',
  ).trim();
  const effTitle = String(
    title || queryTitles[1] || animeRecord?.title || effEnglish || effRomaji,
  ).trim();

  const searchTitles = Array.from(
    new Set([effEnglish, effTitle, effRomaji, ...queryTitles].map((t) => String(t || '').trim()).filter(Boolean)),
  );

  const effectiveYear = Number(year || animeRecord?.year || 0) || null;
  const effectiveFormat = String(format || animeRecord?.format || '').trim() || null;

  // Optional admin overrides strictly for this exact anilistId and 4 canonical dubs
  const customByCanonicalId = new Map();
  const matchingEntries = (db?.episodeDubs || [])
    .filter(
      (d) =>
        String(d.animeId) === cleanId &&
        (Number(d.episodeNumber) === epNum || Number(d.episodeNumber) === 0),
    )
    .sort((a, b) => {
      const aExact = Number(a.episodeNumber) === epNum ? 1 : 0;
      const bExact = Number(b.episodeNumber) === epNum ? 1 : 0;
      if (aExact !== bExact) return bExact - aExact;
      return String(b.createdAt || '').localeCompare(String(a.createdAt || ''));
    });

  for (const entry of matchingEntries) {
    const canonicalId = mapCustomEntryToCanonicalId(entry);
    if (canonicalId && entry.videoUrl && !customByCanonicalId.has(canonicalId)) {
      customByCanonicalId.set(canonicalId, entry);
    }
  }

  const mapping = await resolvePlaybackMapping({
    anilistId: cleanId,
    englishTitle: effEnglish,
    romajiTitle: effRomaji,
    title: effTitle,
    titles: searchTitles,
    year: effectiveYear,
    format: effectiveFormat,
  });

  const playCheck = evaluateStrictPlayback(mapping, {
    episode: epNum,
    year: effectiveYear,
    totalEpisodes,
  });

  if (!playCheck.allowed && customByCanonicalId.size === 0) {
    return {
      animeId: cleanId,
      episodeNumber: epNum,
      status: 'none',
      unavailable: true,
      error: 'Бұл аниме әзірге қолжетімсіз',
      dubs: [],
      episodes: [],
    };
  }

  const libSource = playCheck.allowed ? mapping?.sources?.anilibria || {} : {};
  const vostSource = playCheck.allowed ? mapping?.sources?.animevost || {} : {};
  const allSource = playCheck.allowed ? mapping?.sources?.allanime || {} : {};
  const extSource = playCheck.allowed ? mapping?.sources?.external || {} : {};

  const resolvedEnglish = effEnglish || mapping?.meta?.englishTitle || '';
  const resolvedRomaji = effRomaji || mapping?.meta?.romajiTitle || '';
  const resolvedTitle = effTitle || resolvedEnglish || resolvedRomaji;
  const resolvedYear = effectiveYear || mapping?.meta?.year || null;
  const resolvedFormat = effectiveFormat || mapping?.meta?.format || null;

  const libTargetEp = Math.max(1, epNum + Number(libSource.episodeOffset || 0));
  const vostTargetEp = Math.max(1, epNum + Number(vostSource.episodeOffset || 0));
  const allTargetEp = Math.max(
    1,
    epNum + Number(allSource.episodeOffset || extSource.episodeOffset || 0),
  );

  const canQueryAllAnime =
    playCheck.allowed &&
    Boolean(allSource.showId || extSource.subId || extSource.dubId || resolvedEnglish || resolvedRomaji);

  const [anilibriaRes, animevostRes, subRes, dubRes] = await Promise.allSettled([
    (async () => {
      const hasMultiArcIds =
        Array.isArray(libSource.releaseIds) && libSource.releaseIds.length > 1;
      const isLibVerifiedOrCurrent =
        mapping?.status === 'verified' ||
        Number(libSource.anilibriaMatchVersion || 0) >= ANILIBRIA_MATCH_SCHEMA_VERSION;
      if (isLibVerifiedOrCurrent && !hasMultiArcIds && (libSource.releaseId || libSource.alias)) {
        const mapped = await fetchMappedAniLibriaEpisode({
          releaseId: libSource.releaseId,
          alias: libSource.alias,
          episodeNumber: libTargetEp,
        });
        if (mapped && mapped.videoUrl) return mapped;
      }
      const resolved = await resolveAniLibriaStream({
        anilistId: Number(cleanId),
        malId: mapping?.mal || null,
        episode: libTargetEp,
        romaji: resolvedRomaji,
        english: resolvedEnglish,
        russian: mapping?.meta?.russianTitle || '',
        title: resolvedTitle,
        year: resolvedYear,
        format: resolvedFormat,
        totalEpisodes: totalEpisodes || null,
        mappedReleaseId: isLibVerifiedOrCurrent ? (libSource.releaseId || null) : null,
        mappedReleaseIds:
          isLibVerifiedOrCurrent && Array.isArray(libSource.releaseIds)
            ? libSource.releaseIds
            : null,
        mappedAlias: isLibVerifiedOrCurrent ? (libSource.alias || null) : null,
        proxyBaseUrl,
      });
      if (!resolved || !resolved.url) return null;
      const qualitiesObj = {};
      for (const q of resolved.qualities || []) {
        if (q?.label && q?.url) qualitiesObj[q.label] = q.url;
      }
      return {
        id: 'anilibria_ru',
        name: 'AniLibria',
        language: 'ru',
        kind: 'dub',
        flag: '🇷🇺',
        provider: 'anilibria',
        videoUrl: resolved.url,
        qualities: qualitiesObj,
        subtitles: [],
        headers: {},
        opStart: resolved.opStart ?? null,
        opEnd: resolved.opEnd ?? null,
        isDirectSource: true,
        isCustom: false,
        episodes: resolved.availableEpisodes || [],
      };
    })(),
    vostSource.id
      ? fetchAnimeVostEpisode({
          animevostId: vostSource.id,
          episodeNumber: vostTargetEp,
          proxyBaseUrl,
        })
      : Promise.resolve(null),
    canQueryAllAnime
      ? fetchAllAnimeEpisodeStream({
          showId: allSource.showId,
          anilistId: cleanId,
          malId: mapping?.mal,
          englishTitle: resolvedEnglish,
          romajiTitle: resolvedRomaji,
          title: resolvedTitle,
          year: resolvedYear,
          format: resolvedFormat,
          mappedExtSlug: extSource.subId || null,
          episode: allTargetEp,
          translationType: 'sub',
          proxyBaseUrl,
        })
      : Promise.resolve(null),
    canQueryAllAnime
      ? fetchAllAnimeEpisodeStream({
          showId: allSource.showId,
          anilistId: cleanId,
          malId: mapping?.mal,
          englishTitle: resolvedEnglish,
          romajiTitle: resolvedRomaji,
          title: resolvedTitle,
          year: resolvedYear,
          format: resolvedFormat,
          mappedExtSlug: extSource.dubId || null,
          episode: allTargetEp,
          translationType: 'dub',
          proxyBaseUrl,
        })
      : Promise.resolve(null),
  ]);

  const anilibria = anilibriaRes.status === 'fulfilled' ? anilibriaRes.value : null;
  const animevost = animevostRes.status === 'fulfilled' ? animevostRes.value : null;
  const allAnimeSub = subRes.status === 'fulfilled' ? subRes.value : null;
  const allAnimeDub = dubRes.status === 'fulfilled' ? dubRes.value : null;

  const dubs = [];

  function buildFromCustom(id, defaults, custom) {
    const url = String(custom.videoUrl || '').trim();
    const qualities =
      custom.qualities &&
      typeof custom.qualities === 'object' &&
      Object.keys(custom.qualities).length > 0
        ? custom.qualities
        : { HD: url };
    return {
      ...defaults,
      id,
      videoUrl: url,
      qualities,
      subtitles: custom.subtitleUrl
        ? [{ label: defaults.language.toUpperCase(), url: custom.subtitleUrl }]
        : [],
      headers: {},
      opStart: anilibria?.opStart ?? null,
      opEnd: anilibria?.opEnd ?? null,
      isDirectSource: true,
      isCustom: true,
    };
  }

  // 1. AniLibria (default)
  const customLibria = customByCanonicalId.get('anilibria_ru');
  if (customLibria) {
    dubs.push(
      buildFromCustom(
        'anilibria_ru',
        { name: 'AniLibria', language: 'ru', kind: 'dub', flag: '🇷🇺' },
        customLibria,
      ),
    );
  } else if (anilibria && anilibria.videoUrl) {
    dubs.push(anilibria);
  }

  // 2. AnimeVost
  const customVost = customByCanonicalId.get('animevost_ru');
  if (customVost) {
    dubs.push(
      buildFromCustom(
        'animevost_ru',
        { name: 'AnimeVost', language: 'ru', kind: 'dub', flag: '🇷🇺' },
        customVost,
      ),
    );
  } else if (animevost && animevost.videoUrl) {
    dubs.push({
      ...animevost,
      opStart: anilibria?.opStart ?? null,
      opEnd: anilibria?.opEnd ?? null,
    });
  }

  // 3. Оригинал (Жапонша) — AllAnime Sub
  const customSub = customByCanonicalId.get('original_sub');
  if (customSub) {
    dubs.push(
      buildFromCustom(
        'original_sub',
        { name: 'Оригинал (Жапонша)', language: 'ja', kind: 'sub', flag: '🇯🇵' },
        customSub,
      ),
    );
  } else if (allAnimeSub && allAnimeSub.videoUrl) {
    dubs.push({
      ...allAnimeSub,
      opStart: anilibria?.opStart ?? null,
      opEnd: anilibria?.opEnd ?? null,
    });
  }

  // 4. English Dub — AllAnime Dub
  const customDub = customByCanonicalId.get('english_dub');
  if (customDub) {
    dubs.push(
      buildFromCustom(
        'english_dub',
        { name: 'English Dub', language: 'en', kind: 'dub', flag: '🇺🇸' },
        customDub,
      ),
    );
  } else if (allAnimeDub && allAnimeDub.videoUrl) {
    dubs.push({
      ...allAnimeDub,
      opStart: anilibria?.opStart ?? null,
      opEnd: anilibria?.opEnd ?? null,
    });
  }

  const libOffset = Number(libSource.episodeOffset || 0);
  const mappedLibEpisodes = Array.isArray(anilibria?.episodes)
    ? anilibria.episodes
        .map((n) => Number(n) - libOffset)
        .filter((n) => Number.isFinite(n) && n > 0)
    : [];

  const episodes =
    dubs.length > 0
      ? Array.from(new Set([...mappedLibEpisodes, epNum])).sort((a, b) => a - b)
      : [];

  return {
    animeId: cleanId,
    episodeNumber: epNum,
    status: dubs.length > 0 ? (playCheck.allowed ? playCheck.status : 'verified') : 'none',
    unavailable: dubs.length === 0,
    ...(dubs.length === 0 ? { error: 'Бұл аниме әзірге қолжетімсіз' } : {}),
    dubs,
    episodes,
  };
}

module.exports = {
  aggregateEpisodeDubs,
};
