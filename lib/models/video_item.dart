import 'dart:ui' as ui;

class VideoMetadata {
  const VideoMetadata({
    required this.durationSec,
    required this.width,
    required this.height,
    required this.codec,
    required this.fileSizeBytes,
    this.bitRate = 0,
  });

  final double durationSec;
  final int width;
  final int height;
  final String codec;
  final int fileSizeBytes;
  final int bitRate;

  String get resolutionText => '${width}x$height';

  String get formattedDuration => formatTimestamp(durationSec);

  String get formattedFileSize {
    if (fileSizeBytes < 1024) return '$fileSizeBytes B';
    if (fileSizeBytes < 1024 * 1024) {
      return '${(fileSizeBytes / 1024).toStringAsFixed(1)} KB';
    }
    if (fileSizeBytes < 1024 * 1024 * 1024) {
      return '${(fileSizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(fileSizeBytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }
}

class ExtractedFrame {
  const ExtractedFrame({
    required this.index,
    required this.timestampSec,
    required this.image,
  });

  final int index;
  final double timestampSec;
  final ui.Image image;

  void dispose() {
    image.dispose();
  }
}

class VideoItem {
  VideoItem({
    required this.path,
    required this.name,
    this.metadata,
    this.frames = const [],
    this.extractedCount = 0,
    this.extractedTileWidth = 0,
    this.isLoading = false,
    this.error,
    this.extractionMs,
  });

  final String path;
  final String name;
  VideoMetadata? metadata;
  List<ExtractedFrame> frames;
  int extractedCount;
  int extractedTileWidth;
  bool isLoading;
  String? error;
  int? extractionMs;

  void disposeFrames() {
    for (final f in frames) {
      f.dispose();
    }
    frames = const [];
    extractedCount = 0;
    extractedTileWidth = 0;
  }
}

String formatTimestamp(double seconds) {
  final total = seconds.isNaN || seconds < 0 ? 0 : seconds.floor();
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  if (h > 0) {
    return '${two(h)}:${two(m)}:${two(s)}';
  }
  return '${two(m)}:${two(s)}';
}
