import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import '../models/video_item.dart';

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

  /// Extracts [count] evenly distributed keyframes at maximum speed using:
  /// 1. Parallel worker pool across CPU cores
  /// 2. `-noaccurate_seek` + `-ss` before `-i` (instant container keyframe seek)
  /// 3. `-vcodec bmp -f image2pipe -` (zero-compression stdout pipe, zero disk I/O)
  static Future<List<ExtractedFrame>> extractKeyframes({
    required String ffmpegPath,
    required String videoPath,
    required VideoMetadata metadata,
    required int count,
    required int tileWidth,
    CancellationToken? token,
  }) async {
    final duration = metadata.durationSec;
    final timestamps = List<double>.generate(count, (i) {
      final raw = duration * (i + 0.5) / count;
      return raw.clamp(0.0, math.max(0.0, duration - 0.08));
    });

    final results = List<ExtractedFrame?>.filled(count, null);
    final concurrency = math.min(
      count,
      math.max(2, Platform.numberOfProcessors),
    );

    int nextIndex = 0;

    Future<void> worker() async {
      while (true) {
        if (token?.isCancelled ?? false) return;
        final idx = nextIndex++;
        if (idx >= count) return;

        final ts = timestamps[idx];
        final bytes = await _extractSingleKeyframeBytes(
          ffmpegPath: ffmpegPath,
          videoPath: videoPath,
          timestampSec: ts,
          tileWidth: tileWidth,
          token: token,
        );

        if (token?.isCancelled ?? false) return;
        if (bytes != null && bytes.isNotEmpty) {
          final codec = await ui.instantiateImageCodec(bytes);
          final frameInfo = await codec.getNextFrame();
          codec.dispose();
          if (token?.isCancelled ?? false) {
            frameInfo.image.dispose();
            return;
          }
          results[idx] = ExtractedFrame(
            index: idx,
            timestampSec: ts,
            image: frameInfo.image,
          );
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

  static Future<Uint8List?> _extractSingleKeyframeBytes({
    required String ffmpegPath,
    required String videoPath,
    required double timestampSec,
    required int tileWidth,
    CancellationToken? token,
  }) async {
    final args = <String>[
      '-hide_banner',
      '-loglevel',
      'error',
      '-noaccurate_seek',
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
    // Drain stderr to prevent pipe deadlock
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
