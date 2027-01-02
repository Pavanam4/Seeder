const crypto = require('node:crypto');
const {
  applySecurityHeaders,
  getClientIp,
  checkRateLimit,
  timingSafeEqualStr,
  extractBearerToken,
  verifyFirebaseIdToken,
  issueSignedSessionToken,
} = require('./_security');

const QR_RTDB_BASE =
  'https://playmusic-1bcca-default-rtdb.asia-southeast1.firebasedatabase.app/seeder_qr_sessions';

function sha256Hex(val) {
  return crypto.createHash('sha256').update(String(val || '')).digest('hex');
}

function isValidSessionId(id) {
  return typeof id === 'string' && /^qr_[A-Za-z0-9_-]{16,80}$/.test(id);
}

module.exports = async (req, res) => {
  applySecurityHeaders(req, res, 'GET, POST, OPTIONS');
  if (req.method === 'OPTIONS') return res.status(200).end();

  const action = String(req.query?.action || '').trim();
  const ip = getClientIp(req);

  // 1. Create a cryptographically random QR session with a pollSecret
  if (action === 'create' && req.method === 'POST') {
    const rl = checkRateLimit(`qr_create:${ip}`, 15, 5 * 60_000);
    if (!rl.allowed) {
      res.setHeader('Retry-After', String(rl.retryAfterSec));
      return res.status(429).json({ success: false, error: 'Too many QR requests. Try again shortly.' });
    }

    const sessionId = `qr_${crypto.randomBytes(18).toString('base64url')}`;
    const pollSecret = crypto.randomBytes(24).toString('base64url');
    const origin = String(req.headers?.origin || 'https://seeder-07.vercel.app');
    const qrUrl = `${origin}/auth/qr?session=${sessionId}`;
    const now = new Date();
    const expires = new Date(now.getTime() + 5 * 60 * 1000);

    try {
      const rtdbRes = await fetch(`${QR_RTDB_BASE}/${encodeURIComponent(sessionId)}.json`, {
        method: 'PUT',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          status: 'pending',
          pollSecretHash: sha256Hex(pollSecret),
          origin,
          createdAt: now.toISOString(),
          expiresAt: expires.toISOString(),
        }),
      });
      if (!rtdbRes.ok) {
        return res.status(502).json({ success: false, error: 'Could not create QR session.' });
      }
      return res.status(200).json({ success: true, sessionId, pollSecret, qrUrl });
    } catch {
      return res.status(500).json({ success: false, error: 'Network error creating QR session.' });
    }
  }

  // 2. Approve a pending QR session (requires verified Firebase ID token!)
  if (action === 'approve' && req.method === 'POST') {
    const rl = checkRateLimit(`qr_approve:${ip}`, 20, 5 * 60_000);
    if (!rl.allowed) {
      res.setHeader('Retry-After', String(rl.retryAfterSec));
      return res.status(429).json({ success: false, error: 'Too many approval attempts.' });
    }

    const idToken = extractBearerToken(req);
    const verified = await verifyFirebaseIdToken(idToken);
    if (!verified) {
      return res.status(401).json({ success: false, error: 'Authentication required to approve QR login.' });
    }

    const sessionId = String(req.body?.sessionId || '').trim();
    if (!isValidSessionId(sessionId)) {
      return res.status(400).json({ success: false, error: 'Invalid QR session ID.' });
    }

    try {
      const getRes = await fetch(`${QR_RTDB_BASE}/${encodeURIComponent(sessionId)}.json`);
      const existing = getRes.ok ? await getRes.json().catch(() => null) : null;
      if (!existing || typeof existing !== 'object') {
        return res.status(404).json({ success: false, error: 'QR session not found.' });
      }
      if (existing.status !== 'pending') {
        return res.status(409).json({ success: false, error: 'QR session already used or closed.' });
      }
      if (existing.expiresAt && Date.parse(existing.expiresAt) < Date.now()) {
        return res.status(410).json({ success: false, error: 'QR code expired. Refresh on PC.' });
      }

      const patchRes = await fetch(`${QR_RTDB_BASE}/${encodeURIComponent(sessionId)}.json`, {
        method: 'PATCH',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          status: 'approved',
          userId: verified.userId,
          email: verified.email,
          name: verified.name,
          photoUrl: verified.picture,
          approvedAt: new Date().toISOString(),
        }),
      });
      if (!patchRes.ok) {
        return res.status(502).json({ success: false, error: 'Could not approve QR session.' });
      }
      return res.status(200).json({ success: true });
    } catch {
      return res.status(500).json({ success: false, error: 'Could not approve QR session.' });
    }
  }

  // 3. Poll & atomically consume an approved QR session (requires pollSecret!)
  if (action === 'poll' && req.method === 'GET') {
    const sessionId = String(req.query?.sessionId || '').trim();
    const pollSecret = String(req.query?.pollSecret || '').trim();
    if (!isValidSessionId(sessionId) || !pollSecret) {
      return res.status(400).json({ success: false, status: 'pending', error: 'Invalid poll parameters.' });
    }

    try {
      const getRes = await fetch(`${QR_RTDB_BASE}/${encodeURIComponent(sessionId)}.json`);
      const data = getRes.ok ? await getRes.json().catch(() => null) : null;
      if (!data || typeof data !== 'object') {
        return res.status(200).json({ success: false, status: 'pending' });
      }

      if (data.pollSecretHash && !timingSafeEqualStr(sha256Hex(pollSecret), data.pollSecretHash)) {
        return res.status(403).json({ success: false, error: 'Unauthorized QR poll.' });
      }

      if (data.status === 'consumed') {
        return res.status(200).json({ success: true, status: 'expired' });
      }
      if (data.status === 'pending' && data.expiresAt && Date.parse(data.expiresAt) < Date.now()) {
        return res.status(200).json({ success: true, status: 'expired' });
      }

      if (data.status === 'approved') {
        // One-time atomic consumption so this QR session cannot be replayed
        await fetch(`${QR_RTDB_BASE}/${encodeURIComponent(sessionId)}.json`, {
          method: 'PATCH',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            status: 'consumed',
            consumedAt: new Date().toISOString(),
          }),
        }).catch(() => {});

        const userId = String(data.userId || '');
        const sessionToken = issueSignedSessionToken(userId);
        return res.status(200).json({
          success: true,
          status: 'approved',
          ...(sessionToken ? { sessionToken } : {}),
          user: {
            id: userId,
            displayName: String(data.name || 'Seeder Listener'),
            email: String(data.email || '') || undefined,
            photoUrl: String(data.photoUrl || '') || undefined,
            provider: 'google',
            createdAt: new Date().toISOString(),
          },
        });
      }

      return res.status(200).json({ success: true, status: 'pending' });
    } catch {
      return res.status(500).json({ success: false, status: 'pending' });
    }
  }

  return res.status(404).json({ success: false, error: 'Endpoint not found' });
};
