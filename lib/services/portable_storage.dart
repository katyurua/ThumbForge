import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import '../models/thumbnail_config.dart';

class PortableStorage {
  PortableStorage._();

  static String? _cachedAppDir;

  /// Returns the directory containing the running executable so all data
  /// remains 100% portable inside the application folder.
  static String get appDir {
    if (_cachedAppDir != null) return _cachedAppDir!;
    final exe = Platform.resolvedExecutable;
    final exeName = p.basename(exe).toLowerCase();
    // When running via `flutter test` or `dart`, fallback to current dir.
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

  static Future<ThumbnailConfig> loadConfig() async {
    try {
      final file = File(configFilePath);
      if (await file.exists()) {
        final raw = await file.readAsString();
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          return ThumbnailConfig.fromJson(decoded);
        }
      }
    } catch (_) {
      // Fallback to default config if corrupted
    }
    return const ThumbnailConfig();
  }

  static Future<void> saveConfig(ThumbnailConfig config) async {
    try {
      final file = File(configFilePath);
      await file.writeAsString(config.toPrettyJson(), flush: true);
    } catch (_) {
      // Ignore write failure (e.g., read-only media)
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
    final dir = Directory(targetDir);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return targetDir;
  }
}
