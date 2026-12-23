import 'dart:typed_data';

import 'package:deep_sky/data/drawing_layer_compositor.dart';
import 'package:deep_sky/data/encrypted_local_cache.dart';
import 'package:deep_sky/domain/countdown/countdown_models.dart';
import 'package:deep_sky/domain/crypto/e2ee_models.dart';
import 'package:deep_sky/domain/drawing/drawing_models.dart';
import 'package:deep_sky/domain/widget/lock_screen_layout.dart';
import 'package:deep_sky/domain/widget/widget_projection.dart';
import 'package:deep_sky/scene/local_scene_view_state.dart';
import 'package:deep_sky/scene/scene_state_mapper.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

EncryptedBlobRef _fakeBlob(String id) => EncryptedBlobRef(
  blobId: id,
  keyEpoch: 1,
  nonceBase64: 'AAAAAAAAAAAAAAAA',
  sha256Ciphertext: '0' * 64,
  mimeType: 'image/png',
  sizeBytes: 128,
);

CachedEventEntry _event({
  required String id,
  required int seq,
  required String eventType,
  required Map<String, Object?> body,
  required DateTime createdAtUtc,
  String authorDeviceId = 'dev-b',
  String? authorMemberSlot = 'B',
}) => CachedEventEntry(
  envelopeId: id,
  coupleId: 'c1',
  channel: EnvelopeChannel.event,
  keyEpoch: 1,
  seq: seq,
  senderDeviceId: authorDeviceId,
  payload: DecryptedEnvelopePayload(
    schemaVersion: 1,
    eventType: eventType,
    authorDeviceId: authorDeviceId,
    authorMemberSlot: authorMemberSlot,
    createdAtClient: createdAtUtc,
    body: body,
  ),
);

void main() {
  group('SceneStateMapper drawing replay (ADR-0016, PD-19)', () {
    const SceneStateMapper mapper = SceneStateMapper();
    final DateTime t0 = DateTime.utc(2026, 12, 23, 20, 0);

    test('replays multi-turn, soft turns, parallel active drawings, archive, and delete', () {
      final List<CachedEventEntry> events = <CachedEventEntry>[
        _event(
          id: 'e1',
          seq: 1,
          eventType: 'drawing_turn_add',
          createdAtUtc: t0,
          authorDeviceId: 'dev-b-old',
          authorMemberSlot: 'B',
          body: <String, Object?>{
            'drawingId': 'd1',
            'turnId': 't1',
            'turnIndex': 1,
            'title': 'La nostra casetta',
            'note': 'Luce accesa',
            'layerBlob': _fakeBlob('b1').toJson(),
          },
        ),
        _event(
          id: 'e2',
          seq: 2,
          eventType: 'drawing_turn_add',
          createdAtUtc: t0.add(const Duration(minutes: 5)),
          authorDeviceId: 'dev-a',
          authorMemberSlot: 'A',
          body: <String, Object?>{
            'drawingId': 'd1',
            'turnId': 't2',
            'turnIndex': 2,
            'note': 'Aggiunto il tetto',
            'layerBlob': _fakeBlob('b2').toJson(),
          },
        ),
        // Parallel second active drawing started by partner (newer)
        _event(
          id: 'e3',
          seq: 3,
          eventType: 'drawing_turn_add',
          createdAtUtc: t0.add(const Duration(minutes: 10)),
          authorDeviceId: 'dev-b-new',
          authorMemberSlot: 'B',
          body: <String, Object?>{
            'drawingId': 'd2',
            'turnId': 't3',
            'turnIndex': 1,
            'title': 'Caffè',
            'layerBlob': _fakeBlob('b3').toJson(),
          },
        ),
        // Third drawing archived
        _event(
          id: 'e4',
          seq: 4,
          eventType: 'drawing_turn_add',
          createdAtUtc: t0.add(const Duration(minutes: 1)),
          authorDeviceId: 'dev-b',
          authorMemberSlot: 'B',
          body: <String, Object?>{
            'drawingId': 'd3',
            'turnId': 't4',
            'turnIndex': 1,
            'title': 'Stelle',
            'layerBlob': _fakeBlob('b4').toJson(),
          },
        ),
        _event(
          id: 'e5',
          seq: 5,
          eventType: 'drawing_archive',
          createdAtUtc: t0.add(const Duration(minutes: 12)),
          authorDeviceId: 'dev-a',
          authorMemberSlot: 'A',
          body: <String, Object?>{
            'drawingId': 'd3',
            'archived': true,
            'updatedAtUtc': t0.add(const Duration(minutes: 12)).toIso8601String(),
          },
        ),
        // Fourth drawing deleted
        _event(
          id: 'e6',
          seq: 6,
          eventType: 'drawing_turn_add',
          createdAtUtc: t0.add(const Duration(minutes: 2)),
          authorDeviceId: 'dev-a',
          authorMemberSlot: 'A',
          body: <String, Object?>{
            'drawingId': 'd4',
            'turnId': 't5',
            'turnIndex': 1,
            'layerBlob': _fakeBlob('b5').toJson(),
          },
        ),
        _event(
          id: 'e7',
          seq: 7,
          eventType: 'drawing_delete',
          createdAtUtc: t0.add(const Duration(minutes: 13)),
          authorDeviceId: 'dev-a',
          authorMemberSlot: 'A',
          body: <String, Object?>{
            'drawingId': 'd4',
            'deletedAtUtc': t0.add(const Duration(minutes: 13)).toIso8601String(),
          },
        ),
      ];

      final SceneStateSnapshot state = mapper.derive(
        events: events,
        localDeviceId: 'dev-a',
        localMemberSlot: 'A',
        coupleId: 'c1',
        nowUtc: t0.add(const Duration(minutes: 20)),
        nowLocal: t0.add(const Duration(minutes: 20)),
      );

      expect(state.activeDrawings.length, 2);
      expect(state.activeDrawings.first.drawingId, 'd2');
      expect(state.activeDrawings.first.isMyTurn, isTrue);
      expect(state.activeDrawings.last.drawingId, 'd1');
      expect(state.activeDrawings.last.isMyTurn, isFalse);
      expect(state.activeDrawings.last.turnCount, 2);
      expect(state.activeDrawings.last.turns.first.isFromLocalUser, isFalse);
      expect(state.activeDrawings.last.turns.last.isFromLocalUser, isTrue);

      expect(state.archivedDrawings.length, 1);
      expect(state.archivedDrawings.first.drawingId, 'd3');
      expect(state.latestActiveDrawing?.drawingId, 'd2');
    });
  });

  group('WidgetProjectionMapper drawing slot & S-02 privacy', () {
    final SharedDrawing sampleDrawing = SharedDrawing(
      drawingId: 'draw-1',
      title: 'La nostra casetta',
      updatedAtUtc: DateTime.utc(2026, 12, 23, 21, 0),
      turns: <DrawingTurn>[
        DrawingTurn(
          turnId: 't1',
          turnIndex: 1,
          layerBlob: _fakeBlob('b1'),
          createdAtUtc: DateTime.utc(2026, 12, 23, 21, 0),
          authorDeviceId: 'dev-b',
          authorMemberSlot: 'B',
          note: 'Ti ho lasciato una lucciola',
          isFromLocalUser: false,
        ),
      ],
    );

    test('redacts title, note, authorInitial, and preview image when discreet-only', () {
      final WidgetProjection proj = WidgetProjectionMapper.build(
        paired: true,
        homeCountdown: null,
        latestActiveDrawing: sampleDrawing,
        languageCode: 'it',
        isNight: true,
        skyPeriod: SkyPeriod.night,
        discreetHomeWidgets: true,
        showFullDetailsOnLockScreen: false,
        nowUtc: DateTime.utc(2026, 12, 23, 21, 5),
        partnerLabel: 'Anna',
      );
      expect(proj.isDiscreetOnly, isTrue);
      expect(proj.drawing, isNotNull);
      expect(proj.drawing!.title, isNull);
      expect(proj.drawing!.latestNote, isNull);
      expect(proj.drawing!.authorInitial, isNull);
      expect(proj.drawing!.hasPreviewImage, isFalse);
      expect(proj.drawing!.isMyTurn, isTrue);
    });

    test('includes full drawing metadata when allowed', () {
      final WidgetProjection proj = WidgetProjectionMapper.build(
        paired: true,
        homeCountdown: null,
        latestActiveDrawing: sampleDrawing,
        languageCode: 'it',
        isNight: true,
        skyPeriod: SkyPeriod.night,
        discreetHomeWidgets: false,
        showFullDetailsOnLockScreen: true,
        nowUtc: DateTime.utc(2026, 12, 23, 21, 5),
        partnerLabel: 'Anna',
      );
      expect(proj.drawing!.title, 'La nostra casetta');
      expect(proj.drawing!.latestNote, 'Ti ho lasciato una lucciola');
      expect(proj.drawing!.authorInitial, 'A');
      expect(proj.drawing!.hasPreviewImage, isTrue);
    });
  });

  group('DrawingLayerCompositor & LockScreenLayoutCalculator', () {
    test('composites transparent PNG layers cleanly', () {
      final img.Image red = img.Image(width: 64, height: 64, numChannels: 4);
      img.fillRect(red, x1: 0, y1: 0, x2: 20, y2: 20, color: img.ColorRgba8(244, 114, 182, 255));
      final img.Image yellow = img.Image(width: 64, height: 64, numChannels: 4);
      img.fillRect(yellow, x1: 30, y1: 30, x2: 50, y2: 50, color: img.ColorRgba8(253, 230, 138, 255));

      final Uint8List? out = DrawingLayerCompositor.compositePngLayers(<Uint8List>[
        Uint8List.fromList(img.encodePng(red)),
        Uint8List.fromList(img.encodePng(yellow)),
      ], maxSize: 64);
      expect(out, isNotNull);
      final img.Image? decoded = img.decodePng(out!);
      expect(decoded, isNotNull);
      expect(decoded!.width, 64);
      expect(decoded.getPixel(5, 5).a, 255);
      expect(decoded.getPixel(40, 40).a, 255);
      expect(decoded.getPixel(60, 60).a, 0);
    });

    test('computes drawing bounds inside lock-screen safe area', () {
      final LockScreenCardBounds card =
          LockScreenLayoutCalculator.computeDrawingBounds(
            canvasWidth: 1080,
            canvasHeight: 2400,
            verticalOffsetPercent: 80,
            horizontalOffsetPercent: 50,
            discreet: false,
            shape: LockScreenCardShape.card,
            scalePercent: 100,
          );
      expect(card.left, greaterThanOrEqualTo(card.safeLeft));
      expect(card.right, lessThanOrEqualTo(card.safeRight));
      expect(card.top, greaterThanOrEqualTo(card.safeTop));
      expect(card.bottom, lessThanOrEqualTo(card.safeBottom));
    });
  });
}
