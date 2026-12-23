import 'dart:math' as math;
import 'dart:typed_data';

import 'package:deep_sky/data/encrypted_blob_service.dart';
import 'package:deep_sky/domain/crypto/e2ee_models.dart';
import 'package:deep_sky/domain/drawing/drawing_models.dart';
import 'package:image/image.dart' as img;

/// Pure-Dart compositor and EXIF-stripping sticker processor for turn-based
/// drawings (`S6-APP-01`, `S-05`, `ADR-0007`, `ADR-0014`, `ADR-0016`).
///
/// Works identically on foreground Flutter UI, desktop Windows, and headless
/// `BackgroundWidgetSyncWorker` isolates without requiring GPU textures.
class DrawingLayerCompositor {
  DrawingLayerCompositor._();

  static const int maxWidgetPreviewSize = 640;
  static const int maxStickerDimension = 512;

  /// Composites ordered transparent PNG layer bytes (`0..k`) into a single
  /// transparent RGBA PNG scaled to at most [maxSize]×[maxSize].
  static Uint8List? compositePngLayers(
    List<Uint8List> layerPngs, {
    int maxSize = maxWidgetPreviewSize,
  }) {
    if (layerPngs.isEmpty) {
      return null;
    }
    final int targetSize = maxSize.clamp(64, SharedDrawing.canvasPixelSize);
    img.Image? canvas;

    for (final Uint8List raw in layerPngs) {
      if (raw.isEmpty) {
        continue;
      }
      final img.Image? decoded = img.decodePng(raw) ?? img.decodeImage(raw);
      if (decoded == null || decoded.width <= 0 || decoded.height <= 0) {
        continue;
      }
      final img.Image layer =
          (decoded.width == targetSize && decoded.height == targetSize)
          ? decoded
          : img.copyResize(
              decoded,
              width: targetSize,
              height: targetSize,
              interpolation: img.Interpolation.linear,
            );
      canvas ??= img.Image(
        width: targetSize,
        height: targetSize,
        numChannels: 4,
      );
      img.compositeImage(canvas, layer, blend: img.BlendMode.alpha);
    }

    if (canvas == null) {
      return null;
    }
    canvas.exif.clear();
    return Uint8List.fromList(img.encodePng(canvas));
  }

  /// Decrypts and composites all turn layers of [drawing] for Android widgets
  /// and `FLAG_LOCK` wallpaper rendering (`<= 640×640` transparent PNG).
  static Future<Uint8List?> buildWidgetPreviewPng({
    required EncryptedBlobService blobService,
    required LocalDeviceIdentity identity,
    required SharedDrawing drawing,
    int maxSize = maxWidgetPreviewSize,
  }) async {
    if (drawing.turns.isEmpty) {
      return null;
    }
    final List<Uint8List> layers = <Uint8List>[];
    for (final DrawingTurn turn in drawing.turns) {
      try {
        final Uint8List bytes = await blobService.loadDecryptedBlob(
          identity: identity,
          ref: turn.layerBlob,
        );
        if (bytes.isNotEmpty) {
          layers.add(bytes);
        }
      } catch (_) {
        // Skip unreadable turn layers gracefully so widget updates still proceed.
      }
    }
    return compositePngLayers(layers, maxSize: maxSize);
  }

  /// Decodes user-selected photo bytes, applies EXIF orientation, scales to
  /// at most `512×512`, strips all EXIF/GPS/XMP metadata (`S-05`), and encodes
  /// clean PNG bytes for embedding into a drawing turn layer.
  static Uint8List processPhotoStickerToExifStrippedPng(
    Uint8List rawBytes, {
    int maxDimension = maxStickerDimension,
  }) {
    final img.Image? decoded = img.decodeImage(rawBytes);
    if (decoded == null || decoded.width <= 0 || decoded.height <= 0) {
      throw const FormatException('Unsupported or corrupted image.');
    }
    final img.Image oriented = img.bakeOrientation(decoded);
    final img.Image scaled;
    if (oriented.width <= maxDimension && oriented.height <= maxDimension) {
      scaled = oriented;
    } else {
      final double ratio = math.min(
        maxDimension / oriented.width,
        maxDimension / oriented.height,
      );
      scaled = img.copyResize(
        oriented,
        width: math.max(1, (oriented.width * ratio).round()),
        height: math.max(1, (oriented.height * ratio).round()),
        interpolation: img.Interpolation.linear,
      );
    }
    scaled.exif.clear();
    return Uint8List.fromList(img.encodePng(scaled));
  }
}
