import 'dart:async';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'portable_storage.dart';

/// Crash-safe, synchronous-flush diagnostic logger.
///
/// Every log line is written synchronously and flushed directly to disk via
/// [RandomAccessFile] so that even an abrupt native crash (e.g. Windows
/// 0xC0000005 access violation, GPU driver reset, Skia abort, or OOM kill)
/// preserves the exact last operation executed before termination.
class AppLogger {
  AppLogger._();

  static RandomAccessFile? _raf;
  static String? _currentLogPath;
  static String? _fallbackLogPath;
  static String _sessionId = '';
  static bool _initialized = false;
  static bool _initFailed = false;
  static int _seq = 0;
  static Timer? _heartbeatTimer;
  static final List<String> _buffer = [];
  static final DateTime _startTime = DateTime.now();

  /// Exposed flag so users can manually toggle verbose logs off later if needed.
  static bool verboseEnabled = true;

  static String? get currentLogPath => _currentLogPath ?? _fallbackLogPath;
  static String get sessionId => _sessionId;

  static String _formatRssMb() {
    try {
      final rss = ProcessInfo.currentRss;
      return (rss / (1024 * 1024)).toStringAsFixed(1);
    } catch (_) {
      return '?';
    }
  }

  static String _formatMaxRssMb() {
    try {
      final maxRss = ProcessInfo.maxRss;
      return (maxRss / (1024 * 1024)).toStringAsFixed(1);
    } catch (_) {
      return '?';
    }
  }

  static int _safePid() {
    try {
      return pid;
    } catch (_) {
      return -1;
    }
  }

  static String _buildLine(String level, String tag, String message) {
    final ts = DateTime.now().toIso8601String();
    final seqStr = (++_seq).toString().padLeft(6, '0');
    final elapsedMs = DateTime.now().difference(_startTime).inMilliseconds;
    final zone = Zone.current == Zone.root ? 'root' : 'zone';
    return '[$ts] [#$seqStr] [+${elapsedMs}ms] [PID:${_safePid()}] [RSS:${_formatRssMb()}MB] [$zone] [$level] [$tag] $message';
  }

  static Future<void> init() async {
    if (_initialized && _raf != null) {
      info('Logger init() called again; already initialized at $_currentLogPath', tag: 'LOGGER');
      return;
    }

    final now = DateTime.now();
    final dateStr =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
    final timeStr =
        '${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}${now.second.toString().padLeft(2, '0')}';
    _sessionId = '${dateStr}_${timeStr}_pid${_safePid()}';

    Object? primaryError;
    StackTrace? primaryStack;

    // 1. Try primary portable logs directory
    try {
      final logDir = Directory(PortableStorage.logsDir);
      if (!logDir.existsSync()) {
        logDir.createSync(recursive: true);
      }
      _currentLogPath = p.join(logDir.path, 'thumb_forge_$dateStr.log');
      _raf = File(_currentLogPath!).openSync(mode: FileMode.append);
      _initialized = true;
      _initFailed = false;
    } catch (e, st) {
      primaryError = e;
      primaryStack = st;
    }

    // 2. If primary fails (e.g., read-only directory / permission issue), fall back to system temp
    if (_raf == null) {
      try {
        final tempDir = Directory(p.join(Directory.systemTemp.path, 'ThumbForge_logs'));
        if (!tempDir.existsSync()) {
          tempDir.createSync(recursive: true);
        }
        _fallbackLogPath = p.join(tempDir.path, 'thumb_forge_fallback_$dateStr.log');
        _raf = File(_fallbackLogPath!).openSync(mode: FileMode.append);
        _initialized = true;
        _initFailed = false;
      } catch (e2, st2) {
        _initFailed = true;
        _mirrorToStderr('[LOGGER INIT FAILED] primary=$primaryError | fallback=$e2\n$primaryStack\n$st2');
      }
    }

    // Flush any early buffered lines immediately
    if (_raf != null && _buffer.isNotEmpty) {
      for (final line in _buffer) {
        _writeRawSync(line);
      }
      _buffer.clear();
    }

    _writeRawSync('');
    info('====================================================================', tag: 'SESSION');
    info('=== ThumbForge SESSION START id=$_sessionId (${now.toIso8601String()}) ===', tag: 'SESSION');
    if (primaryError != null) {
      error('Primary log path failed, using fallback log: $_fallbackLogPath', primaryError, primaryStack, 'LOGGER');
    }
    logSystemDiagnostics();
    startHeartbeat();
  }

  static void logSystemDiagnostics() {
    try {
      info('logFile=$currentLogPath', tag: 'ENV');
      info('pid=${_safePid()}, rss=${_formatRssMb()}MB, maxRss=${_formatMaxRssMb()}MB', tag: 'ENV');
      info('os=${Platform.operatingSystem}, osVersion=${Platform.operatingSystemVersion}', tag: 'ENV');
      info('dartVersion=${Platform.version.replaceAll(RegExp(r'\s+'), ' ')}', tag: 'ENV');
      info('numberOfProcessors=${Platform.numberOfProcessors}, locale=${Platform.localeName}, host=${Platform.localHostname}', tag: 'ENV');
      info('executable=${Platform.executable}', tag: 'ENV');
      info('resolvedExecutable=${Platform.resolvedExecutable}', tag: 'ENV');
      info('executableArguments=${Platform.executableArguments}', tag: 'ENV');
      info('cwd=${Directory.current.path}', tag: 'ENV');
      info('systemTemp=${Directory.systemTemp.path}', tag: 'ENV');
      info('localEncoding=${systemEncoding.name}', tag: 'ENV');
      info('appDir=${PortableStorage.appDir}', tag: 'ENV');
      info('configFilePath=${PortableStorage.configFilePath}', tag: 'ENV');
      info('defaultOutputDir=${PortableStorage.defaultOutputDir}', tag: 'ENV');
      info('localFfmpegDir=${PortableStorage.localFfmpegDir}', tag: 'ENV');
      info('logsDir=${PortableStorage.logsDir}', tag: 'ENV');

      const envKeys = [
        'PATH',
        'TEMP',
        'TMP',
        'USERPROFILE',
        'APPDATA',
        'LOCALAPPDATA',
        'SystemRoot',
        'PROCESSOR_IDENTIFIER',
        'PROCESSOR_ARCHITECTURE',
        'NUMBER_OF_PROCESSORS',
        'CUDA_VISIBLE_DEVICES',
        'VULKAN_SDK',
      ];
      final env = Platform.environment;
      for (final key in envKeys) {
        final val = env[key];
        if (val != null) {
          info('env[$key]=$val', tag: 'ENV');
        }
      }
    } catch (e, st) {
      error('Failed to log system diagnostics', e, st, 'ENV');
    }
  }

  static void startHeartbeat({Duration interval = const Duration(seconds: 5)}) {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(interval, (_) {
      info('heartbeat rss=${_formatRssMb()}MB maxRss=${_formatMaxRssMb()}MB', tag: 'HEARTBEAT');
    });
  }

  static void stopHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
  }

  static void debug(String message, {String tag = 'DEBUG'}) {
    if (!verboseEnabled) return;
    _write('DEBUG', tag, message);
  }

  static void info(String message, {String tag = 'APP'}) =>
      _write('INFO', tag, message);

  static void warn(String message, {String tag = 'APP'}) =>
      _write('WARN', tag, message);

  static void error(
    String message, [
    Object? err,
    StackTrace? stack,
    String tag = 'APP',
  ]) {
    final full = StringBuffer(message);
    if (err != null) {
      full.write(' | errorType=${err.runtimeType} | error=$err');
    }
    if (stack != null) {
      full.write('\n--- STACK TRACE ---\n$stack--- END STACK TRACE ---');
    }
    _write('ERROR', tag, full.toString());
  }

  static void fatal(
    String message, [
    Object? err,
    StackTrace? stack,
    String tag = 'CRASH',
  ]) {
    final full = StringBuffer(message);
    if (err != null) {
      full.write(' | errorType=${err.runtimeType} | error=$err');
    }
    if (stack != null) {
      full.write('\n--- FATAL STACK TRACE ---\n$stack--- END FATAL STACK TRACE ---');
    }
    _write('FATAL', tag, full.toString());
    syncFlush();
  }

  static void _write(String level, String tag, String message) {
    final line = _buildLine(level, tag, message);
    if (_raf != null) {
      _writeRawSync(line);
    } else if (_initFailed) {
      _mirrorToStderr(line);
    } else {
      _buffer.add(line);
    }
    if (level == 'ERROR' || level == 'FATAL') {
      _mirrorToStderr(line);
    }
  }

  static void _writeRawSync(String line) {
    final raf = _raf;
    if (raf != null) {
      try {
        raf.writeStringSync('$line\n');
        raf.flushSync();
        return;
      } catch (e) {
        _mirrorToStderr('[AppLogger] RandomAccessFile write/flush failed: $e');
      }
    }
    final fallbackPath = _currentLogPath ?? _fallbackLogPath;
    if (fallbackPath != null) {
      try {
        File(fallbackPath).writeAsStringSync(
          '$line\n',
          mode: FileMode.append,
          flush: true,
        );
      } catch (_) {}
    }
  }

  static void _mirrorToStderr(String line) {
    try {
      stderr.writeln(line);
    } catch (_) {
      // Windows GUI subsystem may not have an attached console handle.
    }
  }

  static void syncFlush() {
    try {
      _raf?.flushSync();
    } catch (_) {}
  }

  static Future<void> flush() async {
    syncFlush();
  }

  static Future<void> dispose() async {
    stopHeartbeat();
    try {
      info('=== ThumbForge SESSION END id=$_sessionId ===', tag: 'SESSION');
      _raf?.flushSync();
      _raf?.closeSync();
      _raf = null;
      _initialized = false;
    } catch (_) {}
  }
}
