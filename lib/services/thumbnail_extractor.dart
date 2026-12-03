import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import '../models/video_item.dart';
import 'app_logger.dart';
import 'cpu_affinity.dart';
import 'gpu_detector.dart';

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

class _DecodeProfile {
  const _DecodeProfile({
    required this.backend,
    required this.name,
    required this.inputArgs,
    required this.vfArg,
  });

  final DecoderBackend backend;
  final String name;
  final List<String> inputArgs;
  final String vfArg;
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

    final safeInterval = intervalSeconds.clamp(1.0, 3600.0);
    final timestamps = <double>[];
    for (int i = 0; i < maxGridSlots; i++) {
      final t = i * safeInterval;
      if (t >= durationSec - 0.05 && i > 0) break;
      timestamps.add(t.clamp(0.0, math.max(0.0, durationSec - 0.05)));
    }
    return timestamps;
  }

  static String? _qsvCodecFor(String codecUpper) {
    return switch (codecUpper) {
      'H264' => 'h264_qsv',
      'HEVC' || 'H265' => 'hevc_qsv',
      'AV1' => 'av1_qsv',
      'VP9' => 'vp9_qsv',
      'VP8' => 'vp8_qsv',
      'MPEG2VIDEO' => 'mpeg2_qsv',
      'VC1' => 'vc1_qsv',
      _ => null,
    };
  }

  static String? _cuvidCodecFor(String codecUpper) {
    return switch (codecUpper) {
      'H264' => 'h264_cuvid',
      'HEVC' || 'H265' => 'hevc_cuvid',
      'AV1' => 'av1_cuvid',
      'VP9' => 'vp9_cuvid',
      'VP8' => 'vp8_cuvid',
      'MPEG2VIDEO' => 'mpeg2_cuvid',
      'VC1' => 'vc1_cuvid',
      _ => null,
    };
  }

  static List<_DecodeProfile> _profilesForGpu(
    GpuDevice gpu,
    String codecUpper,
    int tileWidth,
  ) {
    final cpuScale = 'scale=$tileWidth:-2:flags=fast_bilinear';
    final idxStr = gpu.adapterIndex.toString();
    final qsvCodec = _qsvCodecFor(codecUpper);
    final cuvidCodec = _cuvidCodecFor(codecUpper);

    switch (gpu.vendor) {
      case GpuVendor.nvidia:
        return [
          if (cuvidCodec != null)
            _DecodeProfile(
              backend: DecoderBackend.gpuDecode,
              name: '$cuvidCodec+scale_cuda',
              inputArgs: [
                '-hwaccel',
                'cuda',
                '-hwaccel_output_format',
                'cuda',
                '-c:v',
                cuvidCodec,
              ],
              vfArg: 'scale_cuda=w=$tileWidth:h=-1,hwdownload,format=nv12,format=bgr24',
            ),
          _DecodeProfile(
            backend: DecoderBackend.gpuDecode,
            name: 'cuda',
            inputArgs: ['-hwaccel', 'cuda'],
            vfArg: cpuScale,
          ),
          _DecodeProfile(
            backend: DecoderBackend.gpuAccel,
            name: 'd3d11va#$idxStr',
            inputArgs: ['-hwaccel', 'd3d11va', '-hwaccel_device', idxStr],
            vfArg: cpuScale,
          ),
        ];

      case GpuVendor.intel:
        return [
          if (qsvCodec != null)
            _DecodeProfile(
              backend: DecoderBackend.gpuDecode,
              name: '$qsvCodec+scale_qsv#$idxStr',
              inputArgs: [
                '-init_hw_device',
                'd3d11va=d3d:$idxStr',
                '-init_hw_device',
                'qsv=hw@d3d',
                '-hwaccel',
                'qsv',
                '-hwaccel_output_format',
                'qsv',
                '-c:v',
                qsvCodec,
              ],
              vfArg: 'scale_qsv=w=$tileWidth:h=-1,hwdownload,format=nv12,format=bgr24',
            ),
          if (qsvCodec != null)
            _DecodeProfile(
              backend: DecoderBackend.gpuDecode,
              name: '$qsvCodec#$idxStr',
              inputArgs: [
                '-init_hw_device',
                'd3d11va=d3d:$idxStr',
                '-init_hw_device',
                'qsv=hw@d3d',
                '-hwaccel',
                'qsv',
                '-c:v',
                qsvCodec,
              ],
              vfArg: cpuScale,
            ),
          _DecodeProfile(
            backend: DecoderBackend.gpuDecode,
            name: 'qsv',
            inputArgs: ['-hwaccel', 'qsv'],
            vfArg: cpuScale,
          ),
          _DecodeProfile(
            backend: DecoderBackend.gpuAccel,
            name: 'd3d11va#$idxStr',
            inputArgs: ['-hwaccel', 'd3d11va', '-hwaccel_device', idxStr],
            vfArg: cpuScale,
          ),
          _DecodeProfile(
            backend: DecoderBackend.gpuDecode,
            name: 'vulkan',
            inputArgs: ['-hwaccel', 'vulkan'],
            vfArg: cpuScale,
          ),
        ];

      case GpuVendor.amd:
      case GpuVendor.other:
        // On Windows, AMD discrete & integrated GPUs decode via D3D12VA/D3D11VA/DXVA2/Vulkan
        return [
          _DecodeProfile(
            backend: DecoderBackend.gpuDecode,
            name: 'd3d12va#$idxStr',
            inputArgs: ['-hwaccel', 'd3d12va', '-hwaccel_device', idxStr],
            vfArg: cpuScale,
          ),
          _DecodeProfile(
            backend: DecoderBackend.gpuDecode,
            name: 'd3d11va#$idxStr',
            inputArgs: ['-hwaccel', 'd3d11va', '-hwaccel_device', idxStr],
            vfArg: cpuScale,
          ),
          _DecodeProfile(
            backend: DecoderBackend.gpuDecode,
            name: 'vulkan',
            inputArgs: ['-hwaccel', 'vulkan'],
            vfArg: cpuScale,
          ),
          _DecodeProfile(
            backend: DecoderBackend.gpuAccel,
            name: 'dxva2#$idxStr',
            inputArgs: ['-hwaccel', 'dxva2', '-hwaccel_device', idxStr],
            vfArg: cpuScale,
          ),
        ];
    }
  }

  static List<_DecodeProfile> _buildAccurateProfiles({
    required String codecUpper,
    required int tileWidth,
    required List<GpuDevice> detectedGpus,
    required String selectedGpuId,
  }) {
    final cpuScale = 'scale=$tileWidth:-2:flags=fast_bilinear';
    final profiles = <_DecodeProfile>[];

    if (selectedGpuId.isNotEmpty) {
      final matched = detectedGpus.where((g) => g.id == selectedGpuId).toList();
      if (matched.isNotEmpty) {
        profiles.addAll(_profilesForGpu(matched.first, codecUpper, tileWidth));
      }
    } else if (detectedGpus.isNotEmpty) {
      // Auto priority: discrete GPUs first, then integrated GPUs
      final ordered = List<GpuDevice>.from(detectedGpus)
        ..sort((a, b) {
          if (a.isIntegrated != b.isIntegrated) {
            return a.isIntegrated ? 1 : -1;
          }
          return a.adapterIndex.compareTo(b.adapterIndex);
        });
      for (final gpu in ordered) {
        profiles.addAll(_profilesForGpu(gpu, codecUpper, tileWidth));
      }
    } else {
      // Generic fallback order if WMI returned nothing
      final qsvCodec = _qsvCodecFor(codecUpper);
      final cuvidCodec = _cuvidCodecFor(codecUpper);
      if (cuvidCodec != null) {
        profiles.add(
          _DecodeProfile(
            backend: DecoderBackend.gpuDecode,
            name: cuvidCodec,
            inputArgs: ['-hwaccel', 'cuda', '-c:v', cuvidCodec],
            vfArg: cpuScale,
          ),
        );
      }
      profiles.add(
        _DecodeProfile(
          backend: DecoderBackend.gpuDecode,
          name: 'cuda',
          inputArgs: ['-hwaccel', 'cuda'],
          vfArg: cpuScale,
        ),
      );
      if (qsvCodec != null) {
        profiles.add(
          _DecodeProfile(
            backend: DecoderBackend.gpuDecode,
            name: qsvCodec,
            inputArgs: ['-hwaccel', 'qsv', '-c:v', qsvCodec],
            vfArg: cpuScale,
          ),
        );
      }
      profiles.addAll([
        _DecodeProfile(
          backend: DecoderBackend.gpuDecode,
          name: 'qsv',
          inputArgs: ['-hwaccel', 'qsv'],
          vfArg: cpuScale,
        ),
        _DecodeProfile(
          backend: DecoderBackend.gpuAccel,
          name: 'd3d12va',
          inputArgs: ['-hwaccel', 'd3d12va'],
          vfArg: cpuScale,
        ),
        _DecodeProfile(
          backend: DecoderBackend.gpuAccel,
          name: 'd3d11va',
          inputArgs: ['-hwaccel', 'd3d11va'],
          vfArg: cpuScale,
        ),
        _DecodeProfile(
          backend: DecoderBackend.gpuAccel,
          name: 'dxva2',
          inputArgs: ['-hwaccel', 'dxva2'],
          vfArg: cpuScale,
        ),
      ]);
    }

    // Final CPU software decode fallback
    profiles.add(
      _DecodeProfile(
        backend: DecoderBackend.cpuDecode,
        name: 'cpu',
        inputArgs: const [],
        vfArg: cpuScale,
      ),
    );

    return profiles;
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
        decoderDetail: 'keyframe',
      );
    }

    final cpuProfile = _DecodeProfile(
      backend: DecoderBackend.keyframeFast,
      name: 'keyframe',
      inputArgs: const [],
      vfArg: 'scale=$tileWidth:-2:flags=fast_bilinear',
    );

    if (!accurateMode) {
      final frames = await _extractBatch(
        ffmpegPath: ffmpegPath,
        videoPath: videoPath,
        timestamps: timestamps,
        profile: cpuProfile,
        accurateSeek: false,
        token: token,
      );
      return ExtractionResult(
        frames: frames,
        backend: DecoderBackend.keyframeFast,
        decoderDetail: 'keyframe',
      );
    }

    final firstTs = timestamps.first;
    final profiles = _buildAccurateProfiles(
      codecUpper: metadata.codec,
      tileWidth: tileWidth,
      detectedGpus: detectedGpus,
      selectedGpuId: selectedGpuId,
    );

    final probe = await _probeAccurateDecoder(
      ffmpegPath: ffmpegPath,
      videoPath: videoPath,
      timestampSec: firstTs,
      profiles: profiles,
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
        profile: probe.profile,
        accurateSeek: true,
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
    required List<_DecodeProfile> profiles,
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
        accurateSeek: true,
        captureStderr: true,
        token: token,
      );
      if (res.bytes != null && res.bytes!.isNotEmpty) {
        AppLogger.info(
          'Accurate mode selected ${profile.backend.label} (${profile.name}) for $videoPath',
        );
        return _AccurateProbeResult(
          profile: profile,
          firstFrameBytes: res.bytes,
        );
      } else if (res.stderrText != null && res.stderrText!.isNotEmpty) {
        AppLogger.warn(
          'Probe ${profile.name} failed for $videoPath: ${res.stderrText!.trim()}',
        );
      }
    }

    return _AccurateProbeResult(profile: profiles.last);
  }

  static Future<List<ExtractedFrame>> _extractBatch({
    required String ffmpegPath,
    required String videoPath,
    required List<double> timestamps,
    required _DecodeProfile profile,
    required bool accurateSeek,
    int startIndex = 0,
    _DecodeProfile? fallbackCpuProfile,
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
        var res = await _extractSingleFrameBytes(
          ffmpegPath: ffmpegPath,
          videoPath: videoPath,
          timestampSec: ts,
          profile: profile,
          accurateSeek: accurateSeek,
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
            accurateSeek: accurateSeek,
            token: token,
          );
        }

        if (token?.isCancelled ?? false) return;
        if (res.bytes != null && res.bytes!.isNotEmpty) {
          final img = await _decodeBmpToUiImage(res.bytes!, token);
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

  static Future<_FrameBytesResult> _extractSingleFrameBytes({
    required String ffmpegPath,
    required String videoPath,
    required double timestampSec,
    required _DecodeProfile profile,
    required bool accurateSeek,
    bool captureStderr = false,
    CancellationToken? token,
  }) async {
    final args = <String>[
      '-hide_banner',
      '-loglevel',
      'error',
      ...profile.inputArgs,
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
      profile.vfArg,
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

  final _DecodeProfile profile;
  Uint8List? firstFrameBytes;
}
