import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/playlist.dart';
import '../services/audio_player_handler.dart';
import '../services/christmas_gift_service.dart';
import '../services/cloud_sync_service.dart';
import '../theme/app_theme.dart';
import 'mic_song_finder_sheet.dart';

/// Top-right gift button in HomeScreen:
/// - Shows closed gift box with subtle wiggle until opened for this account.
/// - Switches to the open/unboxed gift box PNG once unboxed.
class ChristmasGiftHeaderButton extends StatefulWidget {
  final VoidCallback onTap;

  const ChristmasGiftHeaderButton({
    super.key,
    required this.onTap,
  });

  @override
  State<ChristmasGiftHeaderButton> createState() => _ChristmasGiftHeaderButtonState();
}

class _ChristmasGiftHeaderButtonState extends State<ChristmasGiftHeaderButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _wiggleCtrl;

  @override
  void initState() {
    super.initState();
    _wiggleCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2600),
    )..repeat();
  }

  @override
  void dispose() {
    _wiggleCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.liveAccent(context);
    return ValueListenableBuilder<bool>(
      valueListenable: ChristmasGiftService().isUnboxedNotifier,
      builder: (_, isUnboxed, __) {
        final boxWidget = Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: 40,
              height: 40,
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(
                color: const Color(0xFF161619),
                borderRadius: BorderRadius.circular(13),
                border: Border.all(
                  color: Colors.white.withValues(alpha: isUnboxed ? 0.08 : 0.16),
                  width: 1,
                ),
              ),
              child: Image.asset(
                isUnboxed
                    ? 'assets/christmas/gift_box_open.png'
                    : 'assets/christmas/gift_box_closed.png',
                fit: BoxFit.contain,
              ),
            ),
            if (!isUnboxed)
              Positioned(
                right: -1.5,
                top: -1.5,
                child: Container(
                  width: 9.5,
                  height: 9.5,
                  decoration: BoxDecoration(
                    color: accent,
                    shape: BoxShape.circle,
                    border: Border.all(color: const Color(0xFF0A0A0C), width: 1.8),
                  ),
                ),
              ),
          ],
        );

        return GestureDetector(
          onTap: () {
            HapticFeedback.lightImpact();
            widget.onTap();
          },
          child: isUnboxed
              ? boxWidget
              : AnimatedBuilder(
                  animation: _wiggleCtrl,
                  builder: (_, child) {
                    final t = _wiggleCtrl.value;
                    double hop = 0.0;
                    double rot = 0.0;
                    if (t < 0.22) {
                      final p = t / 0.22;
                      hop = -sin(p * pi) * 3.5;
                      rot = sin(p * pi * 4) * 0.09;
                    }
                    return Transform.translate(
                      offset: Offset(0, hop),
                      child: Transform.rotate(angle: rot, child: child),
                    );
                  },
                  child: boxWidget,
                ),
        );
      },
    );
  }
}

/// Shows the Christmas gift modal:
/// - If unopened: zooms box to center and waits for "Tap to open".
/// - When tapped: shakes, throws lid off-screen, shows greeting, reveals reward.
/// - If already opened: displays the unboxed box and claimed reward directly.
Future<void> showChristmasGiftUnboxingModal(
  BuildContext context,
  AudioPlayerHandler audioHandler,
) {
  return showGeneralDialog(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Christmas Gift',
    barrierColor: Colors.black.withValues(alpha: 0.86),
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (ctx, _, __) => _ChristmasGiftUnboxingOverlay(
      audioHandler: audioHandler,
      alreadyUnboxed: ChristmasGiftService().isUnboxedNotifier.value,
    ),
  );
}

class _ChristmasGiftUnboxingOverlay extends StatefulWidget {
  final AudioPlayerHandler audioHandler;
  final bool alreadyUnboxed;

  const _ChristmasGiftUnboxingOverlay({
    required this.audioHandler,
    required this.alreadyUnboxed,
  });

  @override
  State<_ChristmasGiftUnboxingOverlay> createState() =>
      _ChristmasGiftUnboxingOverlayState();
}

class _ChristmasGiftUnboxingOverlayState
    extends State<_ChristmasGiftUnboxingOverlay>
    with TickerProviderStateMixin {
  late final AnimationController _entryCtrl;
  late final AnimationController _pulseCtrl;
  late final AnimationController _openCtrl;

  ChristmasGiftReward? _reward;
  bool _hasStartedOpen = false;

  @override
  void initState() {
    super.initState();
    _entryCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 360),
      value: widget.alreadyUnboxed ? 1.0 : 0.0,
    );
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    );
    _openCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
      value: widget.alreadyUnboxed ? 1.0 : 0.0,
    );

    if (widget.alreadyUnboxed) {
      _hasStartedOpen = true;
      _loadExistingGift();
    } else {
      _entryCtrl.forward();
      _pulseCtrl.repeat(reverse: true);
    }
  }

  Future<void> _loadExistingGift() async {
    final reward = await ChristmasGiftService().openAccountGift();
    if (mounted) {
      setState(() => _reward = reward);
    }
  }

  Future<void> _handleTapToOpen() async {
    if (_hasStartedOpen) return;
    HapticFeedback.mediumImpact();
    _pulseCtrl.stop();
    setState(() => _hasStartedOpen = true);
    _openCtrl.forward(from: 0.0);
    final reward = await ChristmasGiftService().openAccountGift();
    if (mounted) {
      setState(() => _reward = reward);
    }
  }

  @override
  void dispose() {
    _entryCtrl.dispose();
    _pulseCtrl.dispose();
    _openCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final userNameRaw = (CloudSyncService().userNotifier.value?.displayName ?? '').trim();
    final firstWord = userNameRaw.isNotEmpty ? userNameRaw.split(' ').first : '';
    final displayName = firstWord.isNotEmpty ? firstWord : 'Friend';
    final size = MediaQuery.sizeOf(context);
    final baseBoxSize = (min(size.width, size.height) * 0.42).clamp(148.0, 196.0);

    return Material(
      type: MaterialType.transparency,
      child: SafeArea(
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned.fill(
              child: GestureDetector(
                onTap: () {
                  if (!_hasStartedOpen || _openCtrl.value > 0.72) {
                    Navigator.of(context).pop();
                  }
                },
                behavior: HitTestBehavior.translucent,
                child: const SizedBox.shrink(),
              ),
            ),

            // Minimal close button
            Positioned(
              top: 14,
              right: 16,
              child: GestureDetector(
                onTap: () => Navigator.of(context).pop(),
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: const Color(0xFF1A1A1E),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
                  ),
                  child: const Icon(Icons.close_rounded, color: Colors.white70, size: 19),
                ),
              ),
            ),

            AnimatedBuilder(
              animation: Listenable.merge([_entryCtrl, _pulseCtrl, _openCtrl]),
              builder: (context, _) {
                final entryP = Curves.easeOutBack.transform(_entryCtrl.value);
                final pulse = !_hasStartedOpen ? sin(_pulseCtrl.value * pi) * 0.035 : 0.0;
                final v = _hasStartedOpen ? _openCtrl.value : 0.0;

                // 0.00..0.22 : Shake before lid pop
                // 0.22..0.52 : Lid throws away off top-right
                // 0.34..0.64 : Greeting rises above open box
                // 0.64..1.00 : Clean reward card rises into view
                final shakeAngle = (_hasStartedOpen && v < 0.22)
                    ? sin(v * pi * 18) * 0.08 * (1.0 - (v / 0.22) * 0.35)
                    : 0.0;

                final isLidDetached = _hasStartedOpen && v >= 0.22;
                final lidThrowP =
                    Curves.easeOutCubic.transform(((v - 0.22) / 0.30).clamp(0.0, 1.0));
                final greetingP =
                    Curves.easeOutCubic.transform(((v - 0.34) / 0.26).clamp(0.0, 1.0));
                final giftP =
                    Curves.easeOutCubic.transform(((v - 0.64) / 0.30).clamp(0.0, 1.0));

                final boxScale = (0.35 + 0.65 * entryP) * (1.0 + pulse) * (1.0 - giftP * 0.34);

                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 380),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_hasStartedOpen)
                          Opacity(
                            opacity: greetingP,
                            child: Transform.translate(
                              offset: Offset(0, (1.0 - greetingP) * 32.0),
                              child: Column(
                                children: [
                                  Text(
                                    'Happy Christmas, $displayName',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 24,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.6,
                                      height: 1.15,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  const Text(
                                    'Thanks for using Seeder.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: AppTheme.textSecondary,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w400,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),

                        if (_hasStartedOpen) SizedBox(height: giftP > 0.01 ? 22 : 14),

                        if (_hasStartedOpen && v >= 0.64 && _reward != null)
                          Opacity(
                            opacity: giftP,
                            child: Transform.translate(
                              offset: Offset(0, (1.0 - giftP) * 40.0),
                              child: _buildMinimalGiftCard(_reward!),
                            ),
                          ),

                        if (_hasStartedOpen) SizedBox(height: giftP > 0.01 ? 18 : 8),

                        // Interactive Gift Box (tap to open when still closed)
                        GestureDetector(
                          onTap: _hasStartedOpen ? null : _handleTapToOpen,
                          behavior: HitTestBehavior.opaque,
                          child: Transform.scale(
                            scale: boxScale,
                            child: Transform.rotate(
                              angle: shakeAngle,
                              child: SizedBox(
                                width: baseBoxSize,
                                height: baseBoxSize,
                                child: Stack(
                                  clipBehavior: Clip.none,
                                  alignment: Alignment.center,
                                  children: [
                                    Positioned.fill(
                                      child: Image.asset(
                                        isLidDetached
                                            ? 'assets/christmas/gift_box_open.png'
                                            : 'assets/christmas/gift_box_closed.png',
                                        fit: BoxFit.contain,
                                      ),
                                    ),
                                    if (isLidDetached && lidThrowP < 0.99)
                                      Positioned(
                                        top: -baseBoxSize * 0.02 - lidThrowP * 400.0,
                                        left: lidThrowP * 180.0,
                                        right: -lidThrowP * 180.0,
                                        child: Opacity(
                                          opacity: (1.0 - lidThrowP * 1.15).clamp(0.0, 1.0),
                                          child: Transform.rotate(
                                            angle: -lidThrowP * 1.05,
                                            child: Image.asset(
                                              'assets/christmas/gift_box_lid.png',
                                              width: baseBoxSize * 0.96,
                                              fit: BoxFit.contain,
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),

                        if (!_hasStartedOpen) ...[
                          const SizedBox(height: 18),
                          GestureDetector(
                            onTap: _handleTapToOpen,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(99),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.14),
                                ),
                              ),
                              child: const Text(
                                'Tap to open',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -0.1,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMinimalGiftCard(ChristmasGiftReward reward) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF141417),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.09),
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              _buildLeadingVisual(reward),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      reward.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      reward.subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppTheme.textSecondary,
                        fontSize: 12.5,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          if (reward.type == ChristmasGiftType.customTheme) ...[
            const SizedBox(height: 16),
            ValueListenableBuilder<SeederThemePreset>(
              valueListenable: AppTheme.activePresetNotifier,
              builder: (_, activePreset, __) => Row(
                children: SeederThemePreset.values.map((preset) {
                  final info = AppTheme.presetColors(preset);
                  final isSelected = activePreset == preset;
                  return Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: GestureDetector(
                        onTap: () => ChristmasGiftService().applyCustomTheme(preset),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          height: 36,
                          decoration: BoxDecoration(
                            color: isSelected
                                ? info.accent.withValues(alpha: 0.16)
                                : const Color(0xFF1D1D22),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: isSelected
                                  ? info.accent
                                  : Colors.white.withValues(alpha: 0.06),
                            ),
                          ),
                          child: Center(
                            child: Container(
                              width: 14,
                              height: 14,
                              decoration: BoxDecoration(
                                color: info.accent,
                                shape: BoxShape.circle,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ],

          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            height: 44,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: Colors.black,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: () async {
                if (reward.type == ChristmasGiftType.customTheme) {
                  final preset = AppTheme.activePresetNotifier.value;
                  await ChristmasGiftService().applyCustomTheme(preset);
                  if (mounted) Navigator.of(context).pop();
                } else if (reward.type == ChristmasGiftType.earlyAccessMicFinder) {
                  Navigator.of(context).pop();
                  showMicSongFinderSheet(context, widget.audioHandler);
                } else if (reward.type == ChristmasGiftType.listeningBasedPlaylist) {
                  final Playlist? pl = reward.playlist;
                  Navigator.of(context).pop();
                  if (pl != null && pl.tracks.isNotEmpty) {
                    widget.audioHandler.playTrack(pl.tracks.first, pl.tracks);
                  }
                }
              },
              child: Text(
                reward.type == ChristmasGiftType.customTheme
                    ? 'Done'
                    : reward.type == ChristmasGiftType.earlyAccessMicFinder
                        ? 'Try Mic Search'
                        : 'Play Playlist',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                  letterSpacing: -0.2,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLeadingVisual(ChristmasGiftReward reward) {
    if (reward.type == ChristmasGiftType.listeningBasedPlaylist) {
      final cover = reward.playlist?.coverUrl ?? reward.playlistCoverUrl;
      if (cover != null && cover.isNotEmpty) {
        return ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: Image.network(
            cover,
            width: 50,
            height: 50,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => _fallbackArt(),
          ),
        );
      }
      return _fallbackArt();
    }

    if (reward.type == ChristmasGiftType.customTheme) {
      final preset = reward.themePreset ?? AppTheme.activePresetNotifier.value;
      final accent = AppTheme.presetColors(preset).accent;
      return Container(
        width: 50,
        height: 50,
        decoration: BoxDecoration(
          color: const Color(0xFF1D1D22),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Center(
          child: Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              color: accent,
              shape: BoxShape.circle,
            ),
          ),
        ),
      );
    }

    return Container(
      width: 50,
      height: 50,
      decoration: BoxDecoration(
        color: const Color(0xFF1D1D22),
        borderRadius: BorderRadius.circular(10),
      ),
      child: const Icon(
        Icons.graphic_eq_rounded,
        color: Colors.white,
        size: 24,
      ),
    );
  }

  Widget _fallbackArt() {
    return Container(
      width: 50,
      height: 50,
      decoration: BoxDecoration(
        color: const Color(0xFF1D1D22),
        borderRadius: BorderRadius.circular(10),
      ),
      child: const Icon(Icons.music_note_rounded, color: Colors.white70, size: 22),
    );
  }
}
