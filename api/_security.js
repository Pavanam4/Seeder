const crypto = require('node:crypto');

const FIREBASE_PROJECT_ID = process.env.FIREBASE_PROJECT_ID || 'playmusic-1bcca';
const FIREBASE_CERTS_URL =
  'https://www.googleapis.com/robot/v1/metadata/x509/securetoken@system.gserviceaccount.com';
const SESSION_TOKEN_TTL_MS = 30 * 24 * 60 * 60 * 1000;
const FALLBACK_SESSION_SECRET = crypto.randomBytes(32).toString('hex');

function getSessionHmacSecret() {
  return process.env.AUTH_SESSION_SECRET || FALLBACK_SESSION_SECRET;
}

function issueSignedSessionToken(userId, extra = {}) {
  const cleanId = String(userId || '').trim();
  if (!cleanId) return '';
  const now = Date.now();
  const payload = Buffer.from(
    JSON.stringify({
      sub: cleanId,
      iat: now,
      exp: now + SESSION_TOKEN_TTL_MS,
      ...extra,
    }),
    'utf8'
  ).toString('base64url');
  const sig = crypto
    .createHmac('sha256', getSessionHmacSecret())
    .update(payload)
    .digest('base64url');
  return `seeder_st.${payload}.${sig}`;
}

function verifySignedSessionToken(token) {
  if (!token || typeof token !== 'string') return null;
  const trimmed = token.trim();
  if (!trimmed.startsWith('seeder_st.')) return null;
  const parts = trimmed.split('.');
  if (parts.length !== 3) return null;
  const [, payloadB64, sigB64] = parts;
  if (!payloadB64 || !sigB64) return null;

  const expectedSig = crypto
    .createHmac('sha256', getSessionHmacSecret())
    .update(payloadB64)
    .digest('base64url');
  if (!timingSafeEqualStr(sigB64, expectedSig)) return null;

  let payload;
  try {
    payload = decodeJwtPart(payloadB64);
  } catch {
    return null;
  }
  const userId = typeof payload?.sub === 'string' ? payload.sub.trim() : '';
  if (!userId || userId.length > 200) return null;
  if (typeof payload?.exp !== 'number' || payload.exp <= Date.now()) return null;

  const email = userId.startsWith('google:') ? userId.slice(7) : '';
  return {
    uid: userId,
    userId,
    alternateIds: new Set([userId]),
    email,
    emailVerified: Boolean(email),
    phoneNumber: userId.startsWith('phone:') ? userId.slice(6) : '',
    name: email ? email.split('@')[0] : 'Seeder Listener',
    picture: '',
    provider: userId.startsWith('google:') ? 'google' : userId.startsWith('phone:') ? 'phone' : 'email',
  };
}

async function verifyRequestAuth(token) {
  const fb = await verifyFirebaseIdToken(token);
  if (fb) return fb;
  return verifySignedSessionToken(token);
}

const DEFAULT_ALLOWED_ORIGINS = new Set([
  'https://seeder-07.vercel.app',
  'https://seeder-play.vercel.app',
  'http://localhost:5173',
  'http://127.0.0.1:5173',
  'http://localhost:4173',
  'http://localhost:3000',
  'http://localhost:8000',
]);

if (process.env.VERCEL_URL) {
  DEFAULT_ALLOWED_ORIGINS.add(`https://${process.env.VERCEL_URL}`);
}
if (process.env.ALLOWED_ORIGINS) {
  for (const o of process.env.ALLOWED_ORIGINS.split(',')) {
    const clean = o.trim();
    if (clean) DEFAULT_ALLOWED_ORIGINS.add(clean);
  }
}

function applySecurityHeaders(req, res, methods = 'GET, POST, OPTIONS') {
  const origin = String(req.headers?.origin || '').trim();
  if (origin && DEFAULT_ALLOWED_ORIGINS.has(origin)) {
    res.setHeader('Access-Control-Allow-Origin', origin);
    res.setHeader('Vary', 'Origin');
  }
  res.setHeader('Access-Control-Allow-Methods', methods);
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type, Authorization, X-Firebase-Token');
  res.setHeader('X-Content-Type-Options', 'nosniff');
  res.setHeader('X-Frame-Options', 'DENY');
  res.setHeader('Referrer-Policy', 'no-referrer');
  res.setHeader('Cache-Control', 'no-store');
}

function getClientIp(req) {
  const xff = String(req.headers?.['x-forwarded-for'] || '');
  if (xff) {
    const first = xff.split(',')[0].trim();
    if (first) return first;
  }
  return String(req.socket?.remoteAddress || 'unknown');
}

const rateBuckets = new Map();

function checkRateLimit(key, maxRequests = 10, windowMs = 60_000) {
  const now = Date.now();
  if (rateBuckets.size > 5000) {
    for (const [k, entry] of rateBuckets.entries()) {
      if (now - entry.windowStart > windowMs) rateBuckets.delete(k);
    }
  }
  const existing = rateBuckets.get(key);
  if (!existing || now - existing.windowStart > windowMs) {
    rateBuckets.set(key, { count: 1, windowStart: now });
    return { allowed: true, retryAfterSec: 0 };
  }
  if (existing.count >= maxRequests) {
    const retryAfterSec = Math.max(1, Math.ceil((existing.windowStart + windowMs - now) / 1000));
    return { allowed: false, retryAfterSec };
  }
  existing.count += 1;
  return { allowed: true, retryAfterSec: 0 };
}

function timingSafeEqualStr(a, b) {
  const hashA = crypto.createHash('sha256').update(String(a || '')).digest();
  const hashB = crypto.createHash('sha256').update(String(b || '')).digest();
  return crypto.timingSafeEqual(hashA, hashB);
}

function extractBearerToken(req) {
  const auth = String(req.headers?.authorization || '').trim();
  if (auth.toLowerCase().startsWith('bearer ')) {
    return auth.slice(7).trim();
  }
  const custom = String(req.headers?.['x-firebase-token'] || '').trim();
  return custom;
}

let cachedCerts = null;
let certsExpiresAt = 0;

async function getFirebasePublicCerts() {
  const now = Date.now();
  if (cachedCerts && now < certsExpiresAt) {
    return cachedCerts;
  }
  const res = await fetch(FIREBASE_CERTS_URL, { signal: AbortSignal.timeout(5000) });
  if (!res.ok) {
    throw new Error(`Failed to fetch Firebase certs: HTTP ${res.status}`);
  }
  const cc = String(res.headers.get('cache-control') || '');
  const maxAgeMatch = cc.match(/max-age=(\d+)/i);
  const maxAgeMs = maxAgeMatch ? Number(maxAgeMatch[1]) * 1000 : 3600_000;
  cachedCerts = await res.json();
  certsExpiresAt = now + Math.max(60_000, maxAgeMs);
  return cachedCerts;
}

function decodeJwtPart(b64u) {
  const b64 = b64u.replace(/-/g, '+').replace(/_/g, '/');
  const pad = b64.length % 4 === 0 ? '' : '='.repeat(4 - (b64.length % 4));
  return JSON.parse(Buffer.from(b64 + pad, 'base64').toString('utf8'));
}

/**
 * Verifies a Firebase Auth ID Token (RS256) against Google's public x509 certs.
 * Returns canonical user identity `{ uid, userId, email, phoneNumber, name, picture, provider }`
 * or null if invalid/expired.
 */
async function verifyFirebaseIdToken(idToken) {
  if (!idToken || typeof idToken !== 'string') return null;
  const parts = idToken.trim().split('.');
  if (parts.length !== 3) return null;

  let header;
  let payload;
  try {
    header = decodeJwtPart(parts[0]);
    payload = decodeJwtPart(parts[1]);
  } catch {
    return null;
  }

  if (header?.alg !== 'RS256' || !header?.kid) return null;

  const nowSec = Math.floor(Date.now() / 1000);
  if (payload?.aud !== FIREBASE_PROJECT_ID) return null;
  if (payload?.iss !== `https://securetoken.google.com/${FIREBASE_PROJECT_ID}`) return null;
  if (typeof payload?.sub !== 'string' || !payload.sub || payload.sub.length > 128) return null;
  if (typeof payload?.exp !== 'number' || payload.exp <= nowSec) return null;
  if (typeof payload?.iat !== 'number' || payload.iat > nowSec + 300) return null;

  let certs;
  try {
    certs = await getFirebasePublicCerts();
  } catch {
    return null;
  }
  const certPem = certs?.[header.kid];
  if (!certPem) return null;

  try {
    const verifier = crypto.createVerify('RSA-SHA256');
    verifier.update(`${parts[0]}.${parts[1]}`);
    const sigB64 = parts[2].replace(/-/g, '+').replace(/_/g, '/');
    const pad = sigB64.length % 4 === 0 ? '' : '='.repeat(4 - (sigB64.length % 4));
    const sigBuf = Buffer.from(sigB64 + pad, 'base64');
    if (!verifier.verify(certPem, sigBuf)) return null;
  } catch {
    return null;
  }

  const email = typeof payload.email === 'string' ? payload.email.trim().toLowerCase() : '';
  const phone = typeof payload.phone_number === 'string' ? payload.phone_number.trim() : '';
  const uid = payload.sub;
  const canonicalUserId = email
    ? `google:${email}`
    : phone
      ? `phone:${phone}`
      : `uid:${uid}`;

  const signInProvider = payload?.firebase?.sign_in_provider || 'firebase';
  return {
    uid,
    userId: canonicalUserId,
    alternateIds: new Set([canonicalUserId, `uid:${uid}`, uid].filter(Boolean)),
    email,
    emailVerified: payload.email_verified === true,
    phoneNumber: phone,
    name: typeof payload.name === 'string' && payload.name.trim()
      ? payload.name.trim()
      : email
        ? email.split('@')[0]
        : 'Seeder Listener',
    picture: typeof payload.picture === 'string' ? payload.picture : '',
    provider: signInProvider === 'google.com' ? 'google' : signInProvider === 'phone' ? 'phone' : 'email',
  };
}

function getSupabaseAdminConfig() {
  const url = process.env.SUPABASE_URL || 'https://olpgzrwgelpimbkskosh.supabase.co';
  const key =
    process.env.SUPABASE_SERVICE_ROLE_KEY ||
    process.env.SUPABASE_ANON_KEY ||
    'sb_publishable_DbOqnKkktGFd7WzIdRBuqw_OAQc9WqZ';
  return {
    restBase: `${url.replace(/\/$/, '')}/rest/v1`,
    key,
    hasServiceRole: Boolean(process.env.SUPABASE_SERVICE_ROLE_KEY),
  };
}

module.exports = {
  FIREBASE_PROJECT_ID,
  applySecurityHeaders,
  getClientIp,
  checkRateLimit,
  timingSafeEqualStr,
  extractBearerToken,
  verifyFirebaseIdToken,
  issueSignedSessionToken,
  verifySignedSessionToken,
  verifyRequestAuth,
  getSupabaseAdminConfig,
};
