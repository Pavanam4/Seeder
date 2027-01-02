const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const { buildOtpEmailTemplate } = require('./email-templates');
const {
  applySecurityHeaders,
  getClientIp,
  checkRateLimit,
  timingSafeEqualStr,
  extractBearerToken,
  verifyFirebaseIdToken,
} = require('./_security');

const SESSION_HMAC_SECRET =
  process.env.AUTH_SESSION_SECRET || crypto.randomBytes(32).toString('hex');

function issueSignedSessionToken(userId) {
  const payload = Buffer.from(
    JSON.stringify({ sub: userId, iat: Date.now() }),
    'utf8'
  ).toString('base64url');
  const sig = crypto
    .createHmac('sha256', SESSION_HMAC_SECRET)
    .update(payload)
    .digest('base64url');
  return `${payload}.${sig}`;
}

let nodemailer = null;
try {
  nodemailer = require('nodemailer');
} catch {
  try {
    nodemailer = require(path.resolve(__dirname, '../frontend/node_modules/nodemailer'));
  } catch {}
}

async function sendSeederMail({ to, subject, html, text }) {
  const gmailUser = process.env.GMAIL_USER || process.env.SMTP_USER || process.env.EMAIL_USER;
  const gmailPass = process.env.GMAIL_APP_PASSWORD || process.env.SMTP_PASS || process.env.EMAIL_PASS;

  if (nodemailer && gmailUser && gmailPass) {
    try {
      const cleanPass = String(gmailPass).replace(/\s+/g, '');
      const isGmail =
        gmailUser.toLowerCase().includes('@gmail.com') ||
        String(process.env.SMTP_HOST || '').includes('gmail');
      const transporter = nodemailer.createTransport(
        isGmail
          ? { service: 'gmail', auth: { user: gmailUser, pass: cleanPass } }
          : {
              host: process.env.SMTP_HOST || 'smtp.gmail.com',
              port: Number(process.env.SMTP_PORT || 465),
              secure: process.env.SMTP_SECURE !== 'false',
              auth: { user: gmailUser, pass: cleanPass },
            }
      );
      await transporter.sendMail({
        from: `"Seeder Auth" <${gmailUser}>`,
        to,
        subject,
        text,
        html,
      });
      return true;
    } catch {}
  }

  if (process.env.RESEND_API_KEY) {
    try {
      const mailRes = await fetch('https://api.resend.com/emails', {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${process.env.RESEND_API_KEY}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({
          from: process.env.RESEND_FROM_EMAIL || 'Seeder <onboarding@resend.dev>',
          to: [to],
          subject,
          html,
          text,
        }),
      });
      if (mailRes.ok) return true;
    } catch {}
  }

  return false;
}

function getFirebaseServiceAccount() {
  if (process.env.FIREBASE_SERVICE_ACCOUNT_JSON) {
    try {
      const parsed = JSON.parse(process.env.FIREBASE_SERVICE_ACCOUNT_JSON);
      if (parsed?.client_email && parsed?.private_key && parsed?.project_id) {
        return {
          clientEmail: parsed.client_email,
          privateKey: String(parsed.private_key).replace(/\\n/g, '\n'),
          projectId: parsed.project_id,
        };
      }
    } catch {}
  }
  if (process.env.FIREBASE_CLIENT_EMAIL && process.env.FIREBASE_PRIVATE_KEY) {
    return {
      clientEmail: process.env.FIREBASE_CLIENT_EMAIL,
      privateKey: String(process.env.FIREBASE_PRIVATE_KEY).replace(/\\n/g, '\n'),
      projectId: process.env.FIREBASE_PROJECT_ID || 'playmusic-1bcca',
    };
  }
  return null;
}

function base64UrlEncode(input) {
  return Buffer.from(input)
    .toString('base64')
    .replace(/=/g, '')
    .replace(/\+/g, '-')
    .replace(/\//g, '_');
}

async function getFirebaseAccessToken(sa) {
  const nowSec = Math.floor(Date.now() / 1000);
  const header = base64UrlEncode(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
  const claim = base64UrlEncode(
    JSON.stringify({
      iss: sa.clientEmail,
      scope: 'https://www.googleapis.com/auth/firebase.messaging',
      aud: 'https://oauth2.googleapis.com/token',
      iat: nowSec,
      exp: nowSec + 3600,
    })
  );
  const unsigned = `${header}.${claim}`;
  const signer = crypto.createSign('RSA-SHA256');
  signer.update(unsigned);
  const sig = base64UrlEncode(signer.sign(sa.privateKey));
  const assertion = `${unsigned}.${sig}`;

  const tokenRes = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion,
    }).toString(),
  });
  if (!tokenRes.ok) return null;
  const json = await tokenRes.json().catch(() => null);
  return json?.access_token || null;
}

const dbFile = '/tmp/cloud_sync.json';

function readDatabase() {
  try {
    if (fs.existsSync(dbFile)) {
      return JSON.parse(fs.readFileSync(dbFile, 'utf8'));
    }
  } catch {}
  return { users: {}, otps: {} };
}

function writeDatabase(data) {
  try {
    fs.writeFileSync(dbFile, JSON.stringify(data));
  } catch {}
}

module.exports = async (req, res) => {
  applySecurityHeaders(req, res, 'GET, POST, OPTIONS');

  if (req.method === 'OPTIONS') {
    return res.status(200).end();
  }

  const { action } = req.query;
  const ip = getClientIp(req);
  const db = readDatabase();

  if (action === 'send-otp' && req.method === 'POST') {
    const rawPhone = String(req.body?.phoneNumber || '').trim();
    const cleanPhone = rawPhone.replace(/[^\d+]/g, '');

    if (cleanPhone.length < 8 || cleanPhone.length > 16) {
      return res.status(400).json({ success: false, error: 'Invalid phone number' });
    }

    const rl = checkRateLimit(`phone_send:${ip}:${cleanPhone}`, 5, 10 * 60_000);
    if (!rl.allowed) {
      res.setHeader('Retry-After', String(rl.retryAfterSec));
      return res.status(429).json({ success: false, error: 'Too many OTP requests. Try again later.' });
    }

    const otp = String(crypto.randomInt(100000, 1000000));
    db.otps[cleanPhone] = {
      codeHash: crypto.createHash('sha256').update(otp).digest('hex'),
      attempts: 0,
      expiresAt: Date.now() + 10 * 60 * 1000,
    };
    writeDatabase(db);

    return res.status(200).json({
      success: true,
      message: `Verification code sent to ${cleanPhone}`,
      phoneNumber: cleanPhone,
      expiresInSeconds: 600,
    });
  }

  if (action === 'verify-otp' && req.method === 'POST') {
    const rawPhone = String(req.body?.phoneNumber || '').trim();
    const cleanPhone = rawPhone.replace(/[^\d+]/g, '');
    const code = String(req.body?.code || '').trim();

    if (cleanPhone.length < 8 || !/^\d{6}$/.test(code)) {
      return res.status(400).json({ success: false, error: 'Invalid phone number or verification code' });
    }

    const rl = checkRateLimit(`phone_verify:${ip}:${cleanPhone}`, 10, 10 * 60_000);
    if (!rl.allowed) {
      res.setHeader('Retry-After', String(rl.retryAfterSec));
      return res.status(429).json({ success: false, error: 'Too many verification attempts.' });
    }

    const record = db.otps[cleanPhone];
    if (!record || !record.codeHash || Date.now() > Number(record.expiresAt || 0)) {
      delete db.otps[cleanPhone];
      writeDatabase(db);
      return res.status(400).json({ success: false, error: 'Invalid or expired verification code' });
    }

    const candidateHash = crypto.createHash('sha256').update(code).digest('hex');
    if (!timingSafeEqualStr(candidateHash, record.codeHash)) {
      record.attempts = Number(record.attempts || 0) + 1;
      if (record.attempts >= 5) {
        delete db.otps[cleanPhone];
      }
      writeDatabase(db);
      return res.status(400).json({ success: false, error: 'Invalid or expired verification code' });
    }

    delete db.otps[cleanPhone];
    const userId = `phone:${cleanPhone}`;
    const now = new Date().toISOString();

    let userEntry = db.users[userId];
    if (!userEntry) {
      userEntry = {
        profile: {
          id: userId,
          displayName: `Listener ${cleanPhone.slice(-4)}`,
          phoneNumber: cleanPhone,
          photoUrl: `https://api.dicebear.com/7.x/identicon/svg?seed=${cleanPhone}`,
          provider: 'phone',
          createdAt: now,
          lastLoginAt: now,
        },
        playlists: [],
        likedTracks: [],
        updatedAt: now,
      };
      db.users[userId] = userEntry;
    } else {
      userEntry.profile.lastLoginAt = now;
    }
    writeDatabase(db);

    return res.status(200).json({
      success: true,
      user: userEntry.profile,
      token: issueSignedSessionToken(userId),
      playlists: userEntry.playlists || [],
      likedTracks: userEntry.likedTracks || [],
      playbackSession: userEntry.playbackSession || null,
    });
  }

  if ((action === 'google' || action === 'twitter' || action === 'github') && req.method === 'POST') {
    const idToken = extractBearerToken(req);
    const verified = await verifyFirebaseIdToken(idToken);
    if (!verified) {
      return res.status(401).json({
        success: false,
        error: 'Valid Firebase authentication token is required.',
      });
    }

    const userId = verified.userId;
    const now = new Date().toISOString();

    let userEntry = db.users[userId];
    if (!userEntry) {
      userEntry = {
        profile: {
          id: userId,
          displayName: verified.name,
          ...(verified.email ? { email: verified.email } : {}),
          photoUrl:
            verified.picture ||
            `https://api.dicebear.com/7.x/initials/svg?seed=${encodeURIComponent(verified.name)}`,
          provider: verified.provider,
          createdAt: now,
          lastLoginAt: now,
        },
        playlists: [],
        likedTracks: [],
        updatedAt: now,
      };
      db.users[userId] = userEntry;
    } else {
      userEntry.profile.lastLoginAt = now;
    }
    writeDatabase(db);

    return res.status(200).json({
      success: true,
      user: userEntry.profile,
      token: issueSignedSessionToken(userId),
      playlists: userEntry.playlists || [],
      likedTracks: userEntry.likedTracks || [],
      playbackSession: userEntry.playbackSession || null,
    });
  }

  if (action === 'send-login-push' && req.method === 'POST') {
    const idToken = extractBearerToken(req);
    const verified = await verifyFirebaseIdToken(idToken);
    if (!verified) {
      return res.status(401).json({ success: false, error: 'Authentication required' });
    }

    const rl = checkRateLimit(`login_push:${verified.userId}`, 10, 5 * 60_000);
    if (!rl.allowed) {
      res.setHeader('Retry-After', String(rl.retryAfterSec));
      return res.status(429).json({ success: false, error: 'Too many push requests.' });
    }

    const challengeId = String(req.body?.challengeId || '').trim();
    const code = String(req.body?.code || '').trim();
    const deviceName = String(req.body?.deviceName || 'Web Browser').trim().slice(0, 80);
    const rawTokens = Array.isArray(req.body?.fcmTokens) ? req.body.fcmTokens : [];
    const tokens = Array.from(
      new Set(rawTokens.map((t) => String(t || '').trim()).filter(Boolean))
    ).slice(0, 10);

    if (!challengeId || !code || tokens.length === 0) {
      return res.status(400).json({ success: false, error: 'Missing challenge or device tokens' });
    }

    const sa = getFirebaseServiceAccount();
    if (!sa) {
      return res.status(200).json({
        success: true,
        sent: 0,
        reason: 'fcm_credentials_not_configured',
      });
    }

    try {
      const accessToken = await getFirebaseAccessToken(sa);
      if (!accessToken) {
        return res.status(200).json({ success: true, sent: 0, reason: 'oauth_failed' });
      }
      const fcmUrl = `https://fcm.googleapis.com/v1/projects/${sa.projectId}/messages:send`;
      let sent = 0;
      await Promise.all(
        tokens.map(async (token) => {
          try {
            const fcmRes = await fetch(fcmUrl, {
              method: 'POST',
              headers: {
                Authorization: `Bearer ${accessToken}`,
                'Content-Type': 'application/json',
              },
              body: JSON.stringify({
                message: {
                  token,
                  android: {
                    priority: 'HIGH',
                    ttl: '300s',
                  },
                  data: {
                    type: 'login_challenge',
                    challengeId,
                    docId: challengeId,
                    code,
                    deviceName,
                  },
                },
              }),
            });
            if (fcmRes.ok) sent += 1;
          } catch {}
        })
      );
      return res.status(200).json({ success: true, sent });
    } catch {
      return res.status(200).json({ success: true, sent: 0, reason: 'send_error' });
    }
  }

  if (action === 'email-send-otp' && req.method === 'POST') {
    const cleanEmail = String(req.body?.email || '').trim().toLowerCase();
    const purpose = String(req.body?.purpose || 'signin').trim().toLowerCase();
    if (!cleanEmail || !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(cleanEmail)) {
      return res.status(400).json({ success: false, error: 'Valid email address is required' });
    }

    const rl = checkRateLimit(`email_send:${ip}:${cleanEmail}`, 5, 10 * 60_000);
    if (!rl.allowed) {
      res.setHeader('Retry-After', String(rl.retryAfterSec));
      return res.status(429).json({ success: false, error: 'Too many OTP requests. Wait a few minutes.' });
    }

    const otp = String(crypto.randomInt(100000, 1000000));
    const safeKey = Buffer.from(cleanEmail).toString('base64url');
    const rtdbUrl = `https://playmusic-1bcca-default-rtdb.asia-southeast1.firebasedatabase.app/seeder_email_otps/${safeKey}.json`;

    try {
      await fetch(rtdbUrl, {
        method: 'PUT',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          codeHash: crypto.createHash('sha256').update(otp).digest('hex'),
          email: cleanEmail,
          purpose,
          attempts: 0,
          expiresAt: Date.now() + 10 * 60 * 1000,
        }),
      });
    } catch {
      return res.status(500).json({ success: false, error: 'Could not store verification code.' });
    }

    const template = buildOtpEmailTemplate({
      otp,
      toEmail: cleanEmail,
      purpose: purpose === 'reset' ? 'reset' : 'signin',
      expiresMinutes: 10,
    });

    const sentRealEmail = await sendSeederMail({
      to: cleanEmail,
      subject: template.subject,
      html: template.html,
      text: template.text,
    });

    if (!sentRealEmail) {
      return res.status(503).json({
        success: false,
        sentRealEmail: false,
        error: 'Email delivery is not configured on the server.',
      });
    }

    return res.status(200).json({
      success: true,
      sentRealEmail: true,
      message: `Verification code sent to ${cleanEmail}`,
    });
  }

  if (action === 'email-verify-otp' && req.method === 'POST') {
    const cleanEmail = String(req.body?.email || '').trim().toLowerCase();
    const enteredCode = String(req.body?.code || '').trim();
    if (!cleanEmail || !/^\d{6}$/.test(enteredCode)) {
      return res.status(400).json({ success: false, error: 'Valid email and 6-digit code are required' });
    }

    const rl = checkRateLimit(`email_verify:${ip}:${cleanEmail}`, 10, 10 * 60_000);
    if (!rl.allowed) {
      res.setHeader('Retry-After', String(rl.retryAfterSec));
      return res.status(429).json({ success: false, error: 'Too many verification attempts.' });
    }

    const safeKey = Buffer.from(cleanEmail).toString('base64url');
    const rtdbUrl = `https://playmusic-1bcca-default-rtdb.asia-southeast1.firebasedatabase.app/seeder_email_otps/${safeKey}.json`;

    try {
      const r = await fetch(rtdbUrl);
      const record = r.ok ? await r.json() : null;
      if (!record || (!record.codeHash && !record.code)) {
        return res.status(400).json({ success: false, error: 'Code expired. Tap Resend code.' });
      }
      if (Date.now() > Number(record.expiresAt || 0)) {
        await fetch(rtdbUrl, { method: 'DELETE' }).catch(() => {});
        return res.status(400).json({ success: false, error: 'Verification code expired.' });
      }

      const expectedHash = record.codeHash
        ? String(record.codeHash)
        : crypto.createHash('sha256').update(String(record.code)).digest('hex');
      const actualHash = crypto.createHash('sha256').update(enteredCode).digest('hex');

      if (!timingSafeEqualStr(actualHash, expectedHash)) {
        const attempts = Number(record.attempts || 0) + 1;
        if (attempts >= 5) {
          await fetch(rtdbUrl, { method: 'DELETE' }).catch(() => {});
          return res.status(429).json({ success: false, error: 'Too many wrong attempts. Request a new code.' });
        }
        await fetch(rtdbUrl, {
          method: 'PATCH',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ attempts }),
        }).catch(() => {});
        return res.status(400).json({ success: false, error: 'Incorrect code. Please try again.' });
      }
      await fetch(rtdbUrl, { method: 'DELETE' }).catch(() => {});
    } catch {
      return res.status(500).json({ success: false, error: 'Could not verify code.' });
    }

    const username = cleanEmail.split('@')[0] || 'Listener';
    const displayName = username.charAt(0).toUpperCase() + username.slice(1);
    const userId = `google:${cleanEmail}`;
    return res.status(200).json({
      success: true,
      token: issueSignedSessionToken(userId),
      user: {
        id: userId,
        displayName,
        email: cleanEmail,
        photoUrl: `https://api.dicebear.com/7.x/initials/svg?seed=${encodeURIComponent(cleanEmail)}&backgroundColor=0c82ee,0056f7&fontWeight=bold`,
        provider: 'google',
        createdAt: new Date().toISOString(),
      },
    });
  }

  res.status(404).json({ error: 'Endpoint not found' });
};

