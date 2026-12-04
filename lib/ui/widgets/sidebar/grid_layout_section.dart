import 'package:flutter/material.dart';
import '../../../state/app_controller.dart';
import 'sidebar_helpers.dart';

class GridLayoutSection extends StatelessWidget {
  const GridLayoutSection({
    super.key,
    required this.controller,
  });

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final s = controller.strings;
    final cfg = controller.config;
    final metrics = cfg.computeLayoutMetrics();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SidebarSectionTitle(s.secGridSize),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: SidebarStepperBox(
                label: s.columns,
                value: cfg.columns,
                min: 1,
                max: 10,
                onChanged: (v) =>
                    controller.updateConfig(cfg.copyWith(columns: v)),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: SidebarStepperBox(
                label: s.rows,
                value: cfg.rows,
                min: 1,
                max: 12,
                onChanged: (v) =>
                    controller.updateConfig(cfg.copyWith(rows: v)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(s.useOutputWidth, style: const TextStyle(fontSize: 13)),
          subtitle: Text(
            cfg.useOutputWidth
                ? s.useOutputWidthOnSub(
                    metrics.tileWidth,
                    metrics.leftPadding,
                    metrics.rightPadding,
                  )
                : s.useOutputWidthOffSub(metrics.totalWidth),
            style: const TextStyle(fontSize: 11, color: Color(0xFF9CA3AF)),
          ),
          value: cfg.useOutputWidth,
          onChanged: (v) =>
              controller.updateConfig(cfg.copyWith(useOutputWidth: v)),
        ),
        if (cfg.useOutputWidth)
          SidebarSliderRow(
            label: s.outputWidthLabel(cfg.outputWidth),
            value: cfg.outputWidth.toDouble(),
            min: 640,
            max: 4096,
            divisions: 54,
            onChanged: (v) =>
                controller.updateConfig(cfg.copyWith(outputWidth: v.round())),
          )
        else
          SidebarSliderRow(
            label: s.tileWidthLabel(cfg.tileWidth),
            value: cfg.tileWidth.toDouble(),
            min: 160,
            max: 960,
            divisions: 16,
            onChanged: (v) =>
                controller.updateConfig(cfg.copyWith(tileWidth: v.round())),
          ),
        SidebarSliderRow(
          label: s.spacingLabel(cfg.spacing),
          value: cfg.spacing.toDouble(),
          min: 0,
          max: 32,
          divisions: 16,
          onChanged: (v) =>
              controller.updateConfig(cfg.copyWith(spacing: v.round())),
        ),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: Text(
            s.enableRoundedCorners,
            style: const TextStyle(fontSize: 13),
          ),
          value: cfg.enableRoundedCorners,
          onChanged: (v) =>
              controller.updateConfig(cfg.copyWith(enableRoundedCorners: v)),
        ),
        if (cfg.enableRoundedCorners)
          SidebarSliderRow(
            label: s.cornerRadiusLabel(cfg.cornerRadius),
            value: cfg.cornerRadius.toDouble(),
            min: 1,
            max: 24,
            divisions: 23,
            onChanged: (v) =>
                controller.updateConfig(cfg.copyWith(cornerRadius: v.round())),
          ),
      ],
    );
  }
}
