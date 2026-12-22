import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'app_logger.dart';
import 'portable_storage.dart';

enum FfmpegSource {
  systemPath,
  localFolder,
  missing;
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

  static Future<FfmpegInfo> detect() async {
    final sw = Stopwatch()..start();
    AppLogger.info('FfmpegLocator.detect() started', tag: 'FFMPEG');

    final pathFfmpeg = await _findInPath('ffmpeg');
    final pathFfprobe = await _findInPath('ffprobe');
    AppLogger.info(
      'PATH lookup results: ffmpeg=$pathFfmpeg, ffprobe=$pathFfprobe',
      tag: 'FFMPEG',
    );
    if (pathFfmpeg != null && pathFfprobe != null) {
      final ver = await _readVersion(pathFfmpeg);
      if (ver != null) {
        AppLogger.info(
          'FfmpegLocator.detect() found in system PATH in ${sw.elapsedMilliseconds}ms: ver=$ver',
          tag: 'FFMPEG',
        );
        return FfmpegInfo(
          source: FfmpegSource.systemPath,
          ffmpegPath: pathFfmpeg,
          ffprobePath: pathFfprobe,
          version: ver,
        );
      } else {
        AppLogger.warn(
          'PATH ffmpeg found ($pathFfmpeg) but _readVersion returned null',
          tag: 'FFMPEG',
        );
      }
    }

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
      final ffExists = await File(ff).exists();
      final fpExists = await File(fp).exists();
      AppLogger.debug(
        'Checking local candidate: ffmpeg="$ff" (exists=$ffExists), ffprobe="$fp" (exists=$fpExists)',
        tag: 'FFMPEG',
      );
      if (ffExists && fpExists) {
        final ver = await _readVersion(ff);
        if (ver != null) {
          AppLogger.info(
            'FfmpegLocator.detect() found in local folder in ${sw.elapsedMilliseconds}ms: ver=$ver',
            tag: 'FFMPEG',
          );
          return FfmpegInfo(
            source: FfmpegSource.localFolder,
            ffmpegPath: ff,
            ffprobePath: fp,
            version: ver,
          );
        } else {
          AppLogger.warn(
            'Local ffmpeg exists ($ff) but _readVersion returned null',
            tag: 'FFMPEG',
          );
        }
      }
    }

    AppLogger.warn(
      'FfmpegLocator.detect() missing after ${sw.elapsedMilliseconds}ms',
      tag: 'FFMPEG',
    );
    return const FfmpegInfo(source: FfmpegSource.missing);
  }

  static Future<String?> _findInPath(String binary) async {
    final cmd = Platform.isWindows ? 'where' : 'which';
    try {
      AppLogger.debug('Running $cmd $binary', tag: 'FFMPEG');
      // Read raw bytes to avoid FormatException on non-ASCII Windows paths
      final result = await Process.run(cmd, [binary], stdoutEncoding: null, stderrEncoding: null);
      String decoded = '';
      if (result.stdout is List<int>) {
        final bytes = result.stdout as List<int>;
        try {
          decoded = systemEncoding.decode(bytes);
        } catch (e) {
          AppLogger.debug(
            'systemEncoding.decode failed for $cmd $binary, falling back to utf8: $e',
            tag: 'FFMPEG',
          );
          decoded = utf8.decode(bytes, allowMalformed: true);
        }
      }
      final stderrStr = result.stderr is List<int>
          ? utf8.decode(result.stderr as List<int>, allowMalformed: true).trim()
          : '';
      AppLogger.debug(
        '$cmd $binary exitCode=${result.exitCode} stdout="${decoded.trim()}" stderr="$stderrStr"',
        tag: 'FFMPEG',
      );
      if (result.exitCode == 0 && decoded.isNotEmpty) {
        final lines = decoded
            .split(RegExp(r'\r?\n'))
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
        if (lines.isNotEmpty) {
          return lines.first;
        }
      }
    } catch (e, st) {
      AppLogger.error('_findInPath($binary) failed', e, st, 'FFMPEG');
    }
    return null;
  }

  static Future<String?> _readVersion(String executable) async {
    final sw = Stopwatch()..start();
    try {
      AppLogger.debug('Running "$executable" -version', tag: 'FFMPEG');
      final result = await Process.run(
        executable,
        ['-version'],
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      );
      final stdoutStr = (result.stdout as String? ?? '').trim();
      final stderrStr = (result.stderr as String? ?? '').trim();
      final firstLine = stdoutStr
          .split(RegExp(r'\r?\n'))
          .firstWhere((e) => e.trim().isNotEmpty, orElse: () => '');
      AppLogger.debug(
        '"$executable" -version exitCode=${result.exitCode} in ${sw.elapsedMilliseconds}ms | firstLine="$firstLine" | stderr="$stderrStr"',
        tag: 'FFMPEG',
      );
      if (result.exitCode == 0) {
        final match = RegExp(r'ffmpeg version\s+([^\s]+)').firstMatch(firstLine);
        return match?.group(1) ?? firstLine;
      }
    } catch (e, st) {
      AppLogger.error('_readVersion("$executable") failed', e, st, 'FFMPEG');
    }
    return null;
  }
}
