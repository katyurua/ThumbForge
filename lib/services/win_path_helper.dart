import 'dart:ffi';
import 'dart:io';
import 'app_logger.dart';

typedef _GetShortPathNameWNative = Uint32 Function(
  Pointer<Uint16> lpszLongPath,
  Pointer<Uint16> lpszShortPath,
  Uint32 cchBuffer,
);
typedef _GetShortPathNameWDart = int Function(
  Pointer<Uint16> lpszLongPath,
  Pointer<Uint16> lpszShortPath,
  int cchBuffer,
);

typedef _GetLastErrorNative = Uint32 Function();
typedef _GetLastErrorDart = int Function();

/// Resolves Windows 8.3 short paths via kernel32 GetShortPathNameW as a
/// fallback when external tools struggle with non-ASCII / Unicode paths.
class WinPathHelper {
  WinPathHelper._();

  static DynamicLibrary? _kernel32;
  static DynamicLibrary? _msvcrt;

  static DynamicLibrary _openKernel32() {
    if (_kernel32 != null) return _kernel32!;
    AppLogger.debug('Opening kernel32.dll for WinPathHelper', tag: 'WINPATH');
    _kernel32 = DynamicLibrary.open('kernel32.dll');
    return _kernel32!;
  }

  static DynamicLibrary _openMsvcrt() {
    if (_msvcrt != null) return _msvcrt!;
    AppLogger.debug('Opening msvcrt.dll for WinPathHelper', tag: 'WINPATH');
    _msvcrt = DynamicLibrary.open('msvcrt.dll');
    return _msvcrt!;
  }

  static bool hasNonAscii(String s) {
    for (final unit in s.codeUnits) {
      if (unit > 127) return true;
    }
    return false;
  }

  /// Returns an 8.3 ASCII short path on Windows if available, otherwise [path].
  static String toShortPathIfAvailable(String path) {
    final nonAscii = hasNonAscii(path);
    AppLogger.debug(
      'toShortPathIfAvailable(isWindows=${Platform.isWindows}, nonAscii=$nonAscii, len=${path.length}, path="$path")',
      tag: 'WINPATH',
    );
    if (!Platform.isWindows || !nonAscii) return path;

    Pointer<Uint16>? longPtr;
    Pointer<Uint16>? shortPtr;
    try {
      final kernel32 = _openKernel32();
      final getShortPath = kernel32.lookupFunction<_GetShortPathNameWNative,
          _GetShortPathNameWDart>('GetShortPathNameW');
      final getLastError = kernel32.lookupFunction<_GetLastErrorNative,
          _GetLastErrorDart>('GetLastError');

      final longUnits = path.codeUnits;
      longPtr = _allocUtf16(longUnits);
      const bufSize = 1024;
      shortPtr = _allocUint16Buffer(bufSize);

      if (longPtr.address == 0 || shortPtr.address == 0) {
        AppLogger.error(
          'malloc returned nullptr (longPtr=${longPtr.address}, shortPtr=${shortPtr.address})',
          null,
          null,
          'WINPATH',
        );
        return path;
      }

      AppLogger.debug(
        'Calling GetShortPathNameW(longPtr=0x${longPtr.address.toRadixString(16)}, shortPtr=0x${shortPtr.address.toRadixString(16)}, bufSize=$bufSize)',
        tag: 'WINPATH',
      );
      final written = getShortPath(longPtr, shortPtr, bufSize);
      if (written > 0 && written < bufSize) {
        final resultUnits = shortPtr.asTypedList(written);
        final resolved = String.fromCharCodes(resultUnits);
        AppLogger.info(
          'GetShortPathNameW success (written=$written): "$path" -> "$resolved"',
          tag: 'WINPATH',
        );
        return resolved;
      } else {
        final errCode = getLastError();
        AppLogger.warn(
          'GetShortPathNameW returned written=$written (GetLastError=$errCode / 0x${errCode.toRadixString(16)}) for "$path"',
          tag: 'WINPATH',
        );
      }
    } catch (e, st) {
      AppLogger.error('toShortPathIfAvailable failed for "$path"', e, st, 'WINPATH');
    } finally {
      if (longPtr != null && longPtr.address != 0) {
        _free(longPtr);
      }
      if (shortPtr != null && shortPtr.address != 0) {
        _free(shortPtr);
      }
    }
    return path;
  }

  static Pointer<Uint16> _allocUtf16(List<int> units) {
    final ptr = _allocUint16Buffer(units.length + 1);
    if (ptr.address == 0) return ptr;
    final list = ptr.asTypedList(units.length + 1);
    for (int i = 0; i < units.length; i++) {
      list[i] = units[i];
    }
    list[units.length] = 0;
    return ptr;
  }

  static Pointer<Uint16> _allocUint16Buffer(int count) {
    final msvcrt = _openMsvcrt();
    final mallocFn = msvcrt
        .lookupFunction<Pointer<Uint16> Function(IntPtr), Pointer<Uint16> Function(int)>(
            'malloc');
    final ptr = mallocFn(count * 2);
    AppLogger.debug(
      'msvcrt.malloc(bytes=${count * 2}) -> 0x${ptr.address.toRadixString(16)}',
      tag: 'WINPATH',
    );
    return ptr;
  }

  static void _free(Pointer<Uint16> ptr) {
    AppLogger.debug(
      'msvcrt.free(0x${ptr.address.toRadixString(16)})',
      tag: 'WINPATH',
    );
    final msvcrt = _openMsvcrt();
    final freeFn = msvcrt
        .lookupFunction<Void Function(Pointer<Uint16>), void Function(Pointer<Uint16>)>(
            'free');
    freeFn(ptr);
  }
}
