import 'package:flutter/material.dart';
import '../../state/app_controller.dart';
import 'sidebar/accurate_mode_section.dart';
import 'sidebar/appearance_section.dart';
import 'sidebar/grid_layout_section.dart';
import 'sidebar/output_settings_section.dart';
import 'sidebar/sidebar_helpers.dart';
import 'sidebar/video_queue_section.dart';

class SidebarPanel extends StatelessWidget {
  const SidebarPanel({
    super.key,
    required this.controller,
    required this.onPickVideos,
  });

  final AppController controller;
  final VoidCallback onPickVideos;

  @override
  Widget build(BuildContext context) {
    final s = controller.strings;

    return Container(
      color: const Color(0xFF12151E),
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          VideoQueueSection(
            controller: controller,
            onPickVideos: onPickVideos,
          ),
          const SizedBox(height: 14),
          GridLayoutSection(controller: controller),
          const SizedBox(height: 6),
          SidebarSectionTitle(s.secModeAppearance),
          AccurateModeSection(controller: controller),
          AppearanceSection(controller: controller),
          const SizedBox(height: 16),
          OutputSettingsSection(controller: controller),
        ],
      ),
    );
  }
}
