import 'dart:convert';
import 'dart:typed_data';

import 'package:deep_sky/domain/countdown/countdown_models.dart';
import 'package:deep_sky/domain/widget/widget_projection.dart';
import 'package:deep_sky/scene/local_scene_view_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  final DateTime nowUtc = DateTime.utc(2026, 12, 8, 12, 0);

  SharedCountdown sampleCountdown({
    DateTime? targetAtUtc,
    EncryptedBlobRef? coverBlob,
  }) {
    return SharedCountdown(
      countdownId: 'cd-1',
      title: 'Natale Insieme',
      emoji: '🚂',
      location: 'Giovinazzo',
      targetAtUtc: targetAtUtc ?? DateTime.utc(2026, 12, 12, 9, 30),
      coverBlob: coverBlob,
      todos: <CountdownTodoItem>[
        CountdownTodoItem(
          id: 't1',
          text: 'Secret todo note that must never appear',
          done: false,
          updatedAtUtc: nowUtc,
        ),
      ],
      updatedAtUtc: nowUtc,
      authorDeviceId: 'dev-a',
      authorMemberSlot: 'A',
    );
  }

  test('projects active upcoming countdown without leaking todos or keys', () {
    final SharedCountdown cd = sampleCountdown(
      coverBlob: const EncryptedBlobRef(
        blobId: 'blob-1',
        keyEpoch: 1,
        nonceBase64: 'AAAA',
        sha256Ciphertext: 'abcd',
        mimeType: 'image/jpeg',
        sizeBytes: 1200,
      ),
    );

    final WidgetProjection projection = WidgetProjectionMapper.build(
      paired: true,
      homeCountdown: cd,
      languageCode: 'it',
      isNight: true,
      skyPeriod: SkyPeriod.night,
      discreetHomeWidgets: false,
      showFullDetailsOnLockScreen: false,
      nowUtc: nowUtc,
      partnerLabel: 'Anna',
    );

    expect(projection.schemaVersion, 1);
    expect(projection.paired, isTrue);
    expect(projection.themeMode, 'dark');
    expect(projection.skyPeriod, 'night');
    expect(projection.isDiscreetOnly, isFalse);
    expect(projection.partnerInitial, 'A');
    expect(projection.countdown, isNotNull);
    expect(projection.countdown!.title, 'Natale Insieme');
    expect(projection.countdown!.location, 'Giovinazzo');
    expect(projection.countdown!.emoji, '🚂');
    expect(projection.countdown!.hasCoverThumbnail, isTrue);

    final String serialized = jsonEncode(projection.toJson());
    expect(serialized, isNot(contains('Secret todo')));
    expect(serialized, isNot(contains('todos')));
    expect(serialized, isNot(contains('recoverySeed')));
    expect(serialized, isNot(contains('Anna')));
    expect(projection.toJson()['partnerInitial'], 'A');
  });

  test(
    'projects celebratory countdown within 24h and omits expired (>24h)',
    () {
      final SharedCountdown celebratory = sampleCountdown(
        targetAtUtc: nowUtc.subtract(const Duration(hours: 6)),
      );
      final WidgetProjection celebratoryProj = WidgetProjectionMapper.build(
        paired: true,
        homeCountdown: celebratory,
        languageCode: 'en',
        isNight: false,
        skyPeriod: SkyPeriod.day,
        discreetHomeWidgets: false,
        showFullDetailsOnLockScreen: false,
        nowUtc: nowUtc,
      );
      expect(celebratoryProj.countdown, isNotNull);
      expect(celebratoryProj.themeMode, 'light');

      final SharedCountdown expired = sampleCountdown(
        targetAtUtc: nowUtc.subtract(const Duration(hours: 25)),
      );
      final WidgetProjection expiredProj = WidgetProjectionMapper.build(
        paired: true,
        homeCountdown: expired,
        languageCode: 'en',
        isNight: true,
        skyPeriod: SkyPeriod.night,
        discreetHomeWidgets: false,
        showFullDetailsOnLockScreen: false,
        nowUtc: nowUtc,
      );
      expect(expiredProj.countdown, isNull);
    },
  );

  test('enforces S-02 redaction when discreetOnly is active', () {
    final SharedCountdown cd = sampleCountdown(
      coverBlob: const EncryptedBlobRef(
        blobId: 'blob-1',
        keyEpoch: 1,
        nonceBase64: 'AAAA',
        sha256Ciphertext: 'abcd',
        mimeType: 'image/jpeg',
        sizeBytes: 1200,
      ),
    );
    final WidgetProjection discreetProj = WidgetProjectionMapper.build(
      paired: true,
      homeCountdown: cd,
      languageCode: 'it',
      isNight: true,
      skyPeriod: SkyPeriod.night,
      discreetHomeWidgets: true,
      showFullDetailsOnLockScreen: false,
      nowUtc: nowUtc,
      partnerLabel: 'Anna',
    );

    expect(discreetProj.isDiscreetOnly, isTrue);
    expect(discreetProj.partnerInitial, isNull);
    expect(discreetProj.countdown, isNotNull);
    expect(discreetProj.countdown!.title, isNull);
    expect(discreetProj.countdown!.location, isNull);
    expect(discreetProj.countdown!.emoji, SharedCountdown.defaultEmoji);
    expect(discreetProj.countdown!.hasCoverThumbnail, isFalse);

    final String serialized = jsonEncode(discreetProj.toJson());
    expect(serialized, isNot(contains('Natale Insieme')));
    expect(serialized, isNot(contains('Giovinazzo')));
    expect(serialized, isNot(contains('partnerInitial')));
  });

  test('extractPartnerInitial ignores placeholder device labels', () {
    expect(WidgetProjectionMapper.extractPartnerInitial('anna'), 'A');
    expect(
      WidgetProjectionMapper.extractPartnerInitial('Telefono principale'),
      isNull,
    );
    expect(
      WidgetProjectionMapper.extractPartnerInitial('Primary phone'),
      isNull,
    );
    expect(
      WidgetProjectionMapper.extractPartnerInitial('Android device'),
      isNull,
    );
    expect(WidgetProjectionMapper.extractPartnerInitial('   '), isNull);
  });

  test('unpaired state produces null countdown slot', () {
    final WidgetProjection projection = WidgetProjectionMapper.build(
      paired: false,
      homeCountdown: sampleCountdown(),
      languageCode: 'it',
      isNight: true,
      skyPeriod: SkyPeriod.night,
      discreetHomeWidgets: false,
      showFullDetailsOnLockScreen: false,
      nowUtc: nowUtc,
    );
    expect(projection.paired, isFalse);
    expect(projection.countdown, isNull);
  });

  test(
    'downscaleCoverThumbnail caps resolution to <= 640x360 and strips EXIF',
    () {
      final img.Image large = img.Image(width: 1280, height: 720);
      img.fill(large, color: img.ColorRgb8(120, 40, 90));
      large.exif.gpsIfd['GPSLatitudeRef'] = 'N';
      large.exif.gpsIfd['GPSLatitude'] = <List<int>>[
        <int>[41, 1],
        <int>[6, 1],
        <int>[0, 1],
      ];
      final Uint8List inputBytes = Uint8List.fromList(
        img.encodeJpg(large, quality: 90),
      );

      final Uint8List? thumbBytes =
          WidgetProjectionMapper.downscaleCoverThumbnail(inputBytes);
      expect(thumbBytes, isNotNull);
      final img.Image? decoded = img.decodeImage(thumbBytes!);
      expect(decoded, isNotNull);
      expect(decoded!.width, lessThanOrEqualTo(640));
      expect(decoded.height, lessThanOrEqualTo(360));
      expect(decoded.exif.isEmpty, isTrue);
    },
  );
}
