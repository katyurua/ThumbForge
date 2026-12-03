import 'dart:async';
import 'dart:io';
import 'package:path/path.dart' as p;
import 'portable_storage.dart';

class AppLogger {
  AppLogger._();

  static IOSink? _sink;
  static String? _currentLogPath;
  static final List<String> _buffer = [];

  static String? get currentLogPath => _currentLogPath;

  static Future<void> init() async {
    try {
      final logDir = Directory(PortableStorage.logsDir);
      if (!await logDir.exists()) {
        await logDir.create(recursive: true);
      }
      final now = DateTime.now();
      final dateStr =
          '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
      _currentLogPath = p.join(logDir.path, 'thumb_forge_$dateStr.log');
      _sink = File(_currentLogPath!).openWrite(mode: FileMode.append);

      if (_buffer.isNotEmpty) {
        for (final line in _buffer) {
          _sink?.writeln(line);
        }
        _buffer.clear();
      }
      info('=== ThumbForge started (${now.toIso8601String()}) ===');
      info('AppDir: ${PortableStorage.appDir}');
    } catch (_) {
      // Ignore if directory is read-only
    }
  }

  static void info(String message) => _write('INFO', message);

  static void warn(String message) => _write('WARN', message);

  static void error(String message, [Object? err, StackTrace? stack]) {
    final full = StringBuffer(message);
    if (err != null) full.write(' | error=$err');
    if (stack != null) full.write('\n$stack');
    _write('ERROR', full.toString());
  }

  static void _write(String level, String message) {
    final ts = DateTime.now().toIso8601String();
    final line = '[$ts] [$level] $message';
    if (_sink != null) {
      _sink!.writeln(line);
    } else {
      _buffer.add(line);
    }
  }

  static Future<void> flush() async {
    try {
      await _sink?.flush();
    } catch (_) {}
  }

  static Future<void> dispose() async {
    try {
      await _sink?.flush();
      await _sink?.close();
      _sink = null;
    } catch (_) {}
  }
}
