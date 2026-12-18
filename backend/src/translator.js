'use strict';

const fs = require('fs');
const path = require('path');
const https = require('https');

// Optional external kk_overrides.json loaded once into RAM
let EXTERNAL_KK_OVERRIDES = {};
try {
  const overridesPath = path.join(__dirname, '..', 'data', 'kk_overrides.json');
  if (fs.existsSync(overridesPath)) {
    const parsed = JSON.parse(fs.readFileSync(overridesPath, 'utf8'));
    if (parsed && typeof parsed === 'object') {
      EXTERNAL_KK_OVERRIDES = parsed;
    }
  }
} catch (_) {}

/**
 * UI Display-Only Localization Service (`ru` & `kk`).
 * - Strictly RAM-only `Map` cache (TTL 12h, max 500 entries — ZERO PostgreSQL writes!).
 * - NEVER mutates internal API keys (`anilistId`, `englishTitle`, `romajiTitle`, `malId`, `tmdbId`, `genres`).
 * - Shikimori API is used strictly for Russian text fallback (NEVER images!).
 */

const TRANSLATION_TTL_MS = 24 * 60 * 60 * 1000; // 24 hours RAM cache
const TRANSLATION_MAX_ENTRIES = 1500;
const REQUEST_TIMEOUT_MS = 3500;
const GROQ_TRANSLATE_TIMEOUT_MS = 6500;
const MAX_CONCURRENCY = 3;

const GROQ_CHAT_URL = 'https://api.groq.com/openai/v1/chat/completions';
const GROQ_FALLBACK_MODELS = [
  'qwen/qwen3.8-27b',
  'openai/gpt-oss-120b',
  'openai/gpt-oss-20b',
];

const translationRamCache = new Map(); // cacheKey -> { value, expiresAt }
const shikimoriTextRamCache = new Map(); // malId -> { value: { titleRu, descriptionRu }, expiresAt }

/**
 * Hand-curated Kazakh display titles for the most popular anime franchises.
 * Keys are normalized lowercase English / Romaji / Russian titles.
 */
const KK_TITLE_OVERRIDES = {
  ...EXTERNAL_KK_OVERRIDES,
  // Attack on Titan
  'attack on titan': 'Титандар шабуылы',
  'shingeki no kyojin': 'Титандар шабуылы',
  'атака титанов': 'Титандар шабуылы',
  // Jujutsu Kaisen
  'jujutsu kaisen': 'Сиқырлы шайқас',
  'магическая битва': 'Сиқырлы шайқас',
  // Demon Slayer
  'demon slayer': 'Жындарды жоюшы қылыш',
  'demon slayer kimetsu no yaiba': 'Жындарды жоюшы қылыш',
  'kimetsu no yaiba': 'Жындарды жоюшы қылыш',
  'клинок рассекающий демонов': 'Жындарды жоюшы қылыш',
  // One Piece
  'one piece': 'Ван Пис',
  'ван пис': 'Ван Пис',
  // Naruto
  'naruto': 'Наруто',
  'наруто': 'Наруто',
  'naruto shippuden': 'Наруто: Ураган шежіресі',
  'naruto shippuuden': 'Наруто: Ураган шежіресі',
  'наруто ураганные хроники': 'Наруто: Ураган шежіресі',
  // Death Note
  'death note': 'Өлім дәптері',
  'тетрадь смерти': 'Өлім дәптері',
  // Fullmetal Alchemist
  'fullmetal alchemist brotherhood': 'Болат алхимик: Бауырластық',
  'hagane no renkinjutsushi fullmetal alchemist': 'Болат алхимик: Бауырластық',
  'стальной алхимик братство': 'Болат алхимик: Бауырластық',
  // Solo Leveling
  'solo leveling': 'Жалғыз деңгей көтеру',
  'ore dake level up na ken': 'Жалғыз деңгей көтеру',
  'поднятие уровня в одиночку': 'Жалғыз деңгей көтеру',
  // Chainsaw Man
  'chainsaw man': 'Аралы адам',
  'человек бензопила': 'Аралы адам',
  // Frieren
  'frieren beyond journey s end': 'Фрирен: Саяхат соңында',
  'sousou no frieren': 'Фрирен: Саяхат соңында',
  'провожающая в последний путь фрирен': 'Фрирен: Саяхат соңында',
  // Spy x Family
  'spy x family': 'Тыңшы отбасы',
  'семья шпиона': 'Тыңшы отбасы',
  // Vinland Saga
  'vinland saga': 'Винланд туралы дастан',
  'сага о винланде': 'Винланд туралы дастан',
  // Tokyo Ghoul
  'tokyo ghoul': 'Токио гулі',
  'токийский гуль': 'Токио гулі',
  // Bleach
  'bleach': 'Блич',
  'блич': 'Блич',
  // Hunter x Hunter
  'hunter x hunter': 'Аңшы × Аңшы',
  'охотник х охотник': 'Аңшы × Аңшы',
  // My Hero Academia
  'my hero academia': 'Менің батырлық академиям',
  'boku no hero academia': 'Менің батырлық академиям',
  'моя геройская академия': 'Менің батырлық академиям',
  // Sword Art Online
  'sword art online': 'Қылыш өнері онлайн',
  'мастера меча онлайн': 'Қылыш өнері онлайн',
  // Black Clover
  'black clover': 'Қара беде',
  'черный клевер': 'Қара беде',
  // Haikyuu
  'haikyu': 'Волейбол!!',
  'haikyuu': 'Волейбол!!',
  'волейбол': 'Волейбол!!',
  // Blue Lock
  'blue lock': 'Көк түрме',
  'синяя тюрьма блю лок': 'Көк түрме',
  'синяя тюрьма': 'Көк түрме',
  // Steins;Gate
  'steins gate': 'Штейн қақпасы',
  'врата штейна': 'Штейн қақпасы',
  // One Punch Man
  'one punch man': 'Бір соққылы адам',
  'ванпанчмен': 'Бір соққылы адам',
  // Mob Psycho 100
  'mob psycho 100': 'Моб Психо 100',
  'моб психо 100': 'Моб Психо 100',
  // Dandadan
  'dan da dan': 'Дандадан',
  'dandadan': 'Дандадан',
  'дандадан': 'Дандадан',
  // Apothecary Diaries
  'the apothecary diaries': 'Дәріханашының монологы',
  'kusuriya no hitorigoto': 'Дәріханашының монологы',
  'монолог фармацевта': 'Дәріханашының монологы',
  // Oshi no Ko
  'oshi no ko': 'Жұлдыз баласы',
  'звездное дитя': 'Жұлдыз баласы',
  // Tokyo Revengers
  'tokyo revengers': 'Токио кек алушылары',
  'токийские мстители': 'Токио кек алушылары',
  // Dr. Stone
  'dr stone': 'Доктор Стоун',
  'доктор стоун': 'Доктор Стоун',
  // Code Geass
  'code geass lelouch of the rebellion': 'Код Гиас: Көтерілісші Лелуш',
  'code geass': 'Код Гиас',
  // Movies
  'your name': 'Сенің есімің',
  'kimi no na wa': 'Сенің есімің',
  'твое имя': 'Сенің есімің',
  'spirited away': 'Елестер әлемінде',
  'sen to chihiro no kamikakushi': 'Елестер әлемінде',
  'унесенные призраками': 'Елестер әлемінде',
  'weathering with you': 'Сенімен бірге ауа райы',
  'tenki no ko': 'Сенімен бірге ауа райы',
  'дитя погоды': 'Сенімен бірге ауа райы',
};

function createTimeoutSignal(ms = REQUEST_TIMEOUT_MS) {
  if (typeof AbortSignal !== 'undefined' && typeof AbortSignal.timeout === 'function') {
    return AbortSignal.timeout(ms);
  }
  const c = new AbortController();
  const t = setTimeout(() => c.abort(), ms);
  if (typeof t.unref === 'function') t.unref();
  return c.signal;
}

function normalizeLookupKey(raw) {
  return String(raw || '')
    .toLowerCase()
    .replace(/ё/g, 'е')
    .replace(/[^\p{L}\p{N}\s]+/gu, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

function hasCyrillic(str) {
  return /[а-яёА-ЯЁәғқңөұүһіӘҒҚҢӨҰҮҺІ]/.test(String(str || ''));
}

function getRamCache(map, key) {
  const entry = map.get(key);
  if (!entry) return undefined;
  if (Date.now() > entry.expiresAt) {
    map.delete(key);
    return undefined;
  }
  return entry.value;
}

function setRamCache(map, key, value, ttlMs = TRANSLATION_TTL_MS) {
  if (map.has(key)) map.delete(key);
  map.set(key, { value, expiresAt: Date.now() + ttlMs });
  while (map.size > TRANSLATION_MAX_ENTRIES) {
    const oldest = map.keys().next().value;
    if (oldest === undefined) break;
    map.delete(oldest);
  }
  return value;
}

/**
 * Strips Shikimori BB-code markup (`[character=123]Name[/character]`, `[i]`, `[url=...]`, etc.)
 * and HTML tags so descriptions are clean plain text.
 */
function stripShikimoriBbCode(raw) {
  let s = String(raw || '');
  if (!s.trim()) return '';
  s = s
    .replace(/\[(?:character|anime|manga|person|url)[^\]]*\]([\s\S]*?)\[\/(?:character|anime|manga|person|url)\]/gi, '$1')
    .replace(/\[\/?(?:i|b|u|s|spoiler|quote|code|size|color|center|right|left|list|\*|character|anime|manga|person|url)[^\]]*\]/gi, '')
    .replace(/\[\[([^\]|]+)(?:\|([^\]]+))?\]\]/g, (_, a, b) => b || a)
    .replace(/<br\s*\/?>/gi, '\n')
    .replace(/<[^>]+>/g, '')
    .replace(/&quot;/g, '"')
    .replace(/&amp;/g, '&')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&#39;/g, "'")
    .replace(/&nbsp;/g, ' ')
    .replace(/[ \t]+\n/g, '\n')
    .replace(/\n{3,}/g, '\n\n')
    .trim();
  return s;
}

/**
 * Looks up a curated Kazakh title override for any candidate title (English, Romaji, Russian).
 */
function lookupKkTitleOverride(...candidates) {
  for (const cand of candidates) {
    const norm = normalizeLookupKey(cand);
    if (!norm) continue;
    if (KK_TITLE_OVERRIDES[norm]) {
      return KK_TITLE_OVERRIDES[norm];
    }
  }
  return null;
}

/**
 * Fetches ONLY Russian title & cleaned description from Shikimori API (NEVER images!).
 * Cached in RAM for 12 hours (max 500 entries).
 */
async function fetchShikimoriRussianText(malId) {
  const numMal = Number(malId || 0);
  if (!Number.isInteger(numMal) || numMal <= 0) {
    return { titleRu: '', descriptionRu: '' };
  }

  const cached = getRamCache(shikimoriTextRamCache, numMal);
  if (cached !== undefined) return cached;

  try {
    const res = await fetch(`https://shikimori.one/api/animes/${numMal}`, {
      signal: createTimeoutSignal(REQUEST_TIMEOUT_MS),
      headers: {
        'User-Agent': 'ArigatoApp',
        Accept: 'application/json',
      },
    });
    if (!res.ok) {
      return setRamCache(
        shikimoriTextRamCache,
        numMal,
        { titleRu: '', descriptionRu: '' },
        10 * 60 * 1000,
      );
    }
    const data = await res.json();
    const titleRu = String(data?.russian || '').trim();
    const descriptionRu = stripShikimoriBbCode(data?.description || '');
    return setRamCache(shikimoriTextRamCache, numMal, { titleRu, descriptionRu });
  } catch (_) {
    return { titleRu: '', descriptionRu: '' };
  }
}

function getGroqModelChain() {
  const configured = String(process.env.AI_MODEL || '').trim();
  const list = [];
  if (configured) list.push(configured);
  for (const m of GROQ_FALLBACK_MODELS) {
    if (!list.includes(m)) list.push(m);
  }
  return list;
}

function stripGroqThinkTags(raw) {
  return String(raw || '')
    .replace(/<think>[\s\S]*?<\/think>/gi, '')
    .replace(/<think>[\s\S]*$/gi, '')
    .replace(/^```(?:json)?\s*/i, '')
    .replace(/\s*```$/i, '')
    .trim();
}

async function callGroqChatForTranslation({ systemPrompt, userPrompt, maxTokens = 400 }) {
  const groqKey = String(process.env.GROQ_API_KEY || '').trim();
  if (!groqKey) return '';

  const models = getGroqModelChain();
  for (const model of models) {
    try {
      const res = await fetch(GROQ_CHAT_URL, {
        method: 'POST',
        signal: createTimeoutSignal(GROQ_TRANSLATE_TIMEOUT_MS),
        headers: {
          'Content-Type': 'application/json',
          Authorization: `Bearer ${groqKey}`,
        },
        body: JSON.stringify({
          model,
          messages: [
            { role: 'system', content: systemPrompt },
            { role: 'user', content: userPrompt },
          ],
          max_tokens: maxTokens,
          temperature: 0.15,
        }),
      });
      if (!res.ok) continue;
      const json = await res.json();
      const out = stripGroqThinkTags(json?.choices?.[0]?.message?.content || '');
      if (out) return out;
    } catch (_) {
      // Fall through to next model or fallback adapter
    }
  }
  return '';
}

/**
 * Translates a single text string to `targetLang` (`kk` or `ru`).
 * Priority for `kk`:
 *   1) Curated dictionary (`kk_overrides.json` / `KK_TITLE_OVERRIDES`)
 *   2) Groq API (when `GROQ_API_KEY` is configured; silent fallback on error/limit)
 *   3) Optional LibreTranslate (`TRANSLATE_API_URL`) -> Google Translate gtx -> MyMemory
 * Never caches empty or failed translations; caches valid hits in RAM Map for 24h.
 */
async function translateText(text, { sourceLang = 'auto', targetLang = 'kk', isTitle = false } = {}) {
  const clean = String(text || '').trim();
  if (!clean) return '';

  const tl = String(targetLang || 'kk').trim().toLowerCase();
  if (!['kk', 'ru'].includes(tl)) return clean;

  if (tl === 'kk' && (isTitle || clean.length <= 120)) {
    const override = lookupKkTitleOverride(clean);
    if (override) return override;
  }

  const sl =
    sourceLang && sourceLang !== 'auto'
      ? String(sourceLang).trim().toLowerCase()
      : hasCyrillic(clean)
        ? 'ru'
        : 'en';

  if (sl === tl) return clean;

  const cacheKey = `${sl}:${tl}:${clean.slice(0, 600)}`;
  const cached = getRamCache(translationRamCache, cacheKey);
  if (cached !== undefined) return cached;

  const trimmedInput = clean.length > 1800 ? `${clean.slice(0, 1800)}...` : clean;

  // 1. Groq natural Kazakh translation (primary dynamic engine for kk)
  if (tl === 'kk' && String(process.env.GROQ_API_KEY || '').trim() && trimmedInput.length <= 1400) {
    const rawOut = await callGroqChatForTranslation({
      systemPrompt: isTitle
        ? 'You are a professional anime localizer. Translate the anime title, season title, or episode title naturally into Kazakh (Cyrillic). Return ONLY the Kazakh translation without quotes, notes, or explanations.'
        : 'You are a professional anime localizer. Translate the anime synopsis naturally and fluently into Kazakh (Cyrillic). Preserve character names. Return ONLY the Kazakh translation without quotes, notes, or explanations.',
      userPrompt: trimmedInput,
      maxTokens: isTitle ? 120 : 520,
    });
    if (rawOut && rawOut.length >= 2) {
      return setRamCache(translationRamCache, cacheKey, rawOut);
    }
  }

  // 2. Optional self-hosted LibreTranslate via .env TRANSLATE_API_URL
  const customApiUrl = String(process.env.TRANSLATE_API_URL || '').trim();
  if (customApiUrl) {
    try {
      const res = await fetch(customApiUrl, {
        method: 'POST',
        signal: createTimeoutSignal(REQUEST_TIMEOUT_MS),
        headers: { 'Content-Type': 'application/json', Accept: 'application/json' },
        body: JSON.stringify({
          q: trimmedInput,
          source: sl,
          target: tl,
          format: 'text',
        }),
      });
      if (res.ok) {
        const json = await res.json();
        const translated = String(json?.translatedText || '').trim();
        if (translated) {
          return setRamCache(translationRamCache, cacheKey, translated);
        }
      }
    } catch (_) {}
  }

  // 2. Free Google Translate gtx endpoint over IPv4 (3s timeout)
  try {
    const url = `https://translate.googleapis.com/translate_a/single?client=gtx&sl=${encodeURIComponent(sl)}&tl=${encodeURIComponent(tl)}&dt=t&q=${encodeURIComponent(trimmedInput)}`;
    const json = await httpsGetJsonIpv4(url, REQUEST_TIMEOUT_MS);
    if (Array.isArray(json) && Array.isArray(json[0])) {
      const joined = json[0]
        .map((seg) => (Array.isArray(seg) && typeof seg[0] === 'string' ? seg[0] : ''))
        .join('')
        .trim();
      if (joined) {
        return setRamCache(translationRamCache, cacheKey, joined);
      }
    }
  } catch (_) {}

  // 3. Free MyMemory fallback over IPv4 (when Google gtx returns 429 or is rate-limited)
  try {
    const chunks = splitForMyMemory(trimmedInput, 440);
    const translatedChunks = [];
    for (const chunk of chunks.slice(0, 3)) {
      const mmUrl = `https://api.mymemory.translated.net/get?q=${encodeURIComponent(chunk)}&langpair=${encodeURIComponent(sl)}|${encodeURIComponent(tl)}`;
      const mmJson = await httpsGetJsonIpv4(mmUrl, REQUEST_TIMEOUT_MS);
      const translatedPart = String(mmJson?.responseData?.translatedText || '').trim();
      if (!translatedPart || /MYMEMORY WARNING/i.test(translatedPart)) {
        translatedChunks.length = 0;
        break;
      }
      translatedChunks.push(translatedPart);
    }
    if (translatedChunks.length > 0) {
      const joined = translatedChunks.join(' ').trim();
      if (joined) {
        return setRamCache(translationRamCache, cacheKey, joined);
      }
    }
  } catch (_) {}

  // Safe fallback: return original text without throwing
  return clean;
}

function httpsGetJsonIpv4(url, timeoutMs = REQUEST_TIMEOUT_MS) {
  return new Promise((resolve, reject) => {
    const req = https.get(
      url,
      {
        family: 4,
        timeout: timeoutMs,
        headers: {
          'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)',
          Accept: 'application/json',
        },
      },
      (res) => {
        if (res.statusCode < 200 || res.statusCode >= 300) {
          res.resume();
          return reject(new Error(`HTTP ${res.statusCode}`));
        }
        let raw = '';
        res.setEncoding('utf8');
        res.on('data', (chunk) => {
          raw += chunk;
        });
        res.on('end', () => {
          try {
            resolve(JSON.parse(raw));
          } catch (err) {
            reject(err);
          }
        });
      },
    );
    req.on('timeout', () => {
      req.destroy(new Error('timeout'));
    });
    req.on('error', reject);
  });
}

function splitForMyMemory(text, maxLen = 440) {
  if (text.length <= maxLen) return [text];
  const sentences = text.split(/(?<=[.!?])\s+/);
  const chunks = [];
  let current = '';
  for (const s of sentences) {
    if ((current ? `${current} ${s}` : s).length <= maxLen) {
      current = current ? `${current} ${s}` : s;
    } else {
      if (current) chunks.push(current);
      current = s.length > maxLen ? s.slice(0, maxLen) : s;
    }
  }
  if (current) chunks.push(current);
  return chunks;
}

/**
 * Non-blocking RAM lookup for Kazakh translation (returns override or cached translation, or '').
 */
function getCachedKkDisplay(text, { sourceLang = 'auto', isTitle = false } = {}) {
  const clean = String(text || '').trim();
  if (!clean) return '';
  if (isTitle) {
    const override = lookupKkTitleOverride(clean);
    if (override) return override;
  }
  const sl =
    sourceLang && sourceLang !== 'auto'
      ? String(sourceLang).trim().toLowerCase()
      : hasCyrillic(clean)
        ? 'ru'
        : 'en';
  const cacheKey = `${sl}:kk:${clean.slice(0, 600)}`;
  return getRamCache(translationRamCache, cacheKey) || '';
}

/**
 * Batch display translation with Groq single-call JSON batching (for `kk`),
 * 24h RAM cache, and automatic fallback to per-item adapter (Google gtx / MyMemory).
 */
async function translateDisplayBatch({ targetLang = 'kk', items = [] } = {}) {
  const tl = String(targetLang || 'kk').trim().toLowerCase();
  const safeItems = (Array.isArray(items) ? items : []).slice(0, 25);
  const results = {};
  if (safeItems.length === 0 || !['kk', 'ru'].includes(tl)) {
    return results;
  }

  const uncachedQueue = [];
  for (const item of safeItems) {
    const key = String(item?.key || '').trim();
    const text = String(item?.text || '').trim();
    const rawSl = String(item?.sourceLang || 'auto').trim().toLowerCase();
    const sl = rawSl && rawSl !== 'auto' ? rawSl : hasCyrillic(text) ? 'ru' : 'en';
    const isTitle =
      Boolean(item?.isTitle) ||
      key.endsWith(':title') ||
      key.includes(':ep:') ||
      key.includes(':season:');
    if (!key || !text) continue;

    if (tl === 'kk' && (isTitle || text.length <= 120)) {
      const override = lookupKkTitleOverride(text);
      if (override) {
        results[key] = override;
        continue;
      }
    }

    const cacheKey = `${sl}:${tl}:${text.slice(0, 600)}`;
    const cached = getRamCache(translationRamCache, cacheKey);
    if (cached !== undefined) {
      results[key] = cached;
      continue;
    }

    uncachedQueue.push({ key, text, sourceLang: sl, isTitle, cacheKey });
  }

  if (uncachedQueue.length === 0) return results;

  // 1. Fast Groq JSON batch for Kazakh (1 request for up to 15 short items)
  const groqKey = String(process.env.GROQ_API_KEY || '').trim();
  const remaining = [];
  if (tl === 'kk' && groqKey && uncachedQueue.length >= 2) {
    const batchable = [];
    for (const job of uncachedQueue) {
      if (job.text.length <= 500 && batchable.length < 15) {
        batchable.push(job);
      } else {
        remaining.push(job);
      }
    }

    if (batchable.length >= 2) {
      const payloadObj = {};
      for (const job of batchable) {
        payloadObj[job.key] = job.text;
      }
      const rawJson = await callGroqChatForTranslation({
        systemPrompt:
          'You are a professional anime localizer. Translate every value in the input JSON object naturally into Kazakh (Cyrillic). Keep the exact same JSON keys. Return ONLY valid JSON object without markdown fences or notes.',
        userPrompt: JSON.stringify(payloadObj),
        maxTokens: 1200,
      });
      let parsed = null;
      if (rawJson) {
        try {
          const match = rawJson.match(/\{[\s\S]*\}/);
          if (match) parsed = JSON.parse(match[0]);
        } catch (_) {
          parsed = null;
        }
      }
      for (const job of batchable) {
        const val = parsed && typeof parsed[job.key] === 'string' ? parsed[job.key].trim() : '';
        if (val && val.length >= 2) {
          setRamCache(translationRamCache, job.cacheKey, val);
          results[job.key] = val;
        } else {
          remaining.push(job);
        }
      }
    } else {
      remaining.push(...batchable);
    }
  } else {
    remaining.push(...uncachedQueue);
  }

  // 2. Per-item translation with concurrency <= 3 for any remaining items
  let cursor = 0;
  const workers = Array.from(
    { length: Math.min(MAX_CONCURRENCY, remaining.length) },
    async () => {
      while (cursor < remaining.length) {
        const idx = cursor++;
        const job = remaining[idx];
        const translated = await translateText(job.text, {
          sourceLang: job.sourceLang,
          targetLang: tl,
          isTitle: job.isTitle,
        });
        if (translated) {
          results[job.key] = translated;
        }
      }
    },
  );
  await Promise.all(workers);

  return results;
}

module.exports = {
  KK_TITLE_OVERRIDES,
  stripShikimoriBbCode,
  lookupKkTitleOverride,
  fetchShikimoriRussianText,
  translateText,
  getCachedKkDisplay,
  translateDisplayBatch,
};
