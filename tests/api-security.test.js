const test = require('node:test');
const assert = require('node:assert/strict');
const authHandler = require('../api/auth');
const syncHandler = require('../api/sync');
const qrHandler = require('../api/_qr');
const challengeHandler = require('../api/_challenge');
const dataHandler = require('../api/data');
const {
  applySecurityHeaders,
  checkRateLimit,
  timingSafeEqualStr,
  verifyFirebaseIdToken,
  issueSignedSessionToken,
  verifyRequestAuth,
} = require('../api/_security');

function createMockRes() {
  const headers = {};
  return {
    statusCode: 200,
    headers,
    body: null,
    setHeader(k, v) {
      headers[String(k).toLowerCase()] = v;
    },
    status(code) {
      this.statusCode = code;
      return this;
    },
    json(payload) {
      this.body = payload;
      return this;
    },
    end() {
      return this;
    },
  };
}

test('CORS allows only trusted origins and sets security headers', () => {
  const evilRes = createMockRes();
  applySecurityHeaders({ headers: { origin: 'https://evil.example' } }, evilRes);
  assert.equal(evilRes.headers['access-control-allow-origin'], undefined);
  assert.equal(evilRes.headers['x-content-type-options'], 'nosniff');
  assert.equal(evilRes.headers['x-frame-options'], 'DENY');

  const goodRes = createMockRes();
  applySecurityHeaders({ headers: { origin: 'https://seeder-07.vercel.app' } }, goodRes);
  assert.equal(goodRes.headers['access-control-allow-origin'], 'https://seeder-07.vercel.app');
});

test('Rate limiter enforces max requests within window', () => {
  const key = `test_rl_${Date.now()}_${Math.random()}`;
  for (let i = 0; i < 3; i++) {
    assert.equal(checkRateLimit(key, 3, 60_000).allowed, true);
  }
  const blocked = checkRateLimit(key, 3, 60_000);
  assert.equal(blocked.allowed, false);
  assert.ok(blocked.retryAfterSec >= 1);
});

test('timingSafeEqualStr compares strings accurately', () => {
  assert.equal(timingSafeEqualStr('123456', '123456'), true);
  assert.equal(timingSafeEqualStr('123456', '654321'), false);
  assert.equal(timingSafeEqualStr('short', 'much-longer-string'), false);
});

test('verifyFirebaseIdToken rejects malformed or unsigned tokens', async () => {
  assert.equal(await verifyFirebaseIdToken(null), null);
  assert.equal(await verifyFirebaseIdToken('not-a-jwt'), null);
  const fakeHeader = Buffer.from(JSON.stringify({ alg: 'none', kid: '1' })).toString('base64url');
  const fakePayload = Buffer.from(JSON.stringify({ aud: 'playmusic-1bcca', sub: 'u1' })).toString('base64url');
  assert.equal(await verifyFirebaseIdToken(`${fakeHeader}.${fakePayload}.sig`), null);
});

test('send-otp does not leak OTP in response and verify-otp rejects 123456 backdoor', async () => {
  const phone = `+1555${String(Math.floor(1000000 + Math.random() * 8999999))}`;
  const sendRes = createMockRes();
  await authHandler(
    { method: 'POST', query: { action: 'send-otp' }, headers: {}, body: { phoneNumber: phone } },
    sendRes
  );
  assert.equal(sendRes.statusCode, 200);
  assert.equal(sendRes.body.success, true);
  assert.equal(sendRes.body.otp, undefined);

  const verifyRes = createMockRes();
  await authHandler(
    {
      method: 'POST',
      query: { action: 'verify-otp' },
      headers: {},
      body: { phoneNumber: phone, code: '123456' },
    },
    verifyRes
  );
  assert.equal(verifyRes.statusCode, 400);
  assert.equal(verifyRes.body.success, false);
});

test('Unauthenticated requests to /api/sync, /api/auth?action=google, /api/challenge, and /api/qr?action=approve are rejected with 401', async () => {
  const syncGetRes = createMockRes();
  await syncHandler({ method: 'GET', query: { userId: 'google:victim@example.com' }, headers: {} }, syncGetRes);
  assert.equal(syncGetRes.statusCode, 401);

  const syncPostRes = createMockRes();
  await syncHandler({ method: 'POST', query: {}, headers: {}, body: { userId: 'google:victim@example.com', playlists: [] } }, syncPostRes);
  assert.equal(syncPostRes.statusCode, 401);

  const googleRes = createMockRes();
  await authHandler({ method: 'POST', query: { action: 'google' }, headers: {}, body: { email: 'victim@example.com' } }, googleRes);
  assert.equal(googleRes.statusCode, 401);

  const pushRes = createMockRes();
  await authHandler({ method: 'POST', query: { action: 'send-login-push' }, headers: {}, body: { challengeId: 'c1', code: '111111', fcmTokens: ['t1'] } }, pushRes);
  assert.equal(pushRes.statusCode, 401);

  const chlRes = createMockRes();
  await challengeHandler({ method: 'POST', query: { action: 'create' }, headers: {}, body: {} }, chlRes);
  assert.equal(chlRes.statusCode, 401);

  const qrApproveRes = createMockRes();
  await qrHandler({ method: 'POST', query: { action: 'approve' }, headers: {}, body: { sessionId: 'qr_abcdefghijklmnop' } }, qrApproveRes);
  assert.equal(qrApproveRes.statusCode, 401);

  const dataRes = createMockRes();
  await dataHandler({ method: 'GET', query: { action: 'fetchUser', userId: 'google:victim@example.com' }, headers: {} }, dataRes);
  assert.equal(dataRes.statusCode, 401);
});

test('issueSignedSessionToken and verifyRequestAuth authenticate valid QR web tokens and reject tampered ones', async () => {
  const token = issueSignedSessionToken('google:test@example.com');
  assert.ok(token.startsWith('seeder_st.'));
  const verified = await verifyRequestAuth(token);
  assert.ok(verified);
  assert.equal(verified.userId, 'google:test@example.com');
  assert.equal(await verifyRequestAuth(`${token}tampered`), null);
});
