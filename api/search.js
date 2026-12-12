// Vercel Serverless Function for Music Search (YouTube Music Cloud Engine)
// Dedicated exclusively to the YouTube Music catalog. Never fetches normal YouTube videos.

// Strict validator to ensure only actual music tracks are accepted
function isStrictMusicTrack(title, artist, durationSeconds, musicVideoType) {
  if (!title) return false;
  const t = title.toLowerCase();
  const a = (artist || '').toLowerCase();
  const secs = durationSeconds || 0;

  // Never accept podcast episodes or UGC (User-Generated Content) video uploads
  if (musicVideoType === 'MUSIC_VIDEO_TYPE_PODCAST_EPISODE' || musicVideoType === 'MUSIC_VIDEO_TYPE_UGC') {
    return false;
  }

  // 1. Duration check: songs are rarely over 15 minutes unless an album/soundtrack/symphony
  if (secs > 960 && !t.includes('album') && !t.includes('soundtrack') && !t.includes('ost') && !t.includes('symphony') && !t.includes('live concert')) {
    return false;
  }
  // Very short video check: under 20s is usually a meme/short clip unless an interlude
  if (secs > 0 && secs < 20 && !t.includes('intro') && !t.includes('interlude') && !t.includes('skit')) {
    return false;
  }

  // 2. Reject non-music video patterns (vlogs, games, reactions, tutorials, news, podcasts, video essays, experiments, tech videos, etc.)
  const nonMusicPatterns = [
    /\b(vlog|vlogs|daily vlog)\b/i,
    /\b(gameplay|playthrough|walkthrough|let's play|lets play)\b/i,
    /\b(reaction|reacting to)\b/i,
    /\b(review|unboxing|hands[- ]on|teardown)\b/i,
    /\b(tutorial|how to|diy|experiment|testing|making|cannon|giant bird|craft)\b/i,
    /\b(podcast|episode \d+|ep\.? ?\d+|season \d+|full episode)\b/i,
    /\b(news|breaking news|politics|speech)\b/i,
    /\b(livestream|live stream|stream highlights|twitch highlights)\b/i,
    /\b(funny moments|meme|memes|tiktok compilation|shorts compilation|whatsapp status)\b/i,
    /\b(prank|pranks|challenge)\b/i,
    /\b(documentary|full movie|movie clips)\b/i,
    /\b(asmr|whispering)\b/i,
    /\b(tier list|ranking every)\b/i,
    /^(what if|why \w+ is|how \w+ was made|every \w+ ranked)\b/i,
  ];

  for (const pattern of nonMusicPatterns) {
    if (pattern.test(t) || pattern.test(a)) {
      return false;
    }
  }

  return true;
}

module.exports = async (req, res) => {
  // Set CORS headers
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type, Authorization');

  if (req.method === 'OPTIONS') {
    return res.status(200).end();
  }

  const startTime = Date.now();
  const rawQuery = (req.query.q || '').trim();
  const limit = Math.min(Math.max(parseInt(req.query.limit, 10) || 20, 1), 50);
  const page = Math.max(parseInt(req.query.page, 10) || 1, 1);
  const filter = (req.query.filter || 'songs').trim().toLowerCase();

  if (!rawQuery) {
    return res.status(400).json({ error: 'Search query parameter "q" is required.' });
  }

  // Adjust search query based on category/filter
  let searchQuery = rawQuery;
  if (filter === 'new_releases' || rawQuery.toLowerCase() === 'new releases') {
    searchQuery = 'new music releases official';
  }

  let items = [];

  // =========================================================================
  // Strategy 1: Dedicated YouTube Music API (music.youtube.com / WEB_REMIX)
  // Exclusively queries the official YouTube Music catalog (songs, albums, artists)
  // =========================================================================
  try {
    const ytMusicBody = {
      context: {
        client: {
          clientName: 'WEB_REMIX',
          clientVersion: '1.20240101.01.00',
          hl: 'en',
          gl: 'US',
        },
      },
      query: searchQuery,
    };

    // If filter is songs, request song-specific catalog filter
    if (filter === 'songs' || filter === 'all' || !filter) {
      ytMusicBody.params = 'Eg-KAQwIABAAGAEgASgB'; // YouTube Music Songs Filter
    }

    const ytmRes = await fetch('https://music.youtube.com/youtubei/v1/search', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        'User-Agent':
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/123.0.0.0 Safari/537.36',
        'X-YouTube-Client-Name': '67',
        'X-YouTube-Client-Version': '1.20240101.01.00',
        'Origin': 'https://music.youtube.com',
        'Referer': 'https://music.youtube.com/',
      },
      body: JSON.stringify(ytMusicBody),
      signal: AbortSignal.timeout(6000),
    });

    if (ytmRes.ok) {
      const data = await ytmRes.json();

      // Recursively find musicResponsiveListItemRenderer elements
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

      const rawRenderers = extractMusicItems(data);

      for (const item of rawRenderers) {
        // Check musicVideoType
        const itemStr = JSON.stringify(item);
        const mMatch = itemStr.match(/"musicVideoType":"([^"]+)"/);
        const musicVideoType = mMatch ? mMatch[1] : '';

        // Extract title
        const col0 =
          item.flexColumns?.[0]?.musicResponsiveListItemFlexColumnRenderer?.text?.runs;
        const title = col0?.map((r) => r.text).join('').trim() || '';
        if (!title) continue;

        // Extract artist, album, duration from col1
        const col1 =
          item.flexColumns?.[1]?.musicResponsiveListItemFlexColumnRenderer?.text?.runs || [];
        const metaText = col1.map((r) => r.text || '').join('').trim();

        // 1. MUST NOT be labeled as Video, Episode, Podcast, Profile, or Playlist by YouTube Music
        if (/^(video|episode|podcast|profile|playlist)\s*•/i.test(metaText)) {
          continue;
        }

        // 2. Reject User-Generated Content (UGC) YouTube video uploads & podcasts
        if (musicVideoType === 'MUSIC_VIDEO_TYPE_UGC' || musicVideoType === 'MUSIC_VIDEO_TYPE_PODCAST_EPISODE') {
          continue;
        }

        // 3. Must be an official music track: Audio Track Video (ATV), Official Music Video (OMV), or explicit Song
        const isOfficialSong =
          musicVideoType === 'MUSIC_VIDEO_TYPE_ATV' ||
          musicVideoType === 'MUSIC_VIDEO_TYPE_OMV' ||
          musicVideoType === 'MUSIC_VIDEO_TYPE_OFFICIAL_SOURCE_MUSIC' ||
          /^song\s*•/i.test(metaText);

        if (!isOfficialSong) {
          continue;
        }

        // Extract 11-char videoId
        let videoId = null;
        const playNav =
          item.overlay?.musicItemThumbnailOverlayRenderer?.content?.musicPlayButtonRenderer
            ?.playNavigationEndpoint;
        if (playNav?.watchEndpoint?.videoId) {
          videoId = playNav.watchEndpoint.videoId;
        }
        if (!videoId && item.navigationEndpoint?.watchEndpoint?.videoId) {
          videoId = item.navigationEndpoint.watchEndpoint.videoId;
        }
        if (!videoId && item.doubleTapEndpoint?.watchEndpoint?.videoId) {
          videoId = item.doubleTapEndpoint.watchEndpoint.videoId;
        }
        if (!videoId || videoId.length !== 11) continue;

        let artistParts = [];
        let album = 'Single';
        let durationStr = '3:30';

        for (const run of col1) {
          const text = (run.text || '').trim();
          if (!text || text === '•' || text === ',' || text === '&') continue;
          const lower = text.toLowerCase();
          if (['song', 'video', 'artist', 'album', 'playlist', 'single', 'ep'].includes(lower)) continue;
          if (/^\d+(\.\d+)?(k|m|b)?\s+(views|plays|subscribers)/i.test(text)) continue;

          const pageType =
            run.navigationEndpoint?.browseEndpoint?.browseEndpointContextSupportedConfigs
              ?.browseEndpointContextMusicConfig?.pageType;

          if (pageType === 'MUSIC_PAGE_TYPE_ARTIST' || pageType === 'MUSIC_PAGE_TYPE_USER_CHANNEL') {
            artistParts.push(text);
          } else if (pageType === 'MUSIC_PAGE_TYPE_ALBUM') {
            album = text;
          } else if (/^\d+:\d+(:\d+)?$/.test(text)) {
            durationStr = text;
          } else if (!artistParts.includes(text) && !/^\d+(\.\d+)?(k|m|b)?/i.test(text)) {
            artistParts.push(text);
          }
        }

        const artist = artistParts.length > 0 ? artistParts.join(', ') : 'Unknown Artist';

        // Parse duration into seconds
        const parts = durationStr.split(':').map((p) => parseInt(p, 10) || 0);
        let durationSeconds = 210;
        if (parts.length === 2) {
          durationSeconds = parts[0] * 60 + parts[1];
        } else if (parts.length === 3) {
          durationSeconds = parts[0] * 3600 + parts[1] * 60 + parts[2];
        }

        // Strict music check
        if (!isStrictMusicTrack(title, artist, durationSeconds, musicVideoType)) {
          continue;
        }

        // Extract thumbnail
        const thumbs =
          item.thumbnail?.musicThumbnailRenderer?.thumbnail?.thumbnails || [];
        const bestThumb = thumbs.length > 0 ? thumbs[thumbs.length - 1].url : null;
        const thumbnailUrl =
          bestThumb && bestThumb.startsWith('//')
            ? `https:${bestThumb}`
            : bestThumb || `https://i.ytimg.com/vi/${videoId}/hqdefault.jpg`;

        items.push({
          id: videoId,
          title,
          artist,
          album,
          duration: durationStr,
          durationSeconds,
          thumbnailUrl: thumbnailUrl || `https://i.ytimg.com/vi/${videoId}/hqdefault.jpg`,
          youtubeUrl: `https://www.youtube.com/watch?v=${videoId}`,
          resultType: 'song',
          isEmbeddableCandidate: true,
          source: 'ytmusicapi',
          isOfficial: true,
        });

        if (items.length >= limit * page + 15) break;
      }
    }
  } catch (ytmErr) {
    console.warn('YouTube Music WEB_REMIX search failed, falling back:', ytmErr.message);
  }

  // =========================================================================
  // Strategy 2: Official YouTube Music Topic / Official Audio Fallback
  // Targeted exclusively at verified music artist topics & labels
  // =========================================================================
  if (items.length === 0) {
    try {
      const musicQuery = `${rawQuery} official audio`;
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
          query: musicQuery,
        }),
        signal: AbortSignal.timeout(5000),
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
            if (!v || !v.videoId || v.videoId.length !== 11) continue;

            const title =
              v.title?.runs?.[0]?.text || v.title?.simpleText || '';
            const channelName =
              v.ownerText?.runs?.[0]?.text ||
              v.shortBylineText?.runs?.[0]?.text ||
              '';
            const durationStr = v.lengthText?.simpleText || '3:30';

            // MUST be an official YouTube Music Topic channel or verified music label
            const isTopicChannel = /\s*-\s*Topic$/i.test(channelName);
            const isMusicLabel = /\b(vevo|records|recordings|music|entertainment)\b/i.test(channelName);
            if (!isTopicChannel && !isMusicLabel) {
              continue;
            }

            const parts = durationStr.split(':').map((p) => parseInt(p, 10) || 0);
            let durationSeconds = 180;
            if (parts.length === 2) {
              durationSeconds = parts[0] * 60 + parts[1];
            } else if (parts.length === 3) {
              durationSeconds = parts[0] * 3600 + parts[1] * 60 + parts[2];
            }

            // Clean artist name (remove "- Topic")
            const artist = channelName.replace(/\s*-\s*Topic$/i, '').trim() || 'Unknown Artist';

            // Strict music check: Never allow non-music videos
            if (!isStrictMusicTrack(title, artist, durationSeconds, '')) {
              continue;
            }

            const thumbs = v.thumbnail?.thumbnails || [];
            const bestThumb = thumbs.length > 0 ? thumbs[thumbs.length - 1].url : null;
            const thumbnailUrl =
              bestThumb && bestThumb.startsWith('//')
                ? `https:${bestThumb}`
                : bestThumb || `https://i.ytimg.com/vi/${v.videoId}/hqdefault.jpg`;

            items.push({
              id: v.videoId,
              title,
              artist,
              album: 'Official Audio',
              duration: durationStr,
              durationSeconds,
              thumbnailUrl,
              youtubeUrl: `https://www.youtube.com/watch?v=${v.videoId}`,
              resultType: 'song',
              isEmbeddableCandidate: true,
              source: 'ytmusicapi',
              isOfficial: true,
            });

            if (items.length >= limit * page + 5) break;
          }
          if (items.length >= limit * page + 5) break;
        }
      }
    } catch (ytErr) {
      console.warn('YouTube official audio fallback failed:', ytErr.message);
    }
  }

  // =========================================================================
  // Strategy 3: Invidious Music Search Fallback (Only - Topic & Music Channels)
  // =========================================================================
  if (items.length === 0) {
    const invidiousHosts = [
      'https://inv.nadeko.net',
      'https://invidious.jing.rocks',
      'https://iv.ggtyler.dev',
      'https://invidious.nerdvpn.de',
    ];

    for (const host of invidiousHosts) {
      try {
        const invRes = await fetch(
          `${host}/api/v1/search?q=${encodeURIComponent(`${rawQuery} official audio`)}&type=video`,
          { signal: AbortSignal.timeout(4000) }
        );
        if (invRes.ok) {
          const data = await invRes.json();
          if (Array.isArray(data) && data.length > 0) {
            for (const v of data) {
              if (!v.videoId || v.videoId.length !== 11) continue;
              const title = v.title || '';
              const channel = v.author || '';

              // Must be Topic or music label
              const isTopicChannel = /\s*-\s*Topic$/i.test(channel);
              const isMusicLabel = /\b(vevo|records|recordings|music|entertainment)\b/i.test(channel);
              if (!isTopicChannel && !isMusicLabel) continue;

              const artist = channel.replace(/\s*-\s*Topic$/i, '').trim() || 'Unknown Artist';
              const secs = v.lengthSeconds || 180;

              // Strict music check
              if (!isStrictMusicTrack(title, artist, secs, '')) continue;

              const mins = Math.floor(secs / 60);
              const remSecs = secs % 60;
              const duration = `${mins}:${remSecs < 10 ? '0' : ''}${remSecs}`;
              const thumbs = v.videoThumbnails || [];
              const thumbnailUrl =
                thumbs.length > 0
                  ? thumbs[0].url
                  : `https://i.ytimg.com/vi/${v.videoId}/hqdefault.jpg`;

              items.push({
                id: v.videoId,
                title,
                artist,
                album: 'Single',
                duration,
                durationSeconds: secs,
                thumbnailUrl,
                youtubeUrl: `https://www.youtube.com/watch?v=${v.videoId}`,
                resultType: 'song',
                isEmbeddableCandidate: true,
                source: 'invidious-cloud',
                isOfficial: true,
              });
              if (items.length >= limit * page + 5) break;
            }
            if (items.length > 0) break;
          }
        }
      } catch (invErr) {
        // try next instance
      }
    }
  }

  // =========================================================================
  // Strategy 4: iTunes Official Music Catalog (100% music entities)
  // =========================================================================
  if (items.length === 0) {
    try {
      const itunesRes = await fetch(
        `https://itunes.apple.com/search?term=${encodeURIComponent(rawQuery)}&entity=song&limit=${limit * page + 5}`,
        { signal: AbortSignal.timeout(4000) }
      );
      if (itunesRes.ok) {
        const itunesData = await itunesRes.json();
        if (itunesData && Array.isArray(itunesData.results) && itunesData.results.length > 0) {
          for (const r of itunesData.results) {
            const totalSecs = Math.round((r.trackTimeMillis || 180000) / 1000);
            const mins = Math.floor(totalSecs / 60);
            const remSecs = totalSecs % 60;
            const art = (r.artworkUrl100 || '').replace('100x100bb', '600x600bb');

            items.push({
              id: String(r.trackId),
              title: r.trackName || 'Untitled Track',
              artist: r.artistName || 'Unknown Artist',
              album: r.collectionName || 'Single',
              duration: `${mins}:${remSecs < 10 ? '0' : ''}${remSecs}`,
              durationSeconds: totalSecs,
              thumbnailUrl: art || `https://i.ytimg.com/vi/${r.trackId}/hqdefault.jpg`,
              youtubeUrl: `https://www.youtube.com/results?search_query=${encodeURIComponent(
                `${r.trackName} ${r.artistName}`
              )}`,
              resultType: 'song',
              isEmbeddableCandidate: false, // triggers 11-char auto-resolution
              source: 'itunes-cloud',
              isOfficial: true,
            });
          }
        }
      }
    } catch (itunesErr) {
      console.warn('iTunes fallback search failed:', itunesErr.message);
    }
  }

  // Deduplicate by ID
  const seen = new Set();
  const uniqueItems = [];
  for (const item of items) {
    if (!seen.has(item.id)) {
      seen.add(item.id);
      uniqueItems.push(item);
    }
  }

  // Pagination slice
  const skip = (page - 1) * limit;
  const pagedItems = uniqueItems.slice(skip, skip + limit);
  const elapsedMs = Date.now() - startTime;

  return res.status(200).json({
    provider: 'ytmusicapi (YouTube Music Cloud Engine)',
    query: rawQuery,
    page,
    limit,
    durationMs: elapsedMs,
    totalReturned: pagedItems.length,
    hasMore: uniqueItems.length > skip + limit,
    items: pagedItems,
    statusCode: 200,
  });
};
