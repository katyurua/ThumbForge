import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import '../models/thumbnail_config.dart';
import 'app_logger.dart';

class PortableStorage {
  PortableStorage._();

  static String? _cachedAppDir;

  /// Returns the directory containing the running executable so all data
  /// remains 100% portable inside the application folder.
  static String get appDir {
    if (_cachedAppDir != null) return _cachedAppDir!;
    final exe = Platform.resolvedExecutable;
    final exeName = p.basename(exe).toLowerCase();
    if (exeName == 'dart.exe' ||
        exeName == 'dart' ||
        exeName == 'flutter_tester.exe' ||
        exeName == 'flutter_tester') {
      _cachedAppDir = Directory.current.path;
    } else {
      _cachedAppDir = File(exe).parent.path;
    }
    return _cachedAppDir!;
  }

  static String get configFilePath => p.join(appDir, 'config.json');

  static String get defaultOutputDir => p.join(appDir, 'output');

  static String get localFfmpegDir => p.join(appDir, 'ffmpeg');

  static String get logsDir => p.join(appDir, 'logs');

  static Future<ThumbnailConfig> loadConfig() async {
    final path = configFilePath;
    AppLogger.info('loadConfig() path=$path', tag: 'STORAGE');
    try {
      final file = File(path);
      final exists = await file.exists();
      AppLogger.debug('loadConfig() exists=$exists', tag: 'STORAGE');
      if (exists) {
        final stat = await file.stat();
        final raw = await file.readAsString();
        AppLogger.debug(
          'loadConfig() size=${stat.size} bytes, rawLength=${raw.length}',
          tag: 'STORAGE',
        );
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          final cfg = ThumbnailConfig.fromJson(decoded);
          AppLogger.info('loadConfig() parsed successfully: ${cfg.toJson()}', tag: 'STORAGE');
          return cfg;
        } else {
          AppLogger.warn(
            'loadConfig() decoded JSON is not Map<String, dynamic>: ${decoded.runtimeType}',
            tag: 'STORAGE',
          );
        }
      } else {
        AppLogger.info('loadConfig() file not found, using default config', tag: 'STORAGE');
      }
    } catch (e, st) {
      AppLogger.error('loadConfig() failed, falling back to default config', e, st, 'STORAGE');
    }
    return const ThumbnailConfig();
  }

  static Future<void> saveConfig(ThumbnailConfig config) async {
    final path = configFilePath;
    final sw = Stopwatch()..start();
    try {
      final jsonStr = config.toPrettyJson();
      final file = File(path);
      await file.writeAsString(jsonStr, flush: true);
      AppLogger.debug(
        'saveConfig() saved ${jsonStr.length} chars to $path in ${sw.elapsedMilliseconds}ms',
        tag: 'STORAGE',
      );
    } catch (e, st) {
      AppLogger.error('saveConfig() failed for $path', e, st, 'STORAGE');
    }
  }

  static Future<String> ensureOutputDir(
    ThumbnailConfig config,
    String videoPath,
  ) async {
    late final String targetDir;
    switch (config.outputDirMode) {
      case OutputDirectoryMode.sameAsVideo:
        targetDir = File(videoPath).parent.path;
      case OutputDirectoryMode.portableOutput:
        targetDir = defaultOutputDir;
      case OutputDirectoryMode.custom:
        targetDir = config.customOutputDir.trim().isNotEmpty
            ? config.customOutputDir.trim()
            : defaultOutputDir;
    }
    AppLogger.debug(
      'ensureOutputDir() mode=${config.outputDirMode.name}, videoPath=$videoPath -> targetDir=$targetDir',
      tag: 'STORAGE',
    );
    try {
      final dir = Directory(targetDir);
      if (!await dir.exists()) {
        await dir.create(recursive: true);
        AppLogger.info('ensureOutputDir() created directory: $targetDir', tag: 'STORAGE');
      }
      return targetDir;
    } catch (e, st) {
      AppLogger.error('ensureOutputDir() failed for $targetDir', e, st, 'STORAGE');
      rethrow;
    }
  }
}
