import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'models/thumbnail_config.dart';
import 'models/video_item.dart';
import 'services/ffmpeg_locator.dart';
import 'services/portable_storage.dart';
import 'state/app_controller.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ThumbForgeApp());
}

class ThumbForgeApp extends StatelessWidget {
  const ThumbForgeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ThumbForge — Portable Video Thumbnailer',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorSchemeSeed: const Color(0xFF4F8CFF),
        scaffoldBackgroundColor: const Color(0xFF0E1015),
        cardColor: const Color(0xFF161922),
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final AppController _ctrl = AppController();
  bool _isDraggingOver = false;
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    _ctrl.addListener(_onChanged);
    unawaited(_ctrl.init());
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _ctrl.removeListener(_onChanged);
    _ctrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _pickVideos() async {
    const typeGroup = XTypeGroup(
      label: '视频文件',
      extensions: [
        'mp4',
        'mkv',
        'avi',
        'mov',
        'wmv',
        'flv',
        'webm',
        'm4v',
        'ts',
        'mts',
        'm2ts',
        'mpg',
        'mpeg',
        '3gp',
      ],
    );
    final files = await openFiles(acceptedTypeGroups: [typeGroup]);
    if (files.isNotEmpty) {
      await _ctrl.addVideoPaths(files.map((f) => f.path).toList());
    }
  }

  Future<void> _pickCustomOutputDir() async {
    final dir = await getDirectoryPath(confirmButtonText: '选择输出文件夹');
    if (dir != null && dir.isNotEmpty) {
      _ctrl.updateConfig(
        _ctrl.config.copyWith(
          outputDirMode: OutputDirectoryMode.custom,
          customOutputDir: dir,
        ),
      );
    }
  }

  Future<void> _handleDrop(DropDetails details) async {
    setState(() => _isDraggingOver = false);
    final paths = <String>[];
    for (final item in details.items) {
      if (item is DropFileItem) {
        paths.add(item.localPath ?? item.file.path);
      } else if (item is DropDirectoryItem) {
        final local = item.localPath;
        if (local != null && local.isNotEmpty) {
          paths.add(local);
        } else {
          await for (final child in item.directory.list()) {
            if (child is XFile) {
              paths.add(child.path);
            }
          }
        }
      }
    }
    if (paths.isNotEmpty) {
      await _ctrl.addVideoPaths(paths);
    }
  }

  void _showFfmpegGuideDialog() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('FFmpeg 配置说明'),
        content: SelectableText(
          'ThumbForge 为绿色便携版，不包含 FFmpeg 二进制文件，请自行准备：\n\n'
          '1. 优先检测系统环境变量 PATH 中的 ffmpeg.exe 与 ffprobe.exe。\n'
          '2. 若未配置环境变量，可将 ffmpeg.exe 与 ffprobe.exe 放入程序所在目录的 ffmpeg 文件夹：\n'
          '   ${PortableStorage.localFfmpegDir}\n'
          '   (或 ${PortableStorage.localFfmpegDir}${Platform.pathSeparator}bin)\n\n'
          '所有配置文件与默认输出均保存在程序目录：\n'
          '   ${PortableStorage.appDir}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('关闭'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              unawaited(_ctrl.refreshFfmpeg());
            },
            child: const Text('重新检测'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return KeyboardListener(
      focusNode: _focusNode,
      autofocus: true,
      onKeyEvent: (event) {
        if (event is KeyDownEvent) {
          if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
            _ctrl.previousVideo();
          } else if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
            _ctrl.nextVideo();
          }
        }
      },
      child: DropTarget(
        onEnter: (_) => setState(() => _isDraggingOver = true),
        onLeave: () => setState(() => _isDraggingOver = false),
        onDrop: _handleDrop,
        child: Scaffold(
          body: Stack(
            children: [
              Column(
                children: [
                  _buildTopBar(),
                  const Divider(height: 1, color: Color(0xFF232836)),
                  Expanded(
                    child: Row(
                      children: [
                        SizedBox(width: 340, child: _buildSidebar()),
                        const VerticalDivider(
                          width: 1,
                          color: Color(0xFF232836),
                        ),
                        Expanded(child: _buildPreviewPane()),
                      ],
                    ),
                  ),
                ],
              ),
              if (_isDraggingOver)
                Positioned.fill(
                  child: IgnorePointer(
                    child: Container(
                      color: const Color(0xAA0E1015),
                      child: Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 36,
                            vertical: 28,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF1A2233),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: const Color(0xFF4F8CFF),
                              width: 2,
                            ),
                          ),
                          child: const Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.video_file_outlined,
                                size: 48,
                                color: Color(0xFF4F8CFF),
                              ),
                              SizedBox(height: 12),
                              Text(
                                '松开即可添加单个或多个视频',
                                style: TextStyle(
                                  fontSize: 18,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    final ff = _ctrl.ffmpegInfo;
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
          InkWell(
            onTap: _showFfmpegGuideDialog,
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
                    _ctrl.isCheckingFfmpeg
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
          const SizedBox(width: 8),
          IconButton(
            tooltip: '重新检测 FFmpeg',
            onPressed: _ctrl.isCheckingFfmpeg ? null : _ctrl.refreshFfmpeg,
            icon: const Icon(Icons.refresh, size: 18),
          ),
        ],
      ),
    );
  }

  Widget _buildSidebar() {
    final cfg = _ctrl.config;

    return Container(
      color: const Color(0xFF12151E),
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          // Add & Queue
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _pickVideos,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('添加视频 (可拖入)'),
                ),
              ),
              if (_ctrl.videos.isNotEmpty) ...[
                const SizedBox(width: 8),
                IconButton(
                  tooltip: '清空列表',
                  onPressed: _ctrl.clearVideos,
                  icon: const Icon(Icons.delete_sweep_outlined, size: 20),
                ),
              ],
            ],
          ),
          if (_ctrl.videos.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              constraints: const BoxConstraints(maxHeight: 165),
              decoration: BoxDecoration(
                color: const Color(0xFF171B26),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFF252B3B)),
              ),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: _ctrl.videos.length,
                itemBuilder: (ctx, i) {
                  final v = _ctrl.videos[i];
                  final selected = i == _ctrl.currentIndex;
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
                    leading: Text(
                      '${i + 1}',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF9CA3AF),
                      ),
                    ),
                    trailing: IconButton(
                      icon: const Icon(Icons.close, size: 15),
                      onPressed: () => _ctrl.removeVideoAt(i),
                    ),
                    onTap: () => _ctrl.selectIndex(i),
                  );
                },
              ),
            ),
          ],

          const SizedBox(height: 16),
          _sectionTitle('网格布局 (默认 3×4)'),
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
                      _ctrl.updateConfig(cfg.copyWith(columns: v)),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _stepperBox(
                  label: '行数 (Rows)',
                  value: cfg.rows,
                  min: 1,
                  max: 12,
                  onChanged: (v) => _ctrl.updateConfig(cfg.copyWith(rows: v)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _sliderRow(
            label: '单格宽度: ${cfg.tileWidth} px',
            value: cfg.tileWidth.toDouble(),
            min: 160,
            max: 960,
            divisions: 16,
            onChanged: (v) =>
                _ctrl.updateConfig(cfg.copyWith(tileWidth: v.round())),
          ),
          _sliderRow(
            label: '网格间距: ${cfg.spacing} px',
            value: cfg.spacing.toDouble(),
            min: 0,
            max: 32,
            divisions: 16,
            onChanged: (v) =>
                _ctrl.updateConfig(cfg.copyWith(spacing: v.round())),
          ),
          _sliderRow(
            label: '圆角半径: ${cfg.cornerRadius} px',
            value: cfg.cornerRadius.toDouble(),
            min: 0,
            max: 20,
            divisions: 20,
            onChanged: (v) =>
                _ctrl.updateConfig(cfg.copyWith(cornerRadius: v.round())),
          ),

          const SizedBox(height: 8),
          _sectionTitle('外观与信息'),
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: const Text('显示顶部视频信息', style: TextStyle(fontSize: 13)),
            value: cfg.showHeader,
            onChanged: (v) => _ctrl.updateConfig(cfg.copyWith(showHeader: v)),
          ),
          SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: const Text('显示每格时间戳', style: TextStyle(fontSize: 13)),
            value: cfg.showTimestamps,
            onChanged: (v) =>
                _ctrl.updateConfig(cfg.copyWith(showTimestamps: v)),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              const Text('背景色', style: TextStyle(fontSize: 12)),
              const Spacer(),
              for (final colorVal in const [
                0xFF12141A,
                0xFF000000,
                0xFF1E293B,
                0xFFF3F4F6,
                0xFFFFFFFF,
              ])
                GestureDetector(
                  onTap: () => _ctrl.updateConfig(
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
                            : const Color(0xFF4B5563),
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
                _ctrl.updateConfig(cfg.copyWith(outputFormat: v));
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
                  _ctrl.updateConfig(cfg.copyWith(webpLossless: v)),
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
                  _ctrl.updateConfig(cfg.copyWith(quality: v.round())),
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
                _ctrl.updateConfig(cfg.copyWith(outputDirMode: v));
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

  Widget _buildPreviewPane() {
    final current = _ctrl.currentVideo;

    return Column(
      children: [
        // Circular multi-video navigation bar
        Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          color: const Color(0xFF151822),
          child: Row(
            children: [
              IconButton.outlined(
                tooltip: '上一个 (←)',
                onPressed: _ctrl.videos.length > 1 ? _ctrl.previousVideo : null,
                icon: const Icon(Icons.chevron_left, size: 20),
              ),
              const SizedBox(width: 8),
              IconButton.outlined(
                tooltip: '下一个 (→)',
                onPressed: _ctrl.videos.length > 1 ? _ctrl.nextVideo : null,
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
                        '${_ctrl.currentIndex + 1} / ${_ctrl.videos.length}   ${current.name}'
                        '${current.extractionMs != null ? '   •   关键帧提取 ${current.extractionMs} ms' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
              ),
              if (current?.isLoading == true || _ctrl.isRenderingPreview)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
        ),
        const Divider(height: 1, color: Color(0xFF232836)),

        // Main live preview canvas
        Expanded(
          child: Container(
            color: const Color(0xFF0B0D12),
            padding: const EdgeInsets.all(16),
            child: _buildPreviewContent(current),
          ),
        ),

        // Bottom export bar
        const Divider(height: 1, color: Color(0xFF232836)),
        Container(
          height: 58,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          color: const Color(0xFF13161F),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _ctrl.statusMessage ??
                      '配置文件保存于程序目录 (${PortableStorage.appDir})',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF9CA3AF),
                  ),
                ),
              ),
              if (_ctrl.isExporting && _ctrl.exportTotal > 1) ...[
                SizedBox(
                  width: 120,
                  child: LinearProgressIndicator(
                    value: _ctrl.exportDone / _ctrl.exportTotal,
                  ),
                ),
                const SizedBox(width: 12),
              ],
              OutlinedButton.icon(
                onPressed: current != null &&
                        _ctrl.ffmpegInfo.isReady &&
                        !_ctrl.isExporting
                    ? _ctrl.exportCurrent
                    : null,
                icon: const Icon(Icons.image_outlined, size: 18),
                label: const Text('导出当前'),
              ),
              const SizedBox(width: 10),
              FilledButton.icon(
                onPressed: _ctrl.videos.isNotEmpty &&
                        _ctrl.ffmpegInfo.isReady &&
                        !_ctrl.isExporting
                    ? _ctrl.exportAll
                    : null,
                icon: const Icon(Icons.bolt, size: 18),
                label: Text(
                  _ctrl.videos.length > 1
                      ? '批量导出全部 (${_ctrl.videos.length})'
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
    if (!_ctrl.ffmpegInfo.isReady && !_ctrl.isCheckingFfmpeg) {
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
              onPressed: _ctrl.refreshFfmpeg,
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
          onTap: _pickVideos,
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
                  '默认 3×4 网格 • 关键帧极速直出 • 实时可视化预览',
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

    final img = _ctrl.previewImage;
    if (img == null) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 12),
            Text('正在极速提取关键帧...', style: TextStyle(color: Color(0xFF9CA3AF))),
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
          Text(label, style: const TextStyle(fontSize: 11, color: Color(0xFF9CA3AF))),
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
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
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
