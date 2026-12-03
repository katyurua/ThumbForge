import 'dart:io';
import 'package:path/path.dart' as p;
import 'portable_storage.dart';

enum FfmpegSource {
  systemPath('系统环境变量 PATH'),
  localFolder('程序目录 ffmpeg 文件夹'),
  missing('未检测到 FFmpeg');

  const FfmpegSource(this.label);
  final String label;
}

class FfmpegInfo {
  const FfmpegInfo({
    required this.source,
    this.ffmpegPath,
    this.ffprobePath,
    this.version,
  });

  final FfmpegSource source;
  final String? ffmpegPath;
  final String? ffprobePath;
  final String? version;

  bool get isReady =>
      source != FfmpegSource.missing &&
      ffmpegPath != null &&
      ffprobePath != null;
}

class FfmpegLocator {
  FfmpegLocator._();

  /// 1. Check system PATH first (`where ffmpeg` / `ffmpeg -version`).
  /// 2. If not found in PATH, check `<appDir>/ffmpeg/` (and `<appDir>/ffmpeg/bin/`).
  static Future<FfmpegInfo> detect() async {
    // Step 1: Check system PATH
    final pathFfmpeg = await _findInPath('ffmpeg');
    final pathFfprobe = await _findInPath('ffprobe');
    if (pathFfmpeg != null && pathFfprobe != null) {
      final ver = await _readVersion(pathFfmpeg);
      if (ver != null) {
        return FfmpegInfo(
          source: FfmpegSource.systemPath,
          ffmpegPath: pathFfmpeg,
          ffprobePath: pathFfprobe,
          version: ver,
        );
      }
    }

    // Step 2: Check portable <appDir>/ffmpeg/ folder
    final base = PortableStorage.localFfmpegDir;
    final exeSuffix = Platform.isWindows ? '.exe' : '';
    final candidates = [
      (
        p.join(base, 'ffmpeg$exeSuffix'),
        p.join(base, 'ffprobe$exeSuffix'),
      ),
      (
        p.join(base, 'bin', 'ffmpeg$exeSuffix'),
        p.join(base, 'bin', 'ffprobe$exeSuffix'),
      ),
    ];

    for (final (ff, fp) in candidates) {
      if (await File(ff).exists() && await File(fp).exists()) {
        final ver = await _readVersion(ff);
        if (ver != null) {
          return FfmpegInfo(
            source: FfmpegSource.localFolder,
            ffmpegPath: ff,
            ffprobePath: fp,
            version: ver,
          );
        }
      }
    }

    return const FfmpegInfo(source: FfmpegSource.missing);
  }

  static Future<String?> _findInPath(String binary) async {
    try {
      final cmd = Platform.isWindows ? 'where' : 'which';
      final result = await Process.run(cmd, [binary]);
      if (result.exitCode == 0) {
        final lines = (result.stdout as String)
            .split(RegExp(r'\r?\n'))
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
        if (lines.isNotEmpty) {
          return lines.first;
        }
      }
    } catch (_) {}
    return null;
  }

  static Future<String?> _readVersion(String executable) async {
    try {
      final result = await Process.run(executable, ['-version']);
      if (result.exitCode == 0) {
        final firstLine = (result.stdout as String)
            .split(RegExp(r'\r?\n'))
            .firstWhere((e) => e.trim().isNotEmpty, orElse: () => '');
        final match = RegExp(r'ffmpeg version\s+([^\s]+)').firstMatch(firstLine);
        return match?.group(1) ?? firstLine;
      }
    } catch (_) {}
    return null;
  }
}
