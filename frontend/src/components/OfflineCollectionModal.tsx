import React, { useState, useEffect, useRef, useMemo } from 'react';
import {
  DownloadCloud,
  X,
  Heart,
  ListMusic,
  CheckCircle,
  Play,
  WifiOff,
  Sparkles,
  ArrowRight,
  HardDrive,
  Loader2,
  AlertCircle,
  Minimize2,
} from 'lucide-react';
import type { Playlist, MusicTrack } from '../types';
import {
  downloadCollectionForOffline,
  getOfflineTracks,
  type CollectionDownloadProgress,
  type OfflineTrackItem,
} from '../services/offlineStorage';

export interface OfflineCollectionItem {
  id: string;
  name: string;
  type: 'liked' | 'playlist' | 'all';
  coverUrl?: string;
  tracks: MusicTrack[];
  isCustom?: boolean;
}

interface OfflineCollectionModalProps {
  isOpen: boolean;
  onClose: () => void;
  playlists: Playlist[];
  likedTracks: MusicTrack[];
  onPlayTrack?: (track: MusicTrack, queue?: MusicTrack[]) => void;
  onEnableOfflineMode: () => void;
  currentOfflineCount?: number;
  initialCollectionId?: string;
}

export const OfflineCollectionModal: React.FC<OfflineCollectionModalProps> = ({
  isOpen,
  onClose,
  playlists,
  likedTracks,
  onPlayTrack,
  onEnableOfflineMode,
  currentOfflineCount = 0,
  initialCollectionId,
}) => {
  const [offlineTrackIds, setOfflineTrackIds] = useState<Set<string>>(new Set());
  const [selectedCollection, setSelectedCollection] = useState<OfflineCollectionItem | null>(null);
  const [downloadProgress, setDownloadProgress] = useState<CollectionDownloadProgress | null>(null);
  const [isDownloading, setIsDownloading] = useState(false);
  const [isCompleted, setIsCompleted] = useState(false);
  const [isMinimized, setIsMinimized] = useState(false);
  const [downloadError, setDownloadError] = useState<string | null>(null);

  const cancelSignalRef = useRef<{ cancelled: boolean }>({ cancelled: false });

  // Load existing offline track IDs to calculate download percentages
  const refreshOfflineIds = async () => {
    try {
      const items = await getOfflineTracks();
      setOfflineTrackIds(new Set(items.map((i) => i.id)));
    } catch (e) {
      console.warn('Could not load offline IDs:', e);
    }
  };

  useEffect(() => {
    if (isOpen) {
      refreshOfflineIds();
      setIsCompleted(false);
      setDownloadProgress(null);
      setIsDownloading(false);
      setIsMinimized(false);
      cancelSignalRef.current = { cancelled: false };

      if (initialCollectionId) {
        // If a specific collection ID was passed, pre-select it
        if (initialCollectionId === 'liked') {
          handleStartDownload({
            id: 'liked',
            name: 'Liked Songs',
            type: 'liked',
            tracks: likedTracks,
          });
        } else {
          const pl = playlists.find((p) => p.id === initialCollectionId);
          if (pl) {
            handleStartDownload({
              id: pl.id,
              name: pl.name,
              type: 'playlist',
              coverUrl: pl.coverUrl,
              tracks: pl.tracks,
              isCustom: pl.isCustom,
            });
          }
        }
      }
    }
  }, [isOpen, initialCollectionId]);

  // Aggregate all collections
  const collections: OfflineCollectionItem[] = useMemo(() => {
    const list: OfflineCollectionItem[] = [];

    // 1. Liked Songs
    list.push({
      id: 'liked',
      name: 'Liked Songs',
      type: 'liked',
      tracks: likedTracks,
    });

    // 2. Playlists
    playlists.forEach((pl) => {
      list.push({
        id: pl.id,
        name: pl.name,
        type: 'playlist',
        coverUrl: pl.coverUrl,
        tracks: pl.tracks,
        isCustom: pl.isCustom,
      });
    });

    return list;
  }, [playlists, likedTracks]);

  // Total tracks across library
  const allTracks = useMemo(() => {
    const map = new Map<string, MusicTrack>();
    likedTracks.forEach((t) => map.set(t.id, t));
    playlists.forEach((p) => p.tracks.forEach((t) => map.set(t.id, t)));
    return Array.from(map.values());
  }, [playlists, likedTracks]);

  // Start downloading a selected collection
  const handleStartDownload = async (collection: OfflineCollectionItem) => {
    if (collection.tracks.length === 0) {
      alert(`The collection "${collection.name}" has no tracks to download.`);
      return;
    }

    setSelectedCollection(collection);
    setIsDownloading(true);
    setIsCompleted(false);
    setDownloadError(null);
    cancelSignalRef.current = { cancelled: false };

    try {
      const result = await downloadCollectionForOffline(
        collection.id,
        collection.name,
        collection.tracks,
        (prog) => {
          setDownloadProgress({ ...prog });
        },
        cancelSignalRef.current
      );

      if (!cancelSignalRef.current.cancelled) {
        setIsDownloading(false);
        if (result.completedTracks > 0) {
          setIsCompleted(true);
          refreshOfflineIds();
          // Automatically activate offline mode on device
          onEnableOfflineMode();
        } else {
          setDownloadError(
            result.errors[0] ||
              'Unable to download audio tracks. Please check connection and try again.'
          );
        }
      }
    } catch (err: any) {
      console.error('Collection download error:', err);
      setIsDownloading(false);
      setDownloadError(err.message || 'Download failed. Please check connection and retry.');
    }
  };

  // Cancel downloading
  const handleCancelDownload = () => {
    cancelSignalRef.current.cancelled = true;
    setIsDownloading(false);
    setDownloadProgress(null);
    setSelectedCollection(null);
  };

  // Turn online / close modal directly
  const handleSkipToOffline = () => {
    onEnableOfflineMode();
    onClose();
  };

  // Play newly downloaded collection
  const handlePlayCollectionNow = () => {
    if (selectedCollection && selectedCollection.tracks.length > 0 && onPlayTrack) {
      onPlayTrack(selectedCollection.tracks[0], selectedCollection.tracks);
    }
    onEnableOfflineMode();
    onClose();
  };

  if (!isOpen) return null;

  // Floating Minimized Pill when user minimizes active download
  if (isMinimized && isDownloading && downloadProgress) {
    return (
      <div
        className="offline-mini-floating-progress"
        onClick={() => setIsMinimized(false)}
        role="button"
        tabIndex={0}
      >
        <div className="mini-progress-spinner">
          <Loader2 size={16} className="spin-animate" />
        </div>
        <div className="mini-progress-info">
          <span className="mini-progress-title">
            Downloading <strong>{downloadProgress.collectionName}</strong>
          </span>
          <span className="mini-progress-percent">
            {downloadProgress.completedTracks}/{downloadProgress.totalTracks} ({downloadProgress.percent}%)
          </span>
        </div>
        <button
          type="button"
          className="mini-progress-expand-btn"
          onClick={(e) => {
            e.stopPropagation();
            setIsMinimized(false);
          }}
          title="Expand download window"
        >
          <ArrowRight size={14} />
        </button>
      </div>
    );
  }

  return (
    <div className="offline-modal-backdrop" onClick={onClose}>
      <div
        className="offline-modal-container"
        onClick={(e) => e.stopPropagation()}
        role="dialog"
        aria-modal="true"
      >
        {/* Modal Header */}
        <div className="offline-modal-header">
          <div className="offline-header-left">
            <div className="offline-header-icon-box">
              <DownloadCloud size={24} className="offline-header-icon" />
            </div>
            <div>
              <h2 className="offline-modal-title">Turn to Offline Mode</h2>
              <p className="offline-modal-subtitle">
                Choose a collection to download to this device. You will be able to play all songs without internet.
              </p>
            </div>
          </div>
          <button
            type="button"
            className="offline-modal-close-btn"
            onClick={onClose}
            aria-label="Close"
          >
            <X size={18} />
          </button>
        </div>

        {/* Modal Body */}
        <div className="offline-modal-body">
          {/* STATE 0: DOWNLOAD ERROR */}
          {downloadError ? (
            <div className="offline-error-view">
              <div className="offline-error-icon-box">
                <AlertCircle size={44} color="#ef4444" />
              </div>
              <h3 className="offline-error-title">Download Incomplete</h3>
              <p className="offline-error-desc">{downloadError}</p>
              <div className="offline-error-actions">
                {selectedCollection && (
                  <button
                    type="button"
                    className="offline-retry-btn"
                    onClick={() => handleStartDownload(selectedCollection)}
                  >
                    <span>Retry Download</span>
                  </button>
                )}
                <button
                  type="button"
                  className="offline-back-btn"
                  onClick={() => setDownloadError(null)}
                >
                  <span>Back to Collections</span>
                </button>
              </div>
            </div>
          ) : isDownloading && downloadProgress ? (
            <div className="offline-download-active-view">
              <div className="active-download-top">
                <div className="active-download-art">
                  {selectedCollection?.type === 'liked' ? (
                    <div className="modal-liked-art-mini">
                      <Heart size={26} fill="#fff" color="#fff" />
                    </div>
                  ) : selectedCollection?.coverUrl ? (
                    <img
                      src={selectedCollection.coverUrl}
                      alt={selectedCollection.name}
                      className="modal-art-mini"
                    />
                  ) : (
                    <div className="modal-art-mini-fallback">
                      <ListMusic size={26} />
                    </div>
                  )}
                </div>
                <div className="active-download-meta">
                  <span className="active-download-badge">Downloading Collection</span>
                  <h3 className="active-download-title">{downloadProgress.collectionName}</h3>
                  <p className="active-download-sub">
                    Track {downloadProgress.completedTracks + 1} of {downloadProgress.totalTracks}
                  </p>
                </div>
              </div>

              {/* Glowing Neon Progress Bar */}
              <div className="offline-progress-track">
                <div
                  className="offline-progress-fill"
                  style={{ width: `${Math.max(downloadProgress.percent, 4)}%` }}
                />
              </div>

              <div className="offline-progress-details">
                <div className="current-track-downloading">
                  <Loader2 size={14} className="spin-animate progress-track-spin" />
                  <span className="current-track-name" title={downloadProgress.currentTrackTitle}>
                    {downloadProgress.currentTrackTitle || 'Preparing audio stream...'}
                  </span>
                  {downloadProgress.currentTrackArtist && (
                    <span className="current-track-artist">
                      • {downloadProgress.currentTrackArtist}
                    </span>
                  )}
                </div>
                <span className="progress-percent-number">{downloadProgress.percent}%</span>
              </div>

              <div className="offline-download-actions">
                <button
                  type="button"
                  className="offline-btn-secondary"
                  onClick={() => setIsMinimized(true)}
                  title="Continue downloading in background while browsing"
                >
                  <Minimize2 size={15} />
                  <span>Download in Background</span>
                </button>
                <button
                  type="button"
                  className="offline-btn-cancel"
                  onClick={handleCancelDownload}
                  title="Cancel collection download"
                >
                  <span>Cancel</span>
                </button>
              </div>
            </div>
          ) : isCompleted && selectedCollection ? (
            /* STATE 2: COMPLETED CELEBRATION */
            <div className="offline-completed-view">
              <div className="completed-glow-icon">
                <CheckCircle size={46} color="#22c55e" />
              </div>
              <h3 className="completed-title">Collection Ready Offline!</h3>
              <p className="completed-desc">
                <strong>{selectedCollection.name}</strong> has been saved directly into your device's local storage.
                Offline Mode is now active — you can play all tracks anywhere, anytime, with zero internet.
              </p>

              <div className="completed-summary-pill">
                <WifiOff size={14} color="#22c55e" />
                <span>
                  {downloadProgress?.completedTracks || selectedCollection.tracks.length} tracks offline • Device Cache
                </span>
              </div>

              <div className="completed-actions">
                <button
                  type="button"
                  className="completed-play-btn"
                  onClick={handlePlayCollectionNow}
                >
                  <Play size={16} fill="#0d1b11" color="#0d1b11" style={{ marginLeft: 2 }} />
                  <span>Start Playing Offline</span>
                </button>
                <button
                  type="button"
                  className="completed-done-btn"
                  onClick={onClose}
                >
                  <span>View Offline Library</span>
                </button>
              </div>
            </div>
          ) : (
            /* STATE 3: COLLECTION PICKER LIST */
            <div className="offline-collections-picker">
              <div className="picker-intro">
                <span>Select a collection to download:</span>
              </div>

              <div className="offline-collections-list">
                {/* Option to Download Full Library if multiple collections */}
                {collections.length > 1 && allTracks.length > 0 && (
                  <div
                    className="offline-collection-picker-card full-library-card"
                    onClick={() =>
                      handleStartDownload({
                        id: 'all',
                        name: 'Full Library (All Collections)',
                        type: 'all',
                        tracks: allTracks,
                      })
                    }
                    role="button"
                    tabIndex={0}
                  >
                    <div className="picker-card-art all-collections-art">
                      <Sparkles size={24} color="#ffffff" />
                    </div>
                    <div className="picker-card-info">
                      <div className="picker-card-title-row">
                        <span className="picker-card-title">All Collections (Full Library)</span>
                        <span className="picker-tag-pill special-tag">Full Sync</span>
                      </div>
                      <p className="picker-card-meta">
                        {allTracks.length} tracks across all playlists • ~{(allTracks.length * 3.6).toFixed(0)} MB
                      </p>
                    </div>
                    <button
                      type="button"
                      className="picker-download-btn"
                      onClick={(e) => {
                        e.stopPropagation();
                        handleStartDownload({
                          id: 'all',
                          name: 'Full Library (All Collections)',
                          type: 'all',
                          tracks: allTracks,
                        });
                      }}
                      title="Download All Collections"
                    >
                      <DownloadCloud size={16} />
                      <span>Download All</span>
                    </button>
                  </div>
                )}

                {/* Individual Collections / Playlists */}
                {collections.map((col) => {
                  const total = col.tracks.length;
                  const downloaded = col.tracks.filter((t) => offlineTrackIds.has(t.id)).length;
                  const isFullyDownloaded = total > 0 && downloaded === total;
                  const estMb = (total * 3.6).toFixed(0);

                  return (
                    <div
                      key={col.id}
                      className={`offline-collection-picker-card ${isFullyDownloaded ? 'is-fully-downloaded' : ''}`}
                      onClick={() => handleStartDownload(col)}
                      role="button"
                      tabIndex={0}
                    >
                      <div className="picker-card-art">
                        {col.type === 'liked' ? (
                          <div className="modal-liked-art">
                            <Heart size={26} fill="#fff" color="#fff" />
                          </div>
                        ) : col.coverUrl ? (
                          <img src={col.coverUrl} alt={col.name} className="modal-col-img" loading="lazy" />
                        ) : (
                          <div className="modal-col-fallback">
                            <ListMusic size={26} />
                          </div>
                        )}
                      </div>

                      <div className="picker-card-info">
                        <div className="picker-card-title-row">
                          <span className="picker-card-title">{col.name}</span>
                          {isFullyDownloaded ? (
                            <span className="picker-tag-pill success-tag">
                              <CheckCircle size={11} color="#22c55e" /> Offline Ready
                            </span>
                          ) : downloaded > 0 ? (
                            <span className="picker-tag-pill partial-tag">
                              {downloaded}/{total} saved
                            </span>
                          ) : (
                            <span className="picker-tag-pill normal-tag">
                              {col.type === 'liked' ? 'Auto Playlist' : 'Playlist'}
                            </span>
                          )}
                        </div>

                        <p className="picker-card-meta">
                          {total} {total === 1 ? 'song' : 'songs'} • ~{estMb} MB
                        </p>
                      </div>

                      <div className="picker-card-action" onClick={(e) => e.stopPropagation()}>
                        <button
                          type="button"
                          className={`picker-download-btn ${isFullyDownloaded ? 'is-downloaded-btn' : ''}`}
                          onClick={() => handleStartDownload(col)}
                          title={isFullyDownloaded ? 'Re-sync offline collection' : `Download ${col.name} offline`}
                        >
                          {isFullyDownloaded ? (
                            <>
                              <CheckCircle size={15} color="#22c55e" />
                              <span>Downloaded</span>
                            </>
                          ) : (
                            <>
                              <DownloadCloud size={15} />
                              <span>Download Collection</span>
                            </>
                          )}
                        </button>
                      </div>
                    </div>
                  );
                })}
              </div>
            </div>
          )}
        </div>

        {/* Modal Footer */}
        {!isDownloading && !isCompleted && (
          <div className="offline-modal-footer">
            {currentOfflineCount > 0 ? (
              <button
                type="button"
                className="offline-skip-btn"
                onClick={handleSkipToOffline}
              >
                <span>Just Switch to Offline Mode ({currentOfflineCount} tracks already saved)</span>
                <ArrowRight size={14} />
              </button>
            ) : (
              <div className="offline-footer-tip">
                <HardDrive size={13} />
                <span>Downloaded songs are stored privately in your browser storage (IndexedDB).</span>
              </div>
            )}
            <button type="button" className="offline-footer-cancel-btn" onClick={onClose}>
              Cancel
            </button>
          </div>
        )}
      </div>
    </div>
  );
};
