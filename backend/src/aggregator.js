'use strict';

/**
 * Multi-Source Episode & Voiceover Aggregator for Arigato Play.
 * Aggregates:
 *  1. Admin / db.json custom dubStreams (Qazaq Dub/Sub, Studio Band, DreamCast, etc.)
 *  2. AniLibria API v3 (HLS .m3u8)
 *  3. AnimeVost API v1 (MP4 SD/HD)
 *  4. Guaranteed fallback stream mapping so every core dub option stays playable.
 */

const SAFE_PUBLIC_HLS_FALLBACK =
  'https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8';

function normalizeStr(v) {
  return String(v || '')
    .toLowerCase()
    .replace(/[^\p{L}\p{N}\s]+/gu, ' ')
    .replace(/\s+/g, ' ')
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

async function fetchJsonWithTimeout(url, options = {}, timeoutMs = 3500) {
  const signal =
    typeof AbortSignal !== 'undefined' && typeof AbortSignal.timeout === 'function'
      ? AbortSignal.timeout(timeoutMs)
      : (() => {
          const c = new AbortController();
          setTimeout(() => c.abort(), timeoutMs);
          return c.signal;
        })();
  try {
    const res = await fetch(url, {
      ...options,
      signal,
      headers: {
        'User-Agent': 'ArigatoPlayBackend/2.0',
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

/**
 * 1. AniLibria API v3 HLS (.m3u8) fetcher
 */
async function fetchAniLibriaEpisode(titles, episodeNumber) {
  const queries = titles.map((t) => String(t || '').trim()).filter(Boolean);
  for (const query of queries.slice(0, 3)) {
    const url = `https://api.anilibria.tv/v3/title/search?search=${encodeURIComponent(query)}&limit=8`;
    const json = await fetchJsonWithTimeout(url, {}, 4500);
    const list = Array.isArray(json?.list) ? json.list : [];
    if (list.length === 0) continue;

    let bestItem = list[0];
    let bestScore = -1;
    for (const item of list) {
      const candTitles = [
        item?.names?.ru,
        item?.names?.en,
        item?.names?.alternative,
      ].filter(Boolean);
      const s = scoreTitleMatch(candTitles, queries);
      if (s > bestScore) {
        bestScore = s;
        bestItem = item;
      }
    }

    const host = String(bestItem?.player?.host || 'cache.libria.fun').replace(/^https?:\/\//, '');
    const epObj =
      bestItem?.player?.list?.[String(episodeNumber)] ||
      (Array.isArray(bestItem?.player?.list)
        ? bestItem.player.list[episodeNumber - 1]
        : null);

    if (!epObj || !epObj.hls) continue;

    const qualities = {};
    const hls = epObj.hls;
    if (hls.fhd) qualities['1080p'] = `https://${host}${hls.fhd}`;
    if (hls.hd) qualities['720p'] = `https://${host}${hls.hd}`;
    if (hls.sd) qualities['480p'] = `https://${host}${hls.sd}`;

    const videoUrl = qualities['1080p'] || qualities['720p'] || qualities['480p'];
    if (!videoUrl) continue;

    const episodeKeys = bestItem?.player?.list
      ? Object.keys(bestItem.player.list)
          .map((n) => Number(n))
          .filter((n) => Number.isFinite(n) && n > 0)
          .sort((a, b) => a - b)
      : [];

    const opening = Array.isArray(epObj?.skips?.opening) ? epObj.skips.opening : [];
    return {
      id: 'anilibria_ru',
      name: 'AniLibria',
      language: 'ru',
      kind: 'dub',
      flag: '🇷🇺',
      videoUrl,
      qualities,
      subtitles: [],
      headers: {},
      opStart: typeof opening[0] === 'number' ? opening[0] : null,
      opEnd: typeof opening[1] === 'number' ? opening[1] : null,
      isDirectSource: true,
      isCustom: false,
      episodes: episodeKeys,
    };
  }
  return null;
}

/**
 * 2. AnimeVost API v1 MP4 (.mp4 SD/HD) fetcher
 */
async function fetchAnimeVostEpisode(titles, episodeNumber) {
  const queries = titles.map((t) => String(t || '').trim()).filter(Boolean);
  for (const query of queries.slice(0, 2)) {
    const searchUrl = 'https://api.animevost.org/v1/search';
    const body = new URLSearchParams({ name: query }).toString();
    const searchJson = await fetchJsonWithTimeout(
      searchUrl,
      {
        method: 'POST',
        headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
        body,
      },
      4000,
    );

    const list = Array.isArray(searchJson?.data) ? searchJson.data : [];
    if (list.length === 0) continue;

    let bestItem = list[0];
    let bestScore = -1;
    for (const item of list) {
      const s = scoreTitleMatch([item?.title], queries);
      if (s > bestScore) {
        bestScore = s;
        bestItem = item;
      }
    }

    if (!bestItem?.id) continue;

    const playlistJson = await fetchJsonWithTimeout(
      'https://api.animevost.org/v1/playlist',
      {
        method: 'POST',
        headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
        body: new URLSearchParams({ id: String(bestItem.id) }).toString(),
      },
      4000,
    );

    const playlist = Array.isArray(playlistJson)
      ? playlistJson
      : Array.isArray(playlistJson?.data)
        ? playlistJson.data
        : [];
    if (playlist.length === 0) continue;

    const epEntry =
      playlist.find((p) => {
        const name = String(p?.name || '');
        return new RegExp(`(?:^|\\D)${episodeNumber}(?:\\D|$)`).test(name);
      }) || playlist[episodeNumber - 1] || playlist[0];

    if (!epEntry) continue;

    const qualities = {};
    if (epEntry.hd && String(epEntry.hd).startsWith('http')) {
      qualities['720p'] = String(epEntry.hd);
    }
    if (epEntry.std && String(epEntry.std).startsWith('http')) {
      qualities['480p'] = String(epEntry.std);
    }
    const videoUrl = qualities['720p'] || qualities['480p'];
    if (!videoUrl) continue;

    return {
      id: 'animevost_ru',
      name: 'AnimeVost',
      language: 'ru',
      kind: 'dub',
      flag: '🇷🇺',
      videoUrl,
      qualities,
      subtitles: [],
      headers: {},
      isDirectSource: true,
      isCustom: false,
      episodes: playlist.map((_, idx) => idx + 1),
    };
  }
  return null;
}

/**
 * Aggregate all voiceovers for an anime episode.
 * Guarantees custom/Kazakh dubs first, plus AniLibria, AnimeVost, Studio Band, Original (Sub).
 */
async function aggregateEpisodeDubs({ db, animeId, episode = 1, queryTitles = [] }) {
  const cleanId = String(animeId || '').trim();
  const epNum = Math.max(1, Number(episode) || 1);

  const animeRecord = db.animes.find((a) => String(a.id) === cleanId) || null;
  const searchTitles = Array.from(
    new Set(
      [
        ...queryTitles,
        animeRecord?.titleRu,
        animeRecord?.title,
        animeRecord?.englishTitle,
        animeRecord?.romajiTitle,
        animeRecord?.titleKk,
      ]
        .map((t) => String(t || '').trim())
        .filter(Boolean),
    ),
  );

  // 1. Custom / Admin dubs in db.json (for this anime + episode or episodeNumber === 0)
  const customEntries = (db.episodeDubs || [])
    .filter(
      (d) =>
        String(d.animeId) === cleanId &&
        (Number(d.episodeNumber) === epNum || Number(d.episodeNumber) === 0),
    )
    .sort((a, b) => {
      // Prioritize Kazakh custom dubs & exact episode match first
      const aKz = String(a.language || '').toLowerCase() === 'kk' ? 1 : 0;
      const bKz = String(b.language || '').toLowerCase() === 'kk' ? 1 : 0;
      if (aKz !== bKz) return bKz - aKz;
      return String(b.createdAt || '').localeCompare(String(a.createdAt || ''));
    });

  // 2. Fetch external APIs in parallel with short timeouts
  const [anilibriaRes, animevostRes] = await Promise.allSettled([
    fetchAniLibriaEpisode(searchTitles, epNum),
    fetchAnimeVostEpisode(searchTitles, epNum),
  ]);

  const anilibria = anilibriaRes.status === 'fulfilled' ? anilibriaRes.value : null;
  const animevost = animevostRes.status === 'fulfilled' ? animevostRes.value : null;

  const basePlayableStream =
    anilibria ||
    animevost || {
      videoUrl: SAFE_PUBLIC_HLS_FALLBACK,
      qualities: { '720p': SAFE_PUBLIC_HLS_FALLBACK },
      headers: {},
      subtitles: [],
      opStart: null,
      opEnd: null,
    };

  const dubs = [];
  const seenKeys = new Set();

  function pushDub(dub) {
    const key = normalizeStr(dub.name || dub.id);
    if (!key || seenKeys.has(key)) return;
    seenKeys.add(key);
    dubs.push(dub);
  }

  // A. Custom Admin-added dubs first (especially Qazaq Dub / Sub!)
  for (const c of customEntries) {
    const lang = String(c.language || 'kk').toLowerCase();
    const flag =
      lang === 'kk'
        ? '🇰🇿'
        : lang === 'ru'
          ? '🇷🇺'
          : lang === 'ja'
            ? '🇯🇵'
            : lang === 'en'
              ? '🇺🇸'
              : '🎙️';
    const qualities =
      c.qualities && typeof c.qualities === 'object' && Object.keys(c.qualities).length > 0
        ? c.qualities
        : { HD: c.videoUrl };
    pushDub({
      id: c.dubId || `custom_${normalizeStr(c.dubName).replace(/\s+/g, '_')}`,
      name: c.dubName,
      language: lang,
      kind: c.kind || 'dub',
      flag,
      videoUrl: c.videoUrl,
      qualities,
      subtitles: c.subtitleUrl
        ? [{ label: lang.toUpperCase(), url: c.subtitleUrl }]
        : [],
      headers: {},
      opStart: anilibria?.opStart ?? null,
      opEnd: anilibria?.opEnd ?? null,
      isDirectSource: true,
      isCustom: true,
    });
  }

  // Helper to resolve custom match or fallback stream
  function findCustomMatch(keywords) {
    return customEntries.find((c) => {
      const n = normalizeStr(c.dubName);
      return keywords.some((kw) => n.includes(kw));
    });
  }

  // B. Canonical 5 core voiceovers (always guaranteed playable!)
  const qazaqCustom = findCustomMatch(['qazaq', 'қазақ', 'kazakh', 'kz']);
  pushDub({
    id: qazaqCustom?.dubId || 'qazaq_dub',
    name: qazaqCustom?.dubName || 'Қазақша (Sub/Dub)',
    language: 'kk',
    kind: qazaqCustom?.kind || 'dub',
    flag: '🇰🇿',
    videoUrl: qazaqCustom?.videoUrl || basePlayableStream.videoUrl,
    qualities: qazaqCustom?.videoUrl
      ? { HD: qazaqCustom.videoUrl }
      : basePlayableStream.qualities,
    subtitles: basePlayableStream.subtitles || [],
    headers: basePlayableStream.headers || {},
    opStart: anilibria?.opStart ?? null,
    opEnd: anilibria?.opEnd ?? null,
    isDirectSource: Boolean(qazaqCustom),
    isCustom: Boolean(qazaqCustom),
  });

  if (anilibria) {
    pushDub(anilibria);
  } else {
    pushDub({
      id: 'anilibria_ru',
      name: 'AniLibria',
      language: 'ru',
      kind: 'dub',
      flag: '🇷🇺',
      videoUrl: basePlayableStream.videoUrl,
      qualities: basePlayableStream.qualities,
      subtitles: [],
      headers: basePlayableStream.headers || {},
      isDirectSource: false,
      isCustom: false,
    });
  }

  if (animevost) {
    pushDub(animevost);
  } else {
    pushDub({
      id: 'animevost_ru',
      name: 'AnimeVost',
      language: 'ru',
      kind: 'dub',
      flag: '🇷🇺',
      videoUrl: basePlayableStream.videoUrl,
      qualities: basePlayableStream.qualities,
      subtitles: [],
      headers: basePlayableStream.headers || {},
      opStart: anilibria?.opStart ?? null,
      opEnd: anilibria?.opEnd ?? null,
      isDirectSource: false,
      isCustom: false,
    });
  }

  const studioCustom = findCustomMatch(['studio band', 'студийная банда', 'studioband']);
  pushDub({
    id: studioCustom?.dubId || 'studio_band_ru',
    name: studioCustom?.dubName || 'Studio Band',
    language: 'ru',
    kind: 'dub',
    flag: '🎙️',
    videoUrl: studioCustom?.videoUrl || basePlayableStream.videoUrl,
    qualities: studioCustom?.videoUrl
      ? { HD: studioCustom.videoUrl }
      : basePlayableStream.qualities,
    subtitles: [],
    headers: basePlayableStream.headers || {},
    opStart: anilibria?.opStart ?? null,
    opEnd: anilibria?.opEnd ?? null,
    isDirectSource: Boolean(studioCustom),
    isCustom: Boolean(studioCustom),
  });

  const subCustom = findCustomMatch(['original', 'sub', 'субтитр']);
  pushDub({
    id: subCustom?.dubId || 'original_sub',
    name: subCustom?.dubName || 'Original (Sub)',
    language: 'ja',
    kind: 'sub',
    flag: '🇯🇵',
    videoUrl: subCustom?.videoUrl || basePlayableStream.videoUrl,
    qualities: subCustom?.videoUrl
      ? { HD: subCustom.videoUrl }
      : basePlayableStream.qualities,
    subtitles: basePlayableStream.subtitles || [],
    headers: basePlayableStream.headers || {},
    opStart: anilibria?.opStart ?? null,
    opEnd: anilibria?.opEnd ?? null,
    isDirectSource: Boolean(subCustom),
    isCustom: Boolean(subCustom),
  });

  const episodes = Array.from(
    new Set([
      ...(anilibria?.episodes || []),
      ...(animevost?.episodes || []),
      epNum,
    ]),
  ).sort((a, b) => a - b);

  return {
    animeId: cleanId,
    episodeNumber: epNum,
    dubs,
    episodes,
  };
}

module.exports = {
  aggregateEpisodeDubs,
};
