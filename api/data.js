const qrHandler = require('./_qr');
const challengeHandler = require('./_challenge');

// Authenticated Supabase Data Proxy (requires verified Firebase ID Token + ownership)
const {
  applySecurityHeaders,
  extractBearerToken,
  verifyFirebaseIdToken,
  getSupabaseAdminConfig,
  checkRateLimit,
  getClientIp,
} = require('./_security');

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

function ownsId(verified, targetUserId) {
  if (!targetUserId || typeof targetUserId !== 'string') return false;
  return verified.alternateIds.has(targetUserId.trim());
}

module.exports = async (req, res) => {
  const scope = String(req.query?.scope || '').trim();
  if (scope === 'qr') return qrHandler(req, res);
  if (scope === 'challenge') return challengeHandler(req, res);

  applySecurityHeaders(req, res, 'GET, POST, OPTIONS');
  if (req.method === 'OPTIONS') return res.status(200).end();

  const idToken = extractBearerToken(req);
  const verified = await verifyFirebaseIdToken(idToken);
  if (!verified) {
    return res.status(401).json({ success: false, error: 'Authentication required.' });
  }

  const ip = getClientIp(req);
  const rl = checkRateLimit(`data:${verified.userId}:${ip}`, 120, 60_000);
  if (!rl.allowed) {
    res.setHeader('Retry-After', String(rl.retryAfterSec));
    return res.status(429).json({ success: false, error: 'Too many requests.' });
  }

  const action = String(req.query?.action || '').trim();
  const body = req.body && typeof req.body === 'object' ? req.body : {};

  try {
    // -------------------------------------------------------------------------
    // seeder_users
    // -------------------------------------------------------------------------
    if (action === 'fetchUser' && req.method === 'GET') {
      const userId = String(req.query?.userId || verified.userId).trim();
      if (!ownsId(verified, userId)) {
        return res.status(403).json({ success: false, error: 'Forbidden.' });
      }
      const r = await sbFetch(
        `/seeder_users?id=eq.${encodeURIComponent(userId)}&select=*&limit=1`
      );
      if (!r.ok) return res.status(r.status).json({ success: false });
      const rows = await r.json().catch(() => []);
      return res.status(200).json({
        success: true,
        data: Array.isArray(rows) && rows.length > 0 ? rows[0] : null,
      });
    }

    if (action === 'upsertUser' && req.method === 'POST') {
      const userId = String(body.userId || verified.userId).trim();
      if (!ownsId(verified, userId)) {
        return res.status(403).json({ success: false, error: 'Forbidden.' });
      }
      const payload = body.payload && typeof body.payload === 'object' ? { ...body.payload } : {};
      payload.id = userId;
      payload.updated_at = new Date().toISOString();
      const r = await sbFetch('/seeder_users?on_conflict=id', {
        method: 'POST',
        headers: { Prefer: 'resolution=merge-duplicates,return=minimal' },
        body: JSON.stringify(payload),
      });
      return res.status(r.ok ? 200 : r.status).json({ success: r.ok });
    }

    // -------------------------------------------------------------------------
    // seeder_sessions
    // -------------------------------------------------------------------------
    if (action === 'upsertSession' && req.method === 'POST') {
      const payload = body.payload && typeof body.payload === 'object' ? { ...body.payload } : {};
      const userId = String(payload.user_id || verified.userId).trim();
      if (!ownsId(verified, userId) || !payload.id) {
        return res.status(403).json({ success: false, error: 'Forbidden.' });
      }
      payload.user_id = userId;
      const r = await sbFetch('/seeder_sessions?on_conflict=id', {
        method: 'POST',
        headers: { Prefer: 'resolution=merge-duplicates,return=minimal' },
        body: JSON.stringify(payload),
      });
      return res.status(r.ok ? 200 : r.status).json({ success: r.ok });
    }

    if (action === 'fetchSession' && req.method === 'GET') {
      const sessionId = String(req.query?.sessionId || '').trim();
      if (!sessionId) return res.status(400).json({ success: false });
      const r = await sbFetch(
        `/seeder_sessions?id=eq.${encodeURIComponent(sessionId)}&select=*&limit=1`
      );
      if (!r.ok) return res.status(r.status).json({ success: false });
      const rows = await r.json().catch(() => []);
      const row = Array.isArray(rows) && rows.length > 0 ? rows[0] : null;
      if (row && !ownsId(verified, String(row.user_id || ''))) {
        return res.status(403).json({ success: false, error: 'Forbidden.' });
      }
      return res.status(200).json({ success: true, data: row });
    }

    if (action === 'fetchUserSessions' && req.method === 'GET') {
      const userId = String(req.query?.userId || verified.userId).trim();
      if (!ownsId(verified, userId)) {
        return res.status(403).json({ success: false, error: 'Forbidden.' });
      }
      const activeMobileOnly = req.query?.activeMobileOnly === '1';
      const filter = activeMobileOnly
        ? `/seeder_sessions?user_id=eq.${encodeURIComponent(userId)}&status=eq.active&platform=in.(android,ios)&select=*`
        : `/seeder_sessions?user_id=eq.${encodeURIComponent(userId)}&select=*&order=last_active.desc`;
      const r = await sbFetch(filter);
      if (!r.ok) return res.status(r.status).json({ success: false, data: [] });
      const rows = await r.json().catch(() => []);
      return res.status(200).json({ success: true, data: Array.isArray(rows) ? rows : [] });
    }

    if (action === 'revokeSession' && req.method === 'POST') {
      const sessionId = String(body.sessionId || '').trim();
      if (!sessionId) return res.status(400).json({ success: false });
      const checkRes = await sbFetch(
        `/seeder_sessions?id=eq.${encodeURIComponent(sessionId)}&select=id,user_id&limit=1`
      );
      const rows = checkRes.ok ? await checkRes.json().catch(() => []) : [];
      const row = Array.isArray(rows) && rows.length > 0 ? rows[0] : null;
      if (!row) return res.status(404).json({ success: false });
      if (!ownsId(verified, String(row.user_id || ''))) {
        return res.status(403).json({ success: false, error: 'Forbidden.' });
      }
      const r = await sbFetch(`/seeder_sessions?id=eq.${encodeURIComponent(sessionId)}`, {
        method: 'PATCH',
        headers: { Prefer: 'return=minimal' },
        body: JSON.stringify({ status: 'revoked', revoked_at: new Date().toISOString() }),
      });
      return res.status(r.ok ? 200 : r.status).json({ success: r.ok });
    }

    // -------------------------------------------------------------------------
    // seeder_device_bindings
    // -------------------------------------------------------------------------
    if (action === 'upsertDeviceBinding' && req.method === 'POST') {
      const payload = body.payload && typeof body.payload === 'object' ? { ...body.payload } : {};
      const userId = String(payload.user_id || verified.userId).trim();
      if (!ownsId(verified, userId) || !payload.device_id) {
        return res.status(403).json({ success: false, error: 'Forbidden.' });
      }
      payload.user_id = userId;
      payload.updated_at = new Date().toISOString();
      const r = await sbFetch('/seeder_device_bindings?on_conflict=device_id', {
        method: 'POST',
        headers: { Prefer: 'resolution=merge-duplicates,return=minimal' },
        body: JSON.stringify(payload),
      });
      return res.status(r.ok ? 200 : r.status).json({ success: r.ok });
    }

    if (action === 'fetchDeviceBinding' && req.method === 'GET') {
      const deviceId = String(req.query?.deviceId || '').trim();
      if (!deviceId) return res.status(400).json({ success: false });
      const r = await sbFetch(
        `/seeder_device_bindings?device_id=eq.${encodeURIComponent(deviceId)}&select=*&limit=1`
      );
      if (!r.ok) return res.status(r.status).json({ success: false });
      const rows = await r.json().catch(() => []);
      const row = Array.isArray(rows) && rows.length > 0 ? rows[0] : null;
      if (row && !ownsId(verified, String(row.user_id || ''))) {
        return res.status(403).json({ success: false, error: 'Forbidden.' });
      }
      return res.status(200).json({ success: true, data: row });
    }

    if (action === 'deactivateDeviceBinding' && req.method === 'POST') {
      const deviceId = String(body.deviceId || '').trim();
      if (!deviceId) return res.status(400).json({ success: false });
      const checkRes = await sbFetch(
        `/seeder_device_bindings?device_id=eq.${encodeURIComponent(deviceId)}&select=device_id,user_id&limit=1`
      );
      const rows = checkRes.ok ? await checkRes.json().catch(() => []) : [];
      const row = Array.isArray(rows) && rows.length > 0 ? rows[0] : null;
      if (!row) return res.status(404).json({ success: false });
      if (!ownsId(verified, String(row.user_id || ''))) {
        return res.status(403).json({ success: false, error: 'Forbidden.' });
      }
      const r = await sbFetch(
        `/seeder_device_bindings?device_id=eq.${encodeURIComponent(deviceId)}`,
        {
          method: 'PATCH',
          headers: { Prefer: 'return=minimal' },
          body: JSON.stringify({ active: false, updated_at: new Date().toISOString() }),
        }
      );
      return res.status(r.ok ? 200 : r.status).json({ success: r.ok });
    }

    // -------------------------------------------------------------------------
    // seeder_login_challenges
    // -------------------------------------------------------------------------
    if (action === 'fetchLoginChallenge' && req.method === 'GET') {
      const challengeId = String(req.query?.challengeId || '').trim();
      if (!challengeId) return res.status(400).json({ success: false });
      const r = await sbFetch(
        `/seeder_login_challenges?id=eq.${encodeURIComponent(challengeId)}&select=id,user_id,status,device_name,created_at,expires_at&limit=1`
      );
      if (!r.ok) return res.status(r.status).json({ success: false });
      const rows = await r.json().catch(() => []);
      const row = Array.isArray(rows) && rows.length > 0 ? rows[0] : null;
      if (row && !ownsId(verified, String(row.user_id || ''))) {
        return res.status(403).json({ success: false, error: 'Forbidden.' });
      }
      return res.status(200).json({ success: true, data: row });
    }

    if (action === 'fetchPendingLoginChallenges' && req.method === 'GET') {
      const userId = String(req.query?.userId || verified.userId).trim();
      if (!ownsId(verified, userId)) {
        return res.status(403).json({ success: false, error: 'Forbidden.' });
      }
      const r = await sbFetch(
        `/seeder_login_challenges?user_id=eq.${encodeURIComponent(userId)}&status=eq.pending&select=*&order=created_at.desc&limit=10`
      );
      if (!r.ok) return res.status(r.status).json({ success: false, data: [] });
      const rows = await r.json().catch(() => []);
      return res.status(200).json({ success: true, data: Array.isArray(rows) ? rows : [] });
    }

    if (action === 'updateLoginChallengeStatus' && req.method === 'POST') {
      const challengeId = String(body.challengeId || '').trim();
      const status = String(body.status || '').trim();
      if (!challengeId || !['approved', 'denied', 'expired'].includes(status)) {
        return res.status(400).json({ success: false });
      }
      const checkRes = await sbFetch(
        `/seeder_login_challenges?id=eq.${encodeURIComponent(challengeId)}&select=id,user_id&limit=1`
      );
      const rows = checkRes.ok ? await checkRes.json().catch(() => []) : [];
      const row = Array.isArray(rows) && rows.length > 0 ? rows[0] : null;
      if (!row) return res.status(404).json({ success: false });
      if (!ownsId(verified, String(row.user_id || ''))) {
        return res.status(403).json({ success: false, error: 'Forbidden.' });
      }
      const r = await sbFetch(
        `/seeder_login_challenges?id=eq.${encodeURIComponent(challengeId)}`,
        {
          method: 'PATCH',
          headers: { Prefer: 'return=minimal' },
          body: JSON.stringify({ status }),
        }
      );
      return res.status(r.ok ? 200 : r.status).json({ success: r.ok });
    }

    return res.status(404).json({ success: false, error: 'Action not found' });
  } catch {
    return res.status(500).json({ success: false, error: 'Internal proxy error' });
  }
};
