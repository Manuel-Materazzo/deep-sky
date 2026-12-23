import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:deep_sky/data/secure_key_store.dart';
import 'package:deep_sky/domain/crypto/deep_sky_crypto.dart';
import 'package:deep_sky/domain/crypto/e2ee_models.dart';
import 'package:deep_sky/domain/platform_capabilities.dart';
import 'package:deep_sky/presentation/deep_sky_controller.dart';
import 'package:deep_sky/presentation/l10n/deep_sky_strings.dart';
import 'package:deep_sky/presentation/screens/settings_page.dart';
import 'package:deep_sky/presentation/screens/space_setup_page.dart';
import 'package:deep_sky/presentation/theme/deep_sky_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

/// R34-02 (`IR-02`, `ADR-0013` amendment): deliberate in-app slot correction path and the gentle
/// warning when the chosen slot already belongs to a differently named device.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const PlatformCapabilities caps = PlatformCapabilities(
    packageName: 'com.vectevo.deep_sky',
    androidApiLevel: 35,
    versionName: '1.3.0',
    versionCode: 4,
    supportsRequestInstallPackages: false,
  );
  final String manifestRaw = File('content/packs/v1/manifest.json')
      .readAsStringSync();

  Future<
    ({
      DeepSkyController ctrl,
      List<Map<String, Object?>> patches,
      InMemorySecureKeyStore store,
    })
  >
  build({
    String? memberSlot = 'A',
    int patchStatus = 200,
    bool ownApproved = true,
    bool serverKnowsOwnSlot = true,
    bool nameSetupCompleted = true,
  }) async {
    final InMemorySecureKeyStore store = InMemorySecureKeyStore();
    final DeepSkyCrypto crypto = DeepSkyCrypto();
    final authKp = await crypto.generateDeviceAuthKeyPair();
    final kemKp = await crypto.generateDeviceKemKeyPair();
    final Uint8List seed = Uint8List.fromList(
      List<int>.generate(32, (int i) => i + 3),
    );
    final LocalDeviceIdentity id = LocalDeviceIdentity(
      serverUrl: 'https://couple.example.test',
      coupleId: 'couple-r34-02',
      deviceId: 'dev-a-1',
      deviceLabel: 'Marco',
      authPrivateKeySeed: Uint8List.fromList(
        await authKp.extractPrivateKeyBytes(),
      ),
      authPublicKey: Uint8List.fromList(
        (await authKp.extractPublicKey()).bytes,
      ),
      kemPrivateKey: Uint8List.fromList(await kemKp.extractPrivateKeyBytes()),
      kemPublicKey: Uint8List.fromList((await kemKp.extractPublicKey()).bytes),
      recoverySeed: seed,
      pairingCompleted: true,
      nameSetupCompleted: nameSetupCompleted,
      recoverySavedConfirmed: true,
      memberSlot: memberSlot,
    );
    await store.write('deep_sky.device_identity.v1', jsonEncode(id.toJson()));

    final List<Map<String, Object?>> patches = <Map<String, Object?>>[];
    final MockClient server = MockClient((http.Request req) async {
      if (req.url.path == '/api/v1/system/compatibility') {
        return http.Response(
          '{"minClientVersionCode":1,"minProtocolVersion":1,"minPackVersion":"1.0.0"}',
          200,
        );
      }
      if (req.url.path == '/api/v1/sync/envelopes' && req.method == 'GET') {
        return http.Response(
          jsonEncode(<String, Object?>{
            'items': <Object?>[],
            'nextAfterSeq': 0,
            'hasMore': false,
            'coupleKeyEpoch': 1,
          }),
          200,
        );
      }
      if (req.url.path == '/api/v1/pairing/devices/me' &&
          req.method == 'PATCH') {
        patches.add(jsonDecode(req.body) as Map<String, Object?>);
        if (patchStatus != 200) {
          return http.Response('{"code":"ERROR"}', patchStatus);
        }
        return http.Response(
          jsonEncode(<String, Object?>{
            'deviceId': 'dev-a-1',
            'label': 'Marco',
            'enrolledVia': 'INVITE_INIT',
            'memberSlot': patches.last['memberSlot'],
            'createdAt': '2026-11-20T10:00:00Z',
            'revokedAt': null,
          }),
          200,
        );
      }
      if (req.url.path == '/api/v1/pairing/devices') {
        return http.Response(
          jsonEncode(<Map<String, Object?>>[
            <String, Object?>{
              'deviceId': 'dev-a-1',
              'label': 'Marco',
              'enrolledVia': 'INVITE_INIT',
              'memberSlot': serverKnowsOwnSlot ? 'A' : null,
              'approved': ownApproved,
              'createdAt': '2026-11-20T10:00:00Z',
              'revokedAt': null,
            },
            <String, Object?>{
              'deviceId': 'dev-b-1',
              'label': 'Anna',
              'enrolledVia': 'INVITE_JOIN',
              'memberSlot': 'B',
              'createdAt': '2026-11-20T10:05:00Z',
              'revokedAt': null,
            },
          ]),
          200,
        );
      }
      return http.Response('{}', 404);
    });
    final DeepSkyController ctrl = DeepSkyController(
      keyStore: store,
      httpClient: server,
      loadAssetString: (_) async => manifestRaw,
      loadCapabilities: () async => caps,
      enableSkyRefreshTimer: false,
    );
    await ctrl.initialize();
    return (ctrl: ctrl, patches: patches, store: store);
  }

  test(
    'controller exposes slot labels, conflict hints and the correction gate',
    () async {
      final b = await build();
      final DeepSkyController c = b.ctrl;
      expect(c.canCorrectOwnMemberSlot, isTrue);
      expect(c.slotDisplayLabel('A'), 'Marco');
      expect(c.slotDisplayLabel('B'), 'Anna');
      // Other slot already belongs to a differently named device -> hint.
      expect(c.slotConflictLabel('B', 'Marco'), 'Anna');
      // Same name (case-insensitive) or nothing typed -> no hint.
      expect(c.slotConflictLabel('B', ' anna '), isNull);
      expect(c.slotConflictLabel('B', ''), isNull);
      // This device's own entry never conflicts with itself.
      expect(c.slotConflictLabel('A', 'Someone'), isNull);
      c.dispose();

      final unknownSlot = await build(
        memberSlot: null,
        serverKnowsOwnSlot: false,
      );
      expect(unknownSlot.ctrl.canCorrectOwnMemberSlot, isFalse);
      unknownSlot.ctrl.dispose();

      final unapproved = await build(ownApproved: false);
      expect(unapproved.ctrl.canCorrectOwnMemberSlot, isFalse);
      unapproved.ctrl.dispose();
    },
  );

  test('assignOwnMemberSlot sends the new slot and updates the identity; a refusal keeps the old slot', () async {
    final b = await build();
    await b.ctrl.assignOwnMemberSlot('B');
    expect(b.patches, hasLength(1));
    expect(b.patches.single['memberSlot'], 'B');
    expect(b.ctrl.identity!.memberSlot, 'B');
    expect(b.ctrl.errorNotice, isNull);
    expect(b.ctrl.statusNotice, isNotNull);
    b.ctrl.dispose();

    final refused = await build(patchStatus: 403);
    await refused.ctrl.assignOwnMemberSlot('B');
    expect(refused.patches, hasLength(1));
    expect(refused.ctrl.identity!.memberSlot, 'A');
    expect(refused.ctrl.errorNotice, isNotNull);
    refused.ctrl.dispose();
  });

  for (final String lang in <String>['it', 'en']) {
    testWidgets(
      'Settings shows "This phone belongs to ..." ($lang), warns gently, confirms plainly, then calls assignOwnMemberSlot',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(420, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final b = await build();
        final DeepSkyController c = b.ctrl;
        await c.setLanguageCode(lang);
        final DeepSkyStrings s = DeepSkyStrings(lang);

        await tester.pumpWidget(
          MaterialApp(
            theme: DeepSkyTheme.dark(),
            home: SettingsPage(controller: c),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('settings-section-profile')));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const Key('settings-member-slot-row')),
          findsOneWidget,
        );
        expect(find.text(s.settingsMemberSlotTitle('Marco')), findsOneWidget);
        expect(
          find.bySemanticsLabel(
            RegExp(RegExp.escape(s.settingsMemberSlotTitle('Marco'))),
          ),
          findsWidgets,
        );

        await tester.ensureVisible(
          find.byKey(const Key('settings-member-slot-change-button')),
        );
        await tester.tap(
          find.byKey(const Key('settings-member-slot-change-button')),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('member-slot-chooser-dialog')),
          findsOneWidget,
        );
        // Names per slot are shown; no warning until the other slot is picked; Continue disabled.
        expect(find.text('Marco'), findsWidgets);
        expect(find.text('Anna'), findsOneWidget);
        expect(
          find.byKey(const Key('member-slot-conflict-warning')),
          findsNothing,
        );
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const Key('member-slot-chooser-continue')),
              )
              .onPressed,
          isNull,
        );

        await tester.tap(find.byKey(const Key('member-slot-choice-B')));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<Text>(
                find.byKey(const Key('member-slot-conflict-warning')),
              )
              .data,
          s.memberSlotConflictWarning('Anna'),
        );
        await tester.tap(find.byKey(const Key('member-slot-chooser-continue')));
        await tester.pumpAndSettle();

        // Plain-language confirmation; nothing sent yet.
        expect(
          find.byKey(const Key('member-slot-confirm-dialog')),
          findsOneWidget,
        );
        expect(find.text(s.memberSlotConfirmBody), findsOneWidget);
        expect(b.patches, isEmpty);

        await tester.tap(find.byKey(const Key('member-slot-confirm-button')));
        await tester.pumpAndSettle();
        expect(b.patches, hasLength(1));
        expect(b.patches.single['memberSlot'], 'B');
        expect(c.identity!.memberSlot, 'B');
        expect(find.text(s.settingsMemberSlotTitle('Anna')), findsOneWidget);
        c.dispose();
      },
    );
  }

  testWidgets(
    'Settings hides the correction row when the slot is unknown, and cancelling the confirmation sends nothing',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(420, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final unknown = await build(memberSlot: null, serverKnowsOwnSlot: false);
      addTearDown(unknown.ctrl.dispose);
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey<String>('unknown-slot-app'),
          theme: DeepSkyTheme.light(),
          home: SettingsPage(controller: unknown.ctrl),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('settings-section-profile')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('settings-member-slot-row')), findsNothing);

      final b = await build();
      addTearDown(b.ctrl.dispose);
      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey<String>('cancel-slot-app'),
          theme: DeepSkyTheme.light(),
          home: SettingsPage(controller: b.ctrl),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('settings-section-profile')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const Key('settings-member-slot-change-button')),
      );
      await tester.tap(
        find.byKey(const Key('settings-member-slot-change-button')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('member-slot-choice-B')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('member-slot-chooser-continue')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('member-slot-confirm-cancel')));
      await tester.pumpAndSettle();
      expect(b.patches, isEmpty);
      expect(b.ctrl.identity!.memberSlot, 'A');
    },
  );

  testWidgets(
    'Space setup chooser warns gently when the chosen slot belongs to a differently named device',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(420, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final b = await build(
        memberSlot: null,
        serverKnowsOwnSlot: false,
        nameSetupCompleted: false,
      );
      final DeepSkyStrings s = DeepSkyStrings(b.ctrl.languageCode);
      await tester.pumpWidget(
        MaterialApp(
          theme: DeepSkyTheme.dark(),
          home: SpaceSetupPage(controller: b.ctrl),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('space-setup-name-field')),
        'Marco',
      );
      await tester.ensureVisible(find.byKey(const Key('space-setup-slot-B')));
      await tester.tap(find.byKey(const Key('space-setup-slot-B')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(
              find.byKey(const Key('space-setup-slot-conflict-warning')),
            )
            .data,
        s.memberSlotConflictWarning('Anna'),
      );

      // Typing the same name as the device that already holds the slot clears the hint.
      await tester.enterText(
        find.byKey(const Key('space-setup-name-field')),
        'anna',
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('space-setup-slot-conflict-warning')),
        findsNothing,
      );
      b.ctrl.dispose();
    },
  );
}
