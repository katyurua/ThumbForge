import 'package:flutter/material.dart';
import '../../models/video_item.dart';
import '../../services/portable_storage.dart';
import '../../state/app_controller.dart';

class PreviewPane extends StatelessWidget {
  const PreviewPane({
    super.key,
    required this.controller,
    required this.onPickVideos,
  });

  final AppController controller;
  final VoidCallback onPickVideos;

  @override
  Widget build(BuildContext context) {
    final current = controller.currentVideo;

    return Column(
      children: [
        Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          color: const Color(0xFF151822),
          child: Row(
            children: [
              IconButton.outlined(
                tooltip: '上一个 (←)',
                onPressed: controller.videos.length > 1
                    ? controller.previousVideo
                    : null,
                icon: const Icon(Icons.chevron_left, size: 20),
              ),
              const SizedBox(width: 8),
              IconButton.outlined(
                tooltip: '下一个 (→)',
                onPressed:
                    controller.videos.length > 1 ? controller.nextVideo : null,
                icon: const Icon(Icons.chevron_right, size: 20),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: current == null
                    ? const Text(
                        '等待添加视频...',
                        style: TextStyle(color: Color(0xFF9CA3AF), fontSize: 13),
                      )
                    : Text(
                        '${controller.currentIndex + 1} / ${controller.videos.length}   ${current.name}'
                        '${current.extractionMs != null ? '   •   耗时 ${current.extractionMs} ms' : ''}'
                        '${current.decoderBackend != null ? '   •   ${current.decoderBackend!.label} (${current.decoderDetail ?? ''})' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
              ),
              if (current?.isLoading == true || controller.isRenderingPreview)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
        ),
        if (controller.isPreGenerating && controller.preGenTotal > 0)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            color: const Color(0xFF1A2030),
            child: Row(
              children: [
                const Icon(Icons.auto_awesome,
                    size: 14, color: Color(0xFF4F8CFF)),
                const SizedBox(width: 8),
                Text(
                  '正在自动预生成全部预览 (${controller.preGenDone}/${controller.preGenTotal})',
                  style: const TextStyle(fontSize: 12, color: Color(0xFFD1D5DB)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: LinearProgressIndicator(
                    value: controller.preGenDone / controller.preGenTotal,
                    minHeight: 5,
                  ),
                ),
              ],
            ),
          ),
        const Divider(height: 1, color: Color(0xFF232836)),
        Expanded(
          child: Container(
            color: const Color(0xFF0B0D12),
            padding: const EdgeInsets.all(16),
            child: _buildPreviewContent(current),
          ),
        ),
        const Divider(height: 1, color: Color(0xFF232836)),
        Container(
          height: 58,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          color: const Color(0xFF13161F),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  controller.statusMessage ??
                      '所有配置与日志均保存在程序目录 (${PortableStorage.appDir})',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF9CA3AF),
                  ),
                ),
              ),
              if (controller.isExporting && controller.exportTotal > 1) ...[
                SizedBox(
                  width: 120,
                  child: LinearProgressIndicator(
                    value: controller.exportDone / controller.exportTotal,
                  ),
                ),
                const SizedBox(width: 12),
              ],
              OutlinedButton.icon(
                onPressed: current != null &&
                        controller.ffmpegInfo.isReady &&
                        !controller.isExporting
                    ? controller.exportCurrent
                    : null,
                icon: const Icon(Icons.image_outlined, size: 18),
                label: const Text('导出当前'),
              ),
              const SizedBox(width: 10),
              FilledButton.icon(
                onPressed: controller.videos.isNotEmpty &&
                        controller.ffmpegInfo.isReady &&
                        !controller.isExporting
                    ? controller.exportAll
                    : null,
                icon: const Icon(Icons.bolt, size: 18),
                label: Text(
                  controller.videos.length > 1
                      ? '批量导出全部 (${controller.videos.length})'
                      : '导出缩略图',
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPreviewContent(VideoItem? current) {
    if (!controller.ffmpegInfo.isReady && !controller.isCheckingFfmpeg) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.warning_amber_rounded,
              size: 56,
              color: Color(0xFFEF4444),
            ),
            const SizedBox(height: 12),
            const Text(
              '未检测到 FFmpeg / FFprobe',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              '请将 FFmpeg 添加到系统 PATH，或放入 ${PortableStorage.localFfmpegDir}',
              style: const TextStyle(color: Color(0xFF9CA3AF), fontSize: 13),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: controller.refreshFfmpeg,
              icon: const Icon(Icons.refresh),
              label: const Text('重新检测'),
            ),
          ],
        ),
      );
    }

    if (current == null) {
      return Center(
        child: InkWell(
          onTap: onPickVideos,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            width: 440,
            padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 32),
            decoration: BoxDecoration(
              color: const Color(0xFF141822),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFF283044)),
            ),
            child: const Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.movie_creation_outlined,
                  size: 54,
                  color: Color(0xFF4F8CFF),
                ),
                SizedBox(height: 14),
                Text(
                  '拖入单个或多个视频，或点击此处选择',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
                SizedBox(height: 6),
                Text(
                  '默认 3×4 网格 • 关键帧极速直出 • 支持精确解码模式',
                  style: TextStyle(fontSize: 12, color: Color(0xFF9CA3AF)),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (current.error != null) {
      return Center(
        child: Text(
          '解析失败: ${current.error}',
          style: const TextStyle(color: Color(0xFFEF4444)),
        ),
      );
    }

    final img = controller.previewImage;
    if (img == null) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 12),
            Text('正在提取视频帧...', style: TextStyle(color: Color(0xFF9CA3AF))),
          ],
        ),
      );
    }

    return InteractiveViewer(
      minScale: 0.25,
      maxScale: 4.0,
      child: Center(
        child: RawImage(
          image: img,
          fit: BoxFit.contain,
        ),
      ),
    );
  }
}
