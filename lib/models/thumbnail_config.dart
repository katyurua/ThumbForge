import 'dart:convert';
import 'dart:math' as math;
import '../l10n/app_localizations.dart';
import 'app_enums.dart';

export 'app_enums.dart';

/// 5 distinct background color presets (no duplicates).
const List<int> kBackgroundColorPresets = [
  0xFF0A0B0E,
  0xFF1E293B,
  0xFF2D2640,
  0xFFD1D5DB,
  0xFFFFFFFF,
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
    this.selectedDecodeMode = DecodeModePreference.auto,
    this.scaleBackend = ScaleBackendPreference.auto,
    this.seekStrategy = SeekStrategyPreference.fastInputSeek,
    this.pipeFormat = PipeFormatPreference.bmp,
    this.hwDownloadFormat = HwDownloadFormatPreference.nv12,
    this.workerConcurrency = 0,
    this.outputFormat = OutputFormat.png,
    this.quality = 88,
    this.webpLossless = false,
    this.language = AppLanguage.auto,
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
  final DecodeModePreference selectedDecodeMode;
  final ScaleBackendPreference scaleBackend;
  final SeekStrategyPreference seekStrategy;
  final PipeFormatPreference pipeFormat;
  final HwDownloadFormatPreference hwDownloadFormat;
  final int workerConcurrency;
  final OutputFormat outputFormat;
  final int quality;
  final bool webpLossless;
  final AppLanguage language;
  final OutputDirectoryMode outputDirMode;
  final String customOutputDir;

  int get totalFrames => columns * rows;

  int get effectiveCornerRadius => enableRoundedCorners ? cornerRadius : 0;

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
    final minContent = columns * 32;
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
    DecodeModePreference? selectedDecodeMode,
    ScaleBackendPreference? scaleBackend,
    SeekStrategyPreference? seekStrategy,
    PipeFormatPreference? pipeFormat,
    HwDownloadFormatPreference? hwDownloadFormat,
    int? workerConcurrency,
    OutputFormat? outputFormat,
    int? quality,
    bool? webpLossless,
    AppLanguage? language,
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
      selectedDecodeMode: selectedDecodeMode ?? this.selectedDecodeMode,
      scaleBackend: scaleBackend ?? this.scaleBackend,
      seekStrategy: seekStrategy ?? this.seekStrategy,
      pipeFormat: pipeFormat ?? this.pipeFormat,
      hwDownloadFormat: hwDownloadFormat ?? this.hwDownloadFormat,
      workerConcurrency: workerConcurrency ?? this.workerConcurrency,
      outputFormat: outputFormat ?? this.outputFormat,
      quality: quality ?? this.quality,
      webpLossless: webpLossless ?? this.webpLossless,
      language: language ?? this.language,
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
        'selectedDecodeMode': selectedDecodeMode.name,
        'scaleBackend': scaleBackend.name,
        'seekStrategy': seekStrategy.name,
        'pipeFormat': pipeFormat.name,
        'hwDownloadFormat': hwDownloadFormat.name,
        'workerConcurrency': workerConcurrency,
        'outputFormat': outputFormat.name,
        'quality': quality,
        'webpLossless': webpLossless,
        'language': language.code,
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
      selectedDecodeMode: DecodeModePreference.fromString(
          json['selectedDecodeMode'] as String?),
      scaleBackend:
          ScaleBackendPreference.fromString(json['scaleBackend'] as String?),
      seekStrategy:
          SeekStrategyPreference.fromString(json['seekStrategy'] as String?),
      pipeFormat:
          PipeFormatPreference.fromString(json['pipeFormat'] as String?),
      hwDownloadFormat: HwDownloadFormatPreference.fromString(
          json['hwDownloadFormat'] as String?),
      workerConcurrency: (json['workerConcurrency'] as int? ?? 0).clamp(0, 16),
      outputFormat: OutputFormat.fromString(json['outputFormat'] as String?),
      quality: (json['quality'] as int? ?? 88).clamp(10, 100),
      webpLossless: json['webpLossless'] as bool? ?? false,
      language: AppLanguage.fromString(json['language'] as String?),
      outputDirMode:
          OutputDirectoryMode.fromString(json['outputDirMode'] as String?),
      customOutputDir: json['customOutputDir'] as String? ?? '',
    );
  }

  String toPrettyJson() => const JsonEncoder.withIndent('  ').convert(toJson());
}
