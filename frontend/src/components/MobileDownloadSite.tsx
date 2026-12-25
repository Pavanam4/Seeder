import React, { useEffect, useRef, useState } from 'react';
import { ArrowDown, ArrowUpRight, Check, Copy } from 'lucide-react';
import { trackApkDownloadClick } from '../services/analytics';
import './mobile-download.css';

interface ReleaseMeta {
  version: string;
  buildNumber: number;
  sizeMB: string;
  apkUrl: string;
  notes: string;
}

const DEFAULT_META: ReleaseMeta = {
  version: '1.7.1',
  buildNumber: 13,
  sizeMB: '80.4 MB',
  apkUrl: 'https://github.com/Pavanam4/Seeder/releases/latest/download/seeder-release.apk',
  notes: 'Free-floating draggable Ramp speaker, theme gifts, and signed release updates.',
};

interface ScreenSlide {
  index: string;
  code: string;
  title: string;
  note: string;
  src: string;
  wide?: boolean;
}

const SCREENS: ScreenSlide[] = [
  {
    index: '01',
    code: 'HOME',
    title: 'Instant Start',
    note: 'Language chips, quick picks, zero clutter.',
    src: '/screenshots/hero-home.jpg',
  },
  {
    index: '02',
    code: 'PLAYER',
    title: 'Now Playing',
    note: 'Switch Cover, Video, or Lyrics on the fly.',
    src: '/screenshots/player-cover.jpg',
  },
  {
    index: '03',
    code: 'LYRICS',
    title: 'Line-by-Line Sync',
    note: 'Timed scrolling lyrics that keep pace.',
    src: '/screenshots/player-lyrics.jpg',
  },
  {
    index: '04',
    code: 'LIBRARY',
    title: 'Offline Vault',
    note: 'Full playlists saved directly on device.',
    src: '/screenshots/library.jpg',
  },
  {
    index: '05',
    code: 'CAR DECK',
    title: 'Landscape Mode',
    note: 'Oversized touch controls built for dashboards.',
    src: '/screenshots/landscape-car.jpg',
    wide: true,
  },
];

const CAPABILITIES = [
  {
    idx: '01',
    name: 'Ads-Free Streaming',
    spec: 'ZERO INTERRUPTIONS',
    copy: 'Pure music and podcasts from start to finish with no audio ads, mid-rolls, or popups.',
  },
  {
    idx: '02',
    name: 'Offline Downloads',
    spec: 'PLAYLIST & TRACK',
    copy: 'Save individual songs or entire playlists to internal storage with background progress.',
  },
  {
    idx: '03',
    name: 'Ramp Multi-Phone Sync',
    spec: 'UP TO 5 DEVICES',
    copy: 'Link nearby Android phones to play in lockstep with host volume control.',
  },
  {
    idx: '04',
    name: 'Cover, Video & Lyrics',
    spec: 'REAL-TIME SYNC',
    copy: 'Flip playback modes mid-track without reloading the stream.',
  },
  {
    idx: '05',
    name: 'Spotify Import & Cloud',
    spec: 'ACCOUNT SYNCED',
    copy: 'Pull existing playlists in seconds and keep your library synced across sign-ins.',
  },
];

const SNOWFLAKES = [
  { left: '8%', size: 3, dur: '9s', delay: '0s', opacity: 0.45 },
  { left: '19%', size: 2, dur: '12s', delay: '-3s', opacity: 0.35 },
  { left: '31%', size: 4, dur: '10.5s', delay: '-1.5s', opacity: 0.5 },
  { left: '46%', size: 2, dur: '11s', delay: '-5s', opacity: 0.3 },
  { left: '58%', size: 3, dur: '8.5s', delay: '-2.2s', opacity: 0.48 },
  { left: '72%', size: 3, dur: '13s', delay: '-6s', opacity: 0.36 },
  { left: '84%', size: 2, dur: '9.5s', delay: '-4s', opacity: 0.4 },
  { left: '93%', size: 4, dur: '11.5s', delay: '-0.8s', opacity: 0.44 },
];

export const MobileDownloadSite: React.FC = () => {
  const [meta, setMeta] = useState<ReleaseMeta>(DEFAULT_META);
  const [activeSlide, setActiveSlide] = useState<number>(0);
  const [copied, setCopied] = useState<boolean>(false);
  const [pressedDownload, setPressedDownload] = useState<boolean>(false);
  const reelRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    const prevTitle = document.title;
    document.title = 'Seeder — Android APK';
    document.documentElement.classList.add('mdl-scroll-mode');
    document.body.classList.add('mdl-scroll-mode');

    fetch(`/version.json?t=${Date.now()}`)
      .then((res) => (res.ok ? res.json() : null))
      .then((data) => {
        if (!data || typeof data !== 'object') return;
        setMeta({
          version: String(data.version || DEFAULT_META.version),
          buildNumber: Number(data.buildNumber || DEFAULT_META.buildNumber),
          sizeMB: String(data.sizeMB || DEFAULT_META.sizeMB),
          apkUrl: String(data.apkUrl || DEFAULT_META.apkUrl),
          notes: String(data.notes || DEFAULT_META.notes),
        });
      })
      .catch(() => {});

    return () => {
      document.title = prevTitle;
      document.documentElement.classList.remove('mdl-scroll-mode');
      document.body.classList.remove('mdl-scroll-mode');
    };
  }, []);

  const handleCopy = async () => {
    try {
      await navigator.clipboard.writeText(meta.apkUrl);
      setCopied(true);
      window.setTimeout(() => setCopied(false), 1800);
    } catch {
      setCopied(false);
    }
  };

  const handleReelScroll = () => {
    const el = reelRef.current;
    if (!el) return;
    const slides = Array.from(el.children) as HTMLElement[];
    const center = el.scrollLeft + el.clientWidth * 0.45;
    let closest = 0;
    let minDist = Infinity;
    slides.forEach((slide, i) => {
      const slideCenter = slide.offsetLeft + slide.offsetWidth / 2;
      const dist = Math.abs(center - slideCenter);
      if (dist < minDist) {
        minDist = dist;
        closest = i;
      }
    });
    setActiveSlide(closest);
  };

  const jumpToSlide = (index: number) => {
    const el = reelRef.current;
    if (!el) return;
    const target = el.children[index] as HTMLElement | undefined;
    if (!target) return;
    el.scrollTo({
      left: target.offsetLeft - 20,
      behavior: 'smooth',
    });
    setActiveSlide(index);
  };

  const triggerDownloadFeedback = () => {
    trackApkDownloadClick('mobile-download');
    setPressedDownload(true);
    window.setTimeout(() => setPressedDownload(false), 1800);
  };

  return (
    <div className="mdl-root">
      {/* 1. Architectural Top Masthead */}
      <header className="mdl-masthead">
        <div className="mdl-mark-lockup">
          <img src="/seeder-logo.png" alt="Seeder" className="mdl-app-icon" />
          <div className="mdl-wordmark">
            <span className="mdl-name">SEEDER</span>
            <span className="mdl-edition">HOLIDAY EDITION · ANDROID</span>
          </div>
        </div>

        <div className="mdl-build-readout">
          <span className="mdl-live-led" aria-hidden="true" />
          <span>v{meta.version}</span>
        </div>
      </header>

      {/* 2. Seasonal Garland + Towering Stretched SEEDER Hero */}
      <section className="mdl-hero">
        <div className="mdl-xmas-canopy" aria-hidden="true">
          <img src="/assets/xmas-garland-top.jpg" alt="" className="mdl-xmas-garland" />
          <div className="mdl-xmas-canopy-fade" />
        </div>

        <div className="mdl-snowfield" aria-hidden="true">
          {SNOWFLAKES.map((flake, idx) => (
            <span
              key={idx}
              className="mdl-snowflake"
              style={{
                left: flake.left,
                width: `${flake.size}px`,
                height: `${flake.size}px`,
                animationDuration: flake.dur,
                animationDelay: flake.delay,
                opacity: flake.opacity,
              }}
            />
          ))}
        </div>

        <div className="mdl-hero-top">
          <div className="mdl-kicker-line">
            <span className="mdl-xmas-chip">CHRISTMAS RELEASE</span>
            <span className="mdl-dot">/</span>
            <span>BUILD {meta.buildNumber}</span>
          </div>

          <h1 className="mdl-tower-title" aria-label="Seeder">
            <span>SEEDER</span>
          </h1>

          <div className="mdl-adfree-bar">
            <span className="mdl-adfree-dot" />
            <span>ADS FREE STREAMING</span>
          </div>

          <p className="mdl-lead">
            Pocket audio, nothing in the way. Offline playlists, live synced lyrics, Ramp multi-phone playback, and uninterrupted ads-free streaming on Android.
          </p>

          {/* Two-Zone Mechanical Action Bar */}
          <div className="mdl-action-stack">
            <a
              href={meta.apkUrl}
              rel="noopener noreferrer"
              className={`mdl-hw-btn ${pressedDownload ? 'is-pressed' : ''}`}
              onClick={triggerDownloadFeedback}
            >
              <span className="mdl-hw-main">
                <ArrowDown size={18} strokeWidth={2.5} />
                <span>{pressedDownload ? 'Downloading APK...' : 'Download Android APK'}</span>
              </span>
              <span className="mdl-hw-cap">{meta.sizeMB}</span>
            </a>

            <div className="mdl-spec-strip">
              <span>ADS FREE</span>
              <i />
              <span>ANDROID 7.0+</span>
              <i />
              <span>SIGNED APK</span>
            </div>
          </div>
        </div>

        {/* Full-bleed Machined Hardware Plate */}
        <div className="mdl-plate-wrap">
          <img
            src="/assets/mobile-dl-hero.jpg"
            alt="Brushed dark aluminum acoustic finish"
            className="mdl-plate-img"
          />
          <div className="mdl-plate-fade" />
          <div className="mdl-plate-caption">
            <span>WINTER SESSION // 25 DEC</span>
            <span>NATIVE ARM64 + UNIVERSAL</span>
          </div>
        </div>
      </section>

      {/* 3. Swipeable Real-Device Filmstrip */}
      <section className="mdl-gallery">
        <div className="mdl-gallery-head">
          <div>
            <span className="mdl-mono-label">INTERFACE REEL</span>
            <h2>Inside Seeder</h2>
          </div>
          <span className="mdl-counter">
            {String(activeSlide + 1).padStart(2, '0')} / {String(SCREENS.length).padStart(2, '0')}
          </span>
        </div>

        <div className="mdl-index-bar" role="tablist" aria-label="App previews">
          {SCREENS.map((slide, idx) => (
            <button
              key={slide.code}
              type="button"
              role="tab"
              aria-selected={activeSlide === idx}
              className={`mdl-index-btn ${activeSlide === idx ? 'is-active' : ''}`}
              onClick={() => jumpToSlide(idx)}
            >
              <span>{slide.index}</span>
              <strong>{slide.code}</strong>
            </button>
          ))}
        </div>

        <div
          ref={reelRef}
          className="mdl-reel"
          onScroll={handleReelScroll}
        >
          {SCREENS.map((slide) => (
            <article
              key={slide.code}
              className={`mdl-slide ${slide.wide ? 'is-wide' : ''}`}
            >
              <div className={`mdl-device-shell ${slide.wide ? 'is-wide' : ''}`}>
                <img src={slide.src} alt={slide.title} loading="lazy" />
              </div>
              <div className="mdl-slide-meta">
                <span className="mdl-slide-num">{slide.index}</span>
                <div>
                  <h3>{slide.title}</h3>
                  <p>{slide.note}</p>
                </div>
              </div>
            </article>
          ))}
        </div>
      </section>

      {/* 4. Tonal Contrast Shift: Matte Paper Spec Sheet */}
      <section className="mdl-paper-band">
        <div className="mdl-paper-head">
          <span className="mdl-paper-kicker">ARCHITECTURE</span>
          <h2>Built like a tool, not a feed.</h2>
        </div>

        <div className="mdl-ledger">
          {CAPABILITIES.map((item) => (
            <div key={item.idx} className="mdl-ledger-row">
              <div className="mdl-ledger-top">
                <span className="mdl-ledger-idx">{item.idx}</span>
                <span className="mdl-ledger-tag">{item.spec}</span>
              </div>
              <h3>{item.name}</h3>
              <p>{item.copy}</p>
            </div>
          ))}
        </div>
      </section>

      {/* 5. Centerfold Vinyl/Glass Release Sheet + Concise Install Checklist */}
      <section className="mdl-dispatch">
        <div className="mdl-dispatch-banner">
          <img src="/assets/mobile-spotlight.jpg" alt="" />
          <div className="mdl-dispatch-scrim" />
          <div className="mdl-dispatch-titleblock">
            <span className="mdl-mono-label">LATEST BUILD</span>
            <h2>
              v{meta.version} <span>(Build {meta.buildNumber})</span>
            </h2>
          </div>
        </div>

        <div className="mdl-dispatch-body">
          <p className="mdl-dispatch-notes">{meta.notes}</p>

          <div className="mdl-dispatch-actions">
            <a
              href={meta.apkUrl}
              rel="noopener noreferrer"
              className="mdl-dispatch-dl"
              onClick={triggerDownloadFeedback}
            >
              <span>Get seeder-release.apk</span>
              <ArrowUpRight size={17} />
            </a>

            <button
              type="button"
              className="mdl-dispatch-copy"
              onClick={handleCopy}
            >
              {copied ? <Check size={14} /> : <Copy size={14} />}
              <span>{copied ? 'Link copied' : 'Copy APK URL'}</span>
            </button>
          </div>

          <div className="mdl-install-ledger">
            <span className="mdl-mono-label">INSTALL NOTES</span>
            <ol>
              <li>
                <span>01</span>
                <p>Download <code>seeder-release.apk</code> using the button above.</p>
              </li>
              <li>
                <span>02</span>
                <p>Open the APK from your browser notifications and approve install prompt once.</p>
              </li>
              <li>
                <span>03</span>
                <p>Launch Seeder and sign in to restore your playlists and library.</p>
              </li>
            </ol>
          </div>
        </div>
      </section>

      {/* 6. Seasonal Turntable Artwork + Studio Colophon */}
      <section className="mdl-xmas-turntable">
        <img
          src="/assets/xmas-turntable-footer.jpg"
          alt="Seasonal winter turntable"
          loading="lazy"
        />
        <span className="mdl-xmas-note">SEASON GREETINGS · MERRY CHRISTMAS FROM SEEDER</span>
      </section>

      <footer className="mdl-colophon">
        <div className="mdl-colophon-left">
          <img src="/seeder-logo.png" alt="" />
          <span>Seeder Android</span>
        </div>
        <span>Developed and designed by Pavan</span>
      </footer>
    </div>
  );
};
