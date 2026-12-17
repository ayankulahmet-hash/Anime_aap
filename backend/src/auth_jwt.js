'use strict';

const crypto = require('crypto');

const DEFAULT_TOKEN_TTL_SECONDS = 30 * 24 * 60 * 60; // 30 days

let cachedSecret = '';
let warnedMissingSecret = false;

function getJwtSecret() {
  const envSecret = String(process.env.JWT_SECRET || '').trim();
  if (envSecret.length >= 16) {
    return envSecret;
  }
  if (!cachedSecret) {
    cachedSecret = crypto.randomBytes(32).toString('hex');
  }
  if (!warnedMissingSecret) {
    warnedMissingSecret = true;
    console.warn(
      '[SECURITY WARNING] JWT_SECRET is not set (or <16 chars) in environment! ' +
        'Using an ephemeral random secret for this process. Set JWT_SECRET in backend/.env or Render Environment for persistent sessions across restarts.',
    );
  }
  return cachedSecret;
}

function base64UrlEncode(input) {
  const buf = Buffer.isBuffer(input) ? input : Buffer.from(String(input), 'utf8');
  return buf.toString('base64').replace(/=/g, '').replace(/\+/g, '-').replace(/\//g, '_');
}

function base64UrlDecode(str) {
  const padded = String(str || '')
    .replace(/-/g, '+')
    .replace(/_/g, '/')
    .padEnd(Math.ceil(String(str || '').length / 4) * 4, '=');
  return Buffer.from(padded, 'base64').toString('utf8');
}

/**
 * Signs a standard RFC 7519 HS256 JWT.
 */
function signJwt(payload, { expiresInSeconds = DEFAULT_TOKEN_TTL_SECONDS } = {}) {
  const nowSec = Math.floor(Date.now() / 1000);
  const headerB64 = base64UrlEncode(JSON.stringify({ alg: 'HS256', typ: 'JWT' }));
  const bodyObj = {
    ...payload,
    iat: nowSec,
    exp: nowSec + Math.max(60, Number(expiresInSeconds) || DEFAULT_TOKEN_TTL_SECONDS),
  };
  const payloadB64 = base64UrlEncode(JSON.stringify(bodyObj));
  const signingInput = `${headerB64}.${payloadB64}`;
  const sig = crypto
    .createHmac('sha256', getJwtSecret())
    .update(signingInput)
    .digest();
  return `${signingInput}.${base64UrlEncode(sig)}`;
}

/**
 * Verifies an HS256 JWT using constant-time comparison and checks expiration.
 * Returns decoded payload or null.
 */
function verifyJwt(token) {
  const raw = String(token || '').trim();
  if (!raw) return null;
  const parts = raw.split('.');
  if (parts.length !== 3) return null;
  const [headerB64, payloadB64, sigB64] = parts;
  if (!headerB64 || !payloadB64 || !sigB64) return null;

  try {
    const header = JSON.parse(base64UrlDecode(headerB64));
    if (!header || header.alg !== 'HS256') return null;

    const expectedSig = crypto
      .createHmac('sha256', getJwtSecret())
      .update(`${headerB64}.${payloadB64}`)
      .digest();
    const expectedB64 = base64UrlEncode(expectedSig);

    const a = Buffer.from(sigB64, 'utf8');
    const b = Buffer.from(expectedB64, 'utf8');
    if (a.length !== b.length || !crypto.timingSafeEqual(a, b)) {
      return null;
    }

    const payload = JSON.parse(base64UrlDecode(payloadB64));
    if (!payload || typeof payload !== 'object') return null;

    const nowSec = Math.floor(Date.now() / 1000);
    if (typeof payload.exp === 'number' && payload.exp < nowSec) {
      return null;
    }
    return payload;
  } catch (_) {
    return null;
  }
}

function extractBearerToken(req) {
  const header = String(req.headers?.authorization || req.headers?.Authorization || '').trim();
  if (!header) return '';
  if (header.toLowerCase().startsWith('bearer ')) {
    return header.slice(7).trim();
  }
  return '';
}

/**
 * Lightweight in-memory IP rate limiter for login, register, and sensitive endpoints.
 */
function createRateLimiter({
  windowMs = 15 * 60 * 1000,
  maxRequests = 20,
  keyPrefix = 'rl',
  message = 'Тым көп сұраныс жіберілді. Біраз уақыттан кейін қайталаңыз.',
} = {}) {
  const buckets = new Map();

  return function rateLimitMiddleware(req, res, next) {
    const now = Date.now();
    const forwarded = String(req.headers?.['x-forwarded-for'] || '').split(',')[0].trim();
    const ip = forwarded || req.ip || req.socket?.remoteAddress || 'unknown';
    const key = `${keyPrefix}:${ip}`;

    // Periodic cleanup if bucket grows large
    if (buckets.size > 2000) {
      for (const [k, v] of buckets.entries()) {
        if (now > v.resetAt) buckets.delete(k);
      }
    }

    let entry = buckets.get(key);
    if (!entry || now > entry.resetAt) {
      entry = { count: 1, resetAt: now + windowMs };
      buckets.set(key, entry);
      return next();
    }

    entry.count += 1;
    if (entry.count > maxRequests) {
      const retryAfterSec = Math.max(1, Math.ceil((entry.resetAt - now) / 1000));
      res.setHeader('Retry-After', String(retryAfterSec));
      return res.status(429).json({
        success: false,
        code: 'RATE_LIMITED',
        message,
        error: message,
        retryAfterSeconds: retryAfterSec,
      });
    }
    return next();
  };
}

function createAuthMiddlewares({ findUserByIdentifierSql }) {
  async function requireAuth(req, res, next) {
    const token = extractBearerToken(req);
    if (!token) {
      return res.status(401).json({
        success: false,
        code: 'AUTH_REQUIRED',
        message: 'Авторизация токені қажет',
        error: 'Authorization Bearer token is required',
      });
    }

    const decoded = verifyJwt(token);
    if (!decoded || (!decoded.sub && !decoded.email)) {
      return res.status(401).json({
        success: false,
        code: 'INVALID_TOKEN',
        message: 'Сессия мерзімі аяқталды немесе токен жарамсыз',
        error: 'Invalid or expired JWT token',
      });
    }

    try {
      const user = await findUserByIdentifierSql({
        id: decoded.sub || '',
        email: decoded.email || '',
      });
      if (!user) {
        return res.status(401).json({
          success: false,
          code: 'USER_NOT_FOUND',
          message: 'Аккаунт табылмады',
          error: 'User not found for token',
        });
      }
      if (user.isBanned === true) {
        return res.status(403).json({
          success: false,
          code: 'USER_BANNED',
          isBanned: true,
          message: 'Сіздің аккаунтыңыз бұғатталған',
          error: 'User is banned',
        });
      }
      req.authUser = user;
      req.authTokenPayload = decoded;
      return next();
    } catch (err) {
      console.error('[Arigato JWT] Auth lookup failed:', err?.message || err);
      return res.status(500).json({
        success: false,
        code: 'AUTH_LOOKUP_FAILED',
        error: 'Internal auth error',
      });
    }
  }

  async function requireAdmin(req, res, next) {
    return requireAuth(req, res, () => {
      const role = String(req.authUser?.role || '').trim().toLowerCase();
      if (role !== 'admin') {
        return res.status(403).json({
          success: false,
          code: 'ADMIN_REQUIRED',
          message: 'Бұл бөлімге рұқсат жоқ',
          error: 'Admin role required',
        });
      }
      const allowedAdminEmail = String(process.env.ADMIN_EMAIL || '').trim().toLowerCase();
      const userEmail = String(req.authUser?.email || '').trim().toLowerCase();
      if (allowedAdminEmail && userEmail !== allowedAdminEmail) {
        return res.status(403).json({
          success: false,
          code: 'ADMIN_EMAIL_MISMATCH',
          message: 'Бұл бөлімге рұқсат жоқ',
          error: 'Admin email not permitted',
        });
      }
      return next();
    });
  }

  return {
    requireAuth,
    requireAdmin,
  };
}

module.exports = {
  signJwt,
  verifyJwt,
  extractBearerToken,
  createRateLimiter,
  createAuthMiddlewares,
};
