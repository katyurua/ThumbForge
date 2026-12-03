import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import '../models/video_item.dart';
import 'app_logger.dart';
import 'cpu_affinity.dart';

class CancellationToken {
  bool _cancelled = false;
  final List<Process> _activeProcesses = [];

  bool get isCancelled => _cancelled;

  void attach(Process p) {
    if (_cancelled) {
      p.kill();
    } else {
      _activeProcesses.add(p);
    }
  }

  void detach(Process p) {
    _activeProcesses.remove(p);
  }

  void cancel() {
    _cancelled = true;
    for (final p in List<Process>.from(_activeProcesses)) {
      try {
        p.kill();
      } catch (_) {}
    }
    _activeProcesses.clear();
  }
}

class ExtractionResult {
  const ExtractionResult({
    required this.frames,
    required this.backend,
  });

  final List<ExtractedFrame> frames;
  final DecoderBackend backend;
}

class ThumbnailExtractor {
  ThumbnailExtractor._();

  static Future<VideoMetadata> probeVideo(
    String ffprobePath,
    String videoPath,
  ) async {
    final file = File(videoPath);
    final fileSize = await file.length();

    final result = await Process.run(ffprobePath, [
      '-v',
      'quiet',
      '-print_format',
      'json',
      '-show_format',
      '-show_streams',
      '-select_streams',
      'v:0',
      videoPath,
    ]);

    if (result.exitCode != 0) {
      AppLogger.error('ffprobe failed for $videoPath: ${result.stderr}');
      throw Exception('ffprobe 读取失败: ${result.stderr}');
    }

    final jsonMap = jsonDecode(result.stdout as String) as Map<String, dynamic>;
    final format = jsonMap['format'] as Map<String, dynamic>? ?? {};
    final streams = (jsonMap['streams'] as List<dynamic>? ?? [])
        .whereType<Map<String, dynamic>>()
        .toList();

    final stream = streams.isNotEmpty ? streams.first : <String, dynamic>{};

    double duration =
        double.tryParse(format['duration']?.toString() ?? '') ??
            double.tryParse(stream['duration']?.toString() ?? '') ??
            0.0;
    if (duration <= 0) duration = 1.0;

    final width = (stream['width'] as num?)?.toInt() ?? 1920;
    final height = (stream['height'] as num?)?.toInt() ?? 1080;
    final codec = (stream['codec_name'] as String? ?? 'unknown').toUpperCase();
    final bitRate = int.tryParse(format['bit_rate']?.toString() ?? '') ?? 0;

    return VideoMetadata(
      durationSec: duration,
      width: width,
      height: height,
      codec: codec,
      fileSizeBytes: fileSize,
      bitRate: bitRate,
    );
  }

  /// Computes timestamps for either Fast Keyframe Mode or Accurate Interval Mode.
  static List<double> computeTimestamps({
    required double durationSec,
    required int maxGridSlots,
    required bool accurateMode,
    required double intervalSeconds,
  }) {
    if (!accurateMode) {
      return List<double>.generate(maxGridSlots, (i) {
        final raw = durationSec * (i + 0.5) / maxGridSlots;
        return raw.clamp(0.0, math.max(0.0, durationSec - 0.08));
      });
    }

    // Accurate mode: every [intervalSeconds], skipping anything past [maxGridSlots].
    final safeInterval = intervalSeconds.clamp(0.5, 3600.0);
    final timestamps = <double>[];
    for (int i = 0; i < maxGridSlots; i++) {
      final t = i * safeInterval;
      if (t >= durationSec - 0.05 && i > 0) break;
      timestamps.add(t.clamp(0.0, math.max(0.0, durationSec - 0.05)));
    }
    return timestamps;
  }

  static Future<ExtractionResult> extractFrames({
    required String ffmpegPath,
    required String videoPath,
    required VideoMetadata metadata,
    required int maxGridSlots,
    required int tileWidth,
    required bool accurateMode,
    required double intervalSeconds,
    CancellationToken? token,
  }) async {
    final timestamps = computeTimestamps(
      durationSec: metadata.durationSec,
      maxGridSlots: maxGridSlots,
      accurateMode: accurateMode,
      intervalSeconds: intervalSeconds,
    );

    if (timestamps.isEmpty) {
      return const ExtractionResult(
        frames: [],
        backend: DecoderBackend.keyframeFast,
      );
    }

    if (!accurateMode) {
      final frames = await _extractBatch(
        ffmpegPath: ffmpegPath,
        videoPath: videoPath,
        timestamps: timestamps,
        tileWidth: tileWidth,
        accurateSeek: false,
        hwaccel: null,
        token: token,
      );
      return ExtractionResult(
        frames: frames,
        backend: DecoderBackend.keyframeFast,
      );
    }

    // Accurate mode: probe priority GPU Decode -> GPU Accel -> CPU Decode
    final firstTs = timestamps.first;
    final probe = await _probeAccurateDecoder(
      ffmpegPath: ffmpegPath,
      videoPath: videoPath,
      timestampSec: firstTs,
      tileWidth: tileWidth,
      token: token,
    );

    if (token?.isCancelled ?? false) {
      probe.firstFrameBytes = null;
      return ExtractionResult(frames: const [], backend: probe.backend);
    }

    final results = List<ExtractedFrame?>.filled(timestamps.length, null);
    if (probe.firstFrameBytes != null) {
      final img0 = await _decodeBmpToUiImage(probe.firstFrameBytes!, token);
      if (img0 != null) {
        results[0] = ExtractedFrame(
          index: 0,
          timestampSec: firstTs,
          image: img0,
        );
      }
    }

    if (timestamps.length > 1) {
      final restTimestamps = timestamps.sublist(1);
      final restFrames = await _extractBatch(
        ffmpegPath: ffmpegPath,
        videoPath: videoPath,
        timestamps: restTimestamps,
        tileWidth: tileWidth,
        accurateSeek: true,
        hwaccel: probe.hwaccelArg,
        startIndex: 1,
        token: token,
      );
      for (final f in restFrames) {
        results[f.index] = f;
      }
    }

    if (token?.isCancelled ?? false) {
      for (final f in results) {
        f?.dispose();
      }
      return ExtractionResult(frames: const [], backend: probe.backend);
    }

    return ExtractionResult(
      frames: results.whereType<ExtractedFrame>().toList(),
      backend: probe.backend,
    );
  }

  static Future<_AccurateProbeResult> _probeAccurateDecoder({
    required String ffmpegPath,
    required String videoPath,
    required double timestampSec,
    required int tileWidth,
    CancellationToken? token,
  }) async {
    final candidates = <(DecoderBackend, String?)>[
      (DecoderBackend.gpuDecode, 'cuda'),
      (DecoderBackend.gpuDecode, 'qsv'),
      (DecoderBackend.gpuAccel, 'd3d11va'),
      (DecoderBackend.gpuAccel, 'dxva2'),
      (DecoderBackend.cpuDecode, null),
    ];

    for (final (backend, hwaccel) in candidates) {
      if (token?.isCancelled ?? false) {
        return _AccurateProbeResult(backend: backend, hwaccelArg: hwaccel);
      }
      final bytes = await _extractSingleFrameBytes(
        ffmpegPath: ffmpegPath,
        videoPath: videoPath,
        timestampSec: timestampSec,
        tileWidth: tileWidth,
        accurateSeek: true,
        hwaccel: hwaccel,
        token: token,
      );
      if (bytes != null && bytes.isNotEmpty) {
        AppLogger.info(
          'Accurate mode selected ${backend.label} (hwaccel=${hwaccel ?? 'cpu'}) for $videoPath',
        );
        return _AccurateProbeResult(
          backend: backend,
          hwaccelArg: hwaccel,
          firstFrameBytes: bytes,
        );
      }
    }

    return _AccurateProbeResult(
      backend: DecoderBackend.cpuDecode,
      hwaccelArg: null,
    );
  }

  static Future<List<ExtractedFrame>> _extractBatch({
    required String ffmpegPath,
    required String videoPath,
    required List<double> timestamps,
    required int tileWidth,
    required bool accurateSeek,
    required String? hwaccel,
    int startIndex = 0,
    CancellationToken? token,
  }) async {
    final count = timestamps.length;
    final results = List<ExtractedFrame?>.filled(count, null);
    final concurrency = CpuAffinity.recommendedConcurrency(count);
    int nextIndex = 0;

    Future<void> worker() async {
      while (true) {
        if (token?.isCancelled ?? false) return;
        final localIdx = nextIndex++;
        if (localIdx >= count) return;

        final ts = timestamps[localIdx];
        Uint8List? bytes = await _extractSingleFrameBytes(
          ffmpegPath: ffmpegPath,
          videoPath: videoPath,
          timestampSec: ts,
          tileWidth: tileWidth,
          accurateSeek: accurateSeek,
          hwaccel: hwaccel,
          token: token,
        );

        // Fallback to CPU decode if hwaccel failed on this specific timestamp
        if ((bytes == null || bytes.isEmpty) &&
            hwaccel != null &&
            !(token?.isCancelled ?? false)) {
          bytes = await _extractSingleFrameBytes(
            ffmpegPath: ffmpegPath,
            videoPath: videoPath,
            timestampSec: ts,
            tileWidth: tileWidth,
            accurateSeek: accurateSeek,
            hwaccel: null,
            token: token,
          );
        }

        if (token?.isCancelled ?? false) return;
        if (bytes != null && bytes.isNotEmpty) {
          final img = await _decodeBmpToUiImage(bytes, token);
          if (img != null) {
            results[localIdx] = ExtractedFrame(
              index: startIndex + localIdx,
              timestampSec: ts,
              image: img,
            );
          }
        }
      }
    }

    await Future.wait(List.generate(concurrency, (_) => worker()));

    if (token?.isCancelled ?? false) {
      for (final f in results) {
        f?.dispose();
      }
      return [];
    }

    return results.whereType<ExtractedFrame>().toList();
  }

  static Future<ui.Image?> _decodeBmpToUiImage(
    Uint8List bytes,
    CancellationToken? token,
  ) async {
    final codec = await ui.instantiateImageCodec(bytes);
    final frameInfo = await codec.getNextFrame();
    codec.dispose();
    if (token?.isCancelled ?? false) {
      frameInfo.image.dispose();
      return null;
    }
    return frameInfo.image;
  }

  static Future<Uint8List?> _extractSingleFrameBytes({
    required String ffmpegPath,
    required String videoPath,
    required double timestampSec,
    required int tileWidth,
    required bool accurateSeek,
    required String? hwaccel,
    CancellationToken? token,
  }) async {
    final args = <String>[
      '-hide_banner',
      '-loglevel',
      'error',
      if (hwaccel != null) ...['-hwaccel', hwaccel],
      if (!accurateSeek) '-noaccurate_seek',
      '-ss',
      timestampSec.toStringAsFixed(3),
      '-i',
      videoPath,
      '-frames:v',
      '1',
      '-an',
      '-sn',
      '-dn',
      '-vf',
      'scale=$tileWidth:-2:flags=fast_bilinear',
      '-f',
      'image2pipe',
      '-vcodec',
      'bmp',
      '-',
    ];

    final process = await Process.start(ffmpegPath, args);
    token?.attach(process);

    final builder = BytesBuilder(copy: false);
    final stdoutDone = process.stdout.forEach(builder.add);
    final stderrDone = process.stderr.drain<void>();

    final exitCode = await process.exitCode;
    await stdoutDone;
    await stderrDone;
    token?.detach(process);

    if ((token?.isCancelled ?? false) || exitCode != 0) {
      return null;
    }
    return builder.takeBytes();
  }
}

class _AccurateProbeResult {
  _AccurateProbeResult({
    required this.backend,
    required this.hwaccelArg,
    this.firstFrameBytes,
  });

  final DecoderBackend backend;
  final String? hwaccelArg;
  Uint8List? firstFrameBytes;
}
