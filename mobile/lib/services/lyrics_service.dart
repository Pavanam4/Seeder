import 'dart:convert';
import 'package:http/http.dart' as http;

class LyricLine {
  final Duration time;
  final String text;

  const LyricLine({required this.time, required this.text});
}

class LyricsResult {
  final List<LyricLine> lines;
  final bool isSynced;
  final String source;

  const LyricsResult({
    required this.lines,
    required this.isSynced,
    required this.source,
  });

  bool get isEmpty => lines.isEmpty;
}

class LyricsService {
  static final LyricsService _instance = LyricsService._internal();
  factory LyricsService() => _instance;
  LyricsService._internal();

  final Map<String, LyricsResult> _cache = {};

  static String cleanTrackTitle(String title) {
    if (title.isEmpty) return '';
    var cleaned = title
        .replaceAll(
          RegExp(
            r'\s*[\(\[](?:Official\s*(?:Music\s*)?(?:Video|Audio|Lyric\s*Video)?|Lyrical(?:\s*Video)?|Full\s*(?:Song|Video|Audio)|Audio|Video|Lyric\s*Video|HD|4K|Visualizer|Remastered(?:\s*\d{4})?|Slowed\s*\+?\s*Reverb|Lofi|From\s+"[^"]+"|From\s+[^)\]]+)[\)\]]',
            caseSensitive: false,
          ),
          '',
        )
        .replaceAll(RegExp(r'\s*\|\s*.*$'), '')
        .replaceAll(
          RegExp(r'\s*-\s*Official\s*(?:Music\s*)?(?:Video|Audio).*', caseSensitive: false),
          '',
        )
        .replaceAll(
          RegExp(r'\s*[\(\[](?:with|feat\.?|ft\.?)\s+[^\)\]]+[\)\]]', caseSensitive: false),
          '',
        )
        .replaceAll(RegExp(r'\s+(?:feat\.?|ft\.?)\s+.*$', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s{2,}'), ' ')
        .trim();
    return cleaned.isEmpty ? title.trim() : cleaned;
  }

  static String cleanArtistName(String artist) {
    if (artist.isEmpty) return '';
    var cleaned = artist
        .replaceAll(RegExp(r'\s*-\s*Topic$', caseSensitive: false), '')
        .replaceAll(RegExp(r'VEVO$', caseSensitive: false), '')
        .replaceAll(RegExp(r'\s+Official$', caseSensitive: false), '')
        .split(RegExp(r'[,&]'))
        .first
        .trim();
    if (cleaned.toLowerCase() == 'unknown artist' || cleaned.toLowerCase() == 'artist') {
      return '';
    }
    return cleaned;
  }

  static List<LyricLine> parseLrc(String lrc) {
    if (lrc.trim().isEmpty) return [];
    final result = <LyricLine>[];
    final timeRegex = RegExp(r'\[(\d{1,2}):(\d{2})(?:[.:](\d{1,3}))?\]');

    for (final rawLine in lrc.split('\n')) {
      final trimmed = rawLine.trim();
      if (trimmed.isEmpty) continue;
      final matches = timeRegex.allMatches(trimmed).toList();
      if (matches.isEmpty) continue;

      final text = trimmed.replaceAll(timeRegex, '').trim();
      if (text.isEmpty) continue;

      for (final m in matches) {
        final mins = int.tryParse(m.group(1) ?? '0') ?? 0;
        final secs = int.tryParse(m.group(2) ?? '0') ?? 0;
        final msRaw = (m.group(3) ?? '0').padRight(3, '0').substring(0, 3);
        final ms = int.tryParse(msRaw) ?? 0;
        result.add(
          LyricLine(
            time: Duration(minutes: mins, seconds: secs, milliseconds: ms),
            text: text,
          ),
        );
      }
    }

    result.sort((a, b) => a.time.compareTo(b.time));
    return result;
  }

  static List<LyricLine> parsePlainLyrics(String plain) {
    if (plain.trim().isEmpty) return [];
    return plain
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .map((line) => LyricLine(time: Duration.zero, text: line))
        .toList();
  }

  Future<LyricsResult?> _searchLrclib(Map<String, String> params, Map<String, String> headers) async {
    try {
      final uri = Uri.https('lrclib.net', '/api/search', params);
      final res = await http.get(uri, headers: headers).timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return null;
      final list = jsonDecode(res.body);
      if (list is! List || list.isEmpty) return null;

      // Prefer synced lyrics first
      for (final item in list) {
        if (item is Map<String, dynamic> &&
            (item['syncedLyrics'] as String?)?.trim().isNotEmpty == true) {
          final parsed = _extractFromItem(item);
          if (parsed != null) return parsed;
        }
      }
      // Otherwise use plain lyrics
      for (final item in list) {
        if (item is Map<String, dynamic>) {
          final parsed = _extractFromItem(item);
          if (parsed != null) return parsed;
        }
      }
    } catch (_) {}
    return null;
  }

  Future<LyricsResult> fetchLyrics({
    required String trackId,
    required String title,
    required String artist,
    int durationSeconds = 0,
  }) async {
    final cached = _cache[trackId];
    if (cached != null && !cached.isEmpty) {
      return cached;
    }

    final cleanedTitle = cleanTrackTitle(title);
    final cleanedArtist = cleanArtistName(artist);
    const headers = {'User-Agent': 'SeederPlayMobile/1.0 (Android)'};

    // Build candidate title variations (handles "Artist - Song" YouTube titles)
    final titleCandidates = <String>[cleanedTitle];
    if (cleanedTitle.contains(' - ')) {
      final parts = cleanedTitle.split(' - ');
      if (parts.length >= 2) {
        final rightSide = parts.sublist(1).join(' - ').trim();
        final leftSide = parts.first.trim();
        if (rightSide.isNotEmpty && !titleCandidates.contains(rightSide)) {
          titleCandidates.add(rightSide);
        }
        if (leftSide.isNotEmpty && !titleCandidates.contains(leftSide)) {
          titleCandidates.add(leftSide);
        }
      }
    }

    // 1. Try direct LRCLIB /api/get (first with duration if known, then without duration)
    if (cleanedArtist.isNotEmpty) {
      for (final tCandidate in titleCandidates) {
        try {
          final params = <String, String>{
            'track_name': tCandidate,
            'artist_name': cleanedArtist,
          };
          if (durationSeconds > 0) {
            params['duration'] = durationSeconds.toString();
          }
          final uri = Uri.https('lrclib.net', '/api/get', params);
          final res = await http.get(uri, headers: headers).timeout(const Duration(seconds: 5));
          if (res.statusCode == 200) {
            final data = jsonDecode(res.body) as Map<String, dynamic>;
            final parsed = _extractFromItem(data);
            if (parsed != null) {
              _cache[trackId] = parsed;
              return parsed;
            }
          }
        } catch (_) {}
      }
    }

    // 2. Fallback to LRCLIB /api/search with title + artist
    for (final tCandidate in titleCandidates) {
      final query = '$tCandidate $cleanedArtist'.trim();
      final res = await _searchLrclib({'q': query}, headers);
      if (res != null) {
        _cache[trackId] = res;
        return res;
      }
    }

    // 3. Fallback to LRCLIB /api/search with track_name ONLY (ignores YouTube channel names like T-Series/VEVO)
    for (final tCandidate in titleCandidates) {
      final res = await _searchLrclib({'track_name': tCandidate}, headers);
      if (res != null) {
        _cache[trackId] = res;
        return res;
      }
    }

    // 4. Secondary fallback: lyrics.ovh (plain lyrics)
    if (cleanedArtist.isNotEmpty) {
      for (final tCandidate in titleCandidates) {
        try {
          final uri = Uri.https(
            'api.lyrics.ovh',
            '/v1/${Uri.encodeComponent(cleanedArtist)}/${Uri.encodeComponent(tCandidate)}',
          );
          final res = await http.get(uri).timeout(const Duration(seconds: 5));
          if (res.statusCode == 200) {
            final data = jsonDecode(res.body) as Map<String, dynamic>;
            final raw = (data['lyrics'] as String?)?.trim() ?? '';
            if (raw.isNotEmpty) {
              final lines = parsePlainLyrics(raw);
              if (lines.isNotEmpty) {
                final result = LyricsResult(lines: lines, isSynced: false, source: 'lyrics.ovh');
                _cache[trackId] = result;
                return result;
              }
            }
          }
        } catch (_) {}
      }
    }

    return const LyricsResult(lines: [], isSynced: false, source: 'none');
  }

  LyricsResult? _extractFromItem(Map<String, dynamic> data) {
    final synced = data['syncedLyrics'] as String?;
    if (synced != null && synced.trim().isNotEmpty) {
      final lines = parseLrc(synced);
      if (lines.isNotEmpty) {
        return LyricsResult(lines: lines, isSynced: true, source: 'lrclib');
      }
    }
    final plain = data['plainLyrics'] as String?;
    if (plain != null && plain.trim().isNotEmpty) {
      final lines = parsePlainLyrics(plain);
      if (lines.isNotEmpty) {
        return LyricsResult(lines: lines, isSynced: false, source: 'lrclib');
      }
    }
    return null;
  }
}
