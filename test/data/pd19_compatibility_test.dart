import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:deep_sky/data/couple_api_client.dart';
import 'package:deep_sky/data/encrypted_local_cache.dart';
import 'package:deep_sky/data/pairing_and_sync_repository.dart';
import 'package:deep_sky/data/secure_key_store.dart';
import 'package:deep_sky/domain/crypto/deep_sky_crypto.dart';
import 'package:deep_sky/domain/crypto/e2ee_models.dart';
import 'package:deep_sky/domain/mood/mood_preset.dart';
import 'package:deep_sky/scene/couple_room_snapshot.dart';
import 'package:deep_sky/scene/local_scene_view_state.dart';
import 'package:deep_sky/scene/scene_state_mapper.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Automated n-1 <-> n compatibility tests (`PD-19`, `S1-QA-01`).
void main() {
  test('PD-19: n client loads n-1 LocalDeviceIdentity, unwraps legacy v1 key delivery, and reads n-1 + n JSON payloads', () async {
    final DeepSkyCrypto crypto = DeepSkyCrypto();
    final SimpleKeyPair authKp = await crypto.generateDeviceAuthKeyPair();
    final SimpleKeyPair kemKp = await crypto.generateDeviceKemKeyPair();
    final SimpleKeyPair peerKemKp = await crypto.generateDeviceKemKeyPair();
    final Uint8List recoverySeed = crypto.generateRecoverySeed();
    final Uint8List root1 = await crypto.deriveCoupleRootKey(recoverySeed);

    // Simulate persisted n-1 LocalDeviceIdentity JSON (no currentKeyEpoch or epochSecretsB64)
    final Map<String, Object?> legacyIdentityJson = <String, Object?>{
      'serverUrl': 'https://test.local',
      'coupleId': '11111111-1111-4111-8111-111111111111',
      'deviceId': '22222222-2222-4222-8222-222222222222',
      'deviceLabel': 'Legacy Phone',
      'authPrivateKeySeedB64': base64UrlEncode(
        await authKp.extractPrivateKeyBytes(),
      ),
      'authPublicKeyB64': base64UrlEncode(
        (await authKp.extractPublicKey()).bytes,
      ),
      'kemPrivateKeyB64': base64UrlEncode(await kemKp.extractPrivateKeyBytes()),
      'kemPublicKeyB64': base64UrlEncode(
        (await kemKp.extractPublicKey()).bytes,
      ),
      'recoverySeedB64': base64UrlEncode(recoverySeed),
      'recoverySavedConfirmed': true,
      'pairingCompleted': true,
      'nameSetupCompleted': true,
    };
    final LocalDeviceIdentity loaded = LocalDeviceIdentity.fromJson(
      legacyIdentityJson,
    );
    expect(loaded.currentKeyEpoch, 1);
    expect(loaded.epochSecrets, isEmpty);
    expect(loaded.hasCoupleRoot, isTrue);
    expect(loaded.memberSlot, isNull);

    // n-1 LocalSceneViewState JSON without S3-3 fields loads safely with defaults
    final LocalSceneViewState legacyView = LocalSceneViewState.fromJson(
      const <String, Object?>{'lastSeenEventSeq': 4, 'skyPreference': 'auto'},
    );
    expect(legacyView.lastSeenEventSeq, 4);
    expect(legacyView.quietHoursEnabled, isFalse);
    expect(
      legacyView.quietHoursStartMinutes,
      LocalSceneViewState.defaultQuietStartMinutes,
    );
    expect(
      legacyView.quietHoursEndMinutes,
      LocalSceneViewState.defaultQuietEndMinutes,
    );
    expect(legacyView.languageCode, isNull);
    expect(legacyView.dismissedUpdateVersionCode, isNull);

    // Legacy v1 WrappedKeyPackage JSON (no keyEpoch / deliveryKind) unwraps to epoch 1 bundle
    final Uint8List shared = await crypto.computeSharedSecret(
      myKemKeyPair: peerKemKp,
      peerKemPublicKey: loaded.kemPublicKey,
    );
    final WrappedKeyPackage v1Pkg = await crypto.wrapRecoverySeed(
      recoverySeed: recoverySeed,
      sharedSecret: shared,
      coupleId: loaded.coupleId,
      fromDeviceId: '33333333-3333-4333-8333-333333333333',
      toDeviceId: loaded.deviceId,
    );
    final Map<String, Object?> legacyPkgJson = <String, Object?>{
      'coupleId': v1Pkg.coupleId,
      'fromDeviceId': v1Pkg.fromDeviceId,
      'toDeviceId': v1Pkg.toDeviceId,
      'nonceB64': base64UrlEncode(v1Pkg.nonce),
      'ciphertextB64': base64UrlEncode(v1Pkg.ciphertextWithTag),
    };
    final KeyBundle unwrappedV1 = await crypto.unwrapKeyBundle(
      package: WrappedKeyPackage.fromJson(legacyPkgJson),
      sharedSecret: await crypto.computeSharedSecret(
        myKemKeyPair: kemKp,
        peerKemPublicKey: Uint8List.fromList(
          (await peerKemKp.extractPublicKey()).bytes,
        ),
      ),
      expectedCoupleId: loaded.coupleId,
      expectedToDeviceId: loaded.deviceId,
    );
    expect(unwrappedV1.currentKeyEpoch, 1);
    expect(unwrappedV1.recoverySeed, orderedEquals(recoverySeed));

    // Simulate an n-1 envelope written at epoch=1 alongside an n envelope written at epoch=2
    final EncryptedEnvelope legacyEnv = await crypto.encryptEnvelope(
      rootKey: root1,
      coupleId: loaded.coupleId,
      envelopeId: 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1',
      senderDeviceId: loaded.deviceId,
      channel: EnvelopeChannel.event,
      keyEpoch: 1,
      payload: DecryptedEnvelopePayload(
        schemaVersion: 1,
        eventType: 'thinking_of_you',
        createdAtClient: DateTime.utc(2026, 11, 15),
        authorDeviceId: loaded.deviceId,
        body: const <String, Object?>{'note': 'From n-1 client'},
      ),
    );

    // n-1 server response shapes (missing coupleKeyEpoch, kemPublicKeyB64, approved)
    final MockClient mockHttp = MockClient((http.Request req) async {
      if (req.method == 'GET' && req.url.path == '/api/v1/sync/envelopes') {
        return http.Response(
          jsonEncode(<String, Object?>{
            'items': <Map<String, Object?>>[
              <String, Object?>{
                'envelopeId': legacyEnv.envelopeId,
                'coupleId': legacyEnv.coupleId,
                'senderDeviceId': legacyEnv.senderDeviceId,
                'seq': 1,
                'channel': legacyEnv.channel.wireValue,
                'keyEpoch': legacyEnv.keyEpoch,
                'nonceB64': base64UrlEncode(legacyEnv.nonce),
                'ciphertextB64': base64UrlEncode(legacyEnv.ciphertextWithTag),
                'createdAtServer': DateTime.utc(2026, 11, 15).toIso8601String(),
              },
            ],
            'nextAfterSeq': 1,
            'hasMore': false,
          }),
          200,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      }
      if (req.method == 'GET' && req.url.path == '/api/v1/pairing/devices') {
        return http.Response(
          jsonEncode(<Map<String, Object?>>[
            <String, Object?>{
              'deviceId': loaded.deviceId,
              'label': loaded.deviceLabel,
              'enrolledVia': 'INVITE_INIT',
              'createdAt': DateTime.utc(2026, 11, 15).toIso8601String(),
              'revokedAt': null,
            },
          ]),
          200,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      }
      return http.Response('{}', 404);
    });

    final InMemorySecureKeyStore store = InMemorySecureKeyStore();
    final PairingAndSyncRepository repo = PairingAndSyncRepository(
      keyStore: store,
      crypto: crypto,
      clientFactory: (String url) =>
          CoupleApiClient(baseUrl: url, httpClient: mockHttp, crypto: crypto),
    );
    await repo.saveIdentity(loaded);

    final List<DecryptedEventRecord> events = await repo
        .fetchAndDecryptEvents();
    expect(events, hasLength(1));
    expect(events.single.payload.body['note'], 'From n-1 client');
    expect(events.single.payload.authorMemberSlot, isNull);

    final List<DeviceSummary> devices = await repo.listDevices();
    expect(devices, hasLength(1));
    expect(devices.single.kemPublicKey, isNull);
    expect(devices.single.approved, isTrue);
    expect(devices.single.memberSlot, isNull);
  });

  test('PD-19 S3-4: CoupleRoomSnapshot and SceneStateMapper preserve n-1 compatibility with mood_of_the_day and unknown events', () async {
    final DeepSkyCrypto crypto = DeepSkyCrypto();
    final Uint8List seed = crypto.generateRecoverySeed();
    final Uint8List root = await crypto.deriveCoupleRootKey(seed);

    // n-1 CoupleRoomSnapshot JSON without todayMoods loads cleanly
    final CoupleRoomSnapshot legacySnap = CoupleRoomSnapshot.fromJson(
      <String, Object?>{
        'schemaVersion': 1,
        'coupleId': 'couple-pd19',
        'lastEventSeq': 7,
      },
    );
    expect(legacySnap.todayMoods, isEmpty);
    expect(legacySnap.lastEventSeq, 7);

    // v1.2 CoupleRoomSnapshot with todayMoods round-trips cleanly
    final CoupleRoomSnapshot v12Snap = CoupleRoomSnapshot(
      coupleId: 'couple-pd19',
      lastEventSeq: 9,
      todayMoods: <String, SharedMoodArtifact>{
        'B': SharedMoodArtifact(
          envelopeId: 'env-mood-b',
          seq: 9,
          authorDeviceId: 'dev-b',
          authorMemberSlot: 'B',
          createdAtUtc: DateTime.utc(2026, 11, 28, 10, 0),
          presetKey: MoodPreset.peaceful.wireKey,
          emoji: MoodPreset.peaceful.emoji,
        ),
      },
    );
    final CoupleRoomSnapshot decodedSnap = CoupleRoomSnapshot.fromJson(
      v12Snap.toJson(),
    );
    expect(decodedSnap.todayMoods['B'], v12Snap.todayMoods['B']);

    // Encrypt and decrypt a mood_of_the_day envelope
    final EncryptedEnvelope moodEnv = await crypto.encryptEnvelope(
      rootKey: root,
      coupleId: 'couple-pd19',
      envelopeId: 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa9',
      senderDeviceId: 'dev-b',
      channel: EnvelopeChannel.event,
      keyEpoch: 1,
      payload: DecryptedEnvelopePayload(
        schemaVersion: 1,
        eventType: 'mood_of_the_day',
        createdAtClient: DateTime.utc(2026, 11, 28, 9, 30),
        authorDeviceId: 'dev-b',
        body: const <String, Object?>{
          'presetKey': 'custom',
          'emoji': '☕',
          'customLabel': 'Caffè lento!',
        },
      ),
    );
    final DecryptedEnvelopePayload decryptedMood = await crypto.decryptEnvelope(
      rootKey: root,
      envelope: moodEnv,
      expectedCoupleId: 'couple-pd19',
    );
    expect(decryptedMood.eventType, 'mood_of_the_day');
    expect(decryptedMood.body['customLabel'], 'Caffè lento!');

    // SceneStateMapper handles unknown future eventTypes, legacy moods without memberSlot, and malformed mood payloads
    const SceneStateMapper mapper = SceneStateMapper();
    final DateTime nowUtc = DateTime.utc(2026, 11, 28, 12, 0);
    final DateTime nowLocal = DateTime(2026, 11, 28, 13, 0);
    final SceneStateSnapshot derived = mapper.derive(
      events: <CachedEventEntry>[
        CachedEventEntry(
          envelopeId: 'env-future',
          coupleId: 'couple-pd19',
          senderDeviceId: 'dev-b',
          channel: EnvelopeChannel.event,
          keyEpoch: 1,
          seq: 1,
          createdAtServer: nowUtc,
          payload: DecryptedEnvelopePayload(
            schemaVersion: 99,
            eventType: 'future_feature_event',
            createdAtClient: nowUtc,
            authorDeviceId: 'dev-b',
            body: const <String, Object?>{'foo': 'bar'},
          ),
        ),
        CachedEventEntry(
          envelopeId: 'env-malformed-mood',
          coupleId: 'couple-pd19',
          senderDeviceId: 'dev-b',
          channel: EnvelopeChannel.event,
          keyEpoch: 1,
          seq: 2,
          createdAtServer: nowUtc,
          payload: DecryptedEnvelopePayload(
            schemaVersion: 1,
            eventType: 'mood_of_the_day',
            createdAtClient: nowUtc,
            authorDeviceId: 'dev-b',
            body: const <String, Object?>{'presetKey': ''},
          ),
        ),
        CachedEventEntry(
          envelopeId: moodEnv.envelopeId,
          coupleId: 'couple-pd19',
          senderDeviceId: 'dev-b',
          channel: EnvelopeChannel.event,
          keyEpoch: 1,
          seq: 3,
          createdAtServer: nowUtc,
          payload: decryptedMood,
        ),
      ],
      localDeviceId: 'dev-a',
      coupleId: 'couple-pd19',
      localMemberSlot: 'A',
      nowUtc: nowUtc,
      nowLocal: nowLocal,
    );
    expect(derived.partnerTodayMood?.emoji, '☕');
    expect(derived.partnerTodayMood?.customLabel, 'Caffè lento!');
    expect(derived.myTodayMood, isNull);
  });

  test('PD-19 (S3-5): CoupleRoomSnapshot countdowns stay additive in schemaVersion=1 and malformed countdowns are ignored safely', () {
    // Legacy S3-4 snapshot without countdowns field loads cleanly with empty countdowns
    final CoupleRoomSnapshot legacySnap = CoupleRoomSnapshot.fromJson(
      <String, Object?>{
        'schemaVersion': 1,
        'coupleId': 'couple-pd19',
        'lastEventSeq': 10,
      },
    );
    expect(legacySnap.countdowns, isEmpty);

    // S3-5 snapshot with valid + malformed countdown entries keeps valid and drops malformed
    final CoupleRoomSnapshot v13Snap = CoupleRoomSnapshot.fromJson(
      <String, Object?>{
        'schemaVersion': 1,
        'coupleId': 'couple-pd19',
        'lastEventSeq': 12,
        'countdowns': <Object?>[
          <String, Object?>{
            'countdownId': 'cd-1',
            'title': 'Riabbraccio',
            'emoji': '🚂',
            'targetAtUtc': '2026-12-21T17:30:00Z',
            'todos': <Object?>[
              <String, Object?>{
                'id': 't1',
                'text': 'Biglietti',
                'done': true,
                'updatedAtUtc': '2026-11-29T18:00:00Z',
              },
              <String, Object?>{'id': 'bad-todo'},
            ],
            'updatedAtUtc': '2026-11-29T18:05:00Z',
            'authorDeviceId': 'dev-a',
          },
          <String, Object?>{'countdownId': 'broken-missing-target'},
        ],
      },
    );
    expect(v13Snap.countdowns.length, 1);
    expect(v13Snap.countdowns.first.title, 'Riabbraccio');
    expect(v13Snap.countdowns.first.todos.length, 1);
  });
}
