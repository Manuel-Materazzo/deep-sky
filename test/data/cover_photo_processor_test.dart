import 'dart:typed_data';

import 'package:deep_sky/data/cover_photo_processor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  test('CoverPhotoProcessor strips EXIF/GPS, bakes orientation, crops 16:9, and scales <= 1280x720 (R35-06)', () {
    // Create a tall 2000x3000 image with EXIF GPS and orientation=6 (90° CW -> 3000x2000).
    final img.Image raw = img.Image(width: 2000, height: 3000);
    img.fill(raw, color: img.ColorRgb8(40, 80, 140));
    raw.exif.imageIfd['Orientation'] = 6;
    raw.exif.gpsIfd['GPSLatitudeRef'] = 'N';
    raw.exif.gpsIfd['GPSLatitude'] = <List<int>>[
      <int>[45, 1],
      <int>[27, 1],
      <int>[51, 1],
    ];
    final Uint8List rawJpeg = Uint8List.fromList(
      img.encodeJpg(raw, quality: 90),
    );
    // Verify the input actually contains an APP1 EXIF marker (0xFF 0xE1).
    expect(_containsJpegMarker(rawJpeg, 0xE1), isTrue);

    final Uint8List processed =
        CoverPhotoProcessor.processToExifStripped16x9Jpeg(rawJpeg);

    // Output must be a clean JPEG with NO APP1 EXIF/GPS marker.
    expect(processed.length, greaterThan(100));
    expect(processed[0], 0xFF);
    expect(processed[1], 0xD8);
    expect(_containsJpegMarker(processed, 0xE1), isFalse);

    final img.Image? decoded = img.decodeJpg(processed);
    expect(decoded, isNotNull);
    expect(decoded!.width, lessThanOrEqualTo(CoverPhotoProcessor.maxWidth));
    expect(decoded.height, lessThanOrEqualTo(CoverPhotoProcessor.maxHeight));
    expect(decoded.width / decoded.height, closeTo(16.0 / 9.0, 0.02));
    expect(decoded.exif.isEmpty, isTrue);
  });

  test('CoverPhotoProcessor throws FormatException on invalid image bytes', () {
    expect(
      () => CoverPhotoProcessor.processToExifStripped16x9Jpeg(
        Uint8List.fromList(<int>[1, 2, 3, 4, 5]),
      ),
      throwsFormatException,
    );
  });
}

bool _containsJpegMarker(Uint8List bytes, int markerByte) {
  for (int i = 0; i < bytes.length - 1; i++) {
    if (bytes[i] == 0xFF && bytes[i + 1] == markerByte) {
      return true;
    }
  }
  return false;
}
