import 'dart:ffi';
import 'dart:io';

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

/// Resolves Windows 8.3 short paths via kernel32 GetShortPathNameW as a
/// fallback when external tools struggle with non-ASCII / Unicode paths.
class WinPathHelper {
  WinPathHelper._();

  static bool hasNonAscii(String s) {
    for (final unit in s.codeUnits) {
      if (unit > 127) return true;
    }
    return false;
  }

  /// Returns an 8.3 ASCII short path on Windows if available, otherwise [path].
  static String toShortPathIfAvailable(String path) {
    if (!Platform.isWindows || !hasNonAscii(path)) return path;

    try {
      final kernel32 = DynamicLibrary.open('kernel32.dll');
      final getShortPath = kernel32.lookupFunction<_GetShortPathNameWNative,
          _GetShortPathNameWDart>('GetShortPathNameW');

      final longUnits = path.codeUnits;
      final longPtr = _allocUtf16(longUnits);
      const bufSize = 1024;
      final shortPtr = _allocUint16Buffer(bufSize);

      try {
        final written = getShortPath(longPtr, shortPtr, bufSize);
        if (written > 0 && written < bufSize) {
          final resultUnits = shortPtr.asTypedList(written);
          return String.fromCharCodes(resultUnits);
        }
      } finally {
        _free(longPtr);
        _free(shortPtr);
      }
    } catch (_) {}
    return path;
  }

  static Pointer<Uint16> _allocUtf16(List<int> units) {
    final ptr = _allocUint16Buffer(units.length + 1);
    final list = ptr.asTypedList(units.length + 1);
    for (int i = 0; i < units.length; i++) {
      list[i] = units[i];
    }
    list[units.length] = 0;
    return ptr;
  }

  static Pointer<Uint16> _allocUint16Buffer(int count) {
    // Use GlobalAlloc / calloc via kernel32 or ucrtbase/msvcrt
    final msvcrt = DynamicLibrary.open('msvcrt.dll');
    final mallocFn = msvcrt
        .lookupFunction<Pointer<Uint16> Function(IntPtr), Pointer<Uint16> Function(int)>(
            'malloc');
    return mallocFn(count * 2);
  }

  static void _free(Pointer<Uint16> ptr) {
    final msvcrt = DynamicLibrary.open('msvcrt.dll');
    final freeFn = msvcrt
        .lookupFunction<Void Function(Pointer<Uint16>), void Function(Pointer<Uint16>)>(
            'free');
    freeFn(ptr);
  }
}
