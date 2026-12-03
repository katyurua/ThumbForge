# ThumbForge

基于 Dart / Flutter 的 Windows 绿色便携版视频缩略图（Contact Sheet）生成工具。

## 核心特性

- **100% 绿色便携**：所有配置 (`config.json`) 与默认输出 (`output/`) 均保存在程序所在目录，不写入系统注册表或 AppData。
- **FFmpeg 自动检测**：
  1. 优先检测系统环境变量 `PATH` 中的 `ffmpeg` / `ffprobe`。
  2. 若未检测到，自动查找程序所在目录下的 `ffmpeg/`（或 `ffmpeg/bin/`）文件夹。
- **极致性能**：
  - 使用 `ffprobe` 快速读取元数据。
  - 按总时长均分 `N = 列 × 行` 份，通过多线程并发进程 + `-noaccurate_seek` + `-ss` 前置定位直出关键帧，并使用 `BMP` 无压缩内存管道 (`image2pipe`) 传输，零磁盘临时文件 I/O。
  - 实时调整外观（间距、圆角、背景色、时间戳、顶部信息）直接复用内存帧缓存，毫秒级重绘。
- **实时预览与多视频循环切换**：
  - 支持拖入单个/多个视频或文件夹，以及点击选择文件。
  - 多视频时默认预览首个视频，可通过界面按钮或键盘 `←` / `→` 首尾循环切换。
- **多格式原生编码**：
  - 默认 `PNG`，同时支持 `JPG`、`WebP`（纯 Dart `image` 库内置 LibWebP 无损/有损编码）、`BMP`、`TIFF`，在后台 `Isolate` 中异步编码输出。

## GitHub Actions 自动编译与发布

- **自动 Alpha 版**：每次推送至 `main` 或 `master` 分支自动触发 Windows 编译，生成附带时间戳的便携压缩包（`ThumbForge-windows-x64-alpha-YYYYMMDD-HHmmss.zip`）并发布为 GitHub Pre-release。
- **手动正式版**：在 GitHub Actions 页面手动运行 `Build & Release Windows Portable`，输入版本号（如 `1.0.0`），自动编译并发布正式 Release（`ThumbForge-windows-x64-v1.0.0.zip`）。
