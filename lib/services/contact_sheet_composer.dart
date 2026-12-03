import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import '../models/thumbnail_config.dart';
import '../models/video_item.dart';

class ContactSheetComposer {
  ContactSheetComposer._();

  /// Renders the full contact sheet using Skia/DirectWrite hardware-accelerated
  /// Canvas so both preview and export share identical crisp CJK/Unicode layout.
  static Future<ui.Image> composeToUiImage({
    required VideoItem item,
    required ThumbnailConfig config,
  }) async {
    final frames = item.frames;
    final meta = item.metadata;
    final cols = config.columns;
    final rows = config.rows;
    final tileW = config.tileWidth.toDouble();

    // Determine tile height from first frame aspect ratio (fallback 16:9)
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

    final pad = config.padding.toDouble();
    final gap = config.spacing.toDouble();
    final headerHeight = config.showHeader ? _computeHeaderHeight(tileW) : 0.0;

    final totalW = (pad * 2 + cols * tileW + (cols - 1) * gap).ceil();
    final totalH =
        (pad * 2 + headerHeight + rows * tileH + (rows - 1) * gap).ceil();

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
    canvas.drawRect(
      Rect.fromLTWH(0, 0, totalW.toDouble(), totalH.toDouble()),
      Paint()..color = bgColor,
    );

    // 2. Optional Header
    if (config.showHeader) {
      _drawHeader(
        canvas: canvas,
        item: item,
        config: config,
        pad: pad,
        contentWidth: totalW - pad * 2,
        headerHeight: headerHeight,
        primaryText: primaryText,
        secondaryText: secondaryText,
      );
    }

    // 3. Tiles
    final gridTop = pad + headerHeight;
    final radius = config.cornerRadius.toDouble();
    final imagePaint = Paint()..filterQuality = FilterQuality.medium;

    for (int r = 0; r < rows; r++) {
      for (int c = 0; c < cols; c++) {
        final idx = r * cols + c;
        final x = pad + c * (tileW + gap);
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

    final picture = recorder.endRecording();
    final rendered = await picture.toImage(totalW, totalH);
    picture.dispose();
    return rendered;
  }

  static double _computeHeaderHeight(double tileWidth) {
    final scale = (tileWidth / 480).clamp(0.75, 1.8);
    return 72.0 * scale;
  }

  static void _drawHeader({
    required Canvas canvas,
    required VideoItem item,
    required ThumbnailConfig config,
    required double pad,
    required double contentWidth,
    required double headerHeight,
    required Color primaryText,
    required Color secondaryText,
  }) {
    final scale = (config.tileWidth / 480).clamp(0.75, 1.8);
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
    canvas.drawParagraph(titlePara, Offset(pad, pad));
    titlePara.dispose();

    final meta = item.metadata;
    final infoLine = meta != null
        ? '时长 ${meta.formattedDuration}   •   分辨率 ${meta.resolutionText}   •   编码 ${meta.codec}   •   大小 ${meta.formattedFileSize}   •   网格 ${config.columns}×${config.rows}'
        : '网格 ${config.columns}×${config.rows}';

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
      Offset(pad, pad + titleSize * 1.45),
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

  /// Encodes [image] in a background Isolate using `package:image`
  /// (PNG / JPG / WebP via pure-Dart LibWebP encoder / BMP / TIFF) and saves to [outputPath].
  static Future<void> encodeAndSave({
    required ui.Image image,
    required ThumbnailConfig config,
    required String outputPath,
  }) async {
    final byteData =
        await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (byteData == null) {
      throw Exception('无法读取图像像素数据');
    }

    final width = image.width;
    final height = image.height;
    final rawBytes = byteData.buffer.asUint8List();
    final format = config.outputFormat;
    final quality = config.quality;
    final webpLossless = config.webpLossless;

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

    await File(outputPath).writeAsBytes(encoded, flush: true);
  }
}
