import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/group_jam_service.dart';
import '../theme/app_theme.dart';

/// Designer-crafted brand emblem for Ramp multi-device audio linking.
class RampLogoMark extends StatelessWidget {
  final double size;
  final bool active;
  final Color? color;

  const RampLogoMark({
    super.key,
    this.size = 20,
    this.active = true,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Opacity(
        opacity: active ? 1.0 : 0.65,
        child: Image.asset(
          'assets/branding/ramp_logo.png',
          width: size,
          height: size,
          fit: BoxFit.contain,
          color: color,
          colorBlendMode: color != null ? BlendMode.srcIn : null,
        ),
      ),
    );
  }
}

/// Ultra-slim edge-to-edge flat top strip shown while connected through Ramp.
class RampStatusStrip extends StatelessWidget {
  final EdgeInsetsGeometry margin;

  const RampStatusStrip({
    super.key,
    this.margin = EdgeInsets.zero,
  });

  static String _cleanLabel(String raw) {
    return raw
        .replaceAll('(Host)', '')
        .replaceAll('(Android)', '')
        .replaceAll('(Device)', '')
        .trim();
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.liveAccent(context);
    return ValueListenableBuilder<JamRole>(
      valueListenable: GroupJamService().roleNotifier,
      builder: (_, role, __) {
        if (role == JamRole.none) return const SizedBox.shrink();
        return ValueListenableBuilder<bool>(
          valueListenable: GroupJamService().syncEnabledNotifier,
          builder: (_, enabled, __) => ValueListenableBuilder<List<JamMember>>(
            valueListenable: GroupJamService().membersNotifier,
            builder: (_, members, __) => ValueListenableBuilder<String?>(
              valueListenable: GroupJamService().roomCodeNotifier,
              builder: (_, code, __) {
                String stripText;
                if (role == JamRole.guest) {
                  final host = members.where((m) => m.isHost).firstOrNull;
                  final hostName = host != null && _cleanLabel(host.name).isNotEmpty
                      ? _cleanLabel(host.name)
                      : 'Host';
                  stripText = 'You are connected to $hostName through Ramp';
                } else {
                  final others = members.where((m) => !m.isHost).toList();
                  if (others.isNotEmpty) {
                    final firstGuest = _cleanLabel(others.first.name);
                    final tail = others.length > 1 ? ' +${others.length - 1}' : '';
                    stripText = 'Connected to $firstGuest$tail through Ramp';
                  } else {
                    stripText = 'Ramp ready • Code ${code ?? ''}';
                  }
                }

                return GestureDetector(
                  onTap: () {
                    HapticFeedback.lightImpact();
                    showConnectDevicesSheet(context);
                  },
                  child: Container(
                    width: double.infinity,
                    margin: margin,
                    height: 24,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: enabled
                          ? accent.withValues(alpha: 0.14)
                          : const Color(0xFF141418),
                      border: Border(
                        bottom: BorderSide(
                          color: enabled
                              ? accent.withValues(alpha: 0.35)
                              : Colors.white.withValues(alpha: 0.08),
                          width: 0.8,
                        ),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        RampLogoMark(size: 12, active: enabled),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            stripText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.1,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 14,
                          color: Colors.white.withValues(alpha: 0.65),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}

/// Compact pill/icon button for HomeScreen & NowPlayingTheater showing live
/// Ramp 5-device connection status and opening the Ramp sheet.
class ConnectDevicesButton extends StatelessWidget {
  final bool compact;

  const ConnectDevicesButton({
    super.key,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.liveAccent(context);
    final btnSize = compact ? 32.0 : 34.0;
    return ValueListenableBuilder<JamRole>(
      valueListenable: GroupJamService().roleNotifier,
      builder: (_, role, __) => ValueListenableBuilder<bool>(
        valueListenable: GroupJamService().syncEnabledNotifier,
        builder: (_, enabled, __) {
          final isSynced = role != JamRole.none && enabled;
          return GestureDetector(
            onTap: () {
              HapticFeedback.lightImpact();
              showConnectDevicesSheet(context);
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: btnSize,
              height: btnSize,
              decoration: BoxDecoration(
                color: isSynced
                    ? accent.withValues(alpha: 0.16)
                    : const Color(0xFF161619),
                borderRadius: BorderRadius.circular(11),
                border: Border.all(
                  color: isSynced
                      ? accent.withValues(alpha: 0.65)
                      : Colors.white.withValues(alpha: 0.12),
                ),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  RampLogoMark(size: 16, active: isSynced),
                  if (isSynced)
                    Positioned(
                      right: 4,
                      top: 4,
                      child: Container(
                        width: 5,
                        height: 5,
                        decoration: BoxDecoration(
                          color: accent,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Small free-floating draggable speaker icon on Host when Ramp is active.
/// Drag freely to either left or right screen side (snaps cleanly to edge),
/// and press & hold + slide up or down to adjust synced volume across all devices.
class RampFloatingSpeakerControl extends StatefulWidget {
  const RampFloatingSpeakerControl({super.key});

  @override
  State<RampFloatingSpeakerControl> createState() =>
      _RampFloatingSpeakerControlState();
}

class _RampFloatingSpeakerControlState extends State<RampFloatingSpeakerControl> {
  static double _savedX = -1; // -1 means default snap right
  static double _savedY = -1; // -1 means default lower-middle

  bool _isHolding = false;
  bool _isDragging = false;
  bool _snapRight = true;
  double _holdStartVol = 1.0;

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.liveAccent(context);
    return ValueListenableBuilder<JamRole>(
      valueListenable: GroupJamService().roleNotifier,
      builder: (_, role, __) {
        if (role != JamRole.host) return const SizedBox.shrink();
        return ValueListenableBuilder<bool>(
          valueListenable: GroupJamService().syncEnabledNotifier,
          builder: (_, syncOn, __) {
            if (!syncOn) return const SizedBox.shrink();
            return LayoutBuilder(
              builder: (_, constraints) {
                final w = constraints.maxWidth;
                final h = constraints.maxHeight;
                if (w <= 0 || h <= 0) return const SizedBox.shrink();

                final topMin = MediaQuery.of(context).padding.top + 56;
                final topMax = (h - MediaQuery.of(context).padding.bottom - 190)
                    .clamp(topMin + 40, h - 70);

                if (_savedX < 0) {
                  _savedX = w - 54;
                  _snapRight = true;
                }
                if (_savedY < 0) {
                  _savedY = (topMax - 12).clamp(topMin, topMax);
                }

                final x = _savedX.clamp(12.0, (w - 52.0).clamp(12.0, w));
                final y = _savedY.clamp(topMin, topMax);

                return Material(
                  type: MaterialType.transparency,
                  child: Stack(
                    fit: StackFit.expand,
                    clipBehavior: Clip.none,
                    children: [
                      AnimatedPositioned(
                        duration: _isDragging
                            ? Duration.zero
                            : const Duration(milliseconds: 220),
                        curve: Curves.easeOutCubic,
                        left: x,
                        top: y,
                        child: ValueListenableBuilder<double>(
                          valueListenable: GroupJamService().hostVolumeNotifier,
                          builder: (_, vol, __) {
                            final pct = (vol * 100).round();
                            final icon = vol <= 0.01
                                ? Icons.volume_off_rounded
                                : vol < 0.5
                                    ? Icons.volume_down_rounded
                                    : Icons.volume_up_rounded;

                            return SizedBox(
                              width: 44,
                              child: Stack(
                                clipBehavior: Clip.none,
                                alignment: Alignment.bottomCenter,
                                children: [
                                  if (_isHolding)
                                    Positioned(
                                      bottom: 48,
                                      left: _snapRight ? -2 : 0,
                                      child: Container(
                                        width: 44,
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 10,
                                          horizontal: 6,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFF141418)
                                              .withValues(alpha: 0.96),
                                          borderRadius: BorderRadius.circular(22),
                                          border: Border.all(
                                            color: accent.withValues(alpha: 0.55),
                                          ),
                                          boxShadow: [
                                            BoxShadow(
                                              color: Colors.black
                                                  .withValues(alpha: 0.55),
                                              blurRadius: 16,
                                              offset: const Offset(0, 6),
                                            ),
                                          ],
                                        ),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              '$pct%',
                                              style: TextStyle(
                                                color: accent,
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w800,
                                                decoration: TextDecoration.none,
                                              ),
                                            ),
                                            const SizedBox(height: 8),
                                            SizedBox(
                                              width: 6,
                                              height: 112,
                                              child: ClipRRect(
                                                borderRadius:
                                                    BorderRadius.circular(99),
                                                child: Container(
                                                  color: Colors.white12,
                                                  alignment:
                                                      Alignment.bottomCenter,
                                                  child: FractionallySizedBox(
                                                    heightFactor: vol.clamp(0.0, 1.0),
                                                    widthFactor: 1.0,
                                                    child: Container(
                                                      decoration: BoxDecoration(
                                                        color: accent,
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                                99),
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onPanStart: (_) {
                                      setState(() => _isDragging = true);
                                    },
                                    onPanUpdate: (details) {
                                      setState(() {
                                        _savedX = (_savedX + details.delta.dx)
                                            .clamp(8.0, w - 48.0);
                                        _savedY = (_savedY + details.delta.dy)
                                            .clamp(topMin, topMax);
                                      });
                                    },
                                    onPanEnd: (_) {
                                      setState(() {
                                        _isDragging = false;
                                        _snapRight = (_savedX + 20) >= w / 2;
                                        _savedX = _snapRight ? (w - 54.0) : 12.0;
                                      });
                                    },
                                    onLongPressStart: (_) {
                                      HapticFeedback.mediumImpact();
                                      setState(() {
                                        _isHolding = true;
                                        _holdStartVol = GroupJamService()
                                            .hostVolumeNotifier
                                            .value;
                                      });
                                    },
                                    onLongPressMoveUpdate: (details) {
                                      final delta =
                                          -details.offsetFromOrigin.dy / 130.0;
                                      GroupJamService()
                                          .setHostVolume(_holdStartVol + delta);
                                    },
                                    onLongPressEnd: (_) {
                                      setState(() => _isHolding = false);
                                    },
                                    onLongPressCancel: () {
                                      setState(() => _isHolding = false);
                                    },
                                    child: AnimatedContainer(
                                      duration: const Duration(milliseconds: 160),
                                      width: 40,
                                      height: 40,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF16161B)
                                            .withValues(alpha: 0.94),
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: _isHolding
                                              ? accent
                                              : accent.withValues(alpha: 0.45),
                                          width: _isHolding ? 1.6 : 1.1,
                                        ),
                                        boxShadow: [
                                          BoxShadow(
                                            color: Colors.black
                                                .withValues(alpha: 0.45),
                                            blurRadius: 12,
                                            offset: const Offset(0, 4),
                                          ),
                                        ],
                                      ),
                                      child: Icon(
                                        icon,
                                        size: 19,
                                        color: _isHolding ? accent : Colors.white,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                    ],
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

Future<void> showConnectDevicesSheet(BuildContext context) {
  return showModalBottomSheet(
    context: context,
    backgroundColor: const Color(0xFF121215),
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
    ),
    builder: (_) => const _ConnectDevicesSheet(),
  );
}

class _ConnectDevicesSheet extends StatefulWidget {
  const _ConnectDevicesSheet();

  @override
  State<_ConnectDevicesSheet> createState() => _ConnectDevicesSheetState();
}

class _ConnectDevicesSheetState extends State<_ConnectDevicesSheet> {
  final GroupJamService _jam = GroupJamService();
  final TextEditingController _codeController = TextEditingController();

  bool _isJoinTab = false;
  bool _busy = false;
  String? _errorText;

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _startHost() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _errorText = null;
    });
    final res = await _jam.startHosting();
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!res.success) _errorText = res.error;
    });
  }

  Future<void> _joinHost() async {
    final code = _codeController.text.trim();
    if (code.length < 4) {
      setState(() => _errorText = 'Enter the 6-digit code shown on the host phone.');
      return;
    }
    if (_busy) return;
    setState(() {
      _busy = true;
      _errorText = null;
    });
    final res = await _jam.joinRoom(code);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!res.success) _errorText = res.error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.liveAccent(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 12, 20, 22 + bottomInset),
        child: ValueListenableBuilder<JamRole>(
          valueListenable: _jam.roleNotifier,
          builder: (_, role, __) => ValueListenableBuilder<bool>(
            valueListenable: _jam.syncEnabledNotifier,
            builder: (_, syncOn, __) => ValueListenableBuilder<List<JamMember>>(
              valueListenable: _jam.membersNotifier,
              builder: (_, members, __) => ValueListenableBuilder<String?>(
                valueListenable: _jam.roomCodeNotifier,
                builder: (_, code, __) => SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 38,
                          height: 4,
                          margin: const EdgeInsets.only(bottom: 14),
                          decoration: BoxDecoration(
                            color: Colors.white24,
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: accent.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(11),
                            ),
                            child: Center(
                              child: RampLogoMark(size: 20, color: accent),
                            ),
                          ),
                          const SizedBox(width: 11),
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Ramp',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 17.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.3,
                                  ),
                                ),
                                Text(
                                  'Play together on up to 5 phones',
                                  style: TextStyle(
                                    color: AppTheme.textSecondary,
                                    fontSize: 11.5,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close_rounded, color: AppTheme.textMuted),
                            onPressed: () => Navigator.of(context).pop(),
                          ),
                        ],
                      ),

                      const SizedBox(height: 16),

                      if (role == JamRole.none)
                        _buildDisconnectedBody(accent)
                      else
                        _buildActiveSessionBody(role, syncOn, code ?? '', members, accent),

                      if (_errorText != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          _errorText!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: Color(0xFFF87171),
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDisconnectedBody(Color accent) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: const Color(0xFF0A0A0C),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
          ),
          child: Row(
            children: [
              _tabPill(
                label: 'Share Music',
                selected: !_isJoinTab,
                onTap: () => setState(() {
                  _isJoinTab = false;
                  _errorText = null;
                }),
              ),
              _tabPill(
                label: 'Join Session',
                selected: _isJoinTab,
                onTap: () => setState(() {
                  _isJoinTab = true;
                  _errorText = null;
                }),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (!_isJoinTab)
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: const Color(0xFF18181D),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Listen together in real time',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Connect up to 4 friends (5 phones total) so everyone hears the exact same song together.',
                  style: TextStyle(
                    color: AppTheme.textSecondary,
                    fontSize: 12.5,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: Colors.black,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: _busy ? null : _startHost,
                    icon: _busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.black,
                            ),
                          )
                        : const RampLogoMark(size: 18, color: Colors.black),
                    label: Text(
                      _busy ? 'Starting...' : 'Start Ramp',
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                    ),
                  ),
                ),
              ],
            ),
          )
        else
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: const Color(0xFF18181D),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Enter Ramp Code',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Ask the host for their 6-digit Ramp code to play along.',
                  style: TextStyle(color: AppTheme.textSecondary, fontSize: 12.5),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _codeController,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 6,
                  ),
                  decoration: InputDecoration(
                    counterText: '',
                    hintText: '000000',
                    hintStyle: TextStyle(
                      color: Colors.white.withValues(alpha: 0.2),
                      letterSpacing: 6,
                    ),
                    filled: true,
                    fillColor: const Color(0xFF0A0A0C),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.1)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: accent, width: 1.5),
                    ),
                  ),
                  onSubmitted: (_) => _joinHost(),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  height: 46,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: Colors.black,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: _busy ? null : _joinHost,
                    child: _busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.black,
                            ),
                          )
                        : const Text(
                            'Connect & Sync',
                            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                          ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildActiveSessionBody(
    JamRole role,
    bool syncOn,
    String code,
    List<JamMember> members,
    Color accent,
  ) {
    final isHost = role == JamRole.host;
    final formattedCode =
        code.length == 6 ? '${code.substring(0, 3)} ${code.substring(3)}' : code;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Slim unified top control strip (compact, zero clutter)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: const Color(0xFF18181D),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: syncOn
                  ? accent.withValues(alpha: 0.42)
                  : Colors.white.withValues(alpha: 0.08),
            ),
          ),
          child: Row(
            children: [
              RampLogoMark(size: 16, active: syncOn),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      syncOn ? 'Ramp Active' : 'Ramp Paused',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '${members.length}/5 phones connected',
                      style: const TextStyle(
                        color: AppTheme.textSecondary,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              if (isHost && formattedCode.isNotEmpty) ...[
                GestureDetector(
                  onTap: () {
                    Clipboard.setData(ClipboardData(text: code));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('Ramp code $code copied')),
                    );
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0A0A0C),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.10)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          formattedCode,
                          style: TextStyle(
                            color: accent,
                            fontSize: 13,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 1.4,
                          ),
                        ),
                        const SizedBox(width: 5),
                        const Icon(Icons.copy_rounded, size: 13, color: Colors.white70),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Transform.scale(
                scale: 0.85,
                child: Switch.adaptive(
                  value: syncOn,
                  activeThumbColor: accent,
                  activeTrackColor: accent.withValues(alpha: 0.35),
                  onChanged: (v) => _jam.setSyncEnabled(v),
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 12),

        Text(
          'CONNECTED PHONES (${members.length}/5)',
          style: const TextStyle(
            color: AppTheme.textMuted,
            fontSize: 11,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 8),

        ...List.generate(GroupJamService.maxDevices, (idx) {
          if (idx < members.length) {
            final m = members[idx];
            final cleanName = RampStatusStrip._cleanLabel(m.name);
            return Container(
              margin: const EdgeInsets.only(bottom: 7),
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
              decoration: BoxDecoration(
                color: const Color(0xFF18181D),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: m.isHost
                      ? accent.withValues(alpha: 0.35)
                      : Colors.white.withValues(alpha: 0.07),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: Color(0xFF4ADE80),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      cleanName.isNotEmpty ? cleanName : m.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    m.isHost ? 'Host' : 'Connected',
                    style: TextStyle(
                      color: m.isHost ? accent : const Color(0xFF4ADE80),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (isHost && !m.isHost) ...[
                    const SizedBox(width: 6),
                    GestureDetector(
                      onTap: () => _jam.kickMember(m.id),
                      child: const Icon(
                        Icons.close_rounded,
                        size: 18,
                        color: AppTheme.textMuted,
                      ),
                    ),
                  ],
                ],
              ),
            );
          }

          return Container(
            margin: const EdgeInsets.only(bottom: 7),
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.02),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.phone_android_rounded,
                  size: 15,
                  color: Colors.white.withValues(alpha: 0.25),
                ),
                const SizedBox(width: 10),
                Text(
                  'Open slot ${idx + 1} of 5',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.3),
                    fontSize: 12.5,
                  ),
                ),
              ],
            ),
          );
        }),

        if (!isHost) ...[
          const SizedBox(height: 6),
          ValueListenableBuilder<int>(
            valueListenable: _jam.manualOffsetMsNotifier,
            builder: (_, offsetMs, __) {
              final timingLabel = offsetMs == 0
                  ? 'Balanced'
                  : offsetMs < 0
                      ? 'Earlier ${(offsetMs.abs() / 50).toStringAsFixed(1)}'
                      : 'Later ${(offsetMs / 50).toStringAsFixed(1)}';
              return Container(
                padding: const EdgeInsets.fromLTRB(14, 9, 14, 4),
                decoration: BoxDecoration(
                  color: const Color(0xFF141418),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.tune_rounded, size: 15, color: accent),
                        const SizedBox(width: 7),
                        const Expanded(
                          child: Text(
                            'Audio Timing',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Text(
                          timingLabel,
                          style: TextStyle(
                            color: accent,
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (offsetMs != 0) ...[
                          const SizedBox(width: 8),
                          GestureDetector(
                            onTap: () => _jam.setManualOffsetMs(0),
                            child: const Text(
                              'Reset',
                              style: TextStyle(
                                color: AppTheme.textSecondary,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        activeTrackColor: accent,
                        inactiveTrackColor: Colors.white.withValues(alpha: 0.12),
                        thumbColor: accent,
                        trackHeight: 2.5,
                        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6.5),
                      ),
                      child: Slider(
                        value: offsetMs.toDouble(),
                        min: -300,
                        max: 300,
                        divisions: 120,
                        onChanged: (v) => _jam.setManualOffsetMs((v / 5).round() * 5),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ],

        const SizedBox(height: 10),
        SizedBox(
          height: 44,
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFFF87171),
              side: BorderSide(color: const Color(0xFFEF4444).withValues(alpha: 0.35)),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () async {
              await _jam.leaveSession();
              if (mounted) setState(() {});
            },
            child: Text(
              isHost ? 'End Ramp Session' : 'Disconnect',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ],
    );
  }

  Widget _tabPill({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            color: selected ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: selected ? Colors.black : Colors.white70,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}
