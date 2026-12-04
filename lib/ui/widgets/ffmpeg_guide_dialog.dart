import 'dart:io';
import 'package:flutter/material.dart';
import '../../l10n/app_localizations.dart';
import '../../services/app_logger.dart';
import '../../services/portable_storage.dart';

class FfmpegGuideDialog extends StatelessWidget {
  const FfmpegGuideDialog({
    super.key,
    required this.strings,
    required this.onRefresh,
  });

  final AppStrings strings;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(strings.guideTitle),
      content: SelectableText(
        strings.guideBody(
          PortableStorage.localFfmpegDir,
          Platform.pathSeparator,
          PortableStorage.configFilePath,
          AppLogger.currentLogPath ?? PortableStorage.logsDir,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(strings.close),
        ),
        FilledButton(
          onPressed: () {
            Navigator.pop(context);
            onRefresh();
          },
          child: Text(strings.rescan),
        ),
      ],
    );
  }
}
