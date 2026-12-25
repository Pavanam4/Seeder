import type { MusicTrack, PlaybackSession, Playlist, UserProfile } from '../types';

export const SEEDER_SUPABASE_URL = 'https://olpgzrwgelpimbkskosh.supabase.co';
export const SEEDER_SUPABASE_KEY = 'sb_publishable_DbOqnKkktGFd7WzIdRBuqw_OAQc9WqZ';

const REST_BASE = `${SEEDER_SUPABASE_URL}/rest/v1`;

function sbHeaders(extra?: Record<string, string>): Record<string, string> {
  return {
    apikey: SEEDER_SUPABASE_KEY,
    'Content-Type': 'application/json',
    ...extra,
  };
}

export interface SupabaseUserData {
  profile?: UserProfile;
  playlists: Playlist[];
  likedTracks: MusicTrack[];
  recentTracks: MusicTrack[];
  pinnedPlaylistIds: string[];
  musicLanguage: string;
  theme: string;
  playbackSession: PlaybackSession | null;
  updatedAt?: string;
}

export async function fetchUserFromSupabase(uid: string): Promise<SupabaseUserData | null> {
  if (!uid) return null;
  try {
    const res = await fetch(
      `${REST_BASE}/seeder_users?id=eq.${encodeURIComponent(uid)}&select=*&limit=1`,
      { headers: sbHeaders() }
    );
    if (!res.ok) return null;
    const rows = await res.json();
    if (!Array.isArray(rows) || rows.length === 0) return null;
    const row = rows[0];
    return {
      profile: row.profile && Object.keys(row.profile).length > 0 ? row.profile : undefined,
      playlists: Array.isArray(row.playlists) ? row.playlists : [],
      likedTracks: Array.isArray(row.liked_tracks) ? row.liked_tracks : [],
      recentTracks: Array.isArray(row.recent_tracks) ? row.recent_tracks : [],
      pinnedPlaylistIds: Array.isArray(row.pinned_playlist_ids) ? row.pinned_playlist_ids : [],
      musicLanguage: typeof row.music_language === 'string' ? row.music_language : 'all',
      theme: typeof row.theme === 'string' ? row.theme : 'noir',
      playbackSession: row.playback_session || null,
      updatedAt: row.updated_at,
    };
  } catch {
    return null;
  }
}

export async function upsertUserToSupabase(
  uid: string,
  data: {
    profile?: UserProfile;
    playlists?: Playlist[];
    likedTracks?: MusicTrack[];
    recentTracks?: MusicTrack[];
    pinnedPlaylistIds?: string[];
    musicLanguage?: string;
    theme?: string;
    playbackSession?: PlaybackSession | null;
  }
): Promise<boolean> {
  if (!uid) return false;
  try {
    const payload: Record<string, any> = {
      id: uid,
      updated_at: new Date().toISOString(),
    };
    if (data.profile !== undefined) payload.profile = data.profile;
    if (data.playlists !== undefined) payload.playlists = data.playlists;
    if (data.likedTracks !== undefined) payload.liked_tracks = data.likedTracks;
    if (data.recentTracks !== undefined) payload.recent_tracks = data.recentTracks.slice(0, 50);
    if (data.pinnedPlaylistIds !== undefined) payload.pinned_playlist_ids = data.pinnedPlaylistIds;
    if (data.musicLanguage !== undefined) payload.music_language = data.musicLanguage;
    if (data.theme !== undefined) payload.theme = data.theme;
    if (data.playbackSession !== undefined) payload.playback_session = data.playbackSession;

    const res = await fetch(`${REST_BASE}/seeder_users?on_conflict=id`, {
      method: 'POST',
      headers: sbHeaders({ Prefer: 'resolution=merge-duplicates,return=minimal' }),
      body: JSON.stringify(payload),
    });
    return res.ok;
  } catch {
    return false;
  }
}

export async function upsertSessionToSupabase(row: {
  id: string;
  user_id: string;
  device_id: string;
  device_name: string;
  platform: string;
  status: string;
  fcm_token?: string;
  last_active: string;
  created_at?: string;
  revoked_at?: string | null;
}): Promise<boolean> {
  try {
    const res = await fetch(`${REST_BASE}/seeder_sessions?on_conflict=id`, {
      method: 'POST',
      headers: sbHeaders({ Prefer: 'resolution=merge-duplicates,return=minimal' }),
      body: JSON.stringify(row),
    });
    return res.ok;
  } catch {
    return false;
  }
}

export async function getSessionFromSupabase(docId: string): Promise<any | null> {
  try {
    const res = await fetch(
      `${REST_BASE}/seeder_sessions?id=eq.${encodeURIComponent(docId)}&select=*&limit=1`,
      { headers: sbHeaders() }
    );
    if (!res.ok) return null;
    const rows = await res.json();
    return Array.isArray(rows) && rows.length > 0 ? rows[0] : null;
  } catch {
    return null;
  }
}

export async function fetchActiveMobileSessionsFromSupabase(userId: string): Promise<any[]> {
  try {
    const res = await fetch(
      `${REST_BASE}/seeder_sessions?user_id=eq.${encodeURIComponent(userId)}&status=eq.active&platform=in.(android,ios)&select=*`,
      { headers: sbHeaders() }
    );
    if (!res.ok) return [];
    const rows = await res.json();
    return Array.isArray(rows) ? rows : [];
  } catch {
    return [];
  }
}

export async function createLoginChallengeInSupabase(row: {
  id: string;
  user_id: string;
  code: string;
  status: string;
  device_name: string;
  created_at: string;
  expires_at: string;
}): Promise<boolean> {
  try {
    const res = await fetch(`${REST_BASE}/seeder_login_challenges?on_conflict=id`, {
      method: 'POST',
      headers: sbHeaders({ Prefer: 'resolution=merge-duplicates,return=minimal' }),
      body: JSON.stringify(row),
    });
    return res.ok;
  } catch {
    return false;
  }
}

export async function getLoginChallengeFromSupabase(challengeId: string): Promise<any | null> {
  try {
    const res = await fetch(
      `${REST_BASE}/seeder_login_challenges?id=eq.${encodeURIComponent(challengeId)}&select=*&limit=1`,
      { headers: sbHeaders(), cache: 'no-store' }
    );
    if (!res.ok) return null;
    const rows = await res.json();
    return Array.isArray(rows) && rows.length > 0 ? rows[0] : null;
  } catch {
    return null;
  }
}

export async function updateLoginChallengeStatusInSupabase(
  challengeId: string,
  status: 'approved' | 'denied' | 'expired'
): Promise<boolean> {
  try {
    const res = await fetch(
      `${REST_BASE}/seeder_login_challenges?id=eq.${encodeURIComponent(challengeId)}`,
      {
        method: 'PATCH',
        headers: sbHeaders({ Prefer: 'return=minimal' }),
        body: JSON.stringify({ status }),
      }
    );
    return res.ok;
  } catch {
    return false;
  }
}
