/**
 * Offline Audio Storage & Management Service
 *
 * Implements high-performance IndexedDB caching for full offline playback.
 * Stores audio binary streams and album artwork locally on the device so users
 * can listen to music completely without an internet connection.
 */

import type { MusicTrack } from '../types';

export interface OfflineTrackItem {
  id: string;
  title: string;
  artist: string;
  album?: string;
  duration?: string;
  durationSeconds?: number;
  thumbnailUrl: string;
  youtubeUrl?: string;
  audioBlob: Blob;
  artworkBlob?: Blob;
  audioMime: string;
  sizeBytes: number;
  downloadedAt: number;
}

const DB_NAME = 'seeder_offline_music_db';
const DB_VERSION = 1;
const STORE_NAME = 'offline_tracks';

let dbInstance: IDBDatabase | null = null;
let dbPromise: Promise<IDBDatabase> | null = null;

function getDb(): Promise<IDBDatabase> {
  if (dbInstance) return Promise.resolve(dbInstance);
  if (dbPromise) return dbPromise;

  dbPromise = new Promise((resolve, reject) => {
    if (typeof window === 'undefined' || !window.indexedDB) {
      reject(new Error('IndexedDB is not supported on this device.'));
      return;
    }

    const request = indexedDB.open(DB_NAME, DB_VERSION);

    request.onupgradeneeded = (event) => {
      const db = (event.target as IDBOpenDBRequest).result;
      if (!db.objectStoreNames.contains(STORE_NAME)) {
        const store = db.createObjectStore(STORE_NAME, { keyPath: 'id' });
        store.createIndex('downloadedAt', 'downloadedAt', { unique: false });
        store.createIndex('title', 'title', { unique: false });
        store.createIndex('artist', 'artist', { unique: false });
      }
    };

    request.onsuccess = () => {
      dbInstance = request.result;
      dbInstance.onversionchange = () => {
        dbInstance?.close();
        dbInstance = null;
        dbPromise = null;
      };
      resolve(dbInstance);
    };

    request.onerror = () => {
      dbPromise = null;
      reject(request.error || new Error('Failed to open offline database.'));
    };
  });

  return dbPromise;
}

/**
 * Check if a track is available offline
 */
export async function isOfflineTrack(id: string): Promise<boolean> {
  try {
    const db = await getDb();
    return new Promise((resolve) => {
      const tx = db.transaction(STORE_NAME, 'readonly');
      const store = tx.objectStore(STORE_NAME);
      const req = store.count(id);
      req.onsuccess = () => resolve(req.result > 0);
      req.onerror = () => resolve(false);
    });
  } catch {
    return false;
  }
}

/**
 * Get all offline downloaded tracks
 */
export async function getOfflineTracks(): Promise<OfflineTrackItem[]> {
  try {
    const db = await getDb();
    return new Promise((resolve, reject) => {
      const tx = db.transaction(STORE_NAME, 'readonly');
      const store = tx.objectStore(STORE_NAME);
      const req = store.getAll();
      req.onsuccess = () => {
        const items: OfflineTrackItem[] = req.result || [];
        // Sort newest download first
        items.sort((a, b) => b.downloadedAt - a.downloadedAt);
        resolve(items);
      };
      req.onerror = () => reject(req.error);
    });
  } catch (e) {
    console.warn('Error fetching offline tracks:', e);
    return [];
  }
}

/**
 * Get a single offline track by ID
 */
export async function getOfflineTrack(id: string): Promise<OfflineTrackItem | null> {
  try {
    const db = await getDb();
    return new Promise((resolve) => {
      const tx = db.transaction(STORE_NAME, 'readonly');
      const store = tx.objectStore(STORE_NAME);
      const req = store.get(id);
      req.onsuccess = () => resolve(req.result || null);
      req.onerror = () => resolve(null);
    });
  } catch {
    return null;
  }
}

/**
 * Generate a playable blob URL for an offline track
 */
export async function getOfflineAudioUrl(id: string): Promise<string | null> {
  const item = await getOfflineTrack(id);
  if (!item || !item.audioBlob) return null;
  try {
    return URL.createObjectURL(item.audioBlob);
  } catch (e) {
    console.warn('Could not create ObjectURL for offline track:', e);
    return null;
  }
}

/**
 * Remove any corrupted or placeholder tracks (<250KB) from offline storage
 */
export async function purgeCorruptedTracks(): Promise<number> {
  try {
    const tracks = await getOfflineTracks();
    let purged = 0;
    for (const t of tracks) {
      if (!t.audioBlob || t.audioBlob.size < 250000) {
        await removeOfflineTrack(t.id);
        purged++;
      }
    }
    if (purged > 0) {
      window.dispatchEvent(new CustomEvent('seeder:offline-updated', { detail: { action: 'purged' } }));
    }
    return purged;
  } catch {
    return 0;
  }
}

/**
 * Download a track for offline playback
 */
export async function downloadTrackForOffline(
  track: MusicTrack,
  onProgress?: (percent: number) => void
): Promise<OfflineTrackItem> {
  // 0. If already downloaded with real audio (>250KB), skip download immediately
  const existing = await getOfflineTrack(track.id);
  if (existing && existing.audioBlob && existing.audioBlob.size > 250000) {
    if (onProgress) onProgress(100);
    return existing;
  }

  // Extract or resolve valid 11-char video ID
  let videoId = track.id;
  if (track.youtubeUrl && track.youtubeUrl.includes('watch?v=')) {
    const m = track.youtubeUrl.match(/[?&]v=([a-zA-Z0-9_-]{11})/);
    if (m && m[1]) videoId = m[1];
  }

  const queryText = `${track.title} ${track.artist || ''}`.trim();
  const queryParam = encodeURIComponent(queryText);

  // If videoId is synthetic (e.g. Spotify 'sp_...'), resolve via search API first
  if (!videoId || videoId.length !== 11) {
    try {
      const searchRes = await fetch(`/api/search?q=${queryParam}&limit=1`, {
        signal: AbortSignal.timeout(6000),
      });
      if (searchRes.ok) {
        const searchData = await searchRes.json();
        const items = searchData.items || searchData || [];
        if (items.length > 0 && items[0].id && items[0].id.length === 11) {
          videoId = items[0].id;
        }
      }
    } catch (e) {
      console.warn('Track pre-search resolution failed, continuing with query:', e);
    }
  }

  // 1. Fetch audio stream binary
  if (onProgress) onProgress(20);

  let audioBlob: Blob | null = null;
  let audioMime = 'audio/mp4';

  // Strategy A: Direct Proxied audio stream (bypasses browser CORS & IP binding)
  try {
    const streamRes = await fetch(`/api/stream?id=${encodeURIComponent(videoId)}&q=${queryParam}&proxy=true`, {
      signal: AbortSignal.timeout(90000),
    });
    const contentType = streamRes.headers.get('content-type') || '';
    if (streamRes.ok && !contentType.includes('application/json')) {
      const blob = await streamRes.blob();
      if (blob.size > 250000) {
        audioBlob = blob;
        audioMime = contentType || 'audio/mp4';
      }
    }
  } catch (e) {
    console.warn('Proxied stream fetch failed, trying direct stream resolution:', e);
  }

  // Strategy B: Direct Stream URL resolution (Invidious / Piped URL fetch)
  if (!audioBlob || audioBlob.size < 250000) {
    try {
      const res = await fetch(`/api/stream?id=${encodeURIComponent(videoId)}&q=${queryParam}`, {
        signal: AbortSignal.timeout(15000),
      });
      if (res.ok) {
        const data = await res.json();
        if (data.streamUrl) {
          if (onProgress) onProgress(45);
          const directRes = await fetch(data.streamUrl, {
            signal: AbortSignal.timeout(90000),
          });
          const contentType = directRes.headers.get('content-type') || '';
          if (directRes.ok && !contentType.includes('application/json')) {
            const blob = await directRes.blob();
            if (blob.size > 250000) {
              audioBlob = blob;
              audioMime = contentType || data.mimeType || 'audio/mp4';
            }
          }
        }
      }
    } catch (e) {
      console.warn('Direct stream fetch failed:', e);
    }
  }

  if (onProgress) onProgress(75);

  // Real audio stream is required — do not save fake dummy silent files
  if (!audioBlob || audioBlob.size < 250000) {
    throw new Error(`Unable to download audio stream for "${track.title}".`);
  }

  // 2. Fetch cover artwork binary for full offline rendering
  let artworkBlob: Blob | undefined = undefined;
  if (track.thumbnailUrl) {
    try {
      const artRes = await fetch(track.thumbnailUrl, { mode: 'cors', signal: AbortSignal.timeout(4000) });
      if (artRes.ok) {
        artworkBlob = await artRes.blob();
      }
    } catch {
      // Non-critical: offline placeholder will be used if artwork fetch fails
    }
  }

  if (onProgress) onProgress(85);

  const offlineItem: OfflineTrackItem = {
    id: track.id,
    title: track.title,
    artist: track.artist || 'Unknown Artist',
    album: track.album || '',
    duration: track.duration || '3:30',
    durationSeconds: track.durationSeconds || 210,
    thumbnailUrl: track.thumbnailUrl || '/assets/default-art.png',
    youtubeUrl: track.youtubeUrl,
    audioBlob,
    artworkBlob,
    audioMime,
    sizeBytes: audioBlob.size + (artworkBlob ? artworkBlob.size : 0),
    downloadedAt: Date.now(),
  };

  // 3. Save into IndexedDB
  const db = await getDb();
  await new Promise<void>((resolve, reject) => {
    const tx = db.transaction(STORE_NAME, 'readwrite');
    const store = tx.objectStore(STORE_NAME);
    const req = store.put(offlineItem);
    req.onsuccess = () => resolve();
    req.onerror = () => reject(req.error);
  });

  if (onProgress) onProgress(100);

  // Notify listeners that offline database changed
  window.dispatchEvent(new CustomEvent('seeder:offline-updated', { detail: { id: track.id, action: 'added' } }));

  return offlineItem;
}

export interface CollectionDownloadProgress {
  collectionId: string;
  collectionName: string;
  totalTracks: number;
  completedTracks: number;
  failedTracks: number;
  currentTrackTitle: string;
  currentTrackArtist: string;
  percent: number;
  isComplete: boolean;
  isCancelled: boolean;
  errors: string[];
}

/**
 * Auto-download an entire collection (playlist or liked songs) for offline playback
 */
export async function downloadCollectionForOffline(
  collectionId: string,
  collectionName: string,
  tracks: MusicTrack[],
  onProgress?: (progress: CollectionDownloadProgress) => void,
  cancelSignal?: { cancelled: boolean }
): Promise<CollectionDownloadProgress> {
  const total = tracks.length;
  let completed = 0;
  let failed = 0;
  const errors: string[] = [];

  const progress: CollectionDownloadProgress = {
    collectionId,
    collectionName,
    totalTracks: total,
    completedTracks: 0,
    failedTracks: 0,
    currentTrackTitle: tracks[0]?.title || '',
    currentTrackArtist: tracks[0]?.artist || '',
    percent: 0,
    isComplete: false,
    isCancelled: false,
    errors,
  };

  if (total === 0) {
    progress.isComplete = true;
    progress.percent = 100;
    if (onProgress) onProgress({ ...progress });
    return progress;
  }

  // Iterate through tracks and download sequentially to ensure stable network bandwidth
  for (let i = 0; i < tracks.length; i++) {
    if (cancelSignal?.cancelled) {
      progress.isCancelled = true;
      if (onProgress) onProgress({ ...progress });
      return progress;
    }

    const track = tracks[i];
    progress.currentTrackTitle = track.title;
    progress.currentTrackArtist = track.artist || '';
    progress.percent = Math.round((i / total) * 100);
    if (onProgress) onProgress({ ...progress });

    try {
      await downloadTrackForOffline(track);
      completed++;
    } catch (err: any) {
      console.warn(`Failed downloading offline track ${track.title}:`, err);
      failed++;
      errors.push(`${track.title}: ${err.message || 'Stream error'}`);
    }

    progress.completedTracks = completed;
    progress.failedTracks = failed;
    progress.percent = Math.round(((i + 1) / total) * 100);
    if (onProgress) onProgress({ ...progress });
  }

  progress.isComplete = true;
  progress.percent = 100;
  if (onProgress) onProgress({ ...progress });
  return progress;
}

/**
 * Remove a track from offline storage
 */
export async function removeOfflineTrack(id: string): Promise<void> {
  const db = await getDb();
  await new Promise<void>((resolve, reject) => {
    const tx = db.transaction(STORE_NAME, 'readwrite');
    const store = tx.objectStore(STORE_NAME);
    const req = store.delete(id);
    req.onsuccess = () => resolve();
    req.onerror = () => reject(req.error);
  });

  window.dispatchEvent(new CustomEvent('seeder:offline-updated', { detail: { id, action: 'removed' } }));
}

/**
 * Get offline storage summary (count and total megabytes)
 */
export async function getOfflineStorageStats(): Promise<{ count: number; totalBytes: number; formattedSize: string }> {
  const tracks = await getOfflineTracks();
  const totalBytes = tracks.reduce((acc, t) => acc + (t.sizeBytes || 0), 0);

  let formattedSize = '0 MB';
  if (totalBytes > 1024 * 1024 * 1024) {
    formattedSize = `${(totalBytes / (1024 * 1024 * 1024)).toFixed(1)} GB`;
  } else {
    formattedSize = `${(totalBytes / (1024 * 1024)).toFixed(1)} MB`;
  }

  return {
    count: tracks.length,
    totalBytes,
    formattedSize,
  };
}

/**
 * Convert OfflineTrackItem to MusicTrack
 */
export function offlineItemToMusicTrack(item: OfflineTrackItem): MusicTrack {
  let thumb = item.thumbnailUrl;
  if (item.artworkBlob) {
    try {
      thumb = URL.createObjectURL(item.artworkBlob);
    } catch {}
  }

  return {
    id: item.id,
    title: item.title,
    artist: item.artist,
    album: item.album,
    duration: item.duration,
    durationSeconds: item.durationSeconds,
    thumbnailUrl: thumb,
    youtubeUrl: item.youtubeUrl || `https://www.youtube.com/watch?v=${item.id}`,
    isEmbeddableCandidate: true,
  };
}
