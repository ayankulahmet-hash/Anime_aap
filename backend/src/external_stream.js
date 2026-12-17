'use strict';

const net = require('net');
const { Readable } = require('stream');

const CHROME_USER_AGENT =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

const STREAM_CACHE_TTL_MS = 15 * 60 * 1000; // 15 minutes
const STREAM_CACHE_MAX_ENTRIES = 300;
const streamCache = new Map();

function normalizeStr(v) {
  return String(v || '')
    .toLowerCase()
    .replace(/[^\p{L}\p{N}\s]+/gu, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

function stripSeasonSuffix(title) {
  return String(title || '')
    .replace(/\s*[:\-–—]?\s*(?:\d+(?:st|nd|rd|th)?\s+season|season\s+\d+|part\s+\d+|cour\s+\d+)\b.*$/i, '')
    .trim();
}

function scoreTitleMatch(candidateTitles, targetTitles) {
  let best = 0;
  for (const t of targetTitles) {
    const nt = normalizeStr(t);
    if (!nt) continue;
    const tWords = new Set(nt.split(' ').filter((w) => w.length >= 2));
    for (const c of candidateTitles) {
      const nc = normalizeStr(c);
      if (!nc) continue;
      if (nt === nc) return 1.0;
      if (nc.includes(nt) || nt.includes(nc)) {
        best = Math.max(best, 0.85);
      }
      if (tWords.size > 0) {
        const cWords = new Set(nc.split(' ').filter((w) => w.length >= 2));
        let overlap = 0;
        for (const w of tWords) {
          if (cWords.has(w)) overlap += 1;
        }
        best = Math.max(best, overlap / tWords.size);
      }
    }
  }
  return best;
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

function isPrivateOrLocalHostname(hostname) {
  const host = String(hostname || '').trim().toLowerCase().replace(/^\[|\]$/g, '');
  if (!host) return true;
  if (
    host === 'localhost' ||
    host === '0.0.0.0' ||
    host === '::' ||
    host === '::1' ||
    host.endsWith('.local') ||
    host.endsWith('.internal')
  ) {
    return true;
  }

  let checkIp = host;
  if (checkIp.startsWith('::ffff:')) {
    checkIp = checkIp.slice(7);
  }

  const ipType = net.isIP(checkIp);
  if (ipType === 4) {
    const parts = checkIp.split('.').map((n) => Number(n));
    if (parts.length !== 4 || parts.some((n) => !Number.isInteger(n))) return true;
    const [a, b] = parts;
    if (a === 10 || a === 127 || a === 0) return true;
    if (a === 169 && b === 254) return true;
    if (a === 192 && b === 168) return true;
    if (a === 172 && b >= 16 && b <= 31) return true;
    if (a === 100 && b >= 64 && b <= 127) return true;
    return false;
  }

  if (ipType === 6) {
    if (
      checkIp === '::1' ||
      checkIp === '::' ||
      checkIp.startsWith('fe80:') ||
      checkIp.startsWith('fc') ||
      checkIp.startsWith('fd')
    ) {
      return true;
    }
    return false;
  }

  return false;
}

/**
 * Validates that a proxy target URL is external HTTP/HTTPS (prevents SSRF to localhost/private ranges).
 */
function isValidProxyTarget(rawUrl) {
  const str = String(rawUrl || '').trim();
  if (!str) return false;
  try {
    const u = new URL(str);
    if (u.protocol !== 'http:' && u.protocol !== 'https:') return false;
    if (isPrivateOrLocalHostname(u.hostname)) return false;
    return true;
  } catch (_) {
    return false;
  }
}

function buildOriginFromReferer(referer) {
  if (!referer) return '';
  try {
    const u = new URL(referer);
    return `${u.protocol}//${u.host}`;
  } catch (_) {
    return '';
  }
}

function buildProxiedHlsUrl(
  proxyBaseUrl,
  targetUrl,
  referer = '',
  audioLang = '',
  proxyPath = '/api/proxy/hls',
) {
  const base = String(proxyBaseUrl || '').replace(/\/+$/, '');
  const params = new URLSearchParams();
  params.set('url', targetUrl);
  if (referer) params.set('referer', referer);
  if (audioLang) params.set('audio', audioLang);
  return `${base}${proxyPath}?${params.toString()}`;
}

function buildProxiedSubtitleUrl(proxyBaseUrl, targetUrl, referer = '') {
  const base = String(proxyBaseUrl || '').replace(/\/+$/, '');
  const params = new URLSearchParams();
  params.set('url', targetUrl);
  if (referer) params.set('referer', referer);
  params.set('ext', '.vtt');
  return `${base}/api/proxy/subtitle?${params.toString()}`;
}

/**
 * Safely decodes `JSON.parse('...')` literals embedded in AniZone HTML scripts.
 */
function parseSingleQuotedJson(rawLiteral) {
  if (!rawLiteral) return null;
  try {
    const escapedForDoubleQuote = String(rawLiteral).replace(
      /\\(.)|"/g,
      (match, esc) => {
        if (esc) {
          return esc === "'" ? "'" : `\\${esc}`;
        }
        return '\\"';
      },
    );
    const decodedStr = JSON.parse(`"${escapedForDoubleQuote}"`);
    return JSON.parse(decodedStr);
  } catch (_) {
    return null;
  }
}

function buildCandidateQueries({ title, englishTitle, romajiTitle }) {
  const raw = [englishTitle, title, romajiTitle]
    .map((v) => String(v || '').trim())
    .filter(Boolean);
  const queries = [];
  const seen = new Set();

  function add(q) {
    const clean = String(q || '').trim();
    if (!clean) return;
    const key = clean.toLowerCase();
    if (!seen.has(key)) {
      seen.add(key);
      queries.push(clean);
    }
  }

  for (const q of raw) add(q);
  for (const q of raw) {
    const stripped = stripSeasonSuffix(q);
    if (stripped && stripped.toLowerCase() !== q.toLowerCase()) {
      add(stripped);
    }
  }
  return queries;
}

function getCache(key) {
  const entry = streamCache.get(key);
  if (!entry) return null;
  if (Date.now() > entry.expiresAt) {
    streamCache.delete(key);
    return null;
  }
  return entry.value;
}

function setCache(key, value) {
  if (!value) return;
  if (streamCache.size >= STREAM_CACHE_MAX_ENTRIES) {
    const firstKey = streamCache.keys().next().value;
    if (firstKey) streamCache.delete(firstKey);
  }
  streamCache.set(key, {
    value,
    expiresAt: Date.now() + STREAM_CACHE_TTL_MS,
  });
}

/**
 * Optional Step A: Self-hosted Consumet / HiAnime (Aniwatch) API when configured via .env
 */
async function resolveFromSelfHostedApi({ queries, episode, streamType, proxyBaseUrl }) {
  const consumetBase = String(process.env.CONSUMET_API_URL || '').trim().replace(/\/+$/, '');
  const aniwatchBase = String(process.env.ANIWATCH_API_URL || '').trim().replace(/\/+$/, '');
  const category = streamType === 'dub' ? 'dub' : 'sub';

  if (aniwatchBase) {
    for (const query of queries.slice(0, 2)) {
      try {
        const searchRes = await fetch(
          `${aniwatchBase}/api/v2/hianime/search?q=${encodeURIComponent(query)}`,
          { signal: createTimeoutSignal(5000), headers: { 'User-Agent': CHROME_USER_AGENT } },
        );
        if (!searchRes.ok) continue;
        const searchJson = await searchRes.json();
        const animes = Array.isArray(searchJson?.data?.animes) ? searchJson.data.animes : [];
        if (animes.length === 0) continue;

        let bestAnime = animes[0];
        let bestScore = -1;
        for (const item of animes) {
          const s = scoreTitleMatch([item.name, item.jname].filter(Boolean), queries);
          if (s > bestScore) {
            bestScore = s;
            bestAnime = item;
          }
        }
        if (bestScore < 0.55 || !bestAnime?.id) continue;

        const epsRes = await fetch(
          `${aniwatchBase}/api/v2/hianime/anime/${encodeURIComponent(bestAnime.id)}/episodes`,
          { signal: createTimeoutSignal(5000), headers: { 'User-Agent': CHROME_USER_AGENT } },
        );
        if (!epsRes.ok) continue;
        const epsJson = await epsRes.json();
        const epList = Array.isArray(epsJson?.data?.episodes) ? epsJson.data.episodes : [];
        const matchedEp =
          epList.find((e) => Number(e.number) === episode) || epList[episode - 1];
        if (!matchedEp?.episodeId) continue;

        const srcRes = await fetch(
          `${aniwatchBase}/api/v2/hianime/episode/sources?animeEpisodeId=${encodeURIComponent(matchedEp.episodeId)}&category=${category}`,
          { signal: createTimeoutSignal(5000), headers: { 'User-Agent': CHROME_USER_AGENT } },
        );
        if (!srcRes.ok) continue;
        const srcJson = await srcRes.json();
        const sources = Array.isArray(srcJson?.data?.sources) ? srcJson.data.sources : [];
        const hlsSource = sources.find((s) => String(s?.url || '').includes('.m3u8')) || sources[0];
        if (!hlsSource?.url || !isValidProxyTarget(hlsSource.url)) continue;

        const referer = String(srcJson?.data?.headers?.Referer || '').trim();
        const proxiedUrl = buildProxiedHlsUrl(proxyBaseUrl, hlsSource.url, referer);
        const tracks = Array.isArray(srcJson?.data?.tracks) ? srcJson.data.tracks : [];
        const subtitles = tracks
          .filter((t) => String(t?.kind || '').toLowerCase() !== 'thumbnails' && t?.file && isValidProxyTarget(t.file))
          .map((t) => ({
            label: String(t.label || t.lang || 'Subtitles'),
            language: String(t.lang || 'en'),
            url: buildProxiedSubtitleUrl(proxyBaseUrl, t.file, referer),
          }));

        return {
          provider: 'aniwatch',
          type: streamType,
          id: streamType === 'dub' ? 'english_dub' : 'original_sub',
          name: streamType === 'dub' ? 'English Dub' : 'Оригинал (Жапонша)',
          language: streamType === 'dub' ? 'en' : 'ja',
          kind: streamType === 'dub' ? 'dub' : 'sub',
          flag: streamType === 'dub' ? '🇺🇸' : '🇯🇵',
          videoUrl: proxiedUrl,
          qualities: { Auto: proxiedUrl },
          subtitles: streamType === 'sub' ? subtitles : [],
          headers: {},
          proxied: true,
          matchedTitle: String(bestAnime.name || query),
        };
      } catch (_) {}
    }
  }

  if (consumetBase) {
    for (const query of queries.slice(0, 2)) {
      try {
        const searchRes = await fetch(
          `${consumetBase}/anime/zoro/${encodeURIComponent(query)}`,
          { signal: createTimeoutSignal(5000), headers: { 'User-Agent': CHROME_USER_AGENT } },
        );
        if (!searchRes.ok) continue;
        const searchJson = await searchRes.json();
        const results = Array.isArray(searchJson?.results) ? searchJson.results : [];
        if (results.length === 0) continue;

        let best = results[0];
        let bestScore = -1;
        for (const item of results) {
          const s = scoreTitleMatch([item.title, item.japaneseTitle].filter(Boolean), queries);
          if (s > bestScore) {
            bestScore = s;
            best = item;
          }
        }
        if (bestScore < 0.55 || !best?.id) continue;

        const infoRes = await fetch(
          `${consumetBase}/anime/zoro/info?id=${encodeURIComponent(best.id)}`,
          { signal: createTimeoutSignal(5000), headers: { 'User-Agent': CHROME_USER_AGENT } },
        );
        if (!infoRes.ok) continue;
        const infoJson = await infoRes.json();
        const episodes = Array.isArray(infoJson?.episodes) ? infoJson.episodes : [];
        const matchedEp = episodes.find((e) => Number(e.number) === episode) || episodes[episode - 1];
        if (!matchedEp?.id) continue;

        const sep = matchedEp.id.includes('$') ? '$' : '';
        const watchId = sep && !matchedEp.id.includes(`$${category}`)
          ? matchedEp.id.replace(/\$(sub|dub|both)$/, '') + `$${category}`
          : matchedEp.id;

        const watchRes = await fetch(
          `${consumetBase}/anime/zoro/watch?episodeId=${encodeURIComponent(watchId)}`,
          { signal: createTimeoutSignal(5000), headers: { 'User-Agent': CHROME_USER_AGENT } },
        );
        if (!watchRes.ok) continue;
        const watchJson = await watchRes.json();
        const sources = Array.isArray(watchJson?.sources) ? watchJson.sources : [];
        const hlsSource = sources.find((s) => s?.isM3U8 || String(s?.url || '').includes('.m3u8')) || sources[0];
        if (!hlsSource?.url || !isValidProxyTarget(hlsSource.url)) continue;

        const referer = String(watchJson?.headers?.Referer || '').trim();
        const proxiedUrl = buildProxiedHlsUrl(proxyBaseUrl, hlsSource.url, referer);
        const tracks = Array.isArray(watchJson?.subtitles) ? watchJson.subtitles : [];
        const subtitles = tracks
          .filter((t) => t?.url && isValidProxyTarget(t.url) && !String(t.lang || '').toLowerCase().includes('thumbnail'))
          .map((t) => ({
            label: String(t.lang || 'Subtitles'),
            language: 'en',
            url: buildProxiedSubtitleUrl(proxyBaseUrl, t.url, referer),
          }));

        return {
          provider: 'consumet',
          type: streamType,
          id: streamType === 'dub' ? 'english_dub' : 'original_sub',
          name: streamType === 'dub' ? 'English Dub' : 'Оригинал (Жапонша)',
          language: streamType === 'dub' ? 'en' : 'ja',
          kind: streamType === 'dub' ? 'dub' : 'sub',
          flag: streamType === 'dub' ? '🇺🇸' : '🇯🇵',
          videoUrl: proxiedUrl,
          qualities: { Auto: proxiedUrl },
          subtitles: streamType === 'sub' ? subtitles : [],
          headers: {},
          proxied: true,
          matchedTitle: String(best.title || query),
        };
      } catch (_) {}
    }
  }

  return null;
}

/**
 * Primary Step B: AniZone (https://anizone.to)
 * Real 1080p/720p/360p HLS master.m3u8 with Japanese (ja) & English (en) audio tracks + subtitles.
 */
async function resolveFromAniZone({ queries, episode, streamType, proxyBaseUrl }) {
  const wantsSpecialFormat = queries.some((q) =>
    /\b(movie|ova|ona|special)\b/i.test(String(q || '')),
  );

  let chosenItem = null;
  let chosenScore = -1;

  for (const query of queries.slice(0, 3)) {
    try {
      const searchUrl = `https://anizone.to/anime?search=${encodeURIComponent(query)}`;
      const searchRes = await fetch(searchUrl, {
        signal: createTimeoutSignal(7000),
        headers: {
          'User-Agent': CHROME_USER_AGENT,
          Accept: 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        },
      });
      if (!searchRes.ok) continue;
      const html = await searchRes.text();
      const match = html.match(/items:\s*JSON\.parse\('((?:\\.|[^'\\])*)'\)/);
      if (!match) continue;

      const items = parseSingleQuotedJson(match[1]);
      if (!Array.isArray(items) || items.length === 0) continue;

      for (const item of items) {
        if (!item || !item.slug) continue;
        const candTitles = [
          item.main_title,
          ...(item.title_list && typeof item.title_list === 'object'
            ? Object.values(item.title_list)
            : []),
        ].filter(Boolean);

        const baseScore = scoreTitleMatch(candTitles, queries);
        if (baseScore < 0.55) continue;

        let totalScore = baseScore;
        const itemType = String(item.type || '');
        if (itemType === 'TV Series') {
          totalScore += 0.15;
        } else if (
          !wantsSpecialFormat &&
          (itemType === 'Movie' ||
            itemType === 'OVA' ||
            itemType === 'ONA' ||
            itemType === 'TV Special')
        ) {
          totalScore -= 0.25;
        }

        const epCount = Number(item.episode_count || 0);
        if (epCount === 0 || epCount >= episode) {
          totalScore += 0.08;
        } else {
          totalScore -= 0.15;
        }

        if (totalScore > chosenScore) {
          chosenScore = totalScore;
          chosenItem = item;
        }
      }

      if (chosenScore >= 1.15) break;
    } catch (_) {}
  }

  if (!chosenItem?.slug) return null;

  return fetchAniZoneEpisodeBySlug({
    slug: chosenItem.slug,
    episode,
    streamType,
    proxyBaseUrl,
    matchedTitle: String(chosenItem.main_title || ''),
  });
}

async function fetchAniZoneEpisodeBySlug({
  slug,
  episode,
  streamType,
  proxyBaseUrl,
  matchedTitle = '',
}) {
  const cleanSlug = String(slug || '').trim();
  if (!cleanSlug) return null;

  try {
    const referer = 'https://anizone.to/';
    const epUrl = `https://anizone.to/anime/${encodeURIComponent(cleanSlug)}/${episode}`;
    const epRes = await fetch(epUrl, {
      signal: createTimeoutSignal(7000),
      headers: {
        'User-Agent': CHROME_USER_AGENT,
        Referer: referer,
        Accept: 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
      },
    });
    if (!epRes.ok) return null;

    const epHtml = await epRes.text();
    const playerMatch = epHtml.match(
      /vidstackPlayer\(JSON\.parse\('((?:\\.|[^'\\])*)'\)\)/,
    );
    if (!playerMatch) return null;

    const playerConfig = parseSingleQuotedJson(playerMatch[1]);
    const masterSrc = String(playerConfig?.src || '').trim();
    if (!isValidProxyTarget(masterSrc)) return null;

    // Inspect master.m3u8 for available Japanese/English audio tracks
    const masterRes = await fetch(masterSrc, {
      signal: createTimeoutSignal(7000),
      headers: {
        'User-Agent': CHROME_USER_AGENT,
        Referer: referer,
        Origin: 'https://anizone.to',
        Accept: '*/*',
      },
    });
    if (!masterRes.ok) return null;
    const masterText = await masterRes.text();
    if (!masterText.includes('#EXTM3U')) return null;

    const audioMediaLines = masterText
      .split(/\r?\n/)
      .filter((line) => line.startsWith('#EXT-X-MEDIA:') && /TYPE=AUDIO/i.test(line));

    const hasAudioMediaTags = audioMediaLines.length > 0;
    const hasJaAudio = audioMediaLines.some(
      (line) =>
        /LANGUAGE="(?:ja|jpn|ja-[^"]*)"/i.test(line) ||
        /NAME="[^"]*japan/i.test(line),
    );
    const hasEnAudio = audioMediaLines.some(
      (line) =>
        /LANGUAGE="(?:en|eng|en-[^"]*)"/i.test(line) ||
        /NAME="[^"]*english/i.test(line),
    );

    if (streamType === 'dub') {
      if (!hasEnAudio) return null;

      const proxiedMaster = buildProxiedHlsUrl(proxyBaseUrl, masterSrc, referer, 'en');
      return {
        provider: 'anizone',
        type: 'dub',
        id: 'english_dub',
        name: 'English Dub',
        language: 'en',
        kind: 'dub',
        flag: '🇺🇸',
        videoUrl: proxiedMaster,
        qualities: { Auto: proxiedMaster },
        subtitles: [],
        headers: {},
        proxied: true,
        matchedTitle: String(matchedTitle || cleanSlug),
      };
    }

    if (hasAudioMediaTags && !hasJaAudio && hasEnAudio) {
      return null;
    }

    const proxiedMaster = buildProxiedHlsUrl(
      proxyBaseUrl,
      masterSrc,
      referer,
      hasJaAudio ? 'ja' : '',
    );

    const rawSubtitles = Array.isArray(playerConfig?.subtitles)
      ? playerConfig.subtitles
      : [];
    const sortedSubtitles = rawSubtitles
      .filter((s) => s && s.file && isValidProxyTarget(s.file))
      .slice()
      .sort((a, b) => {
        const rank = (s) => {
          const lang = String(s.language || '').toLowerCase();
          if (lang === 'kk' || lang === 'kaz') return 0;
          if (lang === 'ru' || lang === 'rus') return 1;
          if (lang === 'en' || lang === 'eng') return s.default ? 2 : 3;
          return s.default ? 4 : 5;
        };
        return rank(a) - rank(b);
      })
      .map((s) => ({
        label: String(s.title || s.language || 'Subtitles').trim(),
        language: String(s.language || 'en').trim().toLowerCase(),
        url: buildProxiedSubtitleUrl(proxyBaseUrl, String(s.file).trim(), referer),
      }));

    return {
      provider: 'anizone',
      type: 'sub',
      id: 'original_sub',
      name: 'Оригинал (Жапонша)',
      language: 'ja',
      kind: 'sub',
      flag: '🇯🇵',
      videoUrl: proxiedMaster,
      qualities: { Auto: proxiedMaster },
      subtitles: sortedSubtitles,
      headers: {},
      proxied: true,
      matchedTitle: String(matchedTitle || cleanSlug),
    };
  } catch (_) {
    return null;
  }
}

async function resolveAniZoneBySlug({ slug, episode = 1, type = 'sub', proxyBaseUrl = '' }) {
  const cleanSlug = String(slug || '').trim();
  if (!cleanSlug) return null;
  const streamType = String(type || 'sub').toLowerCase() === 'dub' ? 'dub' : 'sub';
  const epNum = Math.max(1, Number(episode) || 1);
  const base = String(proxyBaseUrl || '').replace(/\/+$/, '');
  const cacheKey = `slug:${cleanSlug}|${epNum}|${streamType}|${base}`;
  const cached = getCache(cacheKey);
  if (cached) return cached;

  const resolved = await fetchAniZoneEpisodeBySlug({
    slug: cleanSlug,
    episode: epNum,
    streamType,
    proxyBaseUrl: base,
  });
  if (resolved) {
    setCache(cacheKey, resolved);
  }
  return resolved;
}

function decodeHtmlEntities(str) {
  return String(str || '')
    .replace(/&amp;/g, '&')
    .replace(/&quot;/g, '"')
    .replace(/&#039;|&apos;/g, "'")
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .trim();
}

/**
 * Fallback Step C: Animegg (https://www.animegg.org)
 * Live-verified Sub & Dub MP4 sources proxied via /api/proxy/hls with full CORS & Range support.
 */
async function resolveFromAnimegg({ queries, episode, streamType, proxyBaseUrl }) {
  let bestSeries = null;
  let bestScore = -1;

  for (const query of queries.slice(0, 3)) {
    try {
      const searchUrl = `https://www.animegg.org/search/?q=${encodeURIComponent(query)}`;
      const res = await fetch(searchUrl, {
        signal: createTimeoutSignal(7000),
        headers: { 'User-Agent': CHROME_USER_AGENT },
      });
      if (!res.ok) continue;
      const html = await res.text();

      const anchorRe = /<a\b[^>]*href="(\/series\/[^"#?]+)"[^>]*>([\s\S]*?)<\/a>/gi;
      let m;
      while ((m = anchorRe.exec(html)) !== null) {
        const slugPath = m[1];
        const rawText = decodeHtmlEntities(m[2].replace(/<[^>]+>/g, ' '));
        if (!rawText) continue;
        const s = scoreTitleMatch([rawText], queries);
        if (s > bestScore) {
          bestScore = s;
          bestSeries = { slugPath, title: rawText };
        }
      }
      if (bestScore >= 0.95) break;
    } catch (_) {}
  }

  if (!bestSeries || bestScore < 0.55) return null;

  try {
    const seriesUrl = `https://www.animegg.org${bestSeries.slugPath}`;
    const seriesRes = await fetch(seriesUrl, {
      signal: createTimeoutSignal(7000),
      headers: {
        'User-Agent': CHROME_USER_AGENT,
        Referer: 'https://www.animegg.org/',
      },
    });
    if (!seriesRes.ok) return null;
    const seriesHtml = await seriesRes.text();

    const epRe = new RegExp(`href="(/[^"#?]+-episode-${episode})"`, 'i');
    const epMatch = seriesHtml.match(epRe);
    if (!epMatch) return null;

    const epPath = epMatch[1];
    const epUrl = `https://www.animegg.org${epPath}`;
    const epRes = await fetch(epUrl, {
      signal: createTimeoutSignal(7000),
      headers: {
        'User-Agent': CHROME_USER_AGENT,
        Referer: seriesUrl,
      },
    });
    if (!epRes.ok) return null;
    const epHtml = await epRes.text();

    // Locate iframe inside #dubbed-Animegg (for dub) or #subbed-Animegg (for sub)
    const sectionMarker = streamType === 'dub' ? 'dubbed-Animegg' : 'subbed-Animegg';
    const markerIdx = epHtml.toLowerCase().indexOf(sectionMarker.toLowerCase());
    let embedPath = '';

    if (markerIdx >= 0) {
      const slice = epHtml.slice(markerIdx, markerIdx + 4000);
      const iframeMatch = slice.match(/src="(\/embed\/\d+[^"]*)"/i);
      if (iframeMatch) embedPath = iframeMatch[1];
    }

    // Also inspect all data/nav embed sections as secondary pattern if container id differs slightly
    if (!embedPath) {
      const altMarker = streamType === 'dub' ? 'id="dubbed-' : 'id="subbed-';
      const altIdx = epHtml.toLowerCase().indexOf(altMarker);
      if (altIdx >= 0) {
        const slice = epHtml.slice(altIdx, altIdx + 4000);
        const iframeMatch = slice.match(/src="(\/embed\/\d+[^"]*)"/i);
        if (iframeMatch) embedPath = iframeMatch[1];
      }
    }

    if (!embedPath) return null;

    const embedUrl = `https://www.animegg.org${embedPath}`;
    const embedRes = await fetch(embedUrl, {
      signal: createTimeoutSignal(7000),
      headers: {
        'User-Agent': CHROME_USER_AGENT,
        Referer: epUrl,
      },
    });
    if (!embedRes.ok) return null;
    const embedHtml = await embedRes.text();

    const sourcesMatch = embedHtml.match(/videoSources\s*=\s*(\[[\s\S]*?\]);/);
    if (!sourcesMatch) return null;

    const qualities = {};
    const entryRe = /file\s*:\s*["']([^"']+)["'][^}]*?label\s*:\s*["']([^"']+)["']/g;
    let entry;
    while ((entry = entryRe.exec(sourcesMatch[1])) !== null) {
      const rawFile = entry[1].replace(/\\\//g, '/').trim();
      const label = entry[2].trim() || 'HD';
      if (!rawFile) continue;
      const absFile = new URL(rawFile, embedUrl).href;
      if (!isValidProxyTarget(absFile)) continue;
      qualities[label] = buildProxiedHlsUrl(proxyBaseUrl, absFile, embedUrl);
    }

    // Fallback regex in case label appears before file
    if (Object.keys(qualities).length === 0) {
      const fileRe = /file\s*:\s*["']([^"']+)["']/g;
      let idx = 0;
      while ((entry = fileRe.exec(sourcesMatch[1])) !== null) {
        const rawFile = entry[1].replace(/\\\//g, '/').trim();
        if (!rawFile) continue;
        const absFile = new URL(rawFile, embedUrl).href;
        if (!isValidProxyTarget(absFile)) continue;
        const lbl = idx === 0 ? '720p' : `${480 - (idx - 1) * 120}p`;
        qualities[lbl] = buildProxiedHlsUrl(proxyBaseUrl, absFile, embedUrl);
        idx += 1;
      }
    }

    const primaryUrl =
      qualities['1080p'] ||
      qualities['720p'] ||
      qualities['480p'] ||
      Object.values(qualities)[0];
    if (!primaryUrl) return null;

    return {
      provider: 'animegg',
      type: streamType,
      id: streamType === 'dub' ? 'english_dub' : 'original_sub',
      name: streamType === 'dub' ? 'English Dub' : 'Оригинал (Жапонша)',
      language: streamType === 'dub' ? 'en' : 'ja',
      kind: streamType === 'dub' ? 'dub' : 'sub',
      flag: streamType === 'dub' ? '🇺🇸' : '🇯🇵',
      videoUrl: primaryUrl,
      qualities,
      subtitles: [],
      headers: {},
      proxied: true,
      matchedTitle: bestSeries.title,
    };
  } catch (_) {
    return null;
  }
}

/**
 * Resolves external anime stream (sub = Japanese Original, dub = English Dub)
 * returning 100% CORS-free proxied URLs under /api/proxy/hls and /api/proxy/subtitle.
 */
async function resolveExternalAnimeStream({
  title,
  englishTitle,
  romajiTitle,
  episode = 1,
  type = 'sub',
  proxyBaseUrl = '',
}) {
  const streamType = String(type || 'sub').toLowerCase() === 'dub' ? 'dub' : 'sub';
  const epNum = Math.max(1, Number(episode) || 1);
  const queries = buildCandidateQueries({ title, englishTitle, romajiTitle });
  if (queries.length === 0) return null;

  const base = String(proxyBaseUrl || '').replace(/\/+$/, '');
  const cacheKey = `${normalizeStr(queries[0])}|${epNum}|${streamType}|${base}`;
  const cached = getCache(cacheKey);
  if (cached) return cached;

  // A. Optional self-hosted Consumet / Aniwatch API from .env
  const fromSelfHosted = await resolveFromSelfHostedApi({
    queries,
    episode: epNum,
    streamType,
    proxyBaseUrl: base,
  });
  if (fromSelfHosted) {
    setCache(cacheKey, fromSelfHosted);
    return fromSelfHosted;
  }

  // B. Primary: AniZone (1080p/720p/360p HLS with Japanese + English audio tracks & subs)
  const fromAniZone = await resolveFromAniZone({
    queries,
    episode: epNum,
    streamType,
    proxyBaseUrl: base,
  });
  if (fromAniZone) {
    setCache(cacheKey, fromAniZone);
    return fromAniZone;
  }

  // C. Fallback: Animegg (Sub & Dub MP4)
  const fromAnimegg = await resolveFromAnimegg({
    queries,
    episode: epNum,
    streamType,
    proxyBaseUrl: base,
  });
  if (fromAnimegg) {
    setCache(cacheKey, fromAnimegg);
    return fromAnimegg;
  }

  return null;
}

function setCorsHeaders(res) {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET, POST, PUT, DELETE, HEAD, OPTIONS');
  res.setHeader(
    'Access-Control-Allow-Headers',
    'Content-Type, Authorization, Range, Cache-Control, Accept, Origin, X-Requested-With',
  );
  res.setHeader(
    'Access-Control-Expose-Headers',
    'Content-Length, Content-Range, Accept-Ranges, Content-Type',
  );
}

function doesAudioLineMatchLanguage(line, requestedLang) {
  const lang = String(requestedLang || '').toLowerCase();
  if (lang === 'ja') {
    return (
      /LANGUAGE="(?:ja|jpn|ja-[^"]*)"/i.test(line) ||
      /NAME="[^"]*japan/i.test(line)
    );
  }
  if (lang === 'en') {
    return (
      /LANGUAGE="(?:en|eng|en-[^"]*)"/i.test(line) ||
      /NAME="[^"]*english/i.test(line)
    );
  }
  return true;
}

function forceDefaultAutoselectAudioLine(line) {
  let out = line;
  if (/DEFAULT=(?:YES|NO)/i.test(out)) {
    out = out.replace(/DEFAULT=(?:YES|NO)/i, 'DEFAULT=YES');
  } else {
    out += ',DEFAULT=YES';
  }
  if (/AUTOSELECT=(?:YES|NO)/i.test(out)) {
    out = out.replace(/AUTOSELECT=(?:YES|NO)/i, 'AUTOSELECT=YES');
  } else {
    out += ',AUTOSELECT=YES';
  }
  return out;
}

function rewriteHlsPlaylist(
  text,
  finalUrl,
  proxyBaseUrl,
  referer,
  requestedAudio,
  proxyPath = '/api/proxy/hls',
) {
  const lines = String(text || '').split(/\r?\n/);
  const audioLines = lines.filter(
    (line) => line.startsWith('#EXT-X-MEDIA:') && /TYPE=AUDIO/i.test(line),
  );
  const hasAudioFilterMatch =
    Boolean(requestedAudio) &&
    audioLines.some((line) => doesAudioLineMatchLanguage(line, requestedAudio));

  function toProxyUrl(rawUri) {
    const cleaned = String(rawUri || '').trim();
    if (!cleaned) return cleaned;
    const absUrl = new URL(cleaned, finalUrl).href;
    if (!isValidProxyTarget(absUrl)) return absUrl;
    return buildProxiedHlsUrl(proxyBaseUrl, absUrl, referer, '', proxyPath);
  }

  const rewrittenLines = [];
  for (let i = 0; i < lines.length; i += 1) {
    let line = lines[i];

    // Filter #EXT-X-MEDIA:TYPE=AUDIO lines when a specific language track is requested
    if (
      hasAudioFilterMatch &&
      line.startsWith('#EXT-X-MEDIA:') &&
      /TYPE=AUDIO/i.test(line)
    ) {
      if (!doesAudioLineMatchLanguage(line, requestedAudio)) {
        continue;
      }
      line = forceDefaultAutoselectAudioLine(line);
    }

    if (line.startsWith('#')) {
      // Rewrite all URI="..." attributes (#EXT-X-MEDIA, #EXT-X-KEY, #EXT-X-MAP, #EXT-X-I-FRAME-STREAM-INF)
      line = line.replace(/URI="([^"]+)"/g, (full, uriVal) => {
        try {
          return `URI="${toProxyUrl(uriVal)}"`;
        } catch (_) {
          return full;
        }
      });
      rewrittenLines.push(line);
      continue;
    }

    const trimmed = line.trim();
    if (!trimmed) {
      rewrittenLines.push(line);
      continue;
    }

    try {
      rewrittenLines.push(toProxyUrl(trimmed));
    } catch (_) {
      rewrittenLines.push(line);
    }
  }

  return rewrittenLines.join('\n');
}

/**
 * Shared 100% CORS-free HLS, Image & Media Proxy helper.
 * Supports /api/proxy/hls (with ?audio=ja|en) and general /api/proxy?url=...
 */
async function proxyMediaRequest(req, res, proxyPath = '/api/proxy/hls') {
  setCorsHeaders(res);
  if (req.method === 'OPTIONS') {
    return res.status(204).end();
  }

  const targetUrl = String(req.query.url || '').trim();
  if (!isValidProxyTarget(targetUrl)) {
    return res.status(400).json({
      success: false,
      error: 'Жарамсыз немесе рұқсат етілмеген URL',
    });
  }

  const rawReferer = String(req.query.referer || '').trim();
  const safeReferer = isValidProxyTarget(rawReferer) ? rawReferer : '';
  const requestedAudio = String(req.query.audio || '').trim().toLowerCase();

  const upstreamHeaders = {
    'User-Agent': CHROME_USER_AGENT,
    Accept: '*/*',
  };
  if (safeReferer) {
    upstreamHeaders.Referer = safeReferer;
    const origin = buildOriginFromReferer(safeReferer);
    if (origin) upstreamHeaders.Origin = origin;
  }
  const isLikelyPlaylistUrl = /\.m3u8(\?|$)/i.test(targetUrl);
  if (req.headers.range && !isLikelyPlaylistUrl) {
    upstreamHeaders.Range = req.headers.range;
  }

  try {
    const upstream = await fetch(targetUrl, {
      method: req.method === 'HEAD' ? 'HEAD' : 'GET',
      redirect: 'follow',
      headers: upstreamHeaders,
      signal: createTimeoutSignal(15000),
    });

    const finalUrl = upstream.url || targetUrl;
    const contentType = String(upstream.headers.get('content-type') || '').toLowerCase();
    const looksLikeM3u8 =
      contentType.includes('mpegurl') ||
      contentType.includes('m3u') ||
      /\.m3u8(\?|$)/i.test(finalUrl);

    if (!upstream.ok && upstream.status !== 206) {
      return res.status(upstream.status).json({
        success: false,
        error: `Upstream HTTP ${upstream.status}`,
      });
    }

    if (looksLikeM3u8 && req.method !== 'HEAD') {
      const playlistText = await upstream.text();
      if (playlistText.trimStart().startsWith('#EXTM3U')) {
        const fwdProto = String(req.headers['x-forwarded-proto'] || '').split(',')[0].trim();
        const fwdHost = String(req.headers['x-forwarded-host'] || '').split(',')[0].trim();
        const proxyBaseUrl = `${fwdProto || req.protocol}://${fwdHost || req.get('host')}`;
        const rewritten = rewriteHlsPlaylist(
          playlistText,
          finalUrl,
          proxyBaseUrl,
          safeReferer,
          requestedAudio,
          proxyPath,
        );
        res.status(200);
        res.setHeader('Content-Type', 'application/vnd.apple.mpegurl; charset=utf-8');
        res.setHeader('Cache-Control', 'no-cache');
        return res.send(rewritten);
      }

      res.status(upstream.status);
      if (contentType) res.setHeader('Content-Type', contentType);
      return res.send(playlistText);
    }

    res.status(upstream.status);
    const forwardHeaders = [
      'content-type',
      'content-length',
      'content-range',
      'accept-ranges',
      'etag',
      'last-modified',
    ];
    for (const h of forwardHeaders) {
      const val = upstream.headers.get(h);
      if (val) res.setHeader(h, val);
    }
    if (!upstream.headers.get('accept-ranges')) {
      res.setHeader('Accept-Ranges', 'bytes');
    }

    if (req.method === 'HEAD' || !upstream.body) {
      return res.end();
    }

    const nodeStream = Readable.fromWeb(upstream.body);
    res.on('close', () => {
      try {
        nodeStream.destroy();
      } catch (_) {}
    });
    nodeStream.on('error', () => {
      try {
        if (!res.headersSent) {
          res.status(502).end();
        } else {
          res.end();
        }
      } catch (_) {}
    });
    return nodeStream.pipe(res);
  } catch (err) {
    if (!res.headersSent) {
      return res.status(502).json({
        success: false,
        error: 'Ағынды проксилеу қатесі',
        details: err.message,
      });
    }
    return res.end();
  }
}

async function handleHlsProxy(req, res) {
  return proxyMediaRequest(req, res, '/api/proxy/hls');
}

async function handleGeneralProxy(req, res) {
  return proxyMediaRequest(req, res, '/api/proxy');
}

/**
 * Streaming CORS-free Image Proxy (`/api/image-proxy`) for CORS-restricted domains
 * (e.g. `assets.fanart.tv`). Streams directly via `Readable.fromWeb(body).pipe(res)`
 * with strict 5-second timeout and 7-day immutable Cache-Control.
 */
async function handleImageProxy(req, res) {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET, HEAD, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Accept, Origin, Content-Type');

  if (req.method === 'OPTIONS') {
    return res.status(204).end();
  }

  const rawUrl = String(req.query.url || '').trim();
  if (!isValidProxyTarget(rawUrl)) {
    return res.status(400).json({
      success: false,
      error: 'Жарамды сурет URL мекенжайы қажет',
    });
  }

  try {
    const upstream = await fetch(rawUrl, {
      method: req.method === 'HEAD' ? 'HEAD' : 'GET',
      redirect: 'follow',
      signal: createTimeoutSignal(5000),
      headers: {
        'User-Agent': CHROME_USER_AGENT,
        Accept: 'image/avif,image/webp,image/png,image/jpeg,image/*,*/*;q=0.8',
      },
    });

    if (!upstream.ok) {
      return res.status(upstream.status).end();
    }

    res.status(200);
    const contentType = upstream.headers.get('content-type') || 'image/png';
    const contentLength = upstream.headers.get('content-length');
    const etag = upstream.headers.get('etag');
    res.setHeader('Content-Type', contentType);
    res.setHeader('Cache-Control', 'public, max-age=604800, immutable');
    if (contentLength) res.setHeader('Content-Length', contentLength);
    if (etag) res.setHeader('ETag', etag);

    if (req.method === 'HEAD' || !upstream.body) {
      return res.end();
    }

    const nodeStream = Readable.fromWeb(upstream.body);
    res.on('close', () => {
      try {
        nodeStream.destroy();
      } catch (_) {}
    });
    nodeStream.on('error', () => {
      try {
        if (!res.headersSent) res.status(502).end();
        else res.end();
      } catch (_) {}
    });
    return nodeStream.pipe(res);
  } catch (err) {
    if (!res.headersSent) {
      return res.status(502).json({
        success: false,
        error: 'Суретті проксилеу қатесі',
        details: err.message,
      });
    }
    return res.end();
  }
}

function assTimeToVtt(assTime) {
  const m = String(assTime || '')
    .trim()
    .match(/^(\d+):(\d{1,2}):(\d{1,2})(?:[.,](\d{1,3}))?$/);
  if (!m) return null;
  const hh = m[1].padStart(2, '0');
  const mm = m[2].padStart(2, '0');
  const ss = m[3].padStart(2, '0');
  const fracRaw = m[4] || '0';
  const ms =
    fracRaw.length >= 3
      ? fracRaw.slice(0, 3)
      : fracRaw.length === 2
        ? `${fracRaw}0`
        : `${fracRaw}00`;
  return `${hh}:${mm}:${ss}.${ms}`;
}

function parseVttTimeMs(vttTime) {
  const m = String(vttTime).match(/^(\d+):(\d{2}):(\d{2})\.(\d{3})$/);
  if (!m) return 0;
  return (
    Number(m[1]) * 3600000 +
    Number(m[2]) * 60000 +
    Number(m[3]) * 1000 +
    Number(m[4])
  );
}

function convertAssToWebVtt(assText) {
  const lines = String(assText || '').split(/\r?\n/);
  let inEvents = false;
  let startIdx = 1;
  let endIdx = 2;
  let textIdx = 9;
  const cues = [];

  for (const rawLine of lines) {
    const line = rawLine.trim();
    if (!line) continue;
    if (/^\[events\]$/i.test(line)) {
      inEvents = true;
      continue;
    }
    if (line.startsWith('[') && line.endsWith(']')) {
      inEvents = false;
      continue;
    }

    if (inEvents && /^format\s*:/i.test(line)) {
      const fields = line
        .replace(/^format\s*:/i, '')
        .split(',')
        .map((f) => f.trim().toLowerCase());
      const s = fields.indexOf('start');
      const e = fields.indexOf('end');
      const t = fields.indexOf('text');
      if (s >= 0) startIdx = s;
      if (e >= 0) endIdx = e;
      if (t >= 0) textIdx = t;
      continue;
    }

    if (/^dialogue\s*:/i.test(line)) {
      const payload = line.replace(/^dialogue\s*:/i, '');
      const parts = [];
      let remaining = payload;
      for (let i = 0; i < textIdx; i += 1) {
        const commaPos = remaining.indexOf(',');
        if (commaPos < 0) break;
        parts.push(remaining.slice(0, commaPos).trim());
        remaining = remaining.slice(commaPos + 1);
      }
      parts.push(remaining);

      if (parts.length <= Math.max(startIdx, endIdx)) continue;
      const startVtt = assTimeToVtt(parts[startIdx]);
      const endVtt = assTimeToVtt(parts[endIdx]);
      if (!startVtt || !endVtt) continue;

      let text = String(parts[textIdx] || '');
      // Skip vector drawings
      if (/\{\\[^}]*\\p[1-9]\d*[^}]*\}/.test(text)) continue;

      text = text
        .replace(/\{[^}]*\}/g, '')
        .replace(/\\N/gi, '\n')
        .replace(/\\h/gi, ' ')
        .trim();
      if (!text) continue;

      cues.push({
        startMs: parseVttTimeMs(startVtt),
        cue: `${startVtt} --> ${endVtt}\n${text}`,
      });
    }
  }

  cues.sort((a, b) => a.startMs - b.startMs);
  return `WEBVTT\n\n${cues.map((c) => c.cue).join('\n\n')}\n`;
}

/**
 * 100% CORS-free Subtitle Proxy (.vtt pass-through or .ass -> WebVTT conversion)
 */
async function handleSubtitleProxy(req, res) {
  setCorsHeaders(res);
  if (req.method === 'OPTIONS') {
    return res.status(204).end();
  }

  const targetUrl = String(req.query.url || '').trim();
  if (!isValidProxyTarget(targetUrl)) {
    return res.status(400).json({
      success: false,
      error: 'Жарамсыз субтитр сілтемесі',
    });
  }

  const rawReferer = String(req.query.referer || '').trim();
  const safeReferer = isValidProxyTarget(rawReferer) ? rawReferer : '';
  const headers = {
    'User-Agent': CHROME_USER_AGENT,
    Accept: 'text/vtt,text/plain,*/*',
  };
  if (safeReferer) {
    headers.Referer = safeReferer;
    const origin = buildOriginFromReferer(safeReferer);
    if (origin) headers.Origin = origin;
  }

  try {
    const upstream = await fetch(targetUrl, {
      redirect: 'follow',
      headers,
      signal: createTimeoutSignal(10000),
    });
    if (!upstream.ok) {
      return res.status(upstream.status).json({
        success: false,
        error: `Subtitle upstream HTTP ${upstream.status}`,
      });
    }

    const rawText = await upstream.text();
    const trimmed = rawText.trimStart();
    let vttOut = rawText;

    if (!trimmed.startsWith('WEBVTT') && (/\[Events\]/i.test(rawText) || /^Dialogue:/im.test(rawText))) {
      vttOut = convertAssToWebVtt(rawText);
    } else if (!trimmed.startsWith('WEBVTT')) {
      vttOut = `WEBVTT\n\n${rawText}`;
    }

    res.status(200);
    res.setHeader('Content-Type', 'text/vtt; charset=utf-8');
    res.setHeader('Cache-Control', 'public, max-age=600');
    return res.send(vttOut);
  } catch (err) {
    return res.status(502).json({
      success: false,
      error: 'Субтитр жүктеу қатесі',
      details: err.message,
    });
  }
}

module.exports = {
  isValidProxyTarget,
  resolveAniZoneBySlug,
  resolveExternalAnimeStream,
  handleGeneralProxy,
  handleImageProxy,
  handleHlsProxy,
  handleSubtitleProxy,
};
