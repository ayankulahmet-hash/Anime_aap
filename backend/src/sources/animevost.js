'use strict';

const {
  SOURCE_TIMEOUT_MS,
  BROWSER_USER_AGENT,
  createTimeoutSignal,
  extractSeasonNumber,
  buildMultiFallbackQueries,
  scoreTitleSimilarity,
  resolveRussianTitle,
  wrapProxyUrl,
} = require('./helpers');

const ANIMEVOST_SEARCH_ENDPOINTS = [
  { search: 'https://api.animevost.org/v1/search', playlist: 'https://api.animevost.org/v1/playlist' },
  { search: 'https://v2.vost.pw/api/v1/search', playlist: 'https://v2.vost.pw/api/v1/playlist' },
  { search: 'https://api.vost.pw/v1/search', playlist: 'https://api.vost.pw/v1/playlist' },
  { search: 'https://api.animetop.info/v1/search', playlist: 'https://api.animetop.info/v1/playlist' },
];

// Cache resolved AnimeVost release IDs per AniList ID
const releaseIdCache = new Map();
const RELEASE_CACHE_TTL_MS = 30 * 60 * 1000;

function parseAnimeVostEntryTitles(rawTitle) {
  const withoutBracket = String(rawTitle || '').replace(/\s*\[.*?\]\s*$/g, '').trim();
  const parts = withoutBracket
    .split(/\s*\/\s*/)
    .map((p) => p.trim())
    .filter(Boolean);
  const out = [...parts];
  for (const p of parts) {
    const strippedParen = p.replace(/\s*\([^)]*сезон[^)]*\)/giu, '').trim();
    if (strippedParen && !out.includes(strippedParen)) {
      out.push(strippedParen);
    }
  }
  return out;
}

function isVostFormatCompatible(targetFormat, vostType, rawTitle = '') {
  const tf = String(targetFormat || '').trim().toUpperCase();
  const vt = String(vostType || '').trim().toLowerCase();
  // Strip bracketed suffixes like "[1-170 из 170] [OVA 1 из 1]" before checking title format
  const rt = String(rawTitle || '').replace(/\s*\[[^\]]*\]\s*/g, ' ').trim().toLowerCase();
  if (!tf) return true;

  const targetIsMovie = tf === 'MOVIE';
  const vostIsMovie =
    vt.includes('фильм') || vt.includes('movie') || /\(фильм\)|\bmovie\b/iu.test(rt);
  if (vt && targetIsMovie !== vostIsMovie) return false;

  const vostExplicitTv = vt === 'тв' || vt === 'tv' || vt.includes('тв-сериал');
  const isOvaOrSpecial =
    vt.includes('ova') ||
    vt.includes('спэшл') ||
    (!vostExplicitTv && /\b(?:ova|ова|special|спэшл)\b/iu.test(rt));
  if ((tf === 'TV' || tf === 'TV_SHORT') && isOvaOrSpecial) return false;

  return true;
}

async function postFormJson(url, formParams, timeoutMs = SOURCE_TIMEOUT_MS) {
  try {
    const res = await fetch(url, {
      method: 'POST',
      signal: createTimeoutSignal(timeoutMs),
      headers: {
        'Content-Type': 'application/x-www-form-urlencoded',
        'User-Agent': BROWSER_USER_AGENT,
        Accept: 'application/json',
      },
      body: new URLSearchParams(formParams).toString(),
    });
    if (!res.ok) return null;
    return await res.json();
  } catch (_) {
    return null;
  }
}

async function searchAnimeVostId({
  queries,
  targetYear,
  targetFormat,
  targetSeason,
}) {
  const candidates = [];
  const seenIds = new Set();

  for (const ep of ANIMEVOST_SEARCH_ENDPOINTS) {
    let endpointResponded = false;
    for (const q of queries.slice(0, 4)) {
      const json = await postFormJson(ep.search, { name: q }, SOURCE_TIMEOUT_MS);
      if (json && Array.isArray(json.data)) {
        endpointResponded = true;
        for (const item of json.data) {
          const numId = Number(item?.id || 0);
          if (!numId || seenIds.has(numId)) continue;
          seenIds.add(numId);
          candidates.push(item);
        }
        if (candidates.length >= 12) break;
      }
    }
    if (endpointResponded && candidates.length > 0) break;
  }

  if (candidates.length === 0) return null;

  let best = null;
  let bestScore = 0;

  for (const item of candidates) {
    if (!isVostFormatCompatible(targetFormat, item.type, item.title)) continue;

    const itemYear = Number(String(item.year || '').match(/\d{4}/)?.[0] || 0);
    if (targetYear && itemYear > 1900 && Math.abs(targetYear - itemYear) > 1) {
      continue;
    }

    const entryTitles = parseAnimeVostEntryTitles(item.title);
    const sim = scoreTitleSimilarity(entryTitles, queries);
    if (sim < 0.68) continue;

    let score = sim;
    if (targetYear && itemYear === targetYear) score += 0.16;
    const itemSeason = extractSeasonNumber(item.title);
    if (itemSeason === targetSeason) {
      score += 0.10;
    } else if (targetSeason > 1 || itemSeason > 1) {
      score -= 0.20;
    }

    if (score > bestScore && score >= 0.72) {
      bestScore = score;
      best = Number(item.id);
    }
  }

  return best;
}

async function fetchAnimeVostPlaylist(vostId) {
  for (const ep of ANIMEVOST_SEARCH_ENDPOINTS) {
    const res = await postFormJson(ep.playlist, { id: String(vostId) }, SOURCE_TIMEOUT_MS);
    if (Array.isArray(res) && res.length > 0) {
      return res;
    }
  }
  return null;
}

/**
 * Resolves AnimeVost direct MP4 (HD/SD) stream via Shikimori Russian title + Multi-Fallback Search.
 * Returns null if the anime or requested episode does not exist on AnimeVost.
 */
async function resolveAnimeVostStream({
  anilistId = null,
  malId = null,
  episode = 1,
  romaji = '',
  english = '',
  russian = '',
  title = '',
  synonyms = [],
  year = null,
  format = null,
  mappedAnimevostId = null,
  proxyBaseUrl = '',
}) {
  const epNum = Math.max(1, Number(episode) || 1);
  const targetYear = Number(year || 0) > 1900 ? Number(year) : null;
  const targetSeason = extractSeasonNumber(russian || english || romaji || title);

  let vostId = Number(mappedAnimevostId || 0) > 0 ? Number(mappedAnimevostId) : null;
  const cacheKey = anilistId ? `al:${anilistId}` : null;

  if (!vostId && cacheKey) {
    const cached = releaseIdCache.get(cacheKey);
    if (cached && Date.now() < cached.expiresAt) {
      vostId = cached.vostId;
    }
  }

  if (!vostId) {
    // AnimeVost works best with Russian titles: resolve via Shikimori / synonyms first
    const resolvedRussian = await resolveRussianTitle({
      malId,
      russian,
      synonyms,
    });

    const queries = buildMultiFallbackQueries({
      romaji,
      english,
      russian: resolvedRussian || russian,
      title,
      synonyms,
      preferRussian: true,
    });

    if (queries.length === 0) return null;

    vostId = await searchAnimeVostId({
      queries,
      targetYear,
      targetFormat: format,
      targetSeason,
    });

    if (vostId && cacheKey) {
      releaseIdCache.set(cacheKey, {
        vostId,
        expiresAt: Date.now() + RELEASE_CACHE_TTL_MS,
      });
    }
  }

  if (!vostId) return null;

  const playlist = await fetchAnimeVostPlaylist(vostId);
  if (!Array.isArray(playlist) || playlist.length === 0) return null;

  let matchedItem = null;
  const availableEpisodes = [];
  for (const item of playlist) {
    if (!item || typeof item !== 'object') continue;
    const nameStr = String(item.name || '');
    const numMatch = nameStr.match(/(\d+)/);
    const parsedNum = numMatch ? Number(numMatch[1]) : null;
    if (parsedNum && parsedNum > 0) {
      availableEpisodes.push(parsedNum);
      if (parsedNum === epNum && !matchedItem) {
        matchedItem = item;
      }
    }
  }

  if (!matchedItem && playlist.length === 1 && epNum === 1) {
    matchedItem = playlist[0];
    if (availableEpisodes.length === 0) availableEpisodes.push(1);
  }
  if (!matchedItem) return null;

  const normalizeMediaUrl = (u) => {
    let s = String(u || '').replace(/\\\//g, '/').trim();
    if (!s) return '';
    if (s.startsWith('//')) s = `https:${s}`;
    return /^https?:\/\//i.test(s) ? s : '';
  };

  const rawHd = normalizeMediaUrl(matchedItem.hd);
  const rawStd = normalizeMediaUrl(matchedItem.std);
  if (!rawHd && !rawStd) return null;

  // Verify at least one MP4 URL is actually alive (older AnimeVost releases sometimes return 404)
  async function isMp4Alive(rawUrl) {
    if (!rawUrl) return false;
    try {
      const probe = await fetch(rawUrl, {
        method: 'GET',
        redirect: 'follow',
        headers: {
          'User-Agent': BROWSER_USER_AGENT,
          Range: 'bytes=0-1',
        },
        signal: createTimeoutSignal(3500),
      });
      if (probe.body && typeof probe.body.cancel === 'function') {
        probe.body.cancel().catch(() => {});
      }
      return probe.ok || probe.status === 206;
    } catch (_) {
      return false;
    }
  }

  const [hdAlive, stdAlive] = await Promise.all([
    isMp4Alive(rawHd),
    isMp4Alive(rawStd),
  ]);

  const qualities = [];
  if (rawHd && hdAlive) {
    qualities.push({ label: '720p', url: wrapProxyUrl(proxyBaseUrl, rawHd) });
  }
  if (rawStd && stdAlive) {
    qualities.push({ label: '480p', url: wrapProxyUrl(proxyBaseUrl, rawStd) });
  }

  if (qualities.length === 0) return null;

  availableEpisodes.sort((a, b) => a - b);

  const primaryRaw = hdAlive ? rawHd : rawStd;
  return {
    id: 'animevost',
    label: 'AnimeVost',
    lang: 'ru',
    type: /\.m3u8(\?|$)/i.test(primaryRaw) ? 'hls' : 'mp4',
    url: qualities[0].url,
    qualities,
    subtitles: [],
    availableEpisodes,
  };
}

module.exports = {
  resolveAnimeVostStream,
};
