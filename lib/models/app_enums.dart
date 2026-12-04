enum OutputFormat {
  png('png', 'PNG', supportsQuality: false),
  jpg('jpg', 'JPG', supportsQuality: true),
  webp('webp', 'WebP', supportsQuality: true),
  bmp('bmp', 'BMP', supportsQuality: false),
  tiff('tiff', 'TIFF', supportsQuality: false);

  const OutputFormat(
    this.extension,
    this.label, {
    required this.supportsQuality,
  });

  final String extension;
  final String label;
  final bool supportsQuality;

  static OutputFormat fromString(String? value) {
    return OutputFormat.values.firstWhere(
      (e) => e.name == value,
      orElse: () => OutputFormat.png,
    );
  }
}

enum OutputDirectoryMode {
  sameAsVideo,
  portableOutput,
  custom;

  static OutputDirectoryMode fromString(String? value) {
    return OutputDirectoryMode.values.firstWhere(
      (e) => e.name == value,
      orElse: () => OutputDirectoryMode.sameAsVideo,
    );
  }
}

enum DecodeModePreference {
  auto,
  qsvScale,
  qsv,
  cudaScale,
  cuda,
  d3d12va,
  d3d11va,
  dxva2,
  vulkan,
  cpu;

  static DecodeModePreference fromString(String? value) {
    return DecodeModePreference.values.firstWhere(
      (e) => e.name == value,
      orElse: () => DecodeModePreference.auto,
    );
  }
}

enum ScaleBackendPreference {
  auto,
  gpuQsv,
  gpuCuda,
  gpuVulkan,
  gpuLibplacebo,
  cpuFastBilinear,
  cpuBilinear,
  cpuBicubic,
  cpuLanczos;

  static ScaleBackendPreference fromString(String? value) {
    return ScaleBackendPreference.values.firstWhere(
      (e) => e.name == value,
      orElse: () => ScaleBackendPreference.auto,
    );
  }
}

enum SeekStrategyPreference {
  fastInputSeek,
  accurateOutputSeek,
  noAccurateSeek;

  static SeekStrategyPreference fromString(String? value) {
    return SeekStrategyPreference.values.firstWhere(
      (e) => e.name == value,
      orElse: () => SeekStrategyPreference.fastInputSeek,
    );
  }
}

enum PipeFormatPreference {
  bmp,
  png,
  mjpeg;

  static PipeFormatPreference fromString(String? value) {
    return PipeFormatPreference.values.firstWhere(
      (e) => e.name == value,
      orElse: () => PipeFormatPreference.bmp,
    );
  }
}

enum HwDownloadFormatPreference {
  nv12,
  bgr0,
  yuv420p;

  static HwDownloadFormatPreference fromString(String? value) {
    return HwDownloadFormatPreference.values.firstWhere(
      (e) => e.name == value,
      orElse: () => HwDownloadFormatPreference.nv12,
    );
  }
}
