import React from 'react';
import {
  Play,
  Pause,
  SkipBack,
  SkipForward,
  Shuffle,
  Repeat,
  Repeat1,
  Heart,
  Car,
  X,
  Disc3,
  Loader2,
} from 'lucide-react';
import type { MusicTrack, RepeatMode, YTPlayerStateName } from '../types';
import { getTrackArtwork, handleTrackImageError } from '../utils/artwork';

interface CarModeOverlayProps {
  isOpen: boolean;
  onClose: () => void;
  currentTrack: MusicTrack | null;
  isPlaying: boolean;
  playerState: YTPlayerStateName;
  currentTime: number;
  duration: number;
  isShuffle: boolean;
  repeatMode: RepeatMode;
  isLiked: boolean;
  onTogglePlay: () => void;
  onPrevTrack: () => void;
  onNextTrack: () => void;
  onSeek: (seconds: number) => void;
  onToggleShuffle: () => void;
  onCycleRepeat: () => void;
  onToggleLike: (track: MusicTrack) => void;
}

function formatTime(sec: number): string {
  if (!Number.isFinite(sec) || sec < 0) return '0:00';
  const s = Math.floor(sec);
  const mins = Math.floor(s / 60);
  const rem = s % 60;
  return `${mins}:${rem < 10 ? '0' : ''}${rem}`;
}

export const CarModeOverlay: React.FC<CarModeOverlayProps> = ({
  isOpen,
  onClose,
  currentTrack,
  isPlaying,
  playerState,
  currentTime,
  duration,
  isShuffle,
  repeatMode,
  isLiked,
  onTogglePlay,
  onPrevTrack,
  onNextTrack,
  onSeek,
  onToggleShuffle,
  onCycleRepeat,
  onToggleLike,
}) => {
  if (!isOpen) return null;

  const isLoading = playerState === 'BUFFERING';
  const art = currentTrack ? getTrackArtwork(currentTrack) : '';
  const safeDuration = duration > 0 ? duration : 0;
  const pct = safeDuration > 0 ? Math.min(100, Math.max(0, (currentTime / safeDuration) * 100)) : 0;

  return (
    <div className="car-mode-overlay" role="dialog" aria-modal="true" aria-label="Car Mode">
      {art && (
        <div
          className="car-mode-backdrop"
          style={{ backgroundImage: `url(${art})` }}
          aria-hidden="true"
        />
      )}
      <div className="car-mode-scrim" aria-hidden="true" />

      <div className="car-mode-top-bar">
        <div className="car-mode-pill-badge">
          <Car size={16} />
          <span>Car Mode</span>
        </div>
        <button
          type="button"
          className="car-mode-exit-btn"
          onClick={onClose}
          aria-label="Exit Car Mode"
        >
          <X size={18} />
          <span>Exit</span>
        </button>
      </div>

      {!currentTrack ? (
        <div className="car-mode-empty">
          <Disc3 size={64} className="car-mode-empty-icon" />
          <h2>No track playing</h2>
          <p>Start a song, then open Car Mode for large, driver-friendly controls.</p>
          <button type="button" className="car-mode-exit-btn is-primary" onClick={onClose}>
            Browse Music
          </button>
        </div>
      ) : (
        <div className="car-mode-content">
          <div className="car-mode-art-wrap">
            <img
              src={art}
              alt={currentTrack.title}
              className="car-mode-art"
              onError={handleTrackImageError}
            />
          </div>

          <div className="car-mode-controls-pane">
            <div className="car-mode-meta-row">
              <div className="car-mode-text">
                <h2 className="car-mode-title">{currentTrack.title}</h2>
                <p className="car-mode-artist">{currentTrack.artist}</p>
              </div>
              <button
                type="button"
                className={`car-mode-icon-btn ${isLiked ? 'is-liked' : ''}`}
                onClick={() => onToggleLike(currentTrack)}
                aria-label={isLiked ? 'Remove from Liked Songs' : 'Like song'}
              >
                <Heart size={28} fill={isLiked ? 'currentColor' : 'none'} />
              </button>
            </div>

            <div className="car-mode-progress">
              <div className="car-mode-slider-wrap">
                <div className="car-mode-slider-track">
                  <div className="car-mode-slider-fill" style={{ width: `${pct}%` }} />
                </div>
                <input
                  type="range"
                  min={0}
                  max={safeDuration || 100}
                  step={1}
                  value={safeDuration > 0 ? Math.min(currentTime, safeDuration) : 0}
                  onChange={(e) => onSeek(Number(e.target.value))}
                  className="car-mode-slider-input"
                  aria-label="Seek track"
                />
              </div>
              <div className="car-mode-times">
                <span>{formatTime(currentTime)}</span>
                <span>{formatTime(safeDuration)}</span>
              </div>
            </div>

            <div className="car-mode-transport">
              <button
                type="button"
                className={`car-mode-side-btn ${isShuffle ? 'is-active' : ''}`}
                onClick={onToggleShuffle}
                aria-label="Toggle Shuffle"
              >
                <Shuffle size={24} />
              </button>

              <button
                type="button"
                className="car-mode-skip-btn"
                onClick={onPrevTrack}
                aria-label="Previous track"
              >
                <SkipBack size={34} fill="currentColor" />
              </button>

              <button
                type="button"
                className="car-mode-play-btn"
                onClick={onTogglePlay}
                aria-label={isPlaying ? 'Pause' : 'Play'}
              >
                {isLoading ? (
                  <Loader2 size={38} className="car-mode-spin" />
                ) : isPlaying ? (
                  <Pause size={38} fill="currentColor" />
                ) : (
                  <Play size={38} fill="currentColor" style={{ marginLeft: 4 }} />
                )}
              </button>

              <button
                type="button"
                className="car-mode-skip-btn"
                onClick={onNextTrack}
                aria-label="Next track"
              >
                <SkipForward size={34} fill="currentColor" />
              </button>

              <button
                type="button"
                className={`car-mode-side-btn ${repeatMode !== 'off' ? 'is-active' : ''}`}
                onClick={onCycleRepeat}
                aria-label="Cycle Repeat"
              >
                {repeatMode === 'one' ? <Repeat1 size={24} /> : <Repeat size={24} />}
              </button>
            </div>
          </div>
        </div>
      )}
    </div>
  );
};
