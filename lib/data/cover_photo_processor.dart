import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;

/// Decodes user-selected desktop image bytes, applies EXIF orientation, center-crops
/// to 16:9, scales to at most 1280x720, and re-encodes as a clean JPEG with all
/// EXIF/GPS/XMP metadata stripped (`R35-06`, `S-05`, `ADR-0014`).
class CoverPhotoProcessor {
  CoverPhotoProcessor._();

  static const int maxWidth = 1280;
  static const int maxHeight = 720;
  static const double targetAspect = 16.0 / 9.0;
  static const int jpegQuality = 85;

  /// Processes [rawBytes] into an EXIF-stripped 16:9 JPEG (`<= 1280x720`).
  ///
  /// Throws [FormatException] if [rawBytes] cannot be decoded as a supported image.
  static Uint8List processToExifStripped16x9Jpeg(Uint8List rawBytes) {
    final img.Image? decoded = img.decodeImage(rawBytes);
    if (decoded == null || decoded.width <= 0 || decoded.height <= 0) {
      throw const FormatException('Unsupported or corrupted image.');
    }

    final img.Image oriented = img.bakeOrientation(decoded);
    final img.Image cropped = _centerCrop16x9(oriented);
    final img.Image scaled = _scaleDownIfNeeded(cropped);

    // Strip any parsed EXIF container before JPEG encoding so zero GPS/camera
    // metadata can survive (`S-05`).
    scaled.exif.clear();
    return Uint8List.fromList(img.encodeJpg(scaled, quality: jpegQuality));
  }

  static img.Image _centerCrop16x9(img.Image source) {
    final int w = source.width;
    final int h = source.height;
    final double currentAspect = w / h;
    if ((currentAspect - targetAspect).abs() < 0.01) {
      return source;
    }

    final int cropW;
    final int cropH;
    if (currentAspect > targetAspect) {
      cropH = h;
      cropW = math.min(w, math.max(1, (h * targetAspect).round()));
    } else {
      cropW = w;
      cropH = math.min(h, math.max(1, (w / targetAspect).round()));
    }
    final int x = math.max(0, (w - cropW) ~/ 2);
    final int y = math.max(0, (h - cropH) ~/ 2);
    return img.copyCrop(source, x: x, y: y, width: cropW, height: cropH);
  }

  static img.Image _scaleDownIfNeeded(img.Image source) {
    if (source.width <= maxWidth && source.height <= maxHeight) {
      return source;
    }
    final double ratio = math.min(
      maxWidth / source.width,
      maxHeight / source.height,
    );
    final int targetW = math.max(1, (source.width * ratio).round());
    final int targetH = math.max(1, (source.height * ratio).round());
    return img.copyResize(
      source,
      width: targetW,
      height: targetH,
      interpolation: img.Interpolation.linear,
    );
  }
}
