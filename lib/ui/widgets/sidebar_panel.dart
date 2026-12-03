import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import '../../models/thumbnail_config.dart';
import '../../state/app_controller.dart';

class SidebarPanel extends StatelessWidget {
  const SidebarPanel({
    super.key,
    required this.controller,
    required this.onPickVideos,
  });

  final AppController controller;
  final VoidCallback onPickVideos;

  Future<void> _pickCustomOutputDir() async {
    final dir = await getDirectoryPath(confirmButtonText: '选择输出文件夹');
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
    final cfg = controller.config;
    final metrics = cfg.computeLayoutMetrics();

    return Container(
      color: const Color(0xFF12151E),
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: onPickVideos,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('添加视频 (可拖入)'),
                ),
              ),
              if (controller.videos.isNotEmpty) ...[
                const SizedBox(width: 8),
                IconButton(
                  tooltip: '清空列表',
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
                      v.extractedSignature ==
                          controller.currentExtractionSignature;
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

          const SizedBox(height: 14),
          _sectionTitle('网格与尺寸 (默认 3×4)'),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _stepperBox(
                  label: '列数 (Columns)',
                  value: cfg.columns,
                  min: 1,
                  max: 10,
                  onChanged: (v) =>
                      controller.updateConfig(cfg.copyWith(columns: v)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _stepperBox(
                  label: '行数 (Rows)',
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
            title: const Text('指定输出图片总宽度', style: TextStyle(fontSize: 13)),
            subtitle: Text(
              cfg.useOutputWidth
                  ? '已忽略单格宽度 • 单格 ${metrics.tileWidth}px • 两侧黑边 ${metrics.leftPadding}/${metrics.rightPadding}px'
                  : '关闭时由单格宽度决定总宽度 (${metrics.totalWidth}px)',
              style: const TextStyle(fontSize: 11, color: Color(0xFF9CA3AF)),
            ),
            value: cfg.useOutputWidth,
            onChanged: (v) =>
                controller.updateConfig(cfg.copyWith(useOutputWidth: v)),
          ),
          if (cfg.useOutputWidth)
            _sliderRow(
              label: '输出总宽度: ${cfg.outputWidth} px',
              value: cfg.outputWidth.toDouble(),
              min: 640,
              max: 4096,
              divisions: 54,
              onChanged: (v) => controller
                  .updateConfig(cfg.copyWith(outputWidth: v.round())),
            )
          else
            _sliderRow(
              label: '单格宽度: ${cfg.tileWidth} px',
              value: cfg.tileWidth.toDouble(),
              min: 160,
              max: 960,
              divisions: 16,
              onChanged: (v) =>
                  controller.updateConfig(cfg.copyWith(tileWidth: v.round())),
            ),

          _sliderRow(
            label: '网格间距: ${cfg.spacing} px',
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
            title: const Text('启用图片圆角', style: TextStyle(fontSize: 13)),
            value: cfg.enableRoundedCorners,
            onChanged: (v) =>
                controller.updateConfig(cfg.copyWith(enableRoundedCorners: v)),
          ),
          if (cfg.enableRoundedCorners)
            _sliderRow(
              label: '圆角半径: ${cfg.cornerRadius} px',
              value: cfg.cornerRadius.toDouble(),
              min: 1,
              max: 24,
              divisions: 23,
              onChanged: (v) => controller
                  .updateConfig(cfg.copyWith(cornerRadius: v.round())),
            ),

          const SizedBox(height: 6),
          _sectionTitle('模式与外观'),
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: const Text('精确模式 (按间隔秒数精确解码)',
                style: TextStyle(fontSize: 13)),
            subtitle: Text(
              cfg.accurateMode
                  ? '优先 GPU解码 > GPU加速 > CPU解码，超出格数跳过'
                  : '关闭时使用极速关键帧直出 (均分总时长)',
              style: const TextStyle(fontSize: 11, color: Color(0xFF9CA3AF)),
            ),
            value: cfg.accurateMode,
            onChanged: (v) =>
                controller.updateConfig(cfg.copyWith(accurateMode: v)),
          ),
          if (cfg.accurateMode)
            _sliderRow(
              label:
                  '每隔 ${cfg.intervalSeconds.toStringAsFixed(cfg.intervalSeconds % 1 == 0 ? 0 : 1)} 秒截取 1 帧',
              value: cfg.intervalSeconds,
              min: 1,
              max: 120,
              divisions: 119,
              onChanged: (v) => controller.updateConfig(
                cfg.copyWith(intervalSeconds: v.roundToDouble()),
              ),
            ),
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: const Text('多视频时自动生成全部预览', style: TextStyle(fontSize: 13)),
            value: cfg.autoGenerateAllPreviews,
            onChanged: (v) => controller
                .updateConfig(cfg.copyWith(autoGenerateAllPreviews: v)),
          ),
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: const Text('显示顶部视频信息', style: TextStyle(fontSize: 13)),
            value: cfg.showHeader,
            onChanged: (v) =>
                controller.updateConfig(cfg.copyWith(showHeader: v)),
          ),
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: const Text('显示每格时间戳', style: TextStyle(fontSize: 13)),
            value: cfg.showTimestamps,
            onChanged: (v) =>
                controller.updateConfig(cfg.copyWith(showTimestamps: v)),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              const Text('背景色', style: TextStyle(fontSize: 12)),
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

          const SizedBox(height: 16),
          _sectionTitle('输出格式与路径'),
          const SizedBox(height: 8),
          DropdownButtonFormField<OutputFormat>(
            initialValue: cfg.outputFormat,
            decoration: const InputDecoration(
              isDense: true,
              border: OutlineInputBorder(),
              labelText: '图片格式',
            ),
            items: OutputFormat.values
                .map(
                  (f) => DropdownMenuItem(
                    value: f,
                    child: Text(
                      '${f.label} — ${f.description}',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                )
                .toList(),
            onChanged: (v) {
              if (v != null) {
                controller.updateConfig(cfg.copyWith(outputFormat: v));
              }
            },
          ),
          if (cfg.outputFormat == OutputFormat.webp)
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: const Text('WebP 无损模式', style: TextStyle(fontSize: 13)),
              value: cfg.webpLossless,
              onChanged: (v) =>
                  controller.updateConfig(cfg.copyWith(webpLossless: v)),
            ),
          if (cfg.outputFormat.supportsQuality &&
              !(cfg.outputFormat == OutputFormat.webp && cfg.webpLossless))
            _sliderRow(
              label: '压缩质量: ${cfg.quality}%',
              value: cfg.quality.toDouble(),
              min: 20,
              max: 100,
              divisions: 16,
              onChanged: (v) =>
                  controller.updateConfig(cfg.copyWith(quality: v.round())),
            ),
          const SizedBox(height: 10),
          DropdownButtonFormField<OutputDirectoryMode>(
            initialValue: cfg.outputDirMode,
            decoration: const InputDecoration(
              isDense: true,
              border: OutlineInputBorder(),
              labelText: '保存位置',
            ),
            items: OutputDirectoryMode.values
                .map(
                  (m) => DropdownMenuItem(
                    value: m,
                    child: Text(m.label, style: const TextStyle(fontSize: 13)),
                  ),
                )
                .toList(),
            onChanged: (v) {
              if (v != null) {
                controller.updateConfig(cfg.copyWith(outputDirMode: v));
              }
            },
          ),
          if (cfg.outputDirMode == OutputDirectoryMode.custom) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    cfg.customOutputDir.isEmpty ? '未选择目录' : cfg.customOutputDir,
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
                  child: const Text('浏览'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _sectionTitle(String text) {
    return Text(
      text,
      style: const TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: Color(0xFF9CA3AF),
        letterSpacing: 0.4,
      ),
    );
  }

  Widget _stepperBox({
    required String label,
    required int value,
    required int min,
    required int max,
    required ValueChanged<int> onChanged,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF171B26),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFF252B3B)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label,
              style: const TextStyle(fontSize: 11, color: Color(0xFF9CA3AF))),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              InkWell(
                onTap: value > min ? () => onChanged(value - 1) : null,
                child: Icon(
                  Icons.remove_circle_outline,
                  size: 18,
                  color: value > min ? Colors.white : const Color(0xFF4B5563),
                ),
              ),
              Text(
                '$value',
                style:
                    const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              InkWell(
                onTap: value < max ? () => onChanged(value + 1) : null,
                child: Icon(
                  Icons.add_circle_outline,
                  size: 18,
                  color: value < max ? Colors.white : const Color(0xFF4B5563),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _sliderRow({
    required String label,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required ValueChanged<double> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontSize: 12)),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          onChanged: onChanged,
        ),
      ],
    );
  }
}
