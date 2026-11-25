'use strict';

const DREAMCAST_BASE = 'https://dreamerscast.com';
const PLAYLIST_CACHE_TTL_MS = 10 * 60 * 1000;
const playlistCache = new Map();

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
    .replace(/\s*\((?:tv|тв|\d{4})\)\s*/gi, ' ')
    .replace(
      /\s*[:\-–—]?\s*(?:\d+(?:st|nd|rd|th)?\s+season|season\s+\d+|part\s+\d+|cour\s+\d+)\b.*$/i,
      '',
    )
    .replace(/\s+/g, ' ')
    .trim();
}

function extractSeasonNumber(raw) {
  const s = String(raw || '').toLowerCase();
  if (/\b(?:2nd\s+season|season\s*2|второй\s+сезон|сезон\s*2|\b2\s+сезон|ii)\b/u.test(s)) return 2;
  if (/\b(?:3rd\s+season|season\s*3|третий\s+сезон|сезон\s*3|\b3\s+сезон|iii)\b/u.test(s)) return 3;
  if (/\b(?:4th\s+season|season\s*4|четв[её]ртый\s+сезон|сезон\s*4|\b4\s+сезон|iv)\b/u.test(s)) return 4;
  if (/\b(?:5th\s+season|season\s*5|пятый\s+сезон|сезон\s*5|\b5\s+сезон)\b/u.test(s)) return 5;
  const m = s.match(/\bseason\s*(\d+)\b/);
  if (m) return Number(m[1]);
  return 1;
}

function isFormatCompatible(targetFormat, dcType) {
  const tf = String(targetFormat || '').trim().toUpperCase();
  const dt = String(dcType || '').trim().toLowerCase();
  if (!tf || !dt) return true;
  const targetIsMovie = tf === 'MOVIE';
  const dcIsMovie = dt.includes('film') || dt.includes('movie') || dt.includes('фильм');
  if (targetIsMovie !== dcIsMovie) return false;
  return true;
}

function scoreTitles(candTitles, targetTitles) {
  let best = 0;
  for (const t of targetTitles) {
    const nt = normalizeTitle(t);
    if (!nt) continue;
    const tWords = nt.split(' ').filter((w) => w.length >= 2);
    if (tWords.length === 0) continue;
    const tSet = new Set(tWords);

    for (const c of candTitles) {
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

async function fetchShikimoriRussianTitle(malId) {
  if (!malId || Number(malId) <= 0) return '';
  try {
    const res = await fetch(`https://shikimori.one/api/animes/${Number(malId)}`, {
      signal: createTimeoutSignal(3500),
      headers: {
        'User-Agent': 'ArigatoPlayBackend/2.0',
        Accept: 'application/json',
      },
    });
    if (!res.ok) return '';
    const json = await res.json();
    return String(json?.russian || '').trim();
  } catch (_) {
    return '';
  }
}

async function searchDreamersCastApi(query) {
  try {
    const res = await fetch(`${DREAMCAST_BASE}/`, {
      method: 'POST',
      signal: createTimeoutSignal(6000),
      headers: {
        'Content-Type': 'application/x-www-form-urlencoded',
        'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) ArigatoPlay/2.0',
        Accept: 'application/json',
      },
      body: new URLSearchParams({
        search: query,
        pageSize: '12',
        pageNumber: '1',
      }).toString(),
    });
    if (!res.ok) return [];
    const json = await res.json();
    return Array.isArray(json?.releases) ? json.releases : [];
  } catch (_) {
    return [];
  }
}

/**
 * Searches Dream Cast (dreamerscast.com) by englishTitle, romajiTitle, cleaned title,
 * and Shikimori Russian title with +/- 1 year tolerance.
 */
async function searchDreamCastRelease({
  englishTitle = '',
  romajiTitle = '',
  title = '',
  malId = null,
  year = null,
  format = null,
}) {
  const queries = [];
  const seen = new Set();
  const pushQ = (q) => {
    const s = String(q || '').replace(/\s+/g, ' ').trim();
    if (!s || s.length < 2) return;
    const key = s.toLowerCase();
    if (!seen.has(key)) {
      seen.add(key);
      queries.push(s);
    }
  };

  pushQ(romajiTitle);
  pushQ(englishTitle);
  pushQ(title);
  pushQ(cleanBaseTitle(romajiTitle));
  pushQ(cleanBaseTitle(englishTitle));

  if (malId) {
    const ru = await fetchShikimoriRussianTitle(malId);
    if (ru) {
      pushQ(ru);
      pushQ(cleanBaseTitle(ru));
    }
  }

  if (queries.length === 0) return null;

  const targetSeason = extractSeasonNumber(englishTitle || romajiTitle || title);
  const candidates = [];
  const seenIds = new Set();

  for (const q of queries.slice(0, 5)) {
    const list = await searchDreamersCastApi(q);
    for (const item of list) {
      const id = Number(item?.id || 0);
      if (!id || seenIds.has(id) || !item.url) continue;
      seenIds.add(id);
      candidates.push(item);
    }
    if (candidates.length >= 12) break;
  }

  if (candidates.length === 0) return null;

  const parsedYear = Number(year || 0) > 1900 ? Number(year) : null;
  let best = null;
  let bestScore = 0;

  for (const item of candidates) {
    if (!isFormatCompatible(format, item.type)) continue;

    const itemYear = Number(item.dateissue || 0);
    if (parsedYear && itemYear > 1900 && Math.abs(parsedYear - itemYear) > 1) {
      continue;
    }

    const candTitles = [
      item.original,
      item.russian,
      cleanBaseTitle(item.original || ''),
      cleanBaseTitle(item.russian || ''),
    ].filter(Boolean);

    const sim = scoreTitles(candTitles, queries);
    if (sim < 0.72) continue;

    let score = sim;
    if (parsedYear && itemYear === parsedYear) score += 0.15;
    const itemSeason = extractSeasonNumber(`${item.original || ''} ${item.russian || ''}`);
    if (itemSeason === targetSeason) {
      score += 0.08;
    } else if (!parsedYear) {
      score -= 0.15;
    }

    if (score > bestScore) {
      bestScore = score;
      best = {
        id: Number(item.id),
        url: String(item.url || '').trim(),
        title: String(item.original || item.russian || '').trim(),
        year: itemYear > 1900 ? itemYear : null,
      };
    }
  }

  return best;
}

/**
 * Decodes PlayerJS #2 encoded playlist string from dreamerscast.com release HTML.
 */
function decodePlayerJsPlaylist(rawEncoded) {
  const parts = String(rawEncoded || '').split('//');
  const tryLengths = [88];
  for (let len = 4; len <= 160; len += 4) {
    if (len !== 88) tryLengths.push(len);
  }

  for (const trashLen of tryLengths) {
    const joined =
      parts[0] +
      parts
        .slice(1)
        .map((p) => p.slice(trashLen))
        .join('');
    try {
      const decoded = Buffer.from(joined, 'base64').toString('utf8');
      const parsed = JSON.parse(decoded);
      if (parsed && Array.isArray(parsed.file)) {
        return parsed.file;
      }
    } catch (_) {}
  }
  return [];
}

function parseEpisodeNumber(titleStr, fallbackIndex) {
  const s = String(titleStr || '').trim();
  const m =
    s.match(/(?:серия|episode|ep\.?)\s*(\d+)/iu) ||
    s.match(/\b(\d+)\b/);
  if (m) {
    const n = Number(m[1]);
    if (Number.isFinite(n) && n > 0) return n;
  }
  return fallbackIndex;
}

function extractHlsUrl(fileField) {
  const raw = String(fileField || '').trim();
  if (!raw) return '';
  const m = raw.match(/https?:\/\/[^\s"']+?\.m3u8[^\s"']*/i);
  if (m) return m[0];
  const mp4 = raw.match(/https?:\/\/[^\s"']+?\.mp4[^\s"']*/i);
  if (mp4) return mp4[0];
  return '';
}

async function fetchReleasePlaylist(releaseUrl) {
  const cleanPath = String(releaseUrl || '').trim();
  if (!cleanPath) return [];

  const cached = playlistCache.get(cleanPath);
  if (cached && Date.now() < cached.expiresAt) {
    return cached.items;
  }

  const fullUrl = cleanPath.startsWith('http')
    ? cleanPath
    : `${DREAMCAST_BASE}/${cleanPath.replace(/^\/+/, '')}`;

  try {
    const res = await fetch(fullUrl, {
      signal: createTimeoutSignal(7000),
      headers: {
        'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) ArigatoPlay/2.0',
        Accept: 'text/html,application/xhtml+xml',
      },
    });
    if (!res.ok) return [];
    const html = await res.text();
    const match = html.match(/Playerjs\("#2([^"]+)"/);
    if (!match || !match[1]) return [];
    const items = decodePlayerJsPlaylist(match[1]);
    if (items.length > 0) {
      playlistCache.set(cleanPath, {
        items,
        expiresAt: Date.now() + PLAYLIST_CACHE_TTL_MS,
      });
    }
    return items;
  } catch (_) {
    return [];
  }
}

/**
 * Fetches a direct ad-free HLS (.m3u8) stream for a Dream Cast release and episode,
 * proxied through /api/proxy/hls for 100% CORS-free Web (kIsWeb) playback.
 */
async function fetchDreamCastEpisode({
  releaseUrl,
  episodeNumber = 1,
  proxyBaseUrl = '',
}) {
  const epNum = Math.max(1, Number(episodeNumber) || 1);
  const items = await fetchReleasePlaylist(releaseUrl);
  if (!Array.isArray(items) || items.length === 0) return null;

  const episodes = [];
  let matchedItem = null;

  items.forEach((item, idx) => {
    const num = parseEpisodeNumber(item?.title, idx + 1);
    episodes.push(num);
    if (num === epNum && !matchedItem) {
      matchedItem = item;
    }
  });

  if (!matchedItem) return null;
  const directUrl = extractHlsUrl(matchedItem.file);
  if (!directUrl) return null;

  const wrap = (u) => {
    if (!u) return '';
    if (!proxyBaseUrl) return u;
    if (u.toLowerCase().includes('.m3u8')) {
      return `${proxyBaseUrl}/api/proxy/hls?url=${encodeURIComponent(u)}&referer=${encodeURIComponent(`${DREAMCAST_BASE}/`)}`;
    }
    return `${proxyBaseUrl}/api/proxy?url=${encodeURIComponent(u)}`;
  };

  const proxiedUrl = wrap(directUrl);
  const qualities = {
    '1080p': proxiedUrl,
    '720p': proxiedUrl,
    Auto: proxiedUrl,
  };

  return {
    id: 'dreamcast_ru',
    name: 'Dream Cast',
    language: 'ru',
    kind: 'dub',
    flag: '🇷🇺',
    provider: 'dreamcast',
    videoUrl: proxiedUrl,
    qualities,
    subtitles: [],
    headers: {},
    opStart: null,
    opEnd: null,
    isDirectSource: true,
    isCustom: false,
    episodes: Array.from(new Set(episodes)).sort((a, b) => a - b),
  };
}

module.exports = {
  searchDreamCastRelease,
  fetchDreamCastEpisode,
};
