import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import '../models/thumbnail_config.dart';
import '../models/video_item.dart';
import '../services/contact_sheet_composer.dart';
import '../services/ffmpeg_locator.dart';
import '../services/portable_storage.dart';
import '../services/thumbnail_extractor.dart';

class AppController extends ChangeNotifier {
  static const Set<String> supportedExtensions = {
    '.mp4',
    '.mkv',
    '.avi',
    '.mov',
    '.wmv',
    '.flv',
    '.webm',
    '.m4v',
    '.ts',
    '.mts',
    '.m2ts',
    '.mpg',
    '.mpeg',
    '.3gp',
    '.vob',
    '.rmvb',
  };

  FfmpegInfo ffmpegInfo = const FfmpegInfo(source: FfmpegSource.missing);
  bool isCheckingFfmpeg = true;

  ThumbnailConfig config = const ThumbnailConfig();
  final List<VideoItem> videos = [];
  int currentIndex = 0;

  ui.Image? previewImage;
  bool isRenderingPreview = false;

  bool isExporting = false;
  int exportDone = 0;
  int exportTotal = 0;
  String? statusMessage;

  CancellationToken? _activeExtractToken;
  Timer? _extractDebounce;
  int _previewGenerationId = 0;

  VideoItem? get currentVideo =>
      videos.isEmpty ? null : videos[currentIndex.clamp(0, videos.length - 1)];

  Future<void> init() async {
    config = await PortableStorage.loadConfig();
    await refreshFfmpeg();
  }

  Future<void> refreshFfmpeg() async {
    isCheckingFfmpeg = true;
    notifyListeners();
    ffmpegInfo = await FfmpegLocator.detect();
    isCheckingFfmpeg = false;
    notifyListeners();
    if (ffmpegInfo.isReady && currentVideo != null) {
      unawaited(_ensureCurrentPreview(forceExtract: false));
    }
  }

  Future<void> addVideoPaths(List<String> rawPaths) async {
    final expanded = <String>[];
    for (final raw in rawPaths) {
      final type = FileSystemEntity.typeSync(raw);
      if (type == FileSystemEntityType.directory) {
        final dir = Directory(raw);
        await for (final entity in dir.list(recursive: true, followLinks: false)) {
          if (entity is File && _isVideoFile(entity.path)) {
            expanded.add(entity.path);
          }
        }
      } else if (type == FileSystemEntityType.file && _isVideoFile(raw)) {
        expanded.add(raw);
      }
    }

    if (expanded.isEmpty) {
      statusMessage = '未检测到支持的视频文件';
      notifyListeners();
      return;
    }

    final existing = videos.map((v) => v.path.toLowerCase()).toSet();
    final wasEmpty = videos.isEmpty;
    int added = 0;

    for (final path in expanded) {
      if (existing.add(path.toLowerCase())) {
        videos.add(VideoItem(path: path, name: p.basename(path)));
        added++;
      }
    }

    if (added == 0) {
      statusMessage = '所选视频已在列表中';
      notifyListeners();
      return;
    }

    if (wasEmpty) {
      currentIndex = 0;
    }
    statusMessage = '已添加 $added 个视频';
    notifyListeners();

    if (wasEmpty || currentVideo != null) {
      await _ensureCurrentPreview(forceExtract: false);
    }
  }

  bool _isVideoFile(String path) {
    return supportedExtensions.contains(p.extension(path).toLowerCase());
  }

  void selectIndex(int index) {
    if (videos.isEmpty) return;
    currentIndex = index.clamp(0, videos.length - 1);
    notifyListeners();
    unawaited(_ensureCurrentPreview(forceExtract: false));
  }

  void previousVideo() {
    if (videos.length <= 1) return;
    currentIndex = (currentIndex - 1 + videos.length) % videos.length;
    notifyListeners();
    unawaited(_ensureCurrentPreview(forceExtract: false));
  }

  void nextVideo() {
    if (videos.length <= 1) return;
    currentIndex = (currentIndex + 1) % videos.length;
    notifyListeners();
    unawaited(_ensureCurrentPreview(forceExtract: false));
  }

  void removeVideoAt(int index) {
    if (index < 0 || index >= videos.length) return;
    final removed = videos.removeAt(index);
    removed.disposeFrames();
    if (videos.isEmpty) {
      currentIndex = 0;
      _replacePreviewImage(null);
    } else if (currentIndex >= videos.length) {
      currentIndex = videos.length - 1;
    }
    notifyListeners();
    if (videos.isNotEmpty) {
      unawaited(_ensureCurrentPreview(forceExtract: false));
    }
  }

  void clearVideos() {
    _activeExtractToken?.cancel();
    for (final v in videos) {
      v.disposeFrames();
    }
    videos.clear();
    currentIndex = 0;
    _replacePreviewImage(null);
    statusMessage = '已清空列表';
    notifyListeners();
  }

  void updateConfig(ThumbnailConfig next, {bool debounceExtract = true}) {
    final needReExtract = next.totalFrames != config.totalFrames ||
        next.tileWidth != config.tileWidth;
    config = next;
    unawaited(PortableStorage.saveConfig(config));
    notifyListeners();

    if (currentVideo == null) return;

    if (needReExtract) {
      if (debounceExtract) {
        _extractDebounce?.cancel();
        _extractDebounce = Timer(const Duration(milliseconds: 180), () {
          unawaited(_ensureCurrentPreview(forceExtract: true));
        });
      } else {
        unawaited(_ensureCurrentPreview(forceExtract: true));
      }
    } else {
      // Instant re-composite from cached frames (<15ms)!
      unawaited(_recomposePreviewOnly());
    }
  }

  Future<void> _ensureCurrentPreview({required bool forceExtract}) async {
    final item = currentVideo;
    if (item == null || !ffmpegInfo.isReady) return;

    final needExtract = forceExtract ||
        item.frames.isEmpty ||
        item.extractedCount != config.totalFrames ||
        item.extractedTileWidth != config.tileWidth;

    if (!needExtract) {
      await _recomposePreviewOnly();
      return;
    }

    _activeExtractToken?.cancel();
    final token = CancellationToken();
    _activeExtractToken = token;

    item.isLoading = true;
    item.error = null;
    notifyListeners();

    final sw = Stopwatch()..start();
    try {
      item.metadata ??= await ThumbnailExtractor.probeVideo(
        ffmpegInfo.ffprobePath!,
        item.path,
      );
      if (token.isCancelled) return;

      final newFrames = await ThumbnailExtractor.extractKeyframes(
        ffmpegPath: ffmpegInfo.ffmpegPath!,
        videoPath: item.path,
        metadata: item.metadata!,
        count: config.totalFrames,
        tileWidth: config.tileWidth,
        token: token,
      );
      if (token.isCancelled) {
        for (final f in newFrames) {
          f.dispose();
        }
        return;
      }

      item.disposeFrames();
      item.frames = newFrames;
      item.extractedCount = config.totalFrames;
      item.extractedTileWidth = config.tileWidth;
      item.extractionMs = sw.elapsedMilliseconds;
      item.isLoading = false;
      notifyListeners();

      await _recomposePreviewOnly();
    } catch (e) {
      if (token.isCancelled) return;
      item.isLoading = false;
      item.error = e.toString();
      notifyListeners();
    }
  }

  Future<void> _recomposePreviewOnly() async {
    final item = currentVideo;
    if (item == null || item.frames.isEmpty) return;

    final genId = ++_previewGenerationId;
    isRenderingPreview = true;
    notifyListeners();

    try {
      final img = await ContactSheetComposer.composeToUiImage(
        item: item,
        config: config,
      );
      if (genId != _previewGenerationId) {
        img.dispose();
        return;
      }
      _replacePreviewImage(img);
    } finally {
      if (genId == _previewGenerationId) {
        isRenderingPreview = false;
        notifyListeners();
      }
    }
  }

  void _replacePreviewImage(ui.Image? next) {
    final old = previewImage;
    previewImage = next;
    old?.dispose();
  }

  Future<String?> exportCurrent() async {
    final item = currentVideo;
    if (item == null || !ffmpegInfo.isReady || isExporting) return null;

    isExporting = true;
    exportDone = 0;
    exportTotal = 1;
    statusMessage = '正在导出 ${item.name}...';
    notifyListeners();

    final sw = Stopwatch()..start();
    try {
      final outPath = await _exportSingleVideo(item);
      exportDone = 1;
      statusMessage = '导出成功 (${sw.elapsedMilliseconds} ms): $outPath';
      return outPath;
    } catch (e) {
      statusMessage = '导出失败: $e';
      return null;
    } finally {
      isExporting = false;
      notifyListeners();
    }
  }

  Future<void> exportAll() async {
    if (videos.isEmpty || !ffmpegInfo.isReady || isExporting) return;

    isExporting = true;
    exportDone = 0;
    exportTotal = videos.length;
    statusMessage = '正在批量导出 ${videos.length} 个视频...';
    notifyListeners();

    final sw = Stopwatch()..start();
    int success = 0;
    try {
      for (final item in List<VideoItem>.from(videos)) {
        await _exportSingleVideo(item);
        success++;
        exportDone = success;
        statusMessage = '正在批量导出 ($success/${videos.length}): ${item.name}';
        notifyListeners();
      }
      statusMessage =
          '批量导出完成：$success/${videos.length} 个文件，总耗时 ${(sw.elapsedMilliseconds / 1000).toStringAsFixed(2)}s';
    } catch (e) {
      statusMessage = '批量导出中断 ($success/${videos.length}): $e';
    } finally {
      isExporting = false;
      notifyListeners();
    }
  }

  Future<String> _exportSingleVideo(VideoItem item) async {
    item.metadata ??= await ThumbnailExtractor.probeVideo(
      ffmpegInfo.ffprobePath!,
      item.path,
    );

    final needExtract = item.frames.isEmpty ||
        item.extractedCount != config.totalFrames ||
        item.extractedTileWidth != config.tileWidth;

    if (needExtract) {
      final frames = await ThumbnailExtractor.extractKeyframes(
        ffmpegPath: ffmpegInfo.ffmpegPath!,
        videoPath: item.path,
        metadata: item.metadata!,
        count: config.totalFrames,
        tileWidth: config.tileWidth,
      );
      item.disposeFrames();
      item.frames = frames;
      item.extractedCount = config.totalFrames;
      item.extractedTileWidth = config.tileWidth;
    }

    final ui.Image sheet = await ContactSheetComposer.composeToUiImage(
      item: item,
      config: config,
    );
    try {
      final outDir = await PortableStorage.ensureOutputDir(config, item.path);
      final baseName = p.basenameWithoutExtension(item.name);
      final outPath = p.join(
        outDir,
        '${baseName}_thumb_${config.columns}x${config.rows}.${config.outputFormat.extension}',
      );
      await ContactSheetComposer.encodeAndSave(
        image: sheet,
        config: config,
        outputPath: outPath,
      );
      return outPath;
    } finally {
      sheet.dispose();
    }
  }

  @override
  void dispose() {
    _extractDebounce?.cancel();
    _activeExtractToken?.cancel();
    _replacePreviewImage(null);
    for (final v in videos) {
      v.disposeFrames();
    }
    super.dispose();
  }
}
