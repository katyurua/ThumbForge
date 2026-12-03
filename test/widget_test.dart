import 'package:flutter_test/flutter_test.dart';
import 'package:thumb_forge/models/thumbnail_config.dart';
import 'package:thumb_forge/models/video_item.dart';

void main() {
  test('ThumbnailConfig defaults to 3x4 PNG', () {
    const config = ThumbnailConfig();
    expect(config.columns, 3);
    expect(config.rows, 4);
    expect(config.totalFrames, 12);
    expect(config.outputFormat, OutputFormat.png);

    final roundTrip = ThumbnailConfig.fromJson(config.toJson());
    expect(roundTrip.columns, 3);
    expect(roundTrip.rows, 4);
    expect(roundTrip.outputFormat, OutputFormat.png);
  });

  test('formatTimestamp formats mm:ss and hh:mm:ss', () {
    expect(formatTimestamp(65), '01:05');
    expect(formatTimestamp(3661), '01:01:01');
  });
}
