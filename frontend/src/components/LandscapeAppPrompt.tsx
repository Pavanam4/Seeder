import React, { useEffect, useState } from 'react';
import { Download, Smartphone, Monitor } from 'lucide-react';

interface Meta {
  version: string;
  sizeMB: string;
  apkUrl: string;
}

const DEFAULT_META: Meta = {
  version: '1.6.1',
  sizeMB: '58.9 MB',
  apkUrl: 'https://github.com/Pavanam4/Seeder/releases/latest/download/seeder-release.apk',
};

export const LandscapeAppPrompt: React.FC = () => {
  const [meta, setMeta] = useState<Meta>(DEFAULT_META);
  const [dismissed, setDismissed] = useState(false);

  useEffect(() => {
    fetch(`/version.json?t=${Date.now()}`)
      .then((res) => (res.ok ? res.json() : null))
      .then((data) => {
        if (!data) return;
        setMeta({
          version: data.version || DEFAULT_META.version,
          sizeMB: data.sizeMB || DEFAULT_META.sizeMB,
          apkUrl: data.apkUrl || DEFAULT_META.apkUrl,
        });
      })
      .catch(() => {});
  }, []);

  if (dismissed) return null;

  return (
    <div className="landscape-app-prompt" role="dialog" aria-modal="true" aria-label="Download Seeder App">
      <div className="landscape-app-card">
        <div className="landscape-app-icon-badge">
          <Smartphone size={32} />
        </div>

        <div className="landscape-app-text">
          <h2>Download Seeder App to use this view</h2>
          <p>
            Landscape &amp; Car Mode work best in the native Android app — with offline downloads and background playback.
          </p>
        </div>

        <div className="landscape-app-actions">
          <a
            href={meta.apkUrl}
            target="_blank"
            rel="noopener noreferrer"
            className="landscape-app-download-btn"
          >
            <Download size={18} />
            <span>Download App (v{meta.version} • {meta.sizeMB})</span>
          </a>

          <div className="landscape-app-subrow">
            <span className="landscape-pc-soon">
              <Monitor size={13} />
              PC App Coming Soon
            </span>
            <button
              type="button"
              className="landscape-app-dismiss-btn"
              onClick={() => setDismissed(true)}
            >
              Continue on Web
            </button>
          </div>
        </div>
      </div>
    </div>
  );
};
