import 'dart:convert';

enum OutputFormat {
  png('png', 'PNG', '无损通用 (默认)', supportsQuality: false),
  jpg('jpg', 'JPG', '高压缩体积小', supportsQuality: true),
  webp('webp', 'WebP', 'LibWebP 高效编码', supportsQuality: true),
  bmp('bmp', 'BMP', '无压缩位图', supportsQuality: false),
  tiff('tiff', 'TIFF', '高保真归档', supportsQuality: false);

  const OutputFormat(
    this.extension,
    this.label,
    this.description, {
    required this.supportsQuality,
  });

  final String extension;
  final String label;
  final String description;
  final bool supportsQuality;

  static OutputFormat fromString(String? value) {
    return OutputFormat.values.firstWhere(
      (e) => e.name == value,
      orElse: () => OutputFormat.png,
    );
  }
}

enum OutputDirectoryMode {
  sameAsVideo('视频所在目录'),
  portableOutput('工具目录 /output'),
  custom('自定义目录');

  const OutputDirectoryMode(this.label);
  final String label;

  static OutputDirectoryMode fromString(String? value) {
    return OutputDirectoryMode.values.firstWhere(
      (e) => e.name == value,
      orElse: () => OutputDirectoryMode.sameAsVideo,
    );
  }
}

class ThumbnailConfig {
  const ThumbnailConfig({
    this.columns = 3,
    this.rows = 4,
    this.tileWidth = 480,
    this.spacing = 8,
    this.padding = 16,
    this.cornerRadius = 6,
    this.backgroundColorValue = 0xFF12141A,
    this.showHeader = true,
    this.showTimestamps = true,
    this.outputFormat = OutputFormat.png,
    this.quality = 88,
    this.webpLossless = false,
    this.outputDirMode = OutputDirectoryMode.sameAsVideo,
    this.customOutputDir = '',
  });

  final int columns;
  final int rows;
  final int tileWidth;
  final int spacing;
  final int padding;
  final int cornerRadius;
  final int backgroundColorValue;
  final bool showHeader;
  final bool showTimestamps;
  final OutputFormat outputFormat;
  final int quality;
  final bool webpLossless;
  final OutputDirectoryMode outputDirMode;
  final String customOutputDir;

  int get totalFrames => columns * rows;

  ThumbnailConfig copyWith({
    int? columns,
    int? rows,
    int? tileWidth,
    int? spacing,
    int? padding,
    int? cornerRadius,
    int? backgroundColorValue,
    bool? showHeader,
    bool? showTimestamps,
    OutputFormat? outputFormat,
    int? quality,
    bool? webpLossless,
    OutputDirectoryMode? outputDirMode,
    String? customOutputDir,
  }) {
    return ThumbnailConfig(
      columns: columns ?? this.columns,
      rows: rows ?? this.rows,
      tileWidth: tileWidth ?? this.tileWidth,
      spacing: spacing ?? this.spacing,
      padding: padding ?? this.padding,
      cornerRadius: cornerRadius ?? this.cornerRadius,
      backgroundColorValue: backgroundColorValue ?? this.backgroundColorValue,
      showHeader: showHeader ?? this.showHeader,
      showTimestamps: showTimestamps ?? this.showTimestamps,
      outputFormat: outputFormat ?? this.outputFormat,
      quality: quality ?? this.quality,
      webpLossless: webpLossless ?? this.webpLossless,
      outputDirMode: outputDirMode ?? this.outputDirMode,
      customOutputDir: customOutputDir ?? this.customOutputDir,
    );
  }

  Map<String, dynamic> toJson() => {
        'columns': columns,
        'rows': rows,
        'tileWidth': tileWidth,
        'spacing': spacing,
        'padding': padding,
        'cornerRadius': cornerRadius,
        'backgroundColorValue': backgroundColorValue,
        'showHeader': showHeader,
        'showTimestamps': showTimestamps,
        'outputFormat': outputFormat.name,
        'quality': quality,
        'webpLossless': webpLossless,
        'outputDirMode': outputDirMode.name,
        'customOutputDir': customOutputDir,
      };

  factory ThumbnailConfig.fromJson(Map<String, dynamic> json) {
    return ThumbnailConfig(
      columns: (json['columns'] as int? ?? 3).clamp(1, 10),
      rows: (json['rows'] as int? ?? 4).clamp(1, 12),
      tileWidth: (json['tileWidth'] as int? ?? 480).clamp(160, 1280),
      spacing: (json['spacing'] as int? ?? 8).clamp(0, 48),
      padding: (json['padding'] as int? ?? 16).clamp(0, 64),
      cornerRadius: (json['cornerRadius'] as int? ?? 6).clamp(0, 24),
      backgroundColorValue: json['backgroundColorValue'] as int? ?? 0xFF12141A,
      showHeader: json['showHeader'] as bool? ?? true,
      showTimestamps: json['showTimestamps'] as bool? ?? true,
      outputFormat: OutputFormat.fromString(json['outputFormat'] as String?),
      quality: (json['quality'] as int? ?? 88).clamp(10, 100),
      webpLossless: json['webpLossless'] as bool? ?? false,
      outputDirMode:
          OutputDirectoryMode.fromString(json['outputDirMode'] as String?),
      customOutputDir: json['customOutputDir'] as String? ?? '',
    );
  }

  String toPrettyJson() => const JsonEncoder.withIndent('  ').convert(toJson());
}
