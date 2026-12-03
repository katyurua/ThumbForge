import 'dart:convert';
import 'dart:math' as math;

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

/// 5 distinct background color presets (no duplicates).
const List<int> kBackgroundColorPresets = [
  0xFF0A0B0E, // 深邃黑
  0xFF1E293B, // 石板蓝灰
  0xFF2D2640, // 暗夜紫灰
  0xFFD1D5DB, // 中性浅灰
  0xFFFFFFFF, // 纯白
];

/// Computed layout metrics so output width + remainder padding are exact to 1px.
class GridLayoutMetrics {
  const GridLayoutMetrics({
    required this.tileWidth,
    required this.leftPadding,
    required this.rightPadding,
    required this.topBottomPadding,
    required this.spacing,
    required this.totalWidth,
  });

  final int tileWidth;
  final int leftPadding;
  final int rightPadding;
  final int topBottomPadding;
  final int spacing;
  final int totalWidth;
}

class ThumbnailConfig {
  const ThumbnailConfig({
    this.columns = 3,
    this.rows = 4,
    this.useOutputWidth = false,
    this.outputWidth = 1920,
    this.tileWidth = 480,
    this.spacing = 8,
    this.padding = 16,
    this.enableRoundedCorners = true,
    this.cornerRadius = 6,
    this.backgroundColorValue = 0xFF0A0B0E,
    this.showHeader = true,
    this.showTimestamps = true,
    this.autoGenerateAllPreviews = false,
    this.accurateMode = false,
    this.intervalSeconds = 10.0,
    this.selectedGpuId = '',
    this.outputFormat = OutputFormat.png,
    this.quality = 88,
    this.webpLossless = false,
    this.outputDirMode = OutputDirectoryMode.sameAsVideo,
    this.customOutputDir = '',
  });

  final int columns;
  final int rows;
  final bool useOutputWidth;
  final int outputWidth;
  final int tileWidth;
  final int spacing;
  final int padding;
  final bool enableRoundedCorners;
  final int cornerRadius;
  final int backgroundColorValue;
  final bool showHeader;
  final bool showTimestamps;
  final bool autoGenerateAllPreviews;
  final bool accurateMode;
  final double intervalSeconds;
  final String selectedGpuId;
  final OutputFormat outputFormat;
  final int quality;
  final bool webpLossless;
  final OutputDirectoryMode outputDirMode;
  final String customOutputDir;

  int get totalFrames => columns * rows;

  int get effectiveCornerRadius => enableRoundedCorners ? cornerRadius : 0;

  /// Calculates exact tile width and balanced left/right padding.
  /// When [useOutputWidth] is true, [tileWidth] is ignored and derived from
  /// [outputWidth]; any division remainder is split as evenly as possible
  /// between left and right borders to maximize image size and minimize borders.
  GridLayoutMetrics computeLayoutMetrics() {
    if (!useOutputWidth) {
      final totalW = padding * 2 + columns * tileWidth + (columns - 1) * spacing;
      return GridLayoutMetrics(
        tileWidth: tileWidth,
        leftPadding: padding,
        rightPadding: padding,
        topBottomPadding: padding,
        spacing: spacing,
        totalWidth: totalW,
      );
    }

    final totalGap = (columns - 1) * spacing;
    final minContent = columns * 32; // minimum 32px per tile
    final maxBasePadding = math.max(0, (outputWidth - totalGap - minContent) ~/ 2);
    final basePad = math.min(padding, maxBasePadding);
    final available = math.max(columns, outputWidth - 2 * basePad - totalGap);

    final computedTileW = available ~/ columns;
    final remainder = available % columns;
    final extraLeft = remainder ~/ 2;
    final extraRight = remainder - extraLeft;

    return GridLayoutMetrics(
      tileWidth: computedTileW,
      leftPadding: basePad + extraLeft,
      rightPadding: basePad + extraRight,
      topBottomPadding: basePad,
      spacing: spacing,
      totalWidth: outputWidth,
    );
  }

  int get effectiveTileWidth => computeLayoutMetrics().tileWidth;

  ThumbnailConfig copyWith({
    int? columns,
    int? rows,
    bool? useOutputWidth,
    int? outputWidth,
    int? tileWidth,
    int? spacing,
    int? padding,
    bool? enableRoundedCorners,
    int? cornerRadius,
    int? backgroundColorValue,
    bool? showHeader,
    bool? showTimestamps,
    bool? autoGenerateAllPreviews,
    bool? accurateMode,
    double? intervalSeconds,
    String? selectedGpuId,
    OutputFormat? outputFormat,
    int? quality,
    bool? webpLossless,
    OutputDirectoryMode? outputDirMode,
    String? customOutputDir,
  }) {
    return ThumbnailConfig(
      columns: columns ?? this.columns,
      rows: rows ?? this.rows,
      useOutputWidth: useOutputWidth ?? this.useOutputWidth,
      outputWidth: outputWidth ?? this.outputWidth,
      tileWidth: tileWidth ?? this.tileWidth,
      spacing: spacing ?? this.spacing,
      padding: padding ?? this.padding,
      enableRoundedCorners: enableRoundedCorners ?? this.enableRoundedCorners,
      cornerRadius: cornerRadius ?? this.cornerRadius,
      backgroundColorValue: backgroundColorValue ?? this.backgroundColorValue,
      showHeader: showHeader ?? this.showHeader,
      showTimestamps: showTimestamps ?? this.showTimestamps,
      autoGenerateAllPreviews:
          autoGenerateAllPreviews ?? this.autoGenerateAllPreviews,
      accurateMode: accurateMode ?? this.accurateMode,
      intervalSeconds: intervalSeconds ?? this.intervalSeconds,
      selectedGpuId: selectedGpuId ?? this.selectedGpuId,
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
        'useOutputWidth': useOutputWidth,
        'outputWidth': outputWidth,
        'tileWidth': tileWidth,
        'spacing': spacing,
        'padding': padding,
        'enableRoundedCorners': enableRoundedCorners,
        'cornerRadius': cornerRadius,
        'backgroundColorValue': backgroundColorValue,
        'showHeader': showHeader,
        'showTimestamps': showTimestamps,
        'autoGenerateAllPreviews': autoGenerateAllPreviews,
        'accurateMode': accurateMode,
        'intervalSeconds': intervalSeconds,
        'selectedGpuId': selectedGpuId,
        'outputFormat': outputFormat.name,
        'quality': quality,
        'webpLossless': webpLossless,
        'outputDirMode': outputDirMode.name,
        'customOutputDir': customOutputDir,
      };

  factory ThumbnailConfig.fromJson(Map<String, dynamic> json) {
    final rawBg = json['backgroundColorValue'] as int? ?? 0xFF0A0B0E;
    final bg = rawBg == 0xFF12141A ? 0xFF0A0B0E : rawBg;
    return ThumbnailConfig(
      columns: (json['columns'] as int? ?? 3).clamp(1, 10),
      rows: (json['rows'] as int? ?? 4).clamp(1, 12),
      useOutputWidth: json['useOutputWidth'] as bool? ?? false,
      outputWidth: (json['outputWidth'] as int? ?? 1920).clamp(480, 7680),
      tileWidth: (json['tileWidth'] as int? ?? 480).clamp(160, 1280),
      spacing: (json['spacing'] as int? ?? 8).clamp(0, 48),
      padding: (json['padding'] as int? ?? 16).clamp(0, 64),
      enableRoundedCorners: json['enableRoundedCorners'] as bool? ?? true,
      cornerRadius: (json['cornerRadius'] as int? ?? 6).clamp(0, 24),
      backgroundColorValue: bg,
      showHeader: json['showHeader'] as bool? ?? true,
      showTimestamps: json['showTimestamps'] as bool? ?? true,
      autoGenerateAllPreviews:
          json['autoGenerateAllPreviews'] as bool? ?? false,
      accurateMode: json['accurateMode'] as bool? ?? false,
      intervalSeconds:
          ((json['intervalSeconds'] as num?)?.toDouble() ?? 10.0)
              .clamp(1.0, 3600.0),
      selectedGpuId: json['selectedGpuId'] as String? ?? '',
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
