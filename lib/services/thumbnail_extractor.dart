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

  static String _buildVf({
    required ScaleBackendPreference scaleBackend,
    required int tileWidth,
    required HwDownloadFormatPreference hwDownloadFormat,
    required bool defaultGpuQsv,
    required bool defaultGpuCuda,
  }) {
    final dlFmt = hwDownloadFormat.name;
    final effectiveScale = switch (scaleBackend) {
      ScaleBackendPreference.auto => defaultGpuQsv
          ? ScaleBackendPreference.gpuQsv
          : defaultGpuCuda
              ? ScaleBackendPreference.gpuCuda
              : ScaleBackendPreference.cpuFastBilinear,
      _ => scaleBackend,
    };

    return switch (effectiveScale) {
      ScaleBackendPreference.gpuQsv =>
        'scale_qsv=w=$tileWidth:h=-1,hwdownload,format=$dlFmt',
      ScaleBackendPreference.gpuCuda =>
        'scale_cuda=w=$tileWidth:h=-1,hwdownload,format=$dlFmt',
      ScaleBackendPreference.gpuVulkan =>
        'scale_vulkan=w=$tileWidth:h=-1,hwdownload,format=$dlFmt',
      ScaleBackendPreference.gpuLibplacebo =>
        'libplacebo=w=$tileWidth:h=-1:force_original_aspect_ratio=decrease',
      ScaleBackendPreference.cpuFastBilinear =>
        'scale=$tileWidth:-2:flags=fast_bilinear',
      ScaleBackendPreference.cpuBilinear => 'scale=$tileWidth:-2:flags=bilinear',
      ScaleBackendPreference.cpuBicubic => 'scale=$tileWidth:-2:flags=bicubic',
      ScaleBackendPreference.cpuLanczos => 'scale=$tileWidth:-2:flags=lanczos',
      ScaleBackendPreference.auto => 'scale=$tileWidth:-2:flags=fast_bilinear',
    };
  }

  static int? _resolveTargetAdapterIndex(
    List<GpuDevice> detectedGpus,
    String selectedGpuId,
  ) {
    if (detectedGpus.isEmpty) return null;
    if (selectedGpuId.isNotEmpty) {
      final matched = detectedGpus.where((g) => g.id == selectedGpuId).toList();
      if (matched.isNotEmpty) return matched.first.adapterIndex;
    }
    final ordered = List<GpuDevice>.from(detectedGpus)
      ..sort((a, b) {
        if (a.isIntegrated != b.isIntegrated) {
          return a.isIntegrated ? 1 : -1;
        }
        return a.adapterIndex.compareTo(b.adapterIndex);
      });
    return ordered.first.adapterIndex;
  }

  static List<_DecodeProfile> _profilesForManualMode({
    required DecodeModePreference mode,
    required String codecUpper,
    required int tileWidth,
    required int? adapterIndex,
    required ScaleBackendPreference scaleBackend,
    required HwDownloadFormatPreference hwDownloadFormat,
  }) {
    final qsvCodec = _qsvCodecFor(codecUpper);
    final cuvidCodec = _cuvidCodecFor(codecUpper);
    final idxStr = adapterIndex?.toString();

    final cpuVf = _buildVf(
      scaleBackend: scaleBackend,
      tileWidth: tileWidth,
      hwDownloadFormat: hwDownloadFormat,
      defaultGpuQsv: false,
      defaultGpuCuda: false,
    );

    final cpuProfile = _DecodeProfile(
      backend: DecoderBackend.cpuDecode,
      name: 'cpu',
      inputArgs: const [],
      vfArg: 'scale=$tileWidth:-2:flags=fast_bilinear',
    );

    switch (mode) {
      case DecodeModePreference.cpu:
        return [
          _DecodeProfile(
            backend: DecoderBackend.cpuDecode,
            name: 'cpu',
            inputArgs: const [],
            vfArg: cpuVf,
          ),
        ];

      case DecodeModePreference.qsvScale:
        final vf = _buildVf(
          scaleBackend: scaleBackend,
          tileWidth: tileWidth,
          hwDownloadFormat: hwDownloadFormat,
          defaultGpuQsv: true,
          defaultGpuCuda: false,
        );
        return [
          if (qsvCodec != null)
            _DecodeProfile(
              backend: DecoderBackend.gpuDecode,
              name: '$qsvCodec+hw',
              inputArgs: [
                if (idxStr != null) ...[
                  '-init_hw_device',
                  'd3d11va=d3d:$idxStr',
                  '-init_hw_device',
                  'qsv=hw@d3d',
                ],
                '-hwaccel',
                'qsv',
                '-hwaccel_output_format',
                'qsv',
                '-c:v',
                qsvCodec,
              ],
              vfArg: vf,
            ),
          _DecodeProfile(
            backend: DecoderBackend.gpuDecode,
            name: 'qsv+hw',
            inputArgs: [
              if (idxStr != null) ...[
                '-init_hw_device',
                'd3d11va=d3d:$idxStr',
                '-init_hw_device',
                'qsv=hw@d3d',
              ],
              '-hwaccel',
              'qsv',
              '-hwaccel_output_format',
              'qsv',
            ],
            vfArg: vf,
          ),
          cpuProfile,
        ];

      case DecodeModePreference.qsv:
        return [
          if (qsvCodec != null)
            _DecodeProfile(
              backend: DecoderBackend.gpuDecode,
              name: qsvCodec,
              inputArgs: [
                if (idxStr != null) ...[
                  '-init_hw_device',
                  'd3d11va=d3d:$idxStr',
                  '-init_hw_device',
                  'qsv=hw@d3d',
                ],
                '-hwaccel',
                'qsv',
                '-c:v',
                qsvCodec,
              ],
              vfArg: cpuVf,
            ),
          _DecodeProfile(
            backend: DecoderBackend.gpuDecode,
            name: 'qsv',
            inputArgs: ['-hwaccel', 'qsv'],
            vfArg: cpuVf,
          ),
          cpuProfile,
        ];

      case DecodeModePreference.cudaScale:
        final vf = _buildVf(
          scaleBackend: scaleBackend,
          tileWidth: tileWidth,
          hwDownloadFormat: hwDownloadFormat,
          defaultGpuQsv: false,
          defaultGpuCuda: true,
        );
        return [
          if (cuvidCodec != null)
            _DecodeProfile(
              backend: DecoderBackend.gpuDecode,
              name: '$cuvidCodec+hw',
              inputArgs: [
                '-hwaccel',
                'cuda',
                '-hwaccel_output_format',
                'cuda',
                '-c:v',
                cuvidCodec,
              ],
              vfArg: vf,
            ),
          _DecodeProfile(
            backend: DecoderBackend.gpuDecode,
            name: 'cuda+hw',
            inputArgs: ['-hwaccel', 'cuda', '-hwaccel_output_format', 'cuda'],
            vfArg: vf,
          ),
          cpuProfile,
        ];

      case DecodeModePreference.cuda:
        return [
          if (cuvidCodec != null)
            _DecodeProfile(
              backend: DecoderBackend.gpuDecode,
              name: cuvidCodec,
              inputArgs: ['-hwaccel', 'cuda', '-c:v', cuvidCodec],
              vfArg: cpuVf,
            ),
          _DecodeProfile(
            backend: DecoderBackend.gpuDecode,
            name: 'cuda',
            inputArgs: ['-hwaccel', 'cuda'],
            vfArg: cpuVf,
          ),
          cpuProfile,
        ];

      case DecodeModePreference.d3d12va:
        return [
          _DecodeProfile(
            backend: DecoderBackend.gpuAccel,
            name: idxStr != null ? 'd3d12va#$idxStr' : 'd3d12va',
            inputArgs: [
              '-hwaccel',
              'd3d12va',
              if (idxStr != null) ...['-hwaccel_device', idxStr],
            ],
            vfArg: cpuVf,
          ),
          cpuProfile,
        ];

      case DecodeModePreference.d3d11va:
        return [
          _DecodeProfile(
            backend: DecoderBackend.gpuAccel,
            name: idxStr != null ? 'd3d11va#$idxStr' : 'd3d11va',
            inputArgs: [
              '-hwaccel',
              'd3d11va',
              if (idxStr != null) ...['-hwaccel_device', idxStr],
            ],
            vfArg: cpuVf,
          ),
          cpuProfile,
        ];

      case DecodeModePreference.dxva2:
        return [
          _DecodeProfile(
            backend: DecoderBackend.gpuAccel,
            name: idxStr != null ? 'dxva2#$idxStr' : 'dxva2',
            inputArgs: [
              '-hwaccel',
              'dxva2',
              if (idxStr != null) ...['-hwaccel_device', idxStr],
            ],
            vfArg: cpuVf,
          ),
          cpuProfile,
        ];

      case DecodeModePreference.vulkan:
        return [
          _DecodeProfile(
            backend: DecoderBackend.gpuDecode,
            name: 'vulkan',
            inputArgs: ['-hwaccel', 'vulkan'],
            vfArg: cpuVf,
          ),
          cpuProfile,
        ];

      case DecodeModePreference.auto:
        return [cpuProfile];
    }
  }

  static List<_DecodeProfile> _profilesForGpu(
    GpuDevice gpu,
    String codecUpper,
    int tileWidth,
    ScaleBackendPreference scaleBackend,
    HwDownloadFormatPreference hwDownloadFormat,
  ) {
    final idxStr = gpu.adapterIndex.toString();
    final qsvCodec = _qsvCodecFor(codecUpper);
    final cuvidCodec = _cuvidCodecFor(codecUpper);

    final cpuVf = _buildVf(
      scaleBackend: scaleBackend,
      tileWidth: tileWidth,
      hwDownloadFormat: hwDownloadFormat,
      defaultGpuQsv: false,
      defaultGpuCuda: false,
    );

    switch (gpu.vendor) {
      case GpuVendor.nvidia:
        final cudaVf = _buildVf(
          scaleBackend: scaleBackend,
          tileWidth: tileWidth,
          hwDownloadFormat: hwDownloadFormat,
          defaultGpuQsv: false,
          defaultGpuCuda: true,
        );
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
              vfArg: cudaVf,
            ),
          _DecodeProfile(
            backend: DecoderBackend.gpuDecode,
            name: 'cuda',
            inputArgs: ['-hwaccel', 'cuda'],
            vfArg: cpuVf,
          ),
          _DecodeProfile(
            backend: DecoderBackend.gpuAccel,
            name: 'd3d11va#$idxStr',
            inputArgs: ['-hwaccel', 'd3d11va', '-hwaccel_device', idxStr],
            vfArg: cpuVf,
          ),
        ];

      case GpuVendor.intel:
        final qsvVf = _buildVf(
          scaleBackend: scaleBackend,
          tileWidth: tileWidth,
          hwDownloadFormat: hwDownloadFormat,
          defaultGpuQsv: true,
          defaultGpuCuda: false,
        );
        return [
          // D3D11VA has minimal per-process init overhead and benchmarked fastest on Intel Arc
          _DecodeProfile(
            backend: DecoderBackend.gpuAccel,
            name: 'd3d11va#$idxStr',
            inputArgs: ['-hwaccel', 'd3d11va', '-hwaccel_device', idxStr],
            vfArg: cpuVf,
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
              vfArg: cpuVf,
            ),
          _DecodeProfile(
            backend: DecoderBackend.gpuDecode,
            name: 'qsv',
            inputArgs: ['-hwaccel', 'qsv'],
            vfArg: cpuVf,
          ),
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
              vfArg: qsvVf,
            ),
          _DecodeProfile(
            backend: DecoderBackend.gpuAccel,
            name: 'd3d12va#$idxStr',
            inputArgs: ['-hwaccel', 'd3d12va', '-hwaccel_device', idxStr],
            vfArg: cpuVf,
          ),
        ];

      case GpuVendor.amd:
      case GpuVendor.other:
        return [
          _DecodeProfile(
            backend: DecoderBackend.gpuAccel,
            name: 'd3d11va#$idxStr',
            inputArgs: ['-hwaccel', 'd3d11va', '-hwaccel_device', idxStr],
            vfArg: cpuVf,
          ),
          _DecodeProfile(
            backend: DecoderBackend.gpuAccel,
            name: 'd3d12va#$idxStr',
            inputArgs: ['-hwaccel', 'd3d12va', '-hwaccel_device', idxStr],
            vfArg: cpuVf,
          ),
          _DecodeProfile(
            backend: DecoderBackend.gpuAccel,
            name: 'dxva2#$idxStr',
            inputArgs: ['-hwaccel', 'dxva2', '-hwaccel_device', idxStr],
            vfArg: cpuVf,
          ),
        ];
    }
  }

  static List<_DecodeProfile> _buildAccurateProfiles({
    required String codecUpper,
    required int tileWidth,
    required List<GpuDevice> detectedGpus,
    required String selectedGpuId,
    required DecodeModePreference selectedDecodeMode,
    required ScaleBackendPreference scaleBackend,
    required HwDownloadFormatPreference hwDownloadFormat,
  }) {
    if (selectedDecodeMode != DecodeModePreference.auto) {
      return _profilesForManualMode(
        mode: selectedDecodeMode,
        codecUpper: codecUpper,
        tileWidth: tileWidth,
        adapterIndex: _resolveTargetAdapterIndex(detectedGpus, selectedGpuId),
        scaleBackend: scaleBackend,
        hwDownloadFormat: hwDownloadFormat,
      );
    }

    final cpuVf = _buildVf(
      scaleBackend: scaleBackend,
      tileWidth: tileWidth,
      hwDownloadFormat: hwDownloadFormat,
      defaultGpuQsv: false,
      defaultGpuCuda: false,
    );
    final profiles = <_DecodeProfile>[];

    if (selectedGpuId.isNotEmpty) {
      final matched = detectedGpus.where((g) => g.id == selectedGpuId).toList();
      if (matched.isNotEmpty) {
        profiles.addAll(_profilesForGpu(
          matched.first,
          codecUpper,
          tileWidth,
          scaleBackend,
          hwDownloadFormat,
        ));
      }
    } else if (detectedGpus.isNotEmpty) {
      final ordered = List<GpuDevice>.from(detectedGpus)
        ..sort((a, b) {
          if (a.isIntegrated != b.isIntegrated) {
            return a.isIntegrated ? 1 : -1;
          }
          return a.adapterIndex.compareTo(b.adapterIndex);
        });
      for (final gpu in ordered) {
        profiles.addAll(_profilesForGpu(
          gpu,
          codecUpper,
          tileWidth,
          scaleBackend,
          hwDownloadFormat,
        ));
      }
    } else {
      final qsvCodec = _qsvCodecFor(codecUpper);
      final cuvidCodec = _cuvidCodecFor(codecUpper);
      if (cuvidCodec != null) {
        profiles.add(
          _DecodeProfile(
            backend: DecoderBackend.gpuDecode,
            name: cuvidCodec,
            inputArgs: ['-hwaccel', 'cuda', '-c:v', cuvidCodec],
            vfArg: cpuVf,
          ),
        );
      }
      profiles.add(
        _DecodeProfile(
          backend: DecoderBackend.gpuDecode,
          name: 'cuda',
          inputArgs: ['-hwaccel', 'cuda'],
          vfArg: cpuVf,
        ),
      );
      if (qsvCodec != null) {
        profiles.add(
          _DecodeProfile(
            backend: DecoderBackend.gpuDecode,
            name: qsvCodec,
            inputArgs: ['-hwaccel', 'qsv', '-c:v', qsvCodec],
            vfArg: cpuVf,
          ),
        );
      }
      profiles.addAll([
        _DecodeProfile(
          backend: DecoderBackend.gpuDecode,
          name: 'qsv',
          inputArgs: ['-hwaccel', 'qsv'],
          vfArg: cpuVf,
        ),
        _DecodeProfile(
          backend: DecoderBackend.gpuAccel,
          name: 'd3d12va',
          inputArgs: ['-hwaccel', 'd3d12va'],
          vfArg: cpuVf,
        ),
        _DecodeProfile(
          backend: DecoderBackend.gpuAccel,
          name: 'd3d11va',
          inputArgs: ['-hwaccel', 'd3d11va'],
          vfArg: cpuVf,
        ),
        _DecodeProfile(
          backend: DecoderBackend.gpuAccel,
          name: 'dxva2',
          inputArgs: ['-hwaccel', 'dxva2'],
          vfArg: cpuVf,
        ),
      ]);
    }

    profiles.add(
      _DecodeProfile(
        backend: DecoderBackend.cpuDecode,
        name: 'cpu',
        inputArgs: const [],
        vfArg: 'scale=$tileWidth:-2:flags=fast_bilinear',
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

    final cpuProfile = _DecodeProfile(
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
    final profiles = _buildAccurateProfiles(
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
    required List<_DecodeProfile> profiles,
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
    required _DecodeProfile profile,
    required SeekStrategyPreference seekStrategy,
    required PipeFormatPreference pipeFormat,
    required int workerConcurrency,
    int startIndex = 0,
    _DecodeProfile? fallbackCpuProfile,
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
    required _DecodeProfile profile,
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

  final _DecodeProfile profile;
  Uint8List? firstFrameBytes;
}
