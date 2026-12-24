import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../models/track.dart';
import '../services/audio_player_handler.dart';
import '../services/music_service.dart';
import '../services/shazam_recognition_service.dart';
import '../theme/app_theme.dart';

enum _FinderMode { tune, lyrics }

Future<void> showMicSongFinderSheet(
  BuildContext context,
  AudioPlayerHandler audioHandler,
) {
  return showModalBottomSheet(
    context: context,
    backgroundColor: const Color(0xFF141316),
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    builder: (ctx) => _MicSongFinderSheet(audioHandler: audioHandler),
  );
}

class _MicSongFinderSheet extends StatefulWidget {
  final AudioPlayerHandler audioHandler;
  const _MicSongFinderSheet({required this.audioHandler});

  @override
  State<_MicSongFinderSheet> createState() => _MicSongFinderSheetState();
}

class _MicSongFinderSheetState extends State<_MicSongFinderSheet>
    with SingleTickerProviderStateMixin {
  static const MethodChannel _micChannel =
      MethodChannel('com.seeder.seeder_player/mic_finder');

  final MusicService _musicService = MusicService();
  final ShazamRecognitionService _shazam = ShazamRecognitionService();
  final TextEditingController _manualController = TextEditingController();
  late final AnimationController _pulseCtrl;

  _FinderMode _mode = _FinderMode.tune;
  bool _isListening = false;
  bool _isSearching = false;
  bool _googleMusicFindAvailable = false;
  double _rmsLevel = 0.0;
  String _heardText = '';
  String _statusText = 'Play a song or tune nearby...';
  ShazamIdentifiedTrack? _identified;
  List<MusicTrack> _matches = [];

  final BytesBuilder _pcmBuffer = BytesBuilder(copy: false);
  bool _probeInFlight = false;
  bool _tuneMatched = false;
  int _nextProbeBytes = 16000 * 2 * 3; // First probe at ~3.0s
  static const int _maxCaptureBytes = 16000 * 2 * 11; // Max ~11.0s
  int _listenGeneration = 0;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);

    _micChannel.setMethodCallHandler(_handleMicCallback);
    _checkGoogleMusicFind();
    _startActiveModeListen();
  }

  @override
  void dispose() {
    _listenGeneration++;
    _micChannel.setMethodCallHandler(null);
    _micChannel.invokeMethod('cancelMicSongListen').catchError((_) {});
    _pulseCtrl.dispose();
    _manualController.dispose();
    super.dispose();
  }

  Future<void> _checkGoogleMusicFind() async {
    try {
      final available =
          await _micChannel.invokeMethod<bool>('isGoogleMusicFindAvailable') ?? false;
      if (mounted) {
        setState(() => _googleMusicFindAvailable = available);
      }
    } catch (_) {}
  }

  Future<dynamic> _handleMicCallback(MethodCall call) async {
    if (!mounted) return null;
    switch (call.method) {
      case 'onMicReady':
        if (_mode == _FinderMode.lyrics) {
          setState(() {
            _isListening = true;
            _statusText = 'Listening... sing lyrics or speak song title';
          });
        }
        break;

      case 'onMicRms':
        final raw = (call.arguments as num?)?.toDouble() ?? 0.0;
        final norm = ((raw + 2.0) / 12.0).clamp(0.0, 1.0);
        setState(() => _rmsLevel = norm);
        break;

      case 'onTunePcm':
        if (_mode != _FinderMode.tune || !_isListening || _tuneMatched) return null;
        final bytes = call.arguments;
        if (bytes is Uint8List && bytes.isNotEmpty) {
          _pcmBuffer.add(bytes);
          _maybeRunTuneProbe();
        }
        break;

      case 'onMicPartial':
        if (_mode == _FinderMode.lyrics) {
          final text = call.arguments?.toString().trim() ?? '';
          if (text.isNotEmpty) {
            setState(() => _heardText = text);
          }
        }
        break;

      case 'onMicEnd':
        if (_mode == _FinderMode.lyrics) {
          setState(() => _isListening = false);
        }
        break;

      case 'onMicFinal':
        if (_mode == _FinderMode.lyrics) {
          final finalText = call.arguments?.toString().trim() ?? '';
          setState(() {
            _isListening = false;
            if (finalText.isNotEmpty) _heardText = finalText;
          });
          if (finalText.isNotEmpty) {
            await _findMatchingSongs(finalText);
          } else {
            setState(() => _statusText = 'Could not hear lyrics. Tap mic or try Identify Tune.');
          }
        }
        break;

      case 'onMicError':
        if (_mode == _FinderMode.lyrics) {
          setState(() {
            _isListening = false;
            _statusText = 'Tap mic to sing lyrics, or use Identify Tune / Google Hum.';
          });
        }
        break;
    }
    return null;
  }

  Future<void> _maybeRunTuneProbe() async {
    if (_probeInFlight || _tuneMatched || !_isListening) return;
    final currentLen = _pcmBuffer.length;
    if (currentLen < _nextProbeBytes) return;

    final gen = _listenGeneration;
    _probeInFlight = true;
    final isFinalWindow = currentLen >= _maxCaptureBytes;

    // Schedule next progressive check (~2.5s intervals)
    _nextProbeBytes = currentLen + (16000 * 2 * 2);

    if (mounted) {
      setState(() {
        final sec = (currentLen / (16000 * 2)).floor();
        _statusText = isFinalWindow
            ? 'Analyzing tune fingerprint...'
            : 'Listening to tune (${sec}s)...';
      });
    }

    final snapshot = Uint8List.fromList(_pcmBuffer.toBytes());
    final match = await _shazam.recognizePcm16k(snapshot);
    _probeInFlight = false;

    if (!mounted || gen != _listenGeneration) return;

    if (match != null) {
      _tuneMatched = true;
      HapticFeedback.mediumImpact();
      await _micChannel.invokeMethod('stopTuneCapture').catchError((_) {});
      if (!mounted || gen != _listenGeneration) return;
      setState(() {
        _isListening = false;
        _identified = match;
        _isSearching = true;
        _statusText = 'Matched "${match.title}"';
      });
      await _findMatchingSongs('${match.title} ${match.artist}', identified: match);
      return;
    }

    if (isFinalWindow) {
      await _micChannel.invokeMethod('stopTuneCapture').catchError((_) {});
      if (!mounted || gen != _listenGeneration) return;
      setState(() {
        _isListening = false;
        _statusText = _googleMusicFindAvailable
            ? 'No studio tune matched. If humming, tap Google Music Find below.'
            : 'No match found. Hold closer to audio or switch to Sing / Lyrics.';
      });
    }
  }

  Future<void> _stopCurrentListen() async {
    _listenGeneration++;
    _probeInFlight = false;
    await _micChannel.invokeMethod('cancelMicSongListen').catchError((_) {});
    if (mounted) {
      setState(() => _isListening = false);
    }
  }

  Future<void> _startActiveModeListen() async {
    await _stopCurrentListen();
    if (!mounted) return;

    // Pause active in-app playback so mic hears external music/humming cleanly
    if (widget.audioHandler.playbackState.value.playing) {
      widget.audioHandler.pause();
    }

    final gen = _listenGeneration;
    _pcmBuffer.clear();
    _tuneMatched = false;
    _probeInFlight = false;
    _nextProbeBytes = 16000 * 2 * 3; // First probe at 3s

    setState(() {
      _isListening = true;
      _isSearching = false;
      _matches = [];
      _identified = null;
      _heardText = '';
      _rmsLevel = 0.0;
      _statusText = _mode == _FinderMode.tune
          ? 'Play music or hold close to the sound...'
          : 'Starting microphone for lyrics...';
    });

    try {
      if (_mode == _FinderMode.tune) {
        await _micChannel.invokeMethod('startTuneCapture');
      } else {
        await _micChannel.invokeMethod('startMicSongListen');
      }
    } on PlatformException catch (e) {
      if (!mounted || gen != _listenGeneration) return;
      setState(() {
        _isListening = false;
        _statusText = e.code == 'MIC_PERMISSION_DENIED'
            ? 'Microphone permission needed to listen.'
            : 'Microphone unavailable right now. Type lyrics or title below.';
      });
    } catch (_) {
      if (!mounted || gen != _listenGeneration) return;
      setState(() {
        _isListening = false;
        _statusText = 'Could not start listening. Tap mic to retry.';
      });
    }
  }

  Future<void> _findMatchingSongs(
    String rawQuery, {
    ShazamIdentifiedTrack? identified,
  }) async {
    final q = rawQuery.trim();
    if (q.isEmpty) return;
    setState(() {
      _isSearching = true;
      if (identified == null) {
        _statusText = 'Finding "$q"...';
      }
    });
    try {
      final results = await _musicService.search(q, limit: 8);
      if (!mounted) return;
      setState(() {
        _matches = results;
        _isSearching = false;
        if (identified != null) {
          _statusText = results.isNotEmpty
              ? '${identified.title} — ${identified.artist}'
              : 'Identified "${identified.title}" by ${identified.artist}';
        } else {
          _statusText = results.isEmpty
              ? 'No close matches for "$q"'
              : 'Found ${results.length} matches';
        }
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isSearching = false;
        _statusText = 'Could not search tracks right now.';
      });
    }
  }

  Future<void> _openGoogleMusicFind() async {
    await _stopCurrentListen();
    try {
      final launched = await _micChannel.invokeMethod<bool>('launchGoogleMusicFind') ?? false;
      if (!launched && mounted) {
        setState(() => _statusText = 'Google Music Find is not available on this device.');
      }
    } catch (_) {
      if (mounted) {
        setState(() => _statusText = 'Could not launch Google Music Find.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppTheme.liveAccent(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 12, 20, 20 + bottomInset),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 38,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Song Finder',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, color: AppTheme.textMuted),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 6),

              // Mode Selector: Audio Tune Fingerprinting vs Sing/Speak Lyrics
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: const Color(0xFF0A0A0C),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                ),
                child: Row(
                  children: [
                    _modeTab(
                      label: 'Identify Tune',
                      icon: Icons.graphic_eq_rounded,
                      selected: _mode == _FinderMode.tune,
                      accent: accent,
                      onTap: () {
                        if (_mode == _FinderMode.tune) return;
                        setState(() => _mode = _FinderMode.tune);
                        _startActiveModeListen();
                      },
                    ),
                    _modeTab(
                      label: 'Sing / Lyrics',
                      icon: Icons.mic_rounded,
                      selected: _mode == _FinderMode.lyrics,
                      accent: accent,
                      onTap: () {
                        if (_mode == _FinderMode.lyrics) return;
                        setState(() => _mode = _FinderMode.lyrics);
                        _startActiveModeListen();
                      },
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 20),

              // Interactive Mic Pulse Orb
              GestureDetector(
                onTap: () async {
                  if (_isListening) {
                    if (_mode == _FinderMode.tune && _pcmBuffer.length >= 16000 * 2) {
                      // Trigger immediate check on audio captured so far
                      _nextProbeBytes = _pcmBuffer.length;
                      await _maybeRunTuneProbe();
                      await _stopCurrentListen();
                    } else if (_mode == _FinderMode.lyrics) {
                      await _micChannel.invokeMethod('stopMicSongListen').catchError((_) {});
                    } else {
                      await _stopCurrentListen();
                    }
                  } else {
                    await _startActiveModeListen();
                  }
                },
                child: AnimatedBuilder(
                  animation: _pulseCtrl,
                  builder: (_, __) {
                    final scale = _isListening
                        ? 1.0 + _pulseCtrl.value * 0.08 + _rmsLevel * 0.22
                        : 1.0;
                    return Container(
                      width: 108,
                      height: 108,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: accent.withValues(alpha: _isListening ? 0.18 : 0.10),
                        border: Border.all(
                          color: accent.withValues(alpha: _isListening ? 0.72 : 0.30),
                          width: 2,
                        ),
                      ),
                      child: Transform.scale(
                        scale: scale,
                        child: Container(
                          width: 72,
                          height: 72,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: _isListening ? accent : const Color(0xFF1F1D22),
                          ),
                          child: Icon(
                            _mode == _FinderMode.tune
                                ? Icons.graphic_eq_rounded
                                : (_isListening ? Icons.hearing_rounded : Icons.mic_rounded),
                            size: 34,
                            color: _isListening ? Colors.black : accent,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 12),

              // Live audio waveform bars while listening
              if (_isListening)
                SizedBox(
                  height: 22,
                  child: AnimatedBuilder(
                    animation: _pulseCtrl,
                    builder: (_, __) => Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: List.generate(9, (i) {
                        final wave = sin((_pulseCtrl.value * pi * 2) + i * 0.7).abs();
                        final h = 4.0 + wave * 6.0 + _rmsLevel * 12.0;
                        return Container(
                          width: 3.5,
                          height: h.clamp(4.0, 22.0),
                          margin: const EdgeInsets.symmetric(horizontal: 2.5),
                          decoration: BoxDecoration(
                            color: accent,
                            borderRadius: BorderRadius.circular(99),
                          ),
                        );
                      }),
                    ),
                  ),
                ),

              const SizedBox(height: 10),
              Text(
                _heardText.isNotEmpty ? '"$_heardText"' : _statusText,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: _heardText.isNotEmpty ? Colors.white : AppTheme.textSecondary,
                  fontSize: _heardText.isNotEmpty ? 15 : 12.5,
                  fontWeight: _heardText.isNotEmpty ? FontWeight.w700 : FontWeight.w500,
                ),
              ),

              if (_identified != null) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1D1D22),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
                  ),
                  child: Row(
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: (_identified!.coverArtUrl != null &&
                                _identified!.coverArtUrl!.isNotEmpty)
                            ? CachedNetworkImage(
                                imageUrl: _identified!.coverArtUrl!,
                                width: 46,
                                height: 46,
                                fit: BoxFit.cover,
                              )
                            : Container(
                                width: 46,
                                height: 46,
                                color: AppTheme.surfaceLight,
                                child: Icon(Icons.music_note_rounded, color: accent),
                              ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _identified!.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _identified!.artist,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: AppTheme.textSecondary,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_matches.isNotEmpty)
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: accent,
                            foregroundColor: Colors.black,
                            elevation: 0,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            shape: const StadiumBorder(),
                          ),
                          onPressed: () {
                            Navigator.of(context).pop();
                            widget.audioHandler.playTrack(_matches.first, _matches);
                          },
                          child: const Text(
                            'Play',
                            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5),
                          ),
                        ),
                    ],
                  ),
                ),
              ],

              if (_googleMusicFindAvailable) ...[
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  height: 40,
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: _openGoogleMusicFind,
                    icon: const Icon(Icons.music_note_rounded, size: 17),
                    label: const Text(
                      'Hum a tune with Google Music Find',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ],

              const SizedBox(height: 12),
              // Fallback manual lyrics / song search
              TextField(
                controller: _manualController,
                textInputAction: TextInputAction.search,
                style: const TextStyle(color: Colors.white, fontSize: 13.5),
                onSubmitted: (val) => _findMatchingSongs(val),
                decoration: InputDecoration(
                  hintText: 'Or type lyrics or song name...',
                  hintStyle: const TextStyle(color: AppTheme.textMuted, fontSize: 12.5),
                  filled: true,
                  fillColor: const Color(0xFF0A0A0C),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  suffixIcon: IconButton(
                    icon: Icon(Icons.search_rounded, color: accent),
                    onPressed: () => _findMatchingSongs(_manualController.text),
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: Color(0xFF050507)),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: const BorderSide(color: Color(0xFF050507), width: 1.2),
                  ),
                ),
              ),

              if (_isSearching) ...[
                const SizedBox(height: 18),
                CircularProgressIndicator(color: accent, strokeWidth: 2.4),
              ] else if (_matches.isNotEmpty) ...[
                const SizedBox(height: 14),
                ListView.separated(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _matches.take(5).length,
                  separatorBuilder: (_, __) => const Divider(color: Colors.white10, height: 1),
                  itemBuilder: (_, idx) {
                    final track = _matches[idx];
                    return ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: track.thumbnailUrl.isNotEmpty
                            ? CachedNetworkImage(
                                imageUrl: track.thumbnailUrl,
                                width: 44,
                                height: 44,
                                fit: BoxFit.cover,
                              )
                            : Container(
                                width: 44,
                                height: 44,
                                color: AppTheme.surfaceLight,
                                child: Icon(Icons.music_note_rounded, color: accent),
                              ),
                      ),
                      title: Text(
                        track.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontSize: 13.5,
                        ),
                      ),
                      subtitle: Text(
                        track.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppTheme.textSecondary,
                          fontSize: 11.5,
                        ),
                      ),
                      trailing: Icon(Icons.play_circle_fill_rounded, color: accent, size: 30),
                      onTap: () {
                        Navigator.of(context).pop();
                        widget.audioHandler.playTrack(track, _matches);
                      },
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _modeTab({
    required String label,
    required IconData icon,
    required bool selected,
    required Color accent,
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
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 16,
                color: selected ? Colors.black : Colors.white60,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: selected ? Colors.black : Colors.white70,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
