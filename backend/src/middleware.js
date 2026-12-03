'use strict';

const { findUserByIdentifierSql, updateAnalyticsDirect } = require('./db');

/**
 * Prevent browser/client stale HTTP caching on dynamic API endpoints
 * so bookmarks, watch history, and ban status always reflect real DB state.
 */
function noCacheHeaders(req, res, next) {
  res.set({
    'Cache-Control': 'no-store, no-cache, must-revalidate, proxy-revalidate',
    Pragma: 'no-cache',
    Expires: '0',
    'Surrogate-Control': 'no-store',
  });
  next();
}

/**
 * Extracts identifying email/id sent by the mobile/web client.
 */
function extractCallerIdentity(req) {
  const email =
    req.headers['x-user-email'] ||
    req.query?.userEmail ||
    req.query?.email ||
    req.body?.userEmail ||
    req.body?.email ||
    '';
  const id =
    req.headers['x-user-id'] ||
    req.query?.userId ||
    req.body?.userId ||
    '';
  return {
    id: String(id || '').trim(),
    email: String(email || '').trim().toLowerCase(),
  };
}

/**
 * Global Ban Enforcement Middleware.
 * If the caller resolves to a banned user, block every non-admin client API call with 403 Forbidden.
 */
async function enforceNotBanned(req, res, next) {
  const fullPath = String(req.originalUrl || req.path || '').split('?')[0];
  // Never block admin routes or health check
  if (
    fullPath.startsWith('/api/admin') ||
    fullPath === '/api/health' ||
    !fullPath.startsWith('/api/')
  ) {
    return next();
  }

  const identity = extractCallerIdentity(req);
  if (!identity.email && !identity.id) {
    return next();
  }

  try {
    const user = await findUserByIdentifierSql(identity);
    if (user && user.isBanned === true) {
      return res.status(403).json({
        success: false,
        code: 'USER_BANNED',
        isBanned: true,
        error: 'Сіздің аккаунтыңыз бұғатталған',
      });
    }

    req.resolvedUser = user || null;
  } catch (err) {
    console.error('[Arigato Middleware] enforceNotBanned check failed:', err.message);
  }
  return next();
}

/**
 * Lightweight traffic & DAU/MAU analytics recorder.
 * Coalesces writes in the background without blocking HTTP latency.
 */
let pendingTrafficHits = 0;
const pendingActiveKeys = new Map(); // dateKey -> Set<userKey>

function trackTraffic(req, res, next) {
  const fullPath = String(req.originalUrl || req.path || '').split('?')[0];
  if (!fullPath.startsWith('/api/') || fullPath.startsWith('/api/admin')) {
    return next();
  }

  const now = new Date();
  const dayKey = now.toISOString().slice(0, 10); // YYYY-MM-DD
  const monthKey = now.toISOString().slice(0, 7); // YYYY-MM
  const identity = extractCallerIdentity(req);
  const callerKey = identity.email || identity.id || req.ip || 'anon';

  pendingTrafficHits += 1;
  if (!pendingActiveKeys.has(dayKey)) {
    pendingActiveKeys.set(dayKey, new Set());
  }
  pendingActiveKeys.get(dayKey).add(callerKey);

  // Flush traffic batch periodically (or immediately on auth/watch events)
  const isImportantAction =
    fullPath.startsWith('/api/auth') ||
    fullPath === '/api/history' ||
    fullPath === '/api/bookmarks/toggle';

  if (isImportantAction || pendingTrafficHits >= 5) {
    const hitsToFlush = pendingTrafficHits;
    const keysSnapshot = new Map(pendingActiveKeys);
    pendingTrafficHits = 0;
    pendingActiveKeys.clear();

    updateAnalyticsDirect((analytics) => {
      analytics.dailyVisits[dayKey] =
        Number(analytics.dailyVisits[dayKey] || 0) + hitsToFlush;

      for (const [dKey, set] of keysSnapshot.entries()) {
        const existing = Array.isArray(analytics.dailyActiveUsers[dKey])
          ? new Set(analytics.dailyActiveUsers[dKey])
          : new Set();
        for (const k of set) existing.add(k);
        analytics.dailyActiveUsers[dKey] = Array.from(existing).slice(0, 5000);
      }

      if (!analytics.monthlyTraffic[monthKey]) {
        analytics.monthlyTraffic[monthKey] = { visits: 0, uniqueUsers: 0 };
      }
      analytics.monthlyTraffic[monthKey].visits += hitsToFlush;

      const monthPrefix = monthKey;
      const monthUsers = new Set();
      for (const [dKey, list] of Object.entries(analytics.dailyActiveUsers)) {
        if (dKey.startsWith(monthPrefix) && Array.isArray(list)) {
          for (const u of list) monthUsers.add(u);
        }
      }
      analytics.monthlyTraffic[monthKey].uniqueUsers = Math.max(
        Number(analytics.monthlyTraffic[monthKey].uniqueUsers || 0),
        monthUsers.size,
      );
    }).catch(() => {});
  }

  next();
}

module.exports = {
  noCacheHeaders,
  extractCallerIdentity,
  enforceNotBanned,
  trackTraffic,
};
