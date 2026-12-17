'use strict';

const {
  POSITIVE_TTL_MS,
  NEGATIVE_TTL_MS,
  BROWSER_USER_AGENT,
  BoundedRamCache,
  createTimeoutSignal,
  buildMultiFallbackQueries,
  scoreTitleSimilarity,
  wrapProxyUrl,
} = require('./helpers');

const SOVET_TIMEOUT_MS = 3500;
const SOVET_DEFAULT_BASE = 'https://service.sovetromantica.com/v1';

// RAM-only caches (never persisted to PostgreSQL)
const animeMatchCache = new BoundedRamCache({
  maxEntries: 250,
  defaultTtlMs: POSITIVE_TTL_MS,
});
const episodesListCache = new BoundedRamCache({
  maxEntries: 250,
  defaultTtlMs: POSITIVE_TTL_MS,
});

// 5-minute RAM circuit-breaker when SovetRomantica DNS/host is unreachable
let hostUnavailableUntil = 0;

function getSovetBaseUrl() {
  return String(process.env.SOVETROMANTICA_API_URL || SOVET_DEFAULT_BASE)
    .trim()
    .replace(/\/+$/, '');
}

async function fetchSovetJson(url) {
  if (Date.now() < hostUnavailableUntil) {
    return { ok: false, skipped: true, data: null };
  }
  try {
    const res = await fetch(url, {
      signal: createTimeoutSignal(SOVET_TIMEOUT_MS),
      headers: {
        'User-Agent': BROWSER_USER_AGENT,
        Accept: 'application/json',
      },
    });
    if (!res.ok) {
      return { ok: false, status: res.status, data: null };
    }
    const data = await res.json();
    return { ok: true, status: res.status, data };
  } catch (err) {
    // DNS failure (ENOTFOUND) or connection timeout -> trip 5-min RAM circuit breaker
    const code = err?.cause?.code || err?.name || '';
    if (
      code === 'ENOTFOUND' ||
      code === 'EAI_AGAIN' ||
      code === 'ECONNREFUSED' ||
      code === 'TimeoutError'
    ) {
      hostUnavailableUntil = Date.now() + NEGATIVE_TTL_MS;
    }
    return { ok: false, error: err?.message || 'fetch failed', data: null };
  }
}

function isDirectVideoUrl(raw) {
  const s = String(raw || '').trim();
  if (!/^https?:\/\//i.test(s)) return false;
  return /\.(?:m3u8|mp4|webm)(?:\?|$)/i.test(s) || /\/playlist\.m3u8/i.test(s);
}

function extractDirectStreamUrl(ep) {
  if (!ep || typeof ep !== 'object') return '';
  const candidates = [
    ep.embed,
    ep.episode_url,
    ep.video_url,
    ep.src,
    ep.url,
    ep.hls,
  ];
  for (const c of candidates) {
    if (isDirectVideoUrl(c)) return String(c).trim();
  }
  return '';
}

function classifyEpisodeKind(ep) {
  const rawType = ep?.episode_type;
  const rawKind = String(ep?.embed_type || ep?.kind || ep?.type || '')
    .trim()
    .toLowerCase();
  if (rawKind.includes('sub') || rawKind.includes('суб') || Number(rawType) === 1) {
    return 'sub';
  }
  return 'dub';
}

async function resolveSovetAnimeId({
  anilistId,
  malId,
  romaji,
  english,
  russian,
  title,
  synonyms,
  year,
}) {
  const cacheKey = `sr_id:${anilistId || malId || romaji || english}`;
  const cached = animeMatchCache.get(cacheKey);
  if (cached !== undefined) return cached;

  const base = getSovetBaseUrl();
  const queries = buildMultiFallbackQueries({
    romaji,
    english,
    russian,
    title,
    synonyms,
    preferRussian: false,
  }).slice(0, 3);

  const targetTitles = [romaji, english, russian, title].filter(Boolean);
  const candidates = [];
  const seen = new Set();

  for (const q of queries) {
    const resp = await fetchSovetJson(
      `${base}/animesearch?anime_name=${encodeURIComponent(q)}`,
    );
    if (resp.skipped || !resp.ok) {
      if (Date.now() < hostUnavailableUntil) break;
      continue;
    }
    const list = Array.isArray(resp.data) ? resp.data : [];
    for (const item of list) {
      const aid = Number(item?.anime_id || 0);
      if (!aid || seen.has(aid)) continue;
      seen.add(aid);
      candidates.push(item);
    }
    if (candidates.length > 0 && malId) {
      const exactMal = candidates.find(
        (c) => Number(c?.anime_shikimori || 0) === Number(malId),
      );
      if (exactMal) {
        animeMatchCache.set(cacheKey, Number(exactMal.anime_id), POSITIVE_TTL_MS);
        return Number(exactMal.anime_id);
      }
    }
    if (candidates.length >= 8) break;
  }

  if (candidates.length === 0) {
    animeMatchCache.set(cacheKey, null, NEGATIVE_TTL_MS);
    return null;
  }

  if (malId) {
    const exactMal = candidates.find(
      (c) => Number(c?.anime_shikimori || 0) === Number(malId),
    );
    if (exactMal) {
      const id = Number(exactMal.anime_id);
      animeMatchCache.set(cacheKey, id, POSITIVE_TTL_MS);
      return id;
    }
  }

  let best = null;
  let bestScore = 0;
  for (const item of candidates) {
    const itemYear = Number(item?.anime_year || 0);
    if (year && itemYear > 1900 && Math.abs(year - itemYear) > 1) continue;
    const candTitles = [
      item?.anime_name,
      item?.anime_name_russian,
      item?.anime_name_english,
    ].filter(Boolean);
    const score = scoreTitleSimilarity(candTitles, targetTitles);
    if (score > bestScore) {
      bestScore = score;
      best = item;
    }
  }

  if (!best || bestScore < 0.65) {
    animeMatchCache.set(cacheKey, null, NEGATIVE_TTL_MS);
    return null;
  }

  const resolvedId = Number(best.anime_id);
  animeMatchCache.set(cacheKey, resolvedId, POSITIVE_TTL_MS);
  return resolvedId;
}

/**
 * Resolves SovetRomantica Russian Dub & Russian Sub direct streams for an episode.
 * Never performs slow HEAD/probe checks; strictly bounded by 3.5s timeout + RAM cache.
 */
async function resolveSovetRomanticaStreams({
  anilistId = null,
  malId = null,
  episode = 1,
  romaji = '',
  english = '',
  russian = '',
  title = '',
  synonyms = [],
  year = null,
  proxyBaseUrl = '',
} = {}) {
  if (Date.now() < hostUnavailableUntil) {
    return { dub: null, sub: null, skipped: true };
  }

  const animeId = await resolveSovetAnimeId({
    anilistId,
    malId,
    romaji,
    english,
    russian,
    title,
    synonyms,
    year,
  });

  if (!animeId) {
    return { dub: null, sub: null };
  }

  const epCacheKey = `sr_eps:${animeId}`;
  let episodes = episodesListCache.get(epCacheKey);
  if (episodes === undefined) {
    const base = getSovetBaseUrl();
    const resp = await fetchSovetJson(`${base}/anime/${animeId}/episodes`);
    if (resp.ok && Array.isArray(resp.data)) {
      episodes = resp.data;
      episodesListCache.set(epCacheKey, episodes, POSITIVE_TTL_MS);
    } else {
      episodes = [];
      episodesListCache.set(epCacheKey, episodes, NEGATIVE_TTL_MS);
    }
  }

  const epNum = Math.max(1, Number(episode) || 1);
  const matching = (Array.isArray(episodes) ? episodes : []).filter(
    (e) => Number(e?.episode_count ?? e?.episode ?? 0) === epNum,
  );

  let dubTrack = null;
  let subTrack = null;

  for (const ep of matching) {
    const rawUrl = extractDirectStreamUrl(ep);
    if (!rawUrl) continue;
    const kind = classifyEpisodeKind(ep);
    const proxiedUrl = wrapProxyUrl(proxyBaseUrl, rawUrl, {
      referer: 'https://sovetromantica.com/',
    });
    const streamType = /\.m3u8(\?|$)/i.test(rawUrl) ? 'hls' : 'mp4';

    if (kind === 'sub' && !subTrack) {
      subTrack = {
        id: 'sovetromantica_sub',
        label: 'SovetRomantica (RU Sub)',
        lang: 'ru',
        kind: 'sub',
        type: streamType,
        url: proxiedUrl,
        qualities: [{ label: '720p', url: proxiedUrl }],
        subtitles: [],
      };
    } else if (kind === 'dub' && !dubTrack) {
      dubTrack = {
        id: 'sovetromantica_dub',
        label: 'SovetRomantica',
        lang: 'ru',
        kind: 'dub',
        type: streamType,
        url: proxiedUrl,
        qualities: [{ label: '720p', url: proxiedUrl }],
        subtitles: [],
      };
    }
  }

  return { dub: dubTrack, sub: subTrack };
}

module.exports = {
  resolveSovetRomanticaStreams,
};
