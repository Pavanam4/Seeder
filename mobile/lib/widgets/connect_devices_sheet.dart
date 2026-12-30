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
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    HapticFeedback.lightImpact();
                    showConnectDevicesSheet(context);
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
                        RampLogoMark(
                          size: 12.5,
                          active: enabled,
                          color: Colors.white70,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            stripText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.85),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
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
  final bool borderless;

  const ConnectDevicesButton({
    super.key,
    this.compact = false,
    this.borderless = false,
  });

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.liveAccent(context);
    final btnSize = compact ? 32.0 : 42.0;
    final logoSize = compact ? 16.0 : 20.0;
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
              decoration: borderless
                  ? BoxDecoration(
                      color: isSynced
                          ? accent.withValues(alpha: 0.16)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(99),
                    )
                  : BoxDecoration(
                      color: isSynced
                          ? accent.withValues(alpha: 0.16)
                          : const Color(0xFF161619),
                      borderRadius: BorderRadius.circular(compact ? 11 : 13),
                      border: Border.all(
                        color: isSynced
                            ? accent.withValues(alpha: 0.65)
                            : Colors.white.withValues(alpha: 0.12),
                      ),
                    ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  RampLogoMark(size: logoSize, active: isSynced),
                  if (isSynced)
                    Positioned(
                      right: compact ? 4 : 6,
                      top: compact ? 4 : 6,
                      child: Container(
                        width: 5.5,
                        height: 5.5,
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
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: const Color(0xFF19191B),
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => const RampSettingsScreen(),
  );
}

class RampSettingsScreen extends StatefulWidget {
  const RampSettingsScreen({super.key});

  @override
  State<RampSettingsScreen> createState() => _RampSettingsScreenState();
}

class _RampSettingsScreenState extends State<RampSettingsScreen> {
  final GroupJamService _jam = GroupJamService();
  final TextEditingController _codeController = TextEditingController();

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

    return ValueListenableBuilder<JamRole>(
      valueListenable: _jam.roleNotifier,
      builder: (_, role, __) => ValueListenableBuilder<bool>(
        valueListenable: _jam.syncEnabledNotifier,
        builder: (_, syncOn, __) => ValueListenableBuilder<List<JamMember>>(
          valueListenable: _jam.membersNotifier,
          builder: (_, members, __) => ValueListenableBuilder<String?>(
            valueListenable: _jam.roomCodeNotifier,
            builder: (_, code, __) {
              final isHost = role == JamRole.host;
              final headerSubtitle = role == JamRole.none
                  ? 'Play together on up to 5 phones'
                  : '${members.length}/5 phones connected  •  ${isHost ? 'Hosting' : 'Listening along'}';

              return SafeArea(
                top: false,
                child: Padding(
                  padding: EdgeInsets.only(bottom: bottomInset + 14),
                  child: SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 10),
                        Center(
                          child: Container(
                            width: 36,
                            height: 4,
                            decoration: BoxDecoration(
                              color: Colors.white24,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ),
                        // Compact bottom-sheet header in Settings aesthetic
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 14, 16, 12),
                          child: Row(
                            children: [
                              CircleAvatar(
                                radius: 20,
                                backgroundColor: const Color(0xFF262629),
                                child: RampLogoMark(
                                  size: 18,
                                  active: role != JamRole.none && syncOn,
                                  color: role != JamRole.none && syncOn ? accent : Colors.white70,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      'Ramp',
                                      style: TextStyle(
                                        fontSize: 17,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white,
                                        letterSpacing: -0.2,
                                      ),
                                    ),
                                    const SizedBox(height: 1),
                                    Text(
                                      headerSubtitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 12.5, color: Colors.white54),
                                    ),
                                  ],
                                ),
                              ),
                              if (role != JamRole.none)
                                GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () async {
                                    HapticFeedback.mediumImpact();
                                    await _jam.leaveSession();
                                    if (mounted) setState(() => _errorText = null);
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
                                    child: Text(
                                      isHost ? 'End' : 'Leave',
                                      style: const TextStyle(
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFFF87171),
                                      ),
                                    ),
                                  ),
                                )
                              else
                                IconButton(
                                  icon: const Icon(Icons.close_rounded, color: Colors.white54, size: 20),
                                  onPressed: () => Navigator.of(context).pop(),
                                ),
                            ],
                          ),
                        ),
                        const _RampDivider(),
                        if (role == JamRole.none)
                          ..._buildDisconnectedRows(accent)
                        else
                          ..._buildActiveRows(role, syncOn, code ?? '', members, accent),
                        if (_errorText != null)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                            child: Text(
                              _errorText!,
                              style: const TextStyle(
                                color: Color(0xFFF87171),
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  List<Widget> _buildDisconnectedRows(Color accent) {
    return [
      const _RampSectionLabel('Host Session'),
      InkWell(
        onTap: _busy ? null : _startHost,
        splashColor: Colors.white10,
        highlightColor: Colors.white.withValues(alpha: 0.04),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          child: Row(
            children: [
              const Icon(Icons.wifi_tethering_rounded, color: Colors.white70, size: 21),
              const SizedBox(width: 14),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Start Ramp',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: Colors.white,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Generate a room code for up to 4 friends',
                      style: TextStyle(fontSize: 12.5, color: Colors.white54),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              if (_busy)
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: accent),
                )
              else
                Text(
                  'Start',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: accent,
                  ),
                ),
            ],
          ),
        ),
      ),

      const SizedBox(height: 14),
      const _RampSectionLabel('Join Existing Room'),
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 14),
        child: Row(
          children: [
            const Icon(Icons.pin_outlined, color: Colors.white70, size: 21),
            const SizedBox(width: 14),
            Expanded(
              child: TextField(
                controller: _codeController,
                keyboardType: TextInputType.number,
                maxLength: 6,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 3.5,
                ),
                decoration: InputDecoration(
                  counterText: '',
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 8),
                  hintText: '6-digit code',
                  hintStyle: const TextStyle(
                    color: Colors.white38,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    letterSpacing: 0.2,
                  ),
                  border: UnderlineInputBorder(
                    borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.16)),
                  ),
                  enabledBorder: UnderlineInputBorder(
                    borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.16)),
                  ),
                  focusedBorder: UnderlineInputBorder(
                    borderSide: BorderSide(color: accent, width: 1.4),
                  ),
                ),
                onSubmitted: (_) => _joinHost(),
              ),
            ),
            const SizedBox(width: 14),
            TextButton(
              style: TextButton.styleFrom(
                backgroundColor: accent,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
              ),
              onPressed: _busy ? null : _joinHost,
              child: Text(
                _busy ? '...' : 'Connect',
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _buildActiveRows(
    JamRole role,
    bool syncOn,
    String code,
    List<JamMember> members,
    Color accent,
  ) {
    final isHost = role == JamRole.host;
    final formattedCode =
        code.length == 6 ? '${code.substring(0, 3)} ${code.substring(3)}' : code;
    final remainingSlots = (GroupJamService.maxDevices - members.length).clamp(0, 5);

    return [
      const _RampSectionLabel('Session'),
      InkWell(
        onTap: () => _jam.setSyncEnabled(!syncOn),
        splashColor: Colors.white10,
        highlightColor: Colors.white.withValues(alpha: 0.04),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
          child: Row(
            children: [
              const Icon(Icons.sync_rounded, color: Colors.white70, size: 21),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      syncOn ? 'Sync Active' : 'Sync Paused',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(height: 2),
                    const Text(
                      'Play exact same track & position together',
                      style: TextStyle(fontSize: 12.5, color: Colors.white54),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Switch(
                value: syncOn,
                onChanged: (v) => _jam.setSyncEnabled(v),
                activeThumbColor: Colors.white,
                activeTrackColor: accent,
                inactiveThumbColor: Colors.white,
                inactiveTrackColor: Colors.white.withValues(alpha: 0.22),
                trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ],
          ),
        ),
      ),

      if (isHost && formattedCode.isNotEmpty) ...[
        const _RampDivider(),
        InkWell(
          onTap: () {
            Clipboard.setData(ClipboardData(text: code));
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('Ramp code $code copied')),
            );
          },
          splashColor: Colors.white10,
          highlightColor: Colors.white.withValues(alpha: 0.04),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
            child: Row(
              children: [
                const Icon(Icons.pin_outlined, color: Colors.white70, size: 21),
                const SizedBox(width: 14),
                const Expanded(
                  child: Text(
                    'Room Code',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: Colors.white,
                    ),
                  ),
                ),
                Text(
                  formattedCode,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.5,
                    color: accent,
                  ),
                ),
                const SizedBox(width: 8),
                const Icon(Icons.copy_rounded, size: 15, color: Colors.white54),
              ],
            ),
          ),
        ),
      ],

      if (!isHost) ...[
        const _RampDivider(),
        ValueListenableBuilder<int>(
          valueListenable: _jam.manualOffsetMsNotifier,
          builder: (_, offsetMs, __) {
            final timingLabel = offsetMs == 0
                ? 'Balanced'
                : offsetMs < 0
                    ? 'Earlier ${(offsetMs.abs() / 50).toStringAsFixed(1)}'
                    : 'Later ${(offsetMs / 50).toStringAsFixed(1)}';
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.tune_rounded, color: Colors.white70, size: 21),
                      const SizedBox(width: 14),
                      const Expanded(
                        child: Text(
                          'Audio Timing',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      Text(
                        timingLabel,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: accent,
                        ),
                      ),
                      if (offsetMs != 0) ...[
                        const SizedBox(width: 10),
                        GestureDetector(
                          onTap: () => _jam.setManualOffsetMs(0),
                          child: const Text(
                            'Reset',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Colors.white54,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.only(left: 24),
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 2.8,
                        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                        overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                        activeTrackColor: accent,
                        inactiveTrackColor: Colors.white12,
                        thumbColor: Colors.white,
                      ),
                      child: Slider(
                        value: offsetMs.toDouble(),
                        min: -300,
                        max: 300,
                        divisions: 120,
                        onChanged: (v) => _jam.setManualOffsetMs((v / 5).round() * 5),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ],

      const SizedBox(height: 14),
      _RampSectionLabel('Connected Phones (${members.length}/5)'),

      for (var i = 0; i < members.length; i++) ...[
        if (i > 0) const _RampDivider(),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          child: Row(
            children: [
              Icon(
                Icons.smartphone_rounded,
                size: 20,
                color: members[i].isHost ? accent : Colors.white70,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  RampStatusStrip._cleanLabel(members[i].name).isNotEmpty
                      ? RampStatusStrip._cleanLabel(members[i].name)
                      : members[i].name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    color: Colors.white,
                  ),
                ),
              ),
              Text(
                members[i].isHost ? 'Host' : 'Connected',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: members[i].isHost ? accent : Colors.white54,
                ),
              ),
              if (isHost && !members[i].isHost) ...[
                const SizedBox(width: 10),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _jam.kickMember(members[i].id),
                  child: const Icon(Icons.close_rounded, size: 18, color: Colors.white38),
                ),
              ],
            ],
          ),
        ),
      ],

      if (remainingSlots > 0)
        Padding(
          padding: const EdgeInsets.fromLTRB(54, 6, 20, 4),
          child: Text(
            '$remainingSlots open ${remainingSlots == 1 ? 'slot' : 'slots'} available',
            style: const TextStyle(fontSize: 12, color: Colors.white38),
          ),
        ),
    ];
  }
}

class _RampSectionLabel extends StatelessWidget {
  final String text;
  const _RampSectionLabel(this.text);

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

class _RampDivider extends StatelessWidget {
  const _RampDivider();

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
