import 'dart:io';
import 'package:flutter/material.dart';
import '../../services/ffmpeg_locator.dart';
import '../../services/portable_storage.dart';
import '../../state/app_controller.dart';
import 'ffmpeg_guide_dialog.dart';

class TopBar extends StatelessWidget {
  const TopBar({
    super.key,
    required this.controller,
  });

  final AppController controller;

  Future<void> _openLogsFolder() async {
    try {
      final dir = Directory(PortableStorage.logsDir);
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      if (Platform.isWindows) {
        await Process.start('explorer.exe', [dir.path]);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final ff = controller.ffmpegInfo;
    final Color badgeColor = switch (ff.source) {
      FfmpegSource.systemPath => const Color(0xFF22C55E),
      FfmpegSource.localFolder => const Color(0xFF38BDF8),
      FfmpegSource.missing => const Color(0xFFEF4444),
    };

    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      color: const Color(0xFF13161F),
      child: Row(
        children: [
          const Icon(Icons.grid_view_rounded, color: Color(0xFF4F8CFF)),
          const SizedBox(width: 10),
          const Text(
            'ThumbForge',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: const Color(0xFF1F2432),
              borderRadius: BorderRadius.circular(6),
            ),
            child: const Text(
              'Portable',
              style: TextStyle(fontSize: 11, color: Color(0xFF9CA3AF)),
            ),
          ),
          const Spacer(),
          TextButton.icon(
            onPressed: _openLogsFolder,
            icon: const Icon(Icons.receipt_long_outlined, size: 16),
            label: const Text('日志目录', style: TextStyle(fontSize: 12)),
          ),
          const SizedBox(width: 8),
          InkWell(
            onTap: () => showDialog<void>(
              context: context,
              builder: (_) => FfmpegGuideDialog(
                onRefresh: controller.refreshFfmpeg,
              ),
            ),
            borderRadius: BorderRadius.circular(8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: badgeColor.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: badgeColor.withValues(alpha: 0.4)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    ff.isReady
                        ? Icons.check_circle_outline
                        : Icons.warning_amber_rounded,
                    size: 16,
                    color: badgeColor,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    controller.isCheckingFfmpeg
                        ? '正在检测 FFmpeg...'
                        : ff.isReady
                            ? 'FFmpeg 就绪 (${ff.source.label})'
                            : '未检测到 FFmpeg — 点击查看配置',
                    style: TextStyle(
                      fontSize: 12,
                      color: badgeColor,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 6),
          IconButton(
            tooltip: '重新检测 FFmpeg',
            onPressed:
                controller.isCheckingFfmpeg ? null : controller.refreshFfmpeg,
            icon: const Icon(Icons.refresh, size: 18),
          ),
        ],
      ),
    );
  }
}
