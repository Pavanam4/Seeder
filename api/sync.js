// Authenticated Cloud Synchronization endpoint (requires verified Firebase ID Token)
const fs = require('fs');
const {
  applySecurityHeaders,
  extractBearerToken,
  verifyFirebaseIdToken,
  getSupabaseAdminConfig,
  checkRateLimit,
  getClientIp,
} = require('./_security');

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

  const idToken = extractBearerToken(req);
  const verified = await verifyFirebaseIdToken(idToken);
  if (!verified) {
    return res.status(401).json({ success: false, error: 'Unauthorized: valid Firebase token required.' });
  }

  const ip = getClientIp(req);
  const rl = checkRateLimit(`sync:${verified.userId}:${ip}`, 60, 60_000);
  if (!rl.allowed) {
    res.setHeader('Retry-After', String(rl.retryAfterSec));
    return res.status(429).json({ success: false, error: 'Too many sync requests.' });
  }

  const requestedId = String((req.method === 'GET' ? req.query?.userId : req.body?.userId) || '').trim();
  if (requestedId && !verified.alternateIds.has(requestedId)) {
    return res.status(403).json({ success: false, error: 'Forbidden: userId mismatch.' });
  }

  const userId = verified.userId;
  const { restBase, key } = getSupabaseAdminConfig();

  if (req.method === 'GET') {
    try {
      const sbRes = await fetch(
        `${restBase}/seeder_users?id=eq.${encodeURIComponent(userId)}&select=*&limit=1`,
        {
          headers: {
            apikey: key,
            ...(key.startsWith('eyJ') ? { Authorization: `Bearer ${key}` } : {}),
            'Content-Type': 'application/json',
          },
        }
      );
      if (sbRes.ok) {
        const rows = await sbRes.json().catch(() => []);
        if (Array.isArray(rows) && rows.length > 0) {
          const row = rows[0];
          return res.status(200).json({
            success: true,
            user: row.profile || { id: userId, displayName: verified.name, provider: verified.provider },
            playlists: Array.isArray(row.playlists) ? row.playlists : [],
            likedTracks: Array.isArray(row.liked_tracks) ? row.liked_tracks : [],
            recentTracks: Array.isArray(row.recent_tracks) ? row.recent_tracks : [],
            pinnedPlaylistIds: Array.isArray(row.pinned_playlist_ids) ? row.pinned_playlist_ids : [],
            musicLanguage: typeof row.music_language === 'string' ? row.music_language : 'all',
            theme: typeof row.theme === 'string' ? row.theme : 'noir',
            playbackSession: row.playback_session || null,
            updatedAt: row.updated_at,
          });
        }
      }
    } catch {}

    const db = readDatabase();
    const userEntry = db.users[userId];
    if (!userEntry) {
      return res.status(404).json({ success: false, error: 'User not found' });
    }

    return res.status(200).json({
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
  }

  if (req.method === 'POST') {
    const now = new Date().toISOString();
    const payload = { id: userId, updated_at: now };

    if (Array.isArray(req.body?.playlists)) {
      payload.playlists = req.body.playlists.slice(0, 200);
    }
    if (Array.isArray(req.body?.likedTracks)) {
      payload.liked_tracks = req.body.likedTracks.slice(0, 2000);
    }
    if (Array.isArray(req.body?.recentTracks)) {
      payload.recent_tracks = req.body.recentTracks.slice(0, 50);
    }
    if (Array.isArray(req.body?.pinnedPlaylistIds)) {
      payload.pinned_playlist_ids = req.body.pinnedPlaylistIds.slice(0, 100);
    }
    if (typeof req.body?.musicLanguage === 'string') {
      payload.music_language = req.body.musicLanguage.slice(0, 32);
    }
    if (typeof req.body?.theme === 'string') {
      payload.theme = req.body.theme.slice(0, 32);
    }
    if (req.body?.playbackSession !== undefined) {
      payload.playback_session = req.body.playbackSession;
    }

    try {
      await fetch(`${restBase}/seeder_users?on_conflict=id`, {
        method: 'POST',
        headers: {
          apikey: key,
          ...(key.startsWith('eyJ') ? { Authorization: `Bearer ${key}` } : {}),
          'Content-Type': 'application/json',
          Prefer: 'resolution=merge-duplicates,return=minimal',
        },
        body: JSON.stringify(payload),
      });
    } catch {}

    const db = readDatabase();
    let userEntry = db.users[userId];
    if (!userEntry) {
      userEntry = {
        profile: {
          id: userId,
          displayName: verified.name,
          provider: verified.provider,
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
    if (payload.playlists) userEntry.playlists = payload.playlists;
    if (payload.liked_tracks) userEntry.likedTracks = payload.liked_tracks;
    if (payload.recent_tracks) userEntry.recentTracks = payload.recent_tracks;
    if (payload.pinned_playlist_ids) userEntry.pinnedPlaylistIds = payload.pinned_playlist_ids;
    if (payload.music_language) userEntry.musicLanguage = payload.music_language;
    if (payload.theme) userEntry.theme = payload.theme;
    if (payload.playback_session !== undefined) userEntry.playbackSession = payload.playback_session;
    userEntry.updatedAt = now;
    writeDatabase(db);

    return res.status(200).json({
      success: true,
      updatedAt: now,
    });
  }

  return res.status(404).json({ error: 'Method not supported' });
};
