import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:youtube_explode_dart/youtube_explode_dart.dart' as yt;
import '../models/track.dart';
import '../models/playlist.dart';
import 'app_settings_service.dart';

class MusicService {
  static final MusicService _instance = MusicService._internal();
  factory MusicService() => _instance;
  MusicService._internal();

  final yt.YoutubeExplode _ytExplode = yt.YoutubeExplode();
  final Map<String, ({List<Uri> urls, DateTime cachedAt})> _streamCache = {};
  final Map<String, Future<List<Uri>>> _inFlightStreams = {};
  final Map<String, ({List<({Uri videoUrl, Uri? audioUrl})> list, DateTime cachedAt})>
      _videoCandidateCache = {};
  final Map<String, Future<List<({Uri videoUrl, Uri? audioUrl})>>> _inFlightVideo = {};

  static const List<String> _invidiousHosts = [
    'https://yt.chocolatemoo53.com',
    'https://inv.nadeko.net',
    'https://invidious.nerdvpn.de',
    'https://iv.ggtyler.dev',
  ];

  static const List<String> _pipedHosts = [
    'https://api.piped.private.coffee',
  ];

  /// Race multiple futures and return the FIRST one that completes successfully
  /// (ignoring any fast errors from blocked/dead hosts). Unlike [Future.any],
  /// a single rejection does NOT abort the other in-flight requests.
  Future<T?> _raceForFirst<T>(List<Future<T?>> futures) {
    if (futures.isEmpty) return Future.value(null);
    final completer = Completer<T?>();
    var remaining = futures.length;

    for (final future in futures) {
      future.then((value) {
        if (value != null && !completer.isCompleted) {
          completer.complete(value);
          return;
        }
        remaining--;
        if (remaining == 0 && !completer.isCompleted) {
          completer.complete(null);
        }
      }).catchError((_) {
        remaining--;
        if (remaining == 0 && !completer.isCompleted) {
          completer.complete(null);
        }
      });
    }
    return completer.future;
  }

  /// Strip YouTube video noise so fallback music catalogs match the actual song.
  String _cleanSongQuery(String raw) {
    return raw
        .replaceAll(RegExp(r'\([^)]*(official|video|audio|lyric|lyrical|hd|4k|full song|mv|visualizer)[^)]*\)', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'\[[^\]]*(official|video|audio|lyric|lyrical|hd|4k|full song|mv|visualizer)[^\]]*\]', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'\b(official video|official audio|lyrical video|lyric video|full video|video song|audio song|music video|topic)\b', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'[|•]'), ' ')
        .replaceAll(RegExp(r'@[A-Za-z0-9_]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// Decode common HTML entities in API song titles.
  String _decodeHtml(String input) {
    return input
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#039;', "'")
        .replaceAll('&#39;', "'")
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>');
  }

  /// Build ordered bitrate URLs on JioSaavn's fast unsigned `aac.saavncdn.com` CDN.
  List<Uri> _buildSaavnQualityUrls(String baseUrlOrPath) {
    final uri = Uri.tryParse(baseUrlOrPath);
    if (uri == null || uri.path.isEmpty) return [];
    final match = RegExp(r'^(.+)_\d+(\.mp4|\.m4a)$').firstMatch(uri.path);
    final quality = AppSettingsService().streamingQualityNotifier.value;
    final preferredOrder = quality == StreamingQuality.low
        ? ['96', '48', '160', '320']
        : quality == StreamingQuality.normal
            ? ['160', '96', '320', '48']
            : ['320', '160', '96', '48'];

    final urls = <Uri>[];
    if (match != null) {
      final prefix = match.group(1)!;
      final ext = match.group(2)!;
      for (final b in preferredOrder) {
        urls.add(Uri.parse('https://aac.saavncdn.com${prefix}_$b$ext'));
      }
    } else {
      urls.add(Uri.parse('https://aac.saavncdn.com${uri.path}'));
    }
    return urls;
  }

  /// Build candidate search queries from raw YouTube title/artist (most specific -> broadest).
  List<String> _buildSearchQueries(String rawQuery) {
    final queries = <String>[];
    void addUnique(String q) {
      final trimmed = q.trim();
      if (trimmed.isNotEmpty && !queries.contains(trimmed)) {
        queries.add(trimmed);
      }
    }

    // If rawQuery contains a separator like " - " or " | ", extract the song-title side first
    final primarySegment = rawQuery.split(RegExp(r'\s*[-|•]\s*')).first;
    final cleanedFull = _cleanSongQuery(rawQuery);
    final cleanedPrimary = _cleanSongQuery(primarySegment);

    final fullWords = cleanedFull.split(' ').where((w) => w.length > 1).toList();
    if (fullWords.isNotEmpty) {
      addUnique(fullWords.length > 6 ? fullWords.take(6).join(' ') : fullWords.join(' '));
    }

    final primaryWords = cleanedPrimary.split(' ').where((w) => w.length > 1).toList();
    if (primaryWords.isNotEmpty) {
      addUnique(primaryWords.length > 4 ? primaryWords.take(4).join(' ') : primaryWords.join(' '));
      if (primaryWords.length > 2) {
        addUnique(primaryWords.take(2).join(' '));
      }
      if (primaryWords.first.length >= 3) {
        addUnique(primaryWords.first);
      }
    } else if (fullWords.length > 2) {
      addUnique(fullWords.take(2).join(' '));
    }

    return queries;
  }

  /// Score how well a candidate song title/artist matches the cleaned search query tokens.
  int _scoreMatch(String title, String subtitle, Set<String> queryTokens) {
    final normTitle = _decodeHtml(title).toLowerCase();
    final haystack = '$normTitle ${_decodeHtml(subtitle).toLowerCase()}';
    var score = 0;
    for (final tok in queryTokens) {
      if (normTitle.contains(tok)) {
        score += 3;
      } else if (haystack.contains(tok)) {
        score += 1;
      }
    }
    return score;
  }

  /// Direct JioSaavn resolver (zero proxy, ~0.5-1s total, HTTP 206 unsigned `aac.saavncdn.com` CDN).
  Future<List<Uri>> _fetchDirectJioSaavnCandidates(String rawQuery) async {
    final queries = _buildSearchQueries(rawQuery);
    if (queries.isEmpty) return [];

    final allTokens = queries.first
        .split(' ')
        .map((w) => w.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), ''))
        .where((w) => w.length >= 3)
        .toSet();

    for (final query in queries.take(3)) {
      try {
        final searchRes = await http
            .get(
              Uri.parse(
                'https://www.jiosaavn.com/api.php?__call=search.getResults&_format=json&_marker=0&api_version=4&ctx=web6dot0&q=${Uri.encodeComponent(query)}&p=1&n=6',
              ),
              headers: const {
                'User-Agent':
                    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/123.0.0.0 Safari/537.36',
              },
            )
            .timeout(const Duration(seconds: 5));
        if (searchRes.statusCode != 200) continue;

        final data = jsonDecode(searchRes.body);
        final results = data['results'] as List? ?? [];
        if (results.isEmpty) continue;

        Map<String, dynamic>? best;
        int bestScore = -1;
        for (final item in results) {
          if (item is! Map<String, dynamic>) continue;
          final moreInfo = item['more_info'] as Map<String, dynamic>?;
          final encUrl = moreInfo?['encrypted_media_url']?.toString() ?? '';
          if (encUrl.isEmpty) continue;
          final title = item['title']?.toString() ?? '';
          final subtitle = item['subtitle']?.toString() ?? '';
          final score = _scoreMatch(title, subtitle, allTokens);
          if (score > bestScore) {
            bestScore = score;
            best = item;
          }
        }

        // Accept best match if it shares at least one keyword (or on the final broadened retry, top result)
        if (best == null) continue;
        final isLastBroadRetry = query == queries.last && queries.length > 1;
        if (allTokens.isNotEmpty && bestScore == 0 && !isLastBroadRetry) continue;

        final encUrl = (best['more_info'] as Map<String, dynamic>)['encrypted_media_url'].toString();
        final authRes = await http
            .get(
              Uri.parse(
                'https://www.jiosaavn.com/api.php?__call=song.generateAuthToken&url=${Uri.encodeQueryComponent(encUrl)}&bitrate=160&api_version=4&_format=json&ctx=web6dot0&_marker=0',
              ),
              headers: const {
                'User-Agent':
                    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/123.0.0.0 Safari/537.36',
              },
            )
            .timeout(const Duration(seconds: 5));
        if (authRes.statusCode != 200) continue;

        final authData = jsonDecode(authRes.body);
        final authUrl = authData['auth_url']?.toString() ?? '';
        if (authUrl.isEmpty) continue;

        final urls = _buildSaavnQualityUrls(authUrl);
        if (urls.isNotEmpty) return urls;
      } catch (_) {
        // Try next broadened query
      }
    }
    return [];
  }

  /// Resolve direct AAC/MP4 stream URLs from JioSaavn (direct official API first, proxy fallback).
  Future<List<Uri>> _fetchJioSaavnCandidates(String rawQuery) async {
    final direct = await _fetchDirectJioSaavnCandidates(rawQuery);
    if (direct.isNotEmpty) return direct;

    final queries = _buildSearchQueries(rawQuery);
    if (queries.isEmpty) return [];

    final queryTokens = queries.first
        .split(' ')
        .map((w) => w.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), ''))
        .where((w) => w.length >= 3)
        .toSet();

    for (final query in queries.take(2)) {
      try {
        final res = await http
            .get(Uri.parse(
              'https://jiosaavn-api-privatecvc2.vercel.app/search/songs?query=${Uri.encodeComponent(query)}&limit=5',
            ))
            .timeout(const Duration(seconds: 7));
        if (res.statusCode != 200) continue;

        final data = jsonDecode(res.body);
        final results = data['data']?['results'] as List? ?? [];
        if (results.isEmpty) continue;

        Map<String, dynamic>? best;
        int bestScore = -1;
        for (final item in results) {
          if (item is! Map<String, dynamic>) continue;
          final name = item['name']?.toString() ?? '';
          final artists = item['primaryArtists']?.toString() ?? '';
          final score = _scoreMatch(name, artists, queryTokens);
          if (score > bestScore) {
            bestScore = score;
            best = item;
          }
        }

        if (best == null || (queryTokens.isNotEmpty && bestScore == 0)) continue;

        final downloadUrls = best['downloadUrl'] as List? ?? [];
        if (downloadUrls.isEmpty) continue;

        final quality = AppSettingsService().streamingQualityNotifier.value;
        final preferredOrder = quality == StreamingQuality.low
            ? ['96kbps', '48kbps', '160kbps', '320kbps']
            : quality == StreamingQuality.normal
                ? ['160kbps', '96kbps', '320kbps', '48kbps']
                : ['320kbps', '160kbps', '96kbps', '48kbps'];

        final urls = <Uri>[];
        for (final q in preferredOrder) {
          for (final entry in downloadUrls) {
            if (entry is Map &&
                entry['quality']?.toString() == q &&
                (entry['link']?.toString() ?? '').isNotEmpty) {
              final uri = Uri.parse(entry['link'].toString());
              if (!urls.contains(uri)) urls.add(uri);
            }
          }
        }
        for (final entry in downloadUrls.reversed) {
          if (entry is Map && (entry['link']?.toString() ?? '').isNotEmpty) {
            final uri = Uri.parse(entry['link'].toString());
            if (!urls.contains(uri)) urls.add(uri);
          }
        }
        if (urls.isNotEmpty) return urls;
      } catch (_) {}
    }
    return [];
  }

  /// High-performance multi-engine search:
  /// 1. Direct YoutubeExplode Search (fast & reliable)
  /// 2. YouTube Innertube API Fallback
  /// 3. Invidious Public Cluster Fallback
  /// 4. iTunes Catalog Fallback
  Future<List<MusicTrack>> search(String query, {int limit = 20}) async {
    final sanitized = query.trim();
    if (sanitized.isEmpty) return [];

    // 1. Direct YouTube Innertube API (single fast POST, ~250-400ms)
    try {
      final tracks = await _searchInnertube(sanitized, limit: limit);
      if (tracks.isNotEmpty) return tracks;
    } catch (_) {}

    // 2. YoutubeExplode Direct Search Fallback
    try {
      final tracks = await _searchYoutubeExplode(sanitized, limit: limit);
      if (tracks.isNotEmpty) return tracks;
    } catch (_) {}

    // 3. iTunes Catalog Fallback (fast, ~0.4s)
    try {
      final tracks = await _searchItunes(sanitized, limit: limit);
      if (tracks.isNotEmpty) return tracks;
    } catch (_) {}

    // 4. Invidious Cluster Fallback
    try {
      final tracks = await _searchInvidious(sanitized, limit: limit);
      if (tracks.isNotEmpty) return tracks;
    } catch (_) {}

    return [];
  }

  Future<List<MusicTrack>> _searchYoutubeExplode(String query, {int limit = 20}) async {
    final searchList = await _ytExplode.search
        .search(query)
        .timeout(const Duration(seconds: 8));
    final tracks = <MusicTrack>[];

    for (final v in searchList) {
      final videoId = v.id.value;
      if (videoId.length != 11) continue;

      final dur = v.duration ?? const Duration(minutes: 3, seconds: 30);
      final secs = dur.inSeconds;
      final mins = secs ~/ 60;
      final rem = secs % 60;
      final durationStr = secs >= 3600
          ? '${secs ~/ 3600}:${((secs % 3600) ~/ 60).toString().padLeft(2, '0')}:${rem.toString().padLeft(2, '0')}'
          : '$mins:${rem < 10 ? '0' : ''}$rem';

      final thumbUrl = v.thumbnails.highResUrl.isNotEmpty
          ? v.thumbnails.highResUrl
          : 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg';

      tracks.add(MusicTrack(
        id: videoId,
        title: v.title,
        artist: v.author,
        album: 'Single',
        duration: durationStr,
        durationSeconds: secs,
        thumbnailUrl: thumbUrl,
        youtubeUrl: 'https://www.youtube.com/watch?v=$videoId',
        isEmbeddableCandidate: true,
        source: 'yt_explode',
      ));

      if (tracks.length >= limit) break;
    }

    return tracks;
  }

  Future<List<MusicTrack>> _searchInnertube(String query, {int limit = 20}) async {
    final response = await http.post(
      Uri.parse('https://www.youtube.com/youtubei/v1/search?prettyPrint=false'),
      headers: {
        'Content-Type': 'application/json',
        'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/123.0.0.0 Safari/537.36',
        'X-YouTube-Client-Name': '1',
        'X-YouTube-Client-Version': '2.20240101.01.00',
      },
      body: jsonEncode({
        'context': {
          'client': {
            'clientName': 'WEB',
            'clientVersion': '2.20240101.01.00',
            'hl': 'en',
            'gl': 'US',
          },
        },
        'query': query,
      }),
    ).timeout(const Duration(seconds: 5));

    if (response.statusCode != 200) return [];
    final data = jsonDecode(response.body);
    final sections = data['contents']?['twoColumnSearchResultsRenderer']?['primaryContents']?['sectionListRenderer']?['contents'] as List? ?? [];
    final tracks = <MusicTrack>[];

    for (final section in sections) {
      final contents = section['itemSectionRenderer']?['contents'] as List? ?? [];
      for (final item in contents) {
        final v = item['videoRenderer'];
        if (v == null || v['videoId'] == null) continue;
        final videoId = v['videoId'] as String;
        if (videoId.length != 11) continue;

        final title = v['title']?['runs']?[0]?['text'] ?? v['title']?['simpleText'] ?? 'Track';
        final artist = v['ownerText']?['runs']?[0]?['text'] ?? v['shortBylineText']?[0]?['text'] ?? 'Artist';
        final durationStr = v['lengthText']?['simpleText'] ?? '3:30';

        final parts = durationStr.split(':').map((p) => int.tryParse(p) ?? 0).toList();
        int durationSecs = 180;
        if (parts.length == 2) {
          durationSecs = parts[0] * 60 + parts[1];
        } else if (parts.length == 3) {
          durationSecs = parts[0] * 3600 + parts[1] * 60 + parts[2];
        }

        final thumbs = v['thumbnail']?['thumbnails'] as List? ?? [];
        String thumbnailUrl = 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg';
        if (thumbs.isNotEmpty) {
          final thumbUrl = thumbs.last['url'] as String?;
          if (thumbUrl != null && thumbUrl.isNotEmpty) {
            thumbnailUrl = thumbUrl.startsWith('//') ? 'https:$thumbUrl' : thumbUrl;
          }
        }

        tracks.add(MusicTrack(
          id: videoId,
          title: title,
          artist: artist,
          album: 'Single',
          duration: durationStr,
          durationSeconds: durationSecs,
          thumbnailUrl: thumbnailUrl,
          youtubeUrl: 'https://www.youtube.com/watch?v=$videoId',
          isEmbeddableCandidate: true,
          source: 'innertube',
        ));

        if (tracks.length >= limit) break;
      }
      if (tracks.length >= limit) break;
    }

    return tracks;
  }

  String _normalizedSongKey(String raw) {
    var s = _decodeHtml(raw).toLowerCase();
    s = s.replaceAll(RegExp(r'\([^)]*\)'), ' ');
    s = s.replaceAll(RegExp(r'\[[^\]]*\]'), ' ');
    s = s.split('|').first.split('•').first;
    s = s.replaceAll(
      RegExp(
        r'\b(official|video|audio|lyrical|lyric|lyrics|full\s*song|full\s*video|music\s*video|hd|4k|8d|slowed|reverb|lofi|lo-fi|status|whatsapp|reels|trending|viral|remix|cover|unplugged|live|version|feat\.?|ft\.?|song|music)\b',
        caseSensitive: false,
      ),
      ' ',
    );
    s = s.replaceAll(RegExp(r'[^a-z0-9\u0900-\u0d7f]+'), ' ');
    return s.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  bool isSameSong(MusicTrack a, MusicTrack b) {
    if (a.id == b.id) return true;
    final keyA = _normalizedSongKey(a.title);
    final keyB = _normalizedSongKey(b.title);
    if (keyA.isEmpty || keyB.isEmpty) return false;
    if (keyA == keyB) return true;

    // Catch re-uploads like "Kalyani" vs "Kalyani Shreya Ghoshal"
    final shorter = keyA.length <= keyB.length ? keyA : keyB;
    final longer = keyA.length <= keyB.length ? keyB : keyA;
    if (shorter.length >= 5 && (longer.startsWith('$shorter ') || longer.endsWith(' $shorter'))) {
      return true;
    }

    // Check first 3 significant words match when length is substantial
    final wordsA = keyA.split(' ').where((w) => w.length > 1).toList();
    final wordsB = keyB.split(' ').where((w) => w.length > 1).toList();
    if (wordsA.length >= 2 && wordsB.length >= 2) {
      final prefixLen = wordsA.length < wordsB.length ? wordsA.length : wordsB.length;
      final checkLen = prefixLen >= 3 ? 3 : 2;
      final samePrefix = List.generate(checkLen, (i) => wordsA[i] == wordsB[i]).every((e) => e);
      if (samePrefix && wordsA.take(checkLen).join(' ').length >= 8) {
        return true;
      }
    }
    return false;
  }

  int _parseDurationSeconds(String durationStr) {
    final parts = durationStr.split(':').map((p) => int.tryParse(p) ?? 0).toList();
    if (parts.length == 2) return parts[0] * 60 + parts[1];
    if (parts.length == 3) return parts[0] * 3600 + parts[1] * 60 + parts[2];
    return 180;
  }

  String _pickThumbnail(Map<String, dynamic>? thumbObj, String videoId) {
    final thumbs = thumbObj?['thumbnails'] as List? ?? [];
    if (thumbs.isNotEmpty) {
      final thumbUrl = thumbs.last['url'] as String?;
      if (thumbUrl != null && thumbUrl.isNotEmpty) {
        return thumbUrl.startsWith('//') ? 'https:$thumbUrl' : thumbUrl;
      }
    }
    return 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg';
  }

  Future<List<MusicTrack>> _fetchInnertubeNextRelated(String videoId, {int limit = 15}) async {
    final response = await http.post(
      Uri.parse('https://www.youtube.com/youtubei/v1/next?prettyPrint=false'),
      headers: {
        'Content-Type': 'application/json',
        'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/123.0.0.0 Safari/537.36',
        'X-YouTube-Client-Name': '1',
        'X-YouTube-Client-Version': '2.20240101.01.00',
      },
      body: jsonEncode({
        'context': {
          'client': {
            'clientName': 'WEB',
            'clientVersion': '2.20240101.01.00',
            'hl': 'en',
            'gl': 'US',
          },
        },
        'videoId': videoId,
        'playlistId': 'RD$videoId',
      }),
    ).timeout(const Duration(seconds: 6));

    if (response.statusCode != 200) return [];
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final twoCol = data['contents']?['twoColumnWatchNextResults'] as Map<String, dynamic>?;
    if (twoCol == null) return [];

    final tracks = <MusicTrack>[];
    final seenIds = <String>{videoId};

    void addRenderer(Map<String, dynamic>? r) {
      if (r == null) return;
      final vid = r['videoId'] as String?;
      if (vid == null || vid.length != 11 || !seenIds.add(vid)) return;

      final titleObj = r['title'] as Map<String, dynamic>?;
      final title = titleObj?['simpleText'] as String? ??
          (titleObj?['runs'] as List?)?.firstOrNull?['text'] as String? ??
          'Track';

      String artist = 'Artist';
      for (final key in ['longBylineText', 'shortBylineText', 'ownerText']) {
        final byline = r[key] as Map<String, dynamic>?;
        final text = byline?['simpleText'] as String? ??
            (byline?['runs'] as List?)?.firstOrNull?['text'] as String?;
        if (text != null && text.trim().isNotEmpty) {
          artist = text.trim();
          break;
        }
      }

      final lengthObj = r['lengthText'] as Map<String, dynamic>?;
      final durationStr = lengthObj?['simpleText'] as String? ??
          (lengthObj?['runs'] as List?)?.firstOrNull?['text'] as String? ??
          '3:30';
      final durationSecs = _parseDurationSeconds(durationStr);

      tracks.add(MusicTrack(
        id: vid,
        title: _decodeHtml(title),
        artist: _decodeHtml(artist),
        album: 'Related',
        duration: durationStr,
        durationSeconds: durationSecs,
        thumbnailUrl: _pickThumbnail(r['thumbnail'] as Map<String, dynamic>?, vid),
        youtubeUrl: 'https://www.youtube.com/watch?v=$vid',
        isEmbeddableCandidate: true,
        source: 'innertube_next',
      ));
    }

    // 1. YouTube Radio Mix (RD<videoId>) — best real related songs list
    final playlistContents = twoCol['playlist']?['playlist']?['contents'] as List? ?? [];
    for (final item in playlistContents) {
      if (item is Map<String, dynamic>) {
        addRenderer(item['playlistPanelVideoRenderer'] as Map<String, dynamic>?);
      }
      if (tracks.length >= limit * 2) break;
    }

    // 2. Watch Next sidebar recommendations (compactVideoRenderer)
    final secondaryResults = twoCol['secondaryResults']?['secondaryResults']?['results'] as List? ?? [];
    for (final item in secondaryResults) {
      if (item is Map<String, dynamic>) {
        addRenderer(item['compactVideoRenderer'] as Map<String, dynamic>?);
      }
      if (tracks.length >= limit * 2) break;
    }

    return tracks;
  }

  /// Fetch genuine related songs using YouTube Watch Next / Radio Mix,
  /// filtering out re-uploads and alternate versions of [seed].
  Future<List<MusicTrack>> getRelatedTracks(MusicTrack seed, {int limit = 15}) async {
    final isYtId = RegExp(r'^[a-zA-Z0-9_-]{11}$').hasMatch(seed.id);
    var candidates = <MusicTrack>[];

    // 1. If we have a YouTube videoId, fetch YouTube's real RD mix + Up Next
    if (isYtId) {
      try {
        candidates = await _fetchInnertubeNextRelated(seed.id, limit: limit);
      } catch (_) {}
    } else {
      // Resolve a YouTube videoId first for Saavn/iTunes tracks so we still get real YT radio
      try {
        final cleanTitle = _cleanSongQuery(seed.title);
        final resolved = await _searchInnertube('$cleanTitle ${seed.artist}', limit: 1);
        if (resolved.isNotEmpty) {
          candidates = await _fetchInnertubeNextRelated(resolved.first.id, limit: limit);
        }
      } catch (_) {}
    }

    // 2. Fallback to artist/mood search if YouTube Next returned nothing
    if (candidates.isEmpty) {
      final cleanArtist = _cleanSongQuery(seed.artist);
      final query = cleanArtist.isNotEmpty && cleanArtist.toLowerCase() != 'unknown artist'
          ? '$cleanArtist top songs'
          : '${_cleanSongQuery(seed.title)} similar songs';
      try {
        candidates = await search(query, limit: limit * 2);
      } catch (_) {}
    }

    // 3. Strictly filter out the seed song (including different uploads of the same song)
    //    and deduplicate repeated uploads among the related tracks.
    final filtered = <MusicTrack>[];
    final seenSongKeys = <String>{};
    final seedKey = _normalizedSongKey(seed.title);
    if (seedKey.isNotEmpty) seenSongKeys.add(seedKey);

    for (final t in candidates) {
      if (t.durationSeconds > 900 || t.durationSeconds < 45) continue;
      if (isSameSong(seed, t)) continue;
      final key = _normalizedSongKey(t.title);
      if (key.isNotEmpty && !seenSongKeys.add(key)) continue;
      filtered.add(t);
      if (filtered.length >= limit) break;
    }

    return filtered;
  }

  Future<List<MusicTrack>> _searchInvidious(String query, {int limit = 20}) async {
    for (final host in _invidiousHosts) {
      try {
        final res = await http.get(
          Uri.parse('$host/api/v1/search?q=${Uri.encodeComponent(query)}&type=video'),
        ).timeout(const Duration(seconds: 4));

        if (res.statusCode == 200) {
          final data = jsonDecode(res.body) as List? ?? [];
          final tracks = <MusicTrack>[];
          for (final item in data) {
            final videoId = item['videoId'] as String?;
            if (videoId == null || videoId.length != 11) continue;

            final secs = item['lengthSeconds'] as int? ?? 180;
            final mins = secs ~/ 60;
            final rem = secs % 60;
            final durationStr = '$mins:${rem < 10 ? '0' : ''}$rem';

            final thumbs = item['videoThumbnails'] as List? ?? [];
            final thumbUrl = thumbs.isNotEmpty ? thumbs[0]['url'] as String? : null;

            tracks.add(MusicTrack(
              id: videoId,
              title: item['title'] ?? 'Track',
              artist: item['author'] ?? 'Artist',
              album: 'Official Audio',
              duration: durationStr,
              durationSeconds: secs,
              thumbnailUrl: thumbUrl ?? 'https://i.ytimg.com/vi/$videoId/hqdefault.jpg',
              youtubeUrl: 'https://www.youtube.com/watch?v=$videoId',
              isEmbeddableCandidate: true,
              source: 'invidious',
            ));

            if (tracks.length >= limit) break;
          }
          if (tracks.isNotEmpty) return tracks;
        }
      } catch (_) {}
    }
    return [];
  }

  Future<List<MusicTrack>> _searchItunes(String query, {int limit = 20}) async {
    final res = await http.get(
      Uri.parse('https://itunes.apple.com/search?term=${Uri.encodeComponent(query)}&entity=song&limit=$limit'),
    ).timeout(const Duration(seconds: 4));

    if (res.statusCode != 200) return [];
    final data = jsonDecode(res.body);
    final results = data['results'] as List? ?? [];
    final tracks = <MusicTrack>[];

    for (final r in results) {
      final totalSecs = ((r['trackTimeMillis'] as int? ?? 180000) / 1000).round();
      final mins = totalSecs ~/ 60;
      final rem = totalSecs % 60;
      final art = (r['artworkUrl100'] as String? ?? '').replaceAll('100x100bb', '600x600bb');

      tracks.add(MusicTrack(
        id: r['trackId'].toString(),
        title: r['trackName'] ?? 'Song',
        artist: r['artistName'] ?? 'Artist',
        album: r['collectionName'] ?? 'Single',
        duration: '$mins:${rem < 10 ? '0' : ''}$rem',
        durationSeconds: totalSecs,
        thumbnailUrl: art.isNotEmpty ? art : 'https://i.ytimg.com/vi/${r['trackId']}/hqdefault.jpg',
        youtubeUrl: '',
        isEmbeddableCandidate: false,
        source: 'itunes',
      ));
    }
    return tracks;
  }

  static final RegExp _nonMusicPattern = RegExp(
    r'\b(podcast|interview|trailer|teaser|vlog|tutorial|news|reaction|review|unboxing|gameplay|pubg|bgmi|shorts|comedy|standup|speech|debate|lecture|documentary|movie full|full movie|episode|ep\s*\d+|making of|behind the scenes|press meet|promo)\b',
    caseSensitive: false,
  );

  List<MusicTrack> _filterSingleTracks(List<MusicTrack> tracks) {
    final filtered = tracks.where((t) {
      if (t.durationSeconds > 720 || (t.durationSeconds > 0 && t.durationSeconds < 45)) {
        return false;
      }
      final text = '${t.title} ${t.artist}';
      if (_nonMusicPattern.hasMatch(text)) return false;
      return true;
    }).toList();
    return filtered.isNotEmpty ? filtered : tracks.where((t) => t.durationSeconds <= 900).toList();
  }

  String _languagePrefix(String languageKey) {
    switch (languageKey) {
      case 'malayalam':
        return 'Malayalam';
      case 'hindi':
        return 'Hindi';
      case 'tamil':
        return 'Tamil';
      case 'english':
        return 'English';
      case 'punjabi':
        return 'Punjabi';
      default:
        return '';
    }
  }

  /// Get curated regional trending hits strictly matching the selected language
  Future<List<MusicTrack>> getRegionalFeed(String languageKey) async {
    final queries = {
      'all': 'Trending Official Music Songs',
      'malayalam': 'Latest Malayalam Hit Songs Official Audio',
      'hindi': 'Trending Hindi Hit Songs Official Audio',
      'tamil': 'Latest Tamil Hit Songs Official Audio',
      'english': 'Billboard Top Pop Songs Official Audio',
      'punjabi': 'Latest Punjabi Hit Songs Official Audio',
    };

    final query = queries[languageKey] ?? 'Trending Official Music Songs';
    final tracks = await search(query, limit: 25);
    if (tracks.isNotEmpty) return _filterSingleTracks(tracks);
    return _getItunesTopCharts();
  }

  /// Get mood-based recommendations
  Future<List<MusicTrack>> getMoodFeed(String moodKey) async {
    final queries = {
      'chill': 'Chill Lofi Acoustic Songs',
      'happy': 'Feel Good Pop Songs',
      'sad': 'Emotional Sad Songs',
      'party': 'Party Dance Hits',
      'workout': 'Workout Gym Music',
      'romantic': 'Romantic Love Songs',
      'focus': 'Focus Instrumental Music',
    };

    final query = queries[moodKey] ?? 'Chill Pop Hits';
    final tracks = await search(query, limit: 25);
    if (tracks.isNotEmpty) return _filterSingleTracks(tracks);
    return _getItunesTopCharts();
  }

  /// Get algorithm-based "Made For You" feed scoped to the selected language
  Future<List<MusicTrack>> getMadeForYouFeed({
    String languageKey = 'all',
    List<MusicTrack> likedTracks = const [],
    List<MusicTrack> recentTracks = const [],
  }) async {
    final lang = _languagePrefix(languageKey);
    String query;
    if (lang.isNotEmpty) {
      query = '$lang top trending songs';
    } else if (likedTracks.isNotEmpty) {
      query = '${likedTracks.first.artist} best songs';
    } else if (recentTracks.isNotEmpty) {
      query = '${recentTracks.first.artist} best songs';
    } else {
      query = 'Top Trending Music Hits';
    }
    final tracks = await search(query, limit: 22);
    if (tracks.isNotEmpty) return _filterSingleTracks(tracks);
    return _getItunesTopCharts();
  }

  /// Infinite-scroll algorithm feed tailored to language + user history
  Future<List<MusicTrack>> getMoreRecommendations({
    required String languageKey,
    required int page,
    List<MusicTrack> likedTracks = const [],
    List<MusicTrack> recentTracks = const [],
    List<String> recentSearches = const [],
  }) async {
    final lang = _languagePrefix(languageKey);
    final seedPool = <String>[
      if (likedTracks.isNotEmpty)
        '${likedTracks[page % likedTracks.length].artist} $lang songs',
      if (recentTracks.isNotEmpty)
        '${recentTracks[page % recentTracks.length].artist} $lang songs',
      if (recentSearches.isNotEmpty)
        '${recentSearches[page % recentSearches.length]} $lang songs',
      '$lang romantic melody songs',
      '$lang new release hit songs',
      '$lang evergreen classic songs',
      '$lang mass beat viral songs',
      '$lang acoustic chill songs',
    ];
    final query = seedPool[page % seedPool.length].trim();
    final tracks = await search(query, limit: 18);
    return _filterSingleTracks(tracks);
  }

  /// Search podcasts / interviews / talks (video-first Podcast Mode)
  Future<List<MusicTrack>> searchPodcasts(
    String query, {
    String languageKey = 'all',
    int limit = 16,
  }) async {
    final lang = _languagePrefix(languageKey);
    final q = query.trim().isEmpty
        ? (lang.isNotEmpty ? '$lang podcast interview' : 'top video podcast interview')
        : (lang.isNotEmpty && !query.toLowerCase().contains(lang.toLowerCase())
            ? '$lang ${query.trim()} podcast'
            : query.trim());
    final raw = await search(q, limit: limit);
    return raw
        .where((t) => t.id.length == 11)
        .map((t) => MusicTrack(
              id: t.id,
              title: t.title,
              artist: t.artist,
              album: 'Podcast',
              duration: t.duration,
              durationSeconds: t.durationSeconds,
              thumbnailUrl: t.thumbnailUrl,
              youtubeUrl: t.youtubeUrl,
              isEmbeddableCandidate: t.isEmbeddableCandidate,
              source: 'podcast',
            ))
        .toList();
  }

  Future<List<MusicTrack>> _getItunesTopCharts() async {
    try {
      final res = await http.get(
        Uri.parse('https://itunes.apple.com/in/rss/topsongs/limit=25/json'),
      ).timeout(const Duration(seconds: 5));
      if (res.statusCode != 200) return [];
      final data = jsonDecode(res.body);
      final entries = data['feed']?['entry'] as List? ?? [];
      final tracks = <MusicTrack>[];
      for (final e in entries) {
        final id = e['id']?['attributes']?['im:id']?.toString() ?? '';
        final title = e['im:name']?['label']?.toString() ?? 'Song';
        final artist = e['im:artist']?['label']?.toString() ?? 'Artist';
        final images = e['im:image'] as List? ?? [];
        final art = images.isNotEmpty
            ? (images.last['label']?.toString() ?? '').replaceAll('170x170bb', '600x600bb')
            : '';
        if (id.isEmpty) continue;
        tracks.add(MusicTrack(
          id: id,
          title: title,
          artist: artist,
          album: 'Top Charts',
          duration: '3:30',
          durationSeconds: 210,
          thumbnailUrl: art,
          youtubeUrl: '',
          isEmbeddableCandidate: false,
          source: 'itunes_rss',
        ));
      }
      return tracks;
    } catch (_) {
      return [];
    }
  }

  /// Get personalized recommendations based on liked tracks, recent searches, played artists & language
  Future<List<MusicTrack>> getSearchBasedRecommendations(
    List<String> recentSearches,
    List<MusicTrack> recentTracks, {
    List<MusicTrack> likedTracks = const [],
    String languageKey = 'all',
  }) async {
    final lang = _languagePrefix(languageKey);
    String? seedQuery;
    if (likedTracks.isNotEmpty) {
      seedQuery = '${likedTracks.first.artist} $lang songs'.trim();
    } else if (recentTracks.isNotEmpty) {
      seedQuery = '${recentTracks.first.artist} $lang songs'.trim();
    } else if (recentSearches.isNotEmpty) {
      seedQuery = '${recentSearches.first} $lang songs'.trim();
    } else if (lang.isNotEmpty) {
      seedQuery = '$lang popular hit songs';
    }
    if (seedQuery == null || seedQuery.trim().isEmpty) return [];
    final tracks = await search(seedQuery, limit: 15);
    return _filterSingleTracks(tracks);
  }

  /// Get live YouTube search autocomplete suggestions
  Future<List<String>> getSearchSuggestions(String query) async {
    final sanitized = query.trim();
    if (sanitized.isEmpty) return [];

    try {
      final res = await http.get(
        Uri.parse(
          'https://suggestqueries.google.com/complete/search?client=firefox&ds=yt&q=${Uri.encodeComponent(sanitized)}',
        ),
      ).timeout(const Duration(seconds: 3));

      if (res.statusCode == 200) {
        final decoded = jsonDecode(res.body);
        if (decoded is List && decoded.length > 1 && decoded[1] is List) {
          return (decoded[1] as List)
              .map((e) => e.toString())
              .where((s) => s.trim().isNotEmpty)
              .take(8)
              .toList();
        }
      }
    } catch (_) {}
    return [];
  }

  /// Get recommended tracks to display on the Search screen before searching
  Future<List<MusicTrack>> getSearchRecommendations() async {
    final tracks = await getMadeForYouFeed();
    if (tracks.isNotEmpty) return tracks;
    return getRegionalFeed('all');
  }

  /// Prefetch stream URLs in the background for instant playback
  void prefetchStream(MusicTrack track) {
    getAudioStreamCandidates(
      track.id,
      fallbackQuery: '${track.title} ${track.artist}',
    ).catchError((_) => <Uri>[]);
  }

  /// Pre-warm top tracks in the background (e.g. Home feed) for instant play on tap
  void prefetchTracks(List<MusicTrack> tracks, {int limit = 4}) {
    for (final track in tracks.take(limit)) {
      prefetchStream(track);
    }
  }

  /// Invalidate cached stream URLs if ExoPlayer fails to load them (e.g. 403/expired)
  void invalidateStreamCache(String videoId) {
    _streamCache.removeWhere((key, _) => key.startsWith('$videoId|'));
  }

  /// Resolve a track to an 11-character YouTube video ID (for embedded Video Mode).
  Future<String?> resolveYoutubeVideoId(String videoId, {String? fallbackQuery}) async {
    if (videoId.length == 11 && RegExp(r'^[a-zA-Z0-9_-]{11}$').hasMatch(videoId)) {
      return videoId;
    }
    final query = (fallbackQuery != null && fallbackQuery.trim().isNotEmpty)
        ? fallbackQuery.trim()
        : videoId;
    try {
      final results = await search(query, limit: 3);
      for (final t in results) {
        if (t.id.length == 11 && RegExp(r'^[a-zA-Z0-9_-]{11}$').hasMatch(t.id)) {
          return t.id;
        }
      }
    } catch (_) {}
    return null;
  }

  void clearStreamCache() {
    _streamCache.clear();
  }

  /// Extract a video stream URL for on-demand Video Mode.
  /// Since VideoPlayerController runs muted while AudioPlayerHandler plays the audio,
  /// prefer H.264 MP4 videoOnly streams (always available & zero duplicate audio data),
  /// falling back to progressive muxed MP4.
  Future<Uri?> getVideoStreamUrl(String videoId, {String? fallbackQuery}) async {
    Future<Uri?> tryExtract(String targetId) async {
      final quality = AppSettingsService().streamingQualityNotifier.value;
      for (final client in [
        yt.YoutubeApiClient.androidVr,
        yt.YoutubeApiClient.ios,
        yt.YoutubeApiClient.android,
      ]) {
        try {
          final manifest = await _ytExplode.videos.streamsClient
              .getManifest(targetId, ytClients: [client], requireWatchPage: false)
              .timeout(const Duration(seconds: 7));

          // 1. Prefer MP4 videoOnly (360p/480p for data saving, up to 720p for High)
          final mp4Videos = manifest.videoOnly
              .where((s) => s.container.name.toLowerCase() == 'mp4')
              .toList();
          if (mp4Videos.isNotEmpty) {
            mp4Videos.sort((a, b) => a.bitrate.bitsPerSecond.compareTo(b.bitrate.bitsPerSecond));
            if (quality == StreamingQuality.high) {
              // Pick 480p-720p range if available, otherwise highest
              final hd = mp4Videos.where((s) => s.videoResolution.height <= 720).toList();
              return (hd.isNotEmpty ? hd.last : mp4Videos.last).url;
            }
            // Normal / Data Saver: pick compact 360p-480p MP4
            final sd = mp4Videos.where((s) => s.videoResolution.height >= 360).toList();
            return (sd.isNotEmpty ? sd.first : mp4Videos.first).url;
          }

          // 2. Fallback: progressive muxed MP4
          if (manifest.muxed.isNotEmpty) {
            final sorted = manifest.muxed.toList()
              ..sort((a, b) => quality == StreamingQuality.high
                  ? b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond)
                  : a.bitrate.bitsPerSecond.compareTo(b.bitrate.bitsPerSecond));
            return sorted.first.url;
          }
        } catch (_) {}
      }

      // 3. Fallback: HLS live manifest URL (often unblocked even when DASH/muxed return 403)
      try {
        final hls = await _ytExplode.videos.streamsClient
            .getHttpLiveStreamUrl(yt.VideoId(targetId))
            .timeout(const Duration(seconds: 5));
        if (hls.isNotEmpty) return Uri.parse(hls);
      } catch (_) {}

      // 4. Fallback: Piped / Invidious public API videoStreams
      final remoteTasks = <Future<Uri>>[
        ..._pipedHosts.map((host) async {
          final res = await http
              .get(Uri.parse('$host/streams/$targetId'))
              .timeout(const Duration(seconds: 4));
          if (res.statusCode != 200) throw Exception('Piped $host failed');
          final data = jsonDecode(res.body);
          final videos = (data['videoStreams'] as List? ?? [])
              .where((v) =>
                  (v['mimeType']?.toString() ?? '').contains('mp4') &&
                  (v['url']?.toString() ?? '').isNotEmpty)
              .toList();
          if (videos.isEmpty) throw Exception('No Piped video streams');
          // Prefer compact 360p-480p for data saving
          final preferred = videos.where((v) => (v['quality']?.toString() ?? '').contains('360')).toList();
          final chosen = preferred.isNotEmpty ? preferred.first : videos.first;
          return Uri.parse(chosen['url'].toString());
        }),
        ..._invidiousHosts.map((host) async {
          final res = await http
              .get(Uri.parse('$host/api/v1/videos/$targetId'))
              .timeout(const Duration(seconds: 4));
          if (res.statusCode != 200) throw Exception('Invidious $host failed');
          final data = jsonDecode(res.body);
          final formats = (data['formatStreams'] as List? ?? [])
              .where((f) =>
                  (f['type']?.toString() ?? '').contains('mp4') &&
                  (f['url']?.toString() ?? '').isNotEmpty)
              .toList();
          if (formats.isEmpty) throw Exception('No Invidious video streams');
          return Uri.parse(formats.first['url'].toString());
        }),
      ];
      try {
        return await _raceForFirst(remoteTasks);
      } catch (_) {}

      return null;
    }

    // Try direct YouTube ID first if valid (11 chars)
    if (videoId.length == 11) {
      final direct = await tryExtract(videoId);
      if (direct != null) return direct;
    }

    // Otherwise resolve by title/artist search and try up to 2 matches
    final query = (fallbackQuery != null && fallbackQuery.trim().isNotEmpty)
        ? fallbackQuery.trim()
        : videoId;
    final searchResult = await search(query, limit: 4);
    for (final track in searchResult.where((t) => t.id.length == 11 && t.id != videoId).take(2)) {
      final resolved = await tryExtract(track.id);
      if (resolved != null) return resolved;
    }
    return null;
  }

  Uri _resolveHostUri(String host, String rawUrl) {
    final full = rawUrl.startsWith('http') ? rawUrl : '$host$rawUrl';
    return Uri.parse(full);
  }

  Future<bool> _probeStreamUrl(Uri uri) async {
    final client = http.Client();
    try {
      final req = http.Request('GET', uri);
      req.headers['Range'] = 'bytes=0-1024';
      req.headers['User-Agent'] =
          'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Mobile Safari/537.36';
      final res = await client.send(req).timeout(const Duration(seconds: 4));
      await res.stream.drain<void>().catchError((_) {});
      return res.statusCode == 200 || res.statusCode == 206;
    } catch (_) {
      return false;
    } finally {
      client.close();
    }
  }

  Future<List<Uri>> _extractInvidiousAudioFromHost(
    String host,
    String targetId,
  ) async {
    final quality = AppSettingsService().streamingQualityNotifier.value;
    final out = <Uri>[];
    try {
      final res = await http
          .get(Uri.parse('$host/api/v1/videos/$targetId?local=true'))
          .timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final adaptive = data['adaptiveFormats'] as List? ?? [];
        final audioList = adaptive
            .where((f) => (f['type'] as String? ?? '').startsWith('audio/'))
            .toList();
        audioList.sort((a, b) {
          final aMp4 = (a['type'] as String? ?? '').contains('audio/mp4') ? 1 : 0;
          final bMp4 = (b['type'] as String? ?? '').contains('audio/mp4') ? 1 : 0;
          if (aMp4 != bMp4) return bMp4.compareTo(aMp4);
          final ab = int.tryParse(a['bitrate']?.toString() ?? '') ?? 0;
          final bb = int.tryParse(b['bitrate']?.toString() ?? '') ?? 0;
          return quality == StreamingQuality.low ? ab.compareTo(bb) : bb.compareTo(ab);
        });
        for (final f in audioList.take(3)) {
          final raw = f['url']?.toString() ?? '';
          if (raw.isNotEmpty) {
            final uri = _resolveHostUri(host, raw);
            if (!out.contains(uri)) out.add(uri);
          }
        }
      }
    } catch (_) {}

    // Always append/probe direct Invidious local=true audio itags (works even when adaptiveFormats is empty)
    final probeItags = quality == StreamingQuality.low ? [139, 140] : [140, 139];
    final probed = await Future.wait(
      probeItags.map((itag) async {
        final uri = Uri.parse('$host/latest_version?id=$targetId&itag=$itag&local=true');
        return await _probeStreamUrl(uri) ? uri : null;
      }),
    );
    for (final uri in probed) {
      if (uri != null && !out.contains(uri)) out.add(uri);
    }

    // Filter adaptive candidates down to confirmed reachable URLs when needed
    if (out.isEmpty) return const [];
    final verified = <Uri>[];
    for (final u in out) {
      if (u.path.endsWith('/latest_version') || await _probeStreamUrl(u)) {
        verified.add(u);
      }
    }
    return verified;
  }

  Future<List<({Uri videoUrl, Uri? audioUrl})>?> _extractInvidiousVideoFromHost(
    String host,
    String targetId,
  ) async {
    final quality = AppSettingsService().streamingQualityNotifier.value;
    final muxedOut = <({Uri videoUrl, Uri? audioUrl})>[];
    final vList = <Uri>[];
    final aList = <Uri>[];

    try {
      final res = await http
          .get(Uri.parse('$host/api/v1/videos/$targetId?local=true'))
          .timeout(const Duration(seconds: 6));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        final formats = (data['formatStreams'] as List? ?? [])
            .where((f) =>
                (f['type']?.toString() ?? '').contains('mp4') &&
                (f['url']?.toString() ?? '').isNotEmpty)
            .toList();
        for (final f in formats) {
          muxedOut.add((
            videoUrl: _resolveHostUri(host, f['url'].toString()),
            audioUrl: null,
          ));
        }

        final adaptive = data['adaptiveFormats'] as List? ?? [];
        final videos = adaptive.where((f) {
          final t = f['type']?.toString() ?? '';
          final u = f['url']?.toString() ?? '';
          return t.contains('video/mp4') && u.isNotEmpty;
        }).toList();

        videos.sort((a, b) {
          final aAvc = (a['type']?.toString() ?? '').contains('avc1') ? 1 : 0;
          final bAvc = (b['type']?.toString() ?? '').contains('avc1') ? 1 : 0;
          if (aAvc != bAvc) return bAvc.compareTo(aAvc);
          int resNum(dynamic q) =>
              int.tryParse(RegExp(r'(\d+)').firstMatch(q?.toString() ?? '')?.group(1) ?? '') ?? 0;
          final ar = resNum(a['qualityLabel'] ?? a['resolution']);
          final br = resNum(b['qualityLabel'] ?? b['resolution']);
          if (quality == StreamingQuality.high) {
            final aOk = ar <= 720 ? 1 : 0;
            final bOk = br <= 720 ? 1 : 0;
            if (aOk != bOk) return bOk.compareTo(aOk);
            return br.compareTo(ar);
          }
          // Prefer crisp 360p-480p for fast smooth playback
          final aTarget = (ar >= 360 && ar <= 480) ? 1 : 0;
          final bTarget = (br >= 360 && br <= 480) ? 1 : 0;
          if (aTarget != bTarget) return bTarget.compareTo(aTarget);
          return br.compareTo(ar);
        });

        for (final v in videos.take(3)) {
          vList.add(_resolveHostUri(host, v['url'].toString()));
        }

        final audios = adaptive.where((f) {
          final t = f['type']?.toString() ?? '';
          final u = f['url']?.toString() ?? '';
          return t.contains('audio/mp4') && u.isNotEmpty;
        }).toList();
        audios.sort((a, b) {
          final ab = int.tryParse(a['bitrate']?.toString() ?? '') ?? 0;
          final bb = int.tryParse(b['bitrate']?.toString() ?? '') ?? 0;
          return bb.compareTo(ab);
        });
        for (final a in audios.take(2)) {
          aList.add(_resolveHostUri(host, a['url'].toString()));
        }
      }
    } catch (_) {}

    // If adaptiveFormats had gaps or was empty, probe direct local=true itags in parallel
    final vItags = quality == StreamingQuality.high ? [136, 135, 134, 133] : [135, 134, 133];
    const aItags = [140, 139];

    Uri? verifiedVideo;
    for (final v in vList) {
      if (await _probeStreamUrl(v)) {
        verifiedVideo = v;
        break;
      }
    }
    if (verifiedVideo == null) {
      final vProbed = await Future.wait(
        vItags.map((itag) async {
          final uri = Uri.parse('$host/latest_version?id=$targetId&itag=$itag&local=true');
          return await _probeStreamUrl(uri) ? uri : null;
        }),
      );
      for (final uri in vProbed) {
        if (uri != null) {
          verifiedVideo = uri;
          break;
        }
      }
    }

    Uri? verifiedAudio;
    for (final a in aList) {
      if (await _probeStreamUrl(a)) {
        verifiedAudio = a;
        break;
      }
    }
    if (verifiedAudio == null && verifiedVideo != null) {
      final aProbed = await Future.wait(
        aItags.map((itag) async {
          final uri = Uri.parse('$host/latest_version?id=$targetId&itag=$itag&local=true');
          return await _probeStreamUrl(uri) ? uri : null;
        }),
      );
      for (final uri in aProbed) {
        if (uri != null) {
          verifiedAudio = uri;
          break;
        }
      }
    }

    final results = <({Uri videoUrl, Uri? audioUrl})>[];
    if (verifiedVideo != null && verifiedAudio != null) {
      results.add((videoUrl: verifiedVideo, audioUrl: verifiedAudio));
    }
    for (final m in muxedOut) {
      if (await _probeStreamUrl(m.videoUrl)) {
        results.add(m);
        break;
      }
    }
    return results.isNotEmpty ? results : null;
  }

  /// Pre-warms integrated video candidate URLs quietly in the background so switching
  /// to Video mode in NowPlayingTheater starts playing almost immediately.
  void prefetchIntegratedVideo(String videoId, {String? fallbackQuery}) {
    if (videoId.isEmpty) return;
    getIntegratedVideoCandidates(videoId, fallbackQuery: fallbackQuery)
        .catchError((_) => const <({Uri videoUrl, Uri? audioUrl})>[]);
  }

  /// Extracts ranked native playable video + audio URL candidates for Seeder's
  /// integrated Media3 ExoPlayer (cached for 20m & races all sources in parallel).
  Future<List<({Uri videoUrl, Uri? audioUrl})>> getIntegratedVideoCandidates(
    String videoId, {
    String? fallbackQuery,
  }) async {
    final cacheKey = '$videoId|${fallbackQuery ?? ''}';
    final cached = _videoCandidateCache[cacheKey];
    if (cached != null && DateTime.now().difference(cached.cachedAt).inMinutes < 20) {
      return cached.list;
    }
    final existing = _inFlightVideo[cacheKey];
    if (existing != null) return existing;

    final task = _resolveIntegratedVideoCandidates(videoId, fallbackQuery: fallbackQuery).then((res) {
      if (res.isNotEmpty) {
        _videoCandidateCache[cacheKey] = (list: res, cachedAt: DateTime.now());
      }
      _inFlightVideo.remove(cacheKey);
      return res;
    }).catchError((_) {
      _inFlightVideo.remove(cacheKey);
      return const <({Uri videoUrl, Uri? audioUrl})>[];
    });
    _inFlightVideo[cacheKey] = task;
    return task;
  }

  Future<List<({Uri videoUrl, Uri? audioUrl})>> _resolveIntegratedVideoCandidates(
    String videoId, {
    String? fallbackQuery,
  }) async {
    Future<List<({Uri videoUrl, Uri? audioUrl})>> tryExtractAll(String targetId) async {
      final quality = AppSettingsService().streamingQualityNotifier.value;

      Future<List<({Uri videoUrl, Uri? audioUrl})>?> extractFromClient(
        yt.YoutubeApiClient client,
      ) async {
        try {
          final manifest = await _ytExplode.videos.streamsClient
              .getManifest(targetId, ytClients: [client], requireWatchPage: false)
              .timeout(const Duration(seconds: 4));
          final out = <({Uri videoUrl, Uri? audioUrl})>[];

          // 1. Progressive muxed MP4 FIRST (single HTTP connection, audio+video together)
          if (manifest.muxed.isNotEmpty) {
            final sortedMuxed = manifest.muxed.toList()
              ..sort((a, b) => quality == StreamingQuality.high
                  ? b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond)
                  : a.bitrate.bitsPerSecond.compareTo(b.bitrate.bitsPerSecond));
            for (final m in sortedMuxed) {
              out.add((videoUrl: m.url, audioUrl: null));
            }
          }

          // 2. Adaptive MP4 video (<=720p) paired with M4A/MP4 audio fallback
          final mp4Videos = manifest.videoOnly
              .where((s) => s.container.name.toLowerCase() == 'mp4')
              .toList();
          final mp4Audios = manifest.audioOnly
              .where((s) =>
                  s.container.name.toLowerCase() == 'mp4' ||
                  s.codec.mimeType.contains('mp4'))
              .toList();
          final audios = mp4Audios.isNotEmpty ? mp4Audios : manifest.audioOnly.toList();

          if (mp4Videos.isNotEmpty && audios.isNotEmpty) {
            mp4Videos.sort((a, b) => a.bitrate.bitsPerSecond.compareTo(b.bitrate.bitsPerSecond));
            audios.sort((a, b) => a.bitrate.bitsPerSecond.compareTo(b.bitrate.bitsPerSecond));
            final chosenAudio = audios.last;
            if (quality == StreamingQuality.high) {
              final hd = mp4Videos.where((s) => s.videoResolution.height <= 720).toList();
              final chosenVideo = hd.isNotEmpty ? hd.last : mp4Videos.last;
              out.add((videoUrl: chosenVideo.url, audioUrl: chosenAudio.url));
            } else {
              final sd = mp4Videos.where((s) => s.videoResolution.height >= 360).toList();
              final chosenVideo = sd.isNotEmpty ? sd.first : mp4Videos.first;
              out.add((videoUrl: chosenVideo.url, audioUrl: chosenAudio.url));
            }
          }

          return out.isNotEmpty ? out : null;
        } catch (_) {
          return null;
        }
      }

      final raceTasks = <Future<List<({Uri videoUrl, Uri? audioUrl})>?>>[
        extractFromClient(yt.YoutubeApiClient.androidSdkless),
        extractFromClient(yt.YoutubeApiClient.androidVr),
        extractFromClient(yt.YoutubeApiClient.ios),
        extractFromClient(yt.YoutubeApiClient.android),
        extractFromClient(yt.YoutubeApiClient.tv),
        () async {
          try {
            final hls = await _ytExplode.videos.streamsClient
                .getHttpLiveStreamUrl(yt.VideoId(targetId))
                .timeout(const Duration(seconds: 7));
            if (hls.isNotEmpty) {
              return [(videoUrl: Uri.parse(hls), audioUrl: null)];
            }
          } catch (_) {}
          return null;
        }(),
      ];

      for (final host in _invidiousHosts) {
        raceTasks.add(_extractInvidiousVideoFromHost(host, targetId));
      }

      for (final host in _pipedHosts) {
        raceTasks.add(() async {
          try {
            final res = await http
                .get(Uri.parse('$host/streams/$targetId'))
                .timeout(const Duration(seconds: 6));
            if (res.statusCode != 200) return null;
            final data = jsonDecode(res.body);
            final out = <({Uri videoUrl, Uri? audioUrl})>[];
            final hls = data['hls']?.toString() ?? '';
            if (hls.isNotEmpty) {
              out.add((videoUrl: Uri.parse(hls), audioUrl: null));
            }
            final vStreams = (data['videoStreams'] as List? ?? [])
                .where((v) =>
                    (v['mimeType']?.toString() ?? '').contains('mp4') &&
                    v['videoOnly'] == false &&
                    (v['url']?.toString() ?? '').isNotEmpty)
                .toList();
            for (final v in vStreams) {
              out.add((videoUrl: Uri.parse(v['url'].toString()), audioUrl: null));
            }
            return out.isNotEmpty ? out : null;
          } catch (_) {
            return null;
          }
        }());
      }

      final winner = await _raceForFirst(raceTasks);
      return winner ?? const [];
    }

    if (videoId.length == 11) {
      final direct = await tryExtractAll(videoId);
      if (direct.isNotEmpty) return direct;
    }
    final query = (fallbackQuery != null && fallbackQuery.trim().isNotEmpty)
        ? fallbackQuery.trim()
        : videoId;
    final searchResult = await search(query, limit: 3);
    for (final t in searchResult.where((x) => x.id.length == 11 && x.id != videoId).take(2)) {
      final resolved = await tryExtractAll(t.id);
      if (resolved.isNotEmpty) return resolved;
    }
    return const [];
  }

  /// Convenience wrapper returning first working integrated video source.
  Future<({Uri videoUrl, Uri? audioUrl})?> getIntegratedVideoSources(
    String videoId, {
    String? fallbackQuery,
  }) async {
    final list = await getIntegratedVideoCandidates(videoId, fallbackQuery: fallbackQuery);
    return list.isNotEmpty ? list.first : null;
  }

  /// Extract candidate playable audio stream URLs for ExoPlayer (with 20m cache).
  /// Set [allowCatalogFallback] to false for podcasts/long-form videos so they
  /// never substitute an unrelated JioSaavn song if YouTube streams fail.
  Future<List<Uri>> getAudioStreamCandidates(
    String videoId, {
    String? fallbackQuery,
    bool allowCatalogFallback = true,
  }) async {
    final cacheKey = '$videoId|${fallbackQuery ?? ''}|${allowCatalogFallback ? 1 : 0}';
    final cached = _streamCache[cacheKey];
    if (cached != null && DateTime.now().difference(cached.cachedAt).inMinutes < 20) {
      return cached.urls;
    }

    final existing = _inFlightStreams[cacheKey];
    if (existing != null) return existing;

    final future = _fetchAudioStreamCandidates(
      videoId,
      fallbackQuery: fallbackQuery,
      allowCatalogFallback: allowCatalogFallback,
    ).then((urls) {
      if (urls.isNotEmpty) {
        _streamCache[cacheKey] = (urls: urls, cachedAt: DateTime.now());
      }
      _inFlightStreams.remove(cacheKey);
      return urls;
    }).catchError((_) {
      _inFlightStreams.remove(cacheKey);
      return <Uri>[];
    });

    _inFlightStreams[cacheKey] = future;
    return future;
  }

  Future<List<Uri>> _fetchAudioStreamCandidates(
    String videoId, {
    String? fallbackQuery,
    bool allowCatalogFallback = true,
  }) async {
    final candidates = <Uri>[];
    String targetId = videoId;
    if (videoId.length != 11) {
      final query = (fallbackQuery != null && fallbackQuery.trim().isNotEmpty)
          ? fallbackQuery.trim()
          : videoId;
      final searchResult = await search(query, limit: 3);
      final ytMatch = searchResult.where((t) => t.id.length == 11).toList();
      if (ytMatch.isNotEmpty) {
        targetId = ytMatch.first.id;
      } else {
        return getFallbackStreamCandidates(
          videoId,
          fallbackQuery: fallbackQuery,
          allowCatalogFallback: allowCatalogFallback,
        );
      }
    }

    // 1. Primary: Race Android clients with Future.any (returns on FIRST success!)
    Future<List<Uri>> extractWithClients(List<yt.YoutubeApiClient> clients) async {
      final manifest = await _ytExplode.videos.streamsClient
          .getManifest(
            targetId,
            ytClients: clients,
            requireWatchPage: false,
          )
          .timeout(const Duration(seconds: 5));
      final urls = <Uri>[];
      final quality = AppSettingsService().streamingQualityNotifier.value;
      if (manifest.muxed.isNotEmpty) {
        final muxedList = manifest.muxed.toList()
          ..sort((a, b) => quality == StreamingQuality.high
              ? b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond)
              : a.bitrate.bitsPerSecond.compareTo(b.bitrate.bitsPerSecond));
        for (final s in muxedList) {
          if (!urls.contains(s.url)) urls.add(s.url);
        }
      }
      final audioOnly = manifest.audioOnly.toList();
      if (audioOnly.isNotEmpty) {
        final maxBitrate = quality == StreamingQuality.low
            ? 70000
            : quality == StreamingQuality.normal
                ? 160000
                : 9999999;
        final preferredMp4 = audioOnly
            .where((s) =>
                s.container.name.toLowerCase() == 'mp4' &&
                s.bitrate.bitsPerSecond <= maxBitrate)
            .toList()
          ..sort((a, b) => quality == StreamingQuality.low
              ? a.bitrate.bitsPerSecond.compareTo(b.bitrate.bitsPerSecond)
              : b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond));
        final otherMp4 = audioOnly
            .where((s) => s.container.name.toLowerCase() == 'mp4')
            .toList()
          ..sort((a, b) => b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond));
        final otherAudio = audioOnly
            .where((s) => s.container.name.toLowerCase() != 'mp4')
            .toList()
          ..sort((a, b) => b.bitrate.bitsPerSecond.compareTo(a.bitrate.bitsPerSecond));

        for (final s in [...preferredMp4, ...otherMp4, ...otherAudio]) {
          if (!urls.contains(s.url)) urls.add(s.url);
        }
      }
      if (urls.isEmpty) throw Exception('Empty manifest');
      return urls;
    }

    final raceTasks = <Future<List<Uri>?>>[];

    if (targetId.length == 11) {
      raceTasks.add(
        extractWithClients([yt.YoutubeApiClient.androidSdkless]).then<List<Uri>?>((u) => u.isNotEmpty ? u : null),
      );
      raceTasks.add(
        extractWithClients([yt.YoutubeApiClient.androidVr]).then<List<Uri>?>((u) => u.isNotEmpty ? u : null),
      );
      raceTasks.add(
        extractWithClients([yt.YoutubeApiClient.ios]).then<List<Uri>?>((u) => u.isNotEmpty ? u : null),
      );
      raceTasks.add(
        extractWithClients([yt.YoutubeApiClient.android]).then<List<Uri>?>((u) => u.isNotEmpty ? u : null),
      );

      for (final host in _invidiousHosts) {
        raceTasks.add(
          _extractInvidiousAudioFromHost(host, targetId).then<List<Uri>?>((u) => u.isNotEmpty ? u : null),
        );
      }
    }

    if (allowCatalogFallback && fallbackQuery != null && fallbackQuery.trim().isNotEmpty) {
      raceTasks.add(
        _fetchJioSaavnCandidates(fallbackQuery).then<List<Uri>?>((u) => u.isNotEmpty ? u : null),
      );
    }

    final fastest = await _raceForFirst(raceTasks);
    if (fastest != null && fastest.isNotEmpty) {
      candidates.addAll(fastest);
    }

    if (candidates.isEmpty) {
      candidates.addAll(
        await getFallbackStreamCandidates(
          targetId,
          fallbackQuery: fallbackQuery,
          allowCatalogFallback: allowCatalogFallback,
        ),
      );
    }

    return candidates;
  }

  /// Fallback stream extractor (Invidious local + Piped + optional JioSaavn)
  Future<List<Uri>> getFallbackStreamCandidates(
    String videoId, {
    String? fallbackQuery,
    bool allowCatalogFallback = true,
  }) async {
    final candidates = <Uri>[];
    String targetId = videoId;

    if (targetId.length != 11 && fallbackQuery != null && fallbackQuery.trim().isNotEmpty) {
      try {
        final res = await search(fallbackQuery.trim(), limit: 3);
        final ytMatch = res.where((t) => t.id.length == 11).toList();
        if (ytMatch.isNotEmpty) {
          targetId = ytMatch.first.id;
        }
      } catch (_) {}
    }

    final fallbackTasks = <Future<List<Uri>?>>[];

    if (allowCatalogFallback && fallbackQuery != null && fallbackQuery.trim().isNotEmpty) {
      fallbackTasks.add(
        _fetchJioSaavnCandidates(fallbackQuery).then<List<Uri>?>((u) => u.isNotEmpty ? u : null),
      );
    }

    if (targetId.length == 11) {
      for (final host in _invidiousHosts) {
        fallbackTasks.add(
          _extractInvidiousAudioFromHost(host, targetId).then<List<Uri>?>((u) => u.isNotEmpty ? u : null),
        );
      }

      for (final host in _pipedHosts) {
        fallbackTasks.add(() async {
          final res = await http
              .get(Uri.parse('$host/streams/$targetId'))
              .timeout(const Duration(seconds: 5));
          if (res.statusCode != 200) return null;
          final data = jsonDecode(res.body);
          final streams = data['audioStreams'] as List? ?? [];
          if (streams.isEmpty) return null;
          final urls = streams
              .map((s) => s['url']?.toString() ?? '')
              .where((u) => u.isNotEmpty)
              .map(Uri.parse)
              .toList();
          return urls.isNotEmpty ? urls : null;
        }());
      }
    }

    final firstWorking = await _raceForFirst(fallbackTasks);
    if (firstWorking != null && firstWorking.isNotEmpty) {
      for (final uri in firstWorking) {
        if (!candidates.contains(uri)) candidates.add(uri);
      }
    }

    if (allowCatalogFallback && candidates.isEmpty && fallbackQuery != null && fallbackQuery.trim().isNotEmpty) {
      try {
        final saavnUrls = await _fetchJioSaavnCandidates(fallbackQuery);
        for (final uri in saavnUrls) {
          if (!candidates.contains(uri)) candidates.add(uri);
        }
      } catch (_) {}
    }

    return candidates;
  }

  /// Extract direct playable audio stream URL for ExoPlayer
  Future<Uri?> getAudioStreamUri(String videoId, {String? fallbackQuery}) async {
    final list = await getAudioStreamCandidates(videoId, fallbackQuery: fallbackQuery);
    return list.isNotEmpty ? list.first : null;
  }

  /// Import a public Spotify playlist, album, or track URL directly
  Future<Playlist?> importSpotifyPlaylist(String rawUrl) async {
    final sanitized = rawUrl.trim().replaceAll(RegExp(r'^[\x27"`]+|[\x27"`]+$'), '').trim();
    if (sanitized.isEmpty) return null;

    String type = 'playlist';
    String id = '';

    final fullMatch = RegExp(
      r'(?:spotify\.com\/(?:intl-[a-z]+\/)?(playlist|album|track)\/|spotify:(playlist|album|track):)([a-zA-Z0-9]+)',
      caseSensitive: false,
    ).firstMatch(sanitized);

    if (fullMatch != null) {
      type = (fullMatch.group(1) ?? fullMatch.group(2) ?? 'playlist').toLowerCase();
      id = fullMatch.group(3) ?? '';
    } else {
      final idMatch = RegExp(r'^([a-zA-Z0-9]{15,35})(?:\?.*)?$').firstMatch(sanitized);
      if (idMatch != null) {
        id = idMatch.group(1) ?? '';
      }
    }

    if (id.isEmpty) return null;

    try {
      final res = await http.get(
        Uri.parse('https://open.spotify.com/embed/$type/$id'),
        headers: const {
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/123.0.0.0 Safari/537.36',
          'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
          'Accept-Language': 'en-US,en;q=0.9',
        },
      ).timeout(const Duration(seconds: 12));

      if (res.statusCode != 200) return null;

      final scriptMatch = RegExp(
        r'<script id="__NEXT_DATA__"[^>]*>(.*?)</script>',
        dotAll: true,
      ).firstMatch(res.body);
      if (scriptMatch == null) return null;

      final nextData = jsonDecode(scriptMatch.group(1)!);
      final entity = nextData['props']?['pageProps']?['state']?['data']?['entity'];
      if (entity == null) return null;

      final title = (entity['title'] ?? entity['name'] ?? 'Spotify Import').toString();
      final coverSources = entity['coverArt']?['sources'] as List? ??
          entity['visualIdentity']?['image'] as List? ??
          [];
      final coverUrl = coverSources.isNotEmpty ? coverSources[0]['url']?.toString() : null;

      final tracks = <MusicTrack>[];
      final trackList = entity['trackList'] as List? ?? [];

      if (trackList.isNotEmpty) {
        for (int i = 0; i < trackList.length; i++) {
          final item = trackList[i];
          final itemTitle = (item['title'] ?? item['name'] ?? '').toString().trim();
          if (itemTitle.isEmpty) continue;

          String artist = (item['subtitle'] ?? '').toString().trim().replaceAll('\u00a0', ' ');
          if (artist.isEmpty && item['artists'] is List) {
            artist = (item['artists'] as List)
                .map((a) => a['name']?.toString() ?? '')
                .where((s) => s.isNotEmpty)
                .join(', ');
          }

          final durMs = item['duration'] is int ? item['duration'] as int : 0;
          final secs = durMs > 0 ? (durMs / 1000).round() : 210;
          final mins = secs ~/ 60;
          final rem = secs % 60;

          tracks.add(MusicTrack(
            id: 'sp_${id}_$i',
            title: itemTitle,
            artist: artist.isNotEmpty ? artist : 'Unknown Artist',
            album: title,
            duration: '$mins:${rem < 10 ? '0' : ''}$rem',
            durationSeconds: secs,
            thumbnailUrl: coverUrl ?? '',
            youtubeUrl: '',
            isEmbeddableCandidate: false,
            source: 'spotify',
          ));
        }
      } else if (type == 'track') {
        String artist = '';
        if (entity['artists'] is List) {
          artist = (entity['artists'] as List)
              .map((a) => a['name']?.toString() ?? '')
              .where((s) => s.isNotEmpty)
              .join(', ');
        }
        if (artist.isEmpty) {
          artist = (entity['subtitle'] ?? '').toString().trim().replaceAll('\u00a0', ' ');
        }
        final durMs = entity['duration'] is int ? entity['duration'] as int : 0;
        final secs = durMs > 0 ? (durMs / 1000).round() : 210;
        final mins = secs ~/ 60;
        final rem = secs % 60;

        tracks.add(MusicTrack(
          id: 'sp_$id',
          title: title,
          artist: artist.isNotEmpty ? artist : 'Unknown Artist',
          album: 'Spotify',
          duration: '$mins:${rem < 10 ? '0' : ''}$rem',
          durationSeconds: secs,
          thumbnailUrl: coverUrl ?? '',
          youtubeUrl: '',
          isEmbeddableCandidate: false,
          source: 'spotify',
        ));
      }

      if (tracks.isEmpty) return null;

      // Pre-warm stream cache for the first 8 imported Spotify tracks in background
      prefetchTracks(tracks, limit: 8);

      return Playlist(
        id: 'spotify_${id}_${DateTime.now().millisecondsSinceEpoch}',
        name: title,
        description: 'Imported from Spotify (${tracks.length} tracks)',
        coverUrl: coverUrl,
        createdAt: DateTime.now().toIso8601String(),
        tracks: tracks,
      );
    } catch (_) {
      return null;
    }
  }

  void dispose() {
    _ytExplode.close();
  }
}
