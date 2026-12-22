import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import '../l10n/app_localizations.dart';
import '../models/thumbnail_config.dart';
import '../models/video_item.dart';
import '../services/app_logger.dart';
import '../services/contact_sheet_composer.dart';
import '../services/ffmpeg_locator.dart';
import '../services/gpu_detector.dart';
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
  List<GpuDevice> detectedGpus = const [];

  ThumbnailConfig config = const ThumbnailConfig();
  final List<VideoItem> videos = [];
  int currentIndex = 0;

  ui.Image? previewImage;
  bool isRenderingPreview = false;

  bool isPreGenerating = false;
  int preGenDone = 0;
  int preGenTotal = 0;

  bool isExporting = false;
  int exportDone = 0;
  int exportTotal = 0;
  String? statusMessage;

  CancellationToken? _activeExtractToken;
  CancellationToken? _preGenToken;
  Timer? _extractDebounce;
  int _previewGenerationId = 0;

  AppStrings get strings => AppStrings.resolve(config.language);

  VideoItem? get currentVideo =>
      videos.isEmpty ? null : videos[currentIndex.clamp(0, videos.length - 1)];

  String get currentExtractionSignature =>
      '${config.columns}x${config.rows}_w${config.effectiveTileWidth}_acc${config.accurateMode}_int${config.intervalSeconds}_gpu${config.selectedGpuId}_dm${config.selectedDecodeMode.name}_sc${config.scaleBackend.name}_sk${config.seekStrategy.name}_pp${config.pipeFormat.name}_dl${config.hwDownloadFormat.name}_wc${config.workerConcurrency}';

  Future<void> init() async {
    AppLogger.info('AppController.init() START', tag: 'CTRL');
    try {
      config = await PortableStorage.loadConfig();
      AppLogger.info('Loaded config: ${config.toJson()}', tag: 'CTRL');
      detectedGpus = await GpuDetector.detect();
      AppLogger.info('AppController.init() GPU count=${detectedGpus.length}', tag: 'CTRL');
      await refreshFfmpeg();
      AppLogger.info('AppController.init() DONE', tag: 'CTRL');
    } catch (e, st) {
      AppLogger.error('AppController.init() FAILED', e, st, 'CTRL');
    }
  }

  Future<void> refreshFfmpeg() async {
    AppLogger.info('refreshFfmpeg() START', tag: 'CTRL');
    isCheckingFfmpeg = true;
    notifyListeners();
    ffmpegInfo = await FfmpegLocator.detect();
    isCheckingFfmpeg = false;
    AppLogger.info(
      'FFmpeg status=${ffmpegInfo.source.name}, path=${ffmpegInfo.ffmpegPath}, ffprobe=${ffmpegInfo.ffprobePath}, version=${ffmpegInfo.version}',
      tag: 'CTRL',
    );
    notifyListeners();
    if (ffmpegInfo.isReady && currentVideo != null) {
      unawaited(_ensureCurrentPreview(forceExtract: false));
      if (config.autoGenerateAllPreviews && videos.length > 1) {
        unawaited(_startPreGeneratingAll());
      }
    }
  }

  Future<void> addVideoPaths(List<String> rawPaths) async {
    AppLogger.info('addVideoPaths() rawPaths=${rawPaths.length}: $rawPaths', tag: 'CTRL');
    final expanded = <String>[];
    for (final raw in rawPaths) {
      try {
        final type = FileSystemEntity.typeSync(raw);
        AppLogger.debug('addVideoPaths() "$raw" type=$type', tag: 'CTRL');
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
      } catch (e, st) {
        AppLogger.error('addVideoPaths() error scanning "$raw"', e, st, 'CTRL');
      }
    }

    AppLogger.debug('addVideoPaths() expanded count=${expanded.length}', tag: 'CTRL');
    if (expanded.isEmpty) {
      statusMessage = strings.msgNoSupportedVideos;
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
      AppLogger.info('addVideoPaths() all files already in list', tag: 'CTRL');
      statusMessage = strings.msgAlreadyInList;
      notifyListeners();
      return;
    }

    if (wasEmpty) {
      currentIndex = 0;
    }
    statusMessage = strings.msgAddedVideos(added);
    AppLogger.info('Added $added videos (total=${videos.length}, currentIndex=$currentIndex)', tag: 'CTRL');
    notifyListeners();

    if (wasEmpty || currentVideo != null) {
      await _ensureCurrentPreview(forceExtract: false);
    }

    if (config.autoGenerateAllPreviews &&
        videos.length > 1 &&
        ffmpegInfo.isReady) {
      unawaited(_startPreGeneratingAll());
    }
  }

  bool _isVideoFile(String path) {
    return supportedExtensions.contains(p.extension(path).toLowerCase());
  }

  void selectIndex(int index) {
    if (videos.isEmpty) return;
    currentIndex = index.clamp(0, videos.length - 1);
    AppLogger.info('selectIndex($index) -> $currentIndex ("${currentVideo?.name}")', tag: 'CTRL');
    notifyListeners();
    unawaited(_ensureCurrentPreview(forceExtract: false));
  }

  void previousVideo() {
    if (videos.length <= 1) return;
    currentIndex = (currentIndex - 1 + videos.length) % videos.length;
    AppLogger.info('previousVideo() -> $currentIndex ("${currentVideo?.name}")', tag: 'CTRL');
    notifyListeners();
    unawaited(_ensureCurrentPreview(forceExtract: false));
  }

  void nextVideo() {
    if (videos.length <= 1) return;
    currentIndex = (currentIndex + 1) % videos.length;
    AppLogger.info('nextVideo() -> $currentIndex ("${currentVideo?.name}")', tag: 'CTRL');
    notifyListeners();
    unawaited(_ensureCurrentPreview(forceExtract: false));
  }

  void removeVideoAt(int index) {
    if (index < 0 || index >= videos.length) return;
    final removed = videos.removeAt(index);
    AppLogger.info('removeVideoAt($index) name="${removed.name}"', tag: 'CTRL');
    removed.disposeFrames();
    if (videos.isEmpty) {
      _preGenToken?.cancel();
      isPreGenerating = false;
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
    AppLogger.info('clearVideos() clearing ${videos.length} video(s)', tag: 'CTRL');
    _activeExtractToken?.cancel();
    _preGenToken?.cancel();
    isPreGenerating = false;
    for (final v in videos) {
      v.disposeFrames();
    }
    videos.clear();
    currentIndex = 0;
    _replacePreviewImage(null);
    statusMessage = strings.msgCleared;
    notifyListeners();
  }

  void updateConfig(ThumbnailConfig next, {bool debounceExtract = true}) {
    final prevLang = config.language;
    final prevSig = currentExtractionSignature;
    final wasAutoPreGen = config.autoGenerateAllPreviews;
    config = next;
    final nextSig = currentExtractionSignature;
    final needReExtract = prevSig != nextSig;

    AppLogger.debug(
      'updateConfig() needReExtract=$needReExtract debounce=$debounceExtract sig="$nextSig"',
      tag: 'CTRL',
    );
    if (needReExtract) {
      AppLogger.info('Config signature changed: "$prevSig" -> "$nextSig"', tag: 'CTRL');
    }

    unawaited(PortableStorage.saveConfig(config));
    notifyListeners();

    if (needReExtract) {
      _preGenToken?.cancel();
      isPreGenerating = false;
    }

    if (!wasAutoPreGen &&
        config.autoGenerateAllPreviews &&
        videos.length > 1 &&
        ffmpegInfo.isReady) {
      unawaited(_startPreGeneratingAll());
    } else if (!config.autoGenerateAllPreviews && isPreGenerating) {
      _preGenToken?.cancel();
      isPreGenerating = false;
      notifyListeners();
    }

    if (prevLang != config.language && currentVideo != null && !needReExtract) {
      Future.microtask(() => _recomposePreviewOnly());
    }
    if (currentVideo == null) return;

    if (needReExtract) {
      if (debounceExtract) {
        _extractDebounce?.cancel();
        _extractDebounce = Timer(const Duration(milliseconds: 220), () {
          AppLogger.debug('updateConfig() debounce fired', tag: 'CTRL');
          unawaited(_ensureCurrentPreview(forceExtract: true));
          if (config.autoGenerateAllPreviews && videos.length > 1) {
            unawaited(_startPreGeneratingAll());
          }
        });
      } else {
        unawaited(_ensureCurrentPreview(forceExtract: true));
      }
    } else {
      unawaited(_recomposePreviewOnly());
    }
  }

  Future<void> _ensureCurrentPreview({required bool forceExtract}) async {
    final item = currentVideo;
    if (item == null || !ffmpegInfo.isReady) {
      AppLogger.debug(
        '_ensureCurrentPreview() skipped (item=${item?.name}, ffmpegReady=${ffmpegInfo.isReady})',
        tag: 'CTRL',
      );
      return;
    }

    final sig = currentExtractionSignature;
    final needExtract =
        forceExtract || item.frames.isEmpty || item.extractedSignature != sig;

    AppLogger.info(
      '_ensureCurrentPreview() video="${item.name}" force=$forceExtract needExtract=$needExtract cachedFrames=${item.frames.length}',
      tag: 'CTRL',
    );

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

      final res = await ThumbnailExtractor.extractFrames(
        ffmpegPath: ffmpegInfo.ffmpegPath!,
        videoPath: item.path,
        metadata: item.metadata!,
        maxGridSlots: config.totalFrames,
        tileWidth: config.effectiveTileWidth,
        accurateMode: config.accurateMode,
        intervalSeconds: config.intervalSeconds,
        detectedGpus: detectedGpus,
        selectedGpuId: config.selectedGpuId,
        selectedDecodeMode: config.selectedDecodeMode,
        scaleBackend: config.scaleBackend,
        seekStrategy: config.seekStrategy,
        pipeFormat: config.pipeFormat,
        hwDownloadFormat: config.hwDownloadFormat,
        workerConcurrency: config.workerConcurrency,
        token: token,
      );
      if (token.isCancelled) {
        AppLogger.debug('_ensureCurrentPreview() cancelled post-extract, disposing ${res.frames.length} frames', tag: 'CTRL');
        for (final f in res.frames) {
          f.dispose();
        }
        return;
      }

      item.disposeFrames();
      item.frames = res.frames;
      item.extractedSignature = sig;
      item.decoderBackend = res.backend;
      item.decoderDetail = res.decoderDetail;
      item.extractionMs = sw.elapsedMilliseconds;
      item.isLoading = false;
      AppLogger.info(
        'Extracted ${res.frames.length} frames for ${item.name} in ${item.extractionMs}ms (${res.backend.name} / ${res.decoderDetail})',
        tag: 'CTRL',
      );
      notifyListeners();

      await _recomposePreviewOnly();
    } catch (e, st) {
      if (token.isCancelled) return;
      item.isLoading = false;
      item.error = e.toString();
      AppLogger.error('Preview extraction failed for ${item.name}', e, st, 'CTRL');
      notifyListeners();
    }
  }

  Future<void> _startPreGeneratingAll() async {
    if (!ffmpegInfo.isReady || videos.length <= 1) return;

    AppLogger.info('_startPreGeneratingAll() total=${videos.length}', tag: 'CTRL');
    _preGenToken?.cancel();
    final token = CancellationToken();
    _preGenToken = token;

    final sig = currentExtractionSignature;
    final tileW = config.effectiveTileWidth;
    final maxSlots = config.totalFrames;
    final accurate = config.accurateMode;
    final interval = config.intervalSeconds;

    isPreGenerating = true;
    preGenDone = 0;
    preGenTotal = videos.length;
    notifyListeners();

    for (int i = 0; i < videos.length; i++) {
      if (token.isCancelled) break;
      final item = videos[i];

      if (item.frames.isNotEmpty && item.extractedSignature == sig) {
        preGenDone++;
        notifyListeners();
        continue;
      }

      if (i == currentIndex && item.isLoading) {
        preGenDone++;
        notifyListeners();
        continue;
      }

      try {
        AppLogger.debug('Pre-gen [${i + 1}/${videos.length}] "${item.name}"', tag: 'CTRL');
        item.metadata ??= await ThumbnailExtractor.probeVideo(
          ffmpegInfo.ffprobePath!,
          item.path,
        );
        if (token.isCancelled) break;

        final sw = Stopwatch()..start();
        final res = await ThumbnailExtractor.extractFrames(
          ffmpegPath: ffmpegInfo.ffmpegPath!,
          videoPath: item.path,
          metadata: item.metadata!,
          maxGridSlots: maxSlots,
          tileWidth: tileW,
          accurateMode: accurate,
          intervalSeconds: interval,
          detectedGpus: detectedGpus,
          selectedGpuId: config.selectedGpuId,
          selectedDecodeMode: config.selectedDecodeMode,
          scaleBackend: config.scaleBackend,
          seekStrategy: config.seekStrategy,
          pipeFormat: config.pipeFormat,
          hwDownloadFormat: config.hwDownloadFormat,
          workerConcurrency: config.workerConcurrency,
          token: token,
        );
        if (token.isCancelled) {
          for (final f in res.frames) {
            f.dispose();
          }
          break;
        }
        item.disposeFrames();
        item.frames = res.frames;
        item.extractedSignature = sig;
        item.decoderBackend = res.backend;
        item.decoderDetail = res.decoderDetail;
        item.extractionMs = sw.elapsedMilliseconds;
        AppLogger.info(
          'Pre-gen [${i + 1}/${videos.length}] DONE "${item.name}" frames=${res.frames.length} ms=${item.extractionMs}',
          tag: 'CTRL',
        );
        if (i == currentIndex) {
          unawaited(_recomposePreviewOnly());
        }
      } catch (e, st) {
        AppLogger.error('Pre-generation failed for ${item.name}', e, st, 'CTRL');
      }
      preGenDone++;
      notifyListeners();
    }

    if (!token.isCancelled) {
      isPreGenerating = false;
      AppLogger.info('_startPreGeneratingAll() COMPLETED', tag: 'CTRL');
      notifyListeners();
    }
  }

  Future<void> _recomposePreviewOnly() async {
    final item = currentVideo;
    if (item == null || item.frames.isEmpty) return;

    final genId = ++_previewGenerationId;
    AppLogger.debug(
      '_recomposePreviewOnly() START genId=$genId video="${item.name}" frames=${item.frames.length}',
      tag: 'CTRL',
    );
    isRenderingPreview = true;
    notifyListeners();

    try {
      final img = await ContactSheetComposer.composeToUiImage(
        item: item,
        config: config,
      );
      if (genId != _previewGenerationId) {
        AppLogger.debug(
          '_recomposePreviewOnly() stale genId=$genId (latest=$_previewGenerationId), disposing image',
          tag: 'CTRL',
        );
        img.dispose();
        return;
      }
      _replacePreviewImage(img);
    } catch (e, st) {
      AppLogger.error(
        '_recomposePreviewOnly() FAILED genId=$genId video="${item.name}"',
        e,
        st,
        'CTRL',
      );
    } finally {
      if (genId == _previewGenerationId) {
        isRenderingPreview = false;
        notifyListeners();
      }
    }
  }

  void _replacePreviewImage(ui.Image? next) {
    final old = previewImage;
    AppLogger.debug(
      '_replacePreviewImage() old=${old != null ? '${old.width}x${old.height}' : 'null'} -> next=${next != null ? '${next.width}x${next.height}' : 'null'}',
      tag: 'IMAGE',
    );
    previewImage = next;
    if (old != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        Future<void>.delayed(const Duration(milliseconds: 60), () {
          try {
            AppLogger.debug(
              'Delayed dispose old previewImage ${old.width}x${old.height}',
              tag: 'IMAGE',
            );
            old.dispose();
          } catch (e, st) {
            AppLogger.error('Delayed dispose old previewImage failed', e, st, 'IMAGE');
          }
        });
      });
    }
  }

  Future<String?> exportCurrent() async {
    final item = currentVideo;
    if (item == null || !ffmpegInfo.isReady || isExporting) return null;

    AppLogger.info('exportCurrent() START video="${item.name}"', tag: 'EXPORT');
    isExporting = true;
    exportDone = 0;
    exportTotal = 1;
    statusMessage = strings.msgExporting(item.name);
    notifyListeners();

    final sw = Stopwatch()..start();
    try {
      final outPath = await _exportSingleVideo(item);
      exportDone = 1;
      statusMessage = strings.msgExportSuccess(sw.elapsedMilliseconds, outPath);
      AppLogger.info('Exported single: $outPath in ${sw.elapsedMilliseconds}ms', tag: 'EXPORT');
      return outPath;
    } catch (e, st) {
      statusMessage = strings.msgExportFailed(e.toString());
      AppLogger.error('Export failed for ${item.name}', e, st, 'EXPORT');
      return null;
    } finally {
      isExporting = false;
      notifyListeners();
    }
  }

  Future<void> exportAll() async {
    if (videos.isEmpty || !ffmpegInfo.isReady || isExporting) return;

    AppLogger.info('exportAll() START count=${videos.length}', tag: 'EXPORT');
    isExporting = true;
    exportDone = 0;
    exportTotal = videos.length;
    statusMessage = strings.msgBatchExporting(videos.length);
    notifyListeners();

    final sw = Stopwatch()..start();
    int success = 0;
    try {
      for (final item in List<VideoItem>.from(videos)) {
        await _exportSingleVideo(item);
        success++;
        exportDone = success;
        statusMessage = strings.msgBatchProgress(success, videos.length, item.name);
        notifyListeners();
      }
      statusMessage =
          strings.msgBatchDone(success, videos.length, (sw.elapsedMilliseconds / 1000).toStringAsFixed(2));
      AppLogger.info(
        'Batch export complete: $success/${videos.length} in ${sw.elapsedMilliseconds}ms',
        tag: 'EXPORT',
      );
    } catch (e, st) {
      statusMessage = strings.msgBatchInterrupted(success, videos.length, e.toString());
      AppLogger.error('Batch export failed at $success/${videos.length}', e, st, 'EXPORT');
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

    final sig = currentExtractionSignature;
    if (item.frames.isEmpty || item.extractedSignature != sig) {
      AppLogger.debug('_exportSingleVideo() extracting frames for "${item.name}"', tag: 'EXPORT');
      final res = await ThumbnailExtractor.extractFrames(
        ffmpegPath: ffmpegInfo.ffmpegPath!,
        videoPath: item.path,
        metadata: item.metadata!,
        maxGridSlots: config.totalFrames,
        tileWidth: config.effectiveTileWidth,
        accurateMode: config.accurateMode,
        intervalSeconds: config.intervalSeconds,
        detectedGpus: detectedGpus,
        selectedGpuId: config.selectedGpuId,
        selectedDecodeMode: config.selectedDecodeMode,
        scaleBackend: config.scaleBackend,
        seekStrategy: config.seekStrategy,
        pipeFormat: config.pipeFormat,
        hwDownloadFormat: config.hwDownloadFormat,
        workerConcurrency: config.workerConcurrency,
      );
      item.disposeFrames();
      item.frames = res.frames;
      item.extractedSignature = sig;
      item.decoderBackend = res.backend;
      item.decoderDetail = res.decoderDetail;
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
      AppLogger.debug('_exportSingleVideo() disposing sheet image', tag: 'IMAGE');
      sheet.dispose();
    }
  }

  @override
  void dispose() {
    AppLogger.info('AppController.dispose()', tag: 'CTRL');
    _extractDebounce?.cancel();
    _activeExtractToken?.cancel();
    _preGenToken?.cancel();
    _replacePreviewImage(null);
    for (final v in videos) {
      v.disposeFrames();
    }
    super.dispose();
  }
}
