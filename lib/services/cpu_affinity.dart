import 'dart:ffi';
import 'dart:io';
import 'app_logger.dart';

typedef _GetCurrentProcessNative = IntPtr Function();
typedef _GetCurrentProcessDart = int Function();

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
    if (!Platform.isWindows) return;
    final procs = Platform.numberOfProcessors;
    if (procs <= 1) return;

    try {
      final kernel32 = DynamicLibrary.open('kernel32.dll');
      final getCurrentProcess = kernel32.lookupFunction<_GetCurrentProcessNative,
          _GetCurrentProcessDart>('GetCurrentProcess');
      final setAffinity = kernel32.lookupFunction<
          _SetProcessAffinityMaskNative,
          _SetProcessAffinityMaskDart>('SetProcessAffinityMask');

      // Cap bitmask to 63 bits to stay within signed 64-bit Dart int range.
      final usableBits = procs > 63 ? 63 : procs;
      final allMask = (1 << usableBits) - 1;
      final noCpu0Mask = allMask & ~1;

      final handle = getCurrentProcess();
      final ok = setAffinity(handle, noCpu0Mask);
      if (ok != 0) {
        AppLogger.info(
          'CPU affinity set to avoid CPU0 (processors=$procs, mask=0x${noCpu0Mask.toRadixString(16)})',
        );
      } else {
        AppLogger.warn('SetProcessAffinityMask returned 0');
      }
    } catch (e, st) {
      AppLogger.error('Failed to set CPU affinity', e, st);
    }
  }

  /// Recommended worker count excluding CPU 0.
  static int recommendedConcurrency(int taskCount) {
    final available = (Platform.numberOfProcessors - 1).clamp(1, 32);
    return taskCount < available ? taskCount : available;
  }
}
