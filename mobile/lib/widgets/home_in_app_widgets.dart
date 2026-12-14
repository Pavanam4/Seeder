import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import '../models/track.dart';
import '../services/app_settings_service.dart';
import '../services/audio_player_handler.dart';
import '../services/download_service.dart';
import '../theme/app_theme.dart';

/// Compact horizontal utility pills for Seeder's Home screen:
/// Shuffle Mix, Play Offline, working Sleep Timer, and Quality cycler.
class HomeInAppWidgets extends StatefulWidget {
  final AudioPlayerHandler audioHandler;
  final List<MusicTrack> trendingTracks;
  final List<MusicTrack> recentTracks;
  final bool isLandscape;

  const HomeInAppWidgets({
    super.key,
    required this.audioHandler,
    required this.trendingTracks,
    required this.recentTracks,
    this.isLandscape = false,
  });

  @override
  State<HomeInAppWidgets> createState() => _HomeInAppWidgetsState();
}

class _HomeInAppWidgetsState extends State<HomeInAppWidgets> {
  Timer? _sleepTimer;
  Timer? _countdownTicker;
  DateTime? _sleepEndsAt;
  int _remainingMinutes = 0;

  @override
  void dispose() {
    _sleepTimer?.cancel();
    _countdownTicker?.cancel();
    super.dispose();
  }

  void _setSleepTimer(int minutes) {
    _sleepTimer?.cancel();
    _countdownTicker?.cancel();
    if (minutes <= 0) {
      setState(() {
        _sleepEndsAt = null;
        _remainingMinutes = 0;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Sleep timer turned off')),
      );
      return;
    }

    _sleepEndsAt = DateTime.now().add(Duration(minutes: minutes));
    setState(() => _remainingMinutes = minutes);

    _countdownTicker = Timer.periodic(const Duration(seconds: 20), (_) {
      if (!mounted || _sleepEndsAt == null) return;
      final secsLeft = _sleepEndsAt!.difference(DateTime.now()).inSeconds;
      if (secsLeft <= 0) {
        setState(() {
          _sleepEndsAt = null;
          _remainingMinutes = 0;
        });
      } else {
        setState(() => _remainingMinutes = (secsLeft / 60).ceil());
      }
    });

    _sleepTimer = Timer(Duration(minutes: minutes), () {
      widget.audioHandler.pause();
      if (mounted) {
        setState(() {
          _sleepEndsAt = null;
          _remainingMinutes = 0;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Sleep timer finished — playback paused')),
        );
      }
    });

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Sleep timer set for $minutes min')),
    );
  }

  void _openSleepTimerPicker() {
    const options = [0, 15, 30, 45, 60];
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF14131E),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Sleep Timer',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Colors.white),
              ),
              const SizedBox(height: 4),
              const Text(
                'Automatically pause playback after a set duration',
                style: TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: options.map((m) {
                  final active = (m == 0 && _sleepEndsAt == null) ||
                      (m > 0 && _remainingMinutes == m);
                  return ChoiceChip(
                    label: Text(m == 0 ? 'Off' : '${m}m'),
                    selected: active,
                    selectedColor: Colors.white,
                    backgroundColor: Colors.white.withValues(alpha: 0.08),
                    labelStyle: TextStyle(
                      color: active ? const Color(0xFF14131E) : Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                    onSelected: (_) {
                      Navigator.pop(ctx);
                      _setSleepTimer(m);
                    },
                  );
                }).toList(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _shuffleTrending() {
    if (widget.trendingTracks.isEmpty) return;
    final list = List<MusicTrack>.from(widget.trendingTracks)..shuffle(Random());
    widget.audioHandler.playTrack(list.first, list);
  }

  void _playDownloads() {
    final downloads = DownloadService().downloadedTracksNotifier.value;
    if (downloads.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No downloaded songs yet')),
      );
      return;
    }
    final list = List<MusicTrack>.from(downloads)..shuffle(Random());
    widget.audioHandler.playTrack(list.first, list);
  }

  @override
  Widget build(BuildContext context) {
    const padH = 16.0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 36,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: padH),
            children: [
              _UtilityPill(
                icon: Icons.shuffle_rounded,
                label: 'Shuffle Mix',
                color: const Color(0xFFA78BFA),
                onTap: _shuffleTrending,
              ),
              const SizedBox(width: 8),
              _UtilityPill(
                icon: Icons.offline_pin_rounded,
                label: 'Play Offline',
                color: const Color(0xFF1DB954),
                onTap: _playDownloads,
              ),
              const SizedBox(width: 8),
              _UtilityPill(
                icon: Icons.bedtime_rounded,
                label: _sleepEndsAt != null ? 'Sleep • ${_remainingMinutes}m' : 'Sleep Timer',
                color: _sleepEndsAt != null ? const Color(0xFFF59E0B) : Colors.white70,
                highlighted: _sleepEndsAt != null,
                onTap: _openSleepTimerPicker,
              ),
              const SizedBox(width: 8),
              ValueListenableBuilder<StreamingQuality>(
                valueListenable: AppSettingsService().streamingQualityNotifier,
                builder: (_, q, __) => _UtilityPill(
                  icon: Icons.graphic_eq_rounded,
                  label: AppSettingsService().qualityLabel(q),
                  color: Colors.white70,
                  onTap: () {
                    const values = StreamingQuality.values;
                    final next = values[(values.indexOf(q) + 1) % values.length];
                    AppSettingsService().setStreamingQuality(next);
                  },
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: widget.isLandscape ? 8 : 12),
      ],
    );
  }
}

class _UtilityPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;
  final bool highlighted;
  final VoidCallback onTap;

  const _UtilityPill({
    required this.icon,
    required this.label,
    required this.color,
    this.highlighted = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: highlighted ? color.withValues(alpha: 0.18) : const Color(0xFF14131E),
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: highlighted
                  ? color.withValues(alpha: 0.5)
                  : Colors.white.withValues(alpha: 0.09),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: color),
              const SizedBox(width: 6),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
