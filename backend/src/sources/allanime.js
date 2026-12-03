'use strict';

const {
  isValidProxyTarget,
  resolveExternalAnimeStream,
} = require('../external_stream');
const {
  SOURCE_TIMEOUT_MS,
  BROWSER_USER_AGENT,
  createTimeoutSignal,
  buildMultiFallbackQueries,
  scoreTitleSimilarity,
  wrapProxyUrl,
  wrapSubtitleProxyUrl,
} = require('./helpers');

const ALLANIME_API_URL = 'https://api.allanime.day/api';
const ALLANIME_REFERERS = ['https://allanime.to', 'https://allmanga.to'];
const CLOCK_HOSTS = ['https://allanime.day', 'https://allmanga.to'];

const PREFERRED_SOURCES = new Set([
  'S-mp4',
  'Luf-mp4',
  'Default',
  'Yt-mp4',
  'Sak',
  'Kir',
  'Ak',
]);

// Cache AllAnime show records per AniList ID (30 min)
const showCache = new Map();
const SHOW_CACHE_TTL_MS = 30 * 60 * 1000;

/**
 * Decodes AllAnime `--` hex-XOR-56 encoded sourceUrl strings.
 */
function decodeAllAnimeHex(raw) {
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

async function postAllAnimeGraphQL(query, variables, timeoutMs = SOURCE_TIMEOUT_MS) {
  for (const referer of ALLANIME_REFERERS) {
    try {
      const res = await fetch(ALLANIME_API_URL, {
        method: 'POST',
        signal: createTimeoutSignal(timeoutMs),
        headers: {
          'User-Agent': BROWSER_USER_AGENT,
          Referer: referer,
          Origin: referer,
          'Content-Type': 'application/json',
          Accept: 'application/json',
        },
        body: JSON.stringify({ query, variables }),
      });
      if (!res.ok) continue;
      const json = await res.json();
      if (json && json.data) return json;
    } catch (_) {}
  }
  return null;
}

function normalizeEdge(edge) {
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

async function findAllAnimeShow({
  anilistId = null,
  malId = null,
  romaji = '',
  english = '',
  title = '',
  year = null,
  format = null,
}) {
  const cleanAl = String(anilistId || '').trim();
  if (cleanAl) {
    const cached = showCache.get(cleanAl);
    if (cached && Date.now() < cached.expiresAt) {
      return cached.show;
    }
  }

  const queries = buildMultiFallbackQueries({
    romaji,
    english,
    title,
    preferRussian: false,
  });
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

  for (const q of queries.slice(0, 3)) {
    const json = await postAllAnimeGraphQL(
      searchGql,
      {
        search: { query: q, allowAdult: false, allowUnknown: false },
        limit: 25,
        page: 1,
        translationType: 'sub',
      },
      SOURCE_TIMEOUT_MS,
    );
    const edges = Array.isArray(json?.data?.shows?.edges)
      ? json.data.shows.edges
      : [];
    for (const edge of edges) {
      if (!edge || !edge._id || seenIds.has(edge._id)) continue;
      seenIds.add(edge._id);
      allEdges.push(edge);
    }

    if (cleanAl) {
      const exactAl = allEdges.find((e) => String(e.aniListId || '') === cleanAl);
      if (exactAl) {
        const show = normalizeEdge(exactAl);
        showCache.set(cleanAl, { show, expiresAt: Date.now() + SHOW_CACHE_TTL_MS });
        return show;
      }
    }
  }

  if (allEdges.length === 0) return null;

  // Priority 1: Exact aniListId
  if (cleanAl) {
    const exactAl = allEdges.find((e) => String(e.aniListId || '') === cleanAl);
    if (exactAl) {
      const show = normalizeEdge(exactAl);
      showCache.set(cleanAl, { show, expiresAt: Date.now() + SHOW_CACHE_TTL_MS });
      return show;
    }
  }

  // Priority 2: Exact malId
  const cleanMal = Number(malId || 0);
  if (cleanMal > 0) {
    const exactMal = allEdges.find((e) => Number(e.malId || 0) === cleanMal);
    if (exactMal) {
      const show = normalizeEdge(exactMal);
      if (cleanAl) {
        showCache.set(cleanAl, { show, expiresAt: Date.now() + SHOW_CACHE_TTL_MS });
      }
      return show;
    }
  }

  // Priority 3: Strict title + year + format match
  const parsedYear = Number(year || 0) > 1900 ? Number(year) : null;
  const targetFormat = String(format || '').trim().toUpperCase();
  let best = null;
  let bestScore = 0;

  for (const edge of allEdges) {
    if (cleanAl && edge.aniListId && String(edge.aniListId) !== cleanAl) {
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
    if (sim < 0.74) continue;

    let score = sim;
    if (parsedYear && edgeYear === parsedYear) score += 0.15;
    if (score > bestScore) {
      bestScore = score;
      best = edge;
    }
  }

  if (!best) return null;
  const show = normalizeEdge(best);
  if (cleanAl) {
    showCache.set(cleanAl, { show, expiresAt: Date.now() + SHOW_CACHE_TTL_MS });
  }
  return show;
}

function normalizeClockUrl(decoded, host) {
  let full = decoded.startsWith('/') ? `${host}${decoded}` : decoded;
  if (/\/apiv(?:two|2)\/clock(?!\.json)/i.test(full)) {
    full = full.replace(/\/(apiv(?:two|2))\/clock/i, '/$1/clock.json');
  } else if (/\/clock(?!\.json)/i.test(full) && !full.includes('.json')) {
    full = full.replace(/\/clock/i, '/clock.json');
  }
  return full;
}

async function resolveLinksFromSourceUrls(sourceUrls, proxyBaseUrl) {
  if (!Array.isArray(sourceUrls) || sourceUrls.length === 0) return null;

  const sorted = [...sourceUrls].sort((a, b) => {
    const aPref = PREFERRED_SOURCES.has(String(a?.sourceName || '')) ? 1 : 0;
    const bPref = PREFERRED_SOURCES.has(String(b?.sourceName || '')) ? 1 : 0;
    if (aPref !== bPref) return bPref - aPref;
    return Number(b?.priority || 0) - Number(a?.priority || 0);
  });

  for (const item of sorted.slice(0, 8)) {
    const rawSource = String(item?.sourceUrl || '').trim();
    if (!rawSource) continue;
    const decoded = rawSource.startsWith('--') ? decodeAllAnimeHex(rawSource) : rawSource;
    if (!decoded) continue;

    // 1. Clock JSON endpoint (/apivtwo/clock, /apiv2/clock, /clock.json)
    if (/clock/i.test(decoded)) {
      for (const host of CLOCK_HOSTS) {
        const clockUrl = normalizeClockUrl(decoded, host);
        if (!/^https?:\/\//i.test(clockUrl)) continue;
        try {
          const res = await fetch(clockUrl, {
            signal: createTimeoutSignal(SOURCE_TIMEOUT_MS),
            headers: {
              'User-Agent': BROWSER_USER_AGENT,
              Referer: ALLANIME_REFERERS[0],
              Accept: 'application/json',
            },
          });
          if (!res.ok) continue;
          const clockJson = await res.json();
          const links = Array.isArray(clockJson?.links) ? clockJson.links : [];
          const qualities = [];
          const seenQ = new Set();
          const subtitles = [];

          if (Array.isArray(clockJson?.subtitles)) {
            for (const sub of clockJson.subtitles) {
              const sUrl = String(sub?.src || sub?.url || '').trim();
              if (sUrl && isValidProxyTarget(sUrl)) {
                subtitles.push({
                  label: String(sub.label || sub.lang || 'Subtitles').trim(),
                  language: String(sub.lang || 'en').trim().toLowerCase(),
                  url: wrapSubtitleProxyUrl(proxyBaseUrl, sUrl, {
                    referer: ALLANIME_REFERERS[0],
                  }),
                });
              }
            }
          }

          let streamType = 'hls';
          for (const l of links) {
            const linkUrl = String(l?.link || '').trim();
            if (!linkUrl || !isValidProxyTarget(linkUrl)) continue;
            const isHls = Boolean(l.hls) || /\.m3u8(\?|$)/i.test(linkUrl);
            const isMp4 = Boolean(l.mp4) || /\.mp4(\?|$)/i.test(linkUrl);
            if (!isHls && !isMp4) continue;

            const linkReferer = String(
              l?.headers?.Referer || ALLANIME_REFERERS[0],
            ).trim();
            const qLabel = String(l?.resolutionStr || (isHls ? '1080p' : '720p')).trim();
            if (seenQ.has(qLabel)) continue;
            seenQ.add(qLabel);
            if (qualities.length === 0) {
              streamType = isHls ? 'hls' : 'mp4';
            }
            qualities.push({
              label: qLabel,
              url: wrapProxyUrl(proxyBaseUrl, linkUrl, { referer: linkReferer }),
            });
          }

          if (qualities.length > 0) {
            // Prefer highest resolution first
            qualities.sort((a, b) => {
              const pa = parseInt(a.label, 10) || 0;
              const pb = parseInt(b.label, 10) || 0;
              return pb - pa;
            });
            return {
              url: qualities[0].url,
              type: streamType,
              qualities,
              subtitles,
            };
          }
        } catch (_) {}
      }
    } else if (isValidProxyTarget(decoded) && /\.(?:m3u8|mp4)(\?|$)/i.test(decoded)) {
      const isHls = /\.m3u8(\?|$)/i.test(decoded);
      const proxied = wrapProxyUrl(proxyBaseUrl, decoded, {
        referer: ALLANIME_REFERERS[0],
      });
      return {
        url: proxied,
        type: isHls ? 'hls' : 'mp4',
        qualities: [{ label: isHls ? '1080p' : '720p', url: proxied }],
        subtitles: [],
      };
    }
  }

  return null;
}

async function resolveSingleMode({
  show,
  episode,
  mode,
  english,
  romaji,
  title,
  proxyBaseUrl,
}) {
  const epStr = String(episode);
  const availableList = mode === 'dub' ? show.dubEpisodes : show.subEpisodes;

  // Strictly check that this episode exists in sub/dub separately!
  if (Array.isArray(availableList) && availableList.length > 0) {
    if (!availableList.includes(epStr)) {
      return null;
    }
  } else if (Array.isArray(availableList) && availableList.length === 0) {
    // Explicitly no episodes in this translation mode (e.g., sub-only anime has dubEpisodes: [])
    return null;
  }

  // 1. Direct AllAnime episode GraphQL + hex/clock.json decoding
  const epGql = `
    query ($showId: String!, $translationType: VaildTranslationTypeEnumType!, $episodeString: String!) {
      episode(showId: $showId, translationType: $translationType, episodeString: $episodeString) {
        episodeString
        sourceUrls
      }
    }
  `;

  const epJson = await postAllAnimeGraphQL(
    epGql,
    {
      showId: show.showId,
      translationType: mode,
      episodeString: epStr,
    },
    SOURCE_TIMEOUT_MS,
  );

  const sourceUrls = epJson?.data?.episode?.sourceUrls;
  let resolved = await resolveLinksFromSourceUrls(sourceUrls, proxyBaseUrl);

  // 2. Verified fallback stream resolution ONLY when AllAnime confirmed this show+mode+episode exists
  if (!resolved || !resolved.url) {
    const ext = await resolveExternalAnimeStream({
      title: show.englishName || english || show.name || romaji || title,
      englishTitle: show.englishName || english,
      romajiTitle: show.name || romaji,
      episode,
      type: mode,
      proxyBaseUrl,
    });
    if (ext && ext.videoUrl) {
      const normalizeProxyPath = (u) =>
        String(u || '').trim().replace('/api/proxy/hls?', '/api/proxy?');

      const qualEntries = Object.entries(ext.qualities || {})
        .filter(([, u]) => Boolean(String(u || '').trim()))
        .map(([label, u]) => ({ label, url: normalizeProxyPath(u) }));
      const qualities =
        qualEntries.length > 0
          ? qualEntries
          : [{ label: '1080p', url: normalizeProxyPath(ext.videoUrl) }];

      // Extract inner target URL to determine true media type and verify reachability
      let innerUrl = qualities[0].url;
      let innerReferer = '';
      try {
        const parsed = new URL(qualities[0].url);
        innerUrl = parsed.searchParams.get('url') || qualities[0].url;
        innerReferer = parsed.searchParams.get('referer') || '';
      } catch (_) {}

      const isMp4Inner = /\.mp4(\?|$)/i.test(innerUrl);
      let isReachable = true;
      if (isValidProxyTarget(innerUrl)) {
        try {
          const probeHeaders = {
            'User-Agent': BROWSER_USER_AGENT,
            Accept: '*/*',
          };
          if (innerReferer) {
            probeHeaders.Referer = innerReferer;
            try {
              const ru = new URL(innerReferer);
              probeHeaders.Origin = `${ru.protocol}//${ru.host}`;
            } catch (_) {}
          }
          if (isMp4Inner) probeHeaders.Range = 'bytes=0-1';
          const probe = await fetch(innerUrl, {
            method: 'GET',
            redirect: 'follow',
            headers: probeHeaders,
            signal: createTimeoutSignal(5000),
          });
          if (probe.body && typeof probe.body.cancel === 'function') {
            probe.body.cancel().catch(() => {});
          }
          isReachable = probe.ok || probe.status === 206;
        } catch (_) {
          isReachable = false;
        }
      }

      if (isReachable) {
        resolved = {
          url: qualities[0].url,
          type: isMp4Inner ? 'mp4' : 'hls',
          qualities,
          subtitles: mode === 'dub' ? [] : ext.subtitles || [],
        };
      }
    }
  }

  if (!resolved || !resolved.url) return null;

  const isDub = mode === 'dub';
  return {
    id: isDub ? 'allanime_dub' : 'allanime_sub',
    label: isDub ? 'English Dub' : 'Оригинал (Жапонша)',
    lang: isDub ? 'en' : 'ja',
    type: resolved.type || 'hls',
    url: resolved.url,
    qualities: resolved.qualities || [{ label: 'Auto', url: resolved.url }],
    subtitles: isDub ? [] : resolved.subtitles || [],
    availableEpisodes: availableList
      .map((s) => Number(s))
      .filter((n) => Number.isFinite(n) && n > 0)
      .sort((a, b) => a - b),
  };
}

/**
 * Resolves AllAnime Japanese Sub (allanime_sub) and English Dub (allanime_dub)
 * separately in parallel, returning null for whichever track is unavailable.
 */
async function resolveAllAnimeSubAndDub({
  anilistId = null,
  malId = null,
  episode = 1,
  romaji = '',
  english = '',
  title = '',
  year = null,
  format = null,
  proxyBaseUrl = '',
}) {
  const epNum = Math.max(1, Number(episode) || 1);
  const show = await findAllAnimeShow({
    anilistId,
    malId,
    romaji,
    english,
    title,
    year,
    format,
  });

  if (!show) {
    return { sub: null, dub: null };
  }

  const [subRes, dubRes] = await Promise.allSettled([
    resolveSingleMode({
      show,
      episode: epNum,
      mode: 'sub',
      english,
      romaji,
      title,
      proxyBaseUrl,
    }),
    resolveSingleMode({
      show,
      episode: epNum,
      mode: 'dub',
      english,
      romaji,
      title,
      proxyBaseUrl,
    }),
  ]);

  return {
    sub: subRes.status === 'fulfilled' ? subRes.value : null,
    dub: dubRes.status === 'fulfilled' ? dubRes.value : null,
  };
}

module.exports = {
  decodeAllAnimeHex,
  findAllAnimeShow,
  resolveAllAnimeSubAndDub,
};
