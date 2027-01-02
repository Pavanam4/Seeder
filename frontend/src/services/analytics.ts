import type { UserProfile } from '../types';

const RTDB_BASE =
  'https://playmusic-1bcca-default-rtdb.asia-southeast1.firebasedatabase.app/seeder_analytics';

const VISITOR_ID_KEY = 'seeder_web_visitor_id_v1';
const FIRST_SEEN_KEY = 'seeder_web_first_seen_v1';

export type WebPageViewType =
  | 'web-player'
  | 'mobile-download'
  | 'download-site'
  | 'qr-auth'
  | 'email-verify'
  | 'email-reset';

let _pageLoadTracked = false;
let _currentPageView: WebPageViewType = 'web-player';
let _currentUser: UserProfile | null = null;
let _currentTrack: {
  id: string;
  title: string;
  artist: string;
  thumbnailUrl?: string;
} | null = null;
let _isPlaying = false;

function randomId(prefix: string): string {
  try {
    if (typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function') {
      return `${prefix}_${crypto.randomUUID().replace(/-/g, '').slice(0, 16)}`;
    }
  } catch {
    // ignore
  }
  return `${prefix}_${Math.random().toString(36).slice(2, 10)}${Date.now().toString(36)}`;
}

export function getOrCreateWebVisitorId(): string {
  try {
    let id = localStorage.getItem(VISITOR_ID_KEY);
    if (!id) {
      id = randomId('wv');
      localStorage.setItem(VISITOR_ID_KEY, id);
    }
    return id;
  } catch {
    return randomId('wv');
  }
}

function getLocalDateKey(): string {
  const d = new Date();
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, '0');
  const day = String(d.getDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}

function safeKey(raw: string): string {
  return String(raw || '').replace(/[^a-zA-Z0-9_-]/g, '_');
}

function detectEnvironment() {
  if (typeof navigator === 'undefined' || typeof window === 'undefined') {
    return {
      deviceType: 'desktop',
      os: 'Unknown',
      browser: 'Unknown',
      screenSize: '0x0',
      timezone: 'UTC',
      language: 'en',
    };
  }
  const ua = navigator.userAgent || '';
  const isMobile =
    /Android|webOS|iPhone|iPad|iPod|BlackBerry|IEMobile|Opera Mini/i.test(ua) ||
    window.innerWidth <= 820;

  let os = 'Desktop';
  if (/Android/i.test(ua)) os = 'Android';
  else if (/iPhone|iPad|iPod/i.test(ua)) os = 'iOS';
  else if (/Windows/i.test(ua)) os = 'Windows';
  else if (/Macintosh|Mac OS X/i.test(ua)) os = 'macOS';
  else if (/Linux/i.test(ua)) os = 'Linux';

  let browser = 'Browser';
  if (/Edg\//i.test(ua)) browser = 'Edge';
  else if (/OPR\/|Opera/i.test(ua)) browser = 'Opera';
  else if (/Chrome|CriOS/i.test(ua)) browser = 'Chrome';
  else if (/Firefox|FxiOS/i.test(ua)) browser = 'Firefox';
  else if (/Safari/i.test(ua)) browser = 'Safari';

  let timezone = 'UTC';
  try {
    timezone = Intl.DateTimeFormat().resolvedOptions().timeZone || 'UTC';
  } catch {
    // ignore
  }

  return {
    deviceType: isMobile ? 'mobile' : 'desktop',
    os,
    browser,
    screenSize: `${window.screen?.width || window.innerWidth}x${window.screen?.height || window.innerHeight}`,
    timezone,
    language: navigator.language || 'en',
  };
}

function rtdbPatch(path: string, body: Record<string, any>, keepalive = true) {
  return fetch(`${RTDB_BASE}/${path}.json`, {
    method: 'PATCH',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
    keepalive,
  }).catch(() => {});
}

const svInc = (n = 1) => ({ '.sv': { increment: n } });

export function setAnalyticsUser(user: UserProfile | null) {
  _currentUser = user;
  if (!_pageLoadTracked || !user) return;
  const visitorId = getOrCreateWebVisitorId();
  const now = new Date().toISOString();
  const todayKey = getLocalDateKey();

  rtdbPatch(`web_visitors/${visitorId}`, {
    userId: user.id || '',
    userName: user.displayName || 'Listener',
    userEmail: user.email || '',
    userProvider: user.provider || 'google',
    lastSeenAt: now,
  });

  if (user.id) {
    rtdbPatch(`accounts/${safeKey(user.id)}`, {
      userId: user.id,
      displayName: user.displayName || 'Listener',
      email: user.email || '',
      provider: user.provider || 'google',
      lastSeenAt: now,
      lastSeenDate: todayKey,
      isPlaying: _isPlaying,
      ...(_currentTrack
        ? {
            currentTrackId: _currentTrack.id,
            currentTrackTitle: _currentTrack.title,
            currentTrackArtist: _currentTrack.artist,
            currentTrackThumb: _currentTrack.thumbnailUrl || '',
          }
        : {}),
    });
  }
}

export function setAnalyticsPlayback(
  track: { id: string; title: string; artist: string; thumbnailUrl?: string } | null,
  isPlaying: boolean
) {
  _currentTrack = track
    ? {
        id: track.id,
        title: track.title,
        artist: track.artist,
        thumbnailUrl: track.thumbnailUrl,
      }
    : null;
  _isPlaying = Boolean(isPlaying);

  if (!_pageLoadTracked) return;
  const visitorId = getOrCreateWebVisitorId();
  const now = new Date().toISOString();

  const playbackPatch: Record<string, any> = {
    isPlaying: _isPlaying,
    isOnline: true,
    lastSeenAt: now,
    currentTrackId: _currentTrack?.id || '',
    currentTrackTitle: _currentTrack?.title || '',
    currentTrackArtist: _currentTrack?.artist || '',
    currentTrackThumb: _currentTrack?.thumbnailUrl || '',
    nowPlaying: _currentTrack
      ? {
          id: _currentTrack.id,
          title: _currentTrack.title,
          artist: _currentTrack.artist,
          thumbnailUrl: _currentTrack.thumbnailUrl || '',
          isPlaying: _isPlaying,
          updatedAt: now,
        }
      : null,
  };
  if (_currentUser) {
    playbackPatch.userId = _currentUser.id || '';
    playbackPatch.userName = _currentUser.displayName || 'Listener';
    playbackPatch.userEmail = _currentUser.email || '';
    playbackPatch.userProvider = _currentUser.provider || 'google';
  }
  rtdbPatch(`web_visitors/${visitorId}`, playbackPatch, true);

  if (_currentUser?.id) {
    rtdbPatch(`accounts/${safeKey(_currentUser.id)}`, {
      lastSeenAt: now,
      isPlaying: _isPlaying,
      currentTrackId: _currentTrack?.id || '',
      currentTrackTitle: _currentTrack?.title || '',
      currentTrackArtist: _currentTrack?.artist || '',
      currentTrackThumb: _currentTrack?.thumbnailUrl || '',
    });
  }
}

export async function trackWebsiteOpen(pageView: WebPageViewType): Promise<void> {
  _currentPageView = pageView;
  if (_pageLoadTracked) {
    sendWebPresenceHeartbeat(true);
    return;
  }
  _pageLoadTracked = true;

  const visitorId = getOrCreateWebVisitorId();
  const now = new Date().toISOString();
  const todayKey = getLocalDateKey();
  const env = detectEnvironment();

  let firstSeenAt = now;
  let firstSeenDate = todayKey;
  let isUniqueVisitor = false;
  try {
    const existingFirst = localStorage.getItem(FIRST_SEEN_KEY);
    if (existingFirst) {
      firstSeenAt = existingFirst;
      const parsed = new Date(existingFirst);
      if (!Number.isNaN(parsed.getTime())) {
        firstSeenDate = `${parsed.getFullYear()}-${String(parsed.getMonth() + 1).padStart(2, '0')}-${String(parsed.getDate()).padStart(2, '0')}`;
      }
    } else {
      isUniqueVisitor = true;
      localStorage.setItem(FIRST_SEEN_KEY, now);
    }
  } catch {
    // ignore
  }

  const referrer =
    typeof document !== 'undefined' ? (document.referrer || '').slice(0, 200) : '';
  const path =
    typeof window !== 'undefined'
      ? `${window.location.pathname}${window.location.search}`.slice(0, 120)
      : '/';

  const visitorPayload: Record<string, any> = {
    visitorId,
    pageView,
    path,
    deviceType: env.deviceType,
    os: env.os,
    browser: env.browser,
    screenSize: env.screenSize,
    timezone: env.timezone,
    language: env.language,
    referrer,
    firstSeenAt,
    firstSeenDate,
    lastSeenAt: now,
    isOnline: true,
    openCount: svInc(1),
  };
  if (_currentUser) {
    visitorPayload.userId = _currentUser.id || '';
    visitorPayload.userName = _currentUser.displayName || 'Listener';
    visitorPayload.userEmail = _currentUser.email || '';
  }

  const statsPayload: Record<string, any> = {
    lastOpenAt: now,
    lastPageView: pageView,
    lastDeviceType: env.deviceType,
    lastDayKey: todayKey,
    totalOpens: svInc(1),
    [`daily_${todayKey}`]: svInc(1),
  };
  if (isUniqueVisitor) {
    statsPayload.uniqueVisitors = svInc(1);
    statsPayload[`dailyNewVisitors_${todayKey}`] = svInc(1);
  }
  if (env.deviceType === 'mobile') {
    statsPayload.mobileWebOpens = svInc(1);
  } else {
    statsPayload.desktopOpens = svInc(1);
  }
  if (pageView === 'download-site' || pageView === 'mobile-download') {
    statsPayload.downloadPageOpens = svInc(1);
  }
  if (pageView === 'web-player') {
    statsPayload.webPlayerOpens = svInc(1);
  }

  await Promise.all([
    rtdbPatch(`web_visitors/${visitorId}`, visitorPayload, true),
    rtdbPatch('web_stats', statsPayload, true),
  ]);
}

export function sendWebPresenceHeartbeat(online: boolean, keepalive = false) {
  const visitorId = getOrCreateWebVisitorId();
  const now = new Date().toISOString();
  const payload: Record<string, any> = {
    pageView: _currentPageView,
    isOnline: online,
    isPlaying: online ? _isPlaying : false,
    lastSeenAt: now,
    ...(_currentTrack
      ? {
          currentTrackId: _currentTrack.id,
          currentTrackTitle: _currentTrack.title,
          currentTrackArtist: _currentTrack.artist,
          currentTrackThumb: _currentTrack.thumbnailUrl || '',
        }
      : {}),
  };
  if (_currentUser) {
    payload.userId = _currentUser.id || '';
    payload.userName = _currentUser.displayName || 'Listener';
    payload.userEmail = _currentUser.email || '';
    payload.userProvider = _currentUser.provider || 'google';
  }
  rtdbPatch(`web_visitors/${visitorId}`, payload, keepalive);
}

export function trackApkDownloadClick(sourcePage: string) {
  const visitorId = getOrCreateWebVisitorId();
  const now = new Date().toISOString();
  const todayKey = getLocalDateKey();
  rtdbPatch(
    `web_visitors/${visitorId}`,
    {
      apkDownloaded: true,
      apkDownloadedAt: now,
      apkDownloadSource: sourcePage,
      lastSeenAt: now,
      apkClickCount: svInc(1),
    },
    true
  );
  rtdbPatch(
    'web_stats',
    {
      lastApkDownloadAt: now,
      lastApkDownloadSource: sourcePage,
      apkDownloadClicks: svInc(1),
      [`dailyApkClicks_${todayKey}`]: svInc(1),
    },
    true
  );
}
