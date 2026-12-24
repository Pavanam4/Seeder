import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

/// Animated search bar with dark edge styling, focus elevation/glow,
/// animated search glyph, and animated clear button.
class SmoothSearchBar extends StatefulWidget {
  final TextEditingController controller;
  final String hintText;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final VoidCallback? onClear;
  final bool autofocus;
  final bool dense;
  final Color? fillColor;
  final BorderRadius? borderRadius;
  final Widget? trailingAction;

  const SmoothSearchBar({
    super.key,
    required this.controller,
    required this.hintText,
    this.onChanged,
    this.onSubmitted,
    this.onClear,
    this.autofocus = false,
    this.dense = false,
    this.fillColor,
    this.borderRadius,
    this.trailingAction,
  });

  @override
  State<SmoothSearchBar> createState() => _SmoothSearchBarState();
}

class _SmoothSearchBarState extends State<SmoothSearchBar> {
  final FocusNode _focusNode = FocusNode();
  bool _focused = false;
  bool _hasText = false;

  @override
  void initState() {
    super.initState();
    _hasText = widget.controller.text.isNotEmpty;
    _focusNode.addListener(_onFocusChanged);
    widget.controller.addListener(_onTextChanged);
  }

  void _onFocusChanged() {
    if (mounted && _focused != _focusNode.hasFocus) {
      setState(() => _focused = _focusNode.hasFocus);
    }
  }

  void _onTextChanged() {
    final nowHas = widget.controller.text.isNotEmpty;
    if (mounted && _hasText != nowHas) {
      setState(() => _hasText = nowHas);
    }
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChanged);
    widget.controller.removeListener(_onTextChanged);
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final radius = widget.borderRadius ?? BorderRadius.circular(14);
    final baseFill = widget.fillColor ?? AppTheme.surfaceLight;
    final liveAccent = AppTheme.liveAccent(context);

    return AnimatedScale(
      scale: _focused ? 1.01 : 1.0,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: _focused ? const Color(0xFF19171B) : baseFill,
          borderRadius: radius,
          border: Border.all(
            color: _focused
                ? liveAccent.withValues(alpha: 0.48)
                : const Color(0xFF050507),
            width: _focused ? 1.4 : 1.2,
          ),
          boxShadow: [
            BoxShadow(
              color: _focused
                  ? liveAccent.withValues(alpha: 0.14)
                  : Colors.black.withValues(alpha: 0.25),
              blurRadius: _focused ? 16 : 6,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: TextField(
          controller: widget.controller,
          focusNode: _focusNode,
          autofocus: widget.autofocus,
          textInputAction: TextInputAction.search,
          onChanged: widget.onChanged,
          onSubmitted: widget.onSubmitted,
          style: TextStyle(
            color: Colors.white,
            fontSize: widget.dense ? 13.5 : 14.5,
          ),
          decoration: InputDecoration(
            isDense: widget.dense,
            hintText: widget.hintText,
            hintStyle: const TextStyle(color: AppTheme.textMuted, fontSize: 13.5),
            prefixIcon: AnimatedScale(
              scale: _focused ? 1.12 : 1.0,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutBack,
              child: Icon(
                Icons.search_rounded,
                size: widget.dense ? 20 : 22,
                color: _focused ? liveAccent : liveAccent.withValues(alpha: 0.85),
              ),
            ),
            suffixIcon: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  switchInCurve: Curves.easeOutBack,
                  switchOutCurve: Curves.easeIn,
                  transitionBuilder: (child, anim) => FadeTransition(
                    opacity: anim,
                    child: ScaleTransition(scale: anim, child: child),
                  ),
                  child: _hasText
                      ? IconButton(
                          key: const ValueKey('clear_btn'),
                          icon: const Icon(Icons.close_rounded, color: AppTheme.textMuted, size: 18),
                          onPressed: () {
                            widget.controller.clear();
                            widget.onChanged?.call('');
                            widget.onClear?.call();
                          },
                        )
                      : const SizedBox(key: ValueKey('empty_suffix'), width: 0, height: 0),
                ),
                if (widget.trailingAction != null) widget.trailingAction!,
              ],
            ),
            border: InputBorder.none,
            contentPadding: EdgeInsets.symmetric(
              horizontal: 12,
              vertical: widget.dense ? 9 : 13,
            ),
          ),
        ),
      ),
    );
  }
}
