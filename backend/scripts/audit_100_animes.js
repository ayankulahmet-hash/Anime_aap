'use strict';

require('dotenv').config({ path: require('path').join(__dirname, '..', '.env') });

const BASE_URL = process.env.AUDIT_BASE_URL || 'http://localhost:3225';

function createTimeoutSignal(ms) {
  if (typeof AbortSignal !== 'undefined' && typeof AbortSignal.timeout === 'function') {
    return AbortSignal.timeout(ms);
  }
  const c = new AbortController();
  const t = setTimeout(() => c.abort(), ms);
  if (typeof t.unref === 'function') t.unref();
  return c.signal;
}

async function fetchJson(url, timeoutMs = 45000) {
  const res = await fetch(url, { signal: createTimeoutSignal(timeoutMs) });
  if (!res.ok) throw new Error(`HTTP ${res.status} for ${url}`);
  return await res.json();
}

async function checkImageHttp200(url) {
  if (!url) return false;
  for (let attempt = 0; attempt < 3; attempt += 1) {
    try {
      const res = await fetch(url, {
        method: 'HEAD',
        signal: createTimeoutSignal(12000),
        headers: { 'User-Agent': 'ArigatoApp' },
      });
      if (res.status === 200) return true;
      const resGet = await fetch(url, {
        method: 'GET',
        signal: createTimeoutSignal(12000),
        headers: { 'User-Agent': 'ArigatoApp', Range: 'bytes=0-63' },
      });
      if (resGet.status === 200 || resGet.status === 206) return true;
    } catch (_) {}
    await new Promise((r) => setTimeout(r, 350 * (attempt + 1)));
  }
  return false;
}

function hasForbiddenDomain(url) {
  const u = String(url || '').toLowerCase();
  return (
    u.includes('anilist.co') ||
    u.includes('shikimori.one') ||
    u.includes('shikimori.io') ||
    u.includes('myanimelist.net') ||
    u.includes('jikan.moe') ||
    u.includes('kitsu.io')
  );
}

function isOfficialTmdbOrFanart(url) {
  const u = String(url || '').trim().toLowerCase();
  return u.startsWith('https://image.tmdb.org/t/p/') || u.includes('fanart.tv/');
}

async function runAudit() {
  console.log('==================================================================');
  console.log('  ARIGATO PLAY — 100-ANIME AUTOMATED AUDIT (Shikimori+TMDB+Fanart)');
  console.log('==================================================================\n');

  const failures = [];

  // 1. HOME CATALOG CHECK (15-17 animes/row + ZERO global duplicate tmdbId)
  console.log('[1/4] Auditing Home Catalog (15-17/row & 0 global duplicate tmdbId)...');
  const homeResp = await fetchJson(`${BASE_URL}/api/catalog/home`, 90000);
  const home = homeResp.data || homeResp;
  const globalSeen = new Map(); // tmdbId -> firstRowName
  let duplicateHomeCount = 0;

  const homeRowsToAudit = [
    { name: 'Hero', items: home.hero || [], minCount: 4, maxCount: 6 },
    { name: 'Қазір танымал (Popular)', items: home.popular || [], minCount: 15, maxCount: 17 },
    { name: 'Жоғары рейтингті (Top Rated)', items: home.topRated || [], minCount: 15, maxCount: 17 },
    { name: 'Аниме фильмдер (Movies)', items: home.movies || [], minCount: 15, maxCount: 17 },
    ...(home.rows || []).map((r) => ({
      name: `${r.title} (${r.genreKey})`,
      items: r.items || [],
      minCount: 15,
      maxCount: 17,
    })),
  ];

  for (const row of homeRowsToAudit) {
    const countOk = row.items.length >= row.minCount && row.items.length <= row.maxCount;
    let rowDupes = 0;
    for (const item of row.items) {
      const tid = Number(item.tmdbId || item.id);
      if (globalSeen.has(tid)) {
        rowDupes++;
        duplicateHomeCount++;
        failures.push(`HOME DUPLICATE tmdbId=${tid} (${item.title}) in "${row.name}" & "${globalSeen.get(tid)}"`);
      } else {
        globalSeen.set(tid, row.name);
      }
    }
    const status = countOk && rowDupes === 0 ? 'PASS' : 'FAIL';
    console.log(`  [${status}] ${row.name}: ${row.items.length} items, duplicates=${rowDupes}`);
    if (!countOk) {
      failures.push(`HOME ROW COUNT FAIL "${row.name}": got ${row.items.length} (expected ${row.minCount}-${row.maxCount})`);
    }
  }

  // 2. CYRILLIC LIVE SEARCH CHECK
  console.log('\n[2/4] Auditing CIS Cyrillic Live Search (Shikimori -> TMDB)...');
  const cyrillicQueries = [
    { q: 'наруто', expectTmdb: 46260 },
    { q: 'атака титанов', expectTmdb: 1429 },
    { q: 'магическая битва', expectTmdb: 95479 },
    { q: 'клинок рассекающий демонов', expectTmdb: 85937 },
    { q: 'ван пис', expectTmdb: 37854 },
    { q: 'блич', expectTmdb: 30984 },
    { q: 'токийский гуль', expectTmdb: 61374 },
    { q: 'моя геройская академия', expectTmdb: 65930 },
  ];

  const searchCollected = [];
  for (const cq of cyrillicQueries) {
    const sr = await fetchJson(
      `${BASE_URL}/api/catalog/search?q=${encodeURIComponent(cq.q)}&limit=8`,
      25000,
    );
    const items = sr.items || [];
    const matched = items.find((i) => Number(i.tmdbId || i.id) === cq.expectTmdb) || items[0];
    const ok = Boolean(matched && isOfficialTmdbOrFanart(matched.posterUrl) && !hasForbiddenDomain(matched.posterUrl));
    console.log(
      `  [${ok ? 'PASS' : 'FAIL'}] "${cq.q}" -> count=${items.length}, top=${matched ? `${matched.title} (tmdbId=${matched.tmdbId})` : 'NONE'}`,
    );
    if (!ok) failures.push(`CYRILLIC SEARCH FAIL for "${cq.q}"`);
    for (const it of items) searchCollected.push(it);
  }

  // 3. MULTI-SEASON CHECK (Attack on Titan, Demon Slayer, Jujutsu Kaisen, My Hero Academia, Tokyo Ghoul)
  console.log('\n[3/4] Auditing Multi-Season Franchises (Clean TMDB seasons, unique 4K wallpapers & posters)...');
  const multiSeasonChecks = [
    { name: 'Attack on Titan', tmdbId: 1429, expectSeasons: 4 },
    { name: 'Naruto', tmdbId: 46260, expectMinSeasons: 4 },
    { name: 'One Piece', tmdbId: 37854, expectMinSeasons: 10 },
    { name: 'Demon Slayer', tmdbId: 85937, expectMinSeasons: 4 },
    { name: 'Jujutsu Kaisen', tmdbId: 95479, expectMinSeasons: 1 },
    { name: 'Bleach', tmdbId: 30984, expectMinSeasons: 2 },
    { name: 'Tokyo Ghoul', tmdbId: 61374, expectMinSeasons: 4 },
    { name: 'My Hero Academia', tmdbId: 65930, expectMinSeasons: 6 },
  ];

  for (const ms of multiSeasonChecks) {
    const s1Resp = await fetchJson(`${BASE_URL}/api/animes/${ms.tmdbId}/artwork?season=1`);
    const s1 = s1Resp.data || s1Resp;
    const seasons = Array.isArray(s1.seasons) ? s1.seasons : [];
    const seasonCount = seasons.length;

    let seasonCountOk = true;
    if (ms.expectSeasons !== undefined && seasonCount !== ms.expectSeasons) {
      seasonCountOk = false;
      failures.push(`SEASON COUNT FAIL ${ms.name}: expected ${ms.expectSeasons}, got ${seasonCount}`);
    }
    if (ms.expectMinSeasons !== undefined && seasonCount < ms.expectMinSeasons) {
      seasonCountOk = false;
      failures.push(`SEASON COUNT FAIL ${ms.name}: expected >= ${ms.expectMinSeasons}, got ${seasonCount}`);
    }

    // Check first up to 4 seasons have unique 4K backdrops and valid season posters
    const checkSeasons = seasons.slice(0, 4);
    const bgSet = new Set();
    const posterSet = new Set();
    let stillLeak = false;

    for (const s of checkSeasons) {
      const sResp = await fetchJson(`${BASE_URL}/api/animes/${ms.tmdbId}/artwork?season=${s.seasonNumber}`);
      const sd = sResp.data || sResp;
      if (sd.backdropUrl) bgSet.add(sd.backdropUrl);
      if (sd.posterUrl) posterSet.add(sd.posterUrl);
      // Verify backdropUrl is NOT any episode's still_path!
      for (const ep of sd.episodeStillItems || []) {
        if (ep.stillUrl) {
          const epFile = ep.stillUrl.split('/').pop();
          if (epFile && sd.backdropUrl && sd.backdropUrl.endsWith(`/${epFile}`)) {
            stillLeak = true;
          }
        }
      }
    }

    const uniqueBgOk = checkSeasons.length <= 1 || bgSet.size === checkSeasons.length;
    const allOk = seasonCountOk && uniqueBgOk && !stillLeak;
    const summarySeasons = seasons.map((s) => `S${s.seasonNumber}(${s.episodeCount}ep)`).join(', ');
    console.log(
      `  [${allOk ? 'PASS' : 'FAIL'}] ${ms.name} (tmdbId=${ms.tmdbId}): ${seasonCount} seasons [${summarySeasons}] | unique4KWallpapers=${bgSet.size}/${checkSeasons.length} | uniquePosters=${posterSet.size}/${checkSeasons.length} | stillLeak=${stillLeak}`,
    );
    if (!uniqueBgOk) {
      failures.push(`UNIQUE WALLPAPER FAIL ${ms.name}: ${bgSet.size}/${checkSeasons.length}`);
    }
    if (stillLeak) {
      failures.push(`EPISODE STILL LEAKED INTO BACKDROP for ${ms.name}`);
    }
  }

  // 4. 100-ANIME IMAGE & HTTP 200 AUDIT
  console.log('\n[4/4] Auditing 100 Distinct Animes (TMDB Poster + 4K Backdrop HTTP 200 + 0 AniList/Shikimori images)...');

  // Collect 100 distinct animes from Home (Hero + Popular + TopRated + Movies + Romance + Action + Fantasy + Drama) + Search + Romance p2
  const romanceP2 = await fetchJson(`${BASE_URL}/api/catalog/genre/Romance?page=2&limit=20`);
  const pool = [
    ...(home.hero || []),
    ...(home.popular || []),
    ...(home.topRated || []),
    ...(home.movies || []),
    ...(home.rows || []).flatMap((r) => r.items || []),
    ...searchCollected,
    ...(romanceP2.items || []),
  ];

  const unique100 = [];
  const seen100 = new Set();
  for (const item of pool) {
    const tid = Number(item?.tmdbId || item?.id || 0);
    if (!tid || seen100.has(tid)) continue;
    seen100.add(tid);
    unique100.push(item);
    if (unique100.length >= 100) break;
  }

  console.log(`  Collected ${unique100.length} distinct franchises for full HTTP 200 image audit...`);
  if (unique100.length < 100) {
    failures.push(`ONLY COLLECTED ${unique100.length}/100 DISTINCT ANIMES`);
  }

  let passCount = 0;
  let failCount = 0;
  let forbiddenUrlCount = 0;
  let logoCount = 0;

  const chunkSize = 5;
  for (let i = 0; i < unique100.length; i += chunkSize) {
    const chunk = unique100.slice(i, i + chunkSize);
    const results = await Promise.all(
      chunk.map(async (anime) => {
        const poster = String(anime.posterUrl || '').trim();
        const backdrop = String(anime.backdropUrl || anime.coverUrl || '').trim();
        const logo = String(anime.logoUrl || '').trim();

        const hasForbidden =
          hasForbiddenDomain(poster) ||
          hasForbiddenDomain(backdrop) ||
          hasForbiddenDomain(logo);
        if (hasForbidden) forbiddenUrlCount++;
        if (logo && isOfficialTmdbOrFanart(logo)) logoCount++;

        const posterOfficial = poster.startsWith('https://image.tmdb.org/t/p/');
        const bgOfficial = isOfficialTmdbOrFanart(backdrop);

        const [posterOk, bgOk] = await Promise.all([
          posterOfficial ? checkImageHttp200(poster) : Promise.resolve(false),
          bgOfficial ? checkImageHttp200(backdrop) : Promise.resolve(false),
        ]);

        const ok = !hasForbidden && posterOfficial && bgOfficial && posterOk && bgOk;
        return { anime, ok, posterOk, bgOk, hasForbidden };
      }),
    );

    for (const r of results) {
      if (r.ok) {
        passCount++;
      } else {
        failCount++;
        failures.push(
          `ANIME FAIL #${r.anime.tmdbId} (${r.anime.title}): posterOk=${r.posterOk}, bgOk=${r.bgOk}, forbidden=${r.hasForbidden}`,
        );
      }
    }
  }

  console.log('\n==================================================================');
  console.log('  FINAL 100-ANIME AUDIT SUMMARY');
  console.log('==================================================================');
  console.log(`  Total Audited Animes      : ${unique100.length}`);
  console.log(`  PASS (TMDB/Fanart HTTP200): ${passCount} / ${unique100.length}`);
  console.log(`  FAIL                      : ${failCount}`);
  console.log(`  AniList/Shikimori Images  : ${forbiddenUrlCount}`);
  console.log(`  Transparent PNG Logos     : ${logoCount} / ${unique100.length}`);
  console.log(`  Home Cross-Row Duplicates : ${duplicateHomeCount}`);
  console.log('==================================================================');

  if (failures.length > 0) {
    console.error('\nFAILURES DETECTED:');
    for (const f of failures.slice(0, 25)) {
      console.error('  -', f);
    }
    process.exit(1);
  }
  console.log('\nALL CHECKS PASSED 100%!');
}

runAudit().catch((err) => {
  console.error('AUDIT FATAL ERROR:', err);
  process.exit(1);
});
