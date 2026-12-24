import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../models/track.dart';
import '../services/audio_player_handler.dart';
import '../theme/app_theme.dart';

/// Video-first Podcast / Interview player (optimized for Mobile & Car Mode landscape)
class PodcastPlayerSheet extends StatefulWidget {
  final MusicTrack podcast;
  final AudioPlayerHandler audioHandler;

  const PodcastPlayerSheet({
    super.key,
    required this.podcast,
    required this.audioHandler,
  });

  @override
  State<PodcastPlayerSheet> createState() => _PodcastPlayerSheetState();
}

class _PodcastPlayerSheetState extends State<PodcastPlayerSheet>
    with WidgetsBindingObserver {
  late final WebViewController _controller;
  bool _handedOffToBg = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Pause background music so podcast video audio plays cleanly without overlap
    widget.audioHandler.pause();

    final ytId = widget.podcast.id;
    const appOrigin = 'https://seeder.play';
    final html = '''
<!DOCTYPE html>
<html>
<head>
<meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, user-scalable=no">
<meta name="referrer" content="strict-origin-when-cross-origin">
<style>
  html, body { margin: 0; padding: 0; background: #000; width: 100%; height: 100%; overflow: hidden; }
  iframe { width: 100%; height: 100%; border: 0; }
</style>
</head>
<body>
  <iframe
    referrerpolicy="strict-origin-when-cross-origin"
    src="https://www.youtube-nocookie.com/embed/$ytId?autoplay=1&playsinline=1&controls=1&rel=0&modestbranding=1&origin=$appOrigin"
    allow="autoplay; encrypted-media; picture-in-picture; fullscreen"
    allowfullscreen>
  </iframe>
</body>
</html>
''';

    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..setUserAgent(
        'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Mobile Safari/537.36',
      )
      ..loadHtmlString(html, baseUrl: appOrigin);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // When the user leaves/closes the app while watching a podcast, hand off
    // automatically to native AudioPlayerHandler so the podcast keeps playing in BG.
    if ((state == AppLifecycleState.paused || state == AppLifecycleState.hidden) &&
        !_handedOffToBg) {
      _switchToBackgroundAudio(closeSheet: false);
    }
  }

  Future<void> _switchToBackgroundAudio({required bool closeSheet}) async {
    if (_handedOffToBg) {
      if (closeSheet && mounted) Navigator.of(context).pop();
      return;
    }
    if (mounted) {
      setState(() => _handedOffToBg = true);
    } else {
      _handedOffToBg = true;
    }
    await _controller.loadRequest(Uri.parse('about:blank')).catchError((_) {});
    await widget.audioHandler.playTrack(widget.podcast);
    if (closeSheet && mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.loadRequest(Uri.parse('about:blank')).catchError((_) {});
    super.dispose();
  }

  Widget _buildVideoArea() {
    if (_handedOffToBg) {
      return Container(
        color: const Color(0xFF141316),
        child: const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.headphones_rounded, color: AppTheme.accent, size: 42),
              SizedBox(height: 10),
              Text(
                'Playing in background',
                style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w800),
              ),
              SizedBox(height: 4),
              Text(
                'Use your notification or MiniPlayer to control playback',
                style: TextStyle(color: AppTheme.textSecondary, fontSize: 12),
              ),
            ],
          ),
        ),
      );
    }
    return Container(
      color: Colors.black,
      child: WebViewWidget(controller: _controller),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isLandscape = MediaQuery.of(context).orientation == Orientation.landscape;

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: AppTheme.background,
        elevation: 0,
        toolbarHeight: isLandscape ? 42 : 54,
        title: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.podcasts_rounded, color: AppTheme.accent, size: 18),
            SizedBox(width: 8),
            Text(
              'PODCAST',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.4,
                color: Colors.white,
              ),
            ),
          ],
        ),
        iconTheme: const IconThemeData(color: Colors.white),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: TextButton.icon(
              style: TextButton.styleFrom(
                backgroundColor: AppTheme.surfaceLight,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                  side: const BorderSide(color: AppTheme.border),
                ),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              ),
              icon: const Icon(Icons.headphones_rounded, size: 16, color: AppTheme.accent),
              label: const Text(
                'Background',
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
              ),
              onPressed: () => _switchToBackgroundAudio(closeSheet: true),
            ),
          ),
        ],
      ),
      body: isLandscape
          ? Row(
              children: [
                Expanded(
                  flex: 7,
                  child: _buildVideoArea(),
                ),
                Expanded(
                  flex: 3,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          widget.podcast.title,
                          maxLines: 4,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          widget.podcast.artist,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13, color: AppTheme.textSecondary),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          widget.podcast.duration,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppTheme.accent,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AspectRatio(
                  aspectRatio: 16 / 9,
                  child: _buildVideoArea(),
                ),
                Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.podcast.title,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              widget.podcast.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 13.5, color: AppTheme.textSecondary),
                            ),
                          ),
                          Text(
                            widget.podcast.duration,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.accent,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
