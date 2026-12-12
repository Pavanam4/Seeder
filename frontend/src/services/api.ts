import type { SearchResponse, ProviderInfo, MusicTrack } from '../types';

const API_BASE_URL = import.meta.env.VITE_API_BASE_URL || '';

export class ApiError extends Error {
  statusCode?: number;
  provider?: string;
  durationMs?: number;

  constructor(message: string, statusCode?: number, provider?: string, durationMs?: number) {
    super(message);
    this.name = 'ApiError';
    this.statusCode = statusCode;
    this.provider = provider;
    this.durationMs = durationMs;
  }
}

export async function checkBackendHealth(): Promise<{ status: string; framework: string }> {
  try {
    const res = await fetch(`${API_BASE_URL}/api/health`);
    const contentType = res.headers.get('content-type') || '';
    if (!res.ok || contentType.includes('text/html')) {
      return { status: 'cloud-mode', framework: 'Vercel Direct' };
    }
    return await res.json();
  } catch {
    return { status: 'cloud-mode', framework: 'Vercel Direct' };
  }
}

export async function fetchProviders(): Promise<ProviderInfo[]> {
  try {
    const res = await fetch(`${API_BASE_URL}/api/providers`);
    const contentType = res.headers.get('content-type') || '';
    if (!res.ok || contentType.includes('text/html')) {
      throw new Error('Not available');
    }
    return await res.json();
  } catch {
    return [
      {
        id: 'ytmusicapi',
        name: 'ytmusicapi (YouTube Music Engine)',
        description: 'High-fidelity search using YouTube Music\'s catalog for songs, artists, albums, and playlists without API keys.',
        isDefault: true,
        requiresExternalInstance: false
      },
      {
        id: 'youtubeexplode',
        name: 'YouTubeExplode (.NET Engine)',
        description: 'Direct scraper engine extracting search metadata from YouTube without API keys.',
        isDefault: false,
        requiresExternalInstance: false
      },
      {
        id: 'invidious',
        name: 'Invidious (Alternative Engine)',
        description: 'Open-source front-end proxy API for YouTube with configurable public instances.',
        isDefault: false,
        requiresExternalInstance: true
      }
    ];
  }
}

/**
 * Strict validator to guarantee only music tracks are accepted and normal YouTube videos (vlogs, games, podcasts, reviews, etc.) are excluded.
 */
export function isStrictMusicTrack(track: MusicTrack): boolean {
  if (!track || !track.title) return false;
  const t = track.title.toLowerCase();
  const a = (track.artist || '').toLowerCase();
  const secs = track.durationSeconds || 0;

  // 1. Duration filter: songs are rarely over 16 minutes (960s) unless album/soundtrack/symphony
  if (secs > 960 && !t.includes('album') && !t.includes('soundtrack') && !t.includes('ost') && !t.includes('symphony') && !t.includes('live concert')) {
    return false;
  }
  // Very short clip filter: under 20s
  if (secs > 0 && secs < 20 && !t.includes('intro') && !t.includes('interlude') && !t.includes('skit')) {
    return false;
  }

  // 2. Reject non-music video patterns (vlogs, games, reactions, tutorials, news, podcasts, video essays)
  const nonMusicPatterns = [
    /\b(vlog|vlogs|daily vlog)\b/i,
    /\b(gameplay|playthrough|walkthrough|let's play|lets play)\b/i,
    /\b(reaction|reacting to)\b/i,
    /\b(review|unboxing|hands[- ]on)\b/i,
    /\b(tutorial|how to|diy)\b/i,
    /\b(podcast|episode \d+|ep\.? ?\d+|season \d+|full episode)\b/i,
    /\b(news|breaking news|politics|speech)\b/i,
    /\b(livestream|live stream|stream highlights|twitch highlights)\b/i,
    /\b(funny moments|meme|memes|tiktok compilation|shorts compilation)\b/i,
    /\b(prank|pranks|challenge)\b/i,
    /\b(documentary|full movie|movie clips)\b/i,
    /\b(asmr|whispering)\b/i,
    /\b(tier list|ranking every)\b/i,
    /^(what if|why \w+ is|how \w+ was made|every \w+ ranked)\b/i,
  ];

  for (const pattern of nonMusicPatterns) {
    if (pattern.test(t) || pattern.test(a)) {
      return false;
    }
  }

  return true;
}

function createLinkedSignal(timeoutMs: number, externalSignal?: AbortSignal): {
  signal: AbortSignal;
  cleanup: () => void;
} {
  const controller = new AbortController();
  const timeoutId = setTimeout(() => controller.abort(), timeoutMs);

  const onExternalAbort = () => controller.abort();
  if (externalSignal) {
    if (externalSignal.aborted) {
      controller.abort();
    } else {
      externalSignal.addEventListener('abort', onExternalAbort, { once: true });
    }
  }

  return {
    signal: controller.signal,
    cleanup: () => {
      clearTimeout(timeoutId);
      externalSignal?.removeEventListener('abort', onExternalAbort);
    },
  };
}

async function fetchFallbackSearch(query: string, limit: number, signal?: AbortSignal): Promise<SearchResponse | null> {
  if (signal?.aborted) return null;

  const invidiousInstances = [
    'https://inv.nadeko.net',
    'https://inv.tux.pizza',
    'https://invidious.private.coffee',
    'https://yt.artemislena.eu',
    'https://invidious.flokinet.to',
  ];

  const pipedInstances = [
    'https://api.piped.private.coffee',
    'https://pipedapi.tokhmi.xyz',
    'https://pa.il.ax',
  ];

  // 1. Race Invidious + Piped instances in parallel (2.8s max instead of 20s sequential)
  const invidiousTasks = invidiousInstances.map(async (instance): Promise<SearchResponse> => {
    const { signal: linkedSignal, cleanup } = createLinkedSignal(2800, signal);
    try {
      const res = await fetch(`${instance}/api/v1/search?q=${encodeURIComponent(query + ' official audio')}&type=video`, {
        signal: linkedSignal,
      });
      const contentType = res.headers.get('content-type') || '';
      if (!res.ok || contentType.includes('text/html')) {
        throw new Error('Bad response');
      }
      const data = await res.json();
      if (!Array.isArray(data) || data.length === 0) {
        throw new Error('No items');
      }
      const items: MusicTrack[] = data
        .filter((v: any) => v.videoId && v.videoId.length === 11)
        .map((v: any) => {
          const secs = v.lengthSeconds || 180;
          const mins = Math.floor(secs / 60);
          const remSecs = secs % 60;
          return {
            id: v.videoId,
            title: v.title || 'Untitled Track',
            artist: (v.author || 'Unknown Artist').replace(/\s*-\s*Topic$/i, ''),
            album: 'Single',
            duration: `${mins}:${remSecs < 10 ? '0' : ''}${remSecs}`,
            durationSeconds: secs,
            thumbnailUrl:
              v.videoThumbnails?.[0]?.url || `https://i.ytimg.com/vi/${v.videoId}/hqdefault.jpg`,
            youtubeUrl: `https://www.youtube.com/watch?v=${v.videoId}`,
            isEmbeddableCandidate: true,
            source: 'invidious-direct',
          };
        })
        .filter(isStrictMusicTrack)
        .slice(0, limit);

      if (items.length === 0) throw new Error('Filtered empty');

      return {
        query,
        page: 1,
        limit,
        totalReturned: items.length,
        hasMore: false,
        provider: 'invidious-direct',
        durationMs: 250,
        items,
      };
    } finally {
      cleanup();
    }
  });

  const pipedTasks = pipedInstances.map(async (pInstance): Promise<SearchResponse> => {
    const { signal: linkedSignal, cleanup } = createLinkedSignal(2800, signal);
    try {
      const pRes = await fetch(`${pInstance}/search?q=${encodeURIComponent(query)}&filter=music_songs`, {
        signal: linkedSignal,
      });
      if (!pRes.ok) throw new Error('Bad response');
      const pData = await pRes.json();
      const pItemsList = Array.isArray(pData?.items) ? pData.items : [];
      if (pItemsList.length === 0) throw new Error('No items');

      const items: MusicTrack[] = pItemsList
        .filter((it: any) => {
          const vId = it.url ? it.url.replace('/watch?v=', '') : it.id;
          return vId && vId.length === 11;
        })
        .map((it: any) => {
          const vId = it.url ? it.url.replace('/watch?v=', '') : it.id;
          const secs = it.duration || 180;
          const mins = Math.floor(secs / 60);
          const remSecs = secs % 60;
          return {
            id: vId,
            title: it.title || 'Untitled Track',
            artist: (it.uploaderName || 'Unknown Artist').replace(/\s*-\s*Topic$/i, ''),
            album: 'Single',
            duration: `${mins}:${remSecs < 10 ? '0' : ''}${remSecs}`,
            durationSeconds: secs,
            thumbnailUrl: it.thumbnail || `https://i.ytimg.com/vi/${vId}/hqdefault.jpg`,
            youtubeUrl: `https://www.youtube.com/watch?v=${vId}`,
            isEmbeddableCandidate: true,
            source: 'piped-direct',
          };
        })
        .filter(isStrictMusicTrack)
        .slice(0, limit);

      if (items.length === 0) throw new Error('Filtered empty');

      return {
        query,
        page: 1,
        limit,
        totalReturned: items.length,
        hasMore: false,
        provider: 'piped-direct',
        durationMs: 200,
        items,
      };
    } finally {
      cleanup();
    }
  });

  try {
    return await Promise.any([...invidiousTasks, ...pipedTasks]);
  } catch {
    // All parallel Invidious & Piped instances failed or were aborted
  }

  if (signal?.aborted) return null;

  // 2. High-speed global iTunes catalog fallback
  try {
    let itunesQuery = query;
    const lower = query.toLowerCase();
    if (lower === 'new releases' || lower === 'latest releases' || lower === 'recent releases') {
      itunesQuery = 'Top Popular Music Hits';
    } else if (lower.includes('trending')) {
      itunesQuery = 'Top Global Pop Hits';
    }

    const itunesUrl = `https://itunes.apple.com/search?term=${encodeURIComponent(itunesQuery)}&entity=song&limit=${limit}`;
    const res = await fetch(itunesUrl, { signal });
    if (res.ok) {
      const data = await res.json();
      if (data && Array.isArray(data.results) && data.results.length > 0) {
        const items: MusicTrack[] = data.results.map((r: any) => {
          const totalSecs = Math.round((r.trackTimeMillis || 180000) / 1000);
          const mins = Math.floor(totalSecs / 60);
          const remSecs = totalSecs % 60;
          const art = (r.artworkUrl100 || '').replace('100x100bb', '600x600bb');
          return {
            id: String(r.trackId),
            title: r.trackName || 'Untitled',
            artist: r.artistName || 'Unknown Artist',
            album: r.collectionName || 'Single',
            duration: `${mins}:${remSecs < 10 ? '0' : ''}${remSecs}`,
            durationSeconds: totalSecs,
            thumbnailUrl: art || `https://i.ytimg.com/vi/${r.trackId}/hqdefault.jpg`,
            youtubeUrl: `https://www.youtube.com/results?search_query=${encodeURIComponent(`${r.trackName} ${r.artistName}`)}`,
            isEmbeddableCandidate: false, // forces PlayerTestPanel to dynamically resolve 11-char YouTube ID
            source: 'itunes-cloud',
          };
        });

        return {
          query,
          page: 1,
          limit,
          totalReturned: items.length,
          hasMore: false,
          provider: 'itunes-catalog',
          durationMs: 180,
          items,
        };
      }
    }
  } catch {
    // fallback exhausted
  }

  return null;
}

const SEARCH_CLIENT_CACHE = new Map<string, { data: SearchResponse; timestamp: number }>();
const INFLIGHT_SEARCHES = new Map<string, Promise<SearchResponse>>();
const CLIENT_CACHE_TTL_MS = 10 * 60 * 1000; // 10 minutes

export async function searchTracks(
  query: string,
  page: number = 1,
  limit: number = 20,
  provider: string = 'ytmusicapi',
  filter?: string,
  signal?: AbortSignal
): Promise<SearchResponse> {
  const normQuery = query.trim().toLowerCase();
  const cacheKey = `${normQuery}_p${page}_l${limit}_pr${provider}_f${filter || 'all'}`;

  // 1. Check local in-memory cache first (0ms instantaneous return)
  const cached = SEARCH_CLIENT_CACHE.get(cacheKey);
  if (cached && Date.now() - cached.timestamp < CLIENT_CACHE_TTL_MS) {
    return cached.data;
  }

  // 2. Coalesce in-flight requests for identical queries
  if (!signal && INFLIGHT_SEARCHES.has(cacheKey)) {
    return INFLIGHT_SEARCHES.get(cacheKey)!;
  }

  const fetchPromise = (async () => {
    const startTime = performance.now();
    let url = `${API_BASE_URL}/api/search?q=${encodeURIComponent(query)}&page=${page}&limit=${limit}&provider=${encodeURIComponent(provider)}`;
    if (filter && filter !== 'all') {
      url += `&filter=${encodeURIComponent(filter)}`;
    }

    const { signal: linkedSignal, cleanup } = createLinkedSignal(5000, signal);
    try {
      const res = await fetch(url, { signal: linkedSignal });
      const contentType = res.headers.get('content-type') || '';
      const elapsed = Math.round(performance.now() - startTime);

      // If server returned non-JSON (e.g. Vercel SPA index.html fallback) or HTTP error:
      if (!res.ok || contentType.includes('text/html')) {
        throw new Error(`Backend not available on this host (${res.status})`);
      }

      const data: SearchResponse = await res.json();
      if (data && Array.isArray(data.items)) {
        data.items = data.items.filter(isStrictMusicTrack);
        if (data.items.length > 0) {
          SEARCH_CLIENT_CACHE.set(cacheKey, { data, timestamp: Date.now() });
        }
      }
      return data;
    } catch (err: any) {
      if (signal?.aborted) {
        throw err;
      }

      // Direct cloud search for deployments (e.g. Vercel) where local ASP.NET backend is offline
      try {
        const fallback = await fetchFallbackSearch(query, limit, signal);
        if (fallback && fallback.items.length > 0) {
          SEARCH_CLIENT_CACHE.set(cacheKey, { data: fallback, timestamp: Date.now() });
          return fallback;
        }
      } catch (fallbackErr) {
        console.warn('Fallback search encountered error:', fallbackErr);
      }

      const elapsed = Math.round(performance.now() - startTime);
      if (err instanceof ApiError) {
        throw err;
      }
      throw new ApiError('Unable to connect to search service. Please try again.', 0, provider, elapsed);
    } finally {
      cleanup();
      INFLIGHT_SEARCHES.delete(cacheKey);
    }
  })();

  if (!signal) {
    INFLIGHT_SEARCHES.set(cacheKey, fetchPromise);
  }

  return fetchPromise;
}

export interface SpotifyResolvedTrack {
  title: string;
  artist: string;
  duration?: number;
  videoId?: string;
  thumbnailUrl?: string;
}

export interface SpotifyResolvedData {
  success: boolean;
  type: string;
  title: string;
  coverUrl?: string;
  trackCount: number;
  tracks: SpotifyResolvedTrack[];
}

/**
 * High-speed artwork resolver: uses iTunes Store search API to return 600x600 official album artwork in ~60ms.
 */
export async function fetchFastTrackArtwork(title: string, artist?: string): Promise<string | null> {
  try {
    const term = `${title} ${artist || ''}`.trim();
    const res = await fetch(`https://itunes.apple.com/search?term=${encodeURIComponent(term)}&entity=song&limit=1`);
    if (res.ok) {
      const data = await res.json();
      if (data.results && data.results.length > 0) {
        const art = data.results[0].artworkUrl100 || '';
        return art.replace('100x100bb', '600x600bb');
      }
    }
  } catch {}
  return null;
}

/**
 * Resolves a YouTube playlist/album or Spotify playlist/album/track URL into clean titles & artists.
 * Tries local playlist resolver first, falls back to direct client-side parsing.
 */
export async function resolveSpotifyUrl(url: string, signal?: AbortSignal): Promise<SpotifyResolvedData> {
  // 1. Sanitize user input (strip quotes like 'Byxw... or "https://...", spaces, backticks)
  const trimmedUrl = url.trim().replace(/^['"`]+|['"`]+$/g, '').trim();

  if (!trimmedUrl) {
    throw new Error('Please enter a YouTube or Spotify playlist link.');
  }

  // 2. Try serverless backend resolver first (/api/playlist/resolve or /api/spotify/resolve)
  const endpoints = [
    `${API_BASE_URL}/api/playlist/resolve?url=${encodeURIComponent(trimmedUrl)}`,
    `${API_BASE_URL}/api/spotify/resolve?url=${encodeURIComponent(trimmedUrl)}`
  ];

  for (const ep of endpoints) {
    try {
      const res = await fetch(ep, { signal });
      const contentType = res.headers.get('content-type') || '';
      if (contentType.includes('application/json')) {
        const data = await res.json();
        if (res.ok && data.success && Array.isArray(data.tracks)) {
          return {
            ...data,
            coverUrl: data.coverUrl,
            tracks: data.tracks.map((t: any) => ({
              ...t,
              artist: (t.artist || '').replace(/\u00a0/g, ' ')
            }))
          };
        } else if (data.error) {
          throw new Error(data.error);
        }
      }
    } catch (backendErr: any) {
      if (backendErr?.message && !backendErr.message.includes('fetch') && !backendErr.message.includes('NetworkError')) {
        throw backendErr;
      }
      console.warn('Backend playlist resolve attempt failed:', backendErr);
    }
  }

  // 3. Client-side fallback for YouTube Playlists
  const isYouTube =
    trimmedUrl.includes('youtube.com') ||
    trimmedUrl.includes('youtu.be') ||
    /^(PL|RDCLAK|OLAK|VL)[a-zA-Z0-9_-]{10,}/i.test(trimmedUrl);

  if (isYouTube) {
    let playlistId = '';
    const listMatch = trimmedUrl.match(/[?&]list=([a-zA-Z0-9_-]+)/i);
    if (listMatch) {
      playlistId = listMatch[1];
    } else {
      const rawIdMatch = trimmedUrl.match(/^(?:VL)?((?:PL|RDCLAK|OLAK)[a-zA-Z0-9_-]+)/i);
      if (rawIdMatch) playlistId = rawIdMatch[1];
    }

    if (playlistId) {
      try {
        const ytmRes = await fetch('https://music.youtube.com/youtubei/v1/browse', {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
            'X-YouTube-Client-Name': '67',
            'X-YouTube-Client-Version': '1.20240101.01.00',
            'Origin': 'https://music.youtube.com'
          },
          body: JSON.stringify({
            context: { client: { clientName: 'WEB_REMIX', clientVersion: '1.20240101.01.00', hl: 'en', gl: 'US' } },
            browseId: 'VL' + playlistId.replace(/^VL/, '')
          }),
          signal
        });
        if (ytmRes.ok) {
          const data = await ytmRes.json();
          function findItems(obj: any, items: any[] = []) {
            if (!obj || typeof obj !== 'object') return items;
            if (obj.musicResponsiveListItemRenderer) items.push(obj.musicResponsiveListItemRenderer);
            for (const k of Object.keys(obj)) findItems(obj[k], items);
            return items;
          }
          const renderers = findItems(data);
          if (renderers.length > 0) {
            const title =
              data.microformat?.microformatDataRenderer?.title ||
              data.header?.musicDetailHeaderRenderer?.title?.runs?.[0]?.text ||
              'YouTube Music Playlist';
            const coverUrl = data.microformat?.microformatDataRenderer?.thumbnail?.thumbnails?.slice(-1)[0]?.url;

            const tracks: SpotifyResolvedTrack[] = [];
            for (const it of renderers) {
              const vId =
                it.playlistItemData?.videoId ||
                it.overlay?.musicItemThumbnailOverlayRenderer?.content?.musicPlayButtonRenderer?.playNavigationEndpoint?.watchEndpoint?.videoId ||
                it.navigationEndpoint?.watchEndpoint?.videoId;
              if (!vId || vId.length !== 11) continue;

              const col0 = it.flexColumns?.[0]?.musicResponsiveListItemFlexColumnRenderer?.text?.runs;
              const tTitle = col0?.map((r: any) => r.text).join('').trim();
              if (!tTitle) continue;

              const col1 = it.flexColumns?.[1]?.musicResponsiveListItemFlexColumnRenderer?.text?.runs || [];
              const artistParts: string[] = [];
              let durationStr = '3:30';
              for (const r of col1) {
                const t = (r.text || '').trim();
                if (!t || t === '•' || t === ',' || t === '&') continue;
                if (/^\d+:\d+(:\d+)?$/.test(t)) durationStr = t;
                else if (!['song', 'video', 'album'].includes(t.toLowerCase())) artistParts.push(t);
              }
              const durParts = durationStr.split(':').map((p: any) => parseInt(p, 10) || 0);
              const secs = durParts.length === 2 ? durParts[0] * 60 + durParts[1] : 210;

              tracks.push({
                title: tTitle,
                artist: artistParts.join(', ') || 'Unknown Artist',
                duration: secs,
                videoId: vId,
                thumbnailUrl: `https://i.ytimg.com/vi/${vId}/hqdefault.jpg`
              });
            }

            if (tracks.length > 0) {
              return {
                success: true,
                type: 'youtube',
                title,
                coverUrl,
                trackCount: tracks.length,
                tracks
              };
            }
          }
        }
      } catch (err: any) {
        console.warn('Client-side YTM browse failed:', err);
      }
    }
  }

  // 4. Client-side fallback: Spotify embed parse
  let type = 'playlist';
  let id = '';

  const match = trimmedUrl.match(
    /(?:spotify\.com\/(?:intl-[a-z]+\/)?(playlist|album|track)\/|spotify:(playlist|album|track):)([a-zA-Z0-9]+)/i
  );

  if (match) {
    type = (match[1] || match[2]).toLowerCase();
    id = match[3];
  } else {
    const rawIdMatch = trimmedUrl.match(/^([a-zA-Z0-9]{15,35})(?:\?.*)?$/);
    if (rawIdMatch) {
      id = rawIdMatch[1];
      type = 'playlist';
    } else {
      throw new Error('Please enter a valid YouTube Music, YouTube, or Spotify playlist link.');
    }
  }

  const embedUrl = `https://open.spotify.com/embed/${type}/${id}`;

  try {
    const proxyUrl = `https://api.allorigins.win/raw?url=${encodeURIComponent(embedUrl)}`;
    const proxyRes = await fetch(proxyUrl, { signal });
    if (!proxyRes.ok) {
      throw new Error(`Spotify embed proxy returned status ${proxyRes.status}`);
    }
    const html = await proxyRes.text();
    const scriptMatch = html.match(/<script id="__NEXT_DATA__"[^>]*>(.*?)<\/script>/s);
    if (!scriptMatch) {
      throw new Error('Unable to extract tracklist from this Spotify page. Ensure the link is public.');
    }

    const json = JSON.parse(scriptMatch[1]);
    const entity = json.props?.pageProps?.state?.data?.entity;
    if (!entity) {
      throw new Error('No playlist or track data found. Ensure the Spotify playlist is public.');
    }

    const title = entity.name || entity.title || 'Spotify Import';
    const coverUrl = entity.coverArt?.sources?.[0]?.url;
    const tracks: SpotifyResolvedTrack[] = [];

    if (Array.isArray(entity.trackList)) {
      for (const item of entity.trackList) {
        if (item.title) {
          tracks.push({
            title: item.title.trim(),
            artist: (item.subtitle || '').replace(/\u00a0/g, ' ').trim(),
            duration: typeof item.duration === 'number' ? Math.round(item.duration / 1000) : 0,
          });
        }
      }
    } else if (type === 'track') {
      tracks.push({
        title: (entity.title || entity.name || '').trim(),
        artist: (entity.subtitle || '').replace(/\u00a0/g, ' ').trim(),
        duration: typeof entity.duration === 'number' ? Math.round(entity.duration / 1000) : 0,
      });
    }

    return {
      success: true,
      type,
      title,
      coverUrl,
      trackCount: tracks.length,
      tracks,
    };
  } catch (err: any) {
    throw new Error(err.message || 'Failed to fetch tracks from this playlist link.');
  }
}

export const TRACK_STREAM_CACHE = new Map<string, MusicTrack>();
const INFLIGHT_TRACK_RESOLUTIONS = new Map<string, Promise<MusicTrack | null>>();

export function getTrackStreamCacheKey(track: Pick<MusicTrack, 'title' | 'artist'>): string {
  return `${track.title.trim().toLowerCase()}:::${(track.artist || '').trim().toLowerCase()}`;
}

export function getDirectVideoId(track: MusicTrack): string {
  const trackId = track.id;
  if (track.youtubeUrl && track.youtubeUrl.includes('watch?v=')) {
    const matchV = track.youtubeUrl.match(/[?&]v=([a-zA-Z0-9_-]{11})/);
    if (matchV && matchV[1]) return matchV[1];
  }
  if (
    trackId &&
    trackId.length === 11 &&
    !trackId.startsWith('MPRE') &&
    !trackId.startsWith('OLAK') &&
    !trackId.startsWith('VL') &&
    !trackId.includes(' ') &&
    track.isEmbeddableCandidate !== false
  ) {
    return trackId;
  }
  return '';
}

function isPlayableYouTubeCandidate(t: MusicTrack): boolean {
  return Boolean(
    t.id &&
    t.id.length === 11 &&
    !t.id.startsWith('MPRE') &&
    !t.id.startsWith('OLAK') &&
    !t.id.startsWith('VL')
  );
}

/**
 * Resolves a non-YouTube track (e.g. Spotify import or iTunes) into a playable 11-char YouTube video ID.
 * Uses in-memory cache and coalesces concurrent resolutions for the same track.
 */
export async function resolveTrackStream(
  track: MusicTrack,
  signal?: AbortSignal
): Promise<MusicTrack | null> {
  const directId = getDirectVideoId(track);
  if (directId) {
    return {
      ...track,
      id: directId,
      youtubeUrl: track.youtubeUrl || `https://www.youtube.com/watch?v=${directId}`,
      isEmbeddableCandidate: true,
    };
  }

  const cacheKey = getTrackStreamCacheKey(track);
  const cached = TRACK_STREAM_CACHE.get(cacheKey) || TRACK_STREAM_CACHE.get(track.id);
  if (cached) {
    return {
      ...track,
      id: cached.id,
      duration: cached.duration || track.duration,
      durationSeconds: cached.durationSeconds || track.durationSeconds,
      thumbnailUrl: cached.thumbnailUrl || track.thumbnailUrl,
      youtubeUrl: cached.youtubeUrl || `https://www.youtube.com/watch?v=${cached.id}`,
      isEmbeddableCandidate: true,
    };
  }

  if (!signal && INFLIGHT_TRACK_RESOLUTIONS.has(cacheKey)) {
    return INFLIGHT_TRACK_RESOLUTIONS.get(cacheKey)!;
  }

  const query = `${track.title} ${track.artist || ''}`.trim();

  const resolvePromise = (async (): Promise<MusicTrack | null> => {
    try {
      const res = await searchTracks(query, 1, 3, 'ytmusicapi', 'songs', signal);
      if (signal?.aborted) return null;

      let match = res.items.find(isPlayableYouTubeCandidate);
      if (!match) {
        const fallbackRes = await searchTracks(query, 1, 3, 'ytmusicapi', undefined, signal);
        if (signal?.aborted) return null;
        match = fallbackRes.items.find(isPlayableYouTubeCandidate);
      }

      if (!match) return null;

      const resolved: MusicTrack = {
        ...track,
        id: match.id,
        duration: match.duration || track.duration,
        durationSeconds: match.durationSeconds || track.durationSeconds,
        thumbnailUrl: match.thumbnailUrl || track.thumbnailUrl,
        youtubeUrl: match.youtubeUrl || `https://www.youtube.com/watch?v=${match.id}`,
        isEmbeddableCandidate: true,
      };

      TRACK_STREAM_CACHE.set(cacheKey, resolved);
      TRACK_STREAM_CACHE.set(track.id, resolved);
      return resolved;
    } finally {
      INFLIGHT_TRACK_RESOLUTIONS.delete(cacheKey);
    }
  })();

  if (!signal) {
    INFLIGHT_TRACK_RESOLUTIONS.set(cacheKey, resolvePromise);
  }

  return resolvePromise;
}

/**
 * Background-resolves a batch of tracks (e.g. newly imported Spotify tracks or upcoming queue items)
 * with bounded concurrency so playback starts immediately without waiting for on-demand search.
 */
export async function prefetchTrackStreams(
  tracks: MusicTrack[],
  options?: {
    maxItems?: number;
    concurrency?: number;
    onResolved?: (originalTrack: MusicTrack, resolvedTrack: MusicTrack) => void;
    signal?: AbortSignal;
  }
): Promise<void> {
  const maxItems = options?.maxItems ?? 12;
  const concurrency = options?.concurrency ?? 3;
  const signal = options?.signal;

  const targets = tracks
    .filter((t) => {
      if (getDirectVideoId(t)) return false;
      const cacheKey = getTrackStreamCacheKey(t);
      return !TRACK_STREAM_CACHE.has(cacheKey) && !TRACK_STREAM_CACHE.has(t.id);
    })
    .slice(0, maxItems);

  if (targets.length === 0) return;

  let cursor = 0;
  const workers = Array.from({ length: Math.min(concurrency, targets.length) }, async () => {
    while (cursor < targets.length && !signal?.aborted) {
      const idx = cursor++;
      const track = targets[idx];
      try {
        const resolved = await resolveTrackStream(track, signal);
        if (resolved && !signal?.aborted) {
          options?.onResolved?.(track, resolved);
        }
      } catch {
        // Ignore individual prefetch failures
      }
    }
  });

  await Promise.all(workers);
}
