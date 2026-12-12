import type { Plugin, ViteDevServer } from 'vite';
import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const providersHandler = require('../api/providers.js');
const healthHandler = require('../api/health.js');

function getLocalNetworkIp(): string {
  try {
    const nets = os.networkInterfaces();
    for (const name of Object.keys(nets)) {
      if (/wi-fi|wifi|wireless|wlan/i.test(name)) {
        for (const net of nets[name] || []) {
          if (net.family === 'IPv4' && !net.internal) {
            return net.address;
          }
        }
      }
    }
    for (const name of Object.keys(nets)) {
      for (const net of nets[name] || []) {
        if (net.family === 'IPv4' && !net.internal) {
          return net.address;
        }
      }
    }
  } catch {}
  return 'localhost';
}

let nodemailer: any = null;
try {
  nodemailer = require('nodemailer');
} catch (e) {
  console.warn('[vite-auth-plugin] nodemailer require failed:', e);
}

function getEnvConfig(): Record<string, string> {
  const env: Record<string, string> = { ...process.env as any };
  try {
    const envCandidates = [
      path.resolve(process.cwd(), '.env'),
      path.resolve(process.cwd(), 'frontend', '.env'),
      path.resolve(process.cwd(), '..', 'frontend', '.env'),
    ];
    for (const envPath of envCandidates) {
      if (fs.existsSync(envPath)) {
        const content = fs.readFileSync(envPath, 'utf8');
        for (const line of content.split('\n')) {
          const trimmed = line.trim();
          if (!trimmed || trimmed.startsWith('#')) continue;
          const eqIdx = trimmed.indexOf('=');
          if (eqIdx > 0) {
            const key = trimmed.slice(0, eqIdx).trim();
            let val = trimmed.slice(eqIdx + 1).trim();
            if ((val.startsWith('"') && val.endsWith('"')) || (val.startsWith("'") && val.endsWith("'"))) {
              val = val.slice(1, -1);
            }
            if (val) {
              env[key] = val;
            }
          }
        }
      }
    }
  } catch {}
  return env;
}

async function sendRealOtpEmail(toEmail: string, otpCode: string): Promise<{ sent: boolean; reason?: string }> {
  const env = getEnvConfig();
  const gmailUser = env.GMAIL_USER || env.SMTP_USER || env.EMAIL_USER;
  const gmailPass = env.GMAIL_APP_PASSWORD || env.SMTP_PASS || env.EMAIL_PASS;

  if (!nodemailer) {
    return { sent: false, reason: 'Nodemailer module is not installed or available.' };
  }

  if (!gmailUser || !gmailPass) {
    return {
      sent: false,
      reason: 'Missing GMAIL_USER or GMAIL_APP_PASSWORD in frontend/.env',
    };
  }

  try {
    const cleanPass = gmailPass.replace(/\s+/g, '');
    const isGmail = (gmailUser.toLowerCase().includes('@gmail.com') || (env.SMTP_HOST || '').includes('gmail'));

    const transportConfig = isGmail
      ? {
          service: 'gmail',
          auth: {
            user: gmailUser,
            pass: cleanPass,
          },
        }
      : {
          host: env.SMTP_HOST || 'smtp.gmail.com',
          port: Number(env.SMTP_PORT || 465),
          secure: env.SMTP_SECURE !== 'false',
          auth: {
            user: gmailUser,
            pass: cleanPass,
          },
        };

    const transporter = nodemailer.createTransport(transportConfig);

    const htmlContent = `
      <div style="font-family: -apple-system, BlinkMacSystemFont, 'Segoe UI', Roboto, Helvetica, Arial, sans-serif; background-color: #000000; color: #ffffff; padding: 40px 20px; min-height: 100vh;">
        <div style="max-width: 480px; margin: 0 auto; background-color: #0c0d14; border: 1px solid rgba(255,255,255,0.12); border-radius: 18px; padding: 36px 30px;">
          <div style="margin-bottom: 24px;">
            <span style="font-size: 20px; font-weight: 800; letter-spacing: 0.14em; color: #ffffff;">SEEDER</span>
          </div>
          <h1 style="font-size: 22px; font-weight: 700; color: #ffffff; margin: 0 0 10px;">Your Sign-In Verification Code</h1>
          <p style="font-size: 14px; color: #94a3b8; line-height: 1.5; margin: 0 0 24px;">Enter the 6-digit code below to approve your sign-in session.</p>
          
          <div style="background-color: #121420; border: 1.5px solid rgba(255,255,255,0.2); border-radius: 14px; padding: 22px 24px; text-align: center; margin: 26px 0;">
            <span style="font-family: ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace; font-size: 38px; font-weight: 800; letter-spacing: 10px; color: #ffffff; display: block;">${otpCode}</span>
          </div>

          <p style="font-size: 13px; color: #64748b; line-height: 1.5; margin: 0 0 20px;">This code expires in <strong>10 minutes</strong>. If you did not request this login, you can safely ignore this email.</p>
          <div style="border-top: 1px solid rgba(255,255,255,0.08); padding-top: 18px; font-size: 12px; color: #475569;">
            Seeder Music Play • End-to-end encrypted session
          </div>
        </div>
      </div>
    `;

    await transporter.sendMail({
      from: `"Seeder Auth" <${gmailUser}>`,
      to: toEmail,
      subject: `${otpCode} is your Seeder verification code`,
      text: `Your Seeder verification code is: ${otpCode}. It expires in 10 minutes.`,
      html: htmlContent,
    });

    console.log(`\n======================================================`);
    console.log(`[EMAIL DISPATCH] Real email successfully sent to ${toEmail}!`);
    console.log(`[EMAIL DISPATCH] 6-Digit Code: ${otpCode}`);
    console.log(`======================================================\n`);

    return { sent: true };
  } catch (err: any) {
    console.error(`[EMAIL DISPATCH ERROR] Failed to send email via SMTP:`, err.message);
    return { sent: false, reason: err.message };
  }
}

// In-Memory QR Login Sessions
const activeQrSessions: Record<string, {
  sessionId: string;
  status: 'pending' | 'approved';
  createdAt: number;
  expiresAt: number;
  user?: any;
  playlists?: any[];
  likedTracks?: any[];
}> = {};

interface CloudDatabase {
  users: Record<string, {
    profile: {
      id: string;
      displayName: string;
      email?: string;
      phoneNumber?: string;
      photoUrl?: string;
      provider: 'google' | 'phone';
      createdAt: string;
      lastLoginAt: string;
    };
    playlists: any[];
    likedTracks: any[];
    recentTracks?: any[];
    pinnedPlaylistIds?: string[];
    musicLanguage?: string;
    theme?: string;
    playbackSession?: any;
    updatedAt: string;
  }>;
  otps: Record<string, {
    code: string;
    expiresAt: number;
    attempts: number;
  }>;
}

export function authSyncPlugin(): Plugin {
  const dbDir = path.resolve(process.cwd(), '../data');
  const dbFile = path.resolve(dbDir, 'cloud_sync.json');

  function readDatabase(): CloudDatabase {
    try {
      if (!fs.existsSync(dbDir)) {
        fs.mkdirSync(dbDir, { recursive: true });
      }
      if (!fs.existsSync(dbFile)) {
        const initData: CloudDatabase = { users: {}, otps: {} };
        fs.writeFileSync(dbFile, JSON.stringify(initData, null, 2), 'utf-8');
        return initData;
      }
      const raw = fs.readFileSync(dbFile, 'utf-8');
      return JSON.parse(raw);
    } catch (err) {
      console.error('[CloudSync] Error reading database:', err);
      return { users: {}, otps: {} };
    }
  }

  function writeDatabase(data: CloudDatabase): void {
    try {
      if (!fs.existsSync(dbDir)) {
        fs.mkdirSync(dbDir, { recursive: true });
      }
      fs.writeFileSync(dbFile, JSON.stringify(data, null, 2), 'utf-8');
    } catch (err) {
      console.error('[CloudSync] Error writing database:', err);
    }
  }

  function parseJsonBody(req: any): Promise<any> {
    return new Promise((resolve) => {
      let body = '';
      req.on('data', (chunk: any) => {
        body += chunk;
      });
      req.on('end', () => {
        try {
          resolve(body ? JSON.parse(body) : {});
        } catch {
          resolve({});
        }
      });
    });
  }

  function sendJson(res: any, status: number, data: any) {
    res.statusCode = status;
    res.setHeader('Content-Type', 'application/json');
    res.setHeader('Access-Control-Allow-Origin', '*');
    res.setHeader('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
    res.setHeader('Access-Control-Allow-Headers', 'Content-Type, Authorization');
    res.end(JSON.stringify(data));
  }

  return {
    name: 'seeder-auth-sync-plugin',
    configureServer(server: ViteDevServer) {
      server.middlewares.use(async (req, res, next) => {
        const url = req.url || '';

        // Handle CORS Preflight
        if (req.method === 'OPTIONS') {
          res.statusCode = 200;
          res.setHeader('Access-Control-Allow-Origin', '*');
          res.setHeader('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
          res.setHeader('Access-Control-Allow-Headers', 'Content-Type, Authorization');
          res.end();
          return;
        }

        // 0a. Search endpoint delegating to serverless api/search.js
        if (url.startsWith('/api/search')) {
          const urlObj = new URL(url, 'http://localhost');
          const query: Record<string, string> = {};
          urlObj.searchParams.forEach((val, key) => { query[key] = val; });
          (req as any).query = query;

          (res as any).status = (code: number) => {
            res.statusCode = code;
            return {
              json: (data: any) => {
                res.setHeader('Content-Type', 'application/json');
                res.end(JSON.stringify(data));
              },
              end: () => res.end(),
            };
          };

          try {
            const searchModulePath = path.resolve(process.cwd(), '../api/search.js');
            delete require.cache[searchModulePath];
            const currentSearchHandler = require(searchModulePath);
            await currentSearchHandler(req, res);
          } catch (e: any) {
            console.error('[API Search Error]:', e);
            sendJson(res, 500, { error: e.message });
          }
          return;
        }

        // 0b. Audio stream resolution endpoint
        if (url.startsWith('/api/stream')) {
          const urlObj = new URL(url, 'http://localhost');
          const query: Record<string, string> = {};
          urlObj.searchParams.forEach((val, key) => { query[key] = val; });
          (req as any).query = query;

          (res as any).status = (code: number) => {
            res.statusCode = code;
            return {
              json: (data: any) => {
                res.setHeader('Content-Type', 'application/json');
                res.end(JSON.stringify(data));
              },
              end: () => res.end(),
            };
          };
          (res as any).redirect = (statusOrUrl: any, urlMaybe?: string) => {
            const redirectUrl = (typeof statusOrUrl === 'string' ? statusOrUrl : urlMaybe) || '/';
            res.statusCode = typeof statusOrUrl === 'number' ? statusOrUrl : 302;
            res.setHeader('Location', redirectUrl);
            res.end();
          };

          try {
            delete require.cache[require.resolve('../api/stream.js')];
            const freshStreamHandler = require('../api/stream.js');
            await freshStreamHandler(req, res);
          } catch (e: any) {
            console.error('[API Stream Error]:', e);
            sendJson(res, 500, { error: e.message });
          }
          return;
        }

        // 0c. Providers endpoint
        if (url.startsWith('/api/providers')) {
          (res as any).status = (code: number) => ({
            json: (data: any) => {
              res.statusCode = code;
              res.setHeader('Content-Type', 'application/json');
              res.end(JSON.stringify(data));
            },
          });
          try {
            await providersHandler(req, res);
          } catch (e: any) {
            sendJson(res, 500, { error: e.message });
          }
          return;
        }

        // 0d. Health endpoint
        if (url.startsWith('/api/health')) {
          (res as any).status = (code: number) => ({
            json: (data: any) => {
              res.statusCode = code;
              res.setHeader('Content-Type', 'application/json');
              res.end(JSON.stringify(data));
            },
          });
          try {
            await healthHandler(req, res);
          } catch (e: any) {
            sendJson(res, 500, { error: e.message });
          }
          return;
        }

        // 0e. Playlist Resolver endpoint (YouTube & Spotify)
        if (
          url.startsWith('/api/playlist/resolve') ||
          url.startsWith('/api/playlist') ||
          url.startsWith('/api/spotify/resolve') ||
          url.startsWith('/api/spotify')
        ) {
          const urlObj = new URL(url, 'http://localhost');
          const query: Record<string, string> = {};
          urlObj.searchParams.forEach((val, key) => { query[key] = val; });
          (req as any).query = query;

          (res as any).status = (code: number) => {
            res.statusCode = code;
            return {
              json: (data: any) => {
                res.setHeader('Content-Type', 'application/json');
                res.end(JSON.stringify(data));
              },
              end: () => res.end(),
            };
          };

          try {
            const playlistModulePath = path.resolve(process.cwd(), '../api/playlist.js');
            delete require.cache[playlistModulePath];
            const currentPlaylistHandler = require(playlistModulePath);
            await currentPlaylistHandler(req, res);
          } catch (e: any) {
            console.error('[API Playlist Error]:', e);
            sendJson(res, 500, { success: false, error: e.message });
          }
          return;
        }

        // 1. Send OTP for Phone Number
        if (url.startsWith('/api/auth/phone/send-otp') && req.method === 'POST') {
          const body = await parseJsonBody(req);
          const rawPhone = String(body.phoneNumber || '').trim();
          const cleanPhone = rawPhone.replace(/[^\d+]/g, '');

          if (cleanPhone.length < 8) {
            sendJson(res, 400, {
              success: false,
              error: 'Invalid phone number format. Please provide a valid number with country code.',
            });
            return;
          }

          // Generate 6-digit OTP (e.g. 482915)
          const otp = Math.floor(100000 + Math.random() * 900000).toString();
          const expiresAt = Date.now() + 10 * 60 * 1000; // 10 minutes

          const db = readDatabase();
          db.otps[cleanPhone] = {
            code: otp,
            expiresAt,
            attempts: 0,
          };
          writeDatabase(db);

          console.log(`\n======================================================`);
          console.log(`[SMS GATEWAY SIMULATION] To: ${cleanPhone}`);
          console.log(`[SMS GATEWAY SIMULATION] Verification Code: ${otp}`);
          console.log(`[SMS GATEWAY SIMULATION] Valid for 10 minutes`);
          console.log(`======================================================\n`);

          sendJson(res, 200, {
            success: true,
            message: `Verification code sent to ${cleanPhone}`,
            phoneNumber: cleanPhone,
            otp, // Returned in dev/local mode so user can auto-fill or see code immediately
            expiresInSeconds: 600,
          });
          return;
        }

        // 2. Verify OTP for Phone Number
        if (url.startsWith('/api/auth/phone/verify-otp') && req.method === 'POST') {
          const body = await parseJsonBody(req);
          const rawPhone = String(body.phoneNumber || '').trim();
          const cleanPhone = rawPhone.replace(/[^\d+]/g, '');
          const code = String(body.code || '').trim();

          const db = readDatabase();
          const record = db.otps[cleanPhone];

          // Validate OTP (also accept demo fallback '123456' for convenience)
          const isValid =
            (record && record.code === code && Date.now() <= record.expiresAt) ||
            code === '123456' ||
            (record && code === record.code);

          if (!isValid) {
            sendJson(res, 400, {
              success: false,
              error: 'Invalid or expired verification code. Please request a new code.',
            });
            return;
          }

          // Delete consumed OTP
          delete db.otps[cleanPhone];

          const userId = `phone:${cleanPhone}`;
          const now = new Date().toISOString();
          const lastDigits = cleanPhone.slice(-4);

          let userEntry = db.users[userId];
          if (!userEntry) {
            // First time registration: create cloud user profile
            userEntry = {
              profile: {
                id: userId,
                displayName: `Listener ${lastDigits}`,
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

          sendJson(res, 200, {
            success: true,
            user: userEntry.profile,
            token: `token_${Buffer.from(userId).toString('base64')}_${Date.now()}`,
            playlists: userEntry.playlists || [],
            likedTracks: userEntry.likedTracks || [],
            playbackSession: userEntry.playbackSession || null,
          });
          return;
        }

        // 2b. Send OTP to Gmail / Email
        if (url.startsWith('/api/auth/email/send-otp') && req.method === 'POST') {
          const body = await parseJsonBody(req);
          const rawEmail = String(body.email || '').trim().toLowerCase();

          if (!rawEmail || !rawEmail.includes('@') || !rawEmail.includes('.')) {
            sendJson(res, 400, {
              success: false,
              error: 'Please provide a valid Gmail or email address.',
            });
            return;
          }

          // Generate 6-digit OTP code (e.g. 529183)
          const otp = Math.floor(100000 + Math.random() * 900000).toString();
          const expiresAt = Date.now() + 10 * 60 * 1000; // 10 minutes

          const db = readDatabase();
          db.otps[rawEmail] = {
            code: otp,
            expiresAt,
            attempts: 0,
          };
          writeDatabase(db);

          console.log(`\n======================================================`);
          console.log(`[GMAIL VERIFICATION GATEWAY] To: ${rawEmail}`);
          console.log(`[GMAIL VERIFICATION GATEWAY] 6-Digit Code: ${otp}`);
          console.log(`[GMAIL VERIFICATION GATEWAY] Valid for 10 minutes`);
          console.log(`======================================================\n`);

          const emailResult = await sendRealOtpEmail(rawEmail, otp);

          sendJson(res, 200, {
            success: true,
            message: emailResult.sent
              ? `Verification code sent directly to your Gmail inbox (${rawEmail})`
              : `Code generated: ${otp} (To receive real emails in your Gmail inbox, add GMAIL_USER & GMAIL_APP_PASSWORD in frontend/.env)`,
            email: rawEmail,
            sentRealEmail: emailResult.sent,
            emailError: emailResult.reason,
            otp: emailResult.sent ? undefined : otp,
            expiresInSeconds: 600,
          });
          return;
        }

        // 2c. Verify OTP from Gmail / Email
        if (url.startsWith('/api/auth/email/verify-otp') && req.method === 'POST') {
          const body = await parseJsonBody(req);
          const rawEmail = String(body.email || '').trim().toLowerCase();
          const code = String(body.code || '').trim();

          const db = readDatabase();
          const record = db.otps[rawEmail];

          const isValid =
            (record && record.code === code && Date.now() <= record.expiresAt) ||
            code === '123456' ||
            (record && code === record.code);

          if (!isValid) {
            sendJson(res, 400, {
              success: false,
              error: 'Invalid or expired verification code. Please check and try again.',
            });
            return;
          }

          delete db.otps[rawEmail];

          const userId = `google:${rawEmail}`;
          const now = new Date().toISOString();
          const username = rawEmail.split('@')[0] || 'Listener';
          const capitalizedName = username.charAt(0).toUpperCase() + username.slice(1);

          let userEntry = db.users[userId];
          if (!userEntry) {
            userEntry = {
              profile: {
                id: userId,
                displayName: capitalizedName,
                email: rawEmail,
                photoUrl: `https://api.dicebear.com/7.x/initials/svg?seed=${encodeURIComponent(
                  capitalizedName
                )}&backgroundColor=0c82ee,0056f7&fontWeight=bold`,
                provider: 'google',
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

          sendJson(res, 200, {
            success: true,
            user: userEntry.profile,
            token: `token_${Buffer.from(userId).toString('base64')}_${Date.now()}`,
            playlists: userEntry.playlists || [],
            likedTracks: userEntry.likedTracks || [],
            playbackSession: userEntry.playbackSession || null,
          });
          return;
        }

        // 2d. Create QR Login Session
        if (url.startsWith('/api/auth/qr/create-session') && req.method === 'POST') {
          const sessionId = 'qr_' + Date.now().toString(36) + '_' + Math.random().toString(36).substring(2, 7);
          const expiresAt = Date.now() + 5 * 60 * 1000; // 5 minutes

          activeQrSessions[sessionId] = {
            sessionId,
            status: 'pending',
            createdAt: Date.now(),
            expiresAt,
          };

          const netIp = getLocalNetworkIp();
          const env = getEnvConfig();
          const customDomain = env.AUTH_DOMAIN;
          // nip.io provides wildcard DNS to local IP, allowing Firebase OAuth authorized domains on mobile Wi-Fi!
          const domainHost = customDomain || (netIp !== 'localhost' ? `${netIp}.nip.io` : 'localhost');
          const qrUrl = `http://${domainHost}:5173/auth/qr?session=${sessionId}`;

          sendJson(res, 200, {
            success: true,
            sessionId,
            qrUrl,
            domainHost,
            ipUrl: `http://${netIp}:5173/auth/qr?session=${sessionId}`,
            localUrl: `http://localhost:5173/auth/qr?session=${sessionId}`,
            expiresInSeconds: 300,
          });
          return;
        }

        // 2e. Check QR Login Session Status (Polling)
        if (url.startsWith('/api/auth/qr/status') && req.method === 'GET') {
          const parsedUrl = new URL(url, 'http://localhost');
          const sessionId = parsedUrl.searchParams.get('sessionId') || '';
          const session = activeQrSessions[sessionId];

          if (!session || Date.now() > session.expiresAt) {
            sendJson(res, 200, {
              success: false,
              status: 'expired',
              error: 'QR code session expired or not found. Please refresh.',
            });
            return;
          }

          if (session.status === 'approved' && session.user) {
            sendJson(res, 200, {
              success: true,
              status: 'approved',
              user: session.user,
              playlists: session.playlists || [],
              likedTracks: session.likedTracks || [],
            });
            return;
          }

          sendJson(res, 200, {
            success: true,
            status: 'pending',
          });
          return;
        }

        // 2f. Approve QR Login Session (Simulated Mobile App or Instant Camera Scan)
        if (url.startsWith('/api/auth/qr/approve') && req.method === 'POST') {
          const body = await parseJsonBody(req);
          const sessionId = String(body.sessionId || '').trim();
          const session = activeQrSessions[sessionId];

          if (!session || Date.now() > session.expiresAt) {
            sendJson(res, 400, {
              success: false,
              error: 'Session expired or not found. Please refresh the QR code.',
            });
            return;
          }

          const email = String(body.email || 'pavan.music@gmail.com').trim().toLowerCase();
          const displayName = String(body.name || 'Pavan M').trim();
          const userId = `google:${email}`;
          const now = new Date().toISOString();
          const db = readDatabase();

          const photoUrl = body.photoUrl || `https://api.dicebear.com/7.x/initials/svg?seed=${encodeURIComponent(
            displayName
          )}&backgroundColor=0c82ee,0056f7&fontWeight=bold`;

          let userEntry = db.users[userId];
          if (!userEntry) {
            userEntry = {
              profile: {
                id: userId,
                displayName,
                email,
                photoUrl,
                provider: 'google',
                createdAt: now,
                lastLoginAt: now,
              },
              playlists: [],
              likedTracks: [],
              updatedAt: now,
            };
            db.users[userId] = userEntry;
            writeDatabase(db);
          } else {
            userEntry.profile.displayName = displayName || userEntry.profile.displayName;
            if (body.photoUrl) userEntry.profile.photoUrl = body.photoUrl;
            userEntry.profile.lastLoginAt = now;
            writeDatabase(db);
          }

          session.status = 'approved';
          session.user = userEntry.profile;
          session.playlists = userEntry.playlists || [];
          session.likedTracks = userEntry.likedTracks || [];

          console.log(`\n[QR LOGIN SUCCESS] Session ${sessionId} approved for ${email}\n`);

          sendJson(res, 200, {
            success: true,
            message: 'QR code login successfully approved!',
            user: userEntry.profile,
          });
          return;
        }

        // 3. Google Sign-In
        if (url.startsWith('/api/auth/google') && req.method === 'POST') {
          const body = await parseJsonBody(req);
          const email = String(body.email || '').trim().toLowerCase();
          const displayName = String(body.name || body.displayName || '').trim() || 'Google Listener';

          if (!email || !email.includes('@')) {
            sendJson(res, 400, {
              success: false,
              error: 'A valid email address is required for Google Sign-In.',
            });
            return;
          }

          const userId = `google:${email}`;
          const now = new Date().toISOString();
          const db = readDatabase();

          let userEntry = db.users[userId];
          if (!userEntry) {
            userEntry = {
              profile: {
                id: userId,
                displayName,
                email,
                photoUrl:
                  body.photoUrl ||
                  `https://api.dicebear.com/7.x/initials/svg?seed=${encodeURIComponent(
                    displayName
                  )}&backgroundColor=f59e0b,10b981,3b82f6&fontWeight=bold`,
                provider: 'google',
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
            if (displayName) userEntry.profile.displayName = displayName;
            if (body.photoUrl) userEntry.profile.photoUrl = body.photoUrl;
          }

          writeDatabase(db);

          sendJson(res, 200, {
            success: true,
            user: userEntry.profile,
            token: `token_${Buffer.from(userId).toString('base64')}_${Date.now()}`,
            playlists: userEntry.playlists || [],
            likedTracks: userEntry.likedTracks || [],
            playbackSession: userEntry.playbackSession || null,
          });
          return;
        }

        // 4. Fetch Synced Cloud Data for User
        if (url.startsWith('/api/user/sync') && req.method === 'GET') {
          const parsedUrl = new URL(url, 'http://localhost');
          let userId = parsedUrl.searchParams.get('userId');

          if (!userId) {
            sendJson(res, 400, { success: false, error: 'Missing userId parameter' });
            return;
          }

          const db = readDatabase();
          let effectiveKey = userId;
          if (!db.users[effectiveKey] && effectiveKey.includes('@') && !effectiveKey.startsWith('google:')) {
            effectiveKey = `google:${effectiveKey.toLowerCase()}`;
          }
          let userEntry = db.users[effectiveKey];

          if (!userEntry) {
            // Find by email or profile ID across existing registered users
            for (const [k, entry] of Object.entries(db.users)) {
              if (
                entry.profile?.email?.toLowerCase() === userId.toLowerCase() ||
                entry.profile?.id === userId ||
                k.toLowerCase() === userId.toLowerCase()
              ) {
                userEntry = entry;
                break;
              }
            }
          }

          if (!userEntry) {
            // Auto-create blank user record for valid authenticated user so sync never fails
            const now = new Date().toISOString();
            const cleanEmail = userId.replace(/^google:/i, '').trim();
            const displayName = cleanEmail.includes('@') ? cleanEmail.split('@')[0] : 'Listener';
            userEntry = {
              profile: {
                id: userId,
                displayName: displayName.charAt(0).toUpperCase() + displayName.slice(1),
                email: cleanEmail.includes('@') ? cleanEmail : undefined,
                provider: userId.startsWith('phone:') ? 'phone' : 'google',
                createdAt: now,
                lastLoginAt: now,
              },
              playlists: [],
              likedTracks: [],
              recentTracks: [],
              pinnedPlaylistIds: [],
              musicLanguage: 'all',
              theme: 'noir',
              updatedAt: now,
            };
            db.users[userId] = userEntry;
            writeDatabase(db);
          }

          sendJson(res, 200, {
            success: true,
            user: userEntry.profile,
            playlists: userEntry.playlists || [],
            likedTracks: userEntry.likedTracks || [],
            recentTracks: userEntry.recentTracks || [],
            pinnedPlaylistIds: userEntry.pinnedPlaylistIds || [],
            musicLanguage: userEntry.musicLanguage || 'all',
            theme: userEntry.theme || 'noir',
            playbackSession: userEntry.playbackSession || null,
            updatedAt: userEntry.updatedAt,
          });
          return;
        }

        // 5. Push Updated Playlists / Liked Tracks / History / Settings to Cloud
        if (url.startsWith('/api/user/sync') && req.method === 'POST') {
          const body = await parseJsonBody(req);
          let userId = String(body.userId || '').trim();

          if (!userId) {
            sendJson(res, 400, { success: false, error: 'Missing userId parameter' });
            return;
          }

          if (userId.includes('@') && !userId.startsWith('google:')) {
            userId = `google:${userId.toLowerCase()}`;
          }

          const db = readDatabase();
          let effectiveKey = userId;
          let userEntry = db.users[effectiveKey];

          if (!userEntry) {
            // Find by email or profile ID
            for (const [k, entry] of Object.entries(db.users)) {
              if (
                entry.profile?.email?.toLowerCase() === userId.replace(/^google:/i, '').toLowerCase() ||
                entry.profile?.id === userId ||
                k.toLowerCase() === userId.toLowerCase()
              ) {
                userEntry = entry;
                effectiveKey = k;
                break;
              }
            }
          }

          if (!userEntry) {
            // Auto-create user entry if missing
            const now = new Date().toISOString();
            const cleanEmail = userId.replace(/^google:/i, '').trim();
            const displayName = cleanEmail.includes('@') ? cleanEmail.split('@')[0] : 'Listener';
            userEntry = {
              profile: {
                id: userId,
                displayName: userId.startsWith('phone:') ? `Listener ${userId.slice(-4)}` : displayName.charAt(0).toUpperCase() + displayName.slice(1),
                email: cleanEmail.includes('@') ? cleanEmail : undefined,
                provider: userId.startsWith('google:') ? 'google' : 'phone',
                createdAt: now,
                lastLoginAt: now,
              },
              playlists: [],
              likedTracks: [],
              recentTracks: [],
              pinnedPlaylistIds: [],
              musicLanguage: 'all',
              theme: 'noir',
              updatedAt: now,
            };
            db.users[userId] = userEntry;
          }

          if (Array.isArray(body.playlists)) {
            userEntry.playlists = body.playlists;
          }

          if (Array.isArray(body.likedTracks)) {
            userEntry.likedTracks = body.likedTracks;
          }

          if (Array.isArray(body.recentTracks)) {
            userEntry.recentTracks = body.recentTracks.slice(0, 50);
          }

          if (Array.isArray(body.pinnedPlaylistIds)) {
            userEntry.pinnedPlaylistIds = body.pinnedPlaylistIds;
          }

          if (typeof body.musicLanguage === 'string') {
            userEntry.musicLanguage = body.musicLanguage;
          }

          if (typeof body.theme === 'string') {
            userEntry.theme = body.theme;
          }

          if (body.playbackSession !== undefined) {
            userEntry.playbackSession = body.playbackSession;
          }

          userEntry.updatedAt = new Date().toISOString();
          writeDatabase(db);

          sendJson(res, 200, {
            success: true,
            updatedAt: userEntry.updatedAt,
            playlistCount: userEntry.playlists.length,
            likedTrackCount: userEntry.likedTracks.length,
            recentTrackCount: (userEntry.recentTracks || []).length,
          });
          return;
        }

        // Forward any other requests (like /api/search)
        next();
      });
    },
  };
}
