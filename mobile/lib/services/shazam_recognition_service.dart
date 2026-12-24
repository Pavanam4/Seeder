import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'package:http/http.dart' as http;

class ShazamIdentifiedTrack {
  final String trackId;
  final String title;
  final String artist;
  final String? coverArtUrl;

  const ShazamIdentifiedTrack({
    required this.trackId,
    required this.title,
    required this.artist,
    this.coverArtUrl,
  });
}

class ShazamRecognitionService {
  static final ShazamRecognitionService _instance = ShazamRecognitionService._internal();
  factory ShazamRecognitionService() => _instance;
  ShazamRecognitionService._internal();

  static const String _discoveryBase =
      'https://amp.shazam.com/discovery/v5/en-US/US/android/-/tag';

  /// Identifies playing audio from 16kHz 16-bit signed little-endian mono PCM bytes.
  /// Signature generation runs in a background isolate so UI animations stay at 60fps.
  Future<ShazamIdentifiedTrack?> recognizePcm16k(Uint8List pcmBytes) async {
    if (pcmBytes.length < 16000 * 2) return null; // Need >= 1s of audio
    try {
      final copy = Uint8List.fromList(pcmBytes);
      final encoded = await Isolate.run(() => _encodeFromPcm(copy));
      if (encoded.signatureUri.isEmpty) return null;

      final uuid1 = _randomUuidV4();
      final uuid2 = _randomUuidV4();
      final uri = Uri.parse(
        '$_discoveryBase/$uuid1/$uuid2?sync=true&webv3=true&sampling=true&shazamapiversion=v3',
      );

      final res = await http
          .post(
            uri,
            headers: const {
              'Content-Type': 'application/json',
              'User-Agent': 'com.shazam.android/13.25.0-230413 (Android; SDK 33;)',
            },
            body: jsonEncode({
              'signature': {
                'uri': encoded.signatureUri,
                'samplems': encoded.sampleMs,
              },
            }),
          )
          .timeout(const Duration(seconds: 7));

      if (res.statusCode != 200) return null;
      final decoded = jsonDecode(res.body);
      if (decoded is! Map<String, dynamic>) return null;

      final track = decoded['track'];
      if (track is! Map<String, dynamic>) return null;

      final title = (track['title'] ?? '').toString().trim();
      if (title.isEmpty) return null;
      final artist = (track['subtitle'] ?? '').toString().trim();
      final images = track['images'] as Map<String, dynamic>?;
      final cover = (images?['coverarthq'] ?? images?['coverart'])?.toString();

      return ShazamIdentifiedTrack(
        trackId: (track['key'] ?? '').toString(),
        title: title,
        artist: artist,
        coverArtUrl: cover,
      );
    } catch (_) {
      return null;
    }
  }

  static String _randomUuidV4() {
    final rng = Random.secure();
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    bytes[6] = (bytes[6] & 0x0F) | 0x40;
    bytes[8] = (bytes[8] & 0x3F) | 0x80;
    String hex(int v) => v.toRadixString(16).padLeft(2, '0');
    final b = bytes.map(hex).toList();
    return '${b[0]}${b[1]}${b[2]}${b[3]}-${b[4]}${b[5]}-${b[6]}${b[7]}-${b[8]}${b[9]}-${b[10]}${b[11]}${b[12]}${b[13]}${b[14]}${b[15]}';
  }
}

({String signatureUri, int sampleMs}) _encodeFromPcm(Uint8List samples) {
  final evenLen = samples.length - (samples.length % 2);
  if (evenLen < 2048) return (signatureUri: '', sampleMs: 0);

  final byteData = ByteData.sublistView(samples, 0, evenLen);
  final pcm = Int16List(evenLen ~/ 2);
  for (int i = 0; i < pcm.length; i++) {
    pcm[i] = byteData.getInt16(i * 2, Endian.little);
  }

  final sampleMs = ((pcm.length / 16000.0) * 1000).round();
  final uri = _SignatureGeneratorState().process(pcm);
  return (signatureUri: uri, sampleMs: sampleMs);
}

class _Crc32 {
  static final List<int> _table = _generateTable();

  static List<int> _generateTable() {
    final table = List<int>.filled(256, 0);
    for (int i = 0; i < 256; i++) {
      int c = i;
      for (int k = 0; k < 8; k++) {
        c = (c & 1) != 0 ? (0xedb88320 ^ (c >>> 1)) : (c >>> 1);
      }
      table[i] = c;
    }
    return table;
  }

  static int compute(Uint8List bytes, int offset, int length) {
    int crc = 0xffffffff;
    final end = offset + length;
    for (int i = offset; i < end; i++) {
      crc = _table[(crc ^ bytes[i]) & 0xff] ^ (crc >>> 8);
    }
    return crc ^ 0xffffffff;
  }
}

class _FrequencyPeak {
  final int fftPassNumber;
  final int peakMagnitude;
  final int correctedPeakFrequencyBin;

  const _FrequencyPeak({
    required this.fftPassNumber,
    required this.peakMagnitude,
    required this.correctedPeakFrequencyBin,
  });
}

class _SignatureGeneratorState {
  static const int _sampleRate = 16000;
  static const int _fftSize = 2048;
  static const int _fftOutputSize = _fftSize ~/ 2 + 1;
  static const int _maxPeaks = 255;
  static const double _maxTimeSeconds = 12.0;
  static const int _ringBufSize = 256;

  static final Float64List _hanning = Float64List.fromList(
    List.generate(_fftSize, (i) => 0.5 * (1.0 - cos(2.0 * pi * (i + 1) / 2049.0))),
  );

  final Int32List _samplesRing = Int32List(_fftSize);
  int _samplesPos = 0;

  final List<Float64List> _fftOutputs = List.generate(
    _ringBufSize,
    (_) => Float64List(_fftOutputSize),
  );
  int _fftPos = 0;

  final List<Float64List> _spreadFfts = List.generate(
    _ringBufSize,
    (_) => Float64List(_fftOutputSize),
  );
  int _spreadPos = 0;
  int _spreadNumWritten = 0;

  int _numSamples = 0;
  final List<List<_FrequencyPeak>> _bandPeaks = List.generate(4, (_) => []);
  int _totalPeaks = 0;

  String process(Int16List pcm) {
    int offset = 0;
    while (offset + 128 <= pcm.length) {
      final elapsedSec = _numSamples / _sampleRate;
      if (elapsedSec >= _maxTimeSeconds && _totalPeaks >= _maxPeaks) {
        break;
      }

      _numSamples += 128;
      _feedSamples(pcm, offset, 128);
      _doFft();
      _doPeakSpreading();
      if (_spreadNumWritten >= 47) {
        _doPeakRecognition();
      }
      offset += 128;
    }
    return _encodeSignature();
  }

  void _feedSamples(Int16List pcm, int start, int count) {
    for (int k = start; k < start + count; k++) {
      _samplesRing[_samplesPos] = pcm[k];
      _samplesPos = (_samplesPos + 1) % _fftSize;
    }
  }

  void _doFft() {
    final windowed = Float64List(_fftSize);
    for (int i = 0; i < _fftSize; i++) {
      final ringIdx = (_samplesPos + i) % _fftSize;
      windowed[i] = _samplesRing[ringIdx].toDouble() * _hanning[i];
    }
    final result = _computeRfft(windowed);
    _fftOutputs[_fftPos].setAll(0, result);
    _fftPos = (_fftPos + 1) % _ringBufSize;
  }

  void _doPeakSpreading() {
    final lastFftIdx = (_fftPos - 1 + _ringBufSize) % _ringBufSize;
    final spread = Float64List.fromList(_fftOutputs[lastFftIdx]);

    for (int pos = 0; pos < _fftOutputSize - 2; pos++) {
      spread[pos] = max(spread[pos], max(spread[pos + 1], spread[pos + 2]));
    }

    for (int pos = 0; pos < _fftOutputSize; pos++) {
      double maxVal = spread[pos];
      for (final offset in const [-1, -3, -6]) {
        final idx = ((_spreadPos + offset) % _ringBufSize + _ringBufSize) % _ringBufSize;
        final oldVal = _spreadFfts[idx][pos];
        if (oldVal > maxVal) maxVal = oldVal;
        _spreadFfts[idx][pos] = maxVal;
      }
    }

    _spreadFfts[_spreadPos].setAll(0, spread);
    _spreadPos = (_spreadPos + 1) % _ringBufSize;
    _spreadNumWritten++;
  }

  void _doPeakRecognition() {
    final fftMinus46 = _fftOutputs[(_fftPos - 46 + _ringBufSize * 2) % _ringBufSize];
    final spreadMinus49 = _spreadFfts[(_spreadPos - 49 + _ringBufSize * 2) % _ringBufSize];

    const otherOffsets = [-53, -45, 165, 172, 179, 186, 193, 200, 214, 221, 228, 235, 242, 249];
    const neighbors = [-10, -7, -4, -3, 1, 2, 5, 8];

    for (int binPos = 10; binPos < _fftOutputSize - 8; binPos++) {
      final fftVal = fftMinus46[binPos];
      if (fftVal < 1.0 / 64.0 || fftVal < spreadMinus49[binPos]) continue;

      double maxNeighborSpread49 = 0.0;
      for (final neighborOffset in neighbors) {
        final v = spreadMinus49[binPos + neighborOffset];
        if (v > maxNeighborSpread49) maxNeighborSpread49 = v;
      }
      if (fftVal <= maxNeighborSpread49) continue;

      double maxNeighborOther = maxNeighborSpread49;
      for (final otherOffset in otherOffsets) {
        final spreadIdx =
            ((_spreadPos + otherOffset) % _ringBufSize + _ringBufSize) % _ringBufSize;
        final v = _spreadFfts[spreadIdx][binPos - 1];
        if (v > maxNeighborOther) maxNeighborOther = v;
      }
      if (fftVal <= maxNeighborOther) continue;

      final fftNumber = _spreadNumWritten - 46;
      final peakMag = log(max(1.0 / 64.0, fftVal)) * 1477.3 + 6144;
      final peakMagBefore = log(max(1.0 / 64.0, fftMinus46[binPos - 1])) * 1477.3 + 6144;
      final peakMagAfter = log(max(1.0 / 64.0, fftMinus46[binPos + 1])) * 1477.3 + 6144;

      final peakVariation1 = peakMag * 2 - peakMagBefore - peakMagAfter;
      if (peakVariation1 == 0) continue;
      final peakVariation2 = (peakMagAfter - peakMagBefore) * 32 / peakVariation1;

      final correctedBin = binPos * 64.0 + peakVariation2;
      final frequencyHz = correctedBin * (16000.0 / 2.0 / 1024.0 / 64.0);

      final int band;
      if (frequencyHz < 250.0) {
        continue;
      } else if (frequencyHz < 520.0) {
        band = 0;
      } else if (frequencyHz < 1450.0) {
        band = 1;
      } else if (frequencyHz < 3500.0) {
        band = 2;
      } else if (frequencyHz <= 5500.0) {
        band = 3;
      } else {
        continue;
      }

      _bandPeaks[band].add(
        _FrequencyPeak(
          fftPassNumber: fftNumber,
          peakMagnitude: peakMag.toInt(),
          correctedPeakFrequencyBin: correctedBin.toInt(),
        ),
      );
      _totalPeaks++;
    }
  }

  String _encodeSignature() {
    final contentsBuilder = BytesBuilder();

    for (int bandId = 0; bandId < 4; bandId++) {
      final peaks = _bandPeaks[bandId];
      if (peaks.isEmpty) continue;

      final peakBuilder = BytesBuilder();
      int prevFftPassNumber = 0;

      for (final peak in peaks) {
        final diff = peak.fftPassNumber - prevFftPassNumber;
        if (diff >= 255) {
          peakBuilder.addByte(0xFF);
          _writeLe32(peakBuilder, peak.fftPassNumber);
          prevFftPassNumber = peak.fftPassNumber;
        }
        peakBuilder.addByte(peak.fftPassNumber - prevFftPassNumber);
        _writeLe16(peakBuilder, peak.peakMagnitude);
        _writeLe16(peakBuilder, peak.correctedPeakFrequencyBin);
        prevFftPassNumber = peak.fftPassNumber;
      }

      final peakBytes = peakBuilder.toBytes();
      _writeLe32(contentsBuilder, 0x60030040 + bandId);
      _writeLe32(contentsBuilder, peakBytes.length);
      contentsBuilder.add(peakBytes);

      final padBytes = (4 - peakBytes.length % 4) % 4;
      for (int i = 0; i < padBytes; i++) {
        contentsBuilder.addByte(0);
      }
    }

    final contents = contentsBuilder.toBytes();
    final sizeMinusHeader = contents.length + 8;
    final samplesAndOffset = (_numSamples + _sampleRate * 0.24).toInt();

    final headerData = ByteData(48);
    headerData.setInt32(0, 0xcafe2580, Endian.little);
    headerData.setInt32(4, 0, Endian.little);
    headerData.setInt32(8, sizeMinusHeader, Endian.little);
    headerData.setInt32(12, 0x94119c00, Endian.little);
    headerData.setInt32(28, 3 << 27, Endian.little);
    headerData.setInt32(40, samplesAndOffset, Endian.little);
    headerData.setInt32(44, (15 << 19) + 0x40000, Endian.little);

    final fullBuilder = BytesBuilder();
    fullBuilder.add(headerData.buffer.asUint8List());
    _writeLe32(fullBuilder, 0x40000000);
    _writeLe32(fullBuilder, contents.length + 8);
    fullBuilder.add(contents);

    final fullBytes = fullBuilder.toBytes();
    final crcValue = _Crc32.compute(fullBytes, 8, fullBytes.length - 8);
    final crcData = ByteData(4)..setInt32(0, crcValue, Endian.little);
    fullBytes[4] = crcData.getUint8(0);
    fullBytes[5] = crcData.getUint8(1);
    fullBytes[6] = crcData.getUint8(2);
    fullBytes[7] = crcData.getUint8(3);

    return 'data:audio/vnd.shazam.sig;base64,${base64Encode(fullBytes)}';
  }

  void _writeLe32(BytesBuilder builder, int value) {
    builder.addByte(value & 0xFF);
    builder.addByte((value >> 8) & 0xFF);
    builder.addByte((value >> 16) & 0xFF);
    builder.addByte((value >> 24) & 0xFF);
  }

  void _writeLe16(BytesBuilder builder, int value) {
    builder.addByte(value & 0xFF);
    builder.addByte((value >> 8) & 0xFF);
  }

  Float64List _computeRfft(Float64List windowed) {
    final n = windowed.length;
    final re = Float64List.fromList(windowed);
    final im = Float64List(n);

    int j = 0;
    for (int i = 1; i < n; i++) {
      int bit = n >> 1;
      while ((j & bit) != 0) {
        j ^= bit;
        bit >>= 1;
      }
      j ^= bit;
      if (i < j) {
        final tmpRe = re[i];
        re[i] = re[j];
        re[j] = tmpRe;
        final tmpIm = im[i];
        im[i] = im[j];
        im[j] = tmpIm;
      }
    }

    int len = 2;
    while (len <= n) {
      final halfLen = len >> 1;
      final ang = -pi / halfLen;
      final wBaseRe = cos(ang);
      final wBaseIm = sin(ang);
      int i = 0;
      while (i < n) {
        double wRe = 1.0;
        double wIm = 0.0;
        for (int k = 0; k < halfLen; k++) {
          final u = i + k;
          final v = u + halfLen;
          final evenRe = re[u];
          final evenIm = im[u];
          final oddRe = re[v] * wRe - im[v] * wIm;
          final oddIm = re[v] * wIm + im[v] * wRe;
          re[u] = evenRe + oddRe;
          im[u] = evenIm + oddIm;
          re[v] = evenRe - oddRe;
          im[v] = evenIm - oddIm;
          final newWRe = wRe * wBaseRe - wIm * wBaseIm;
          wIm = wRe * wBaseIm + wIm * wBaseRe;
          wRe = newWRe;
        }
        i += len;
      }
      len <<= 1;
    }

    const scaleFactor = 1.0 / (1 << 17);
    const minVal = 1e-10;
    final magnitudes = Float64List(_fftOutputSize);
    for (int idx = 0; idx < _fftOutputSize; idx++) {
      final r = re[idx];
      final img = im[idx];
      final mag = (r * r + img * img) * scaleFactor;
      magnitudes[idx] = mag < minVal ? minVal : mag;
    }
    return magnitudes;
  }
}
