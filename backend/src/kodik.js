'use strict';

const {
  SOURCE_TIMEOUT_MS,
  BROWSER_USER_AGENT,
  createTimeoutSignal,
  resolveRussianTitle,
  stripSeasonSuffix,
} = require('./sources/helpers');

const KODIK_ENDPOINTS = [
  'https://kodik-api.com/search',
  'https://kodikapi.com/search',
];

function getKodikToken() {
  return String(process.env.KODIK_TOKEN || '').trim();
}

function normalizeKodikLink(rawLink, episodeNumber) {
  let link = String(rawLink || '').trim();
  if (!link) return '';
  if (link.startsWith('//')) link = `https:${link}`;
  if (!/^https?:\/\//i.test(link)) return '';

  try {
    const u = new URL(link);
    // Ensure clean embed params without forcing unwanted redirects
    if (episodeNumber && episodeNumber > 0 && !u.searchParams.has('episode')) {
      u.searchParams.set('episode', String(episodeNumber));
    }
    return u.toString();
  } catch (_) {
    return link;
  }
}

function extractEpisodeEmbedUrl(item, episodeNumber) {
  const epStr = String(episodeNumber);
  const seasons = item?.seasons;

  // 1. Check seasons map for exact episode link
  if (seasons && typeof seasons === 'object') {
    const seasonKeys = Object.keys(seasons).sort((a, b) => Number(a) - Number(b));
    for (const sKey of seasonKeys) {
      const seasonObj = seasons[sKey];
      const episodesMap = seasonObj?.episodes;
      if (episodesMap && typeof episodesMap === 'object') {
        const rawEpLink = episodesMap[epStr];
        if (rawEpLink) {
          const epLink = typeof rawEpLink === 'string' ? rawEpLink : rawEpLink?.link;
          const normalized = normalizeKodikLink(epLink, episodeNumber);
          if (normalized) return normalized;
        }
      }
    }
    // Seasons map exists, so if this episode wasn't in any season, studio doesn't have this episode!
    return '';
  }

  // 2. Movie / single-episode release (type: 'anime')
  const totalEps = Number(item?.episodes_count || 0);
  if (episodeNumber === 1 || (totalEps > 0 && episodeNumber <= totalEps)) {
    return normalizeKodikLink(item?.link, episodeNumber);
  }
  return '';
}

async function queryKodikApi(paramsObj) {
  const token = getKodikToken();
  if (!token) return [];

  for (const endpoint of KODIK_ENDPOINTS) {
    const params = new URLSearchParams({
      token,
      with_episodes: 'true',
      with_material_data: 'false',
      types: 'anime-serial,anime',
      limit: '50',
      ...paramsObj,
    });
    try {
      const res = await fetch(`${endpoint}?${params.toString()}`, {
        signal: createTimeoutSignal(SOURCE_TIMEOUT_MS),
        headers: {
          'User-Agent': BROWSER_USER_AGENT,
          Accept: 'application/json',
        },
      });
      if (res.status === 401 || res.status === 403) {
        return [];
      }
      if (!res.ok) continue;
      const json = await res.json();
      if (json && Array.isArray(json.results)) {
        return json.results;
      }
    } catch (_) {}
  }
  return [];
}

/**
 * Fetches available Kodik studios for the exact anime + episode.
 * Primary lookup: shikimori_id (= malId). Fallback: Russian / English / Romaji title.
 * Returns only studios that actually have an embedUrl for the requested episode.
 */
async function fetchKodikStudios({
  malId = null,
  episode = 1,
  russian = '',
  english = '',
  romaji = '',
  title = '',
  synonyms = [],
}) {
  const token = getKodikToken();
  if (!token) return [];

  const epNum = Math.max(1, Number(episode) || 1);
  let results = [];

  // 1. Primary lookup by shikimori_id (MAL ID)
  const cleanMal = Number(malId || 0);
  if (Number.isInteger(cleanMal) && cleanMal > 0) {
    results = await queryKodikApi({ shikimori_id: String(cleanMal) });
  }

  // 2. Fallback lookup by title
  if (results.length === 0) {
    const resolvedRu = await resolveRussianTitle({ malId, russian, synonyms });
    const titleCandidates = Array.from(
      new Set(
        [
          resolvedRu,
          russian,
          english,
          romaji,
          title,
          stripSeasonSuffix(resolvedRu || english || romaji),
        ]
          .map((t) => String(t || '').trim())
          .filter((t) => t.length >= 2),
      ),
    );

    for (const q of titleCandidates.slice(0, 3)) {
      results = await queryKodikApi({ title: q });
      if (results.length > 0) break;
    }
  }

  if (results.length === 0) return [];

  const studiosByKey = new Map();
  for (const item of results) {
    if (!item || typeof item !== 'object') continue;
    const translation = item.translation || {};
    const studioTitle = String(translation.title || '').trim();
    if (!studioTitle) continue;

    const embedUrl = extractEpisodeEmbedUrl(item, epNum);
    if (!embedUrl) continue;

    const transId = Number(translation.id || 0);
    const transType = String(translation.type || 'voice').toLowerCase();
    const dedupeKey = transId > 0 ? `id:${transId}` : `name:${studioTitle.toLowerCase()}`;

    const existing = studiosByKey.get(dedupeKey);
    const epCount = Number(item.episodes_count || 0) || (item.seasons ? Object.keys(item.seasons).length : 1);

    if (!existing || epCount > existing.episodesCount) {
      studiosByKey.set(dedupeKey, {
        id: transId > 0 ? `kodik_${transId}` : `kodik_${studioTitle.toLowerCase().replace(/[^a-z0-9а-яё]+/giu, '_')}`,
        translationId: transId || null,
        studio: studioTitle,
        label: studioTitle,
        type: transType === 'subtitles' ? 'subtitles' : 'voice',
        lang: 'ru',
        episodesCount: epCount,
        embedUrl,
      });
    }
  }

  // Sort: voiceovers first (higher episode count first), then subtitles
  const studios = Array.from(studiosByKey.values()).sort((a, b) => {
    if (a.type !== b.type) return a.type === 'voice' ? -1 : 1;
    if (b.episodesCount !== a.episodesCount) return b.episodesCount - a.episodesCount;
    return a.studio.localeCompare(b.studio, 'ru');
  });

  return studios;
}

module.exports = {
  fetchKodikStudios,
};
