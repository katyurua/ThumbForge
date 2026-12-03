import 'dart:io';
import 'package:flutter/material.dart';
import '../../services/app_logger.dart';
import '../../services/portable_storage.dart';

class FfmpegGuideDialog extends StatelessWidget {
  const FfmpegGuideDialog({
    super.key,
    required this.onRefresh,
  });

  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('FFmpeg 与便携目录说明'),
      content: SelectableText(
        'ThumbForge 为绿色便携版，不包含 FFmpeg 二进制文件，请自行准备：\n\n'
        '1. 优先检测系统环境变量 PATH 中的 ffmpeg.exe 与 ffprobe.exe。\n'
        '2. 若未配置环境变量，可将 ffmpeg.exe 与 ffprobe.exe 放入程序目录的 ffmpeg 文件夹：\n'
        '   ${PortableStorage.localFfmpegDir}\n'
        '   (或 ${PortableStorage.localFfmpegDir}${Platform.pathSeparator}bin)\n\n'
        '配置文件：${PortableStorage.configFilePath}\n'
        '日志文件：${AppLogger.currentLogPath ?? PortableStorage.logsDir}',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
        FilledButton(
          onPressed: () {
            Navigator.pop(context);
            onRefresh();
          },
          child: const Text('重新检测'),
        ),
      ],
    );
  }
}
