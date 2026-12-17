'use strict';

const {
  POSITIVE_TTL_MS,
  NEGATIVE_TTL_MS,
  BROWSER_USER_AGENT,
  BoundedRamCache,
  createTimeoutSignal,
  wrapProxyUrl,
  wrapSubtitleProxyUrl,
} = require('./helpers');

const ADAPTER_TIMEOUT_MS = 3500;

// RAM-only cache (never persisted to PostgreSQL)
const adapterEpisodeCache = new BoundedRamCache({
  maxEntries: 250,
  defaultTtlMs: POSITIVE_TTL_MS,
});
const deadEndpointCooldown = new Map();

function getConfiguredEndpoints() {
  const clean = (val) => String(val || '').trim().replace(/\/+$/, '');
  return {
    anify: clean(process.env.ANIFY_API_URL),
    miruro: clean(process.env.MIRURO_API_URL),
    consumet: clean(process.env.CONSUMET_API_URL),
  };
}

function isEndpointCoolingDown(baseUrl) {
  const until = deadEndpointCooldown.get(baseUrl) || 0;
  return Date.now() < until;
}

function markEndpointDown(baseUrl) {
  deadEndpointCooldown.set(baseUrl, Date.now() + NEGATIVE_TTL_MS);
}

async function fetchAdapterJson(url, baseUrl) {
  if (!baseUrl || isEndpointCoolingDown(baseUrl)) return null;
  try {
    const res = await fetch(url, {
      signal: createTimeoutSignal(ADAPTER_TIMEOUT_MS),
      headers: {
        'User-Agent': BROWSER_USER_AGENT,
        Accept: 'application/json',
      },
    });
    if (res.status === 403 || res.status === 404 || res.status === 451 || res.status >= 500) {
      markEndpointDown(baseUrl);
      return null;
    }
    if (!res.ok) return null;
    return await res.json();
  } catch (_) {
    markEndpointDown(baseUrl);
    return null;
  }
}

function normalizeQualities(rawSources, proxyBaseUrl, referer = '') {
  const list = Array.isArray(rawSources) ? rawSources : [];
  const qualities = [];
  const seen = new Set();

  for (const s of list) {
    const rawUrl = String(s?.url || '').trim();
    if (!/^https?:\/\//i.test(rawUrl)) continue;
    const label = String(s?.quality || s?.label || 'Auto').trim();
    if (seen.has(label)) continue;
    seen.add(label);
    const proxied = wrapProxyUrl(proxyBaseUrl, rawUrl, { referer });
    qualities.push({
      label,
      url: proxied,
      isHls: Boolean(s?.isM3U8) || /\.m3u8(\?|$)/i.test(rawUrl),
    });
  }

  qualities.sort((a, b) => {
    const rank = (lbl) => {
      const m = String(lbl).match(/(\d{3,4})/);
      return m ? Number(m[1]) : 0;
    };
    return rank(b.label) - rank(a.label);
  });

  return qualities;
}

function normalizeSubtitles(rawSubs, proxyBaseUrl, referer = '') {
  const list = Array.isArray(rawSubs) ? rawSubs : [];
  const out = [];
  for (const s of list) {
    const rawUrl = String(s?.url || '').trim();
    if (!/^https?:\/\//i.test(rawUrl)) continue;
    const label = String(s?.lang || s?.label || 'Sub').trim();
    out.push({
      label,
      url: wrapSubtitleProxyUrl(proxyBaseUrl, rawUrl, { referer }),
    });
  }
  return out;
}

function buildTrackFromPayload({
  id,
  label,
  lang,
  kind,
  payload,
  proxyBaseUrl,
}) {
  if (!payload || typeof payload !== 'object') return null;
  const referer = String(payload?.headers?.Referer || payload?.headers?.referer || '').trim();
  const qualities = normalizeQualities(payload.sources, proxyBaseUrl, referer);
  if (qualities.length === 0) return null;

  const subtitles = normalizeSubtitles(
    payload.subtitles || payload.tracks,
    proxyBaseUrl,
    referer,
  );

  return {
    id,
    label,
    lang,
    kind,
    type: qualities[0].isHls ? 'hls' : 'mp4',
    url: qualities[0].url,
    qualities: qualities.map((q) => ({ label: q.label, url: q.url })),
    subtitles,
  };
}

async function resolveFromAnify(baseUrl, anilistId, episode, proxyBaseUrl) {
  const epData = await fetchAdapterJson(`${baseUrl}/episodes/${anilistId}`, baseUrl);
  if (!Array.isArray(epData) || epData.length === 0) return { sub: null, dub: null };

  let subTarget = null;
  let dubTarget = null;
  for (const prov of epData) {
    const providerId = String(prov?.providerId || '').trim();
    const list = Array.isArray(prov?.episodes) ? prov.episodes : [];
    const ep = list.find((e) => Number(e?.number) === episode);
    if (!ep || !ep.id || !providerId) continue;
    if (!subTarget) subTarget = { providerId, watchId: ep.id };
    if (ep.hasDub && !dubTarget) dubTarget = { providerId, watchId: ep.id };
  }

  const [subPayload, dubPayload] = await Promise.all([
    subTarget
      ? fetchAdapterJson(
          `${baseUrl}/sources?providerId=${encodeURIComponent(subTarget.providerId)}&watchId=${encodeURIComponent(subTarget.watchId)}&episodeNumber=${episode}&id=${anilistId}&subType=sub`,
          baseUrl,
        )
      : null,
    dubTarget
      ? fetchAdapterJson(
          `${baseUrl}/sources?providerId=${encodeURIComponent(dubTarget.providerId)}&watchId=${encodeURIComponent(dubTarget.watchId)}&episodeNumber=${episode}&id=${anilistId}&subType=dub`,
          baseUrl,
        )
      : null,
  ]);

  return {
    sub: buildTrackFromPayload({
      id: 'anify_sub',
      label: 'Оригинал (Жапонша Sub)',
      lang: 'ja',
      kind: 'sub',
      payload: subPayload,
      proxyBaseUrl,
    }),
    dub: buildTrackFromPayload({
      id: 'anify_dub',
      label: 'English Dub (Anify)',
      lang: 'en',
      kind: 'dub',
      payload: dubPayload,
      proxyBaseUrl,
    }),
  };
}

async function resolveFromMiruro(baseUrl, anilistId, episode, proxyBaseUrl) {
  const [subPayload, dubPayload] = await Promise.all([
    fetchAdapterJson(
      `${baseUrl}/api/sources?anilistId=${anilistId}&episode=${episode}&category=sub`,
      baseUrl,
    ),
    fetchAdapterJson(
      `${baseUrl}/api/sources?anilistId=${anilistId}&episode=${episode}&category=dub`,
      baseUrl,
    ),
  ]);

  return {
    sub: buildTrackFromPayload({
      id: 'miruro_sub',
      label: 'Оригинал (Жапонша Sub)',
      lang: 'ja',
      kind: 'sub',
      payload: subPayload,
      proxyBaseUrl,
    }),
    dub: buildTrackFromPayload({
      id: 'miruro_dub',
      label: 'English Dub (Miruro)',
      lang: 'en',
      kind: 'dub',
      payload: dubPayload,
      proxyBaseUrl,
    }),
  };
}

async function resolveFromConsumet(baseUrl, anilistId, episode, proxyBaseUrl) {
  const [subInfo, dubInfo] = await Promise.all([
    fetchAdapterJson(`${baseUrl}/meta/anilist/info/${anilistId}?dub=false`, baseUrl),
    fetchAdapterJson(`${baseUrl}/meta/anilist/info/${anilistId}?dub=true`, baseUrl),
  ]);

  const subEp = Array.isArray(subInfo?.episodes)
    ? subInfo.episodes.find((e) => Number(e?.number) === episode)
    : null;
  const dubEp = Array.isArray(dubInfo?.episodes)
    ? dubInfo.episodes.find((e) => Number(e?.number) === episode)
    : null;

  const [subPayload, dubPayload] = await Promise.all([
    subEp?.id
      ? fetchAdapterJson(`${baseUrl}/meta/anilist/watch/${encodeURIComponent(subEp.id)}`, baseUrl)
      : null,
    dubEp?.id
      ? fetchAdapterJson(`${baseUrl}/meta/anilist/watch/${encodeURIComponent(dubEp.id)}`, baseUrl)
      : null,
  ]);

  return {
    sub: buildTrackFromPayload({
      id: 'consumet_sub',
      label: 'Оригинал (Жапонша Sub)',
      lang: 'ja',
      kind: 'sub',
      payload: subPayload,
      proxyBaseUrl,
    }),
    dub: buildTrackFromPayload({
      id: 'consumet_dub',
      label: 'English Dub',
      lang: 'en',
      kind: 'dub',
      payload: dubPayload,
      proxyBaseUrl,
    }),
  };
}

/**
 * Env-driven Anify / Miruro / Consumet aggregator adapter.
 * Reads ANIFY_API_URL, MIRURO_API_URL, CONSUMET_API_URL from process.env.
 * If none are configured, skips cleanly in 0ms without probing dead hardcoded domains.
 */
async function resolveAnifyMiruroStreams({
  anilistId = null,
  episode = 1,
  proxyBaseUrl = '',
} = {}) {
  const idNum = Number(anilistId || 0);
  const epNum = Math.max(1, Number(episode) || 1);
  if (!Number.isInteger(idNum) || idNum <= 0) {
    return { sub: null, dub: null, skipped: true };
  }

  const endpoints = getConfiguredEndpoints();
  if (!endpoints.anify && !endpoints.miruro && !endpoints.consumet) {
    return { sub: null, dub: null, skipped: true };
  }

  const cacheKey = `am:${idNum}:${epNum}`;
  const cached = adapterEpisodeCache.get(cacheKey);
  if (cached !== undefined) return cached;

  const jobs = [];
  if (endpoints.anify) {
    jobs.push(resolveFromAnify(endpoints.anify, idNum, epNum, proxyBaseUrl));
  }
  if (endpoints.miruro) {
    jobs.push(resolveFromMiruro(endpoints.miruro, idNum, epNum, proxyBaseUrl));
  }
  if (endpoints.consumet) {
    jobs.push(resolveFromConsumet(endpoints.consumet, idNum, epNum, proxyBaseUrl));
  }

  const settled = await Promise.allSettled(jobs);
  let bestSub = null;
  let bestDub = null;

  for (const r of settled) {
    if (r.status !== 'fulfilled' || !r.value) continue;
    if (!bestSub && r.value.sub) bestSub = r.value.sub;
    if (!bestDub && r.value.dub) bestDub = r.value.dub;
  }

  const result = { sub: bestSub, dub: bestDub, skipped: false };
  adapterEpisodeCache.set(
    cacheKey,
    result,
    bestSub || bestDub ? POSITIVE_TTL_MS : NEGATIVE_TTL_MS,
  );
  return result;
}

module.exports = {
  resolveAnifyMiruroStreams,
};
