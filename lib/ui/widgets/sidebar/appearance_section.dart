import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../models/thumbnail_config.dart';
import '../../../state/app_controller.dart';
import 'sidebar_helpers.dart';

class AppearanceSection extends StatelessWidget {
  const AppearanceSection({
    super.key,
    required this.controller,
  });

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final s = controller.strings;
    final cfg = controller.config;
    final maxSafeWorkers = math.max(1, Platform.numberOfProcessors - 1);
    final clampedWorkers = cfg.workerConcurrency.clamp(0, maxSafeWorkers);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(s.autoGenAll, style: const TextStyle(fontSize: 13)),
          value: cfg.autoGenerateAllPreviews,
          onChanged: (v) => controller
              .updateConfig(cfg.copyWith(autoGenerateAllPreviews: v)),
        ),
        SidebarSliderRow(
          label: clampedWorkers == 0
              ? s.concurrencyAuto(maxSafeWorkers)
              : s.concurrencyManual(clampedWorkers, maxSafeWorkers),
          value: clampedWorkers.toDouble(),
          min: 0,
          max: maxSafeWorkers.toDouble(),
          divisions: maxSafeWorkers,
          onChanged: (v) => controller
              .updateConfig(cfg.copyWith(workerConcurrency: v.round())),
        ),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(s.showHeader, style: const TextStyle(fontSize: 13)),
          value: cfg.showHeader,
          onChanged: (v) =>
              controller.updateConfig(cfg.copyWith(showHeader: v)),
        ),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(s.showTimestamps, style: const TextStyle(fontSize: 13)),
          value: cfg.showTimestamps,
          onChanged: (v) =>
              controller.updateConfig(cfg.copyWith(showTimestamps: v)),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Text(s.backgroundColor, style: const TextStyle(fontSize: 12)),
            const Spacer(),
            for (final colorVal in kBackgroundColorPresets)
              GestureDetector(
                onTap: () => controller.updateConfig(
                  cfg.copyWith(backgroundColorValue: colorVal),
                ),
                child: Container(
                  width: 22,
                  height: 22,
                  margin: const EdgeInsets.only(left: 6),
                  decoration: BoxDecoration(
                    color: Color(colorVal),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: cfg.backgroundColorValue == colorVal
                          ? const Color(0xFF4F8CFF)
                          : const Color(0xFF6B7280),
                      width: cfg.backgroundColorValue == colorVal ? 2.5 : 1,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
