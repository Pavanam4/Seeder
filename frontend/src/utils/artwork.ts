import type { MusicTrack } from '../types';

/**
 * Premium sleek vinyl album artwork used when a track has no artwork or network fails.
 * Dark aesthetic matching the app with vinyl grooves, center label, and music note.
 */
export const DEFAULT_ALBUM_ART = `data:image/svg+xml;utf8,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 300 300' width='100%25' height='100%25'%3E%3Cdefs%3E%3ClinearGradient id='bg' x1='0%25' y1='0%25' x2='100%25' y2='100%25'%3E%3Cstop offset='0%25' stop-color='%2318181f'/%3E%3Cstop offset='100%25' stop-color='%230e0e12'/%3E%3C/linearGradient%3E%3CradialGradient id='vinyl' cx='50%25' cy='50%25' r='50%25'%3E%3Cstop offset='40%25' stop-color='%23222630'/%3E%3Cstop offset='70%25' stop-color='%23161820'/%3E%3Cstop offset='100%25' stop-color='%230c0d12'/%3E%3C/radialGradient%3E%3ClinearGradient id='accent' x1='0%25' y1='0%25' x2='100%25' y2='100%25'%3E%3Cstop offset='0%25' stop-color='%231db954'/%3E%3Cstop offset='100%25' stop-color='%23107a34'/%3E%3C/linearGradient%3E%3C/defs%3E%3Crect width='300' height='300' fill='url(%23bg)'/%3E%3Ccircle cx='150' cy='150' r='118' fill='url(%23vinyl)' stroke='%23282b36' stroke-width='2'/%3E%3Ccircle cx='150' cy='150' r='98' fill='none' stroke='%23272935' stroke-width='1.5' stroke-dasharray='3,4'/%3E%3Ccircle cx='150' cy='150' r='78' fill='none' stroke='%23272935' stroke-width='1.5' stroke-dasharray='4,5'/%3E%3Ccircle cx='150' cy='150' r='58' fill='none' stroke='%23252733' stroke-width='1'/%3E%3Ccircle cx='150' cy='150' r='42' fill='url(%23accent)'/%3E%3Ccircle cx='150' cy='150' r='12' fill='%230c0d12'/%3E%3Cpath d='M146 137v17.5a6.5 6.5 0 1 1-5-6.3v-13.2l18-4.5v16.5a6.5 6.5 0 1 1-5-6.3V133z' fill='%23ffffff' opacity='0.95'/%3E%3C/svg%3E`;

const LEGACY_MIC_URL_SUBSTRING = 'photo-1511671782779-c97d3d27a1d4';

/**
 * Extracts an 11-character YouTube video ID from a track ID or YouTube URL.
 */
export function extractYouTubeVideoId(track?: Partial<MusicTrack> | null): string | null {
  if (!track) return null;

  if (typeof track.id === 'string' && /^[a-zA-Z0-9_-]{11}$/.test(track.id)) {
    return track.id;
  }

  if (typeof track.youtubeUrl === 'string') {
    const match = track.youtubeUrl.match(/(?:v=|\/embed\/|\/watch\?v=|\/v\/|youtu\.be\/|\/shorts\/)([a-zA-Z0-9_-]{11})/);
    if (match && match[1]) {
      return match[1];
    }
  }

  return null;
}

/**
 * Returns a high-quality artwork URL for a track, proactively avoiding
 * the repeated vintage microphone stock photo and utilizing YouTube's reliable
 * CDN thumbnails whenever a video ID is available.
 */
export function getTrackArtwork(track?: Partial<MusicTrack> | null): string {
  if (!track) return DEFAULT_ALBUM_ART;

  const rawUrl = track.thumbnailUrl?.trim();
  const videoId = extractYouTubeVideoId(track);

  // If a valid custom or high-res thumbnail exists and isn't the legacy mic image, use it
  if (rawUrl && !rawUrl.includes(LEGACY_MIC_URL_SUBSTRING)) {
    return rawUrl;
  }

  // If we have an 11-char YouTube ID, use YouTube's high quality default thumbnail
  if (videoId) {
    return `https://i.ytimg.com/vi/${videoId}/hqdefault.jpg`;
  }

  return DEFAULT_ALBUM_ART;
}

/**
 * Multi-stage error recovery handler for <img> elements:
 * 1. If high-res (e.g. maxresdefault.jpg or googleusercontent) fails and track has a YouTube ID,
 *    try YouTube's guaranteed 'hqdefault.jpg'.
 * 2. If 'hqdefault.jpg' fails, try 'mqdefault.jpg'.
 * 3. Finally, fall back to the stylish dark vinyl placeholder.
 * Never displays the stock microphone photo.
 */
export function handleTrackImageError(
  e: React.SyntheticEvent<HTMLImageElement, Event>,
  track?: Partial<MusicTrack> | null
): void {
  const img = e.currentTarget;
  const videoId = extractYouTubeVideoId(track);
  const currentStage = img.dataset.errStage || '0';

  if (currentStage === '0' && videoId) {
    const hqUrl = `https://i.ytimg.com/vi/${videoId}/hqdefault.jpg`;
    if (img.src !== hqUrl) {
      img.dataset.errStage = '1';
      img.src = hqUrl;
      return;
    }
  }

  if ((currentStage === '0' || currentStage === '1') && videoId) {
    const mqUrl = `https://i.ytimg.com/vi/${videoId}/mqdefault.jpg`;
    if (img.src !== mqUrl) {
      img.dataset.errStage = '2';
      img.src = mqUrl;
      return;
    }
  }

  img.dataset.errStage = 'final';
  img.src = DEFAULT_ALBUM_ART;
}

/**
 * Cleanses a track by replacing any lingering microphone fallback image with
 * the official YouTube thumbnail (hqdefault.jpg) or the default vinyl artwork.
 */
export function cleanseTrack(track: MusicTrack): MusicTrack {
  if (!track) return track;

  const rawThumb = track.thumbnailUrl || '';
  const isMicImage = rawThumb.includes(LEGACY_MIC_URL_SUBSTRING);
  const videoId = extractYouTubeVideoId(track);

  if (isMicImage || !rawThumb) {
    const newThumb = videoId
      ? `https://i.ytimg.com/vi/${videoId}/hqdefault.jpg`
      : DEFAULT_ALBUM_ART;

    return {
      ...track,
      thumbnailUrl: newThumb,
    };
  }

  return track;
}

/**
 * Sanitizes an array of tracks, ensuring none have the microphone photo.
 */
export function cleanseTrackList(tracks: MusicTrack[]): MusicTrack[] {
  if (!Array.isArray(tracks)) return [];
  return tracks.map(cleanseTrack);
}
