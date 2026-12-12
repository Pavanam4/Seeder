import 'track.dart';

class Playlist {
  final String id;
  final String name;
  final String description;
  final String? coverUrl;
  final String createdAt;
  final bool isCustom;
  final List<MusicTrack> tracks;

  Playlist({
    required this.id,
    required this.name,
    required this.description,
    this.coverUrl,
    required this.createdAt,
    this.isCustom = true,
    required this.tracks,
  });

  factory Playlist.fromJson(Map<String, dynamic> json) {
    final rawTracks = json['tracks'] as List<dynamic>? ?? [];
    final parsedTracks = <MusicTrack>[];
    for (final item in rawTracks) {
      if (item is Map<String, dynamic>) {
        parsedTracks.add(MusicTrack.fromJson(item));
      } else if (item is Map) {
        parsedTracks.add(MusicTrack.fromJson(Map<String, dynamic>.from(item)));
      }
    }

    return Playlist(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? 'Playlist').toString(),
      description: (json['description'] ?? '').toString(),
      coverUrl: json['coverUrl']?.toString(),
      createdAt: (json['createdAt'] ?? DateTime.now().toIso8601String()).toString(),
      isCustom: json['isCustom'] is bool ? json['isCustom'] as bool : true,
      tracks: parsedTracks,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'description': description,
      'coverUrl': coverUrl,
      'createdAt': createdAt,
      'isCustom': isCustom,
      'tracks': tracks.map((t) => t.toJson()).toList(),
    };
  }
}
