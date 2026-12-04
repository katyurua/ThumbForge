import 'package:flutter/material.dart';
import '../../../state/app_controller.dart';

class VideoQueueSection extends StatelessWidget {
  const VideoQueueSection({
    super.key,
    required this.controller,
    required this.onPickVideos,
  });

  final AppController controller;
  final VoidCallback onPickVideos;

  @override
  Widget build(BuildContext context) {
    final s = controller.strings;

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: onPickVideos,
                icon: const Icon(Icons.add, size: 18),
                label: Text(s.addVideosBtn),
              ),
            ),
            if (controller.videos.isNotEmpty) ...[
              const SizedBox(width: 8),
              IconButton(
                tooltip: s.clearList,
                onPressed: controller.clearVideos,
                icon: const Icon(Icons.delete_sweep_outlined, size: 20),
              ),
            ],
          ],
        ),
        if (controller.videos.isNotEmpty) ...[
          const SizedBox(height: 10),
          Container(
            constraints: const BoxConstraints(maxHeight: 150),
            decoration: BoxDecoration(
              color: const Color(0xFF171B26),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFF252B3B)),
            ),
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: controller.videos.length,
              itemBuilder: (ctx, i) {
                final v = controller.videos[i];
                final selected = i == controller.currentIndex;
                final cached = v.frames.isNotEmpty &&
                    v.extractedSignature == controller.currentExtractionSignature;
                return ListTile(
                  dense: true,
                  selected: selected,
                  selectedTileColor:
                      const Color(0xFF4F8CFF).withValues(alpha: 0.16),
                  title: Text(
                    v.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight:
                          selected ? FontWeight.w600 : FontWeight.normal,
                    ),
                  ),
                  leading: Icon(
                    cached ? Icons.check_circle : Icons.circle_outlined,
                    size: 14,
                    color: cached
                        ? const Color(0xFF22C55E)
                        : const Color(0xFF6B7280),
                  ),
                  trailing: IconButton(
                    icon: const Icon(Icons.close, size: 15),
                    onPressed: () => controller.removeVideoAt(i),
                  ),
                  onTap: () => controller.selectIndex(i),
                );
              },
            ),
          ),
        ],
      ],
    );
  }
}
