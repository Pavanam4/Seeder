const crypto = require('node:crypto');
const {
  applySecurityHeaders,
  getClientIp,
  checkRateLimit,
  timingSafeEqualStr,
  extractBearerToken,
  verifyFirebaseIdToken,
  getSupabaseAdminConfig,
} = require('./_security');

const MAX_VERIFY_ATTEMPTS = 5;

function isValidChallengeId(id) {
  return typeof id === 'string' && /^chl_[A-Za-z0-9_-]{12,80}$/.test(id);
}

async function sbFetch(path, options = {}) {
  const { restBase, key } = getSupabaseAdminConfig();
  return fetch(`${restBase}${path}`, {
    ...options,
    headers: {
      apikey: key,
      ...(key.startsWith('eyJ') ? { Authorization: `Bearer ${key}` } : {}),
      'Content-Type': 'application/json',
      ...(options.headers || {}),
    },
  });
}

module.exports = async (req, res) => {
  applySecurityHeaders(req, res, 'GET, POST, OPTIONS');
  if (req.method === 'OPTIONS') return res.status(200).end();

  const idToken = extractBearerToken(req);
  const verified = await verifyFirebaseIdToken(idToken);
  if (!verified) {
    return res.status(401).json({ success: false, error: 'Authentication required.' });
  }

  const action = String(req.query?.action || '').trim();
  const ip = getClientIp(req);

  // 1. Create a 6-digit login challenge (code NEVER appears in challengeId or response)
  if (action === 'create' && req.method === 'POST') {
    const rl = checkRateLimit(`chl_create:${verified.userId}:${ip}`, 8, 5 * 60_000);
    if (!rl.allowed) {
      res.setHeader('Retry-After', String(rl.retryAfterSec));
      return res.status(429).json({ success: false, error: 'Too many login verification requests.' });
    }

    const code = String(crypto.randomInt(100000, 1000000));
    const challengeId = `chl_${crypto.randomBytes(16).toString('base64url')}`;
    const deviceName = String(req.body?.deviceName || 'Web Browser').trim().slice(0, 80);
    const now = new Date();
    const expires = new Date(now.getTime() + 5 * 60 * 1000);

    try {
      const insertRes = await sbFetch('/seeder_login_challenges?on_conflict=id', {
        method: 'POST',
        headers: { Prefer: 'resolution=merge-duplicates,return=minimal' },
        body: JSON.stringify({
          id: challengeId,
          user_id: verified.userId,
          code,
          device_name: deviceName,
          status: 'pending',
          created_at: now.toISOString(),
          expires_at: expires.toISOString(),
        }),
      });
      if (!insertRes.ok) {
        return res.status(502).json({ success: false, error: 'Could not create challenge.' });
      }
      return res.status(200).json({ success: true, challengeId });
    } catch {
      return res.status(500).json({ success: false, error: 'Could not create challenge.' });
    }
  }

  // 2. Poll challenge status (never returns the 6-digit code to the browser!)
  if (action === 'status' && req.method === 'GET') {
    const challengeId = String(req.query?.challengeId || '').trim();
    if (!isValidChallengeId(challengeId)) {
      return res.status(400).json({ success: false, error: 'Invalid challengeId.' });
    }

    try {
      const getRes = await sbFetch(
        `/seeder_login_challenges?id=eq.${encodeURIComponent(challengeId)}&select=id,user_id,status,expires_at&limit=1`
      );
      const rows = getRes.ok ? await getRes.json().catch(() => []) : [];
      const row = Array.isArray(rows) && rows.length > 0 ? rows[0] : null;
      if (!row) return res.status(404).json({ success: false, status: 'pending' });
      if (!verified.alternateIds.has(String(row.user_id || ''))) {
        return res.status(403).json({ success: false, error: 'Forbidden.' });
      }

      let status = String(row.status || 'pending');
      if (status === 'pending' && row.expires_at && Date.parse(row.expires_at) < Date.now()) {
        status = 'expired';
      }
      return res.status(200).json({ success: true, status });
    } catch {
      return res.status(500).json({ success: false, status: 'pending' });
    }
  }

  // 3. Server-side 6-digit verification with brute-force rate limiting & single-use
  if (action === 'verify' && req.method === 'POST') {
    const challengeId = String(req.body?.challengeId || '').trim();
    const enteredCode = String(req.body?.code || '').trim();
    if (!isValidChallengeId(challengeId) || !/^\d{6}$/.test(enteredCode)) {
      return res.status(400).json({ success: false, error: 'Invalid verification code.' });
    }

    const rl = checkRateLimit(`chl_verify:${challengeId}`, MAX_VERIFY_ATTEMPTS, 5 * 60_000);
    if (!rl.allowed) {
      await sbFetch(`/seeder_login_challenges?id=eq.${encodeURIComponent(challengeId)}`, {
        method: 'PATCH',
        headers: { Prefer: 'return=minimal' },
        body: JSON.stringify({ status: 'denied' }),
      }).catch(() => {});
      return res.status(429).json({
        success: false,
        error: 'Too many failed attempts. Challenge locked.',
      });
    }

    try {
      const getRes = await sbFetch(
        `/seeder_login_challenges?id=eq.${encodeURIComponent(challengeId)}&select=*&limit=1`
      );
      const rows = getRes.ok ? await getRes.json().catch(() => []) : [];
      const row = Array.isArray(rows) && rows.length > 0 ? rows[0] : null;
      if (!row) {
        return res.status(404).json({ success: false, error: 'Challenge expired. Please try again.' });
      }
      if (!verified.alternateIds.has(String(row.user_id || ''))) {
        return res.status(403).json({ success: false, error: 'Forbidden.' });
      }
      if (row.status === 'denied') {
        return res.status(403).json({ success: false, error: 'Sign-in was denied from your phone.' });
      }
      if (row.status === 'approved') {
        return res.status(409).json({ success: false, error: 'Challenge code already used.' });
      }
      if (row.expires_at && Date.parse(row.expires_at) < Date.now()) {
        return res.status(410).json({ success: false, error: 'Code expired. Tap Resend code.' });
      }

      if (!timingSafeEqualStr(enteredCode, String(row.code || ''))) {
        return res.status(400).json({ success: false, error: 'Incorrect code. Check your Seeder mobile app.' });
      }

      await sbFetch(`/seeder_login_challenges?id=eq.${encodeURIComponent(challengeId)}`, {
        method: 'PATCH',
        headers: { Prefer: 'return=minimal' },
        body: JSON.stringify({ status: 'approved' }),
      });
      return res.status(200).json({ success: true });
    } catch {
      return res.status(500).json({ success: false, error: 'Could not verify code.' });
    }
  }

  return res.status(404).json({ success: false, error: 'Endpoint not found' });
};
