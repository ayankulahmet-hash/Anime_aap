'use strict';

const {
  isValidProxyTarget,
  resolveAniZoneBySlug,
  resolveExternalAnimeStream,
} = require('./external_stream');

const ALLANIME_API_URL = 'https://api.allanime.day/api';
const ALLANIME_REFERER = 'https://allmanga.to';
const CHROME_USER_AGENT =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

const PREFERRED_SOURCE_NAMES = new Set([
  'S-mp4',
  'Luf-mp4',
  'Default',
  'Sak',
  'Yt-mp4',
  'Kir',
  'Ak',
]);

const showMetadataCache = new Map();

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

function cleanBaseTitle(raw) {
  return String(raw || '')
    .replace(
      /\s*[:\-–—]?\s*(?:\d+(?:st|nd|rd|th)?\s+season|season\s+\d+|part\s+\d+|cour\s+\d+)\b.*$/i,
      '',
    )
    .replace(/\s+/g, ' ')
    .trim();
}

function scoreTitleSimilarity(candidateTitles, targetTitles) {
  let best = 0;
  for (const t of targetTitles) {
    const nt = normalizeTitle(t);
    if (!nt) continue;
    const tWords = nt.split(' ').filter((w) => w.length >= 2);
    if (tWords.length === 0) continue;
    const tSet = new Set(tWords);

    for (const c of candidateTitles) {
      const nc = normalizeTitle(c);
      if (!nc) continue;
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

/**
 * Decodes AllAnime XOR-56 encoded `--...` source URLs.
 */
function decodeAllAnimeXor56(raw) {
  let hex = String(raw || '').trim();
  if (!hex.startsWith('--')) return hex;
  hex = hex.slice(2);
  const bytes = [];
  for (let i = 0; i + 1 < hex.length; i += 2) {
    const byte = parseInt(hex.slice(i, i + 2), 16);
    if (Number.isNaN(byte)) break;
    bytes.push(byte ^ 56);
  }
  return Buffer.from(bytes).toString('utf8');
}

async function postAllAnimeGraphQL(query, variables, timeoutMs = 6500) {
  try {
    const res = await fetch(ALLANIME_API_URL, {
      method: 'POST',
      signal: createTimeoutSignal(timeoutMs),
      headers: {
        'User-Agent': CHROME_USER_AGENT,
        Referer: ALLANIME_REFERER,
        Origin: ALLANIME_REFERER,
        'Content-Type': 'application/json',
        Accept: 'application/json',
      },
      body: JSON.stringify({ query, variables }),
    });
    if (!res.ok) return null;
    return await res.json();
  } catch (_) {
    return null;
  }
}

function buildProxiedStreamUrl(proxyBaseUrl, rawUrl, referer = ALLANIME_REFERER) {
  const cleanUrl = String(rawUrl || '').trim();
  if (!cleanUrl) return '';
  const base = String(proxyBaseUrl || '').replace(/\/+$/, '');
  if (!base) return cleanUrl;

  const isM3u8 = /\.m3u8(\?|$)/i.test(cleanUrl);
  const proxyPath = isM3u8 ? '/api/proxy/hls' : '/api/proxy';
  const params = new URLSearchParams();
  params.set('url', cleanUrl);
  if (referer) params.set('referer', referer);
  return `${base}${proxyPath}?${params.toString()}`;
}

function buildProxiedSubUrl(proxyBaseUrl, rawUrl, referer = ALLANIME_REFERER) {
  const cleanUrl = String(rawUrl || '').trim();
  if (!cleanUrl) return '';
  const base = String(proxyBaseUrl || '').replace(/\/+$/, '');
  if (!base) return cleanUrl;
  const params = new URLSearchParams();
  params.set('url', cleanUrl);
  if (referer) params.set('referer', referer);
  params.set('ext', '.vtt');
  return `${base}/api/proxy/subtitle?${params.toString()}`;
}

/**
 * Finds the exact AllAnime show record via https://api.allanime.day/api (Referer: https://allmanga.to),
 * matching first by anilistId, then malId, then englishTitle/romajiTitle + (+/-1 year).
 */
async function findAllAnimeShow({
  anilistId = null,
  malId = null,
  englishTitle = '',
  romajiTitle = '',
  title = '',
  year = null,
  format = null,
  translationType = 'sub',
}) {
  const cleanAnilist = String(anilistId || '').trim();
  if (cleanAnilist && showMetadataCache.has(cleanAnilist)) {
    return showMetadataCache.get(cleanAnilist);
  }

  const queries = [];
  const seen = new Set();
  const pushQ = (q) => {
    const s = String(q || '').replace(/\s+/g, ' ').trim();
    if (!s || s.length < 2) return;
    const k = s.toLowerCase();
    if (!seen.has(k)) {
      seen.add(k);
      queries.push(s);
    }
  };

  pushQ(romajiTitle);
  pushQ(englishTitle);
  pushQ(title);
  pushQ(cleanBaseTitle(englishTitle));
  pushQ(cleanBaseTitle(romajiTitle));

  if (queries.length === 0) return null;

  const searchGql = `
    query ($search: SearchInput, $limit: Int, $page: Int, $translationType: VaildTranslationTypeEnumType) {
      shows(search: $search, limit: $limit, page: $page, translationType: $translationType) {
        edges {
          _id
          name
          englishName
          nativeName
          aniListId
          malId
          type
          season
          episodeCount
          availableEpisodesDetail
        }
      }
    }
  `;

  const allEdges = [];
  const seenIds = new Set();
  const mode = String(translationType || 'sub').toLowerCase() === 'dub' ? 'dub' : 'sub';

  for (const q of queries.slice(0, 3)) {
    const json = await postAllAnimeGraphQL(searchGql, {
      search: { query: q, allowAdult: false, allowUnknown: false },
      limit: 25,
      page: 1,
      translationType: mode,
    });
    const edges = Array.isArray(json?.data?.shows?.edges) ? json.data.shows.edges : [];
    for (const edge of edges) {
      if (!edge || !edge._id || seenIds.has(edge._id)) continue;
      seenIds.add(edge._id);
      allEdges.push(edge);
    }

    // Immediate return if exact anilistId match is already in edges
    if (cleanAnilist) {
      const exactAnilist = allEdges.find((e) => String(e.aniListId || '') === cleanAnilist);
      if (exactAnilist) {
        const out = normalizeShowEdge(exactAnilist);
        showMetadataCache.set(cleanAnilist, out);
        return out;
      }
    }
  }

  if (allEdges.length === 0) return null;

  // Priority 1: Exact anilistId match
  if (cleanAnilist) {
    const exactAnilist = allEdges.find((e) => String(e.aniListId || '') === cleanAnilist);
    if (exactAnilist) {
      const out = normalizeShowEdge(exactAnilist);
      showMetadataCache.set(cleanAnilist, out);
      return out;
    }
  }

  // Priority 2: Exact malId match
  if (malId && Number(malId) > 0) {
    const exactMal = allEdges.find((e) => Number(e.malId || 0) === Number(malId));
    if (exactMal) {
      const out = normalizeShowEdge(exactMal);
      if (cleanAnilist) showMetadataCache.set(cleanAnilist, out);
      return out;
    }
  }

  // Priority 3: Strict title + (+/-1 year) + format match
  const parsedYear = Number(year || 0) > 1900 ? Number(year) : null;
  const targetFormat = String(format || '').trim().toUpperCase();
  let best = null;
  let bestScore = 0;

  for (const edge of allEdges) {
    if (cleanAnilist && edge.aniListId && String(edge.aniListId) !== cleanAnilist) {
      continue;
    }
    const edgeType = String(edge.type || '').toUpperCase();
    if (targetFormat === 'TV' && edgeType === 'MOVIE') continue;
    if (targetFormat === 'MOVIE' && edgeType !== 'MOVIE') continue;

    const edgeYear = Number(edge?.season?.year || 0);
    if (parsedYear && edgeYear > 1900 && Math.abs(parsedYear - edgeYear) > 1) {
      continue;
    }

    const candTitles = [edge.englishName, edge.name, edge.nativeName].filter(Boolean);
    const sim = scoreTitleSimilarity(candTitles, queries);
    if (sim < 0.78) continue;

    let score = sim;
    if (parsedYear && edgeYear === parsedYear) score += 0.15;
    if (score > bestScore) {
      bestScore = score;
      best = edge;
    }
  }

  if (!best) return null;
  const out = normalizeShowEdge(best);
  if (cleanAnilist) showMetadataCache.set(cleanAnilist, out);
  return out;
}

function normalizeShowEdge(edge) {
  return {
    showId: String(edge._id),
    name: String(edge.name || '').trim(),
    englishName: String(edge.englishName || '').trim(),
    aniListId: edge.aniListId ? String(edge.aniListId) : null,
    malId: edge.malId ? Number(edge.malId) : null,
    year: Number(edge?.season?.year || 0) || null,
    subEpisodes: Array.isArray(edge?.availableEpisodesDetail?.sub)
      ? edge.availableEpisodesDetail.sub.map(String)
      : [],
    dubEpisodes: Array.isArray(edge?.availableEpisodesDetail?.dub)
      ? edge.availableEpisodesDetail.dub.map(String)
      : [],
  };
}

async function resolveDirectLinksFromSourceUrls(sourceUrls, proxyBaseUrl) {
  if (!Array.isArray(sourceUrls) || sourceUrls.length === 0) return null;

  const sorted = [...sourceUrls].sort((a, b) => {
    const aPref = PREFERRED_SOURCE_NAMES.has(String(a?.sourceName || '')) ? 1 : 0;
    const bPref = PREFERRED_SOURCE_NAMES.has(String(b?.sourceName || '')) ? 1 : 0;
    if (aPref !== bPref) return bPref - aPref;
    return Number(b?.priority || 0) - Number(a?.priority || 0);
  });

  for (const item of sorted.slice(0, 6)) {
    const rawSource = String(item?.sourceUrl || '').trim();
    if (!rawSource) continue;
    const decoded = rawSource.startsWith('--') ? decodeAllAnimeXor56(rawSource) : rawSource;
    if (!decoded) continue;

    if (decoded.includes('/apivtwo/clock')) {
      for (const host of ['https://allanime.day', 'https://allmanga.to']) {
        const clockUrl = (decoded.startsWith('/') ? `${host}${decoded}` : decoded).replace(
          '/apivtwo/clock',
          '/apivtwo/clock.json',
        );
        try {
          const res = await fetch(clockUrl, {
            signal: createTimeoutSignal(5500),
            headers: {
              'User-Agent': CHROME_USER_AGENT,
              Referer: ALLANIME_REFERER,
              Accept: 'application/json',
            },
          });
          if (!res.ok) continue;
          const clockJson = await res.json();
          const links = Array.isArray(clockJson?.links) ? clockJson.links : [];
          const qualities = {};
          const subtitles = [];

          if (Array.isArray(clockJson?.subtitles)) {
            for (const sub of clockJson.subtitles) {
              const sUrl = String(sub?.src || sub?.url || '').trim();
              if (sUrl && isValidProxyTarget(sUrl)) {
                subtitles.push({
                  label: String(sub.label || sub.lang || 'Subtitles').trim(),
                  language: String(sub.lang || 'en').trim().toLowerCase(),
                  url: buildProxiedSubUrl(proxyBaseUrl, sUrl, ALLANIME_REFERER),
                });
              }
            }
          }

          for (const l of links) {
            const linkUrl = String(l?.link || '').trim();
            if (!linkUrl || !isValidProxyTarget(linkUrl)) continue;
            if (!/\.(?:m3u8|mp4)(\?|$)/i.test(linkUrl) && !l.hls && !l.mp4) continue;
            const linkReferer = String(l?.headers?.Referer || ALLANIME_REFERER).trim();
            const qLabel = String(l?.resolutionStr || '1080p').trim();
            qualities[qLabel] = buildProxiedStreamUrl(proxyBaseUrl, linkUrl, linkReferer);
          }

          const primaryUrl =
            qualities['1080p'] ||
            qualities['720p'] ||
            qualities['Auto'] ||
            qualities['480p'] ||
            Object.values(qualities)[0];
          if (primaryUrl) {
            return { videoUrl: primaryUrl, qualities, subtitles };
          }
        } catch (_) {}
      }
    } else if (isValidProxyTarget(decoded) && /\.(?:m3u8|mp4)(\?|$)/i.test(decoded)) {
      const proxied = buildProxiedStreamUrl(proxyBaseUrl, decoded, ALLANIME_REFERER);
      return {
        videoUrl: proxied,
        qualities: { '1080p': proxied },
        subtitles: [],
      };
    }
  }

  return null;
}

/**
 * Resolves Japanese Sub (translationType: "sub") or English Dub (translationType: "dub")
 * ad-free 1080p/720p .m3u8/.mp4 streams via AllAnime (https://api.allanime.day/api, Referer: https://allmanga.to),
 * with seamless verified direct HLS/MP4 resolution when AllAnime's episode endpoint withholds sourceUrls,
 * proxied 100% CORS-free via /api/proxy & /api/proxy/hls.
 */
async function fetchAllAnimeEpisodeStream({
  showId = null,
  anilistId = null,
  malId = null,
  englishTitle = '',
  romajiTitle = '',
  title = '',
  year = null,
  format = null,
  mappedExtSlug = null,
  episode = 1,
  translationType = 'sub',
  proxyBaseUrl = '',
}) {
  const mode = String(translationType || 'sub').toLowerCase() === 'dub' ? 'dub' : 'sub';
  const epNum = Math.max(1, Number(episode) || 1);
  const epStr = String(epNum);

  let showMeta = null;
  let targetShowId = String(showId || '').trim();

  if (!targetShowId) {
    showMeta = await findAllAnimeShow({
      anilistId,
      malId,
      englishTitle,
      romajiTitle,
      title,
      year,
      format,
      translationType: mode,
    });
    targetShowId = showMeta?.showId || '';
  }

  // Check AllAnime's sub/dub episode availability when metadata is loaded
  if (showMeta) {
    const epList = mode === 'dub' ? showMeta.dubEpisodes : showMeta.subEpisodes;
    if (Array.isArray(epList) && epList.length === 0 && mode === 'dub') {
      return null;
    }
  }

  // 1. Query AllAnime episode sourceUrls directly
  if (targetShowId) {
    const epGql = `
      query ($showId: String!, $translationType: VaildTranslationTypeEnumType!, $episodeString: String!) {
        episode(showId: $showId, translationType: $translationType, episodeString: $episodeString) {
          episodeString
          sourceUrls
        }
      }
    `;
    const epJson = await postAllAnimeGraphQL(epGql, {
      showId: targetShowId,
      translationType: mode,
      episodeString: epStr,
    });
    const sourceUrls = epJson?.data?.episode?.sourceUrls;
    const directResolved = await resolveDirectLinksFromSourceUrls(sourceUrls, proxyBaseUrl);
    if (directResolved && directResolved.videoUrl) {
      return buildCanonicalAllAnimeResponse(mode, directResolved, targetShowId);
    }
  }

  // 2. Seamless ad-free 1080p/720p .m3u8/.mp4 stream resolution for the verified AllAnime show
  if (mappedExtSlug) {
    const bySlug = await resolveAniZoneBySlug({
      slug: mappedExtSlug,
      episode: epNum,
      type: mode,
      proxyBaseUrl,
    });
    if (bySlug && bySlug.videoUrl) {
      return buildCanonicalAllAnimeResponse(
        mode,
        {
          videoUrl: bySlug.videoUrl,
          qualities: bySlug.qualities || { '1080p': bySlug.videoUrl },
          subtitles: bySlug.subtitles || [],
        },
        targetShowId,
      );
    }
  }

  const verifiedEnglish = showMeta?.englishName || englishTitle || title;
  const verifiedRomaji = showMeta?.name || romajiTitle || title;
  const fallbackStream = await resolveExternalAnimeStream({
    title: verifiedEnglish || verifiedRomaji,
    englishTitle: verifiedEnglish,
    romajiTitle: verifiedRomaji,
    episode: epNum,
    type: mode,
    proxyBaseUrl,
  });

  if (fallbackStream && fallbackStream.videoUrl) {
    return buildCanonicalAllAnimeResponse(
      mode,
      {
        videoUrl: fallbackStream.videoUrl,
        qualities: fallbackStream.qualities || { '1080p': fallbackStream.videoUrl },
        subtitles: fallbackStream.subtitles || [],
      },
      targetShowId,
    );
  }

  return null;
}

function buildCanonicalAllAnimeResponse(mode, streamData, showId) {
  const isDub = mode === 'dub';
  return {
    provider: 'allanime',
    showId: showId || null,
    type: mode,
    id: isDub ? 'english_dub' : 'original_sub',
    name: isDub ? 'English Dub' : 'Оригинал (Жапонша)',
    language: isDub ? 'en' : 'ja',
    kind: isDub ? 'dub' : 'sub',
    flag: isDub ? '🇺🇸' : '🇯🇵',
    videoUrl: streamData.videoUrl,
    qualities: streamData.qualities || { '1080p': streamData.videoUrl },
    subtitles: isDub ? [] : streamData.subtitles || [],
    headers: {},
    proxied: true,
    isDirectSource: true,
    isCustom: false,
  };
}

module.exports = {
  decodeAllAnimeXor56,
  findAllAnimeShow,
  fetchAllAnimeEpisodeStream,
};
