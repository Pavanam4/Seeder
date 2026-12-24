import 'package:flutter/material.dart';
import '../services/seasonal_theme_service.dart';

/// Full-bleed editorial Christmas illustration pinned cleanly to the bottom edge
/// of Library & Search whenever the seasonal Christmas theme is active.
class ChristmasBottomArtwork extends StatelessWidget {
  final double topSpacing;

  const ChristmasBottomArtwork({
    super.key,
    this.topSpacing = 18,
  });

  @override
  Widget build(BuildContext context) {
    final isLandscape = MediaQuery.of(context).orientation == Orientation.landscape;
    return ValueListenableBuilder<bool>(
      valueListenable: SeasonalThemeService().christmasActiveNotifier,
      builder: (_, active, __) {
        if (!active) return const SizedBox.shrink();
        return Padding(
          padding: EdgeInsets.only(top: topSpacing),
          child: Align(
            alignment: Alignment.bottomCenter,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: isLandscape ? 460 : double.infinity,
              ),
              child: Image.asset(
                'assets/christmas/christmas_footer.png',
                width: double.infinity,
                fit: BoxFit.fitWidth,
                alignment: Alignment.bottomCenter,
              ),
            ),
          ),
        );
      },
    );
  }
}
