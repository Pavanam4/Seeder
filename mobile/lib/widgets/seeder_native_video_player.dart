import 'dart:async';
import 'dart:convert';
import 'dart:ui';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

class SeederVideoCandidate {
  final String videoUrl;
  final String? audioUrl;
  const SeederVideoCandidate({required this.videoUrl, this.audioUrl});
}

class SeederNativeVideoController extends ChangeNotifier {
  MethodChannel? _channel;
  WebViewController? _webController;
  bool useWebFallback = false;
  bool _webReadyToReveal = false;
  Timer? _webRevealTimer;

  bool isPrepared = false;
  bool isBuffering = true;
  bool isPlaying = false;
  int positionMs = 0;
  int durationMs = 0;
  double speed = 1.0;
  String? errorMessage;

  List<SeederVideoCandidate> _pendingCandidates = const [];
  String? _fallbackYoutubeId;
  bool _pendingMuted = false;
  int _pendingStartMs = 0;
  bool _pendingAutoplay = true;
  bool _pendingCoverCrop = false;
  int Function()? liveSyncPositionMs;
  DateTime _lastDriftSnap = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _prepareWatchdog;

  SeederNativeVideoController({this.liveSyncPositionMs});

  void _attach(int viewId) {
    _channel = MethodChannel('com.seeder.seeder_player/native_video_$viewId');
    _channel!.setMethodCallHandler((call) async {
      if (useWebFallback) return;
      switch (call.method) {
        case 'onPrepared':
          _prepareWatchdog?.cancel();
          final args = (call.arguments as Map?) ?? {};
          durationMs = (args['durationMs'] as num?)?.toInt() ?? durationMs;
          isPrepared = true;
          isBuffering = false;
          errorMessage = null;
          _snapInitialSync();
          notifyListeners();
          break;
        case 'onBuffering':
          isBuffering = (call.arguments as bool?) ?? false;
          notifyListeners();
          break;
        case 'onIsPlayingChanged':
          isPlaying = (call.arguments as bool?) ?? false;
          notifyListeners();
          break;
        case 'onProgress':
          final args = (call.arguments as Map?) ?? {};
          positionMs = (args['positionMs'] as num?)?.toInt() ?? positionMs;
          final d = (args['durationMs'] as num?)?.toInt() ?? 0;
          if (d > 0) durationMs = d;
          isPlaying = (args['isPlaying'] as bool?) ?? isPlaying;
          _maintainAudioVideoSync();
          notifyListeners();
          break;
        case 'onError':
          _prepareWatchdog?.cancel();
          if (_fallbackYoutubeId != null && _fallbackYoutubeId!.length == 11) {
            activateWebFallback(
              youtubeId: _fallbackYoutubeId!,
              muted: _pendingMuted,
              startMs: _pendingStartMs,
              autoplay: _pendingAutoplay,
            );
          } else {
            errorMessage = call.arguments?.toString() ?? 'Video playback failed';
            isBuffering = false;
            notifyListeners();
          }
          break;
        case 'onEnded':
          isPlaying = false;
          isBuffering = false;
          notifyListeners();
          break;
      }
    });

    if (_pendingCandidates.isNotEmpty && !useWebFallback) {
      loadCandidates(
        candidates: _pendingCandidates,
        fallbackYoutubeId: _fallbackYoutubeId,
        muted: _pendingMuted,
        startMs: _pendingStartMs,
        autoplay: _pendingAutoplay,
        coverCrop: _pendingCoverCrop,
      );
    }
  }

  void _snapInitialSync() {
    final targetFn = liveSyncPositionMs;
    if (targetFn == null) return;
    final targetMs = targetFn();
    if (targetMs > 0 && (targetMs - positionMs).abs() > 200) {
      _lastDriftSnap = DateTime.now();
      seekTo(targetMs + 80);
    }
  }

  void _maintainAudioVideoSync() {
    final targetFn = liveSyncPositionMs;
    if (targetFn == null || !isPrepared || isBuffering || !isPlaying) return;
    final targetMs = targetFn();
    if (targetMs <= 0) return;
    final drift = targetMs - positionMs;
    final now = DateTime.now();
    if (drift.abs() > 480) {
      if (now.difference(_lastDriftSnap).inMilliseconds > 1800) {
        _lastDriftSnap = now;
        if ((speed - 1.0).abs() > 0.01) setSpeed(1.0);
        seekTo(targetMs + 90);
      }
      return;
    }
    if (drift > 140) {
      if ((speed - 1.08).abs() > 0.02) setSpeed(1.08);
    } else if (drift < -140) {
      if ((speed - 0.92).abs() > 0.02) setSpeed(0.92);
    } else if ((speed - 1.0).abs() > 0.02) {
      setSpeed(1.0);
    }
  }

  void setError(String message) {
    _prepareWatchdog?.cancel();
    errorMessage = message;
    isBuffering = false;
    notifyListeners();
  }

  void _armWatchdog() {
    _prepareWatchdog?.cancel();
    _prepareWatchdog = Timer(const Duration(seconds: 4), () {
      if (!isPrepared && !useWebFallback) {
        if (_fallbackYoutubeId != null && _fallbackYoutubeId!.length == 11) {
          activateWebFallback(
            youtubeId: _fallbackYoutubeId!,
            muted: _pendingMuted,
            startMs: _pendingStartMs,
            autoplay: _pendingAutoplay,
          );
        } else if (errorMessage == null) {
          errorMessage = 'Stream timed out. Tap Retry or Listen Audio.';
          isBuffering = false;
          notifyListeners();
        }
      }
    });
  }

  Future<void> load({
    required String videoUrl,
    String? audioUrl,
    String? fallbackYoutubeId,
    bool muted = false,
    int startMs = 0,
    bool autoplay = true,
    bool coverCrop = false,
  }) async {
    return loadCandidates(
      candidates: [SeederVideoCandidate(videoUrl: videoUrl, audioUrl: audioUrl)],
      fallbackYoutubeId: fallbackYoutubeId,
      muted: muted,
      startMs: startMs,
      autoplay: autoplay,
      coverCrop: coverCrop,
    );
  }

  Future<void> loadCandidates({
    required List<SeederVideoCandidate> candidates,
    String? fallbackYoutubeId,
    bool muted = false,
    int startMs = 0,
    bool autoplay = true,
    bool coverCrop = false,
  }) async {
    _fallbackYoutubeId = fallbackYoutubeId;
    _pendingCandidates = candidates;
    _pendingMuted = muted;
    _pendingStartMs = startMs;
    _pendingAutoplay = autoplay;
    _pendingCoverCrop = coverCrop;

    if (candidates.isEmpty) {
      if (fallbackYoutubeId != null && fallbackYoutubeId.length == 11) {
        await activateWebFallback(
          youtubeId: fallbackYoutubeId,
          muted: muted,
          startMs: startMs,
          autoplay: autoplay,
        );
      } else {
        setError('Could not resolve video stream.');
      }
      return;
    }

    useWebFallback = false;
    _webRevealTimer?.cancel();
    _webController?.loadRequest(Uri.parse('about:blank')).catchError((_) {});
    _webController = null;
    isPrepared = false;
    isBuffering = true;
    errorMessage = null;
    _armWatchdog();
    notifyListeners();

    final ch = _channel;
    if (ch == null) return;
    try {
      await ch.invokeMethod('loadCandidates', {
        'candidates': candidates
            .map((c) => {'videoUrl': c.videoUrl, 'audioUrl': c.audioUrl ?? ''})
            .toList(),
        'muted': muted,
        'startMs': startMs,
        'autoplay': autoplay,
        'coverCrop': coverCrop,
      });
    } catch (e) {
      _prepareWatchdog?.cancel();
      if (fallbackYoutubeId != null && fallbackYoutubeId.length == 11) {
        await activateWebFallback(
          youtubeId: fallbackYoutubeId,
          muted: muted,
          startMs: startMs,
          autoplay: autoplay,
        );
      } else {
        setError(e.toString());
      }
    }
  }

  Future<void> activateWebFallback({
    required String youtubeId,
    bool muted = false,
    int startMs = 0,
    bool autoplay = true,
  }) async {
    _prepareWatchdog?.cancel();
    _webRevealTimer?.cancel();
    useWebFallback = true;
    _webReadyToReveal = false;
    _pendingMuted = muted;
    _pendingStartMs = startMs;
    _pendingAutoplay = autoplay;
    isPrepared = false;
    isBuffering = true;
    errorMessage = null;

    final startSec = (startMs ~/ 1000).clamp(0, 86400);
    const appOrigin = 'https://seeder.play/';
    final embedUri = Uri.parse(
      'https://www.youtube-nocookie.com/embed/$youtubeId'
      '?autoplay=${autoplay ? 1 : 0}'
      '&mute=${muted ? 1 : 0}'
      '&controls=0'
      '&disablekb=1'
      '&fs=0'
      '&rel=0'
      '&modestbranding=1'
      '&playsinline=1'
      '&iv_load_policy=3'
      '&enablejsapi=1'
      '&start=$startSec',
    );

    final injectJs = '''
      (function() {
        try {
          if (!document.getElementById('seeder-clean-css')) {
            var st = document.createElement('style');
            st.id = 'seeder-clean-css';
            st.textContent = `
              html, body { margin: 0 !important; padding: 0 !important; background: #000 !important; overflow: hidden !important; }
              .ytp-chrome-top, .ytp-chrome-bottom, .ytp-gradient-top, .ytp-gradient-bottom,
              .ytp-watermark, .ytp-pause-overlay, .ytp-pause-overlay-container,
              .ytp-ce-element, .ytp-cards-teaser, .ytp-endscreen-content,
              .ytp-large-play-button, .ytp-cued-thumbnail-overlay, .ytp-bezel,
              .ytp-bezel-text-wrapper, .ytp-impression-link, .ytp-copylink-button,
              .ytp-share-button, .ytp-watch-later-button, .ytp-overflow-button,
              .ytp-title, .ytp-title-channel, .ytp-title-text, .ytp-show-cards-title,
              .ytp-spinner, .ytm-autonav-bar, .ytp-mobile-a11y-hidden-seek-button,
              [class*="ytp-pause"], [class*="ytp-ce-"], [class*="watermark"],
              [class*="copylink"], [class*="share-button"], a[href*="youtube.com"] {
                display: none !important;
                opacity: 0 !important;
                visibility: hidden !important;
                pointer-events: none !important;
                width: 0 !important;
                height: 0 !important;
              }
              #player, #movie_player, .html5-video-player, .html5-video-container {
                width: 100vw !important;
                height: 100vh !important;
                background: #000 !important;
              }
              video.html5-main-video, video {
                position: fixed !important;
                inset: 0 !important;
                width: 100% !important;
                height: 100% !important;
                left: 0 !important;
                top: 0 !important;
                object-fit: ${_pendingCoverCrop ? 'cover' : 'contain'} !important;
                background: #000 !important;
              }
            `;
            (document.head || document.documentElement).appendChild(st);
          }
          if (window.__seederBridgeInstalled) return;
          window.__seederBridgeInstalled = true;
          var wantPlay = ${autoplay ? 'true' : 'false'};
          var wantMuted = ${muted ? 'true' : 'false'};
          var startSec = $startSec;
          var didInitialSeek = false;
          function getVideo() { return document.querySelector('video'); }
          function getPlayer() { return document.getElementById('movie_player'); }
          function postBridge(obj) {
            try {
              if (window.SeederVideoBridge) {
                SeederVideoBridge.postMessage(JSON.stringify(obj));
              }
            } catch (_) {}
          }
          window.seederCmd = function(func, args) {
            var v = getVideo();
            var p = getPlayer();
            if (func === 'playVideo') {
              wantPlay = true;
              if (v) { try { v.play().catch(function(){}); } catch (_) {} }
              if (p && typeof p.playVideo === 'function') { try { p.playVideo(); } catch (_) {} }
            } else if (func === 'pauseVideo') {
              wantPlay = false;
              if (v) { try { v.pause(); } catch (_) {} }
              if (p && typeof p.pauseVideo === 'function') { try { p.pauseVideo(); } catch (_) {} }
            } else if (func === 'mute') {
              wantMuted = true;
              if (v) v.muted = true;
              if (p && typeof p.mute === 'function') { try { p.mute(); } catch (_) {} }
            } else if (func === 'unMute') {
              wantMuted = false;
              if (v) { v.muted = false; v.volume = 1.0; }
              if (p && typeof p.unMute === 'function') { try { p.unMute(); } catch (_) {} }
            } else if (func === 'setPlaybackRate') {
              var r = (args && args[0]) || 1;
              if (v) v.playbackRate = r;
              if (p && typeof p.setPlaybackRate === 'function') { try { p.setPlaybackRate(r); } catch (_) {} }
            }
          };
          window.seederSeek = function(sec) {
            var v = getVideo();
            var p = getPlayer();
            if (v && isFinite(sec)) { try { v.currentTime = sec; } catch (_) {} }
            if (p && typeof p.seekTo === 'function') { try { p.seekTo(sec, true); } catch (_) {} }
          };
          setInterval(function() {
            var v = getVideo();
            var p = getPlayer();
            if (!v) return;
            if (!didInitialSeek && v.readyState >= 1) {
              didInitialSeek = true;
              if (wantMuted) { v.muted = true; } else { v.muted = false; v.volume = 1.0; }
              if (startSec > 0) { try { v.currentTime = startSec; } catch (_) {} }
              if (wantPlay && v.paused) {
                try { v.play().catch(function(){}); } catch (_) {}
                var bigPlay = document.querySelector('.ytp-large-play-button');
                if (bigPlay) { try { bigPlay.click(); } catch (_) {} }
              }
            }
            var dur = (v.duration && isFinite(v.duration)) ? v.duration : (p && p.getDuration ? p.getDuration() : 0);
            var cur = v.currentTime || 0;
            var st = v.ended ? 0 : (!v.paused && v.readyState >= 2 && v.videoWidth > 0 ? 1 : (v.readyState < 3 && wantPlay ? 3 : 2));
            postBridge({
              type: 'tick',
              state: st,
              posMs: Math.round(cur * 1000),
              durMs: Math.round((dur || 0) * 1000)
            });
          }, 350);
        } catch (_) {}
      })();
    ''';

    late final WebViewController wc;
    wc = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..setUserAgent(
        'Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/128.0.0.0 Mobile Safari/537.36',
      )
      ..addJavaScriptChannel(
        'SeederVideoBridge',
        onMessageReceived: (msg) => _handleWebBridgeMessage(msg.message),
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (progress) {
            if (progress >= 45) {
              wc.runJavaScript(injectJs).catchError((_) {});
            }
          },
          onPageFinished: (_) {
            wc.runJavaScript(injectJs).catchError((_) {});
          },
          onNavigationRequest: (req) {
            final uri = Uri.tryParse(req.url);
            final host = uri?.host.toLowerCase() ?? '';
            final path = uri?.path ?? '';
            final isEmbed = uri != null &&
                uri.scheme.toLowerCase() == 'https' &&
                (host.endsWith('youtube.com') || host.endsWith('youtube-nocookie.com')) &&
                path.startsWith('/embed/');
            if (isEmbed || req.url == 'about:blank') {
              return NavigationDecision.navigate;
            }
            return NavigationDecision.prevent;
          },
        ),
      );

    if (wc.platform is AndroidWebViewController) {
      await (wc.platform as AndroidWebViewController)
          .setMediaPlaybackRequiresUserGesture(false);
    }

    await wc.loadRequest(embedUri, headers: const {'Referer': appOrigin});
    _webController = wc;
    notifyListeners();
  }

  void _handleWebBridgeMessage(String raw) {
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final type = map['type']?.toString() ?? '';
      final dur = (map['durMs'] as num?)?.toInt() ?? 0;
      if (dur > 0) durationMs = dur;

      if (type == 'ready') {
        // Fallback reveal safety if playing state fires slightly after ready
        notifyListeners();
      } else if (type == 'state' || type == 'tick') {
        final state = (map['state'] as num?)?.toInt() ?? -1;
        final pos = (map['posMs'] as num?)?.toInt() ?? 0;
        positionMs = pos;
        isPlaying = state == 1;
        isBuffering = state == 3 || state == -1;

        if (state == 1 && !_webReadyToReveal) {
          _webRevealTimer ??= Timer(const Duration(milliseconds: 900), () {
            _webReadyToReveal = true;
            isPrepared = true;
            isBuffering = false;
            _snapInitialSync();
            notifyListeners();
          });
        } else if (state == 1 && _webReadyToReveal) {
          isPrepared = true;
          isBuffering = false;
          if (type == 'tick') _maintainAudioVideoSync();
        }
        notifyListeners();
      } else if (type == 'error') {
        _webRevealTimer?.cancel();
        errorMessage = 'Stream unavailable right now.';
        isBuffering = false;
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> play() async {
    _pendingAutoplay = true;
    if (useWebFallback) {
      isPlaying = true;
      notifyListeners();
      await _webController?.runJavaScript("seederCmd('playVideo');").catchError((_) {});
      return;
    }
    try {
      await _channel?.invokeMethod('play');
    } catch (_) {}
  }

  Future<void> pause() async {
    _pendingAutoplay = false;
    if (useWebFallback) {
      isPlaying = false;
      notifyListeners();
      await _webController?.runJavaScript("seederCmd('pauseVideo');").catchError((_) {});
      return;
    }
    try {
      await _channel?.invokeMethod('pause');
    } catch (_) {}
  }

  Future<void> seekTo(int ms) async {
    final target = ms.clamp(0, durationMs > 0 ? durationMs : 1 << 30);
    positionMs = target;
    notifyListeners();
    if (useWebFallback) {
      await _webController
          ?.runJavaScript('seederSeek(${(target / 1000).toStringAsFixed(1)});')
          .catchError((_) {});
      return;
    }
    try {
      await _channel?.invokeMethod('seekTo', {'positionMs': target});
    } catch (_) {}
  }

  Future<void> setSpeed(double nextSpeed) async {
    speed = nextSpeed;
    notifyListeners();
    if (useWebFallback) {
      await _webController
          ?.runJavaScript("seederCmd('setPlaybackRate', [$nextSpeed]);")
          .catchError((_) {});
      return;
    }
    try {
      await _channel?.invokeMethod('setSpeed', {'speed': nextSpeed});
    } catch (_) {}
  }

  Future<void> setMuted(bool muted) async {
    _pendingMuted = muted;
    if (useWebFallback) {
      await _webController
          ?.runJavaScript(muted ? "seederCmd('mute');" : "seederCmd('unMute');")
          .catchError((_) {});
      return;
    }
    try {
      await _channel?.invokeMethod('setMuted', {'muted': muted});
    } catch (_) {}
  }

  @override
  void dispose() {
    _prepareWatchdog?.cancel();
    _webRevealTimer?.cancel();
    _webController?.loadRequest(Uri.parse('about:blank')).catchError((_) {});
    _webController = null;
    _channel?.setMethodCallHandler(null);
    _channel = null;
    super.dispose();
  }
}

class SeederNativeVideoPlayer extends StatefulWidget {
  final SeederNativeVideoController controller;
  final String? posterUrl;
  final bool showBuiltInControls;
  final bool coverCrop;
  final VoidCallback? onToggleFullscreen;
  final bool isFullscreen;
  final VoidCallback? onRetry;
  final VoidCallback? onListenAudio;

  const SeederNativeVideoPlayer({
    super.key,
    required this.controller,
    this.posterUrl,
    this.showBuiltInControls = false,
    this.coverCrop = false,
    this.onToggleFullscreen,
    this.isFullscreen = false,
    this.onRetry,
    this.onListenAudio,
  });

  @override
  State<SeederNativeVideoPlayer> createState() => _SeederNativeVideoPlayerState();
}

class _SeederNativeVideoPlayerState extends State<SeederNativeVideoPlayer> {
  static const String _viewType = 'com.seeder.seeder_player/native_video';
  bool _controlsVisible = true;
  Timer? _hideTimer;
  double? _scrubValueMs;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onControllerTick);
    _resetHideTimer();
  }

  @override
  void didUpdateWidget(covariant SeederNativeVideoPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerTick);
      widget.controller.addListener(_onControllerTick);
    }
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    widget.controller.removeListener(_onControllerTick);
    super.dispose();
  }

  void _onControllerTick() {
    if (mounted) setState(() {});
  }

  void _resetHideTimer() {
    _hideTimer?.cancel();
    if (!widget.showBuiltInControls) return;
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && widget.controller.isPlaying && _scrubValueMs == null) {
        setState(() => _controlsVisible = false);
      }
    });
  }

  void _toggleControls() {
    if (!widget.showBuiltInControls) return;
    setState(() => _controlsVisible = !_controlsVisible);
    if (_controlsVisible) _resetHideTimer();
  }

  String _fmtMs(int ms) {
    final totalSecs = (ms ~/ 1000).clamp(0, 86400);
    final hrs = totalSecs ~/ 3600;
    final mins = (totalSecs % 3600) ~/ 60;
    final secs = totalSecs % 60;
    if (hrs > 0) {
      return '$hrs:${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
    }
    return '$mins:${secs.toString().padLeft(2, '0')}';
  }

  void _cycleSpeed() {
    const speeds = [1.0, 1.25, 1.5, 2.0];
    final current = widget.controller.speed;
    final idx = speeds.indexWhere((s) => (s - current).abs() < 0.05);
    final next = speeds[(idx + 1) % speeds.length];
    widget.controller.setSpeed(next);
    _resetHideTimer();
  }

  Widget _buildNativeSurface() {
    if (widget.controller.useWebFallback && widget.controller._webController != null) {
      return IgnorePointer(
        child: WebViewWidget(controller: widget.controller._webController!),
      );
    }
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const SizedBox.shrink();
    }
    return PlatformViewLink(
      viewType: _viewType,
      surfaceFactory: (context, controller) {
        return AndroidViewSurface(
          controller: controller as AndroidViewController,
          gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{},
          hitTestBehavior: PlatformViewHitTestBehavior.transparent,
        );
      },
      onCreatePlatformView: (params) {
        return PlatformViewsService.initExpensiveAndroidView(
          id: params.id,
          viewType: _viewType,
          layoutDirection: TextDirection.ltr,
          creationParams: {'coverCrop': widget.coverCrop},
          creationParamsCodec: const StandardMessageCodec(),
          onFocus: () => params.onFocusChanged(true),
        )
          ..addOnPlatformViewCreatedListener((id) {
            params.onPlatformViewCreated(id);
            widget.controller._attach(id);
          })
          ..create();
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    final showPoster = !ctrl.isPrepared;
    final hideWebPauseOverlay = ctrl.useWebFallback && ctrl.isPrepared && !ctrl.isPlaying;
    final showControlsNow = widget.showBuiltInControls && !showPoster && (_controlsVisible || hideWebPauseOverlay);
    final durationMs = ctrl.durationMs > 0 ? ctrl.durationMs.toDouble() : 1.0;
    final currentMs = (_scrubValueMs ?? ctrl.positionMs.toDouble()).clamp(0.0, durationMs);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _toggleControls,
      onDoubleTapDown: widget.showBuiltInControls
          ? (details) {
              final width = context.size?.width ?? 300;
              final forward = details.localPosition.dx > width / 2;
              final delta = forward ? 10000 : -10000;
              ctrl.seekTo(ctrl.positionMs + delta);
              setState(() => _controlsVisible = true);
              _resetHideTimer();
            }
          : null,
      child: Container(
        color: Colors.black,
        child: Stack(
          fit: StackFit.expand,
          children: [
            _buildNativeSurface(),

            // Seeder artwork backdrop while stream initializes (hides YouTube initial overlays)
            IgnorePointer(
              ignoring: !showPoster,
              child: AnimatedOpacity(
                opacity: showPoster ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 280),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (widget.posterUrl != null && widget.posterUrl!.isNotEmpty)
                      CachedNetworkImage(
                        imageUrl: widget.posterUrl!,
                        fit: BoxFit.cover,
                      ),
                    BackdropFilter(
                      filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                      child: Container(color: Colors.black.withValues(alpha: 0.52)),
                    ),
                    Center(
                      child: ctrl.errorMessage != null
                          ? Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 20),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.videocam_off_rounded, color: Colors.white70, size: 30),
                                  const SizedBox(height: 8),
                                  Text(
                                    ctrl.errorMessage!,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600),
                                  ),
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 10,
                                    alignment: WrapAlignment.center,
                                    children: [
                                      if (widget.onRetry != null)
                                        TextButton(
                                          onPressed: widget.onRetry,
                                          style: TextButton.styleFrom(
                                            backgroundColor: const Color(0xFFFBBF24),
                                            foregroundColor: const Color(0xFF0A0A0C),
                                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                                          ),
                                          child: const Text('Retry', style: TextStyle(fontWeight: FontWeight.w800)),
                                        ),
                                      if (widget.onListenAudio != null)
                                        TextButton(
                                          onPressed: widget.onListenAudio,
                                          style: TextButton.styleFrom(
                                            backgroundColor: Colors.white.withValues(alpha: 0.14),
                                            foregroundColor: Colors.white,
                                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                                          ),
                                          child: const Text('Listen Audio', style: TextStyle(fontWeight: FontWeight.w700)),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            )
                          : const Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(
                                  width: 24,
                                  height: 24,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.4,
                                    color: Color(0xFFFBBF24),
                                  ),
                                ),
                                SizedBox(height: 10),
                                Text(
                                  'Loading video...',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
            ),

            // When paused in Web fallback, mask YouTube's pause/related shelf behind Seeder's own dark pause veil
            if (hideWebPauseOverlay)
              IgnorePointer(
                child: Container(
                  color: Colors.black.withValues(alpha: 0.78),
                ),
              ),

            // Buffering indicator once video already started
            if (!showPoster && ctrl.isBuffering)
              const IgnorePointer(
                child: Center(
                  child: SizedBox(
                    width: 28,
                    height: 28,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: Color(0xFFFBBF24),
                    ),
                  ),
                ),
              ),

            // Custom Seeder Video Controls (zero YouTube timeline or branding)
            if (widget.showBuiltInControls && !showPoster)
              IgnorePointer(
                ignoring: !showControlsNow,
                child: AnimatedOpacity(
                  opacity: showControlsNow ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 200),
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withValues(alpha: 0.45),
                          Colors.black.withValues(alpha: 0.15),
                          Colors.black.withValues(alpha: 0.78),
                        ],
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        const Spacer(),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            IconButton(
                              icon: const Icon(Icons.replay_10_rounded, color: Colors.white, size: 30),
                              onPressed: () {
                                ctrl.seekTo(ctrl.positionMs - 10000);
                                _resetHideTimer();
                              },
                            ),
                            const SizedBox(width: 22),
                            GestureDetector(
                              onTap: () {
                                if (ctrl.isPlaying) {
                                  ctrl.pause();
                                } else {
                                  ctrl.play();
                                }
                                _resetHideTimer();
                              },
                              child: Container(
                                width: 52,
                                height: 52,
                                decoration: const BoxDecoration(
                                  color: Color(0xFFFBBF24),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  ctrl.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                  color: const Color(0xFF0A0A0C),
                                  size: 32,
                                ),
                              ),
                            ),
                            const SizedBox(width: 22),
                            IconButton(
                              icon: const Icon(Icons.forward_10_rounded, color: Colors.white, size: 30),
                              onPressed: () {
                                ctrl.seekTo(ctrl.positionMs + 10000);
                                _resetHideTimer();
                              },
                            ),
                          ],
                        ),
                        const Spacer(),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(12, 0, 8, 6),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SliderTheme(
                                data: SliderTheme.of(context).copyWith(
                                  trackHeight: 2.8,
                                  thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                                  overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                                  activeTrackColor: const Color(0xFFFBBF24),
                                  inactiveTrackColor: Colors.white.withValues(alpha: 0.24),
                                  thumbColor: const Color(0xFFFBBF24),
                                ),
                                child: Slider(
                                  min: 0.0,
                                  max: durationMs,
                                  value: currentMs,
                                  onChanged: (v) {
                                    setState(() => _scrubValueMs = v);
                                    _hideTimer?.cancel();
                                  },
                                  onChangeEnd: (v) {
                                    setState(() => _scrubValueMs = null);
                                    ctrl.seekTo(v.toInt());
                                    _resetHideTimer();
                                  },
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 6),
                                child: Row(
                                  children: [
                                    Text(
                                      '${_fmtMs(currentMs.toInt())} / ${_fmtMs(durationMs.toInt())}',
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        fontFeatures: [FontFeature.tabularFigures()],
                                      ),
                                    ),
                                    const Spacer(),
                                    GestureDetector(
                                      onTap: _cycleSpeed,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: Colors.white.withValues(alpha: 0.14),
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          '${ctrl.speed == ctrl.speed.roundToDouble() ? ctrl.speed.toInt() : ctrl.speed}x',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ),
                                    if (widget.onToggleFullscreen != null) ...[
                                      const SizedBox(width: 6),
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        icon: Icon(
                                          widget.isFullscreen
                                              ? Icons.fullscreen_exit_rounded
                                              : Icons.fullscreen_rounded,
                                          color: Colors.white,
                                          size: 20,
                                        ),
                                        onPressed: widget.onToggleFullscreen,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
