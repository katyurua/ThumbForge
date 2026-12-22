import 'dart:ui' as ui;
import '../services/app_logger.dart';

enum DecoderBackend {
  keyframeFast,
  gpuDecode,
  gpuAccel,
  cpuDecode;
}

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
    try {
      AppLogger.debug(
        'ExtractedFrame.dispose() idx=$index ts=${timestampSec.toStringAsFixed(3)}',
        tag: 'IMAGE',
      );
      image.dispose();
    } catch (e, st) {
      AppLogger.error(
        'ExtractedFrame.dispose() failed idx=$index',
        e,
        st,
        'IMAGE',
      );
    }
  }
}

class VideoItem {
  VideoItem({
    required this.path,
    required this.name,
    this.metadata,
    this.frames = const [],
    this.extractedSignature = '',
    this.isLoading = false,
    this.error,
    this.extractionMs,
    this.decoderBackend,
    this.decoderDetail,
  });

  final String path;
  final String name;
  VideoMetadata? metadata;
  List<ExtractedFrame> frames;
  String extractedSignature;
  bool isLoading;
  String? error;
  int? extractionMs;
  DecoderBackend? decoderBackend;
  String? decoderDetail;

  void disposeFrames() {
    if (frames.isEmpty) {
      extractedSignature = '';
      return;
    }
    AppLogger.debug(
      'VideoItem.disposeFrames() name="$name" count=${frames.length}',
      tag: 'IMAGE',
    );
    for (final f in frames) {
      f.dispose();
    }
    frames = const [];
    extractedSignature = '';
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
