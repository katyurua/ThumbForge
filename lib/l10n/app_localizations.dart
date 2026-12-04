import 'dart:io';

enum AppLanguage {
  auto('auto', '自动 (跟随系统)'),
  zhCN('zh_CN', '简体中文'),
  zhTW('zh_TW', '繁體中文'),
  en('en', 'English'),
  ja('ja', '日本語');

  const AppLanguage(this.code, this.nativeLabel);
  final String code;
  final String nativeLabel;

  static AppLanguage fromString(String? value) {
    return AppLanguage.values.firstWhere(
      (e) => e.code == value || e.name == value,
      orElse: () => AppLanguage.auto,
    );
  }
}

class AppStrings {
  AppStrings._(this.lang);

  final String lang; // 'zh_CN', 'zh_TW', 'en', 'ja'

  static AppStrings resolve(AppLanguage pref) {
    if (pref != AppLanguage.auto) {
      return AppStrings._(pref.code);
    }
    final sys = Platform.localeName.toLowerCase();
    if (sys.contains('hant') || sys.contains('tw') || sys.contains('hk') || sys.contains('mo')) {
      return AppStrings._('zh_TW');
    }
    if (sys.startsWith('zh')) {
      return AppStrings._('zh_CN');
    }
    if (sys.startsWith('ja')) {
      return AppStrings._('ja');
    }
    return AppStrings._('en');
  }

  String _pick(String zhCN, String zhTW, String en, String ja) {
    return switch (lang) {
      'zh_TW' => zhTW,
      'en' => en,
      'ja' => ja,
      _ => zhCN,
    };
  }

  // Top bar & dialogs
  String get logsFolder => _pick('日志目录', '日誌目錄', 'Logs', 'ログフォルダ');
  String get checkingFfmpeg => _pick('正在检测 FFmpeg...', '正在偵測 FFmpeg...', 'Checking FFmpeg...', 'FFmpeg を確認中...');
  String get ffmpegMissingShort => _pick('未检测到 FFmpeg — 点击查看配置', '未偵測到 FFmpeg — 點擊查看設定', 'FFmpeg not found — Click for setup', 'FFmpeg 未検出 — 設定を確認');
  String ffmpegReady(String sourceLabel) => _pick(
        'FFmpeg 就绪 ($sourceLabel)',
        'FFmpeg 就緒 ($sourceLabel)',
        'FFmpeg Ready ($sourceLabel)',
        'FFmpeg 準備完了 ($sourceLabel)',
      );
  String get rescanFfmpeg => _pick('重新检测 FFmpeg', '重新偵測 FFmpeg', 'Re-scan FFmpeg', 'FFmpeg を再検出');
  String get sourceSystemPath => _pick('系统环境变量 PATH', '系統環境變數 PATH', 'System PATH', 'システム PATH');
  String get sourceLocalFolder => _pick('程序目录 ffmpeg 文件夹', '程式目錄 ffmpeg 資料夾', 'Portable ffmpeg folder', 'アプリ内 ffmpeg フォルダ');
  String get sourceMissing => _pick('未检测到 FFmpeg', '未偵測到 FFmpeg', 'FFmpeg missing', 'FFmpeg 未検出');

  String get guideTitle => _pick('FFmpeg 与便携目录说明', 'FFmpeg 與可攜目錄說明', 'FFmpeg & Portable Guide', 'FFmpeg とポータブル設定');
  String guideBody(String localFfmpegDir, String sep, String configPath, String logPath) => _pick(
        'ThumbForge 为绿色便携版，不包含 FFmpeg 二进制文件，请自行准备：\n\n'
        '1. 优先检测系统环境变量 PATH 中的 ffmpeg.exe 与 ffprobe.exe。\n'
        '2. 若未配置环境变量，可将 ffmpeg.exe 与 ffprobe.exe 放入程序目录的 ffmpeg 文件夹：\n'
        '   $localFfmpegDir\n'
        '   (或 $localFfmpegDir${sep}bin)\n\n'
        '配置文件：$configPath\n'
        '日志文件：$logPath',
        'ThumbForge 為綠色可攜版，不包含 FFmpeg 執行檔，請自行準備：\n\n'
        '1. 優先偵測系統環境變數 PATH 中的 ffmpeg.exe 與 ffprobe.exe。\n'
        '2. 若未設定環境變數，可將 ffmpeg.exe 與 ffprobe.exe 放入程式目錄的 ffmpeg 資料夾：\n'
        '   $localFfmpegDir\n'
        '   (或 $localFfmpegDir${sep}bin)\n\n'
        '設定檔：$configPath\n'
        '日誌檔：$logPath',
        'ThumbForge is portable and does not bundle FFmpeg binaries:\n\n'
        '1. First checks ffmpeg.exe & ffprobe.exe in system PATH.\n'
        '2. Otherwise, place ffmpeg.exe & ffprobe.exe in:\n'
        '   $localFfmpegDir\n'
        '   (or $localFfmpegDir${sep}bin)\n\n'
        'Config: $configPath\n'
        'Log: $logPath',
        'ThumbForge はポータブル版であり、FFmpeg バイナリは同梱されていません：\n\n'
        '1. まずシステム PATH 内の ffmpeg.exe と ffprobe.exe を検出します。\n'
        '2. 見つからない場合は、以下に配置してください：\n'
        '   $localFfmpegDir\n'
        '   (または $localFfmpegDir${sep}bin)\n\n'
        '設定ファイル：$configPath\n'
        'ログファイル：$logPath',
      );
  String get close => _pick('关闭', '關閉', 'Close', '閉じる');
  String get rescan => _pick('重新检测', '重新偵測', 'Re-scan', '再検出');

  // Drop & queue
  String get addVideosBtn => _pick('添加视频 (可拖入)', '新增影片 (可拖入)', 'Add Videos (or Drop)', '動画を追加 (ドロップ可)');
  String get clearList => _pick('清空列表', '清空清單', 'Clear List', 'リストをクリア');
  String get dropOverlay => _pick('松开即可添加单个或多个视频', '放開即可新增單個或多個影片', 'Drop to add single or multiple videos', 'ドロップして動画を追加');
  String get dropZoneTitle => _pick('拖入单个或多个视频，或点击此处选择', '拖入單個或多個影片，或點擊此處選擇', 'Drop single or multiple videos, or click here', '動画をドロップ、またはクリックして選択');
  String get dropZoneSubtitle => _pick('默认 3×4 网格 • 关键帧极速直出 • 支持精确解码模式', '預設 3×4 網格 • 關鍵影格極速直出 • 支援精確解碼模式', 'Default 3×4 Grid • Fast Keyframes • Accurate GPU/CPU Decode', 'デフォルト 3×4 • 高速キーフレーム • 高精度デコード対応');
  String get ffmpegMissingTitle => _pick('未检测到 FFmpeg / FFprobe', '未偵測到 FFmpeg / FFprobe', 'FFmpeg / FFprobe Not Found', 'FFmpeg / FFprobe が見つかりません');
  String ffmpegMissingDesc(String dir) => _pick(
        '请将 FFmpeg 添加到系统 PATH，或放入 $dir',
        '請將 FFmpeg 加入系統 PATH，或放入 $dir',
        'Add FFmpeg to system PATH or place it in $dir',
        'FFmpeg をシステム PATH に追加するか、$dir に配置してください',
      );

  // Sidebar sections
  String get secGridSize => _pick('网格与尺寸 (默认 3×4)', '網格與尺寸 (預設 3×4)', 'Grid & Dimensions (Default 3×4)', 'グリッドとサイズ (既定 3×4)');
  String get columns => _pick('列数 (Columns)', '欄數 (Columns)', 'Columns', '列数');
  String get rows => _pick('行数 (Rows)', '列數 (Rows)', 'Rows', '行数');
  String get useOutputWidth => _pick('指定输出图片总宽度', '指定輸出圖片總寬度', 'Custom Output Width', '出力画像の総幅を指定');
  String useOutputWidthOnSub(int tileW, int leftPad, int rightPad) => _pick(
        '已忽略单格宽度 • 单格 ${tileW}px • 两侧黑边 $leftPad/${rightPad}px',
        '已忽略單格寬度 • 單格 ${tileW}px • 兩側黑邊 $leftPad/${rightPad}px',
        'Tile width ignored • Tile ${tileW}px • Borders $leftPad/${rightPad}px',
        'タイル幅を無視 • タイル ${tileW}px • 余白 $leftPad/${rightPad}px',
      );
  String useOutputWidthOffSub(int totalW) => _pick(
        '关闭时由单格宽度决定总宽度 (${totalW}px)',
        '關閉時由單格寬度決定總寬度 (${totalW}px)',
        'Off: Total width derived from tile width (${totalW}px)',
        'オフ：タイル幅から総幅を自動計算 (${totalW}px)',
      );
  String outputWidthLabel(int w) => _pick('输出总宽度: $w px', '輸出總寬度: $w px', 'Output Width: $w px', '出力総幅: $w px');
  String tileWidthLabel(int w) => _pick('单格宽度: $w px', '單格寬度: $w px', 'Tile Width: $w px', 'タイル幅: $w px');
  String spacingLabel(int v) => _pick('网格间距: $v px', '網格間距: $v px', 'Grid Spacing: $v px', '間隔: $v px');
  String get enableRoundedCorners => _pick('启用图片圆角', '啟用圖片圓角', 'Rounded Corners', '角丸を有効化');
  String cornerRadiusLabel(int r) => _pick('圆角半径: $r px', '圓角半徑: $r px', 'Corner Radius: $r px', '角丸の半径: $r px');

  String get secModeAppearance => _pick('模式与外观', '模式與外觀', 'Mode & Appearance', 'モードと外観');
  String get accurateMode => _pick('精确模式 (按间隔秒数精确解码)', '精確模式 (依間隔秒數精確解碼)', 'Accurate Mode (Interval Seek)', '高精度モード (指定秒数間隔)');
  String get accurateModeOnSub => _pick('优先显卡硬解 (NV / AMD / Intel)，超出格数跳过', '優先顯示卡硬解 (NV / AMD / Intel)，超出格數略過', 'GPU-first accurate decode, skips overflow', 'GPU優先デコード、グリッド超過分はスキップ');
  String get accurateModeOffSub => _pick('关闭时使用极速关键帧直出 (均分总时长)', '關閉時使用極速關鍵影格直出 (均分總時長)', 'Off: Ultra-fast evenly spaced keyframes', 'オフ：等間隔の超高速キーフレーム抽出');
  String get intervalLabel => _pick('截图间隔 (秒)', '截圖間隔 (秒)', 'Interval (seconds)', '間隔 (秒)');
  String get intervalHint => _pick('输入整数秒数，如 10', '輸入整數秒數，如 10', 'Enter integer seconds, e.g. 10', '整数を入力 (例: 10)');
  String get intervalSuffix => _pick('秒 / 帧', '秒 / 影格', 'sec / frame', '秒 / 枚');
  String get gpuSelectLabel => _pick('硬解显卡选择 (检测到多个显卡)', '硬解顯示卡選擇 (偵測到多個顯示卡)', 'GPU Selection (Multiple GPUs)', 'GPU 選択 (複数検出)');
  String get gpuAutoPriority => _pick('自动优先 (独显优先)', '自動優先 (獨顯優先)', 'Auto (Discrete GPU First)', '自動 (dGPU 優先)');
  String get decodeModeLabel => _pick('解码方式 (支持手动指定测试)', '解碼方式 (支援手動指定測試)', 'Decode Backend', 'デコード方式');
  String get scaleModeLabel => _pick('缩放方式 (GPU / CPU 缩放)', '縮放方式 (GPU / CPU 縮放)', 'Scaling Method', 'スケーリング方式');
  String get seekStrategyLabel => _pick('定位策略 (Seek 方式)', '定位策略 (Seek 方式)', 'Seek Strategy', 'シーク方式');
  String get hwDownloadLabel => _pick('GPU 帧回传像素格式 (hwdownload)', 'GPU 影格回傳像素格式 (hwdownload)', 'GPU Download Format', 'GPU 転送形式');
  String get pipeFormatLabel => _pick('内存管道格式 (image2pipe)', '記憶體管道格式 (image2pipe)', 'Pipe Format', 'パイプ形式');

  String get autoGenAll => _pick('多视频时自动生成全部预览', '多影片時自動產生全部預覽', 'Auto-generate all previews', '複数動画時に全プレビュー自動生成');
  String concurrencyAuto(int maxW) => _pick('并发 FFmpeg 进程数: 自动 (上限 $maxW，避开 CPU 0)', '並行 FFmpeg 進程數: 自動 (上限 $maxW，避開 CPU 0)', 'Worker Processes: Auto (max $maxW, avoid CPU 0)', '並列プロセス数: 自動 (最大 $maxW, CPU 0 回避)');
  String concurrencyManual(int val, int maxW) => _pick('并发 FFmpeg 进程数: $val / $maxW (避开 CPU 0)', '並行 FFmpeg 進程數: $val / $maxW (避開 CPU 0)', 'Worker Processes: $val / $maxW (avoid CPU 0)', '並列プロセス数: $val / $maxW (CPU 0 回避)');
  String get showHeader => _pick('显示顶部视频信息', '顯示頂部影片資訊', 'Show Video Info Header', 'ヘッダー情報を表示');
  String get showTimestamps => _pick('显示每格时间戳', '顯示每格時間戳記', 'Show Tile Timestamps', 'タイムスタンプを表示');
  String get backgroundColor => _pick('背景色', '背景色', 'Background', '背景色');

  String get secOutput => _pick('输出格式与路径', '輸出格式與路徑', 'Output Format & Path', '出力形式と保存先');
  String get imageFormat => _pick('图片格式', '圖片格式', 'Image Format', '画像形式');
  String get webpLossless => _pick('WebP 无损模式', 'WebP 無損模式', 'WebP Lossless', 'WebP ロスレス');
  String qualityLabel(int q) => _pick('压缩质量: $q%', '壓縮品質: $q%', 'Quality: $q%', '品質: $q%');
  String get saveLocation => _pick('保存位置', '儲存位置', 'Save Location', '保存先');
  String get notSelected => _pick('未选择目录', '未選擇目錄', 'No folder selected', '未選択');
  String get browse => _pick('浏览', '瀏覽', 'Browse', '参照');
  String get pickOutputDialog => _pick('选择输出文件夹', '選擇輸出資料夾', 'Select Output Folder', '出力フォルダを選択');

  // Preview pane & footer
  String get prevTooltip => _pick('上一个 (←)', '上一個 (←)', 'Previous (←)', '前へ (←)');
  String get nextTooltip => _pick('下一个 (→)', '下一個 (→)', 'Next (→)', '次へ (→)');
  String get waitingVideo => _pick('等待添加视频...', '等待新增影片...', 'Waiting for videos...', '動画の追加を待機中...');
  String preGenerating(int done, int total) => _pick(
        '正在自动预生成全部预览 ($done/$total)',
        '正在自動預先產生全部預覽 ($done/$total)',
        'Auto-generating previews ($done/$total)',
        'プレビューを一括生成中 ($done/$total)',
      );
  String get extractingFrames => _pick('正在提取视频帧...', '正在擷取影片影格...', 'Extracting frames...', 'フレームを抽出中...');
  String parseFailed(String err) => _pick('解析失败: $err', '解析失敗: $err', 'Failed: $err', '解析失敗: $err');
  String defaultFooter(String dir) => _pick('所有配置与日志均保存在程序目录 ($dir)', '所有設定與日誌均儲存在程式目錄 ($dir)', 'Portable config & logs stored in $dir', '設定・ログはすべてアプリフォルダに保存 ($dir)');
  String get exportCurrent => _pick('导出当前', '匯出目前', 'Export Current', '現在の動画を保存');
  String exportAll(int count) => _pick('批量导出全部 ($count)', '批次匯出全部 ($count)', 'Export All ($count)', 'すべて一括保存 ($count)');
  String get exportSingle => _pick('导出缩略图', '匯出縮圖', 'Export Thumbnail', 'サムネイルを保存');

  // Status messages
  String get msgNoSupportedVideos => _pick('未检测到支持的视频文件', '未偵測到支援的影片檔案', 'No supported video files found', '対応する動画ファイルが見つかりません');
  String get msgAlreadyInList => _pick('所选视频已在列表中', '所選影片已在清單中', 'Selected videos are already in the list', '選択した動画はすでにリストにあります');
  String msgAddedVideos(int n) => _pick('已添加 $n 个视频', '已新增 $n 個影片', 'Added $n video(s)', '$n 本の動画を追加しました');
  String get msgCleared => _pick('已清空列表', '已清空清單', 'Cleared list', 'リストをクリアしました');
  String msgExporting(String name) => _pick('正在导出 $name...', '正在匯出 $name...', 'Exporting $name...', '$name を書き出し中...');
  String msgExportSuccess(int ms, String path) => _pick('导出成功 ($ms ms): $path', '匯出成功 ($ms ms): $path', 'Exported ($ms ms): $path', '書き出し完了 ($ms ms): $path');
  String msgExportFailed(String err) => _pick('导出失败: $err', '匯出失敗: $err', 'Export failed: $err', '書き出し失敗: $err');
  String msgBatchExporting(int total) => _pick('正在批量导出 $total 个视频...', '正在批次匯出 $total 個影片...', 'Batch exporting $total videos...', '$total 本の動画を一括書き出し中...');
  String msgBatchProgress(int done, int total, String name) => _pick('正在批量导出 ($done/$total): $name', '正在批次匯出 ($done/$total): $name', 'Batch exporting ($done/$total): $name', '一括書き出し中 ($done/$total): $name');
  String msgBatchDone(int ok, int total, String sec) => _pick('批量导出完成：$ok/$total 个文件，总耗时 ${sec}s', '批次匯出完成：$ok/$total 個檔案，總耗時 ${sec}s', 'Batch export done: $ok/$total in ${sec}s', '一括書き出し完了：$ok/$total 件 (${sec}s)');
  String msgBatchInterrupted(int done, int total, String err) => _pick('批量导出中断 ($done/$total): $err', '批次匯出中斷 ($done/$total): $err', 'Batch export interrupted ($done/$total): $err', '一括書き出し中断 ($done/$total): $err');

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
        ? _pick('精确模式 (${intervalStr}s)', '精確模式 (${intervalStr}s)', 'Accurate (${intervalStr}s)', '高精度 (${intervalStr}s)')
        : _pick('关键帧模式', '關鍵影格模式', 'Keyframe', 'キーフレーム');
    return switch (lang) {
      'en' => 'Duration $duration   •   $resolution   •   $codec   •   $size   •   $cols×$rows $modeTag',
      'ja' => '長さ $duration   •   $resolution   •   $codec   •   $size   •   $cols×$rows $modeTag',
      'zh_TW' => '時長 $duration   •   解析度 $resolution   •   編碼 $codec   •   大小 $size   •   $cols×$rows $modeTag',
      _ => '时长 $duration   •   分辨率 $resolution   •   编码 $codec   •   大小 $size   •   $cols×$rows $modeTag',
    };
  }
}
