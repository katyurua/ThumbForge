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
    if (!Platform.isWindows) return const [];

    try {
      final result = await Process.run('powershell', [
        '-NoProfile',
        '-NonInteractive',
        '-Command',
        'Get-CimInstance Win32_VideoController | Select-Object Name,AdapterCompatibility,PNPDeviceID | ConvertTo-Json -Compress',
      ]);

      if (result.exitCode != 0) {
        AppLogger.warn('GPU detection failed: ${result.stderr}');
        return const [];
      }

      final raw = (result.stdout as String).trim();
      if (raw.isEmpty) return const [];

      final decoded = jsonDecode(raw);
      final List<dynamic> list = decoded is List ? decoded : [decoded];

      final devices = <GpuDevice>[];
      int idx = 0;
      for (final item in list) {
        if (item is! Map<String, dynamic>) continue;
        final name = (item['Name'] as String? ?? '').trim();
        final compat = (item['AdapterCompatibility'] as String? ?? '').trim();
        final pnp = (item['PNPDeviceID'] as String? ?? '').trim();
        if (name.isEmpty) continue;

        final lower = '$name $compat'.toLowerCase();
        // Skip software/virtual display adapters
        if (lower.contains('microsoft basic') ||
            lower.contains('remote') ||
            lower.contains('virtual')) {
          continue;
        }

        final vendor = detectVendor(name, compat);
        final integrated = _looksIntegrated(vendor, lower);

        devices.add(
          GpuDevice(
            adapterIndex: idx,
            name: name,
            vendor: vendor,
            pnpDeviceId: pnp,
            isIntegrated: integrated,
          ),
        );
        idx++;
      }

      AppLogger.info(
        'Detected ${devices.length} GPU(s): ${devices.map((e) => e.displayLabel).join(', ')}',
      );
      return devices;
    } catch (e, st) {
      AppLogger.error('GPU detection error', e, st);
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
