import 'dart:convert';
import 'dart:io';
import 'app_logger.dart';

enum GpuVendor {
  nvidia('NVIDIA'),
  amd('AMD'),
  intel('Intel'),
  other('Other');

  const GpuVendor(this.label);
  final String label;
}

class GpuDevice {
  const GpuDevice({
    required this.adapterIndex,
    required this.name,
    required this.vendor,
    required this.pnpDeviceId,
    required this.isIntegrated,
  });

  final int adapterIndex;
  final String name;
  final GpuVendor vendor;
  final String pnpDeviceId;
  final bool isIntegrated;

  String get id => pnpDeviceId.isNotEmpty ? pnpDeviceId : '$adapterIndex:$name';

  String get displayLabel =>
      '$name (${vendor.label} ${isIntegrated ? 'iGPU' : 'dGPU'})';
}

class GpuDetector {
  GpuDetector._();

  static Future<List<GpuDevice>> detect() async {
    AppLogger.info('GpuDetector.detect() started (isWindows=${Platform.isWindows})', tag: 'GPU');
    if (!Platform.isWindows) return const [];

    final sw = Stopwatch()..start();
    try {
      const cmd =
          'Get-CimInstance Win32_VideoController | Select-Object Name,AdapterCompatibility,PNPDeviceID | ConvertTo-Json -Compress';
      AppLogger.debug('Executing powershell command: $cmd', tag: 'GPU');
      final result = await Process.run('powershell', [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        cmd,
      ]);

      final rawStdout = (result.stdout as String? ?? '').trim();
      final rawStderr = (result.stderr as String? ?? '').trim();
      AppLogger.debug(
        'PowerShell GPU query exitCode=${result.exitCode} in ${sw.elapsedMilliseconds}ms | stdout="$rawStdout" | stderr="$rawStderr"',
        tag: 'GPU',
      );

      if (result.exitCode != 0) {
        AppLogger.warn('GPU detection failed: $rawStderr', tag: 'GPU');
        return const [];
      }

      if (rawStdout.isEmpty) {
        AppLogger.warn('GPU detection returned empty stdout', tag: 'GPU');
        return const [];
      }

      final decoded = jsonDecode(rawStdout);
      final List<dynamic> list = decoded is List ? decoded : [decoded];
      AppLogger.debug('GPU JSON decoded item count=${list.length}', tag: 'GPU');

      final devices = <GpuDevice>[];
      int idx = 0;
      for (final item in list) {
        if (item is! Map<String, dynamic>) {
          AppLogger.debug('Skipping non-map GPU item: $item', tag: 'GPU');
          continue;
        }
        final name = (item['Name'] as String? ?? '').trim();
        final compat = (item['AdapterCompatibility'] as String? ?? '').trim();
        final pnp = (item['PNPDeviceID'] as String? ?? '').trim();
        if (name.isEmpty) {
          AppLogger.debug('Skipping empty-name GPU item: $item', tag: 'GPU');
          continue;
        }

        final lower = '$name $compat'.toLowerCase();
        // Skip software/virtual display adapters
        if (lower.contains('microsoft basic') ||
            lower.contains('remote') ||
            lower.contains('virtual')) {
          AppLogger.debug(
            'Skipping virtual/basic adapter: name="$name", compat="$compat", pnp="$pnp"',
            tag: 'GPU',
          );
          continue;
        }

        final vendor = detectVendor(name, compat);
        final integrated = _looksIntegrated(vendor, lower);

        final dev = GpuDevice(
          adapterIndex: idx,
          name: name,
          vendor: vendor,
          pnpDeviceId: pnp,
          isIntegrated: integrated,
        );
        devices.add(dev);
        AppLogger.info(
          'GPU[$idx]: name="$name", compat="$compat", vendor=${vendor.label}, isIntegrated=$integrated, pnp="$pnp"',
          tag: 'GPU',
        );
        idx++;
      }

      AppLogger.info(
        'Detected ${devices.length} GPU(s) in ${sw.elapsedMilliseconds}ms: ${devices.map((e) => e.displayLabel).join(', ')}',
        tag: 'GPU',
      );
      return devices;
    } catch (e, st) {
      AppLogger.error('GPU detection error', e, st, 'GPU');
      return const [];
    }
  }

  static GpuVendor detectVendor(String name, String compat) {
    final lower = '$name $compat'.toLowerCase();
    if (lower.contains('nvidia') ||
        lower.contains('geforce') ||
        lower.contains('quadro') ||
        RegExp(r'\b(rtx|gtx)\b').hasMatch(lower)) {
      return GpuVendor.nvidia;
    }
    if (lower.contains('intel') ||
        RegExp(r'\barc\b').hasMatch(lower) ||
        lower.contains('uhd graphics') ||
        lower.contains('iris')) {
      return GpuVendor.intel;
    }
    if (lower.contains('amd') ||
        lower.contains('radeon') ||
        lower.contains('advanced micro devices') ||
        RegExp(r'\bati\b').hasMatch(lower)) {
      return GpuVendor.amd;
    }
    return GpuVendor.other;
  }

  static bool _looksIntegrated(GpuVendor vendor, String lower) {
    if (vendor == GpuVendor.intel) {
      if (lower.contains('arc') && !lower.contains('arc(tm) graphics')) {
        // Discrete Intel Arc (e.g. Arc B580, A770, A380)
        return false;
      }
      if (lower.contains('uhd') ||
          lower.contains('hd graphics') ||
          lower.contains('iris')) {
        return true;
      }
      return false;
    }
    if (vendor == GpuVendor.amd) {
      // Integrated AMD APUs are usually named "AMD Radeon(TM) Graphics" or "Radeon Vega"
      if (lower.contains('rx ') || lower.contains('pro w')) {
        return false;
      }
      if (lower.contains('radeon(tm) graphics') || lower.contains('vega')) {
        return true;
      }
      return false;
    }
    return false;
  }
}
