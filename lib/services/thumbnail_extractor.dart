import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import '../models/thumbnail_config.dart';
import '../models/video_item.dart';
import 'app_logger.dart';
import 'cpu_affinity.dart';
import 'decode_profile_builder.dart';
import 'gpu_detector.dart';
import 'win_path_helper.dart';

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
    required this.decoderDetail,
  });

  final List<ExtractedFrame> frames;
  final DecoderBackend backend;
  final String decoderDetail;
}

class ThumbnailExtractor {
  ThumbnailExtractor._();

  static Future<VideoMetadata> probeVideo(
    String ffprobePath,
    String videoPath,
  ) async {
    final file = File(videoPath);
    final fileSize = await file.length();

    Future<ProcessResult> runProbe(String targetPath) {
      return Process.run(
        ffprobePath,
        [
          '-v',
          'error',
          '-print_format',
          'json',
          '-show_entries',
          'format=duration,bit_rate:stream=width,height,codec_name',
          '-select_streams',
          'v:0',
          targetPath,
        ],
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      );
    }

    var result = await runProbe(videoPath);
    if (result.exitCode != 0 && WinPathHelper.hasNonAscii(videoPath)) {
      final shortPath = WinPathHelper.toShortPathIfAvailable(videoPath);
      if (shortPath != videoPath) {
        AppLogger.warn('Retrying ffprobe with Windows 8.3 short path: $shortPath');
        result = await runProbe(shortPath);
      }
    }

    if (result.exitCode != 0) {
      AppLogger.error('ffprobe failed for $videoPath: ${result.stderr}');
      throw Exception('ffprobe failed: ${result.stderr}');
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

    final safeInterval = intervalSeconds.clamp(1.0, 3600.0);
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
    List<GpuDevice> detectedGpus = const [],
    String selectedGpuId = '',
    DecodeModePreference selectedDecodeMode = DecodeModePreference.auto,
    ScaleBackendPreference scaleBackend = ScaleBackendPreference.auto,
    SeekStrategyPreference seekStrategy = SeekStrategyPreference.fastInputSeek,
    PipeFormatPreference pipeFormat = PipeFormatPreference.bmp,
    HwDownloadFormatPreference hwDownloadFormat =
        HwDownloadFormatPreference.nv12,
    int workerConcurrency = 0,
    CancellationToken? token,
  }) async {
    final effectivePath = WinPathHelper.hasNonAscii(videoPath)
        ? WinPathHelper.toShortPathIfAvailable(videoPath)
        : videoPath;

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
        decoderDetail: 'keyframe',
      );
    }

    final cpuProfile = DecodeProfile(
      backend: DecoderBackend.keyframeFast,
      name: 'keyframe',
      inputArgs: const [],
      vfArg: 'scale=$tileWidth:-2:flags=fast_bilinear',
    );

    if (!accurateMode) {
      final frames = await _extractBatch(
        ffmpegPath: ffmpegPath,
        videoPath: effectivePath,
        timestamps: timestamps,
        profile: cpuProfile,
        seekStrategy: SeekStrategyPreference.noAccurateSeek,
        pipeFormat: PipeFormatPreference.bmp,
        workerConcurrency: workerConcurrency,
        token: token,
      );
      return ExtractionResult(
        frames: frames,
        backend: DecoderBackend.keyframeFast,
        decoderDetail: 'keyframe',
      );
    }

    final firstTs = timestamps.first;
    final profiles = DecodeProfileBuilder.buildAccurateProfiles(
      codecUpper: metadata.codec,
      tileWidth: tileWidth,
      detectedGpus: detectedGpus,
      selectedGpuId: selectedGpuId,
      selectedDecodeMode: selectedDecodeMode,
      scaleBackend: scaleBackend,
      hwDownloadFormat: hwDownloadFormat,
    );

    final probe = await _probeAccurateDecoder(
      ffmpegPath: ffmpegPath,
      videoPath: effectivePath,
      timestampSec: firstTs,
      profiles: profiles,
      seekStrategy: seekStrategy,
      pipeFormat: pipeFormat,
      token: token,
    );

    if (token?.isCancelled ?? false) {
      probe.firstFrameBytes = null;
      return ExtractionResult(
        frames: const [],
        backend: probe.profile.backend,
        decoderDetail: probe.profile.name,
      );
    }

    final results = List<ExtractedFrame?>.filled(timestamps.length, null);
    if (probe.firstFrameBytes != null) {
      final img0 = await _decodeBytesToUiImage(probe.firstFrameBytes!, token);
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
        videoPath: effectivePath,
        timestamps: restTimestamps,
        profile: probe.profile,
        seekStrategy: seekStrategy,
        pipeFormat: pipeFormat,
        workerConcurrency: workerConcurrency,
        startIndex: 1,
        fallbackCpuProfile: profiles.last,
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
      return ExtractionResult(
        frames: const [],
        backend: probe.profile.backend,
        decoderDetail: probe.profile.name,
      );
    }

    return ExtractionResult(
      frames: results.whereType<ExtractedFrame>().toList(),
      backend: probe.profile.backend,
      decoderDetail: probe.profile.name,
    );
  }

  static Future<_AccurateProbeResult> _probeAccurateDecoder({
    required String ffmpegPath,
    required String videoPath,
    required double timestampSec,
    required List<DecodeProfile> profiles,
    required SeekStrategyPreference seekStrategy,
    required PipeFormatPreference pipeFormat,
    CancellationToken? token,
  }) async {
    for (final profile in profiles) {
      if (token?.isCancelled ?? false) {
        return _AccurateProbeResult(profile: profile);
      }
      final res = await _extractSingleFrameBytes(
        ffmpegPath: ffmpegPath,
        videoPath: videoPath,
        timestampSec: timestampSec,
        profile: profile,
        seekStrategy: seekStrategy,
        pipeFormat: pipeFormat,
        captureStderr: true,
        token: token,
      );
      if (res.bytes != null && res.bytes!.isNotEmpty) {
        AppLogger.info(
          'Accurate mode selected ${profile.backend.name} (${profile.name}, vf=${profile.vfArg}, seek=${seekStrategy.name}, pipe=${pipeFormat.name}) for $videoPath',
        );
        return _AccurateProbeResult(
          profile: profile,
          firstFrameBytes: res.bytes,
        );
      } else if (res.stderrText != null && res.stderrText!.isNotEmpty) {
        AppLogger.warn(
          'Probe ${profile.name} (vf=${profile.vfArg}) failed for $videoPath: ${res.stderrText!.trim()}',
        );
      }
    }

    return _AccurateProbeResult(profile: profiles.last);
  }

  static Future<List<ExtractedFrame>> _extractBatch({
    required String ffmpegPath,
    required String videoPath,
    required List<double> timestamps,
    required DecodeProfile profile,
    required SeekStrategyPreference seekStrategy,
    required PipeFormatPreference pipeFormat,
    required int workerConcurrency,
    int startIndex = 0,
    DecodeProfile? fallbackCpuProfile,
    CancellationToken? token,
  }) async {
    final count = timestamps.length;
    final results = List<ExtractedFrame?>.filled(count, null);
    final maxSafeWorkers = math.max(1, Platform.numberOfProcessors - 1);
    final concurrency = workerConcurrency > 0
        ? math.min(count, math.min(workerConcurrency, maxSafeWorkers))
        : CpuAffinity.recommendedConcurrency(count);
    int nextIndex = 0;

    Future<void> worker() async {
      while (true) {
        if (token?.isCancelled ?? false) return;
        final localIdx = nextIndex++;
        if (localIdx >= count) return;

        final ts = timestamps[localIdx];
        var res = await _extractSingleFrameBytes(
          ffmpegPath: ffmpegPath,
          videoPath: videoPath,
          timestampSec: ts,
          profile: profile,
          seekStrategy: seekStrategy,
          pipeFormat: pipeFormat,
          token: token,
        );

        if ((res.bytes == null || res.bytes!.isEmpty) &&
            fallbackCpuProfile != null &&
            profile.backend != DecoderBackend.cpuDecode &&
            !(token?.isCancelled ?? false)) {
          res = await _extractSingleFrameBytes(
            ffmpegPath: ffmpegPath,
            videoPath: videoPath,
            timestampSec: ts,
            profile: fallbackCpuProfile,
            seekStrategy: seekStrategy,
            pipeFormat: pipeFormat,
            token: token,
          );
        }

        if (token?.isCancelled ?? false) return;
        if (res.bytes != null && res.bytes!.isNotEmpty) {
          final img = await _decodeBytesToUiImage(res.bytes!, token);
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

  static Future<ui.Image?> _decodeBytesToUiImage(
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

  static Future<_FrameBytesResult> _extractSingleFrameBytes({
    required String ffmpegPath,
    required String videoPath,
    required double timestampSec,
    required DecodeProfile profile,
    required SeekStrategyPreference seekStrategy,
    required PipeFormatPreference pipeFormat,
    bool captureStderr = false,
    CancellationToken? token,
  }) async {
    final tsStr = timestampSec.toStringAsFixed(3);
    final pipeArgs = switch (pipeFormat) {
      PipeFormatPreference.bmp => ['-f', 'image2pipe', '-vcodec', 'bmp', '-'],
      PipeFormatPreference.png => ['-f', 'image2pipe', '-vcodec', 'png', '-'],
      PipeFormatPreference.mjpeg => [
          '-f',
          'image2pipe',
          '-vcodec',
          'mjpeg',
          '-q:v',
          '2',
          '-',
        ],
    };

    final args = <String>[
      '-hide_banner',
      '-loglevel',
      'error',
      ...profile.inputArgs,
      if (seekStrategy == SeekStrategyPreference.noAccurateSeek) ...[
        '-noaccurate_seek',
        '-ss',
        tsStr,
        '-i',
        videoPath,
      ] else if (seekStrategy == SeekStrategyPreference.fastInputSeek) ...[
        '-ss',
        tsStr,
        '-i',
        videoPath,
      ] else ...[
        '-i',
        videoPath,
        '-ss',
        tsStr,
      ],
      '-frames:v',
      '1',
      '-an',
      '-sn',
      '-dn',
      '-vf',
      profile.vfArg,
      ...pipeArgs,
    ];

    final process = await Process.start(ffmpegPath, args);
    token?.attach(process);

    final builder = BytesBuilder(copy: false);
    final stdoutDone = process.stdout.forEach(builder.add);
    final stderrBuilder = captureStderr ? BytesBuilder(copy: false) : null;
    final stderrDone = captureStderr
        ? process.stderr.forEach(stderrBuilder!.add)
        : process.stderr.drain<void>();

    final exitCode = await process.exitCode;
    await stdoutDone;
    await stderrDone;
    token?.detach(process);

    final stderrText = stderrBuilder != null
        ? utf8.decode(stderrBuilder.takeBytes(), allowMalformed: true)
        : null;

    if ((token?.isCancelled ?? false) || exitCode != 0) {
      return _FrameBytesResult(bytes: null, stderrText: stderrText);
    }
    return _FrameBytesResult(bytes: builder.takeBytes(), stderrText: stderrText);
  }
}

class _FrameBytesResult {
  const _FrameBytesResult({required this.bytes, this.stderrText});
  final Uint8List? bytes;
  final String? stderrText;
}

class _AccurateProbeResult {
  _AccurateProbeResult({
    required this.profile,
    this.firstFrameBytes,
  });

  final DecodeProfile profile;
  Uint8List? firstFrameBytes;
}
