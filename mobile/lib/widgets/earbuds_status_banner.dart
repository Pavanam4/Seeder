import 'package:audio_service/audio_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/audio_player_handler.dart';
import '../services/earbuds_service.dart';
import '../services/group_jam_service.dart';
import '../theme/app_theme.dart';

/// Ultra-slim monochrome edge-to-edge strip shown when earbuds or wired headphones connect.
class EarbudsStatusBanner extends StatelessWidget {
  final AudioPlayerHandler audioHandler;
  final EdgeInsetsGeometry margin;

  const EarbudsStatusBanner({
    super.key,
    required this.audioHandler,
    this.margin = EdgeInsets.zero,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<JamRole>(
      valueListenable: GroupJamService().roleNotifier,
      builder: (context, jamRole, _) {
        return ValueListenableBuilder<EarbudsState>(
          valueListenable: EarbudsService().stateNotifier,
          builder: (context, buds, _) {
            return ValueListenableBuilder<bool>(
              valueListenable: EarbudsService().topBannerVisibleNotifier,
              builder: (context, topVisible, _) {
                final show = jamRole == JamRole.none && buds.connected && topVisible;
                return AnimatedSize(
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOutCubic,
                  child: !show
                      ? const SizedBox.shrink()
                      : GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () {
                            HapticFeedback.lightImpact();
                            openEarbudsSettings(context, audioHandler: audioHandler);
                          },
                          child: Container(
                            width: double.infinity,
                            margin: margin,
                            height: 24,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            decoration: BoxDecoration(
                              color: const Color(0xFF141416),
                              border: Border(
                                bottom: BorderSide(
                                  color: Colors.white.withValues(alpha: 0.08),
                                  width: 0.7,
                                ),
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  buds.isBluetooth ? Icons.earbuds_rounded : Icons.headphones_rounded,
                                  size: 12.5,
                                  color: Colors.white60,
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    buds.hasBattery
                                        ? '${buds.bannerTitle}  •  ${buds.batteryLevel}%'
                                        : buds.bannerTitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w500,
                                      color: Colors.white.withValues(alpha: 0.85),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                const Icon(
                                  Icons.chevron_right_rounded,
                                  size: 14,
                                  color: Colors.white38,
                                ),
                              ],
                            ),
                          ),
                        ),
                );
              },
            );
          },
        );
      },
    );
  }
}

Future<void> openEarbudsSettings(
  BuildContext context, {
  AudioPlayerHandler? audioHandler,
}) async {
  EarbudsService().refresh();
  if (!context.mounted) return;
  await Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => EarbudsSettingsScreen(
        audioHandler: audioHandler ?? EarbudsService().audioHandler,
      ),
    ),
  );
}

class EarbudsSettingsScreen extends StatefulWidget {
  final AudioPlayerHandler? audioHandler;

  const EarbudsSettingsScreen({super.key, this.audioHandler});

  @override
  State<EarbudsSettingsScreen> createState() => _EarbudsSettingsScreenState();
}

class _EarbudsSettingsScreenState extends State<EarbudsSettingsScreen> {
  static const Color _bgDark = Color(0xFF0B0B0D);
  static const Color _sheetBg = Color(0xFF19191B);
  static const Color _sheetPopupBg = Color(0xFF1E1E22);
  static const Color _accentYellow = AppTheme.accent;

  double? _localVol;
  double? _localBass;

  static const _profiles = [
    (id: 'normal', label: 'Balanced', desc: 'Clean natural output without EQ shift'),
    (id: 'bass', label: 'Deep Bass', desc: 'Richer low-end punch for beats & tracks'),
    (id: 'vocal', label: 'Vocal', desc: 'Clear midrange voice & podcast clarity'),
    (id: 'spatial', label: 'Spatial', desc: 'Wider airy treble with subtle depth'),
  ];

  String _profileLabel(String id) {
    for (final p in _profiles) {
      if (p.id == id) return p.label;
    }
    return 'Balanced';
  }

  Future<void> _showSoundProfileSheet(EarbudsState buds) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: _sheetPopupBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, 10),
                child: Text(
                  'Sound Profile',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
              ..._profiles.map((p) {
                final selected = p.id == buds.soundMode;
                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
                  title: Text(
                    p.label,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: Colors.white,
                    ),
                  ),
                  subtitle: Text(
                    p.desc,
                    style: const TextStyle(fontSize: 12.5, color: Colors.white54),
                  ),
                  trailing: selected
                      ? const Icon(Icons.check_rounded, color: _accentYellow, size: 22)
                      : null,
                  onTap: () {
                    Navigator.of(sheetCtx).pop();
                    EarbudsService().setSoundProfile(p.id);
                  },
                );
              }),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final audioHandler = widget.audioHandler ?? EarbudsService().audioHandler;

    return ValueListenableBuilder<EarbudsState>(
      valueListenable: EarbudsService().stateNotifier,
      builder: (context, buds, _) {
        final volValue = (_localVol ?? buds.volume.toDouble()).clamp(0.0, buds.maxVolume.toDouble());
        final volPercent = ((volValue / buds.maxVolume) * 100).round();
        final bassValue = (_localBass ?? buds.bassStrength.toDouble()).clamp(0.0, 1000.0);
        final showBassSlider = buds.soundMode == 'bass' || buds.soundMode == 'spatial';

        final deviceTitle = buds.connected
            ? (buds.rawName.isNotEmpty ? buds.rawName : 'Audio Device')
            : 'No Earbuds Connected';
        final subtitleParts = <String>[
          buds.connected
              ? (buds.brandName.isNotEmpty ? buds.brandName : 'Audio Output')
              : 'Connect Bluetooth or wired headphones',
          if (buds.connected) (buds.isBluetooth ? 'Bluetooth' : 'Wired'),
          if (buds.connected && buds.hasBattery) '${buds.batteryLevel}% battery',
        ];

        return Scaffold(
          backgroundColor: _bgDark,
          body: SafeArea(
            bottom: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Top dark header matching SettingsScreen structure
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 16, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => Navigator.of(context).pop(),
                            child: const Padding(
                              padding: EdgeInsets.symmetric(vertical: 6, horizontal: 2),
                              child: Icon(
                                Icons.arrow_back_ios_new_rounded,
                                color: Colors.white70,
                                size: 19,
                              ),
                            ),
                          ),
                          const Spacer(),
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              HapticFeedback.lightImpact();
                              EarbudsService().refresh();
                            },
                            child: const Padding(
                              padding: EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'Refresh',
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w500,
                                      color: Colors.white54,
                                    ),
                                  ),
                                  SizedBox(width: 6),
                                  Icon(Icons.refresh_rounded, size: 17, color: Colors.white54),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      CircleAvatar(
                        radius: 28,
                        backgroundColor: const Color(0xFF262629),
                        child: Icon(
                          buds.isBluetooth || !buds.connected
                              ? Icons.earbuds_rounded
                              : Icons.headphones_rounded,
                          size: 26,
                          color: Colors.white70,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        deviceTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          letterSpacing: -0.3,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitleParts.join('  •  '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13.5, color: Colors.white54),
                      ),
                    ],
                  ),
                ),

                // Main rounded dark sheet matching SettingsScreen
                Expanded(
                  child: Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: _sheetBg,
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                      border: Border(
                        top: BorderSide(color: Colors.white.withValues(alpha: 0.06), width: 0.8),
                      ),
                    ),
                    child: ClipRRect(
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                      child: SingleChildScrollView(
                        physics: const BouncingScrollPhysics(),
                        padding: EdgeInsets.only(
                          top: 8,
                          bottom: MediaQuery.of(context).padding.bottom + 18,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const _BudsSectionLabel('Device Status'),

                            // Battery row
                            if (!buds.hasBluetoothPermission)
                              _BudsActionRow(
                                icon: Icons.bluetooth_searching_rounded,
                                title: 'Allow Bluetooth Permission',
                                valueText: 'Read charge %',
                                onTap: () => EarbudsService().requestBluetoothPermission(),
                              )
                            else
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        const Icon(Icons.battery_std_rounded, color: Colors.white70, size: 21),
                                        const SizedBox(width: 14),
                                        const Expanded(
                                          child: Text(
                                            'Battery Level',
                                            style: TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w500,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                        Text(
                                          buds.hasBattery ? '${buds.batteryLevel}%' : 'Unavailable',
                                          style: const TextStyle(
                                            fontSize: 13.5,
                                            color: Colors.white54,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (buds.hasBattery) ...[
                                      const SizedBox(height: 10),
                                      Padding(
                                        padding: const EdgeInsets.only(left: 35),
                                        child: ClipRRect(
                                          borderRadius: BorderRadius.circular(2),
                                          child: LinearProgressIndicator(
                                            value: (buds.batteryLevel / 100.0).clamp(0.0, 1.0),
                                            minHeight: 3,
                                            backgroundColor: Colors.white12,
                                            valueColor: AlwaysStoppedAnimation<Color>(
                                              buds.batteryLevel < 20
                                                  ? const Color(0xFFEF4444)
                                                  : Colors.white70,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),

                            const _BudsDivider(),

                            // Sound Profile selector row
                            _BudsActionRow(
                              icon: Icons.graphic_eq_rounded,
                              title: 'Sound Profile',
                              valueText: _profileLabel(buds.soundMode),
                              onTap: () => _showSoundProfileSheet(buds),
                            ),

                            const _BudsDivider(),

                            // Volume slider row
                            Padding(
                              padding: const EdgeInsets.fromLTRB(20, 12, 20, 6),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      const Icon(Icons.volume_up_outlined, color: Colors.white70, size: 21),
                                      const SizedBox(width: 14),
                                      const Expanded(
                                        child: Text(
                                          'Output Volume',
                                          style: TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w500,
                                            color: Colors.white,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        '$volPercent%',
                                        style: const TextStyle(
                                          fontSize: 13.5,
                                          color: Colors.white54,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.only(left: 24),
                                    child: SliderTheme(
                                      data: SliderTheme.of(context).copyWith(
                                        trackHeight: 2.8,
                                        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                                        overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                                        activeTrackColor: Colors.white,
                                        inactiveTrackColor: Colors.white12,
                                        thumbColor: Colors.white,
                                      ),
                                      child: Slider(
                                        value: volValue,
                                        min: 0,
                                        max: buds.maxVolume.toDouble(),
                                        divisions: buds.maxVolume,
                                        onChanged: (v) {
                                          setState(() => _localVol = v);
                                          EarbudsService().setMediaVolume(v.round());
                                        },
                                        onChangeEnd: (v) {
                                          setState(() => _localVol = null);
                                          EarbudsService().setMediaVolume(v.round());
                                        },
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            if (showBassSlider) ...[
                              const _BudsDivider(),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(20, 12, 20, 6),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        const Icon(Icons.speaker_outlined, color: Colors.white70, size: 21),
                                        const SizedBox(width: 14),
                                        const Expanded(
                                          child: Text(
                                            'Bass Punch',
                                            style: TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w500,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                        Text(
                                          '${(bassValue / 10).round()}%',
                                          style: const TextStyle(
                                            fontSize: 13.5,
                                            color: Colors.white54,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.only(left: 24),
                                      child: SliderTheme(
                                        data: SliderTheme.of(context).copyWith(
                                          trackHeight: 2.8,
                                          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                                          overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                                          activeTrackColor: Colors.white,
                                          inactiveTrackColor: Colors.white12,
                                          thumbColor: Colors.white,
                                        ),
                                        child: Slider(
                                          value: bassValue,
                                          min: 0,
                                          max: 1000,
                                          onChanged: (v) => setState(() => _localBass = v),
                                          onChangeEnd: (v) {
                                            setState(() => _localBass = null);
                                            EarbudsService().setSoundProfile(
                                              buds.soundMode,
                                              bassStrength: v.round(),
                                            );
                                          },
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],

                            const SizedBox(height: 14),
                            const _BudsSectionLabel('Controls'),

                            if (audioHandler != null)
                              StreamBuilder<MediaItem?>(
                                stream: audioHandler.mediaItem,
                                builder: (_, mediaSnap) {
                                  final item = mediaSnap.data;
                                  if (item == null) return const SizedBox.shrink();
                                  return StreamBuilder<PlaybackState>(
                                    stream: audioHandler.playbackState,
                                    builder: (_, stateSnap) {
                                      final isPlaying = stateSnap.data?.playing ?? false;
                                      return Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Padding(
                                            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                                            child: Row(
                                              children: [
                                                const Icon(Icons.music_note_outlined, color: Colors.white70, size: 21),
                                                const SizedBox(width: 14),
                                                Expanded(
                                                  child: Text(
                                                    item.title,
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      fontSize: 15,
                                                      fontWeight: FontWeight.w500,
                                                      color: Colors.white,
                                                    ),
                                                  ),
                                                ),
                                                IconButton(
                                                  icon: const Icon(Icons.skip_previous_rounded, color: Colors.white70, size: 22),
                                                  visualDensity: VisualDensity.compact,
                                                  onPressed: () => audioHandler.skipToPrevious(),
                                                ),
                                                IconButton(
                                                  icon: Icon(
                                                    isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                                    color: Colors.white,
                                                    size: 24,
                                                  ),
                                                  visualDensity: VisualDensity.compact,
                                                  onPressed: () => isPlaying
                                                      ? audioHandler.pause()
                                                      : audioHandler.play(),
                                                ),
                                                IconButton(
                                                  icon: const Icon(Icons.skip_next_rounded, color: Colors.white70, size: 22),
                                                  visualDensity: VisualDensity.compact,
                                                  onPressed: () => audioHandler.skipToNext(),
                                                ),
                                              ],
                                            ),
                                          ),
                                          const _BudsDivider(),
                                        ],
                                      );
                                    },
                                  );
                                },
                              ),

                            _BudsActionRow(
                              icon: Icons.bluetooth_rounded,
                              title: 'Bluetooth Settings',
                              valueText: 'System',
                              onTap: () => EarbudsService().openBluetoothSettings(),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _BudsSectionLabel extends StatelessWidget {
  final String text;
  const _BudsSectionLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
      child: Text(
        text.toUpperCase(),
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.8,
          color: Colors.white38,
        ),
      ),
    );
  }
}

class _BudsDivider extends StatelessWidget {
  const _BudsDivider();

  @override
  Widget build(BuildContext context) {
    return Divider(
      height: 0.6,
      thickness: 0.6,
      indent: 20,
      endIndent: 20,
      color: Colors.white.withValues(alpha: 0.08),
    );
  }
}

class _BudsActionRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? valueText;
  final VoidCallback onTap;

  const _BudsActionRow({
    required this.icon,
    required this.title,
    this.valueText,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      splashColor: Colors.white10,
      highlightColor: Colors.white.withValues(alpha: 0.04),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
        child: Row(
          children: [
            Icon(icon, color: Colors.white70, size: 21),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  color: Colors.white,
                ),
              ),
            ),
            if (valueText != null)
              Text(
                valueText!,
                style: const TextStyle(
                  fontSize: 13,
                  color: Colors.white54,
                  fontWeight: FontWeight.w500,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
