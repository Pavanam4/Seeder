import React, { useEffect, useRef, useState } from 'react';
import { Download, Smartphone, Monitor, ChevronDown, ArrowDownToLine } from 'lucide-react';
import { trackApkDownloadClick } from '../services/analytics';

interface ReleaseMeta {
  version: string;
  sizeMB: string;
  apkUrl: string;
}

const DEFAULT_META: ReleaseMeta = {
  version: '1.6.1',
  sizeMB: '58.9 MB',
  apkUrl: 'https://github.com/Pavanam4/Seeder/releases/latest/download/seeder-release.apk',
};

let cachedMeta: ReleaseMeta | null = null;

interface DownloadMenuProps {
  compact?: boolean;
}

export const DownloadMenu: React.FC<DownloadMenuProps> = ({ compact = false }) => {
  const [open, setOpen] = useState(false);
  const [meta, setMeta] = useState<ReleaseMeta>(cachedMeta || DEFAULT_META);
  const rootRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (cachedMeta) return;
    fetch(`/version.json?t=${Date.now()}`)
      .then((res) => (res.ok ? res.json() : null))
      .then((data) => {
        if (!data) return;
        const next: ReleaseMeta = {
          version: data.version || DEFAULT_META.version,
          sizeMB: data.sizeMB || DEFAULT_META.sizeMB,
          apkUrl: data.apkUrl || DEFAULT_META.apkUrl,
        };
        cachedMeta = next;
        setMeta(next);
      })
      .catch(() => {});
  }, []);

  useEffect(() => {
    if (!open) return;
    const handleOutside = (e: MouseEvent | TouchEvent) => {
      if (rootRef.current && !rootRef.current.contains(e.target as Node)) {
        setOpen(false);
      }
    };
    const handleKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') setOpen(false);
    };
    document.addEventListener('mousedown', handleOutside);
    document.addEventListener('touchstart', handleOutside);
    document.addEventListener('keydown', handleKey);
    return () => {
      document.removeEventListener('mousedown', handleOutside);
      document.removeEventListener('touchstart', handleOutside);
      document.removeEventListener('keydown', handleKey);
    };
  }, [open]);

  return (
    <div className={`dl-menu-root ${compact ? 'is-compact' : ''}`} ref={rootRef}>
      <button
        type="button"
        className={`dl-trigger-btn ${open ? 'is-open' : ''}`}
        onClick={() => setOpen((v) => !v)}
        aria-expanded={open}
        aria-haspopup="menu"
        title="Download Seeder App"
      >
        <Download size={compact ? 14 : 15} />
        <span className="dl-trigger-label">Download</span>
        <ChevronDown size={14} className={`dl-trigger-chevron ${open ? 'is-rotated' : ''}`} />
      </button>

      <div
        className={`dl-dropdown-panel ${open ? 'is-visible' : ''}`}
        role="menu"
        aria-hidden={!open}
      >
        <div className="dl-dropdown-header">Get Seeder App</div>

        <a
          href={meta.apkUrl}
          target="_blank"
          rel="noopener noreferrer"
          className="dl-option-row is-android"
          role="menuitem"
          onClick={() => {
            trackApkDownloadClick('web-menu');
            setOpen(false);
          }}
        >
          <div className="dl-option-icon is-android">
            <Smartphone size={18} />
          </div>
          <div className="dl-option-info">
            <div className="dl-option-title">Android Download</div>
            <div className="dl-option-meta">
              APK • v{meta.version} • {meta.sizeMB}
            </div>
          </div>
          <div className="dl-option-action">
            <ArrowDownToLine size={15} />
          </div>
        </a>

        <div className="dl-option-divider" />

        <div className="dl-option-row is-disabled" role="menuitem" aria-disabled="true">
          <div className="dl-option-icon is-pc">
            <Monitor size={18} />
          </div>
          <div className="dl-option-info">
            <div className="dl-option-title">PC / Desktop</div>
            <div className="dl-option-meta">Windows &amp; Mac app</div>
          </div>
          <span className="dl-soon-badge">Coming Soon</span>
        </div>
      </div>
    </div>
  );
};
