import 'dart:io';
import '../models/thumbnail_config.dart';
import '../models/video_item.dart';
import '../services/ffmpeg_locator.dart';
import '../services/gpu_detector.dart';

enum AppLanguage {
  auto('auto'),
  zh('zh'),
  en('en');

  const AppLanguage(this.code);
  final String code;

  static AppLanguage fromString(String? value) {
    if (value == 'zh_CN' || value == 'zh_TW' || value == 'zh') {
      return AppLanguage.zh;
    }
    if (value == 'en') {
      return AppLanguage.en;
    }
    return AppLanguage.auto;
  }
}

class AppStrings {
  AppStrings._(this.isZh);

  final bool isZh;

  static AppStrings resolve(AppLanguage pref) {
    if (pref == AppLanguage.zh) return AppStrings._(true);
    if (pref == AppLanguage.en) return AppStrings._(false);
    final sys = Platform.localeName.toLowerCase();
    return AppStrings._(sys.startsWith('zh'));
  }

  String _t(String zhText, String enText) => isZh ? zhText : enText;

  String languageOptionLabel(AppLanguage lang) => switch (lang) {
        AppLanguage.auto => _t('自动 (跟随系统)', 'Auto (System)'),
        AppLanguage.zh => '简体中文',
        AppLanguage.en => 'English',
      };

  // Top bar & dialogs
  String get appTitle => 'ThumbForge';
  String get portableBadge => 'Portable';
  String get logsFolder => _t('日志目录', 'Logs');
  String get checkingFfmpeg => _t('正在检测 FFmpeg...', 'Checking FFmpeg...');
  String get ffmpegMissingShort =>
      _t('未检测到 FFmpeg — 点击查看配置', 'FFmpeg not found — Click for setup');
  String ffmpegReady(FfmpegSource source) => _t(
        'FFmpeg 就绪 (${ffmpegSourceLabel(source)})',
        'FFmpeg Ready (${ffmpegSourceLabel(source)})',
      );
  String get rescanFfmpeg => _t('重新检测 FFmpeg', 'Re-scan FFmpeg');

  String ffmpegSourceLabel(FfmpegSource source) => switch (source) {
        FfmpegSource.systemPath => _t('系统环境变量 PATH', 'System PATH'),
        FfmpegSource.localFolder => _t('程序目录 ffmpeg 文件夹', 'Portable ffmpeg folder'),
        FfmpegSource.missing => _t('未检测到 FFmpeg', 'Not found'),
      };

  String get guideTitle => _t('FFmpeg 与便携目录说明', 'FFmpeg & Portable Guide');
  String guideBody(
    String localFfmpegDir,
    String sep,
    String configPath,
    String logPath,
  ) =>
      _t(
        'ThumbForge 为绿色便携版，不包含 FFmpeg 二进制文件，请自行准备：\n\n'
        '1. 优先检测系统环境变量 PATH 中的 ffmpeg.exe 与 ffprobe.exe。\n'
        '2. 若未配置环境变量，可将 ffmpeg.exe 与 ffprobe.exe 放入程序目录的 ffmpeg 文件夹：\n'
        '   $localFfmpegDir\n'
        '   (或 $localFfmpegDir${sep}bin)\n\n'
        '配置文件：$configPath\n'
        '日志文件：$logPath',
        'ThumbForge is portable and does not bundle FFmpeg binaries:\n\n'
        '1. First checks ffmpeg.exe & ffprobe.exe in system PATH.\n'
        '2. Otherwise, place ffmpeg.exe & ffprobe.exe inside:\n'
        '   $localFfmpegDir\n'
        '   (or $localFfmpegDir${sep}bin)\n\n'
        'Config: $configPath\n'
        'Log: $logPath',
      );
  String get close => _t('关闭', 'Close');
  String get rescan => _t('重新检测', 'Re-scan');

  // Drop & queue
  String get videoFileTypeLabel => _t('视频文件', 'Video Files');
  String get addVideosBtn => _t('添加视频 (可拖入)', 'Add Videos (or Drop)');
  String get clearList => _t('清空列表', 'Clear List');
  String get dropOverlay =>
      _t('松开即可添加单个或多个视频', 'Drop to add single or multiple videos');
  String get dropZoneTitle =>
      _t('拖入单个或多个视频，或点击此处选择', 'Drop single or multiple videos, or click here');
  String get dropZoneSubtitle => _t(
        '默认 3×4 网格 • 关键帧极速直出 • 支持精确解码模式',
        'Default 3×4 Grid • Fast Keyframes • Accurate GPU/CPU Decode',
      );
  String get ffmpegMissingTitle =>
      _t('未检测到 FFmpeg / FFprobe', 'FFmpeg / FFprobe Not Found');
  String ffmpegMissingDesc(String dir) => _t(
        '请将 FFmpeg 添加到系统 PATH，或放入 $dir',
        'Add FFmpeg to system PATH or place it in $dir',
      );

  // Sidebar sections
  String get secGridSize =>
      _t('网格与尺寸 (默认 3×4)', 'Grid & Dimensions (Default 3×4)');
  String get columns => _t('列数 (Columns)', 'Columns');
  String get rows => _t('行数 (Rows)', 'Rows');
  String get useOutputWidth => _t('指定输出图片总宽度', 'Custom Output Width');
  String useOutputWidthOnSub(int tileW, int leftPad, int rightPad) => _t(
        '已忽略单格宽度 • 单格 ${tileW}px • 两侧黑边 $leftPad/${rightPad}px',
        'Tile width ignored • Tile ${tileW}px • Borders $leftPad/${rightPad}px',
      );
  String useOutputWidthOffSub(int totalW) => _t(
        '关闭时由单格宽度决定总宽度 (${totalW}px)',
        'Off: Total width derived from tile width (${totalW}px)',
      );
  String outputWidthLabel(int w) => _t('输出总宽度: $w px', 'Output Width: $w px');
  String tileWidthLabel(int w) => _t('单格宽度: $w px', 'Tile Width: $w px');
  String spacingLabel(int v) => _t('网格间距: $v px', 'Grid Spacing: $v px');
  String get enableRoundedCorners => _t('启用图片圆角', 'Rounded Corners');
  String cornerRadiusLabel(int r) => _t('圆角半径: $r px', 'Corner Radius: $r px');

  String get secModeAppearance => _t('模式与外观', 'Mode & Appearance');
  String get accurateMode =>
      _t('精确模式 (按间隔秒数精确解码)', 'Accurate Mode (Interval Seek)');
  String get accurateModeOnSub => _t(
        '优先显卡硬解 (NV / AMD / Intel)，超出格数跳过',
        'GPU-first accurate decode, skips overflow',
      );
  String get accurateModeOffSub => _t(
        '关闭时使用极速关键帧直出 (均分总时长)',
        'Off: Ultra-fast evenly spaced keyframes',
      );
  String get intervalLabel => _t('截图间隔 (秒)', 'Interval (seconds)');
  String get intervalHint => _t('输入整数秒数，如 10', 'Enter integer seconds, e.g. 10');
  String get intervalSuffix => _t('秒 / 帧', 'sec / frame');
  String get gpuSelectLabel =>
      _t('硬解显卡选择 (检测到多个显卡)', 'GPU Selection (Multiple GPUs)');
  String get gpuAutoPriority => _t('自动优先 (独显优先)', 'Auto (Discrete GPU First)');
  String get decodeModeLabel => _t('解码方式 (支持手动指定测试)', 'Decode Backend');
  String get scaleModeLabel => _t('缩放方式 (GPU / CPU 缩放)', 'Scaling Method');
  String get seekStrategyLabel => _t('定位策略 (Seek 方式)', 'Seek Strategy');
  String get hwDownloadLabel =>
      _t('GPU 帧回传像素格式 (hwdownload)', 'GPU Download Format');
  String get pipeFormatLabel => _t('内存管道格式 (image2pipe)', 'Pipe Format');

  String get autoGenAll =>
      _t('多视频时自动生成全部预览', 'Auto-generate all previews');
  String concurrencyAuto(int maxW) => _t(
        '并发 FFmpeg 进程数: 自动 (上限 $maxW，避开 CPU 0)',
        'Worker Processes: Auto (max $maxW, avoid CPU 0)',
      );
  String concurrencyManual(int val, int maxW) => _t(
        '并发 FFmpeg 进程数: $val / $maxW (避开 CPU 0)',
        'Worker Processes: $val / $maxW (avoid CPU 0)',
      );
  String get showHeader => _t('显示顶部视频信息', 'Show Video Info Header');
  String get showTimestamps => _t('显示每格时间戳', 'Show Tile Timestamps');
  String get backgroundColor => _t('背景色', 'Background');

  String get secOutput => _t('输出格式与路径', 'Output Format & Path');
  String get imageFormat => _t('图片格式', 'Image Format');
  String get webpLossless => _t('WebP 无损模式', 'WebP Lossless');
  String qualityLabel(int q) => _t('压缩质量: $q%', 'Quality: $q%');
  String get saveLocation => _t('保存位置', 'Save Location');
  String get notSelected => _t('未选择目录', 'No folder selected');
  String get browse => _t('浏览', 'Browse');
  String get pickOutputDialog => _t('选择输出文件夹', 'Select Output Folder');

  // Enum labels
  String outputFormatOption(OutputFormat f) {
    final desc = switch (f) {
      OutputFormat.png => _t('无损通用 (默认)', 'Lossless (Default)'),
      OutputFormat.jpg => _t('高压缩体积小', 'Compact lossy'),
      OutputFormat.webp => _t('LibWebP 高效编码', 'LibWebP efficient'),
      OutputFormat.bmp => _t('无压缩位图', 'Uncompressed bitmap'),
      OutputFormat.tiff => _t('高保真归档', 'Archival lossless'),
    };
    return '${f.label} — $desc';
  }

  String outputDirModeLabel(OutputDirectoryMode m) => switch (m) {
        OutputDirectoryMode.sameAsVideo => _t('视频所在目录', 'Same folder as video'),
        OutputDirectoryMode.portableOutput =>
          _t('工具目录 /output', 'Portable /output folder'),
        OutputDirectoryMode.custom => _t('自定义目录', 'Custom folder'),
      };

  String decodeModeOption(DecodeModePreference m) => switch (m) {
        DecodeModePreference.auto =>
          _t('自动优先 (显卡硬解优先)', 'Auto (GPU Hardware First)'),
        DecodeModePreference.qsvScale =>
          _t('Intel QSV + GPU帧输出', 'Intel QSV + GPU Surface'),
        DecodeModePreference.qsv => _t('Intel QSV 解码', 'Intel QSV Decode'),
        DecodeModePreference.cudaScale =>
          _t('NVIDIA CUDA + GPU帧输出', 'NVIDIA CUDA + GPU Surface'),
        DecodeModePreference.cuda => _t('NVIDIA CUDA 解码', 'NVIDIA CUDA Decode'),
        DecodeModePreference.d3d12va => 'Direct3D 12 (D3D12VA)',
        DecodeModePreference.d3d11va => 'Direct3D 11 (D3D11VA)',
        DecodeModePreference.dxva2 => _t('DXVA2 硬件加速', 'DXVA2 Hardware Accel'),
        DecodeModePreference.vulkan => _t('Vulkan 硬解', 'Vulkan Video'),
        DecodeModePreference.cpu => _t('纯 CPU 软件解码', 'CPU Software Decode'),
      };

  String scaleBackendOption(ScaleBackendPreference m) => switch (m) {
        ScaleBackendPreference.auto =>
          _t('自动匹配 (随解码器)', 'Auto (Match Decoder)'),
        ScaleBackendPreference.gpuQsv =>
          _t('GPU 缩放: scale_qsv (Intel)', 'GPU Scale: scale_qsv (Intel)'),
        ScaleBackendPreference.gpuCuda =>
          _t('GPU 缩放: scale_cuda (NVIDIA)', 'GPU Scale: scale_cuda (NVIDIA)'),
        ScaleBackendPreference.gpuVulkan =>
          _t('GPU 缩放: scale_vulkan', 'GPU Scale: scale_vulkan'),
        ScaleBackendPreference.gpuLibplacebo =>
          _t('GPU 缩放: libplacebo', 'GPU Scale: libplacebo'),
        ScaleBackendPreference.cpuFastBilinear =>
          _t('CPU 缩放: fast_bilinear (最快)', 'CPU Scale: fast_bilinear (Fastest)'),
        ScaleBackendPreference.cpuBilinear =>
          _t('CPU 缩放: bilinear', 'CPU Scale: bilinear'),
        ScaleBackendPreference.cpuBicubic =>
          _t('CPU 缩放: bicubic (锐利)', 'CPU Scale: bicubic (Sharp)'),
        ScaleBackendPreference.cpuLanczos =>
          _t('CPU 缩放: lanczos (高画质)', 'CPU Scale: lanczos (Best Quality)'),
      };

  String seekStrategyOption(SeekStrategyPreference m) => switch (m) {
        SeekStrategyPreference.fastInputSeek =>
          _t('-ss 前置 (极速跳转+精确解码)', 'Fast Input Seek (-ss before -i)'),
        SeekStrategyPreference.accurateOutputSeek =>
          _t('-ss 后置 (全量顺序解码)', 'Output Seek (-ss after -i)'),
        SeekStrategyPreference.noAccurateSeek =>
          _t('-noaccurate_seek (强制关键帧)', 'Keyframe Only (-noaccurate_seek)'),
      };

  String pipeFormatOption(PipeFormatPreference m) => switch (m) {
        PipeFormatPreference.bmp =>
          _t('BMP 无压缩管道 (最快)', 'BMP Uncompressed Pipe (Fastest)'),
        PipeFormatPreference.png =>
          _t('PNG 管道 (内存占用低)', 'PNG Pipe (Low Memory)'),
        PipeFormatPreference.mjpeg =>
          _t('MJPEG 管道 (极小带宽)', 'MJPEG Pipe (Low Bandwidth)'),
      };

  String hwDownloadOption(HwDownloadFormatPreference m) => switch (m) {
        HwDownloadFormatPreference.nv12 => _t('nv12 (通用默认)', 'nv12 (Default)'),
        HwDownloadFormatPreference.bgr0 => _t('bgr0 (RGB直出)', 'bgr0 (Direct RGB)'),
        HwDownloadFormatPreference.yuv420p =>
          _t('yuv420p (兼容性最佳)', 'yuv420p (Best Compatibility)'),
      };

  String decoderBackendLabel(DecoderBackend b) => switch (b) {
        DecoderBackend.keyframeFast => _t('关键帧直出', 'Keyframe Fast'),
        DecoderBackend.gpuDecode => _t('GPU 解码', 'GPU Decode'),
        DecoderBackend.gpuAccel => _t('GPU 加速', 'GPU Accel'),
        DecoderBackend.cpuDecode => _t('CPU 解码', 'CPU Decode'),
      };

  String gpuDisplayLabel(GpuDevice gpu) {
    final vendor = switch (gpu.vendor) {
      GpuVendor.nvidia => 'NVIDIA',
      GpuVendor.amd => 'AMD',
      GpuVendor.intel => 'Intel',
      GpuVendor.other => _t('其他', 'Other'),
    };
    final kind = gpu.isIntegrated ? _t('核显', 'iGPU') : _t('独显', 'dGPU');
    return '${gpu.name} ($vendor $kind)';
  }

  // Preview pane & footer
  String get prevTooltip => _t('上一个 (←)', 'Previous (←)');
  String get nextTooltip => _t('下一个 (→)', 'Next (→)');
  String get waitingVideo => _t('等待添加视频...', 'Waiting for videos...');
  String preGenerating(int done, int total) => _t(
        '正在自动预生成全部预览 ($done/$total)',
        'Auto-generating previews ($done/$total)',
      );
  String get extractingFrames => _t('正在提取视频帧...', 'Extracting frames...');
  String parseFailed(String err) => _t('解析失败: $err', 'Failed: $err');
  String defaultFooter(String dir) => _t(
        '所有配置与日志均保存在程序目录 ($dir)',
        'Portable config & logs stored in $dir',
      );
  String get exportCurrent => _t('导出当前', 'Export Current');
  String exportAll(int count) => _t('批量导出全部 ($count)', 'Export All ($count)');
  String get exportSingle => _t('导出缩略图', 'Export Thumbnail');

  // Status & errors
  String get msgNoSupportedVideos =>
      _t('未检测到支持的视频文件', 'No supported video files found');
  String get msgAlreadyInList =>
      _t('所选视频已在列表中', 'Selected videos are already in the list');
  String msgAddedVideos(int n) => _t('已添加 $n 个视频', 'Added $n video(s)');
  String get msgCleared => _t('已清空列表', 'Cleared list');
  String msgExporting(String name) =>
      _t('正在导出 $name...', 'Exporting $name...');
  String msgExportSuccess(int ms, String path) =>
      _t('导出成功 ($ms ms): $path', 'Exported ($ms ms): $path');
  String msgExportFailed(String err) => _t('导出失败: $err', 'Export failed: $err');
  String msgBatchExporting(int total) =>
      _t('正在批量导出 $total 个视频...', 'Batch exporting $total videos...');
  String msgBatchProgress(int done, int total, String name) => _t(
        '正在批量导出 ($done/$total): $name',
        'Batch exporting ($done/$total): $name',
      );
  String msgBatchDone(int ok, int total, String sec) => _t(
        '批量导出完成：$ok/$total 个文件，总耗时 ${sec}s',
        'Batch export done: $ok/$total in ${sec}s',
      );
  String msgBatchInterrupted(int done, int total, String err) => _t(
        '批量导出中断 ($done/$total): $err',
        'Batch export interrupted ($done/$total): $err',
      );

  // Contact sheet header
  String headerInfo({
    required String duration,
    required String resolution,
    required String codec,
    required String size,
    required int cols,
    required int rows,
    required bool accurateMode,
    required String intervalStr,
  }) {
    final modeTag = accurateMode
        ? _t('精确模式 (${intervalStr}s)', 'Accurate (${intervalStr}s)')
        : _t('关键帧模式', 'Keyframe');
    return isZh
        ? '时长 $duration   •   分辨率 $resolution   •   编码 $codec   •   大小 $size   •   $cols×$rows $modeTag'
        : 'Duration $duration   •   $resolution   •   $codec   •   $size   •   $cols×$rows $modeTag';
  }
}
