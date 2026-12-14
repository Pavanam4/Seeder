import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Custom music-themed pull-to-refresh wrapper (zero text, zero default spinner).
/// Pulling down smoothly expands 5 glowing equalizer bars that track your finger;
/// releasing past the trigger dances them in a wave while [onRefresh] runs.
class WavePullRefresh extends StatefulWidget {
  final Widget child;
  final Future<void> Function() onRefresh;
  final double triggerDistance;

  const WavePullRefresh({
    super.key,
    required this.child,
    required this.onRefresh,
    this.triggerDistance = 88.0,
  });

  @override
  State<WavePullRefresh> createState() => _WavePullRefreshState();
}

class _WavePullRefreshState extends State<WavePullRefresh>
    with SingleTickerProviderStateMixin {
  late final AnimationController _waveController;
  double _pullOffset = 0.0;
  bool _isRefreshing = false;
  bool _userDragging = false;
  bool _armedForRefresh = false;

  @override
  void initState() {
    super.initState();
    _waveController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
  }

  @override
  void dispose() {
    _waveController.dispose();
    super.dispose();
  }

  Future<void> _triggerRefresh() async {
    if (_isRefreshing) return;
    setState(() {
      _isRefreshing = true;
      _armedForRefresh = false;
      _pullOffset = 58.0;
    });
    _waveController.repeat();
    try {
      await Future.wait([
        widget.onRefresh(),
        Future.delayed(const Duration(milliseconds: 650)),
      ]);
    } finally {
      if (mounted) {
        _waveController.stop();
        setState(() {
          _isRefreshing = false;
          _pullOffset = 0.0;
        });
      }
    }
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (_isRefreshing) return false;

    if (notification is ScrollStartNotification) {
      // Only arm when the user begins a physical finger drag right at the top.
      _userDragging = notification.dragDetails != null && notification.metrics.pixels <= 1.0;
      _armedForRefresh = false;
    } else if (notification is ScrollUpdateNotification) {
      // Ignore ballistic/momentum bounce (dragDetails == null) so normal scrolling never reloads!
      if (notification.dragDetails == null) {
        if (!_armedForRefresh && _pullOffset > 0) {
          setState(() => _pullOffset = 0.0);
        }
        return false;
      }
      if (!_userDragging && notification.metrics.pixels <= 1.0 && (notification.scrollDelta ?? 0) < 0) {
        _userDragging = true;
      }
      final pixels = notification.metrics.pixels;
      if (_userDragging && pixels < 0) {
        final next = (-pixels).clamp(0.0, 120.0);
        _armedForRefresh = next >= widget.triggerDistance;
        if ((next - _pullOffset).abs() > 0.8) {
          setState(() => _pullOffset = next);
        }
      } else if (_pullOffset > 0) {
        _armedForRefresh = false;
        setState(() => _pullOffset = 0.0);
      }
    } else if (notification is OverscrollNotification) {
      if (notification.dragDetails != null && _userDragging && notification.overscroll < 0) {
        final next = (_pullOffset - notification.overscroll * 0.55).clamp(0.0, 120.0);
        _armedForRefresh = next >= widget.triggerDistance;
        if ((next - _pullOffset).abs() > 0.8) {
          setState(() => _pullOffset = next);
        }
      }
    } else if (notification is ScrollEndNotification) {
      final shouldRefresh = _userDragging && _armedForRefresh;
      _userDragging = false;
      _armedForRefresh = false;
      if (shouldRefresh) {
        _triggerRefresh();
      } else if (_pullOffset > 0) {
        setState(() => _pullOffset = 0.0);
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final progress = (_pullOffset / widget.triggerDistance).clamp(0.0, 1.0);
    final headerHeight = _isRefreshing ? 58.0 : (_pullOffset * 0.78).clamp(0.0, 64.0);

    return NotificationListener<ScrollNotification>(
      onNotification: _onScrollNotification,
      child: Column(
        children: [
          AnimatedContainer(
            duration: _isRefreshing
                ? const Duration(milliseconds: 220)
                : (_pullOffset == 0
                    ? const Duration(milliseconds: 280)
                    : Duration.zero),
            curve: Curves.easeOutCubic,
            height: headerHeight,
            width: double.infinity,
            clipBehavior: Clip.hardEdge,
            decoration: const BoxDecoration(),
            child: Center(
              child: Opacity(
                opacity: _isRefreshing ? 1.0 : progress,
                child: AnimatedBuilder(
                  animation: _waveController,
                  builder: (_, __) {
                    const barCount = 5;
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: List.generate(barCount, (i) {
                        final phase = (i / barCount) * math.pi * 2;
                        final double h;
                        if (_isRefreshing) {
                          final wave = (math.sin(_waveController.value * math.pi * 2 + phase) + 1) / 2;
                          h = 8.0 + wave * 20.0;
                        } else {
                          final arch = 1.0 - ((i - 2).abs() / 3.0);
                          h = 5.0 + progress * 20.0 * arch;
                        }
                        return Container(
                          width: 4.5,
                          height: h,
                          margin: const EdgeInsets.symmetric(horizontal: 3),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(999),
                            gradient: const LinearGradient(
                              begin: Alignment.bottomCenter,
                              end: Alignment.topCenter,
                              colors: [
                                Color(0xFF7C3AED),
                                Color(0xFFC4B5FD),
                                Colors.white,
                              ],
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF8B5CF6).withValues(alpha: 0.45),
                                blurRadius: 8,
                              ),
                            ],
                          ),
                        );
                      }),
                    );
                  },
                ),
              ),
            ),
          ),
          Expanded(child: widget.child),
        ],
      ),
    );
  }
}
