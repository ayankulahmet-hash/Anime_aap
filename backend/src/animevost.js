'use strict';

const ANIMEVOST_ENDPOINTS = [
  'https://api.animevost.org/v1',
  'https://api.animetop.info/v1',
  'https://api.vost.pw/v1',
];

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
    .replace(/\s*\[.*?\]\s*/g, ' ')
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
  if (/\b(?:2nd\s+season|season\s*2|второй\s+сезон|сезон\s*2|ii)\b/u.test(s)) return 2;
  if (/\b(?:3rd\s+season|season\s*3|третий\s+сезон|сезон\s*3|iii)\b/u.test(s)) return 3;
  if (/\b(?:4th\s+season|season\s*4|четв[её]ртый\s+сезон|сезон\s*4|iv)\b/u.test(s)) return 4;
  if (/\b(?:5th\s+season|season\s*5|пятый\s+сезон|сезон\s*5)\b/u.test(s)) return 5;
  const m = s.match(/\bseason\s*(\d+)\b/);
  if (m) return Number(m[1]);
  return 1;
}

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

function isVostFormatCompatible(targetFormat, vostType) {
  const tf = String(targetFormat || '').trim().toUpperCase();
  const vt = String(vostType || '').trim().toLowerCase();
  if (!tf || !vt) return true;

  const targetIsMovie = tf === 'MOVIE';
  const vostIsMovie = vt.includes('фильм') || vt.includes('movie');
  if (targetIsMovie !== vostIsMovie) return false;

  if ((tf === 'TV' || tf === 'TV_SHORT') && (vt.includes('ova') || vt.includes('спэшл'))) {
    return false;
  }
  return true;
}

function scoreCandidateTitles(candTitles, targetTitles) {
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

async function postFormJson(url, formParams, timeoutMs = 6000) {
  try {
    const res = await fetch(url, {
      method: 'POST',
      signal: createTimeoutSignal(timeoutMs),
      headers: {
        'Content-Type': 'application/x-www-form-urlencoded',
        'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) ArigatoPlay/2.0',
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

/**
 * Searches open AnimeVost REST API using englishTitle, romajiTitle, cleaned title,
 * and (+/- 1 year) matching to return the exact AnimeVost release ID.
 */
async function searchAnimeVostRelease({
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

  pushQ(englishTitle);
  pushQ(romajiTitle);
  pushQ(title);
  pushQ(cleanBaseTitle(englishTitle));
  pushQ(cleanBaseTitle(romajiTitle));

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

  for (const endpoint of ANIMEVOST_ENDPOINTS) {
    let endpointResponded = false;
    for (const q of queries.slice(0, 4)) {
      const json = await postFormJson(`${endpoint}/search`, { name: q }, 5500);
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

  const parsedYear = Number(year || 0) > 1900 ? Number(year) : null;
  let best = null;
  let bestScore = 0;

  for (const item of candidates) {
    if (!isVostFormatCompatible(format, item.type)) continue;

    const itemYear = Number(String(item.year || '').match(/\d{4}/)?.[0] || 0);
    if (parsedYear && itemYear > 1900 && Math.abs(parsedYear - itemYear) > 1) {
      continue;
    }

    const entryTitles = parseAnimeVostEntryTitles(item.title);
    const sim = scoreCandidateTitles(entryTitles, queries);
    if (sim < 0.72) continue;

    let score = sim;
    if (parsedYear && itemYear === parsedYear) score += 0.15;
    const itemSeason = extractSeasonNumber(item.title);
    if (itemSeason === targetSeason) {
      score += 0.08;
    } else if (!parsedYear) {
      score -= 0.15;
    }

    if (score > bestScore) {
      bestScore = score;
      best = {
        id: Number(item.id),
        title: String(item.title || '').trim(),
        year: itemYear || null,
      };
    }
  }

  return best;
}

function wrapViaGeneralProxy(proxyBaseUrl, rawUrl) {
  const cleanUrl = String(rawUrl || '').trim();
  if (!cleanUrl) return '';
  const base = String(proxyBaseUrl || '').replace(/\/+$/, '');
  if (!base) return cleanUrl;
  return `${base}/api/proxy?url=${encodeURIComponent(cleanUrl)}`;
}

/**
 * Fetches direct ad-free HD/STD MP4 stream for a specific episode from AnimeVost REST API,
 * proxied via /api/proxy for 100% CORS-free playback on Flutter Web & native.
 */
async function fetchAnimeVostEpisode({
  animevostId,
  episodeNumber = 1,
  proxyBaseUrl = '',
}) {
  const cleanId = Number(animevostId || 0);
  if (!Number.isInteger(cleanId) || cleanId <= 0) return null;
  const epNum = Math.max(1, Number(episodeNumber) || 1);

  let playlist = null;
  for (const endpoint of ANIMEVOST_ENDPOINTS) {
    const res = await postFormJson(`${endpoint}/playlist`, { id: String(cleanId) }, 6000);
    if (Array.isArray(res) && res.length > 0) {
      playlist = res;
      break;
    }
  }
  if (!Array.isArray(playlist) || playlist.length === 0) return null;

  let matchedItem = null;
  for (const item of playlist) {
    if (!item || typeof item !== 'object') continue;
    const nameStr = String(item.name || '');
    const numMatch = nameStr.match(/(\d+)/);
    const parsedNum = numMatch ? Number(numMatch[1]) : null;
    if (parsedNum === epNum) {
      matchedItem = item;
      break;
    }
  }
  if (!matchedItem && playlist.length === 1 && epNum === 1) {
    matchedItem = playlist[0];
  }
  if (!matchedItem) return null;

  const normalizeMediaUrl = (u) => {
    let s = String(u || '').replace(/\\\//g, '/').trim();
    if (!s) return '';
    if (s.startsWith('//')) s = `https:${s}`;
    return s;
  };

  const rawHd = normalizeMediaUrl(matchedItem.hd);
  const rawStd = normalizeMediaUrl(matchedItem.std);
  if (!rawHd && !rawStd) return null;

  const qualities = {};
  if (rawHd) qualities['720p'] = wrapViaGeneralProxy(proxyBaseUrl, rawHd);
  if (rawStd) qualities['480p'] = wrapViaGeneralProxy(proxyBaseUrl, rawStd);

  const videoUrl = qualities['720p'] || qualities['480p'];
  if (!videoUrl) return null;

  return {
    id: 'animevost_ru',
    name: 'AnimeVost',
    language: 'ru',
    kind: 'dub',
    flag: '🇷🇺',
    provider: 'animevost',
    videoUrl,
    qualities,
    subtitles: [],
    headers: {},
    proxied: Boolean(proxyBaseUrl),
    isDirectSource: true,
    isCustom: false,
  };
}

module.exports = {
  searchAnimeVostRelease,
  fetchAnimeVostEpisode,
};
