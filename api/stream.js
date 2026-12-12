// Vercel Serverless Function to extract direct audio streams for mobile background & offline playback
const { Readable } = require('node:stream');

module.exports = async (req, res) => {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type, Range');

  if (req.method === 'OPTIONS') {
    return res.status(200).end();
  }

  let videoId = (req.query.id || '').trim();
  const searchQuery = (req.query.q || '').trim();
  const shouldRedirect = req.query.redirect === 'true' || req.query.redirect === '1';
  const shouldProxy = req.query.proxy === 'true' || req.query.proxy === '1';

  // 1. Resolve videoId if not a valid 11-char YouTube ID (e.g. Spotify 'sp_...' or title search)
  if (!videoId || videoId.length !== 11) {
    const q = searchQuery || (videoId.startsWith('sp_') ? '' : videoId);
    if (q) {
      // 1a. Try YouTube Innertube search first (fastest, most reliable, zero rate limit)
      try {
        const ytRes = await fetch('https://www.youtube.com/youtubei/v1/search?prettyPrint=false', {
          method: 'POST',
          headers: {
            'Content-Type': 'application/json',
            'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/123.0.0.0 Safari/537.36',
            'X-YouTube-Client-Name': '1',
            'X-YouTube-Client-Version': '2.20240101.01.00',
          },
          body: JSON.stringify({
            context: {
              client: { clientName: 'WEB', clientVersion: '2.20240101.01.00', hl: 'en', gl: 'US' },
            },
            query: `${q} official audio`,
          }),
          signal: AbortSignal.timeout(4500),
        });

        if (ytRes.ok) {
          const data = await ytRes.json();
          const sections =
            data?.contents?.twoColumnSearchResultsRenderer?.primaryContents?.sectionListRenderer
              ?.contents || [];

          for (const section of sections) {
            const contents = section?.itemSectionRenderer?.contents || [];
            for (const item of contents) {
              const v = item?.videoRenderer;
              if (v?.videoId && v.videoId.length === 11) {
                const vTitle = (v.title?.runs?.[0]?.text || v.title?.simpleText || '').toLowerCase();
                if (/\b(vlog|gameplay|reaction|review|podcast|unboxing|tutorial|news|funny moments)\b/i.test(vTitle)) continue;
                videoId = v.videoId;
                break;
              }
            }
            if (videoId && videoId.length === 11) break;
          }
        }
      } catch (err) {
        // Fallback to Invidious search
      }

      // 1b. Fallback to Invidious search
      if (!videoId || videoId.length !== 11) {
        const searchHosts = [
          'https://inv.nadeko.net',
          'https://yt.chocolatemoo53.com',
          'https://invidious.nerdvpn.de',
          'https://invidious.jing.rocks',
        ];
        for (const host of searchHosts) {
          try {
            const sRes = await fetch(`${host}/api/v1/search?q=${encodeURIComponent(q)}&type=video`, {
              headers: { 'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36' },
              signal: AbortSignal.timeout(4000),
            });
            if (sRes.ok) {
              const items = await sRes.json();
              const top = (items || []).find((it) => it.videoId && it.videoId.length === 11);
              if (top) {
                videoId = top.videoId;
                break;
              }
            }
          } catch {}
        }
      }
    }
  }

  if (!videoId || videoId.length !== 11) {
    return res.status(400).json({ error: 'Valid 11-character video ID or search query is required.' });
  }

  // Helper to pipe remote stream directly to response
  async function streamAudioToClient(streamUrl, defaultMime = 'audio/mp4') {
    const controller = new AbortController();
    const connectTimer = setTimeout(() => controller.abort(), 15000);

    try {
      const audioStreamRes = await fetch(streamUrl, {
        headers: {
          'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/123.0.0.0 Safari/537.36',
          ...(req.headers.range ? { Range: req.headers.range } : {}),
        },
        signal: controller.signal,
      });

      clearTimeout(connectTimer);

      if (audioStreamRes.ok || audioStreamRes.status === 206) {
        res.statusCode = audioStreamRes.status;
        const mime = audioStreamRes.headers.get('content-type') || defaultMime;
        res.setHeader('Content-Type', mime);
        const cl = audioStreamRes.headers.get('content-length');
        if (cl) res.setHeader('Content-Length', cl);
        const cr = audioStreamRes.headers.get('content-range');
        if (cr) res.setHeader('Content-Range', cr);
        res.setHeader('Accept-Ranges', 'bytes');
        res.setHeader('Cache-Control', 'public, max-age=86400');

        if (audioStreamRes.body) {
          // Stream directly chunk-by-chunk to the client and wait for completion
          const streamedSuccess = await new Promise((resolve) => {
            const stream = Readable.fromWeb(audioStreamRes.body);
            stream.on('error', (err) => {
              console.warn('[api/stream] Source audio stream error safely handled:', err.message);
              if (!res.headersSent) {
                res.statusCode = 502;
                res.end();
              } else {
                res.destroy();
              }
              resolve(false);
            });
            res.on('error', (err) => {
              console.warn('[api/stream] Client response connection error:', err.message);
              try { stream.destroy(); } catch (_) {}
              resolve(false);
            });
            stream.on('end', () => resolve(true));
            stream.pipe(res);
          });
          if (streamedSuccess) return true;
        }
      }
    } catch (e) {
      clearTimeout(connectTimer);
      console.warn('[api/stream] Audio streaming pipe error:', e.message);
    }
    return false;
  }

  // 2. Try Invidious Public Instances to find direct audio streams
  const invidiousHosts = [
    'https://yt.chocolatemoo53.com',
    'https://inv.nadeko.net',
    'https://invidious.nerdvpn.de',
    'https://invidious.jing.rocks',
    'https://iv.ggtyler.dev',
    'https://invidious.private.coffee',
    'https://invidious.flokinet.to',
  ];

  for (const host of invidiousHosts) {
    try {
      const resp = await fetch(`${host}/api/v1/videos/${videoId}?local=true`, {
        headers: {
          'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
        },
        signal: AbortSignal.timeout(5000),
      });

      if (resp.ok) {
        const data = await resp.json();
        const audioFormat =
          (data.adaptiveFormats || []).find((f) => f.type && f.type.startsWith('audio/')) ||
          (data.formatStreams || []).find((f) => f.type && f.type.startsWith('audio/'));

        if (audioFormat && audioFormat.url) {
          const fullAudioUrl = audioFormat.url.startsWith('http')
            ? audioFormat.url
            : `${host}${audioFormat.url}`;

          if (shouldProxy) {
            const streamed = await streamAudioToClient(fullAudioUrl, audioFormat.type || 'audio/mp4');
            if (streamed) return;
            continue;
          }

          if (shouldRedirect) {
            return res.redirect(302, fullAudioUrl);
          }

          return res.status(200).json({
            success: true,
            id: videoId,
            streamUrl: fullAudioUrl,
            mimeType: audioFormat.type || 'audio/mp4',
            bitrate: audioFormat.bitrate || 128000,
          });
        }
      }
    } catch (e) {
      // try next host
    }
  }

  // 3. Fallback to Piped stream API
  const pipedHosts = [
    'https://api.piped.private.coffee',
    'https://pipedapi.tokhmi.xyz',
    'https://pipedapi.kavin.rocks',
    'https://piped-api.garudalinux.org',
  ];

  for (const host of pipedHosts) {
    try {
      const resp = await fetch(`${host}/streams/${videoId}`, {
        signal: AbortSignal.timeout(4000),
      });

      if (resp.ok) {
        const data = await resp.json();
        const audioStream =
          (data.audioStreams || []).find((s) => s.mimeType && s.mimeType.startsWith('audio/')) ||
          (data.audioStreams || [])[0];

        if (audioStream && audioStream.url) {
          const fullAudioUrl = audioStream.url.startsWith('http')
            ? audioStream.url
            : `${host}${audioStream.url}`;

          if (shouldProxy) {
            const streamed = await streamAudioToClient(fullAudioUrl, audioStream.mimeType || 'audio/mp4');
            if (streamed) return;
            continue;
          }

          if (shouldRedirect) {
            return res.redirect(302, fullAudioUrl);
          }

          return res.status(200).json({
            success: true,
            id: videoId,
            streamUrl: fullAudioUrl,
            mimeType: audioStream.mimeType || 'audio/mp4',
            bitrate: audioStream.bitrate || 128000,
          });
        }
      }
    } catch (e) {
      // try next host
    }
  }

  // 4. Fallback to Cobalt API instances
  const cobaltHosts = [
    'https://api.cobalt.tools',
    'https://cobalt-api.kwiatekm.com',
  ];

  for (const cHost of cobaltHosts) {
    try {
      const cRes = await fetch(`${cHost}/api/json`, {
        method: 'POST',
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
          'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
        },
        body: JSON.stringify({
          url: `https://www.youtube.com/watch?v=${videoId}`,
          downloadMode: 'audio',
          audioFormat: 'mp3',
        }),
        signal: AbortSignal.timeout(6000),
      });

      if (cRes.ok) {
        const cData = await cRes.json();
        const cUrl = cData.url || (cData.status === 'stream' ? cData.url : null);
        if (cUrl) {
          if (shouldProxy) {
            const streamed = await streamAudioToClient(cUrl, 'audio/mp3');
            if (streamed) return;
            continue;
          }

          if (shouldRedirect) {
            return res.redirect(302, cUrl);
          }

          return res.status(200).json({
            success: true,
            id: videoId,
            streamUrl: cUrl,
            mimeType: 'audio/mp3',
            bitrate: 128000,
          });
        }
      }
    } catch (e) {
      // Cobalt instance fallback
    }
  }

  // 5. Fallback to YouTube Android player API
  try {
    const playerRes = await fetch('https://www.youtube.com/youtubei/v1/player?prettyPrint=false', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'User-Agent': 'com.google.android.youtube/19.09.37 (Linux; U; Android 11) gzip',
        'X-YouTube-Client-Name': '3',
        'X-YouTube-Client-Version': '19.09.37',
      },
      body: JSON.stringify({
        context: {
          client: {
            clientName: 'ANDROID',
            clientVersion: '19.09.37',
            androidSdkVersion: 30,
            hl: 'en',
            gl: 'US',
          },
        },
        videoId,
      }),
      signal: AbortSignal.timeout(5000),
    });

    if (playerRes.ok) {
      const pData = await playerRes.json();
      const adaptive = pData?.streamingData?.adaptiveFormats || [];
      const audioStreams = adaptive.filter((f) => f.mimeType && f.mimeType.startsWith('audio/'));
      const directAudio = audioStreams.find((s) => s.url);

      if (directAudio && directAudio.url) {
        if (shouldProxy) {
          const streamed = await streamAudioToClient(directAudio.url, directAudio.mimeType || 'audio/mp4');
          if (streamed) return;
        }

        if (shouldRedirect) {
          return res.redirect(302, directAudio.url);
        }

        return res.status(200).json({
          success: true,
          id: videoId,
          streamUrl: directAudio.url,
          mimeType: directAudio.mimeType || 'audio/mp4',
          bitrate: directAudio.bitrate || 128000,
        });
      }
    }
  } catch (e) {
    // Android player fallback failed
  }

  return res.status(404).json({
    error: 'Audio stream could not be extracted for this video ID.',
    id: videoId,
  });
};
