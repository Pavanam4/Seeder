import React, { useState, useEffect } from 'react';
import type { MusicTrack } from '../types';
import { Play, Heart, Plus, Download, CheckCircle, Loader2 } from 'lucide-react';
import { getTrackArtwork, handleTrackImageError } from '../utils/artwork';
import {
  isOfflineTrack,
  downloadTrackForOffline,
  removeOfflineTrack,
} from '../services/offlineStorage';

interface TrackCardProps {
  track: MusicTrack;
  isActive: boolean;
  onSelectTrack: (track: MusicTrack) => void;
  isLiked?: boolean;
  onToggleLike?: (track: MusicTrack) => void;
  onOpenAddToPlaylist?: (track: MusicTrack) => void;
}

export const TrackCard: React.FC<TrackCardProps> = ({
  track,
  isActive,
  onSelectTrack,
  isLiked = false,
  onToggleLike,
  onOpenAddToPlaylist,
}) => {
  const [isDownloaded, setIsDownloaded] = useState<boolean>(false);
  const [isDownloading, setIsDownloading] = useState<boolean>(false);

  useEffect(() => {
    let isCurrent = true;
    isOfflineTrack(track.id).then((downloaded) => {
      if (isCurrent) setIsDownloaded(downloaded);
    });

    const handleOfflineUpdate = (e: any) => {
      if (e.detail?.id === track.id) {
        setIsDownloaded(e.detail.action === 'added');
      }
    };
    window.addEventListener('seeder:offline-updated', handleOfflineUpdate);

    return () => {
      isCurrent = false;
      window.removeEventListener('seeder:offline-updated', handleOfflineUpdate);
    };
  }, [track.id]);

  const handleToggleDownload = async (e: React.MouseEvent) => {
    e.stopPropagation();
    if (isDownloading) return;

    if (isDownloaded) {
      try {
        await removeOfflineTrack(track.id);
        setIsDownloaded(false);
      } catch (err) {
        console.warn('Failed to remove offline track:', err);
      }
    } else {
      setIsDownloading(true);
      try {
        await downloadTrackForOffline(track);
        setIsDownloaded(true);
      } catch (err) {
        console.warn('Failed to download track for offline:', err);
      } finally {
        setIsDownloading(false);
      }
    }
  };

  return (
    <div
      className={`pro-media-card ${isActive ? 'is-active-playback' : ''}`}
      onClick={() => onSelectTrack(track)}
      title={`Play ${track.title}`}
    >
      <div className="media-card-cover-wrapper">
        <img
          src={getTrackArtwork(track)}
          alt={track.title}
          className="media-card-image"
          loading="lazy"
          onError={(e) => handleTrackImageError(e, track)}
        />

        {track.duration && (
          <span className="media-card-duration-badge">{track.duration}</span>
        )}

        <button
          type="button"
          className="media-card-hover-play-btn"
          onClick={(e) => {
            e.stopPropagation();
            onSelectTrack(track);
          }}
          title={`Play ${track.title}`}
          aria-label={`Play ${track.title}`}
        >
          <Play size={20} fill="#05240c" color="#05240c" style={{ marginLeft: 2 }} />
        </button>
      </div>

      <div className="media-card-content">
        <h4 className="media-card-song-title" title={track.title}>
          {track.title}
        </h4>
        <span className="media-card-artist-name" title={track.artist}>
          {track.artist}
        </span>
        {track.album && (
          <span className="media-card-album-name" title={track.album}>
            {track.album}
          </span>
        )}
      </div>

      <div className="media-card-action-bar">
        {onToggleLike && (
          <button
            type="button"
            className={`media-quick-action-btn ${isLiked ? 'is-liked' : ''}`}
            onClick={(e) => {
              e.stopPropagation();
              onToggleLike(track);
            }}
            title={isLiked ? 'Remove from Liked Songs' : 'Save to Liked Songs'}
          >
            <Heart size={16} fill={isLiked ? 'var(--accent-primary)' : 'none'} />
          </button>
        )}

        {/* Offline Download Action */}
        <button
          type="button"
          className={`media-quick-action-btn ${isDownloaded ? 'is-offline-saved' : ''}`}
          onClick={handleToggleDownload}
          title={
            isDownloading
              ? 'Downloading for offline...'
              : isDownloaded
              ? 'Downloaded (saved offline) • Click to remove'
              : 'Download for offline playback'
          }
        >
          {isDownloading ? (
            <Loader2 size={15} className="spin-slow" />
          ) : isDownloaded ? (
            <CheckCircle size={15} color="#22c55e" />
          ) : (
            <Download size={15} />
          )}
        </button>

        {onOpenAddToPlaylist && (
          <button
            type="button"
            className="media-quick-action-btn"
            onClick={(e) => {
              e.stopPropagation();
              onOpenAddToPlaylist(track);
            }}
            title="Add to playlist"
          >
            <Plus size={16} />
          </button>
        )}
      </div>
    </div>
  );
};
