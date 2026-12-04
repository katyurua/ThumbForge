import '../models/app_enums.dart';
import '../models/video_item.dart';
import 'gpu_detector.dart';

class DecodeProfile {
  const DecodeProfile({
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

class DecodeProfileBuilder {
  DecodeProfileBuilder._();

  static String? qsvCodecFor(String codecUpper) {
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

  static String? cuvidCodecFor(String codecUpper) {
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

  static String buildVf({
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

  static int? resolveTargetAdapterIndex(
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

  static List<DecodeProfile> buildAccurateProfiles({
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
        adapterIndex: resolveTargetAdapterIndex(detectedGpus, selectedGpuId),
        scaleBackend: scaleBackend,
        hwDownloadFormat: hwDownloadFormat,
      );
    }

    final cpuVf = buildVf(
      scaleBackend: scaleBackend,
      tileWidth: tileWidth,
      hwDownloadFormat: hwDownloadFormat,
      defaultGpuQsv: false,
      defaultGpuCuda: false,
    );
    final profiles = <DecodeProfile>[];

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
      final qsvCodec = qsvCodecFor(codecUpper);
      final cuvidCodec = cuvidCodecFor(codecUpper);
      if (cuvidCodec != null) {
        profiles.add(DecodeProfile(
          backend: DecoderBackend.gpuDecode,
          name: cuvidCodec,
          inputArgs: ['-hwaccel', 'cuda', '-c:v', cuvidCodec],
          vfArg: cpuVf,
        ));
      }
      profiles.add(DecodeProfile(
        backend: DecoderBackend.gpuDecode,
        name: 'cuda',
        inputArgs: const ['-hwaccel', 'cuda'],
        vfArg: cpuVf,
      ));
      if (qsvCodec != null) {
        profiles.add(DecodeProfile(
          backend: DecoderBackend.gpuDecode,
          name: qsvCodec,
          inputArgs: ['-hwaccel', 'qsv', '-c:v', qsvCodec],
          vfArg: cpuVf,
        ));
      }
      profiles.addAll([
        DecodeProfile(
          backend: DecoderBackend.gpuAccel,
          name: 'd3d11va',
          inputArgs: const ['-hwaccel', 'd3d11va'],
          vfArg: cpuVf,
        ),
        DecodeProfile(
          backend: DecoderBackend.gpuDecode,
          name: 'qsv',
          inputArgs: const ['-hwaccel', 'qsv'],
          vfArg: cpuVf,
        ),
        DecodeProfile(
          backend: DecoderBackend.gpuAccel,
          name: 'd3d12va',
          inputArgs: const ['-hwaccel', 'd3d12va'],
          vfArg: cpuVf,
        ),
        DecodeProfile(
          backend: DecoderBackend.gpuAccel,
          name: 'dxva2',
          inputArgs: const ['-hwaccel', 'dxva2'],
          vfArg: cpuVf,
        ),
      ]);
    }

    profiles.add(DecodeProfile(
      backend: DecoderBackend.cpuDecode,
      name: 'cpu',
      inputArgs: const [],
      vfArg: 'scale=$tileWidth:-2:flags=fast_bilinear',
    ));

    return profiles;
  }

  static List<DecodeProfile> _profilesForManualMode({
    required DecodeModePreference mode,
    required String codecUpper,
    required int tileWidth,
    required int? adapterIndex,
    required ScaleBackendPreference scaleBackend,
    required HwDownloadFormatPreference hwDownloadFormat,
  }) {
    final qsvCodec = qsvCodecFor(codecUpper);
    final cuvidCodec = cuvidCodecFor(codecUpper);
    final idxStr = adapterIndex?.toString();

    final cpuVf = buildVf(
      scaleBackend: scaleBackend,
      tileWidth: tileWidth,
      hwDownloadFormat: hwDownloadFormat,
      defaultGpuQsv: false,
      defaultGpuCuda: false,
    );

    final cpuProfile = DecodeProfile(
      backend: DecoderBackend.cpuDecode,
      name: 'cpu',
      inputArgs: const [],
      vfArg: 'scale=$tileWidth:-2:flags=fast_bilinear',
    );

    switch (mode) {
      case DecodeModePreference.cpu:
        return [
          DecodeProfile(
            backend: DecoderBackend.cpuDecode,
            name: 'cpu',
            inputArgs: const [],
            vfArg: cpuVf,
          ),
        ];
      case DecodeModePreference.qsvScale:
        final vf = buildVf(
          scaleBackend: scaleBackend,
          tileWidth: tileWidth,
          hwDownloadFormat: hwDownloadFormat,
          defaultGpuQsv: true,
          defaultGpuCuda: false,
        );
        return [
          if (qsvCodec != null)
            DecodeProfile(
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
          DecodeProfile(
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
            DecodeProfile(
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
          DecodeProfile(
            backend: DecoderBackend.gpuDecode,
            name: 'qsv',
            inputArgs: const ['-hwaccel', 'qsv'],
            vfArg: cpuVf,
          ),
          cpuProfile,
        ];
      case DecodeModePreference.cudaScale:
        final vf = buildVf(
          scaleBackend: scaleBackend,
          tileWidth: tileWidth,
          hwDownloadFormat: hwDownloadFormat,
          defaultGpuQsv: false,
          defaultGpuCuda: true,
        );
        return [
          if (cuvidCodec != null)
            DecodeProfile(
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
          DecodeProfile(
            backend: DecoderBackend.gpuDecode,
            name: 'cuda+hw',
            inputArgs: const [
              '-hwaccel',
              'cuda',
              '-hwaccel_output_format',
              'cuda',
            ],
            vfArg: vf,
          ),
          cpuProfile,
        ];
      case DecodeModePreference.cuda:
        return [
          if (cuvidCodec != null)
            DecodeProfile(
              backend: DecoderBackend.gpuDecode,
              name: cuvidCodec,
              inputArgs: ['-hwaccel', 'cuda', '-c:v', cuvidCodec],
              vfArg: cpuVf,
            ),
          DecodeProfile(
            backend: DecoderBackend.gpuDecode,
            name: 'cuda',
            inputArgs: const ['-hwaccel', 'cuda'],
            vfArg: cpuVf,
          ),
          cpuProfile,
        ];
      case DecodeModePreference.d3d12va:
        return [
          DecodeProfile(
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
          DecodeProfile(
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
          DecodeProfile(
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
          DecodeProfile(
            backend: DecoderBackend.gpuDecode,
            name: 'vulkan',
            inputArgs: const ['-hwaccel', 'vulkan'],
            vfArg: cpuVf,
          ),
          cpuProfile,
        ];
      case DecodeModePreference.auto:
        return [cpuProfile];
    }
  }

  static List<DecodeProfile> _profilesForGpu(
    GpuDevice gpu,
    String codecUpper,
    int tileWidth,
    ScaleBackendPreference scaleBackend,
    HwDownloadFormatPreference hwDownloadFormat,
  ) {
    final idxStr = gpu.adapterIndex.toString();
    final qsvCodec = qsvCodecFor(codecUpper);
    final cuvidCodec = cuvidCodecFor(codecUpper);

    final cpuVf = buildVf(
      scaleBackend: scaleBackend,
      tileWidth: tileWidth,
      hwDownloadFormat: hwDownloadFormat,
      defaultGpuQsv: false,
      defaultGpuCuda: false,
    );

    switch (gpu.vendor) {
      case GpuVendor.nvidia:
        final cudaVf = buildVf(
          scaleBackend: scaleBackend,
          tileWidth: tileWidth,
          hwDownloadFormat: hwDownloadFormat,
          defaultGpuQsv: false,
          defaultGpuCuda: true,
        );
        return [
          if (cuvidCodec != null)
            DecodeProfile(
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
          DecodeProfile(
            backend: DecoderBackend.gpuDecode,
            name: 'cuda',
            inputArgs: const ['-hwaccel', 'cuda'],
            vfArg: cpuVf,
          ),
          DecodeProfile(
            backend: DecoderBackend.gpuAccel,
            name: 'd3d11va#$idxStr',
            inputArgs: ['-hwaccel', 'd3d11va', '-hwaccel_device', idxStr],
            vfArg: cpuVf,
          ),
        ];

      case GpuVendor.intel:
        final qsvVf = buildVf(
          scaleBackend: scaleBackend,
          tileWidth: tileWidth,
          hwDownloadFormat: hwDownloadFormat,
          defaultGpuQsv: true,
          defaultGpuCuda: false,
        );
        return [
          DecodeProfile(
            backend: DecoderBackend.gpuAccel,
            name: 'd3d11va#$idxStr',
            inputArgs: ['-hwaccel', 'd3d11va', '-hwaccel_device', idxStr],
            vfArg: cpuVf,
          ),
          if (qsvCodec != null)
            DecodeProfile(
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
          DecodeProfile(
            backend: DecoderBackend.gpuDecode,
            name: 'qsv',
            inputArgs: const ['-hwaccel', 'qsv'],
            vfArg: cpuVf,
          ),
          if (qsvCodec != null)
            DecodeProfile(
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
          DecodeProfile(
            backend: DecoderBackend.gpuAccel,
            name: 'd3d12va#$idxStr',
            inputArgs: ['-hwaccel', 'd3d12va', '-hwaccel_device', idxStr],
            vfArg: cpuVf,
          ),
        ];

      case GpuVendor.amd:
      case GpuVendor.other:
        return [
          DecodeProfile(
            backend: DecoderBackend.gpuAccel,
            name: 'd3d11va#$idxStr',
            inputArgs: ['-hwaccel', 'd3d11va', '-hwaccel_device', idxStr],
            vfArg: cpuVf,
          ),
          DecodeProfile(
            backend: DecoderBackend.gpuAccel,
            name: 'd3d12va#$idxStr',
            inputArgs: ['-hwaccel', 'd3d12va', '-hwaccel_device', idxStr],
            vfArg: cpuVf,
          ),
          DecodeProfile(
            backend: DecoderBackend.gpuAccel,
            name: 'dxva2#$idxStr',
            inputArgs: ['-hwaccel', 'dxva2', '-hwaccel_device', idxStr],
            vfArg: cpuVf,
          ),
        ];
    }
  }
}
