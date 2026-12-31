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
    final radius = widget.borderRadius ?? BorderRadius.circular(24);
    final baseFill = widget.fillColor ?? const Color(0xFF17171B);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        color: _focused ? const Color(0xFF1E1E24) : baseFill,
        borderRadius: radius,
        border: Border.all(
          color: _focused
              ? Colors.white.withValues(alpha: 0.16)
              : Colors.white.withValues(alpha: 0.06),
          width: 0.9,
        ),
      ),
      child: TextField(
        controller: widget.controller,
        focusNode: _focusNode,
        autofocus: widget.autofocus,
        textInputAction: TextInputAction.search,
        cursorColor: AppTheme.liveAccent(context),
        onChanged: widget.onChanged,
        onSubmitted: widget.onSubmitted,
        style: TextStyle(
          color: Colors.white,
          fontSize: widget.dense ? 14 : 15,
          fontWeight: FontWeight.w500,
        ),
        decoration: InputDecoration(
          isDense: true,
          hintText: widget.hintText,
          hintStyle: TextStyle(
            color: Colors.white.withValues(alpha: 0.40),
            fontSize: widget.dense ? 13.5 : 14.5,
            fontWeight: FontWeight.w400,
          ),
          prefixIconConstraints: BoxConstraints(
            minWidth: widget.dense ? 38 : 42,
            minHeight: widget.dense ? 36 : 42,
          ),
          prefixIcon: Icon(
            Icons.search_rounded,
            size: widget.dense ? 19 : 20,
            color: _focused ? Colors.white : Colors.white54,
          ),
          suffixIconConstraints: const BoxConstraints(minHeight: 36),
          suffixIcon: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 160),
                child: _hasText
                    ? GestureDetector(
                        key: const ValueKey('clear_btn'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () {
                          widget.controller.clear();
                          widget.onChanged?.call('');
                          widget.onClear?.call();
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                          child: Container(
                            width: 18,
                            height: 18,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.16),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.close_rounded,
                              color: Colors.white,
                              size: 12,
                            ),
                          ),
                        ),
                      )
                    : const SizedBox(key: ValueKey('empty_suffix'), width: 0, height: 0),
              ),
              if (widget.trailingAction != null) widget.trailingAction!,
            ],
          ),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          contentPadding: EdgeInsets.symmetric(
            horizontal: 14,
            vertical: widget.dense ? 9 : 12,
          ),
        ),
      ),
    );
  }
}
