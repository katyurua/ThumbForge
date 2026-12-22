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
      AppLogger.debug(
        'CancellationToken already cancelled, killing spawned pid=${p.pid}',
        tag: 'CANCEL',
      );
      try {
        p.kill();
      } catch (e) {
        AppLogger.warn('Failed to kill pid=${p.pid}: $e', tag: 'CANCEL');
      }
    } else {
      _activeProcesses.add(p);
      AppLogger.debug(
        'CancellationToken attached pid=${p.pid} (active=${_activeProcesses.length})',
        tag: 'CANCEL',
      );
    }
  }

  void detach(Process p) {
    _activeProcesses.remove(p);
    AppLogger.debug(
      'CancellationToken detached pid=${p.pid} (active=${_activeProcesses.length})',
      tag: 'CANCEL',
    );
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    AppLogger.info(
      'CancellationToken.cancel() killing ${_activeProcesses.length} active process(es)',
      tag: 'CANCEL',
    );
    for (final p in List<Process>.from(_activeProcesses)) {
      try {
        final killed = p.kill();
        AppLogger.debug('Killed pid=${p.pid} result=$killed', tag: 'CANCEL');
      } catch (e) {
        AppLogger.warn('Error killing pid=${p.pid}: $e', tag: 'CANCEL');
      }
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
    final sw = Stopwatch()..start();
    AppLogger.info('probeVideo() START path="$videoPath"', tag: 'PROBE');
    final file = File(videoPath);
    final fileSize = await file.length();
    AppLogger.debug('probeVideo() fileSize=$fileSize bytes', tag: 'PROBE');

    Future<ProcessResult> runProbe(String targetPath) {
      final args = [
        '-v',
        'error',
        '-print_format',
        'json',
        '-show_entries',
        'format=duration,bit_rate:stream=width,height,codec_name',
        '-select_streams',
        'v:0',
        targetPath,
      ];
      AppLogger.debug(
        'probeVideo() running "$ffprobePath" ${args.join(' ')}',
        tag: 'PROBE',
      );
      return Process.run(
        ffprobePath,
        args,
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      );
    }

    var result = await runProbe(videoPath);
    AppLogger.debug(
      'probeVideo() first attempt exitCode=${result.exitCode} in ${sw.elapsedMilliseconds}ms | stdout="${(result.stdout as String? ?? '').trim()}" | stderr="${(result.stderr as String? ?? '').trim()}"',
      tag: 'PROBE',
    );
    if (result.exitCode != 0 && WinPathHelper.hasNonAscii(videoPath)) {
      final shortPath = WinPathHelper.toShortPathIfAvailable(videoPath);
      if (shortPath != videoPath) {
        AppLogger.warn(
          'Retrying ffprobe with Windows 8.3 short path: $shortPath',
          tag: 'PROBE',
        );
        result = await runProbe(shortPath);
        AppLogger.debug(
          'probeVideo() short-path retry exitCode=${result.exitCode} | stdout="${(result.stdout as String? ?? '').trim()}" | stderr="${(result.stderr as String? ?? '').trim()}"',
          tag: 'PROBE',
        );
      }
    }

    if (result.exitCode != 0) {
      AppLogger.error(
        'ffprobe failed for $videoPath: ${result.stderr}',
        null,
        null,
        'PROBE',
      );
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

    final meta = VideoMetadata(
      durationSec: duration,
      width: width,
      height: height,
      codec: codec,
      fileSizeBytes: fileSize,
      bitRate: bitRate,
    );
    AppLogger.info(
      'probeVideo() DONE in ${sw.elapsedMilliseconds}ms: ${meta.resolutionText} codec=${meta.codec} dur=${meta.durationSec.toStringAsFixed(2)}s size=${meta.formattedFileSize} bitRate=${meta.bitRate}',
      tag: 'PROBE',
    );
    return meta;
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
    final sw = Stopwatch()..start();
    AppLogger.info(
      'extractFrames() START video="$videoPath" meta=${metadata.resolutionText}/${metadata.codec}/${metadata.durationSec.toStringAsFixed(2)}s slots=$maxGridSlots tileW=$tileWidth accurate=$accurateMode interval=$intervalSeconds gpu="$selectedGpuId" decodeMode=${selectedDecodeMode.name} scale=${scaleBackend.name} seek=${seekStrategy.name} pipe=${pipeFormat.name} dl=${hwDownloadFormat.name} workerConc=$workerConcurrency',
      tag: 'EXTRACT',
    );

    final effectivePath = WinPathHelper.hasNonAscii(videoPath)
        ? WinPathHelper.toShortPathIfAvailable(videoPath)
        : videoPath;
    if (effectivePath != videoPath) {
      AppLogger.info('Using short path: "$effectivePath"', tag: 'EXTRACT');
    }

    final timestamps = computeTimestamps(
      durationSec: metadata.durationSec,
      maxGridSlots: maxGridSlots,
      accurateMode: accurateMode,
      intervalSeconds: intervalSeconds,
    );
    AppLogger.debug(
      'Computed ${timestamps.length} timestamps: ${timestamps.map((t) => t.toStringAsFixed(2)).join(', ')}',
      tag: 'EXTRACT',
    );

    if (timestamps.isEmpty) {
      AppLogger.warn('extractFrames() timestamps is empty', tag: 'EXTRACT');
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
      AppLogger.info(
        'extractFrames() DONE (keyframeFast) frames=${frames.length}/${timestamps.length} in ${sw.elapsedMilliseconds}ms',
        tag: 'EXTRACT',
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
    AppLogger.info(
      'Built ${profiles.length} accurate decode profiles: ${profiles.map((p) => '${p.name}(${p.backend.name})').join(' -> ')}',
      tag: 'EXTRACT',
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
      AppLogger.info('extractFrames() cancelled after probe', tag: 'EXTRACT');
      probe.firstFrameBytes = null;
      return ExtractionResult(
        frames: const [],
        backend: probe.profile.backend,
        decoderDetail: probe.profile.name,
      );
    }

    final results = List<ExtractedFrame?>.filled(timestamps.length, null);
    if (probe.firstFrameBytes != null) {
      final img0 = await _decodeBytesToUiImage(
        probe.firstFrameBytes!,
        token,
        label: 'frame#0@${firstTs.toStringAsFixed(3)}',
      );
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
      AppLogger.info('extractFrames() cancelled after batch, disposing frames', tag: 'EXTRACT');
      for (final f in results) {
        f?.dispose();
      }
      return ExtractionResult(
        frames: const [],
        backend: probe.profile.backend,
        decoderDetail: probe.profile.name,
      );
    }

    final outFrames = results.whereType<ExtractedFrame>().toList();
    AppLogger.info(
      'extractFrames() DONE (accurate) frames=${outFrames.length}/${timestamps.length} backend=${probe.profile.backend.name} detail=${probe.profile.name} in ${sw.elapsedMilliseconds}ms',
      tag: 'EXTRACT',
    );
    return ExtractionResult(
      frames: outFrames,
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
    AppLogger.info(
      '_probeAccurateDecoder() testing ${profiles.length} profile(s) at ts=${timestampSec.toStringAsFixed(3)}',
      tag: 'EXTRACT',
    );
    for (int i = 0; i < profiles.length; i++) {
      final profile = profiles[i];
      if (token?.isCancelled ?? false) {
        AppLogger.info('_probeAccurateDecoder() cancelled at profile #${i + 1}', tag: 'EXTRACT');
        return _AccurateProbeResult(profile: profile);
      }
      AppLogger.debug(
        'Probing profile ${i + 1}/${profiles.length}: name=${profile.name} backend=${profile.backend.name} inputArgs=${profile.inputArgs} vf="${profile.vfArg}"',
        tag: 'EXTRACT',
      );
      final res = await _extractSingleFrameBytes(
        ffmpegPath: ffmpegPath,
        videoPath: videoPath,
        timestampSec: timestampSec,
        profile: profile,
        seekStrategy: seekStrategy,
        pipeFormat: pipeFormat,
        captureStderr: true,
        frameLabel: 'probe_${i + 1}_${profile.name}',
        token: token,
      );
      if (res.bytes != null && res.bytes!.isNotEmpty) {
        AppLogger.info(
          'Accurate mode selected ${profile.backend.name} (${profile.name}, vf=${profile.vfArg}, seek=${seekStrategy.name}, pipe=${pipeFormat.name}, bytes=${res.bytes!.length}) for $videoPath',
          tag: 'EXTRACT',
        );
        return _AccurateProbeResult(
          profile: profile,
          firstFrameBytes: res.bytes,
        );
      } else if (res.stderrText != null && res.stderrText!.isNotEmpty) {
        AppLogger.warn(
          'Probe ${profile.name} (vf=${profile.vfArg}) failed for $videoPath: ${res.stderrText!.trim()}',
          tag: 'EXTRACT',
        );
      } else {
        AppLogger.warn(
          'Probe ${profile.name} returned empty bytes with empty stderr for $videoPath',
          tag: 'EXTRACT',
        );
      }
    }

    AppLogger.warn(
      '_probeAccurateDecoder() all profiles failed; defaulting to last=${profiles.last.name}',
      tag: 'EXTRACT',
    );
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
    AppLogger.info(
      '_extractBatch() count=$count startIndex=$startIndex concurrency=$concurrency (requested=$workerConcurrency, maxSafe=$maxSafeWorkers) profile=${profile.name}',
      tag: 'EXTRACT',
    );
    int nextIndex = 0;

    Future<void> worker(int workerId) async {
      AppLogger.debug('worker#$workerId started', tag: 'EXTRACT');
      while (true) {
        if (token?.isCancelled ?? false) {
          AppLogger.debug('worker#$workerId exiting (cancelled)', tag: 'EXTRACT');
          return;
        }
        final localIdx = nextIndex++;
        if (localIdx >= count) {
          AppLogger.debug('worker#$workerId finished (no more tasks)', tag: 'EXTRACT');
          return;
        }

        final frameIdx = startIndex + localIdx;
        final ts = timestamps[localIdx];
        var res = await _extractSingleFrameBytes(
          ffmpegPath: ffmpegPath,
          videoPath: videoPath,
          timestampSec: ts,
          profile: profile,
          seekStrategy: seekStrategy,
          pipeFormat: pipeFormat,
          captureStderr: true,
          frameLabel: 'w$workerId#f$frameIdx@${ts.toStringAsFixed(3)}',
          token: token,
        );

        if ((res.bytes == null || res.bytes!.isEmpty) &&
            fallbackCpuProfile != null &&
            profile.backend != DecoderBackend.cpuDecode &&
            !(token?.isCancelled ?? false)) {
          AppLogger.warn(
            'worker#$workerId frame#$frameIdx failed on ${profile.name}, retrying with CPU fallback (${fallbackCpuProfile.name})',
            tag: 'EXTRACT',
          );
          res = await _extractSingleFrameBytes(
            ffmpegPath: ffmpegPath,
            videoPath: videoPath,
            timestampSec: ts,
            profile: fallbackCpuProfile,
            seekStrategy: seekStrategy,
            pipeFormat: pipeFormat,
            captureStderr: true,
            frameLabel: 'w$workerId#f$frameIdx@fallback',
            token: token,
          );
        }

        if (token?.isCancelled ?? false) {
          AppLogger.debug('worker#$workerId exiting post-ffmpeg (cancelled)', tag: 'EXTRACT');
          return;
        }
        if (res.bytes != null && res.bytes!.isNotEmpty) {
          final img = await _decodeBytesToUiImage(
            res.bytes!,
            token,
            label: 'w$workerId#f$frameIdx',
          );
          if (img != null) {
            results[localIdx] = ExtractedFrame(
              index: frameIdx,
              timestampSec: ts,
              image: img,
            );
          }
        } else {
          AppLogger.warn(
            'worker#$workerId frame#$frameIdx@${ts.toStringAsFixed(3)} produced no bytes',
            tag: 'EXTRACT',
          );
        }
      }
    }

    await Future.wait(List.generate(concurrency, (i) => worker(i)));

    if (token?.isCancelled ?? false) {
      AppLogger.info('_extractBatch() cancelled, disposing partial results', tag: 'EXTRACT');
      for (final f in results) {
        f?.dispose();
      }
      return [];
    }

    final ok = results.whereType<ExtractedFrame>().toList();
    AppLogger.info('_extractBatch() DONE ok=${ok.length}/$count', tag: 'EXTRACT');
    return ok;
  }

  static Future<ui.Image?> _decodeBytesToUiImage(
    Uint8List bytes,
    CancellationToken? token, {
    String label = '',
  }) async {
    final sw = Stopwatch()..start();
    final headerLen = math.min(8, bytes.length);
    final magic = bytes
        .sublist(0, headerLen)
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join(' ');
    AppLogger.debug(
      'ui.instantiateImageCodec START [$label] bytes=${bytes.length} magic=[$magic]',
      tag: 'DECODE_IMG',
    );
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frameInfo = await codec.getNextFrame();
      final w = frameInfo.image.width;
      final h = frameInfo.image.height;
      codec.dispose();
      if (token?.isCancelled ?? false) {
        frameInfo.image.dispose();
        AppLogger.debug(
          'ui.instantiateImageCodec [$label] cancelled after decode, disposed ${w}x$h',
          tag: 'DECODE_IMG',
        );
        return null;
      }
      AppLogger.debug(
        'ui.instantiateImageCodec DONE [$label] size=${w}x$h in ${sw.elapsedMilliseconds}ms',
        tag: 'DECODE_IMG',
      );
      return frameInfo.image;
    } catch (e, st) {
      AppLogger.error(
        'ui.instantiateImageCodec FAILED [$label] bytes=${bytes.length} magic=[$magic]',
        e,
        st,
        'DECODE_IMG',
      );
      rethrow;
    }
  }

  static Future<_FrameBytesResult> _extractSingleFrameBytes({
    required String ffmpegPath,
    required String videoPath,
    required double timestampSec,
    required DecodeProfile profile,
    required SeekStrategyPreference seekStrategy,
    required PipeFormatPreference pipeFormat,
    bool captureStderr = true,
    String frameLabel = '',
    CancellationToken? token,
  }) async {
    final sw = Stopwatch()..start();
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

    AppLogger.debug(
      'ffmpeg START [$frameLabel] "$ffmpegPath" ${args.join(' ')}',
      tag: 'FFMPEG_RUN',
    );

    final Process process;
    try {
      process = await Process.start(ffmpegPath, args);
    } catch (e, st) {
      AppLogger.error(
        'Process.start FAILED [$frameLabel] "$ffmpegPath"',
        e,
        st,
        'FFMPEG_RUN',
      );
      rethrow;
    }

    final childPid = process.pid;
    AppLogger.debug('ffmpeg SPAWNED [$frameLabel] pid=$childPid', tag: 'FFMPEG_RUN');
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
        ? utf8.decode(stderrBuilder.takeBytes(), allowMalformed: true).trim()
        : null;
    final outBytes = builder.takeBytes();
    final cancelled = token?.isCancelled ?? false;

    if (cancelled || exitCode != 0 || (stderrText != null && stderrText.isNotEmpty)) {
      AppLogger.warn(
        'ffmpeg EXIT [$frameLabel] pid=$childPid exitCode=$exitCode cancelled=$cancelled stdoutBytes=${outBytes.length} elapsed=${sw.elapsedMilliseconds}ms stderr="${stderrText ?? ''}"',
        tag: 'FFMPEG_RUN',
      );
    } else {
      AppLogger.debug(
        'ffmpeg EXIT [$frameLabel] pid=$childPid exitCode=$exitCode stdoutBytes=${outBytes.length} elapsed=${sw.elapsedMilliseconds}ms',
        tag: 'FFMPEG_RUN',
      );
    }

    if (cancelled || exitCode != 0) {
      return _FrameBytesResult(bytes: null, stderrText: stderrText);
    }
    return _FrameBytesResult(bytes: outBytes, stderrText: stderrText);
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
