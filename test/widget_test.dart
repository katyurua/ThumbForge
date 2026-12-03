import 'package:flutter_test/flutter_test.dart';
import 'package:thumb_forge/models/thumbnail_config.dart';
import 'package:thumb_forge/models/video_item.dart';
import 'package:thumb_forge/services/gpu_detector.dart';
import 'package:thumb_forge/services/thumbnail_extractor.dart';

void main() {
  test('ThumbnailConfig defaults and roundtrip serialization', () {
    const config = ThumbnailConfig();
    expect(config.columns, 3);
    expect(config.rows, 4);
    expect(config.totalFrames, 12);
    expect(config.outputFormat, OutputFormat.png);
    expect(config.autoGenerateAllPreviews, isFalse);
    expect(config.accurateMode, isFalse);
    expect(config.enableRoundedCorners, isTrue);
    expect(kBackgroundColorPresets.toSet().length, kBackgroundColorPresets.length);

    final roundTrip = ThumbnailConfig.fromJson(config.toJson());
    expect(roundTrip.columns, 3);
    expect(roundTrip.rows, 4);
    expect(roundTrip.outputFormat, OutputFormat.png);
    expect(roundTrip.useOutputWidth, isFalse);
  });

  test('Output width remainder distributes evenly to left/right borders', () {
    // outputWidth = 1000, cols = 3, padding = 16, spacing = 8
    // available = 1000 - 32 - 16 = 952 -> 952 / 3 = 317 rem 1
    // left = 16 + 0 = 16, right = 16 + 1 = 17
    const config = ThumbnailConfig(
      columns: 3,
      useOutputWidth: true,
      outputWidth: 1000,
      padding: 16,
      spacing: 8,
    );
    final m = config.computeLayoutMetrics();
    expect(m.tileWidth, 317);
    expect(m.leftPadding, 16);
    expect(m.rightPadding, 17);
    expect(
      m.leftPadding + m.rightPadding + 3 * m.tileWidth + 2 * m.spacing,
      1000,
    );
  });

  test('Accurate mode timestamps cap at maxGridSlots', () {
    final ts = ThumbnailExtractor.computeTimestamps(
      durationSec: 200,
      maxGridSlots: 12,
      accurateMode: true,
      intervalSeconds: 10,
    );
    expect(ts.length, 12);
    expect(ts.first, 0.0);
    expect(ts.last, 110.0);
  });

  test('GpuDetector identifies Intel Arc B580 despite Intel Corporation', () {
    expect(
      GpuDetector.detectVendor('Intel(R) Arc(TM) B580 Graphics', 'Intel Corporation'),
      GpuVendor.intel,
    );
  });

  test('formatTimestamp formats mm:ss and hh:mm:ss', () {
    expect(formatTimestamp(65), '01:05');
    expect(formatTimestamp(3661), '01:01:01');
  });
}
