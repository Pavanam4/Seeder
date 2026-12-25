import React, { useState } from 'react';
import {
  Palette,
  Sliders,
  Globe,
  Volume2,
  Check,
  ChevronLeft,
  User,
  LogIn,
  LogOut,
  Car,
  Download,
  Heart,
  ListMusic,
  Trash2,
  Cloud,
  Sparkles,
  FileDown,
} from 'lucide-react';
import type { ThemePalette, AudioQuality, AudioNormalizationMode, UserProfile } from '../types';
import { loadLikedTracks, loadPlaylists } from '../services/storage';
import { trackApkDownloadClick } from '../services/analytics';

interface SettingsViewProps {
  theme: ThemePalette;
  onThemeChange: (theme: ThemePalette) => void;
  audioQuality: AudioQuality;
  onQualityChange: (quality: AudioQuality) => void;
  musicLanguage: string;
  onLanguageChange: (lang: string) => void;
  audioNormalization: AudioNormalizationMode;
  onNormalizationChange: (mode: AudioNormalizationMode) => void;
  onGoBack: () => void;
  currentUser?: UserProfile | null;
  onOpenAuthModal?: () => void;
  onLogout?: () => void;
  likedTracksCount?: number;
  playlistsCount?: number;
  onOpenCarMode?: () => void;
  searchHistoryCount?: number;
  onClearHistory?: () => void;
}

const THEMES: { id: ThemePalette; name: string; tag: string; dotColor: string; glow: string }[] = [
  {
    id: 'amber',
    name: 'Sunlit Gold',
    tag: 'Signature',
    dotColor: '#FBBF24',
    glow: 'rgba(251, 191, 36, 0.22)',
  },
  {
    id: 'noir',
    name: 'Pure Obsidian',
    tag: 'Minimal',
    dotColor: '#FFFFFF',
    glow: 'rgba(255, 255, 255, 0.16)',
  },
  {
    id: 'aurora',
    name: 'Northern Pine',
    tag: 'Emerald',
    dotColor: '#10B981',
    glow: 'rgba(16, 185, 129, 0.22)',
  },
  {
    id: 'cyber',
    name: 'Midnight Violet',
    tag: 'Electric',
    dotColor: '#A855F7',
    glow: 'rgba(168, 85, 247, 0.24)',
  },
];

const QUALITIES: { id: AudioQuality; short: string; desc: string }[] = [
  { id: 'auto', short: 'Auto', desc: 'Adapts cleanly to your internet speed' },
  { id: 'medium', short: 'Data Saver', desc: 'Fast loading on mobile hotspots & limited data' },
  { id: 'hd720', short: 'High', desc: 'Crisp balanced audio for everyday listening' },
  { id: 'highres', short: 'Ultra', desc: 'Maximum studio fidelity when network is strong' },
];

const LANGUAGES = [
  { id: 'all', name: 'All' },
  { id: 'malayalam', name: 'Malayalam' },
  { id: 'tamil', name: 'Tamil' },
  { id: 'hindi', name: 'Hindi' },
  { id: 'telugu', name: 'Telugu' },
  { id: 'punjabi', name: 'Punjabi' },
  { id: 'kannada', name: 'Kannada' },
  { id: 'bengali', name: 'Bengali' },
  { id: 'english', name: 'English' },
  { id: 'lofi', name: 'Lo-Fi' },
  { id: 'synthwave', name: 'Synthwave' },
];

const NORMALIZATION_MODES: {
  id: AudioNormalizationMode;
  short: string;
  desc: string;
}[] = [
  {
    id: 'balanced',
    short: 'Balanced',
    desc: 'Keeps volume smooth & steady across quiet and loud tracks',
  },
  {
    id: 'loud',
    short: 'Punchy',
    desc: 'Extra presence and punch for speakers & party sessions',
  },
  {
    id: 'soft',
    short: 'Night',
    desc: 'Gentle evening volume ceiling for headphones & late hours',
  },
  {
    id: 'off',
    short: 'Off',
    desc: 'Plays original track loudness without automatic leveling',
  },
];

export const SettingsView: React.FC<SettingsViewProps> = ({
  theme,
  onThemeChange,
  audioQuality,
  onQualityChange,
  musicLanguage,
  onLanguageChange,
  audioNormalization,
  onNormalizationChange,
  onGoBack,
  currentUser,
  onOpenAuthModal,
  onLogout,
  likedTracksCount = 0,
  playlistsCount = 0,
  onOpenCarMode,
  searchHistoryCount = 0,
  onClearHistory,
}) => {
  const [exported, setExported] = useState(false);

  const selectedQuality =
    QUALITIES.find((q) => q.id === audioQuality) ||
    QUALITIES.find((q) => q.id === 'highres') ||
    QUALITIES[0];

  const selectedNorm =
    NORMALIZATION_MODES.find((m) => m.id === audioNormalization) || NORMALIZATION_MODES[0];

  const handleExportBackup = () => {
    try {
      const payload = {
        app: 'Seeder.play Web',
        exportedAt: new Date().toISOString(),
        account: currentUser ? { name: currentUser.displayName, email: currentUser.email } : null,
        playlists: loadPlaylists(currentUser?.id),
        likedTracks: loadLikedTracks(currentUser?.id),
        preferences: { theme, audioQuality, musicLanguage, audioNormalization },
      };
      const blob = new Blob([JSON.stringify(payload, null, 2)], { type: 'application/json' });
      const url = URL.createObjectURL(blob);
      const a = document.createElement('a');
      a.href = url;
      a.download = `seeder-backup-${new Date().toISOString().slice(0, 10)}.json`;
      document.body.appendChild(a);
      a.click();
      a.remove();
      URL.revokeObjectURL(url);
      setExported(true);
      setTimeout(() => setExported(false), 2400);
    } catch {
      // ignore export failure
    }
  };

  return (
    <div className="seeder-settings-shell">
      {/* Top Bar */}
      <header className="seeder-settings-topbar">
        <div className="seeder-settings-title-group">
          <button
            type="button"
            className="seeder-settings-back"
            onClick={onGoBack}
            aria-label="Back"
            title="Back"
          >
            <ChevronLeft size={20} />
          </button>
          <div>
            <h1 className="seeder-settings-h1">Settings</h1>
            <p className="seeder-settings-sub">Personalize sound, taste &amp; appearance</p>
          </div>
        </div>

        <div className="seeder-settings-top-pills">
          {onOpenCarMode && (
            <button
              type="button"
              className="seeder-quick-chip"
              onClick={onOpenCarMode}
            >
              <Car size={15} />
              <span>Car Mode</span>
            </button>
          )}
          <a
            href="https://github.com/Pavanam4/Seeder/releases/latest/download/seeder-release.apk"
            target="_blank"
            rel="noopener noreferrer"
            className="seeder-quick-chip is-accent"
            onClick={() => trackApkDownloadClick('web-settings')}
          >
            <Download size={15} />
            <span>Android App</span>
          </a>
        </div>
      </header>

      {/* Main 2-Column Bento Layout */}
      <div className="seeder-settings-grid">
        {/* LEFT COLUMN: Audio & Discovery */}
        <div className="seeder-settings-col">
          {/* Streaming Quality Card */}
          <section className="seeder-card">
            <div className="seeder-card-head">
              <div className="seeder-card-icon">
                <Sliders size={17} />
              </div>
              <div>
                <h2 className="seeder-card-title">Streaming Quality</h2>
                <p className="seeder-card-desc">{selectedQuality.desc}</p>
              </div>
            </div>

            <div className="seeder-capsule-group" role="radiogroup" aria-label="Streaming Quality">
              {QUALITIES.map((q) => {
                const active = audioQuality === q.id || (q.id === 'highres' && audioQuality === 'hd1080');
                return (
                  <button
                    key={q.id}
                    type="button"
                    role="radio"
                    aria-checked={active}
                    className={`seeder-capsule-item ${active ? 'is-active' : ''}`}
                    onClick={() => onQualityChange(q.id)}
                  >
                    {q.short}
                  </button>
                );
              })}
            </div>
          </section>

          {/* Music & Podcast Language Card */}
          <section className="seeder-card">
            <div className="seeder-card-head">
              <div className="seeder-card-icon">
                <Globe size={17} />
              </div>
              <div>
                <h2 className="seeder-card-title">Music &amp; Podcast Region</h2>
                <p className="seeder-card-desc">Tailors your home mixes and recommendations</p>
              </div>
            </div>

            <div className="seeder-pill-wrap">
              {LANGUAGES.map((lang) => {
                const active = musicLanguage === lang.id;
                return (
                  <button
                    key={lang.id}
                    type="button"
                    className={`seeder-lang-pill ${active ? 'is-active' : ''}`}
                    onClick={() => onLanguageChange(lang.id)}
                  >
                    {lang.name}
                  </button>
                );
              })}
            </div>
          </section>

          {/* Sound Leveling Card */}
          <section className="seeder-card">
            <div className="seeder-card-head">
              <div className="seeder-card-icon">
                <Volume2 size={17} />
              </div>
              <div>
                <h2 className="seeder-card-title">Volume Leveling</h2>
                <p className="seeder-card-desc">{selectedNorm.desc}</p>
              </div>
            </div>

            <div className="seeder-capsule-group" role="radiogroup" aria-label="Volume Leveling">
              {NORMALIZATION_MODES.map((m) => {
                const active = audioNormalization === m.id;
                return (
                  <button
                    key={m.id}
                    type="button"
                    role="radio"
                    aria-checked={active}
                    className={`seeder-capsule-item ${active ? 'is-active' : ''}`}
                    onClick={() => onNormalizationChange(m.id)}
                  >
                    {m.short}
                  </button>
                );
              })}
            </div>
          </section>
        </div>

        {/* RIGHT COLUMN: Account, Themes, Storage & Footer */}
        <div className="seeder-settings-col">
          {/* Account Hero Card */}
          <section className="seeder-card seeder-account-card">
            {currentUser ? (
              <>
                <div className="seeder-account-top">
                  <div className="seeder-account-avatar">
                    {currentUser.photoUrl ? (
                      <img src={currentUser.photoUrl} alt={currentUser.displayName} />
                    ) : (
                      <span>{currentUser.displayName.charAt(0).toUpperCase()}</span>
                    )}
                  </div>
                  <div className="seeder-account-meta">
                    <div className="seeder-account-name-row">
                      <h2 className="seeder-account-name">{currentUser.displayName}</h2>
                      <span className="seeder-sync-pill">
                        <Cloud size={11} />
                        Synced
                      </span>
                    </div>
                    <p className="seeder-account-email">
                      {currentUser.email || (currentUser.username ? `@${currentUser.username}` : 'Signed in')}
                    </p>
                  </div>
                  {onLogout && (
                    <button
                      type="button"
                      className="seeder-signout-btn"
                      onClick={onLogout}
                    >
                      <LogOut size={14} />
                      <span>Sign Out</span>
                    </button>
                  )}
                </div>

                <div className="seeder-account-stats">
                  <div className="seeder-stat-chip">
                    <Heart size={13} />
                    <span>{likedTracksCount} Liked Songs</span>
                  </div>
                  <div className="seeder-stat-chip">
                    <ListMusic size={13} />
                    <span>{playlistsCount} Playlists</span>
                  </div>
                </div>
              </>
            ) : (
              <div className="seeder-guest-row">
                <div className="seeder-account-avatar is-guest">
                  <User size={22} />
                </div>
                <div className="seeder-account-meta">
                  <h2 className="seeder-account-name">Guest Mode</h2>
                  <p className="seeder-account-email">
                    Sign in to sync your playlists &amp; likes with mobile
                  </p>
                </div>
                {onOpenAuthModal && (
                  <button
                    type="button"
                    className="seeder-signin-btn"
                    onClick={onOpenAuthModal}
                  >
                    <LogIn size={14} />
                    <span>Sign In</span>
                  </button>
                )}
              </div>
            )}
          </section>

          {/* Theme Palette Grid */}
          <section className="seeder-card">
            <div className="seeder-card-head">
              <div className="seeder-card-icon">
                <Palette size={17} />
              </div>
              <div className="seeder-card-head-text">
                <h2 className="seeder-card-title">Appearance</h2>
                <p className="seeder-card-desc">Choose your player accent mood</p>
              </div>
              <span className="seeder-badge-soft">
                <Sparkles size={11} />
                Live
              </span>
            </div>

            <div className="seeder-theme-grid">
              {THEMES.map((t) => {
                const active = theme === t.id;
                return (
                  <button
                    key={t.id}
                    type="button"
                    className={`seeder-theme-tile ${active ? 'is-active' : ''}`}
                    style={{
                      background: `linear-gradient(135deg, ${t.glow}, rgba(20, 19, 22, 0.96))`,
                      borderColor: active ? t.dotColor : undefined,
                    }}
                    onClick={() => onThemeChange(t.id)}
                  >
                    <span
                      className="seeder-theme-orb"
                      style={{
                        backgroundColor: t.dotColor,
                        boxShadow: active ? `0 0 14px ${t.dotColor}` : 'none',
                      }}
                    >
                      {active && <Check size={13} color="#0a0a0c" strokeWidth={3} />}
                    </span>
                    <span className="seeder-theme-text">
                      <strong>{t.name}</strong>
                      <small>{active ? 'Active' : t.tag}</small>
                    </span>
                  </button>
                );
              })}
            </div>
          </section>

          {/* Data & Privacy Actions */}
          <section className="seeder-card">
            <div className="seeder-card-head">
              <div className="seeder-card-icon">
                <FileDown size={17} />
              </div>
              <div>
                <h2 className="seeder-card-title">Library &amp; Privacy</h2>
                <p className="seeder-card-desc">Back up your playlists or clear local search history</p>
              </div>
            </div>

            <div className="seeder-action-rows">
              <button
                type="button"
                className="seeder-action-row"
                onClick={handleExportBackup}
              >
                <span className="seeder-action-row-left">
                  <FileDown size={16} />
                  <span>
                    <strong>{exported ? 'Backup Downloaded' : 'Export Music Backup'}</strong>
                    <small>Save playlists &amp; liked songs to your device</small>
                  </span>
                </span>
                {exported ? <Check size={16} className="is-success" /> : null}
              </button>

              {onClearHistory && (
                <button
                  type="button"
                  className="seeder-action-row"
                  onClick={onClearHistory}
                  disabled={searchHistoryCount === 0}
                >
                  <span className="seeder-action-row-left">
                    <Trash2 size={16} />
                    <span>
                      <strong>Clear Search History</strong>
                      <small>
                        {searchHistoryCount === 0
                          ? 'Search history is clean'
                          : `${searchHistoryCount} recent search${searchHistoryCount === 1 ? '' : 'es'} saved`}
                      </small>
                    </span>
                  </span>
                </button>
              )}
            </div>
          </section>

          <p className="seeder-settings-footer">Developed and designed by Pavan</p>
        </div>
      </div>
    </div>
  );
};
