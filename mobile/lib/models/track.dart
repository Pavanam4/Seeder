import 'package:audio_service/audio_service.dart';

class MusicTrack {
  final String id;
  final String title;
  final String artist;
  final String album;
  final String duration;
  final int durationSeconds;
  final String thumbnailUrl;
  final String youtubeUrl;
  final bool isEmbeddableCandidate;
  final String source;

  MusicTrack({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.duration,
    required this.durationSeconds,
    required this.thumbnailUrl,
    required this.youtubeUrl,
    this.isEmbeddableCandidate = true,
    this.source = 'ytmusic',
  });

  bool get isPodcast =>
      source == 'podcast' ||
      album.toLowerCase() == 'podcast' ||
      durationSeconds >= 900;

  factory MusicTrack.fromJson(Map<String, dynamic> json) {
    final id = (json['id'] ?? '').toString();
    final rawDuration = json['durationSeconds'];
    final parsedDuration = rawDuration is num
        ? rawDuration.round()
        : int.tryParse(rawDuration?.toString() ?? '') ?? 210;

    return MusicTrack(
      id: id,
      title: (json['title'] ?? 'Untitled Track').toString(),
      artist: (json['artist'] ?? 'Unknown Artist').toString(),
      album: (json['album'] ?? 'Single').toString(),
      duration: (json['duration'] ?? '3:30').toString(),
      durationSeconds: parsedDuration,
      thumbnailUrl: (json['thumbnailUrl'] ?? '').toString(),
      youtubeUrl: (json['youtubeUrl'] ?? 'https://www.youtube.com/watch?v=$id').toString(),
      isEmbeddableCandidate: json['isEmbeddableCandidate'] is bool
          ? json['isEmbeddableCandidate'] as bool
          : true,
      source: (json['source'] ?? 'ytmusic').toString(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'artist': artist,
      'album': album,
      'duration': duration,
      'durationSeconds': durationSeconds,
      'thumbnailUrl': thumbnailUrl,
      'youtubeUrl': youtubeUrl,
      'isEmbeddableCandidate': isEmbeddableCandidate,
      'source': source,
    };
  }

  // Convert to AudioService MediaItem for Android lock screen & notification shade
  MediaItem toMediaItem({Uri? streamUri}) {
    return MediaItem(
      id: id,
      album: album,
      title: title,
      artist: artist,
      duration: Duration(seconds: durationSeconds > 0 ? durationSeconds : 180),
      artUri: thumbnailUrl.isNotEmpty ? Uri.tryParse(thumbnailUrl) : null,
      extras: {
        'youtubeUrl': youtubeUrl,
        'streamUri': streamUri?.toString(),
      },
    );
  }
}
