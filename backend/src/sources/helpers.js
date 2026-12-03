'use strict';

const SOURCE_TIMEOUT_MS = 7000;

const BROWSER_USER_AGENT =
  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

// In-memory cache: malId -> { russian, names, expiresAt }
const shikimoriTitleCache = new Map();
const SHIKIMORI_TTL_MS = 6 * 60 * 60 * 1000;

function createTimeoutSignal(ms = SOURCE_TIMEOUT_MS) {
  if (typeof AbortSignal !== 'undefined' && typeof AbortSignal.timeout === 'function') {
    return AbortSignal.timeout(ms);
  }
  const c = new AbortController();
  const t = setTimeout(() => c.abort(), ms);
  if (typeof t.unref === 'function') t.unref();
  return c.signal;
}

async function fetchJsonWithTimeout(url, options = {}, timeoutMs = SOURCE_TIMEOUT_MS) {
  try {
    const res = await fetch(url, {
      ...options,
      signal: createTimeoutSignal(timeoutMs),
      headers: {
        'User-Agent': BROWSER_USER_AGENT,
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

function decodeHtmlEntities(raw) {
  return String(raw || '')
    .replace(/&#0*39;|&apos;/gi, "'")
    .replace(/&quot;/gi, '"')
    .replace(/&amp;/gi, '&')
    .replace(/&lt;/gi, '<')
    .replace(/&gt;/gi, '>');
}

function normalizeTitle(raw) {
  return decodeHtmlEntities(raw)
    .toLowerCase()
    .replace(/ё/g, 'е')
    .replace(/[^\p{L}\p{N}\s]+/gu, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

/**
 * Strips colon subtitles, season/part/cour/arc suffixes so fallback search finds the series.
 */
function stripSeasonSuffix(raw) {
  let s = decodeHtmlEntities(raw)
    .replace(/\s*\[[^\]]*\]\s*/g, ' ')
    .replace(/\s*\((?:tv|тв|\d{4}|season\s*\d+|сезон\s*\d+|\d+\s*сезон)\)\s*/giu, ' ')
    .replace(
      /\s*[:\-–—]?\s*(?:the\s+final\s+season|final\s+season|\d+(?:st|nd|rd|th)?\s+season|season\s+\d+|part\s+\d+|cour\s+\d+|\d+\s*сезон|сезон\s*\d+|часть\s*\d+|ii|iii|iv)\b.*$/iu,
      '',
    )
    .replace(/\b(?:tv|тв)\b/giu, ' ')
    .replace(/\s+/g, ' ')
    .trim();

  // Strip everything after ':' when there is a meaningful prefix (>= 3 chars, not "Re:")
  const colonIdx = s.indexOf(':');
  if (colonIdx >= 4) {
    s = s.slice(0, colonIdx).trim();
  }

  // Also strip trailing bare season digits like "Naruto 2" only if preceded by >= 4 chars
  s = s.replace(/^(.{4,}?)\s+[2-9]$/, '$1').trim();
  return s;
}

function extractSeasonNumber(raw) {
  const s = String(raw || '').toLowerCase();
  const m =
    s.match(/\bseason\s*(\d+)\b/i) ||
    s.match(/\b(\d+)(?:st|nd|rd|th)\s+season\b/i) ||
    s.match(/\bсезон\s*(\d+)\b/iu) ||
    s.match(/\b(\d+)\s*сезон\b/iu);
  if (m) return Number(m[1]);
  if (/\b(?:второй\s+сезон|ii)\b/iu.test(s)) return 2;
  if (/\b(?:третий\s+сезон|iii)\b/iu.test(s)) return 3;
  if (/\b(?:четв[её]ртый\s+сезон|iv)\b/iu.test(s)) return 4;
  if (/\b(?:пятый\s+сезон)\b/iu.test(s)) return 5;
  return 1;
}

function hasCyrillic(str) {
  return /[а-яёА-ЯЁ]/.test(String(str || ''));
}

function buildMultiFallbackQueries({
  romaji = '',
  english = '',
  russian = '',
  title = '',
  synonyms = [],
  preferRussian = false,
}) {
  const queries = [];
  const seen = new Set();
  const push = (val) => {
    const clean = String(val || '').replace(/\s+/g, ' ').trim();
    if (!clean || clean.length < 2) return;
    const key = clean.toLowerCase();
    if (!seen.has(key)) {
      seen.add(key);
      queries.push(clean);
    }
  };

  const cyrillicSynonyms = Array.isArray(synonyms)
    ? synonyms.filter((s) => hasCyrillic(s))
    : [];

  if (preferRussian) {
    push(russian);
    push(stripSeasonSuffix(russian));
    for (const s of cyrillicSynonyms) {
      push(s);
      push(stripSeasonSuffix(s));
    }
  }

  push(romaji);
  push(english);
  push(title);
  push(stripSeasonSuffix(romaji));
  push(stripSeasonSuffix(english));
  push(stripSeasonSuffix(title));

  if (!preferRussian) {
    push(russian);
    push(stripSeasonSuffix(russian));
    for (const s of cyrillicSynonyms) {
      push(s);
    }
  }

  // Shortened prefix before colon for long titles like "Re:Zero - Starting Life..."
  for (const base of [english, romaji, russian]) {
    const raw = String(base || '').trim();
    const colonIdx = raw.indexOf(':');
    if (colonIdx >= 4 && colonIdx <= 36) {
      push(raw.slice(0, colonIdx).trim());
    }
  }

  return queries;
}

/**
 * Computes best token-level F1 / exact / containment similarity between candidate & target titles.
 */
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
      if (overlap === 0) continue;

      const precision = overlap / cSet.size;
      const recall = overlap / tSet.size;
      let score = (2 * precision * recall) / (precision + recall);

      // Mild boost when one clean title contains the other cleanly
      if (nt.length >= 4 && nc.length >= 4 && (nc.includes(nt) || nt.includes(nc))) {
        score = Math.max(score, Math.min(0.92, score + 0.12));
      }
      if (score > best) best = score;
    }
  }
  return best;
}

// In-memory cache: anilistId -> malId (via ARM / Fribb)
const anilistToMalCache = new Map();

async function resolveMalIdForAnilist(anilistId) {
  const numId = Number(anilistId || 0);
  if (!Number.isInteger(numId) || numId <= 0) return null;
  if (anilistToMalCache.has(numId)) return anilistToMalCache.get(numId);

  const arm = await fetchJsonWithTimeout(
    `https://arm.haglund.dev/api/v2/anilist?id=${numId}`,
    {},
    4000,
  );
  const mal = Number(arm?.myanimelist || 0);
  if (Number.isInteger(mal) && mal > 0) {
    anilistToMalCache.set(numId, mal);
    return mal;
  }
  return null;
}

/**
 * Resolves Russian title via Shikimori API (using mal_id, or Fribb/ARM lookup from anilistId)
 * or AniList Cyrillic synonyms.
 */
async function resolveRussianTitle({
  anilistId = null,
  malId = null,
  russian = '',
  synonyms = [],
} = {}) {
  const direct = String(russian || '').trim();
  if (direct && hasCyrillic(direct)) return direct;

  if (Array.isArray(synonyms)) {
    const cyr = synonyms.find((s) => hasCyrillic(s));
    if (cyr) return String(cyr).trim();
  }

  let cleanMal = Number(malId || 0);
  if ((!Number.isInteger(cleanMal) || cleanMal <= 0) && anilistId) {
    cleanMal = Number((await resolveMalIdForAnilist(anilistId)) || 0);
  }
  if (!Number.isInteger(cleanMal) || cleanMal <= 0) return '';

  const cached = shikimoriTitleCache.get(cleanMal);
  if (cached && Date.now() < cached.expiresAt) {
    return cached.russian || '';
  }

  const data = await fetchJsonWithTimeout(
    `https://shikimori.one/api/animes/${cleanMal}`,
    {
      headers: {
        'User-Agent': 'ArigatoPlay/2.0',
        Accept: 'application/json',
      },
    },
    SOURCE_TIMEOUT_MS,
  );

  const ruTitle = String(data?.russian || '').trim();
  if (ruTitle) {
    shikimoriTitleCache.set(cleanMal, {
      russian: ruTitle,
      expiresAt: Date.now() + SHIKIMORI_TTL_MS,
    });
  }
  return ruTitle;
}

/**
 * Wraps any external media URL through `/api/proxy?url=...` (100% CORS-free on Web & Native).
 */
function wrapProxyUrl(proxyBaseUrl, rawUrl, { referer = '' } = {}) {
  const cleanUrl = String(rawUrl || '').trim();
  if (!cleanUrl) return '';
  if (cleanUrl.includes('/api/proxy?')) return cleanUrl;

  const base = String(proxyBaseUrl || '').replace(/\/+$/, '');
  if (!base) return cleanUrl;

  const params = new URLSearchParams();
  params.set('url', cleanUrl);
  if (referer) params.set('referer', referer);
  return `${base}/api/proxy?${params.toString()}`;
}

function wrapSubtitleProxyUrl(proxyBaseUrl, rawUrl, { referer = '' } = {}) {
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

module.exports = {
  SOURCE_TIMEOUT_MS,
  BROWSER_USER_AGENT,
  createTimeoutSignal,
  fetchJsonWithTimeout,
  decodeHtmlEntities,
  normalizeTitle,
  stripSeasonSuffix,
  extractSeasonNumber,
  hasCyrillic,
  buildMultiFallbackQueries,
  scoreTitleSimilarity,
  resolveRussianTitle,
  wrapProxyUrl,
  wrapSubtitleProxyUrl,
};
