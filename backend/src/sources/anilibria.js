'use strict';

const {
  SOURCE_TIMEOUT_MS,
  fetchJsonWithTimeout,
  decodeHtmlEntities,
  normalizeTitle,
  stripSeasonSuffix,
  extractSeasonNumber,
  scoreTitleSimilarity,
  resolveRussianTitle,
  wrapProxyUrl,
} = require('./helpers');

const ANILIBERTY_V1_BASES = [
  'https://aniliberty.top/api/v1',
  'https://anilibria.top/api/v1',
];
const ANILIBRIA_V3_BASE = 'https://api.anilibria.tv/v3';

// RAM-only caches:
// - Positive merged episode map cache: 30 minutes
// - Negative miss cache: 5 minutes (NEVER persisted to disk as "none")
const mergedSeriesCache = new Map();
const negativeMissCache = new Map();
const POSITIVE_CACHE_TTL_MS = 30 * 60 * 1000;
const NEGATIVE_CACHE_TTL_MS = 5 * 60 * 1000;

function isReleaseBlocked(release) {
  if (!release || typeof release !== 'object') return false;
  if (release.is_blocked_by_geo === true || release.is_blocked_by_copyrights === true) {
    return true;
  }
  if (release.blocked && typeof release.blocked === 'object') {
    const b = release.blocked;
    if (
      b.blocked === true ||
      b.bakanim === true ||
      b.is_blocked_by_geo === true ||
      b.is_blocked_by_copyrights === true
    ) {
      return true;
    }
  }
  return false;
}

// Stop-words excluded from significant token matching so titles like
// "Shingeki no Kyojin" vs "Shingeki no Bahamut" NEVER false-match on "no".
const TITLE_STOP_WORDS = new Set([
  'no', 'wa', 'ga', 'ni', 'wo', 'to', 'de', 'ka', 'mo', 'yo', 'ne', 'na', 'ya',
  'the', 'of', 'in', 'on', 'at', 'by', 'for', 'and', 'or', 'a', 'an', 'is', 'are',
  'with', 'from', 'as', 'into', 's', 'tv', 'тв',
  'в', 'во', 'на', 'и', 'с', 'со', 'к', 'ко', 'о', 'об', 'от', 'до', 'по', 'из',
  'за', 'у', 'не', 'ни', 'но', 'а', 'да',
]);

// Spin-off / recap markers that MUST be rejected unless the target title itself asks for them.
const SPINOFF_PATTERNS = [
  /\bjunior\s+high\b/i,
  /\bchuugakkou\b/i,
  /\bchibi\b/i,
  /\bshougekijou\b/i,
  /\bshort\s+stor(?:y|ies)\b/i,
  /\bmini\s*anime\b/i,
  /\bpetit\b/i,
  /\bspin[\s-]?off\b/i,
  /\brecap\b/i,
  /\bdigest\b/i,
  /\bsummary\b/i,
  /\bcompilation\b/i,
  /средняя\s+школа/iu,
  /короткие\s+истории/iu,
  /мини[\s-]?аниме/iu,
  /рекап/iu,
  /дайджест/iu,
  /пересказ/iu,
  /спин[\s-]?офф/iu,
  /\bчиби\b|\bтиби\b/iu,
];

function isSpinOffOrRecap(candidateTitles = [], targetTitles = []) {
  const candJoined = (Array.isArray(candidateTitles) ? candidateTitles : [candidateTitles])
    .map((t) => decodeHtmlEntities(t))
    .join(' ');
  const targetJoined = (Array.isArray(targetTitles) ? targetTitles : [targetTitles])
    .map((t) => decodeHtmlEntities(t))
    .join(' ');

  for (const rx of SPINOFF_PATTERNS) {
    if (rx.test(candJoined) && !rx.test(targetJoined)) {
      return true;
    }
  }
  return false;
}

/**
 * Strict format & spin-off compatibility filter:
 * - Excludes MOVIE / Фильм / OVA / OAD / Special / Recap / Spin-offs when AniList format is TV / TV_SHORT.
 * - Excludes TV releases when AniList format is MOVIE.
 */
function isFormatCompatible(
  targetFormat,
  releaseTypeValue,
  candidateTitles = [],
  targetTitles = [],
) {
  const tf = String(targetFormat || '').trim().toUpperCase();
  const rt = String(releaseTypeValue || '').trim().toUpperCase();
  const joinedTitles = (Array.isArray(candidateTitles) ? candidateTitles : [candidateTitles])
    .map((t) => decodeHtmlEntities(t))
    .join(' ');

  if (isSpinOffOrRecap(candidateTitles, targetTitles)) {
    return false;
  }

  if (!tf) return true;

  const titleLooksMovie =
    /\b(?:movie|film)\b|\(\s*фильм\s*\)|\bфильм\b/iu.test(joinedTitles);
  const titleLooksSpecialOrOva =
    /\b(?:ova|oad|special|recap)\b|\(\s*спэшл\s*\)|\bспэшл\b|\bова\b|\bрекап\b/iu.test(
      joinedTitles,
    );

  const targetIsMovie = tf === 'MOVIE';
  const releaseIsMovie =
    rt.includes('MOVIE') || rt.includes('ФИЛЬМ') || (!rt && titleLooksMovie);

  if (targetIsMovie) {
    return releaseIsMovie || titleLooksMovie;
  }

  // Target is TV / TV_SHORT / ONA
  if (releaseIsMovie || titleLooksMovie) return false;

  const releaseIsOvaOrSpecial =
    rt.includes('OVA') ||
    rt.includes('SPECIAL') ||
    rt.includes('OAD') ||
    rt.includes('RECAP') ||
    titleLooksSpecialOrOva;

  if ((tf === 'TV' || tf === 'TV_SHORT' || tf === 'ONA') && releaseIsOvaOrSpecial) {
    return false;
  }

  return true;
}

function collectV1CandidateTitles(item) {
  const titles = [];
  if (item?.name) {
    if (item.name.main) titles.push(decodeHtmlEntities(item.name.main));
    if (item.name.english) titles.push(decodeHtmlEntities(item.name.english));
    if (item.name.alternative) titles.push(decodeHtmlEntities(item.name.alternative));
  }
  if (item?.alias) {
    titles.push(String(item.alias).replace(/-/g, ' '));
  }
  return titles.filter(Boolean);
}

function collectV3CandidateTitles(item) {
  const titles = [];
  if (item?.names) {
    if (item.names.ru) titles.push(decodeHtmlEntities(item.names.ru));
    if (item.names.en) titles.push(decodeHtmlEntities(item.names.en));
    if (item.names.alternative) titles.push(decodeHtmlEntities(item.names.alternative));
  }
  if (item?.code) {
    titles.push(String(item.code).replace(/-/g, ' '));
  }
  return titles.filter(Boolean);
}

function extractRangeStartFromTitles(titles) {
  const joined = (Array.isArray(titles) ? titles : [titles]).join(' ').toLowerCase();
  const bracketRange = joined.match(/[\[(]\s*(\d+)\s*[-–—]\s*\d+\s*[\])]/);
  if (bracketRange) return Number(bracketRange[1]);
  const epRange = joined.match(/(?:эп\.?|серии|episodes?)\s*(\d+)\s*[-–—]\s*\d+/iu);
  if (epRange) return Number(epRange[1]);
  return 0;
}

function extractPartOrArcNumber(titles) {
  const rangeStart = extractRangeStartFromTitles(titles);
  if (rangeStart > 0) return rangeStart;
  const joined = (Array.isArray(titles) ? titles : [titles]).join(' ').toLowerCase();
  const partMatch =
    joined.match(/\b(?:part|cour|часть|арка)\s*(\d+)\b/iu) ||
    joined.match(/\b(\d+)\s*(?:часть|арка)\b/iu);
  if (partMatch) return Number(partMatch[1]);
  return 0;
}

function hasExplicitPartOrRangeMarker(titles) {
  const joined = (Array.isArray(titles) ? titles : [titles]).join(' ');
  return /[\[(]\s*\d+\s*[-–—]\s*\d+\s*[\])]|\b(?:part\s*\d+|cour\s*\d+|часть\s*\d+|арка\s*\d+)\b/iu.test(
    joined,
  );
}

function hasFinalSeasonMarker(titles) {
  const joined = (Array.isArray(titles) ? titles : [titles])
    .map((t) => decodeHtmlEntities(t))
    .join(' ');
  return /\b(?:the\s+final\s+season|final\s+season|the\s+final|финальный\s+сезон|финал)\b/iu.test(
    joined,
  );
}

function extractSignificantTokens(raw) {
  const cleaned = normalizeTitle(
    String(raw || '')
      .replace(/\[[^\]]*\]/g, ' ')
      .replace(/\(\s*(?:tv|тв|\d{4})\s*\)/giu, ' '),
  );
  if (!cleaned) return [];
  return cleaned
    .split(' ')
    .filter((w) => w.length >= 2 && !TITLE_STOP_WORDS.has(w));
}

function computeStrictTokenMatch(aRaw, bRaw) {
  const na = normalizeTitle(aRaw);
  const nb = normalizeTitle(bRaw);
  if (!na || !nb) return 0;
  if (na === nb) return 1.0;

  const aTokens = extractSignificantTokens(aRaw);
  const bTokens = extractSignificantTokens(bRaw);
  if (aTokens.length === 0 || bTokens.length === 0) return 0;

  const aSet = new Set(aTokens);
  const bSet = new Set(bTokens);
  let overlap = 0;
  for (const w of aSet) {
    if (bSet.has(w)) overlap += 1;
  }
  if (overlap === 0) return 0;

  // Guard against 1-word partial collisions on 2-word titles
  // (e.g. "Shingeki no Kyojin" vs "Shingeki no Bahamut", "Black Clover" vs "Black Bullet")
  const minSize = Math.min(aSet.size, bSet.size);
  if (minSize === 1 && aSet.size !== bSet.size) {
    return 0;
  }
  if (minSize === 2 && overlap < 2) {
    return 0;
  }

  const precision = overlap / bSet.size;
  const recall = overlap / aSet.size;
  if (precision < 0.72 || recall < 0.72) return 0;

  return (2 * precision * recall) / (precision + recall);
}

function bestStrictTitleSimilarity(candidateTitles, targetTitles) {
  let best = 0;
  for (const t of targetTitles) {
    if (!t) continue;
    for (const c of candidateTitles) {
      if (!c) continue;
      const s = computeStrictTokenMatch(t, c);
      if (s > best) best = s;
      if (best === 1.0) return 1.0;
    }
  }
  return best;
}

/**
 * Strictly scores a candidate AniLibria release.
 * - Rejects partial/weak title matches (never matches "Shingeki no Bahamut" for "Shingeki no Kyojin").
 * - Enforces strict season & Final Season matching.
 * - Enforces +/- 1 year tolerance (relaxed only for multi-part long-running arcs).
 * - Does NOT reject valid releases for episode-count differences (e.g. 51-ep arcs for 170-ep show).
 */
function scoreAniLibriaCandidate({
  candidateTitles,
  targetTitles,
  baseTargetTitles,
  candidateYear,
  targetYear,
  targetSeason,
  targetEpisodes = null,
}) {
  const fullStrictSim = bestStrictTitleSimilarity(candidateTitles, targetTitles);
  const strippedCandTitles = candidateTitles
    .map((t) => stripSeasonSuffix(t))
    .filter((t) => t.length >= 2);
  const baseStrictSim = bestStrictTitleSimilarity(
    [...candidateTitles, ...strippedCandTitles],
    baseTargetTitles,
  );

  // Must pass strict token similarity (>= 0.78 on full title or >= 0.85 on stripped base)
  const sim = Math.max(fullStrictSim, baseStrictSim >= 0.85 ? baseStrictSim * 0.96 : 0);
  if (sim < 0.78) return 0;

  // Strict Final Season guard
  const targetIsFinal = hasFinalSeasonMarker(targetTitles);
  const candIsFinal = hasFinalSeasonMarker(candidateTitles);
  if (targetIsFinal !== candIsFinal) {
    return 0;
  }

  // Strict Season number guard
  const candSeason = Math.max(
    ...candidateTitles.map((t) => extractSeasonNumber(t)),
    1,
  );
  if (candSeason !== targetSeason) {
    // Only allow if both are Final Season and year matches closely
    if (!(targetIsFinal && candIsFinal)) {
      return 0;
    }
  }

  // Strict Part number guard (when target explicitly specifies a Part, e.g. Part 2)
  const targetPart = extractPartOrArcNumber(targetTitles);
  const candPart = extractPartOrArcNumber(candidateTitles);
  if (targetPart > 0 && candPart > 0 && targetPart !== candPart && !hasExplicitPartOrRangeMarker(candidateTitles)) {
    return 0;
  }

  // Strict Year guard (+/- 1 year for normal seasons/movies; multi-part arcs allowed forward range)
  const isLongMultiPart =
    hasExplicitPartOrRangeMarker(candidateTitles) ||
    Boolean(targetEpisodes && targetEpisodes >= 40);
  if (targetYear && candidateYear > 1900) {
    const diff = Math.abs(targetYear - candidateYear);
    if (isLongMultiPart) {
      if (candidateYear < targetYear - 1 || candidateYear > targetYear + 6) {
        return 0;
      }
    } else if (diff > 1) {
      return 0;
    }
  }

  let score = sim;

  if (fullStrictSim >= 0.95) {
    score += 0.25;
  } else if (fullStrictSim >= 0.85) {
    score += 0.12;
  }

  if (targetYear && candidateYear > 1900) {
    const diff = Math.abs(targetYear - candidateYear);
    if (diff === 0) score += 0.20;
    else if (diff === 1) score += 0.10;
  }

  if (candSeason === targetSeason) {
    score += 0.10;
  }

  return score;
}

/**
 * Queries AniLiberty v1 primary endpoint (`/app/search/releases?query=...`) and
 * catalog fallback (`/anime/catalog/releases?f[search]=...`) for a single search query.
 */
async function queryAniLibertyV1Once(base, query) {
  const results = [];
  const seen = new Set();
  const pushList = (data) => {
    const list = Array.isArray(data)
      ? data
      : Array.isArray(data?.data)
        ? data.data
        : [];
    for (const item of list) {
      if (!item || !item.id || seen.has(item.id) || isReleaseBlocked(item)) continue;
      seen.add(item.id);
      results.push(item);
    }
  };

  // Primary: /api/v1/app/search/releases?query=...
  const appData = await fetchJsonWithTimeout(
    `${base}/app/search/releases?query=${encodeURIComponent(query)}`,
    {},
    SOURCE_TIMEOUT_MS,
  );
  pushList(appData);

  // Secondary catalog search when /app/search returns 0 (handles punctuation like Re:Zero)
  if (results.length === 0) {
    const catData = await fetchJsonWithTimeout(
      `${base}/anime/catalog/releases?f[search]=${encodeURIComponent(query)}&limit=25`,
      {},
      SOURCE_TIMEOUT_MS,
    );
    pushList(catData);
  }

  return results;
}

/**
 * Builds the strict 4-stage sequential search queries:
 *  1) englishTitle (e.g. "Black Clover")
 *  2) romajiTitle (e.g. "Kimetsu no Yaiba")
 *  3) Base title stripped of ":" subtitles and Season / Part / 2nd suffixes
 *  4) Russian title from Shikimori API (via mal_id) + ё->е variant
 */
async function buildFourStageQueries({
  anilistId = null,
  english = '',
  romaji = '',
  russian = '',
  title = '',
  synonyms = [],
  malId = null,
}) {
  const stages = [];
  const seen = new Set();
  const addStage = (label, raw) => {
    const clean = decodeHtmlEntities(raw).replace(/\s+/g, ' ').trim();
    if (!clean || clean.length < 2) return;
    const key = clean.toLowerCase();
    if (!seen.has(key)) {
      seen.add(key);
      stages.push({ stage: label, query: clean });
    }
  };

  // Stage 1: englishTitle
  addStage('english', english);

  // Stage 2: romajiTitle
  addStage('romaji', romaji);
  if (!english && !romaji) {
    addStage('title', title);
  }

  // Stage 3: Stripped base title (no ":" suffix, no Season / Part / TV / 2nd)
  addStage('base_en', stripSeasonSuffix(english));
  addStage('base_rom', stripSeasonSuffix(romaji));
  addStage('base_title', stripSeasonSuffix(title));

  // Stage 4: Russian title via Shikimori API (Fribb/ARM mal_id) or provided russian/synonyms
  const resolvedRu = await resolveRussianTitle({ anilistId, malId, russian, synonyms });
  const effRu = resolvedRu || russian;
  addStage('russian', effRu);
  addStage('russian_base', stripSeasonSuffix(effRu));
  if (effRu && /[ёЁ]/.test(effRu)) {
    const ruNoYo = effRu.replace(/ё/g, 'е').replace(/Ё/g, 'Е');
    addStage('russian_e', ruNoYo);
    addStage('russian_e_base', stripSeasonSuffix(ruNoYo));
  }

  return {
    stages,
    resolvedRussian: effRu,
  };
}

/**
 * Fetches full release details (including episodes array) from AniLiberty v1.
 */
async function fetchV1ReleaseDetails(ref, preferredBase = null) {
  const cleanRef = String(ref || '').trim();
  if (!cleanRef) return null;

  const bases = preferredBase
    ? [preferredBase, ...ANILIBERTY_V1_BASES.filter((b) => b !== preferredBase)]
    : ANILIBERTY_V1_BASES;

  for (const base of bases) {
    const release = await fetchJsonWithTimeout(
      `${base}/anime/releases/${encodeURIComponent(cleanRef)}`,
      {},
      SOURCE_TIMEOUT_MS,
    );
    if (release && !isReleaseBlocked(release) && Array.isArray(release.episodes)) {
      return { release, base };
    }
  }
  return null;
}

/**
 * Discovers sibling arcs/parts for a matched TV release (e.g. [1-51], [52-102], Part 1 + Part 2)
 * using search candidates + AniLiberty's `/anime/franchises/release/{id}` endpoint.
 */
async function collectArcReleases({
  primaryRelease,
  primaryBase,
  allCandidates,
  baseTargetTitles,
  targetYear,
  targetFormat,
  targetEpisodes,
  requestedEpisode,
}) {
  const tf = String(targetFormat || 'TV').trim().toUpperCase();
  if (tf === 'MOVIE') {
    return [primaryRelease];
  }

  const primaryEpCount = Array.isArray(primaryRelease.episodes)
    ? primaryRelease.episodes.length
    : 0;
  const primaryMaxOrd = (primaryRelease.episodes || []).reduce((max, ep) => {
    const ord = Number(ep?.ordinal ?? ep?.sort_order ?? 0);
    return Number.isFinite(ord) && ord > max ? ord : max;
  }, 0);

  const primaryTitles = collectV1CandidateTitles(primaryRelease);
  const primarySeason = Math.max(
    ...primaryTitles.map((t) => extractSeasonNumber(t)),
    1,
  );

  // Only look for sibling arcs/parts when:
  // 1) Requested episode exceeds primary release's episodes, OR
  // 2) AniList totalEpisodes is larger than primary release's episode count (e.g. 170 vs 51), OR
  // 3) Primary release ITSELF explicitly indicates split parts/arcs ([1-51], Part 1)
  const needsArcMerge =
    requestedEpisode > primaryMaxOrd ||
    (targetEpisodes && targetEpisodes > primaryEpCount + 4) ||
    hasExplicitPartOrRangeMarker(primaryTitles);

  if (!needsArcMerge) {
    return [primaryRelease];
  }

  const siblingMetaMap = new Map();
  siblingMetaMap.set(Number(primaryRelease.id), {
    id: Number(primaryRelease.id),
    year: Number(primaryRelease.year || 0),
    titles: primaryTitles,
    partNum: extractPartOrArcNumber(primaryTitles),
    release: primaryRelease,
  });

  // Helper to evaluate whether a candidate release is a consecutive arc/part of the SAME series
  const maybeAddSibling = (item) => {
    if (!item || !item.id || isReleaseBlocked(item)) return;
    const idNum = Number(item.id);
    if (siblingMetaMap.has(idNum)) return;

    const typeVal = item?.type?.value || item?.type?.description || item?.type || '';
    const itemTitles = collectV1CandidateTitles(item);
    if (!isFormatCompatible(tf, typeVal, itemTitles, baseTargetTitles)) return;

    // Must strictly match the exact same base series name (never attach unrelated series or spin-offs)
    const strippedItemTitles = itemTitles
      .map((t) => stripSeasonSuffix(t))
      .filter((t) => t.length >= 2);
    const baseSim = bestStrictTitleSimilarity(
      [...itemTitles, ...strippedItemTitles],
      baseTargetTitles,
    );
    if (baseSim < 0.85) return;

    const itemYear = Number(item.year || 0);
    const itemSeason = Math.max(
      ...itemTitles.map((t) => extractSeasonNumber(t)),
      1,
    );

    // Never attach a different season unless it's an explicitly numbered range/part of a long series
    const isLongSeries = Boolean(targetEpisodes && targetEpisodes >= 40);
    const hasPartMarker = hasExplicitPartOrRangeMarker(itemTitles);
    if (!isLongSeries && !hasPartMarker) {
      return;
    }
    if (itemSeason !== primarySeason && !(isLongSeries && hasPartMarker)) {
      return;
    }
    if (hasFinalSeasonMarker(itemTitles) !== hasFinalSeasonMarker(primaryTitles)) {
      return;
    }
    if (targetYear && itemYear > 1900 && (itemYear < targetYear - 1 || itemYear > targetYear + 6)) {
      return;
    }

    siblingMetaMap.set(idNum, {
      id: idNum,
      year: itemYear,
      titles: itemTitles,
      partNum: extractPartOrArcNumber(itemTitles),
      release: null,
    });
  };

  // 1. Check existing search candidates
  for (const cand of allCandidates) {
    maybeAddSibling(cand.item);
  }

  // 2. Also query AniLiberty's fast single-release franchise endpoint to find sibling arcs
  const franchiseData = await fetchJsonWithTimeout(
    `${primaryBase}/anime/franchises/release/${encodeURIComponent(String(primaryRelease.id))}`,
    {},
    SOURCE_TIMEOUT_MS,
  );
  const franchises = Array.isArray(franchiseData) ? franchiseData : [];
  for (const fr of franchises) {
    const rels = Array.isArray(fr?.franchise_releases) ? fr.franchise_releases : [];
    for (const entry of rels) {
      if (entry?.release) {
        maybeAddSibling(entry.release);
      }
    }
  }

  // Fetch full episode details for sibling arcs in parallel (cap at 12 arcs for long-running shows)
  const siblingList = Array.from(siblingMetaMap.values())
    .sort((a, b) => {
      const aRange = extractRangeStartFromTitles(a.titles);
      const bRange = extractRangeStartFromTitles(b.titles);
      if (aRange !== bRange && (aRange > 0 || bRange > 0)) {
        if (aRange > 0 && bRange > 0) return aRange - bRange;
        return aRange > 0 ? -1 : 1;
      }
      if (a.partNum !== b.partNum && (a.partNum > 0 || b.partNum > 0)) {
        return a.partNum - b.partNum;
      }
      if (a.year !== b.year && a.year > 0 && b.year > 0) {
        return a.year - b.year;
      }
      return a.id - b.id;
    })
    .slice(0, 12);

  const fetchedReleases = await Promise.all(
    siblingList.map(async (sib) => {
      if (sib.release) return sib.release;
      const det = await fetchV1ReleaseDetails(sib.id, primaryBase);
      return det?.release || null;
    }),
  );

  return fetchedReleases.filter(
    (r) => r && Array.isArray(r.episodes) && r.episodes.length > 0,
  );
}

/**
 * Merges episode arrays from 1 or more AniLiberty arc releases into a single unified
 * sequential `1..N` map of episodeNumber -> { qualities, opStart, opEnd, releaseId }.
 * Arc ordering priority:
 *  1) Explicit episode range in title ([1-51], [52-102], [103-154], [155-170]) ascending
 *  2) Continuous first episode ordinal ascending
 *  3) Release year ascending, then release id ascending
 */
function mergeArcEpisodes(releases) {
  const orderedReleases = [...releases].sort((a, b) => {
    const aRange = extractRangeStartFromTitles(collectV1CandidateTitles(a));
    const bRange = extractRangeStartFromTitles(collectV1CandidateTitles(b));
    if (aRange !== bRange && aRange > 0 && bRange > 0) {
      return aRange - bRange;
    }

    const aFirstOrd = (a.episodes || []).reduce((min, ep) => {
      const o = Number(ep?.ordinal ?? ep?.sort_order ?? 99999);
      return Number.isFinite(o) && o > 0 && o < min ? o : min;
    }, 99999);
    const bFirstOrd = (b.episodes || []).reduce((min, ep) => {
      const o = Number(ep?.ordinal ?? ep?.sort_order ?? 99999);
      return Number.isFinite(o) && o > 0 && o < min ? o : min;
    }, 99999);

    // If ordinals are already continuous across arcs (e.g. 1..51, 52..102), sort by first ordinal
    if (aFirstOrd !== bFirstOrd) {
      return aFirstOrd - bFirstOrd;
    }
    const ay = Number(a.year || 0);
    const by = Number(b.year || 0);
    if (ay !== by) return ay - by;
    return Number(a.id || 0) - Number(b.id || 0);
  });

  const episodeMap = new Map();
  const usedReleaseIds = [];
  const seenRelIds = new Set();
  let highestAssigned = 0;

  for (const rel of orderedReleases) {
    const eps = [...(rel.episodes || [])]
      .filter((e) => e && (e.hls_1080 || e.hls_720 || e.hls_480))
      .sort((a, b) => {
        const oa = Number(a?.ordinal ?? a?.sort_order ?? 0);
        const ob = Number(b?.ordinal ?? b?.sort_order ?? 0);
        return oa - ob;
      });
    if (eps.length === 0) continue;

    const relIdNum = Number(rel.id || 0);
    if (relIdNum > 0 && !seenRelIds.has(relIdNum)) {
      seenRelIds.add(relIdNum);
      usedReleaseIds.push(relIdNum);
    }

    const rangeStart = extractRangeStartFromTitles(collectV1CandidateTitles(rel));
    const firstOrd = Number(eps[0]?.ordinal ?? eps[0]?.sort_order ?? 1);
    const needsSequentialOffset =
      highestAssigned > 0 &&
      Number.isFinite(firstOrd) &&
      firstOrd <= highestAssigned &&
      firstOrd <= 2;

    let offset = 0;
    if (needsSequentialOffset) {
      offset = rangeStart > 1 ? rangeStart - 1 : highestAssigned;
    }

    for (let idx = 0; idx < eps.length; idx += 1) {
      const ep = eps[idx];
      const rawOrd = Number(ep?.ordinal ?? ep?.sort_order ?? idx + 1);
      const effectiveNum =
        Number.isFinite(rawOrd) && rawOrd > 0
          ? Math.round(rawOrd + offset)
          : highestAssigned + 1;

      const rawQualities = [
        { label: '1080p', raw: String(ep.hls_1080 || '').trim() },
        { label: '720p', raw: String(ep.hls_720 || '').trim() },
        { label: '480p', raw: String(ep.hls_480 || '').trim() },
      ].filter((q) => q.raw.length > 0);

      if (rawQualities.length === 0) continue;

      if (!episodeMap.has(effectiveNum)) {
        episodeMap.set(effectiveNum, {
          rawQualities,
          releaseId: relIdNum || null,
          opStart: typeof ep?.opening?.start === 'number' ? ep.opening.start : null,
          opEnd: typeof ep?.opening?.stop === 'number' ? ep.opening.stop : null,
        });
      }
      if (effectiveNum > highestAssigned) {
        highestAssigned = effectiveNum;
      }
    }
  }

  episodeMap.releaseIds = usedReleaseIds;
  episodeMap.primaryAlias = orderedReleases[0]?.alias
    ? String(orderedReleases[0].alias)
    : null;
  return episodeMap;
}

function buildTrackFromMergedMap(episodeMap, episodeNumber, proxyBaseUrl) {
  const entry = episodeMap.get(episodeNumber);
  if (!entry || !Array.isArray(entry.rawQualities) || entry.rawQualities.length === 0) {
    return null;
  }

  const qualities = entry.rawQualities.map((q) => ({
    label: q.label,
    url: wrapProxyUrl(proxyBaseUrl, q.raw),
  }));
  if (qualities.length === 0) return null;

  const availableEpisodes = Array.from(episodeMap.keys()).sort((a, b) => a - b);

  return {
    id: 'anilibria',
    label: 'AniLibria',
    lang: 'ru',
    type: 'hls',
    url: qualities[0].url,
    qualities,
    subtitles: [],
    opStart: entry.opStart,
    opEnd: entry.opEnd,
    availableEpisodes,
    releaseIds: Array.isArray(episodeMap.releaseIds) ? episodeMap.releaseIds : [],
    alias: episodeMap.primaryAlias || null,
  };
}

/**
 * Legacy AniLibria v3 fallback (gracefully skips if v3 returns HTTP 410 Deprecated).
 */
async function searchAndFetchAniLibriaV3({
  stages,
  baseTargetTitles,
  episode,
  targetYear,
  targetFormat,
  targetSeason,
  proxyBaseUrl,
}) {
  const allQueries = stages.map((s) => s.query);
  const candidates = [];
  const seenIds = new Set();

  for (const q of allQueries.slice(0, 4)) {
    const url = `${ANILIBRIA_V3_BASE}/title/search?search=${encodeURIComponent(q)}&limit=10`;
    const json = await fetchJsonWithTimeout(url, {}, SOURCE_TIMEOUT_MS);
    if (!json || json?.error?.code === 410) return null;
    const list = Array.isArray(json?.list) ? json.list : [];
    for (const item of list) {
      if (!item || !item.id || seenIds.has(item.id) || isReleaseBlocked(item)) continue;
      seenIds.add(item.id);
      candidates.push(item);
    }
    if (candidates.length >= 10) break;
  }

  if (candidates.length === 0) return null;

  let best = null;
  let bestScore = 0;
  for (const item of candidates) {
    const typeVal = item?.type?.string || item?.type?.code || '';
    const candTitles = collectV3CandidateTitles(item);
    if (!isFormatCompatible(targetFormat, typeVal, candTitles, allQueries)) continue;

    const candYear = Number(item?.season?.year || 0);
    const score = scoreAniLibriaCandidate({
      candidateTitles: candTitles,
      targetTitles: allQueries,
      baseTargetTitles,
      candidateYear: candYear,
      targetYear,
      targetSeason,
    });

    if (score > bestScore && score >= 0.85) {
      bestScore = score;
      best = item;
    }
  }

  if (!best) return null;

  const host = String(best?.player?.host || 'cache.libria.fun')
    .replace(/^https?:\/\//i, '')
    .replace(/\/+$/, '');
  const listObj = best?.player?.list;
  if (!listObj || typeof listObj !== 'object') return null;

  const matched = listObj[String(episode)] || null;
  if (!matched || !matched.hls) return null;

  const toAbs = (p) => {
    const s = String(p || '').trim();
    if (!s) return '';
    if (/^https?:\/\//i.test(s)) return s;
    return `https://${host}${s.startsWith('/') ? s : `/${s}`}`;
  };

  const rawQualities = [
    { label: '1080p', raw: toAbs(matched.hls.fhd) },
    { label: '720p', raw: toAbs(matched.hls.hd) },
    { label: '480p', raw: toAbs(matched.hls.sd) },
  ].filter((q) => q.raw.length > 0);

  if (rawQualities.length === 0) return null;

  const qualities = rawQualities.map((q) => ({
    label: q.label,
    url: wrapProxyUrl(proxyBaseUrl, q.raw),
  }));

  const availableEpisodes = Object.keys(listObj)
    .map((k) => Number(k))
    .filter((n) => Number.isFinite(n) && n > 0)
    .sort((a, b) => a - b);

  const skips = matched.skips || {};
  const opArr = Array.isArray(skips.opening) ? skips.opening : [];
  return {
    id: 'anilibria',
    label: 'AniLibria',
    lang: 'ru',
    type: 'hls',
    url: qualities[0].url,
    qualities,
    subtitles: [],
    opStart: typeof opArr[0] === 'number' ? opArr[0] : null,
    opEnd: typeof opArr[1] === 'number' ? opArr[1] : null,
    availableEpisodes,
  };
}

/**
 * Resolves AniLibria HLS stream for a specific episode with:
 * - 4-stage sequential Multi-Fallback Search (english -> romaji -> base -> Shikimori russian)
 * - Strict TV vs MOVIE/Special format filter
 * - Zero rejection for episode-count differences
 * - Automatic multi-arc / multi-part merging into unified 1..N episodes
 * - Max 10-minute RAM-only miss cache (never persisted as "none")
 */
async function resolveAniLibriaStream({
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
  totalEpisodes = null,
  mappedReleaseId = null,
  mappedReleaseIds = null,
  mappedAlias = null,
  proxyBaseUrl = '',
}) {
  const epNum = Math.max(1, Number(episode) || 1);
  const targetYear = Number(year || 0) > 1900 ? Number(year) : null;
  const targetEpisodes = Number(totalEpisodes || 0) > 0 ? Number(totalEpisodes) : null;
  const targetSeason = extractSeasonNumber(english || romaji || russian || title);
  const cacheKey = anilistId ? `al:${anilistId}` : null;

  // 0. Check RAM-only caches
  if (cacheKey) {
    const cachedMerged = mergedSeriesCache.get(cacheKey);
    if (cachedMerged && Date.now() < cachedMerged.expiresAt) {
      return buildTrackFromMergedMap(cachedMerged.episodeMap, epNum, proxyBaseUrl);
    }
    const negExp = negativeMissCache.get(cacheKey);
    if (negExp && Date.now() < negExp) {
      return null;
    }
  }

  // 1. Fast-path: known mapped releaseIds array (multi-arc) or single releaseId / alias
  const directRefs = [];
  if (Array.isArray(mappedReleaseIds) && mappedReleaseIds.length > 0) {
    for (const rid of mappedReleaseIds) {
      const clean = String(rid || '').trim();
      if (clean && !directRefs.includes(clean)) directRefs.push(clean);
    }
  } else if (mappedReleaseId || mappedAlias) {
    directRefs.push(String(mappedReleaseId || mappedAlias).trim());
  }

  if (directRefs.length > 0) {
    const fetchedDirect = await Promise.all(
      directRefs.slice(0, 12).map((ref) => fetchV1ReleaseDetails(ref)),
    );
    const rawTargetTitles = [english, romaji, russian, title]
      .map((t) => decodeHtmlEntities(t).trim())
      .filter((t) => t.length >= 2);
    const rawBaseTargets = Array.from(
      new Set([
        ...rawTargetTitles,
        ...rawTargetTitles.map((t) => stripSeasonSuffix(t)).filter((t) => t.length >= 2),
      ]),
    );
    const validReleases = fetchedDirect
      .map((d) => d?.release)
      .filter((r) => {
        if (!r || !Array.isArray(r.episodes) || r.episodes.length === 0) return false;
        if (rawTargetTitles.length === 0) return true;
        const typeVal = r?.type?.value || r?.type?.description || r?.type || '';
        const candTitles = collectV1CandidateTitles(r);
        if (!isFormatCompatible(format, typeVal, candTitles, rawTargetTitles)) return false;
        const s = scoreAniLibriaCandidate({
          candidateTitles: candTitles,
          targetTitles: rawTargetTitles,
          baseTargetTitles: rawBaseTargets,
          candidateYear: Number(r.year || 0),
          targetYear,
          targetSeason,
          targetEpisodes,
        });
        return s >= 0.80;
      });
    if (validReleases.length > 0) {
      const mergedMap = mergeArcEpisodes(validReleases);
      const directHit = buildTrackFromMergedMap(mergedMap, epNum, proxyBaseUrl);
      if (directHit) {
        if (cacheKey) {
          mergedSeriesCache.set(cacheKey, {
            episodeMap: mergedMap,
            expiresAt: Date.now() + POSITIVE_CACHE_TTL_MS,
          });
        }
        return directHit;
      }
    }
  }

  // 2. Build 4-stage sequential queries (english -> romaji -> stripped base -> Shikimori russian)
  const { stages, resolvedRussian } = await buildFourStageQueries({
    anilistId,
    english,
    romaji,
    russian,
    title,
    synonyms,
    malId,
  });
  if (stages.length === 0) return null;

  const allTargetTitles = stages.map((s) => s.query);
  const baseTargetTitles = Array.from(
    new Set(
      [
        stripSeasonSuffix(english),
        stripSeasonSuffix(romaji),
        stripSeasonSuffix(resolvedRussian || russian),
        stripSeasonSuffix(title),
        english,
        romaji,
        resolvedRussian,
      ]
        .map((t) => decodeHtmlEntities(t).trim())
        .filter((t) => t.length >= 2),
    ),
  );

  // 3. Search AniLiberty v1 sequentially across stages, collecting candidates until a strong match is found
  const allCandidates = [];
  const seenIds = new Set();
  let bestCandidate = null;
  let bestScore = 0;

  for (const base of ANILIBERTY_V1_BASES) {
    let baseReachable = false;

    for (const { query } of stages) {
      const items = await queryAniLibertyV1Once(base, query);
      if (items.length > 0) baseReachable = true;

      for (const item of items) {
        if (seenIds.has(item.id)) continue;
        seenIds.add(item.id);
        allCandidates.push({ item, base });

        const typeVal = item?.type?.value || item?.type?.description || item?.type || '';
        const candTitles = collectV1CandidateTitles(item);
        if (!isFormatCompatible(format, typeVal, candTitles, allTargetTitles)) continue;

        const candYear = Number(item?.year || 0);
        const score = scoreAniLibriaCandidate({
          candidateTitles: candTitles,
          targetTitles: allTargetTitles,
          baseTargetTitles,
          candidateYear: candYear,
          targetYear,
          targetSeason,
          targetEpisodes,
        });

        if (score > bestScore && score >= 0.85) {
          bestScore = score;
          bestCandidate = { item, base };
        }
      }

      // Stop early once we have a high-confidence match (unless it's a long multi-arc show where extra candidates help)
      if (bestScore >= 1.15 && (!targetEpisodes || targetEpisodes <= 30)) {
        break;
      }
    }

    if (baseReachable || bestCandidate) break;
  }

  // 4. Fetch primary release & merge any multi-arc / multi-part releases into 1..N
  if (bestCandidate) {
    const primaryDet = await fetchV1ReleaseDetails(
      bestCandidate.item.id,
      bestCandidate.base,
    );
    if (primaryDet?.release) {
      const arcReleases = await collectArcReleases({
        primaryRelease: primaryDet.release,
        primaryBase: primaryDet.base,
        allCandidates,
        baseTargetTitles,
        targetYear,
        targetFormat: format,
        targetEpisodes,
        requestedEpisode: epNum,
      });

      const mergedMap = mergeArcEpisodes(arcReleases);
      if (mergedMap.size > 0) {
        if (cacheKey) {
          mergedSeriesCache.set(cacheKey, {
            episodeMap: mergedMap,
            expiresAt: Date.now() + POSITIVE_CACHE_TTL_MS,
          });
        }
        return buildTrackFromMergedMap(mergedMap, epNum, proxyBaseUrl);
      }
    }
  }

  // 5. Fallback: AniLibria v3 (automatically skips on HTTP 410 Deprecated)
  const v3Hit = await searchAndFetchAniLibriaV3({
    stages,
    baseTargetTitles,
    episode: epNum,
    targetYear,
    targetFormat: format,
    targetSeason,
    proxyBaseUrl,
  });

  if (v3Hit) return v3Hit;

  // Cache miss in RAM for max 10 minutes only (NEVER persisted to disk!)
  if (cacheKey) {
    negativeMissCache.set(cacheKey, Date.now() + NEGATIVE_CACHE_TTL_MS);
  }
  return null;
}

function clearAniLibriaCaches() {
  mergedSeriesCache.clear();
  negativeMissCache.clear();
}

module.exports = {
  resolveAniLibriaStream,
  mergeArcEpisodes,
  clearAniLibriaCaches,
  isFormatCompatible,
  isSpinOffOrRecap,
  scoreAniLibriaCandidate,
  bestStrictTitleSimilarity,
  hasFinalSeasonMarker,
  hasExplicitPartOrRangeMarker,
};
