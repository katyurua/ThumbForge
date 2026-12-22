import 'dart:ffi';
import 'dart:io';
import 'app_logger.dart';

typedef _GetCurrentProcessNative = IntPtr Function();
typedef _GetCurrentProcessDart = int Function();

typedef _GetLastErrorNative = Uint32 Function();
typedef _GetLastErrorDart = int Function();

typedef _SetProcessAffinityMaskNative = Int32 Function(
  IntPtr hProcess,
  UintPtr dwProcessAffinityMask,
);
typedef _SetProcessAffinityMaskDart = int Function(
  int hProcess,
  int dwProcessAffinityMask,
);

/// On Windows, excludes CPU 0 from the process affinity mask so both the app
/// and all spawned ffmpeg child processes avoid saturating CPU 0.
class CpuAffinity {
  CpuAffinity._();

  static void avoidCpu0() {
    AppLogger.info('avoidCpu0() entered (isWindows=${Platform.isWindows})', tag: 'AFFINITY');
    if (!Platform.isWindows) return;
    final procs = Platform.numberOfProcessors;
    AppLogger.info('avoidCpu0() processors=$procs', tag: 'AFFINITY');
    if (procs <= 1) {
      AppLogger.info('avoidCpu0() skipped because processors <= 1', tag: 'AFFINITY');
      return;
    }

    try {
      AppLogger.debug('Opening kernel32.dll for CPU affinity', tag: 'AFFINITY');
      final kernel32 = DynamicLibrary.open('kernel32.dll');
      final getCurrentProcess = kernel32.lookupFunction<_GetCurrentProcessNative,
          _GetCurrentProcessDart>('GetCurrentProcess');
      final getLastError = kernel32.lookupFunction<_GetLastErrorNative,
          _GetLastErrorDart>('GetLastError');
      final setAffinity = kernel32.lookupFunction<
          _SetProcessAffinityMaskNative,
          _SetProcessAffinityMaskDart>('SetProcessAffinityMask');

      // Cap bitmask to 63 bits to stay within signed 64-bit Dart int range.
      final usableBits = procs > 63 ? 63 : procs;
      final allMask = (1 << usableBits) - 1;
      final noCpu0Mask = allMask & ~1;

      final handle = getCurrentProcess();
      AppLogger.debug(
        'Calling SetProcessAffinityMask(handle=0x${handle.toRadixString(16)}, mask=0x${noCpu0Mask.toRadixString(16)}, usableBits=$usableBits)',
        tag: 'AFFINITY',
      );
      final ok = setAffinity(handle, noCpu0Mask);
      if (ok != 0) {
        AppLogger.info(
          'CPU affinity set to avoid CPU0 (processors=$procs, mask=0x${noCpu0Mask.toRadixString(16)})',
          tag: 'AFFINITY',
        );
      } else {
        final errCode = getLastError();
        AppLogger.warn(
          'SetProcessAffinityMask returned 0 (GetLastError=$errCode / 0x${errCode.toRadixString(16)})',
          tag: 'AFFINITY',
        );
      }
    } catch (e, st) {
      AppLogger.error('Failed to set CPU affinity', e, st, 'AFFINITY');
    }
  }

  /// Recommended worker count excluding CPU 0.
  static int recommendedConcurrency(int taskCount) {
    final available = (Platform.numberOfProcessors - 1).clamp(1, 32);
    final chosen = taskCount < available ? taskCount : available;
    AppLogger.debug(
      'recommendedConcurrency(taskCount=$taskCount, available=$available) -> $chosen',
      tag: 'AFFINITY',
    );
    return chosen;
  }
}
