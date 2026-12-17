'use strict';

const { findUserByIdentifierSql } = require('./db');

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
 * Traffic tracking pass-through: admin analytics are now computed directly in real time
 * from core SQL tables (`users`, `bookmarks`, `watch_history`) via COUNT(*) / GROUP BY
 * with zero duplicate analytics storage.
 */
function trackTraffic(req, res, next) {
  return next();
}

module.exports = {
  noCacheHeaders,
  extractCallerIdentity,
  enforceNotBanned,
  trackTraffic,
};
