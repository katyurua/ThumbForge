import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import '../../../models/app_enums.dart';
import '../../../state/app_controller.dart';
import 'sidebar_helpers.dart';

class OutputSettingsSection extends StatelessWidget {
  const OutputSettingsSection({
    super.key,
    required this.controller,
  });

  final AppController controller;

  Future<void> _pickCustomOutputDir() async {
    final dir = await getDirectoryPath(
      confirmButtonText: controller.strings.pickOutputDialog,
    );
    if (dir != null && dir.isNotEmpty) {
      controller.updateConfig(
        controller.config.copyWith(
          outputDirMode: OutputDirectoryMode.custom,
          customOutputDir: dir,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = controller.strings;
    final cfg = controller.config;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SidebarSectionTitle(s.secOutput),
        const SizedBox(height: 8),
        SidebarDropdown<OutputFormat>(
          label: s.imageFormat,
          value: cfg.outputFormat,
          items: OutputFormat.values,
          labelBuilder: s.outputFormatOption,
          onChanged: (v) =>
              controller.updateConfig(cfg.copyWith(outputFormat: v)),
        ),
        if (cfg.outputFormat == OutputFormat.webp)
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(s.webpLossless, style: const TextStyle(fontSize: 13)),
            value: cfg.webpLossless,
            onChanged: (v) =>
                controller.updateConfig(cfg.copyWith(webpLossless: v)),
          ),
        if (cfg.outputFormat.supportsQuality &&
            !(cfg.outputFormat == OutputFormat.webp && cfg.webpLossless))
          SidebarSliderRow(
            label: s.qualityLabel(cfg.quality),
            value: cfg.quality.toDouble(),
            min: 20,
            max: 100,
            divisions: 16,
            onChanged: (v) =>
                controller.updateConfig(cfg.copyWith(quality: v.round())),
          ),
        const SizedBox(height: 10),
        SidebarDropdown<OutputDirectoryMode>(
          label: s.saveLocation,
          value: cfg.outputDirMode,
          items: OutputDirectoryMode.values,
          labelBuilder: s.outputDirModeLabel,
          onChanged: (v) =>
              controller.updateConfig(cfg.copyWith(outputDirMode: v)),
        ),
        if (cfg.outputDirMode == OutputDirectoryMode.custom) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  cfg.customOutputDir.isEmpty
                      ? s.notSelected
                      : cfg.customOutputDir,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    color: Color(0xFF9CA3AF),
                  ),
                ),
              ),
              TextButton(
                onPressed: _pickCustomOutputDir,
                child: Text(s.browse),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
