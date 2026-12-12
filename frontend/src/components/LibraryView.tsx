import React, { useState, useMemo, useEffect, useCallback } from 'react';
import {
  Heart,
  Plus,
  Play,
  Search,
  X,
  Pin,
  ListMusic,
  Sparkles,
  Link2,
  Trash2,
  Wifi,
  WifiOff,
  ArrowDownToLine,
  CheckCircle,
  Shuffle,
  HardDrive,
  DownloadCloud,
} from 'lucide-react';
import type { Playlist, MusicTrack } from '../types';
import {
  getOfflineTracks,
  removeOfflineTrack,
  getOfflineStorageStats,
  offlineItemToMusicTrack,
  purgeCorruptedTracks,
  type OfflineTrackItem,
} from '../services/offlineStorage';
import { OfflineCollectionModal } from './OfflineCollectionModal';

interface LibraryViewProps {
  playlists: Playlist[];
  likedTracks: MusicTrack[];
  onOpenPlaylist: (playlistId: string) => void;
  onOpenLiked: () => void;
  onPlayPlaylist: (playlist: Playlist, startIndex?: number) => void;
  onPlayTrack: (track: MusicTrack, queue?: MusicTrack[]) => void;
  onOpenCreateModal: () => void;
  onOpenSpotifyImport?: () => void;
  onDeletePlaylist: (id: string) => void;
  currentTrackId?: string;
  isPlaying?: boolean;
  pinnedPlaylistIds: Set<string>;
  onTogglePinPlaylist: (id: string) => void;
}

export const LibraryView: React.FC<LibraryViewProps> = ({
  playlists,
  likedTracks,
  onOpenPlaylist,
  onOpenLiked,
  onPlayPlaylist,
  onPlayTrack,
  onOpenCreateModal,
  onOpenSpotifyImport,
  onDeletePlaylist,
  currentTrackId,
  isPlaying,
  pinnedPlaylistIds,
  onTogglePinPlaylist,
}) => {
  const [filterQuery, setFilterQuery] = useState('');
  const [activeCategory, setActiveCategory] = useState<'all' | 'playlists' | 'liked' | 'offline'>('all');
  const [contextMenu, setContextMenu] = useState<{
    visible: boolean;
    x: number;
    y: number;
    playlist: Playlist;
  } | null>(null);

  // Offline storage state
  const [offlineTracks, setOfflineTracks] = useState<OfflineTrackItem[]>([]);
  const [storageStats, setStorageStats] = useState<{ count: number; totalBytes: number; formattedSize: string }>({
    count: 0,
    totalBytes: 0,
    formattedSize: '0 MB',
  });
  const [isOfflineMode, setIsOfflineMode] = useState<boolean>(() => {
    if (typeof window !== 'undefined') {
      return localStorage.getItem('seeder_offline_mode') === 'true' || !navigator.onLine;
    }
    return false;
  });
  const [isOfflineModalOpen, setIsOfflineModalOpen] = useState(false);
  const [offlineModalCollectionId, setOfflineModalCollectionId] = useState<string | undefined>(undefined);

  const contextMenuRef = React.useRef<HTMLDivElement>(null);

  // Load offline tracks from IndexedDB, automatically cleaning any invalid/placeholder files
  const reloadOfflineData = useCallback(async () => {
    try {
      await purgeCorruptedTracks();
      const tracks = await getOfflineTracks();
      setOfflineTracks(tracks);
      const stats = await getOfflineStorageStats();
      setStorageStats(stats);
    } catch (e) {
      console.warn('Failed to load offline data:', e);
    }
  }, []);

  useEffect(() => {
    reloadOfflineData();

    const handleOfflineUpdated = () => reloadOfflineData();
    window.addEventListener('seeder:offline-updated', handleOfflineUpdated);

    // Auto-detect browser going offline
    const handleNetworkChange = () => {
      if (!navigator.onLine) {
        setIsOfflineMode(true);
        setActiveCategory('offline');
      }
    };
    window.addEventListener('offline', handleNetworkChange);

    return () => {
      window.removeEventListener('seeder:offline-updated', handleOfflineUpdated);
      window.removeEventListener('offline', handleNetworkChange);
    };
  }, [reloadOfflineData]);

  // Close context menu on global click
  useEffect(() => {
    const handleCloseMenu = () => setContextMenu(null);
    if (contextMenu) {
      window.addEventListener('click', handleCloseMenu);
      window.addEventListener('scroll', handleCloseMenu, true);
    }
    return () => {
      window.removeEventListener('click', handleCloseMenu);
      window.removeEventListener('scroll', handleCloseMenu, true);
    };
  }, [contextMenu]);

  const handlePlaylistContextMenu = (e: React.MouseEvent, pl: Playlist) => {
    e.preventDefault();
    e.stopPropagation();
    const x = Math.min(e.clientX, window.innerWidth - 200);
    const y = Math.min(e.clientY, window.innerHeight - 150);
    setContextMenu({ visible: true, x, y, playlist: pl });
  };

  // Convert offline tracks to MusicTrack models
  const offlineMusicTracks = useMemo(() => {
    return offlineTracks.map(offlineItemToMusicTrack);
  }, [offlineTracks]);

  // Filter offline tracks by search query
  const filteredOfflineTracks = useMemo(() => {
    if (!filterQuery.trim()) return offlineTracks;
    const q = filterQuery.toLowerCase().trim();
    return offlineTracks.filter(
      (t) =>
        t.title.toLowerCase().includes(q) ||
        t.artist.toLowerCase().includes(q) ||
        (t.album && t.album.toLowerCase().includes(q))
    );
  }, [offlineTracks, filterQuery]);

  // Sort playlists: Pinned first -> User created / imported on top -> System auto-mixes
  const sortedPlaylists = useMemo(() => {
    return [...playlists].sort((a, b) => {
      const aPinned = pinnedPlaylistIds.has(a.id);
      const bPinned = pinnedPlaylistIds.has(b.id);
      if (aPinned && !bPinned) return -1;
      if (!aPinned && bPinned) return 1;

      if (a.isCustom && !b.isCustom) return -1;
      if (!a.isCustom && b.isCustom) return 1;

      return 0;
    });
  }, [playlists, pinnedPlaylistIds]);

  const filteredPlaylists = useMemo(() => {
    if (!filterQuery.trim()) return sortedPlaylists;
    const q = filterQuery.toLowerCase().trim();
    return sortedPlaylists.filter(
      (p) =>
        p.name.toLowerCase().includes(q) ||
        (p.description && p.description.toLowerCase().includes(q))
    );
  }, [sortedPlaylists, filterQuery]);

  const showLikedCard = activeCategory === 'all' || activeCategory === 'liked';
  const showOfflineCard = activeCategory === 'all' || activeCategory === 'offline';
  const showPlaylists = activeCategory === 'all' || activeCategory === 'playlists';

  const matchesLiked =
    !filterQuery.trim() ||
    'liked songs'.includes(filterQuery.toLowerCase()) ||
    likedTracks.some(
      (t) =>
        t.title.toLowerCase().includes(filterQuery.toLowerCase()) ||
        t.artist.toLowerCase().includes(filterQuery.toLowerCase())
    );

  const matchesOffline =
    !filterQuery.trim() ||
    'offline downloads downloaded'.includes(filterQuery.toLowerCase()) ||
    offlineTracks.some(
      (t) =>
        t.title.toLowerCase().includes(filterQuery.toLowerCase()) ||
        t.artist.toLowerCase().includes(filterQuery.toLowerCase())
    );

  // Open collection offline picker modal
  const handleOpenOfflineCollectionPicker = (collectionId?: string) => {
    setOfflineModalCollectionId(collectionId);
    setIsOfflineModalOpen(true);
  };

  const enableOfflineMode = () => {
    setIsOfflineMode(true);
    if (typeof window !== 'undefined') {
      localStorage.setItem('seeder_offline_mode', 'true');
    }
    reloadOfflineData();
  };

  // Header button click: If already in offline mode, toggle off; if not, open collection downloader modal
  const handleHeaderOfflineClick = () => {
    if (isOfflineMode) {
      setIsOfflineMode(false);
      if (typeof window !== 'undefined') {
        localStorage.setItem('seeder_offline_mode', 'false');
      }
      setActiveCategory('all');
    } else {
      handleOpenOfflineCollectionPicker();
    }
  };

  // Play All Offline
  const handlePlayAllOffline = (shuffle = false) => {
    if (offlineMusicTracks.length === 0) return;
    const queue = shuffle
      ? [...offlineMusicTracks].sort(() => Math.random() - 0.5)
      : [...offlineMusicTracks];
    onPlayTrack(queue[0], queue);
  };

  // Delete downloaded offline track
  const handleDeleteOfflineTrack = async (e: React.MouseEvent, id: string, title: string) => {
    e.stopPropagation();
    try {
      await removeOfflineTrack(id);
    } catch (err) {
      console.warn('Failed to delete offline track:', err);
    }
  };

  return (
    <div className="mobile-library-view-container">
      {/* Library Top Header */}
      <div className="library-view-header">
        <div className="library-title-group">
          <div className="library-icon-badge">
            <ListMusic size={22} className="library-main-icon" />
          </div>
          <div>
            <h1 className="library-heading">Your Library</h1>
            <p className="library-subheading">
              {playlists.length + 1} collections • {likedTracks.length} liked • {offlineTracks.length} offline
            </p>
          </div>
        </div>

        <div className="library-header-actions">
          {/* Turn to Offline Mode Toggle Button */}
          <button
            type="button"
            className={`library-offline-mode-btn ${isOfflineMode ? 'is-offline-active' : ''}`}
            onClick={handleHeaderOfflineClick}
            title={
              isOfflineMode
                ? 'Disable Offline Mode'
                : 'Turn to Offline Mode to select & download collections'
            }
            aria-label="Toggle Offline Mode"
          >
            {isOfflineMode ? (
              <>
                <WifiOff size={16} color="#22c55e" />
                <span>Offline Mode (ON)</span>
              </>
            ) : (
              <>
                <Wifi size={16} />
                <span>Turn to Offline</span>
              </>
            )}
          </button>

          {onOpenSpotifyImport && (
            <button
              type="button"
              className="library-spotify-import-btn"
              onClick={onOpenSpotifyImport}
              title="Import playlist from YouTube or Spotify link"
              aria-label="Import Playlist"
            >
              <Link2 size={16} />
              <span>Import Playlist</span>
            </button>
          )}

          <button
            type="button"
            className="library-new-playlist-btn"
            onClick={onOpenCreateModal}
            title="Create New Playlist"
            aria-label="Create New Playlist"
          >
            <Plus size={18} />
            <span>New Playlist</span>
          </button>
        </div>
      </div>

      {/* Offline Mode Active Notification Banner */}
      {isOfflineMode && (
        <div className="library-offline-banner">
          <div className="offline-banner-left">
            <div className="offline-banner-pulse" />
            <div>
              <h3 className="offline-banner-title">⚡ Offline Mode Active</h3>
              <p className="offline-banner-sub">
                Playing cached tracks from local storage. Internet is not required.
              </p>
            </div>
          </div>
          <div className="offline-banner-stats">
            <button
              type="button"
              className="offline-banner-add-col-btn"
              onClick={() => handleOpenOfflineCollectionPicker()}
              title="Download more collections for offline listening"
            >
              <DownloadCloud size={14} />
              <span>Download Collections</span>
            </button>
            <span className="offline-stats-pill">
              <HardDrive size={13} />
              {storageStats.count} tracks • {storageStats.formattedSize}
            </span>
          </div>
        </div>
      )}

      {/* Filter and Category Pills */}
      <div className="library-filter-toolbar">
        <div className="library-category-chips">
          <button
            type="button"
            className={`lib-chip ${activeCategory === 'all' ? 'is-active' : ''}`}
            onClick={() => setActiveCategory('all')}
          >
            All
          </button>
          <button
            type="button"
            className={`lib-chip ${activeCategory === 'offline' ? 'is-active' : ''}`}
            onClick={() => setActiveCategory('offline')}
          >
            Offline ({offlineTracks.length})
          </button>
          <button
            type="button"
            className={`lib-chip ${activeCategory === 'playlists' ? 'is-active' : ''}`}
            onClick={() => setActiveCategory('playlists')}
          >
            Playlists ({playlists.length})
          </button>
          <button
            type="button"
            className={`lib-chip ${activeCategory === 'liked' ? 'is-active' : ''}`}
            onClick={() => setActiveCategory('liked')}
          >
            Liked Songs
          </button>
        </div>

        {/* Search within Library */}
        <div className="library-search-box">
          <Search size={15} className="lib-search-icon" />
          <input
            type="text"
            className="lib-search-input"
            placeholder={
              activeCategory === 'offline'
                ? 'Search offline tracks...'
                : 'Search in your library...'
            }
            value={filterQuery}
            onChange={(e) => setFilterQuery(e.target.value)}
          />
          {filterQuery && (
            <button
              type="button"
              className="lib-search-clear"
              onClick={() => setFilterQuery('')}
              aria-label="Clear filter"
            >
              <X size={13} />
            </button>
          )}
        </div>
      </div>

      {/* Dedicated OFFLINE MODE / OFFLINE CATEGORY VIEW */}
      {activeCategory === 'offline' ? (
        <div className="library-offline-view-section">
          {/* Offline Actions Toolbar */}
          <div className="offline-view-toolbar">
            <div className="offline-view-heading">
              <h2>Downloaded Offline Music</h2>
              <span className="offline-count-sub">
                {offlineTracks.length} {offlineTracks.length === 1 ? 'song' : 'songs'} saved on this device
              </span>
            </div>

            {offlineTracks.length > 0 && (
              <div className="offline-view-actions">
                <button
                  type="button"
                  className="offline-play-all-btn"
                  onClick={() => handlePlayAllOffline(false)}
                  title="Play all offline songs"
                >
                  <Play size={16} fill="#0c1a10" color="#0c1a10" style={{ marginLeft: 2 }} />
                  <span>Play All</span>
                </button>
                <button
                  type="button"
                  className="offline-shuffle-btn"
                  onClick={() => handlePlayAllOffline(true)}
                  title="Shuffle offline songs"
                >
                  <Shuffle size={15} />
                  <span>Shuffle</span>
                </button>
              </div>
            )}
          </div>

          {/* Downloaded Offline Songs Table / Cards */}
          {offlineTracks.length > 0 ? (
            <div className="offline-tracks-table">
              {filteredOfflineTracks.map((item, idx) => {
                const isPlayingThis = currentTrackId === item.id && isPlaying;
                const mTrack = offlineItemToMusicTrack(item);

                const sizeMb = item.sizeBytes
                  ? (item.sizeBytes / (1024 * 1024)).toFixed(1) + ' MB'
                  : '3.8 MB';

                return (
                  <div
                    key={`offline-${item.id}`}
                    className={`offline-track-row ${isPlayingThis ? 'is-active-offline' : ''}`}
                    onClick={() => onPlayTrack(mTrack, offlineMusicTracks)}
                    role="button"
                    tabIndex={0}
                  >
                    <div className="offline-row-num">
                      <span className="row-num-text">{idx + 1}</span>
                      <button
                        type="button"
                        className="offline-row-play-btn"
                        onClick={(e) => {
                          e.stopPropagation();
                          onPlayTrack(mTrack, offlineMusicTracks);
                        }}
                        title={`Play ${item.title}`}
                      >
                        <Play size={13} fill="#fff" color="#fff" style={{ marginLeft: 1 }} />
                      </button>
                    </div>

                    <div className="offline-row-art-wrap">
                      <img
                        src={mTrack.thumbnailUrl}
                        alt={item.title}
                        className="offline-row-art"
                        loading="lazy"
                      />
                      <div className="offline-badge-pill" title="Saved offline">
                        <CheckCircle size={10} color="#22c55e" />
                      </div>
                    </div>

                    <div className="offline-row-info">
                      <h4 className="offline-row-title" title={item.title}>
                        {item.title}
                      </h4>
                      <p className="offline-row-artist" title={item.artist}>
                        {item.artist}
                        {item.album ? ` • ${item.album}` : ''}
                      </p>
                    </div>

                    <div className="offline-row-size-pill">
                      <span>{sizeMb}</span>
                    </div>

                    <div className="offline-row-duration">
                      <span>{item.duration || '3:30'}</span>
                    </div>

                    <div className="offline-row-delete-action" onClick={(e) => e.stopPropagation()}>
                      <button
                        type="button"
                        className="offline-delete-btn"
                        onClick={(e) => handleDeleteOfflineTrack(e, item.id, item.title)}
                        title="Delete from offline storage"
                        aria-label="Delete offline song"
                      >
                        <Trash2 size={15} />
                      </button>
                    </div>
                  </div>
                );
              })}
            </div>
          ) : (
            <div className="library-empty-offline-state">
              <div className="empty-offline-icon-box">
                <DownloadCloud size={40} />
              </div>
              <h3 className="empty-offline-title">No Offline Songs Yet</h3>
              <p className="empty-offline-desc">
                Select any collection or playlist from your library to download all its songs directly to your device for offline playback.
              </p>
              <div className="empty-offline-btn-row">
                <button
                  type="button"
                  className="offline-primary-download-btn"
                  onClick={() => handleOpenOfflineCollectionPicker()}
                >
                  <DownloadCloud size={16} />
                  <span>Choose Collection to Download</span>
                </button>
                <button
                  type="button"
                  className="offline-browse-btn"
                  onClick={() => setActiveCategory('all')}
                >
                  <span>Browse All Playlists</span>
                </button>
              </div>
            </div>
          )}
        </div>
      ) : (
        /* Regular Library Grid (Playlists, Liked Songs, Offline Card) */
        <div className="library-items-grid">
          {/* Pinned Liked Songs Card */}
          {showLikedCard && matchesLiked && (
            <div
              className="library-collection-card liked-songs-card"
              onClick={onOpenLiked}
              role="button"
              tabIndex={0}
            >
              <div className="lib-card-art liked-gradient-art">
                <Heart size={30} fill="#ffffff" color="#ffffff" className="liked-art-heart" />
                <div className="lib-pin-tag" title="Pinned to top">
                  <Pin size={11} />
                </div>
              </div>

              <div className="lib-card-info">
                <div className="lib-card-title-row">
                  <span className="lib-card-title">Liked Songs</span>
                  <span className="lib-pinned-badge">Pinned</span>
                </div>
                <p className="lib-card-meta">
                  Auto Playlist • {likedTracks.length} {likedTracks.length === 1 ? 'song' : 'songs'}
                </p>
              </div>

              <div className="lib-card-actions" onClick={(e) => e.stopPropagation()}>
                <button
                  type="button"
                  className="lib-card-download-btn"
                  onClick={() => handleOpenOfflineCollectionPicker('liked')}
                  title="Download Liked Songs collection for offline"
                  aria-label="Download Liked Songs offline"
                >
                  <DownloadCloud size={16} />
                </button>
                <button
                  type="button"
                  className="lib-quick-play-btn"
                  onClick={() => {
                    if (likedTracks.length > 0) {
                      onPlayPlaylist(
                        {
                          id: 'playlist-liked-songs',
                          name: 'Liked Songs',
                          description: 'Your favorite tracks saved with love.',
                          coverUrl:
                            'https://images.unsplash.com/photo-1518609878373-06d740f60d8b?w=500&auto=format&fit=crop&q=60',
                          createdAt: new Date().toISOString(),
                          tracks: likedTracks,
                          isCustom: false,
                        },
                        0
                      );
                    } else {
                      onOpenLiked();
                    }
                  }}
                  title="Play Liked Songs"
                  aria-label="Play Liked Songs"
                >
                  <Play size={18} fill="#120e0a" color="#120e0a" style={{ marginLeft: 2 }} />
                </button>
              </div>
            </div>
          )}

          {/* Pinned Offline Downloads Card */}
          {showOfflineCard && matchesOffline && (
            <div
              className="library-collection-card offline-downloads-card"
              onClick={() => setActiveCategory('offline')}
              role="button"
              tabIndex={0}
            >
              <div className="lib-card-art offline-gradient-art">
                <ArrowDownToLine size={28} color="#ffffff" className="offline-art-icon" />
                <div className="lib-pin-tag" title="Device Storage">
                  <CheckCircle size={11} color="#22c55e" />
                </div>
              </div>

              <div className="lib-card-info">
                <div className="lib-card-title-row">
                  <span className="lib-card-title">Offline Downloads</span>
                  <span className="lib-offline-badge">Offline</span>
                </div>
                <p className="lib-card-meta">
                  Device Storage • {offlineTracks.length} {offlineTracks.length === 1 ? 'song' : 'songs'} • {storageStats.formattedSize}
                </p>
              </div>

              <div className="lib-card-actions" onClick={(e) => e.stopPropagation()}>
                <button
                  type="button"
                  className="lib-quick-play-btn"
                  onClick={() => {
                    if (offlineTracks.length > 0) {
                      handlePlayAllOffline(false);
                    } else {
                      setActiveCategory('offline');
                    }
                  }}
                  title="Play offline downloads"
                  aria-label="Play offline downloads"
                >
                  <Play size={18} fill="#120e0a" color="#120e0a" style={{ marginLeft: 2 }} />
                </button>
              </div>
            </div>
          )}

          {/* User Playlists */}
          {showPlaylists &&
            filteredPlaylists.map((pl) => {
              const isPinned = pinnedPlaylistIds.has(pl.id);
              const trackCount = pl.tracks.length;

              return (
                <div
                  key={pl.id}
                  className="library-collection-card"
                  onClick={() => onOpenPlaylist(pl.id)}
                  onContextMenu={(e) => handlePlaylistContextMenu(e, pl)}
                  role="button"
                  tabIndex={0}
                >
                  <div className="lib-card-art">
                    {pl.coverUrl ? (
                      <img src={pl.coverUrl} alt={pl.name} className="lib-card-art-img" loading="lazy" />
                    ) : (
                      <div className="lib-card-art-fallback">
                        <ListMusic size={32} />
                      </div>
                    )}
                    {isPinned && (
                      <div className="lib-pin-tag" title="Pinned to top">
                        <Pin size={11} />
                      </div>
                    )}
                  </div>

                  <div className="lib-card-info">
                    <div className="lib-card-title-row">
                      <span className="lib-card-title" title={pl.name}>
                        {pl.name}
                      </span>
                      {isPinned && <span className="lib-pinned-badge">Pinned</span>}
                    </div>
                    <p className="lib-card-meta">
                      {pl.isCustom ? 'Playlist' : 'Collection'} • {trackCount}{' '}
                      {trackCount === 1 ? 'song' : 'songs'}
                    </p>
                  </div>

                  <div className="lib-card-actions" onClick={(e) => e.stopPropagation()}>
                    <button
                      type="button"
                      className="lib-card-download-btn"
                      onClick={() => handleOpenOfflineCollectionPicker(pl.id)}
                      title={`Download ${pl.name} collection for offline`}
                      aria-label={`Download ${pl.name} offline`}
                    >
                      <DownloadCloud size={16} />
                    </button>
                    <button
                      type="button"
                      className="lib-quick-play-btn"
                      onClick={() => {
                        if (trackCount > 0) {
                          onPlayPlaylist(pl, 0);
                        } else {
                          onOpenPlaylist(pl.id);
                        }
                      }}
                      title={`Play ${pl.name}`}
                      aria-label={`Play ${pl.name}`}
                    >
                      <Play size={18} fill="#120e0a" color="#120e0a" style={{ marginLeft: 2 }} />
                    </button>
                  </div>
                </div>
              );
            })}

          {/* Empty search filter callout */}
          {filteredPlaylists.length === 0 && !showLikedCard && filterQuery && (
            <div className="library-empty-filter-state">
              <Search size={32} className="empty-search-icon" />
              <p className="empty-text">No playlists match "{filterQuery}"</p>
              <button
                type="button"
                className="lib-chip is-active"
                onClick={() => setFilterQuery('')}
              >
                Clear Filter
              </button>
            </div>
          )}

          {/* No Playlists Yet Callout */}
          {playlists.length === 0 && !filterQuery && (
            <div className="library-create-callout">
              <Sparkles size={28} className="create-callout-icon" />
              <h3 className="callout-title">Create your first playlist</h3>
              <p className="callout-desc">
                Organize your favorite songs, YouTube music videos, and custom collections.
              </p>
              <button
                type="button"
                className="library-callout-create-btn"
                onClick={onOpenCreateModal}
              >
                <Plus size={16} />
                <span>Create Playlist</span>
              </button>
            </div>
          )}
        </div>
      )}

      {/* Right-click Floating Context Menu */}
      {contextMenu && contextMenu.visible && (
        <div
          ref={contextMenuRef}
          className="library-context-menu"
          style={{ top: contextMenu.y, left: contextMenu.x }}
          onClick={(e) => e.stopPropagation()}
        >
          <div className="lib-context-header">
            <span className="lib-context-title">{contextMenu.playlist.name}</span>
          </div>

          <button
            type="button"
            className="lib-context-item"
            onClick={() => {
              onTogglePinPlaylist(contextMenu.playlist.id);
              setContextMenu(null);
            }}
          >
            <Pin size={14} className={pinnedPlaylistIds.has(contextMenu.playlist.id) ? 'is-pinned-icon' : ''} />
            <span>
              {pinnedPlaylistIds.has(contextMenu.playlist.id)
                ? 'Unpin from top'
                : 'Pin to top of Library'}
            </span>
          </button>

          <button
            type="button"
            className="lib-context-item"
            onClick={() => {
              onOpenPlaylist(contextMenu.playlist.id);
              setContextMenu(null);
            }}
          >
            <ListMusic size={14} />
            <span>Open playlist</span>
          </button>

          <button
            type="button"
            className="lib-context-item"
            onClick={() => {
              if (contextMenu.playlist.tracks.length > 0) {
                onPlayPlaylist(contextMenu.playlist, 0);
              } else {
                onOpenPlaylist(contextMenu.playlist.id);
              }
              setContextMenu(null);
            }}
          >
            <Play size={14} fill="currentColor" />
            <span>Play playlist</span>
          </button>

          <button
            type="button"
            className="lib-context-item"
            onClick={() => {
              handleOpenOfflineCollectionPicker(contextMenu.playlist.id);
              setContextMenu(null);
            }}
          >
            <DownloadCloud size={14} />
            <span>Download collection offline</span>
          </button>

          {contextMenu.playlist.isCustom && (
            <>
              <div className="lib-context-divider" />
              <button
                type="button"
                className="lib-context-item is-danger"
                onClick={() => {
                  if (confirm(`Delete playlist "${contextMenu.playlist.name}"?`)) {
                    onDeletePlaylist(contextMenu.playlist.id);
                  }
                  setContextMenu(null);
                }}
              >
                <Trash2 size={14} />
                <span>Delete playlist</span>
              </button>
            </>
          )}
        </div>
      )}

      {/* Turn to Offline Mode: Select & Auto-Download Collection Modal */}
      <OfflineCollectionModal
        isOpen={isOfflineModalOpen}
        onClose={() => setIsOfflineModalOpen(false)}
        playlists={playlists}
        likedTracks={likedTracks}
        onPlayTrack={onPlayTrack}
        onEnableOfflineMode={enableOfflineMode}
        currentOfflineCount={offlineTracks.length}
        initialCollectionId={offlineModalCollectionId}
      />
    </div>
  );
};
