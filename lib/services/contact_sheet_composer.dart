import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import '../l10n/app_localizations.dart';
import '../models/thumbnail_config.dart';
import '../models/video_item.dart';
import 'app_logger.dart';

class ContactSheetComposer {
  ContactSheetComposer._();

  /// Renders the full contact sheet using Skia/DirectWrite Canvas.
  /// Honors [GridLayoutMetrics] so custom output width & remainder border
  /// balancing are exact to the pixel.
  static Future<ui.Image> composeToUiImage({
    required VideoItem item,
    required ThumbnailConfig config,
  }) async {
    final sw = Stopwatch()..start();
    final frames = item.frames;
    final meta = item.metadata;
    final cols = config.columns;
    final rows = config.rows;
    final metrics = config.computeLayoutMetrics();

    final tileW = metrics.tileWidth.toDouble();
    double aspect = 16 / 9;
    if (frames.isNotEmpty) {
      final first = frames.first.image;
      if (first.height > 0) {
        aspect = first.width / first.height;
      }
    } else if (meta != null && meta.height > 0) {
      aspect = meta.width / meta.height;
    }
    final tileH = (tileW / aspect).roundToDouble();

    final leftPad = metrics.leftPadding.toDouble();
    final rightPad = metrics.rightPadding.toDouble();
    final tbPad = metrics.topBottomPadding.toDouble();
    final gap = metrics.spacing.toDouble();
    final headerHeight = config.showHeader ? _computeHeaderHeight(tileW) : 0.0;

    final totalW = metrics.totalWidth;
    final totalH =
        (tbPad * 2 + headerHeight + rows * tileH + (rows - 1) * gap).ceil();
    final estRgbaMb = (totalW * totalH * 4 / (1024 * 1024)).toStringAsFixed(2);

    AppLogger.info(
      'composeToUiImage() START video="${item.name}" frames=${frames.length} grid=${cols}x$rows tile=${tileW.toInt()}x${tileH.toInt()} aspect=${aspect.toStringAsFixed(3)} canvas=${totalW}x$totalH estRgba=${estRgbaMb}MB pad=(L:$leftPad,R:$rightPad,TB:$tbPad) gap=$gap headerH=${headerHeight.toStringAsFixed(1)} radius=${config.effectiveCornerRadius}',
      tag: 'COMPOSE',
    );

    if (totalW <= 0 || totalH <= 0) {
      AppLogger.error(
        'composeToUiImage() invalid canvas dimensions ${totalW}x$totalH',
        null,
        null,
        'COMPOSE',
      );
      throw StateError('Invalid contact sheet dimensions: ${totalW}x$totalH');
    }

    try {
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(
        recorder,
        Rect.fromLTWH(0, 0, totalW.toDouble(), totalH.toDouble()),
      );

      final bgColor = Color(config.backgroundColorValue);
      final isLightBg = bgColor.computeLuminance() > 0.45;
      final primaryText = isLightBg ? const Color(0xFF14161A) : Colors.white;
      final secondaryText =
          isLightBg ? const Color(0xFF4B5563) : const Color(0xFF9CA3AF);

      // 1. Background
      AppLogger.debug('composeToUiImage() drawing background color=0x${config.backgroundColorValue.toRadixString(16)}', tag: 'COMPOSE');
      canvas.drawRect(
        Rect.fromLTWH(0, 0, totalW.toDouble(), totalH.toDouble()),
        Paint()..color = bgColor,
      );

      // 2. Optional Header
      if (config.showHeader) {
        AppLogger.debug('composeToUiImage() drawing header', tag: 'COMPOSE');
        _drawHeader(
          canvas: canvas,
          item: item,
          config: config,
          leftPad: leftPad,
          topPad: tbPad,
          contentWidth: totalW - leftPad - rightPad,
          primaryText: primaryText,
          secondaryText: secondaryText,
        );
      }

      // 3. Tiles
      final gridTop = tbPad + headerHeight;
      final radius = config.effectiveCornerRadius.toDouble();
      final imagePaint = Paint()..filterQuality = FilterQuality.medium;

      for (int r = 0; r < rows; r++) {
        for (int c = 0; c < cols; c++) {
          final idx = r * cols + c;
          final x = leftPad + c * (tileW + gap);
          final y = gridTop + r * (tileH + gap);
          final rect = Rect.fromLTWH(x, y, tileW, tileH);

          if (idx < frames.length) {
            final frame = frames[idx];
            final src = Rect.fromLTWH(
              0,
              0,
              frame.image.width.toDouble(),
              frame.image.height.toDouble(),
            );

            canvas.save();
            if (radius > 0) {
              canvas.clipRRect(
                RRect.fromRectAndRadius(rect, Radius.circular(radius)),
              );
            }
            canvas.drawImageRect(frame.image, src, rect, imagePaint);
            canvas.restore();

            if (config.showTimestamps) {
              _drawTimestampBadge(
                canvas: canvas,
                rect: rect,
                label: formatTimestamp(frame.timestampSec),
                tileWidth: tileW,
              );
            }
          } else {
            final placeholderPaint = Paint()
              ..color = isLightBg
                  ? Colors.black.withValues(alpha: 0.06)
                  : Colors.white.withValues(alpha: 0.05);
            if (radius > 0) {
              canvas.drawRRect(
                RRect.fromRectAndRadius(rect, Radius.circular(radius)),
                placeholderPaint,
              );
            } else {
              canvas.drawRect(rect, placeholderPaint);
            }
          }
        }
      }

      AppLogger.debug('composeToUiImage() calling recorder.endRecording()', tag: 'COMPOSE');
      final picture = recorder.endRecording();
      AppLogger.debug('composeToUiImage() calling picture.toImage($totalW, $totalH)', tag: 'COMPOSE');
      final rendered = await picture.toImage(totalW, totalH);
      AppLogger.debug('composeToUiImage() calling picture.dispose()', tag: 'COMPOSE');
      picture.dispose();
      AppLogger.info(
        'composeToUiImage() DONE video="${item.name}" out=${rendered.width}x${rendered.height} in ${sw.elapsedMilliseconds}ms',
        tag: 'COMPOSE',
      );
      return rendered;
    } catch (e, st) {
      AppLogger.error(
        'composeToUiImage() FAILED video="${item.name}" canvas=${totalW}x$totalH',
        e,
        st,
        'COMPOSE',
      );
      rethrow;
    }
  }

  static double _computeHeaderHeight(double tileWidth) {
    final scale = (tileWidth / 480).clamp(0.7, 1.8);
    return 72.0 * scale;
  }

  static void _drawHeader({
    required Canvas canvas,
    required VideoItem item,
    required ThumbnailConfig config,
    required double leftPad,
    required double topPad,
    required double contentWidth,
    required Color primaryText,
    required Color secondaryText,
  }) {
    final tileW = config.effectiveTileWidth.toDouble();
    final scale = (tileW / 480).clamp(0.7, 1.8);
    final titleSize = 20.0 * scale;
    final metaSize = 13.0 * scale;

    final titleBuilder = ui.ParagraphBuilder(
      ui.ParagraphStyle(
        fontSize: titleSize,
        fontWeight: FontWeight.w600,
        maxLines: 1,
        ellipsis: '...',
      ),
    )
      ..pushStyle(ui.TextStyle(color: primaryText))
      ..addText(item.name);

    final titlePara = titleBuilder.build()
      ..layout(ui.ParagraphConstraints(width: contentWidth));
    canvas.drawParagraph(titlePara, Offset(leftPad, topPad));
    titlePara.dispose();

    final meta = item.metadata;
    final s = AppStrings.resolve(config.language);
    final intervalStr = config.intervalSeconds
        .toStringAsFixed(config.intervalSeconds % 1 == 0 ? 0 : 1);
    final infoLine = meta != null
        ? s.headerInfo(
            duration: meta.formattedDuration,
            resolution: meta.resolutionText,
            codec: meta.codec,
            size: meta.formattedFileSize,
            cols: config.columns,
            rows: config.rows,
            accurateMode: config.accurateMode,
            intervalStr: intervalStr,
          )
        : '${config.columns}×${config.rows}';

    final metaBuilder = ui.ParagraphBuilder(
      ui.ParagraphStyle(
        fontSize: metaSize,
        maxLines: 1,
        ellipsis: '...',
      ),
    )
      ..pushStyle(ui.TextStyle(color: secondaryText))
      ..addText(infoLine);

    final metaPara = metaBuilder.build()
      ..layout(ui.ParagraphConstraints(width: contentWidth));
    canvas.drawParagraph(
      metaPara,
      Offset(leftPad, topPad + titleSize * 1.45),
    );
    metaPara.dispose();
  }

  static void _drawTimestampBadge({
    required Canvas canvas,
    required Rect rect,
    required String label,
    required double tileWidth,
  }) {
    final scale = (tileWidth / 480).clamp(0.65, 1.8);
    final fontSize = math.max(11.0, 14.0 * scale);
    final hPad = 7.0 * scale;
    final vPad = 3.0 * scale;
    final margin = 8.0 * scale;

    final builder = ui.ParagraphBuilder(
      ui.ParagraphStyle(fontSize: fontSize, fontWeight: FontWeight.w600),
    )
      ..pushStyle(
        ui.TextStyle(
          color: Colors.white,
          fontFeatures: const [ui.FontFeature.tabularFigures()],
        ),
      )
      ..addText(label);

    final para = builder.build()
      ..layout(ui.ParagraphConstraints(width: rect.width));

    final badgeW = para.maxIntrinsicWidth + hPad * 2;
    final badgeH = para.height + vPad * 2;
    final badgeRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(
        rect.right - badgeW - margin,
        rect.bottom - badgeH - margin,
        badgeW,
        badgeH,
      ),
      Radius.circular(4.0 * scale),
    );

    canvas.drawRRect(
      badgeRect,
      Paint()..color = const Color(0xB8000000),
    );
    canvas.drawParagraph(
      para,
      Offset(badgeRect.left + hPad, badgeRect.top + vPad),
    );
    para.dispose();
  }

  static Future<void> encodeAndSave({
    required ui.Image image,
    required ThumbnailConfig config,
    required String outputPath,
  }) async {
    final sw = Stopwatch()..start();
    final width = image.width;
    final height = image.height;
    final format = config.outputFormat;
    final quality = config.quality;
    final webpLossless = config.webpLossless;

    AppLogger.info(
      'encodeAndSave() START out="$outputPath" size=${width}x$height format=${format.name} quality=$quality webpLossless=$webpLossless',
      tag: 'ENCODE',
    );

    try {
      AppLogger.debug('encodeAndSave() calling image.toByteData(rawRgba)', tag: 'ENCODE');
      final byteData =
          await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (byteData == null) {
        AppLogger.error('encodeAndSave() image.toByteData returned null', null, null, 'ENCODE');
        throw Exception('Failed to read image RGBA bytes');
      }

      final rawBytes = byteData.buffer.asUint8List();
      AppLogger.debug(
        'encodeAndSave() rawRgba bytes=${rawBytes.length} (${(rawBytes.length / (1024 * 1024)).toStringAsFixed(2)}MB) in ${sw.elapsedMilliseconds}ms; spawning Isolate.run',
        tag: 'ENCODE',
      );

      final encoded = await Isolate.run<Uint8List>(() {
        final im = img.Image.fromBytes(
          width: width,
          height: height,
          bytes: rawBytes.buffer,
          numChannels: 4,
          order: img.ChannelOrder.rgba,
        );

        return switch (format) {
          OutputFormat.png => Uint8List.fromList(img.encodePng(im, level: 4)),
          OutputFormat.jpg =>
            Uint8List.fromList(img.encodeJpg(im, quality: quality)),
          OutputFormat.webp => Uint8List.fromList(
              img.encodeWebP(
                im,
                lossless: webpLossless,
                quality: quality,
              ),
            ),
          OutputFormat.bmp => Uint8List.fromList(img.encodeBmp(im)),
          OutputFormat.tiff => Uint8List.fromList(img.encodeTiff(im)),
        };
      });

      AppLogger.debug(
        'encodeAndSave() Isolate.run encoded bytes=${encoded.length} (${(encoded.length / 1024).toStringAsFixed(1)}KB) at ${sw.elapsedMilliseconds}ms; writing file',
        tag: 'ENCODE',
      );

      await File(outputPath).writeAsBytes(encoded, flush: true);
      AppLogger.info(
        'encodeAndSave() DONE out="$outputPath" bytes=${encoded.length} totalMs=${sw.elapsedMilliseconds}',
        tag: 'ENCODE',
      );
    } catch (e, st) {
      AppLogger.error(
        'encodeAndSave() FAILED out="$outputPath" size=${width}x$height format=${format.name}',
        e,
        st,
        'ENCODE',
      );
      rethrow;
    }
  }
}
