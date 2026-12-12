// Serverless endpoint to resolve YouTube & Spotify playlists, albums, or track links into playable track metadata
module.exports = async (req, res) => {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type');

  if (req.method === 'OPTIONS') {
    return res.status(200).end();
  }

  const rawUrl = (req.query.url || req.query.id || '').toString().trim();
  if (!rawUrl) {
    return res.status(400).json({
      success: false,
      error: 'Playlist link or ID is required.',
    });
  }

  const sanitized = rawUrl.replace(/^['"`]+|['"`]+$/g, '').trim();

  // -------------------------------------------------------------
  // 1. YouTube & YouTube Music Playlists
  // -------------------------------------------------------------
  const isYouTube =
    sanitized.includes('youtube.com') ||
    sanitized.includes('youtu.be') ||
    /^(PL|RDCLAK|OLAK|VL)[a-zA-Z0-9_-]{10,}/i.test(sanitized);

  if (isYouTube) {
    let playlistId = '';
    const listMatch = sanitized.match(/[?&]list=([a-zA-Z0-9_-]+)/i);
    if (listMatch) {
      playlistId = listMatch[1];
    } else {
      const rawIdMatch = sanitized.match(/^(?:VL)?((?:PL|RDCLAK|OLAK)[a-zA-Z0-9_-]+)/i);
      if (rawIdMatch) {
        playlistId = rawIdMatch[1];
      }
    }

    if (!playlistId) {
      return res.status(400).json({
        success: false,
        error: 'Could not find a valid YouTube playlist ID in the link. Make sure the URL contains "list=..."',
      });
    }

    // Strategy 1: YouTube Music browse endpoint (WEB_REMIX)
    try {
      const ytmRes = await fetch('https://music.youtube.com/youtubei/v1/browse', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/json',
          'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/123.0.0.0 Safari/537.36',
          'X-YouTube-Client-Name': '67',
          'X-YouTube-Client-Version': '1.20240101.01.00',
          'Origin': 'https://music.youtube.com',
        },
        body: JSON.stringify({
          context: {
            client: { clientName: 'WEB_REMIX', clientVersion: '1.20240101.01.00', hl: 'en', gl: 'US' },
          },
          browseId: 'VL' + playlistId.replace(/^VL/, ''),
        }),
        signal: AbortSignal.timeout(12000),
      });

      if (ytmRes.ok) {
        const data = await ytmRes.json();
        function extractMusicItems(obj, accumulator = []) {
          if (!obj || typeof obj !== 'object') return accumulator;
          if (obj.musicResponsiveListItemRenderer) {
            accumulator.push(obj.musicResponsiveListItemRenderer);
          }
          for (const k of Object.keys(obj)) {
            extractMusicItems(obj[k], accumulator);
          }
          return accumulator;
        }

        const renderers = extractMusicItems(data);
        if (renderers.length > 0) {
          const title =
            data.microformat?.microformatDataRenderer?.title ||
            data.header?.musicDetailHeaderRenderer?.title?.runs?.[0]?.text ||
            data.header?.musicResponsiveHeaderRenderer?.title?.runs?.[0]?.text ||
            'YouTube Music Playlist';

          const coverUrl =
            data.microformat?.microformatDataRenderer?.thumbnail?.thumbnails?.slice(-1)[0]?.url ||
            data.header?.musicDetailHeaderRenderer?.thumbnail?.croppedSquareThumbnailRenderer?.thumbnail?.thumbnails?.slice(-1)[0]?.url ||
            data.header?.musicResponsiveHeaderRenderer?.thumbnail?.musicThumbnailRenderer?.thumbnail?.thumbnails?.slice(-1)[0]?.url ||
            null;

          const tracks = [];
          for (const it of renderers) {
            const vId =
              it.playlistItemData?.videoId ||
              it.overlay?.musicItemThumbnailOverlayRenderer?.content?.musicPlayButtonRenderer?.playNavigationEndpoint?.watchEndpoint?.videoId ||
              it.navigationEndpoint?.watchEndpoint?.videoId ||
              it.doubleTapEndpoint?.watchEndpoint?.videoId;

            if (!vId || vId.length !== 11) continue;

            const col0 = it.flexColumns?.[0]?.musicResponsiveListItemFlexColumnRenderer?.text?.runs;
            const trackTitle = col0?.map((r) => r.text).join('').trim();
            if (!trackTitle) continue;

            const col1 = it.flexColumns?.[1]?.musicResponsiveListItemFlexColumnRenderer?.text?.runs || [];
            const artistParts = [];
            let durationStr = '3:30';

            for (const r of col1) {
              const t = (r.text || '').trim();
              if (!t || t === '•' || t === ',' || t === '&') continue;
              if (/^\d+:\d+(:\d+)?$/.test(t)) {
                durationStr = t;
              } else if (
                !['song', 'video', 'album', 'single', 'ep'].includes(t.toLowerCase()) &&
                !/^\d+(\.\d+)?(k|m|b)?\s+(views|plays|subscribers)/i.test(t)
              ) {
                artistParts.push(t);
              }
            }

            const durParts = durationStr.split(':').map((p) => parseInt(p, 10) || 0);
            let secs = 210;
            if (durParts.length === 2) secs = durParts[0] * 60 + durParts[1];
            else if (durParts.length === 3) secs = durParts[0] * 3600 + durParts[1] * 60 + durParts[2];

            tracks.push({
              title: trackTitle,
              artist: artistParts.join(', ') || 'Unknown Artist',
              duration: secs,
              videoId: vId,
              thumbnailUrl: `https://i.ytimg.com/vi/${vId}/hqdefault.jpg`,
            });
          }

          if (tracks.length > 0) {
            return res.status(200).json({
              success: true,
              type: 'youtube',
              id: playlistId,
              title,
              coverUrl,
              trackCount: tracks.length,
              tracks,
            });
          }
        }
      }
    } catch (ytmErr) {
      console.warn('YTM browse failed:', ytmErr.message);
    }

    // Strategy 2: Standard YouTube browse endpoint (WEB)
    try {
      const ytRes = await fetch('https://www.youtube.com/youtubei/v1/browse?prettyPrint=false', {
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
          browseId: 'VL' + playlistId.replace(/^VL/, ''),
        }),
        signal: AbortSignal.timeout(12000),
      });

      if (ytRes.ok) {
        const data = await ytRes.json();
        const title =
          data.header?.playlistHeaderRenderer?.title?.simpleText ||
          data.metadata?.playlistMetadataRenderer?.title ||
          'YouTube Playlist';

        const tracks = [];
        function findLockups(obj) {
          if (!obj || typeof obj !== 'object') return;
          if (obj.lockupViewModel) {
            const l = obj.lockupViewModel;
            const vId = l.contentId;
            const t = l.metadata?.lockupMetadataViewModel?.title?.content;
            const label = l.rendererContext?.accessibilityContext?.label || '';
            const artist =
              l.metadata?.lockupMetadataViewModel?.metadata?.contentMetadataViewModel?.metadataRows?.[0]
                ?.metadataParts?.[0]?.text?.content || 'YouTube Artist';
            if (vId && vId.length === 11 && (t || label)) {
              tracks.push({
                title: t || label,
                artist,
                duration: 210,
                videoId: vId,
                thumbnailUrl: `https://i.ytimg.com/vi/${vId}/hqdefault.jpg`,
              });
            }
          }
          for (const k of Object.keys(obj)) findLockups(obj[k]);
        }
        findLockups(data);

        if (tracks.length > 0) {
          return res.status(200).json({
            success: true,
            type: 'youtube',
            id: playlistId,
            title,
            trackCount: tracks.length,
            tracks,
          });
        }
      }
    } catch (ytErr) {
      console.warn('Standard YT browse failed:', ytErr.message);
    }

    return res.status(404).json({
      success: false,
      error: 'Could not load tracks from this YouTube playlist. Please check that the playlist is public or unlisted.',
    });
  }

  // -------------------------------------------------------------
  // 2. Spotify Playlists, Albums, and Tracks
  // -------------------------------------------------------------
  let type = 'playlist';
  let id = '';

  const fullMatch = sanitized.match(
    /(?:spotify\.com\/(?:intl-[a-z]+\/)?(playlist|album|track)\/|spotify:(playlist|album|track):)([a-zA-Z0-9]+)/i
  );

  if (fullMatch) {
    type = (fullMatch[1] || fullMatch[2]).toLowerCase();
    id = fullMatch[3];
  } else {
    const idMatch = sanitized.match(/^([a-zA-Z0-9]{15,35})(?:\?.*)?$/);
    if (idMatch) {
      id = idMatch[1];
      type = 'playlist';
    } else {
      const anyBase62 = sanitized.match(/([a-zA-Z0-9]{20,25})/);
      if (anyBase62) {
        id = anyBase62[1];
        type = 'playlist';
      }
    }
  }

  if (!id) {
    return res.status(400).json({
      success: false,
      error: 'Please paste a valid YouTube Music or Spotify playlist link.',
    });
  }

  try {
    const embedUrl = `https://open.spotify.com/embed/${type}/${id}`;
    const spotifyRes = await fetch(embedUrl, {
      headers: {
        'User-Agent':
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/123.0.0.0 Safari/537.36',
        'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        'Accept-Language': 'en-US,en;q=0.9',
      },
      signal: AbortSignal.timeout(15000), // Generous 15-second timeout
    });

    if (!spotifyRes.ok) {
      return res.status(404).json({
        success: false,
        error: `Spotify returned status ${spotifyRes.status}. Please ensure this link is public and valid.`,
      });
    }

    const html = await spotifyRes.text();
    const scriptMatch = html.match(/<script id="__NEXT_DATA__"[^>]*>(.*?)<\/script>/s);

    if (!scriptMatch) {
      return res.status(502).json({
        success: false,
        error: 'Could not extract playlist information from Spotify embed page.',
      });
    }

    const nextData = JSON.parse(scriptMatch[1]);
    const entity = nextData.props?.pageProps?.state?.data?.entity;

    if (!entity) {
      const pageStatus = nextData.props?.pageProps?.status;
      if (pageStatus === 404 || pageStatus === 500) {
        return res.status(404).json({
          success: false,
          error: 'Spotify item not found. Please verify the URL or ID and make sure it is public.',
        });
      }
      return res.status(404).json({
        success: false,
        error: 'Spotify track or playlist data not found. Please ensure the link is public.',
      });
    }

    const title = entity.title || entity.name || 'Spotify Import';
    const coverUrl =
      entity.coverArt?.sources?.[0]?.url ||
      entity.visualIdentity?.image?.[0]?.url ||
      null;

    const tracks = [];

    if (Array.isArray(entity.trackList) && entity.trackList.length > 0) {
      for (const item of entity.trackList) {
        const itemTitle = (item.title || item.name || '').trim();
        const artist = (
          item.subtitle ||
          (Array.isArray(item.artists) ? item.artists.map((a) => a.name).join(', ') : '') ||
          ''
        )
          .trim()
          .replace(/\u00a0/g, ' ');

        const duration = item.duration
          ? Math.round((typeof item.duration === 'number' ? item.duration : 0) / 1000)
          : 0;

        if (itemTitle) {
          tracks.push({
            title: itemTitle,
            artist: artist || 'Unknown Artist',
            duration,
          });
        }
      }
    } else if (type === 'track') {
      const trackTitle = (entity.title || entity.name || '').trim();
      const artist = (
        (Array.isArray(entity.artists) ? entity.artists.map((a) => a.name).join(', ') : '') ||
        entity.subtitle ||
        ''
      )
        .trim()
        .replace(/\u00a0/g, ' ');

      const duration = entity.duration
        ? Math.round((typeof entity.duration === 'number' ? entity.duration : 0) / 1000)
        : 0;

      if (trackTitle) {
        tracks.push({
          title: trackTitle,
          artist: artist || 'Unknown Artist',
          duration,
        });
      }
    }

    if (tracks.length === 0) {
      return res.status(404).json({
        success: false,
        error: 'No playable tracks found in this Spotify item.',
      });
    }

    return res.status(200).json({
      success: true,
      type: 'spotify',
      id,
      title,
      coverUrl,
      trackCount: tracks.length,
      tracks,
    });
  } catch (err) {
    console.error('[Playlist Resolver Error]:', err);
    const msg =
      err.name === 'AbortError' || err.name === 'TimeoutError'
        ? 'Connection to Spotify timed out. Please check your internet connection or try again.'
        : err.message || 'Failed to resolve playlist link.';
    return res.status(500).json({
      success: false,
      error: msg,
    });
  }
};
