import { useEffect, useRef, useState } from 'react';
import QRCode from 'qrcode';
import {
  Check,
  Copy,
  Download,
  Globe,
  Headphones,
  QrCode,
  ShieldCheck,
  Smartphone,
} from 'lucide-react';
import { trackApkDownloadClick } from '../services/analytics';
import './download-site.css';

interface VersionInfo {
  version: string;
  buildNumber: number;
  sizeMB: string;
  apkUrl: string;
  notes: string;
}

type ModeKey = 'cover' | 'video' | 'lyrics';

const DEFAULT_VERSION: VersionInfo = {
  version: '1.6.1',
  buildNumber: 3,
  sizeMB: '75.0 MB',
  apkUrl: 'https://github.com/Pavanam4/Seeder/releases/latest/download/seeder-release.apk',
  notes:
    'Resilient multi-source streaming (YouTube, Invidious, JioSaavn), improved timeout handling, and signed release builds.',
};

const PLAYER_MODES: {
  key: ModeKey;
  label: string;
  title: string;
  src: string;
  alt: string;
}[] = [
  {
    key: 'cover',
    label: 'Cover',
    title: 'Cover Mode',
    src: '/screenshots/player-cover.jpg',
    alt: 'Seeder Cover playback mode showing album art and controls',
  },
  {
    key: 'video',
    label: 'Video',
    title: 'Video Mode',
    src: '/screenshots/player-video.jpg',
    alt: 'Seeder Video playback mode inside the Now Playing screen',
  },
  {
    key: 'lyrics',
    label: 'Lyrics',
    title: 'Synced Lyrics',
    src: '/screenshots/player-lyrics.jpg',
    alt: 'Seeder Synced Lyrics mode showing live scrolling Malayalam lyrics',
  },
];

export function DownloadSiteView() {
  const [info, setInfo] = useState<VersionInfo>(DEFAULT_VERSION);
  const [qrDataUrl, setQrDataUrl] = useState<string>('');
  const [activeMode, setActiveMode] = useState<ModeKey>('lyrics');
  const [copied, setCopied] = useState<boolean>(false);
  const pageRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    const prevTitle = document.title;
    document.title = 'Seeder — Music That’s Pure, Fast & Yours';
    document.documentElement.classList.add('ds-scroll-mode');
    document.body.classList.add('ds-scroll-mode');

    fetch(`/version.json?t=${Date.now()}`)
      .then((res) => (res.ok ? res.json() : null))
      .then((data) => {
        if (!data || typeof data !== 'object') return;
        setInfo({
          version: String(data.version || DEFAULT_VERSION.version),
          buildNumber: Number(data.buildNumber || DEFAULT_VERSION.buildNumber),
          sizeMB: String(data.sizeMB || DEFAULT_VERSION.sizeMB),
          apkUrl: String(data.apkUrl || DEFAULT_VERSION.apkUrl),
          notes: String(data.notes || DEFAULT_VERSION.notes),
        });
      })
      .catch(() => {});

    return () => {
      document.title = prevTitle;
      document.documentElement.classList.remove('ds-scroll-mode');
      document.body.classList.remove('ds-scroll-mode');
    };
  }, []);

  useEffect(() => {
    let active = true;
    QRCode.toDataURL(info.apkUrl, {
      width: 280,
      margin: 1,
      color: {
        dark: '#0C0B18',
        light: '#FFFFFF',
      },
    })
      .then((url) => {
        if (active) setQrDataUrl(url);
      })
      .catch(() => {});
    return () => {
      active = false;
    };
  }, [info.apkUrl]);

  useEffect(() => {
    const root = pageRef.current;
    if (!root) return;
    const nodes = root.querySelectorAll<HTMLElement>('.ds-reveal');
    if (typeof IntersectionObserver === 'undefined') {
      nodes.forEach((n) => n.classList.add('is-visible'));
      return;
    }
    const observer = new IntersectionObserver(
      (entries) => {
        entries.forEach((entry) => {
          if (entry.isIntersecting) {
            entry.target.classList.add('is-visible');
            observer.unobserve(entry.target);
          }
        });
      },
      { threshold: 0.12 }
    );
    nodes.forEach((n) => observer.observe(n));
    return () => observer.disconnect();
  }, []);

  const handleCopyLink = async () => {
    try {
      await navigator.clipboard.writeText(info.apkUrl);
      setCopied(true);
      window.setTimeout(() => setCopied(false), 1800);
    } catch {
      setCopied(false);
    }
  };

  return (
    <div className="ds-page" ref={pageRef}>
      <div className="ds-stars" aria-hidden="true" />

      {/* Top Navigation */}
      <header className="ds-nav">
        <div className="ds-nav-inner">
          <a href="/download" className="ds-brand" aria-label="Seeder Home">
            <span className="ds-brand-icon" aria-hidden="true">
              <Headphones size={18} strokeWidth={2.4} />
            </span>
            <span>Seeder</span>
          </a>

          <nav className="ds-nav-links" aria-label="Primary">
            <a href="#modes" className="ds-nav-link">
              Player
            </a>
            <a href="#features" className="ds-nav-link">
              Features
            </a>
            <a href="#release" className="ds-nav-link">
              Release
            </a>
            <a href="#install" className="ds-nav-link">
              Install
            </a>
          </nav>

          <a href="/" className="ds-nav-pill">
            <span>Open Seeder</span>
          </a>
        </div>
      </header>

      <main>
        {/* Hero */}
        <section className="ds-hero">
          <div className="ds-container">
            <div className="ds-hero-grid">
              <div>
                <h1 className="ds-title ds-rise ds-d1">
                  Music that’s all yours &amp; always on
                </h1>

                <p className="ds-subtitle ds-rise ds-d2">
                  Seeder gives you resilient multi-source streaming, Cover / Video / Synced Lyrics,
                  offline downloads, and instant QR sync — built for Android and your PC browser.
                </p>

                <div className="ds-cta-row ds-rise ds-d3">
                  <a
                    href={info.apkUrl}
                    className="ds-btn ds-btn-white"
                    rel="noopener noreferrer"
                    onClick={() => trackApkDownloadClick('download-site-hero')}
                  >
                    <Download size={19} strokeWidth={2.3} />
                    <span>Download for Android</span>
                  </a>

                  <a href="/" className="ds-btn ds-btn-blurple">
                    <Globe size={19} strokeWidth={2.2} />
                    <span>Open Seeder in your browser</span>
                  </a>
                </div>

                <div className="ds-hero-meta ds-rise ds-d4">
                  <span className="ds-meta-item">
                    <Smartphone size={14} />
                    Android 7.0+
                  </span>
                  <span className="ds-meta-item">{info.sizeMB} APK</span>
                  <span className="ds-meta-item">
                    <ShieldCheck size={14} />
                    Signed Release
                  </span>
                </div>
              </div>

              {/* Floating Monitor + Phone showcase with REAL Seeder screenshots */}
              <div className="ds-device-stage ds-rise ds-d2">
                <div className="ds-glow-orb" aria-hidden="true" />

                <div className="ds-monitor">
                  <div className="ds-monitor-bar" aria-hidden="true">
                    <span />
                    <span />
                    <span />
                  </div>
                  <div className="ds-monitor-screen">
                    <img
                      src="/screenshots/landscape-car.jpg"
                      alt="Seeder wide landscape player with side navigation rail"
                    />
                  </div>
                  <div className="ds-monitor-footer">
                    <span>Seeder Desktop &amp; Car Mode</span>
                    <span style={{ color: '#a78bfa', fontWeight: 700 }}>LIVE SYNC</span>
                  </div>
                </div>

                <div className="ds-hero-phone">
                  <img src="/screenshots/hero-home.jpg" alt="Seeder Android home screen" />
                </div>
              </div>
            </div>
          </div>
        </section>

        {/* Stacked Rounded Glass Feature Bands */}
        <section className="ds-bands" id="modes">
          <div className="ds-container" style={{ display: 'flex', flexDirection: 'column', gap: 36 }}>
            {/* Band 1: Cover / Video / Synced Lyrics */}
            <div className="ds-glass-band ds-reveal">
              <div className="ds-band-grid">
                <div>
                  <div className="ds-kicker">Now Playing</div>
                  <h2 className="ds-h2">Make every track more fun</h2>
                  <p className="ds-band-desc">
                    Flip instantly between full-square album Cover, official Video, and live Synced
                    Lyrics—including regional languages like Malayalam—without interrupting
                    playback.
                  </p>

                  <div className="ds-mode-pills" role="tablist" aria-label="Player display modes">
                    {PLAYER_MODES.map((mode) => (
                      <button
                        key={mode.key}
                        type="button"
                        role="tab"
                        aria-selected={activeMode === mode.key}
                        className={`ds-mode-pill ${activeMode === mode.key ? 'is-active' : ''}`}
                        onClick={() => setActiveMode(mode.key)}
                      >
                        {mode.label}
                      </button>
                    ))}
                  </div>
                </div>

                <div className="ds-mode-phones">
                  {PLAYER_MODES.map((mode) => (
                    <button
                      key={mode.key}
                      type="button"
                      aria-label={`View ${mode.title}`}
                      className={`ds-phone-tile ${activeMode === mode.key ? 'is-active' : ''}`}
                      onClick={() => setActiveMode(mode.key)}
                    >
                      <img src={mode.src} alt={mode.alt} loading="lazy" />
                    </button>
                  ))}
                </div>
              </div>
            </div>

            {/* Band 2: Library, Offline & Quick Picks */}
            <div className="ds-glass-band ds-reveal" id="features">
              <div className="ds-band-grid reverse">
                <div>
                  <div className="ds-kicker">Library &amp; Offline</div>
                  <h2 className="ds-h2">Keep your music ready offline</h2>
                  <p className="ds-band-desc">
                    Import playlists straight from Spotify, save songs permanently for offline
                    listening, and jump into Play Offline or Sleep Timer right from your Home quick
                    picks.
                  </p>
                </div>

                <div className="ds-media-pair">
                  <div className="ds-media-card">
                    <img
                      src="/screenshots/quick-picks.jpg"
                      alt="Seeder quick picks with Play Offline, Sleep Timer, and Normal pills"
                      loading="lazy"
                    />
                  </div>
                  <div className="ds-media-card">
                    <img
                      src="/screenshots/library.jpg"
                      alt="Seeder Library showing Liked Songs, Downloaded offline folder, and Spotify Import"
                      loading="lazy"
                    />
                  </div>
                </div>
              </div>
            </div>

            {/* Band 3: Video Podcasts & Sync Login */}
            <div className="ds-glass-band ds-reveal">
              <div className="ds-band-grid">
                <div>
                  <div className="ds-kicker">Podcasts &amp; Sync</div>
                  <h2 className="ds-h2">Watch podcasts. Sync everywhere.</h2>
                  <p className="ds-band-desc">
                    Tap any podcast episode to watch in video mode, and sign in with Google, Email,
                    or QR code so your playlists and liked tracks follow you from phone to PC.
                  </p>
                </div>

                <div className="ds-media-phones-2">
                  <div className="ds-media-card">
                    <img
                      src="/screenshots/podcasts.jpg"
                      alt="Seeder Podcasts feed in video mode"
                      loading="lazy"
                    />
                  </div>
                  <div className="ds-media-card">
                    <img
                      src="/screenshots/auth-space.jpg"
                      alt="Seeder welcome and sync login screen with album artwork wall"
                      loading="lazy"
                    />
                  </div>
                </div>
              </div>
            </div>

            {/* Band 4: QR Code + Release Details */}
            <div className="ds-qr-layout ds-reveal" id="release">
              <div className="ds-subcard">
                <div>
                  <div className="ds-kicker">PC to Phone</div>
                  <h2 className="ds-h2" style={{ fontSize: 'clamp(1.6rem, 2.8vw, 2.2rem)' }}>
                    Scan to download
                  </h2>
                </div>

                <div className="ds-qr-row">
                  <div className="ds-qr-box">
                    {qrDataUrl ? (
                      <img src={qrDataUrl} alt="QR code to download Seeder Android APK" />
                    ) : (
                      <QrCode size={48} color="#0C0B18" />
                    )}
                  </div>
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
                    <p style={{ margin: 0, fontSize: '0.93rem', lineHeight: 1.56, color: 'rgba(226, 224, 255, 0.78)' }}>
                      Visiting on PC? Scan with your Android camera to download the latest signed
                      release APK straight to your phone.
                    </p>
                    <div>
                      <button type="button" className="ds-btn ds-btn-glass" onClick={handleCopyLink} style={{ padding: '11px 20px', fontSize: '0.88rem' }}>
                        {copied ? <Check size={16} /> : <Copy size={16} />}
                        <span>{copied ? 'Link Copied' : 'Copy APK Link'}</span>
                      </button>
                    </div>
                  </div>
                </div>
              </div>

              <div className="ds-subcard">
                <div>
                  <div className="ds-kicker">Release Info</div>
                  <h2 className="ds-h2" style={{ fontSize: 'clamp(1.6rem, 2.8vw, 2.2rem)' }}>
                    v{info.version} details
                  </h2>
                </div>

                <div className="ds-specs">
                  <div className="ds-spec">
                    <div className="ds-spec-label">Version</div>
                    <div className="ds-spec-val">
                      {info.version} ({info.buildNumber})
                    </div>
                  </div>
                  <div className="ds-spec">
                    <div className="ds-spec-label">Package Size</div>
                    <div className="ds-spec-val">{info.sizeMB}</div>
                  </div>
                  <div className="ds-spec">
                    <div className="ds-spec-label">Format</div>
                    <div className="ds-spec-val">Universal APK</div>
                  </div>
                  <div className="ds-spec">
                    <div className="ds-spec-label">SHA-256</div>
                    <div className="ds-spec-val">2CED72…4ABB</div>
                  </div>
                </div>

                <div className="ds-notes">{info.notes}</div>
              </div>
            </div>

            {/* Band 5: Install Steps */}
            <div className="ds-glass-band ds-reveal" id="install">
              <div style={{ marginBottom: 26 }}>
                <div className="ds-kicker">Quick Setup</div>
                <h2 className="ds-h2" style={{ fontSize: 'clamp(1.7rem, 3vw, 2.4rem)' }}>
                  Install in 3 steps
                </h2>
              </div>

              <div className="ds-steps">
                <div className="ds-step">
                  <div className="ds-step-num">01</div>
                  <h3>Download APK</h3>
                  <p>
                    Tap <strong>Download for Android</strong> or scan the QR code to save{' '}
                    <code>seeder-release.apk</code>.
                  </p>
                </div>
                <div className="ds-step">
                  <div className="ds-step-num">02</div>
                  <h3>Allow install</h3>
                  <p>
                    Enable <strong>Install unknown apps</strong> for your browser/file manager. If
                    Play Protect prompts, tap <strong>More details → Install anyway</strong>.
                  </p>
                </div>
                <div className="ds-step">
                  <div className="ds-step-num">03</div>
                  <h3>Play &amp; sync</h3>
                  <p>
                    If upgrading from an older debug build, uninstall it once first. Then open
                    Seeder and sync with the web player on PC.
                  </p>
                </div>
              </div>
            </div>
          </div>
        </section>

        {/* Bottom CTA */}
        <section className="ds-final-cta">
          <div className="ds-container">
            <div className="ds-final-card ds-reveal">
              <h2 className="ds-final-title">Ready to press play?</h2>
              <div className="ds-cta-row" style={{ justifyContent: 'center', marginTop: 28 }}>
                <a
                  href={info.apkUrl}
                  className="ds-btn ds-btn-white"
                  rel="noopener noreferrer"
                  onClick={() => trackApkDownloadClick('download-site-footer')}
                >
                  <Download size={19} strokeWidth={2.3} />
                  <span>Download for Android</span>
                </a>
                <a href="/" className="ds-btn ds-btn-blurple">
                  <Globe size={19} strokeWidth={2.2} />
                  <span>Open Seeder in your browser</span>
                </a>
              </div>
            </div>
          </div>
        </section>
      </main>

      {/* Footer */}
      <footer className="ds-footer">
        <div className="ds-container">
          <div className="ds-footer-inner">
            <div className="ds-brand" style={{ fontSize: '1.05rem' }}>
              <span className="ds-brand-icon" style={{ width: 28, height: 28, borderRadius: 9 }} aria-hidden="true">
                <Headphones size={15} strokeWidth={2.4} />
              </span>
              <span>Seeder</span>
            </div>
            <div style={{ display: 'flex', flexWrap: 'wrap', gap: 22 }}>
              <a href={info.apkUrl} className="ds-nav-link">
                Direct APK
              </a>
              <a href="/" className="ds-nav-link">
                Web Player
              </a>
            </div>
          </div>
        </div>
      </footer>
    </div>
  );
}
