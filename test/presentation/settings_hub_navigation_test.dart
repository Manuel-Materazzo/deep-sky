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
import 'package:deep_sky/presentation/theme/deep_sky_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

/// Verifies the reorganized Settings hub and its 5 focused sub-pages
/// (`V-02`, `V-06`, `V-07`, `V-08`, `P-09`, `N-07`, `N-10`).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const PlatformCapabilities caps = PlatformCapabilities(
    packageName: 'com.vectevo.deep_sky',
    androidApiLevel: 35,
    versionName: '1.4.0',
    versionCode: 5,
    supportsRequestInstallPackages: true,
  );
  final String manifestRaw = File('content/packs/v1/manifest.json')
      .readAsStringSync();

  Future<DeepSkyController> buildController() async {
    final InMemorySecureKeyStore store = InMemorySecureKeyStore();
    final DeepSkyCrypto crypto = DeepSkyCrypto();
    final authKp = await crypto.generateDeviceAuthKeyPair();
    final kemKp = await crypto.generateDeviceKemKeyPair();
    final Uint8List seed = Uint8List.fromList(
      List<int>.generate(32, (int i) => i + 7),
    );
    final LocalDeviceIdentity id = LocalDeviceIdentity(
      serverUrl: 'https://couple.example.test',
      coupleId: 'couple-settings-hub',
      deviceId: 'dev-hub-1',
      deviceLabel: 'Elena',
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
      nameSetupCompleted: true,
      recoverySavedConfirmed: true,
      memberSlot: 'A',
    );
    await store.write('deep_sky.device_identity.v1', jsonEncode(id.toJson()));

    final MockClient server = MockClient((http.Request req) async {
      if (req.url.path == '/api/v1/system/compatibility') {
        return http.Response(
          '{"minClientVersionCode":1,"minProtocolVersion":1,"minPackVersion":"1.0.0"}',
          200,
        );
      }
      if (req.url.path == '/api/v1/sync/envelopes') {
        return http.Response(
          '{"items":[],"nextAfterSeq":0,"hasMore":false,"coupleKeyEpoch":1}',
          200,
        );
      }
      if (req.url.path == '/api/v1/pairing/devices') {
        return http.Response(
          jsonEncode(<Map<String, Object?>>[
            <String, Object?>{
              'deviceId': 'dev-hub-1',
              'label': 'Elena',
              'enrolledVia': 'INVITE_INIT',
              'memberSlot': 'A',
              'approved': true,
              'createdAt': '2026-12-01T10:00:00Z',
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
    return ctrl;
  }

  testWidgets(
    'Settings hub renders 5 grouped sections with live summaries and navigates to each sub-page cleanly',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final DeepSkyController ctrl = await buildController();
      addTearDown(ctrl.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: DeepSkyTheme.dark(),
          home: SettingsPage(controller: ctrl),
        ),
      );
      await tester.pumpAndSettle();

      const DeepSkyStrings itStrings = DeepSkyStrings('it');
      expect(find.text(itStrings.settingsGroupHome), findsOneWidget);
      expect(find.text(itStrings.settingsGroupDevice), findsOneWidget);
      expect(find.text('Elena'), findsOneWidget);
      expect(find.textContaining('App v1.4.0'), findsOneWidget);

      // 1. Profile & phone
      await tester.tap(find.byKey(const Key('settings-section-profile')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('settings-profile-page')), findsOneWidget);
      expect(
        find.byKey(const Key('settings-device-label-field')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('settings-subpage-back-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('settings-page')), findsOneWidget);

      // 2. Appearance & language: switch theme & language, verify live hub summary updates
      await tester.tap(find.byKey(const Key('settings-section-appearance')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('settings-appearance-page')), findsOneWidget);

      await tester.tap(find.byKey(const Key('settings-night-mode-switch')));
      await tester.pumpAndSettle();
      await tester.runAsync(() => ctrl.setLanguageCode('en'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('settings-subpage-back-button')));
      await tester.pumpAndSettle();
      const DeepSkyStrings enStrings = DeepSkyStrings('en');
      expect(find.text(enStrings.settingsGroupHome), findsOneWidget);
      expect(find.text(enStrings.settingsGroupDevice), findsOneWidget);
      expect(
        find.text(
          enStrings.settingsAppearanceSummary(
            isNight: ctrl.isNight,
            languageCode: 'en',
          ),
        ),
        findsOneWidget,
      );

      // 3. Widgets & lock screen
      await tester.tap(find.byKey(const Key('settings-section-widgets')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('settings-widgets-page')), findsOneWidget);
      expect(find.byKey(const Key('settings-widgets-card')), findsOneWidget);
      await tester.tap(find.byKey(const Key('settings-subpage-back-button')));
      await tester.pumpAndSettle();

      // 4. Notifications: enable quiet hours, verify live hub summary updates
      await tester.tap(find.byKey(const Key('settings-section-notifications')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('settings-notifications-page')),
        findsOneWidget,
      );
      final Finder qhSwitch = find.byKey(const Key('quiet-hours-switch'));
      await tester.scrollUntilVisible(
        qhSwitch,
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(qhSwitch);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('settings-subpage-back-button')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Quiet hours'), findsOneWidget);

      // 5. Updates & graphics
      await tester.tap(find.byKey(const Key('settings-section-updates')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('settings-updates-page')), findsOneWidget);
      expect(find.byKey(const Key('settings-graphics-card')), findsOneWidget);
      expect(find.byKey(const Key('update-channel-selector')), findsOneWidget);
      await tester.tap(find.byKey(const Key('settings-subpage-back-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('settings-page')), findsOneWidget);
    },
  );

  testWidgets(
    'Settings hub renders cleanly in Light/Dark, IT/EN, and 200% text scale with zero overflow',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final DeepSkyController ctrl = await buildController();
      addTearDown(ctrl.dispose);

      for (final String lang in <String>['it', 'en']) {
        await ctrl.setLanguageCode(lang);
        for (final ThemeMode mode in <ThemeMode>[
          ThemeMode.light,
          ThemeMode.dark,
        ]) {
          await tester.pumpWidget(
            MaterialApp(
              key: ValueKey<String>('$lang-$mode'),
              theme: DeepSkyTheme.light(),
              darkTheme: DeepSkyTheme.dark(),
              themeMode: mode,
              builder: (BuildContext context, Widget? child) {
                return MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(2.0)),
                  child: child!,
                );
              },
              home: SettingsPage(controller: ctrl),
            ),
          );
          await tester.pumpAndSettle();

          final Finder scrollable = find.byType(Scrollable).first;
          await tester.scrollUntilVisible(
            find.byKey(const Key('settings-section-updates')),
            200,
            scrollable: scrollable,
          );
          expect(
            find.byKey(const Key('settings-section-updates')),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        }
      }
    },
  );
}
