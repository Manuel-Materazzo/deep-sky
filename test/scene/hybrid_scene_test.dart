import 'dart:async';
import 'dart:io';

import 'package:deep_sky/data/encrypted_local_cache.dart';
import 'package:deep_sky/data/scene_manifest_parser.dart';
import 'package:deep_sky/domain/crypto/e2ee_models.dart';
import 'package:deep_sky/presentation/theme/deep_sky_theme.dart';
import 'package:deep_sky/scene/asset_override_registry.dart';
import 'package:deep_sky/scene/hybrid_scene_canvas.dart';
import 'package:deep_sky/scene/scene_manifest.dart';
import 'package:deep_sky/scene/scene_state_mapper.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const SceneManifestParser parser = SceneManifestParser();
  late SceneManifest manifest;

  setUpAll(() {
    final String rawJson = File('content/packs/ds2_pilot/manifest.json')
        .readAsStringSync();
    manifest = parser.parseJson(rawJson);
  });

  test(
    'DS-2 pilot manifest loads slots, default calm window, and animations',
    () {
      expect(manifest.packId, 'ds2-pilot-room');
      expect(manifest.packVersion, '0.2.0');
      expect(manifest.slots.length, 7);
      expect(manifest.numericAspectRatio, closeTo(9 / 16, 0.001));
      final SceneSlot windowSlot = manifest.slots.firstWhere(
        (SceneSlot s) => s.id == 'window',
      );
      expect(windowSlot.defaultState, 'calm');
      expect(windowSlot.states.keys, containsAll(<String>['calm', 'lit']));
    },
  );

  test('AssetOverrideRegistry swaps and restores layer assets without mutating manifest', () {
    final SceneSlot petSlot = manifest.slots.firstWhere(
      (SceneSlot s) => s.id == 'pet',
    );
    final SceneLayer petBody = petSlot.states[petSlot.defaultState]!.single;
    expect(petBody.asset, 'assets/pet_cat.png');

    const AssetOverrideRegistry empty = AssetOverrideRegistry();
    expect(empty.resolveAsset('pet', petBody), 'assets/pet_cat.png');

    final AssetOverrideRegistry overridden = empty.withOverride(
      slotId: 'pet',
      layerId: 'pet_body',
      overrideAsset: 'assets/pet_fox_override.png',
    );
    expect(
      overridden.resolveAsset('pet', petBody),
      'assets/pet_fox_override.png',
    );
    expect(petBody.asset, 'assets/pet_cat.png');

    final AssetOverrideRegistry restored = overridden.withoutOverride(
      slotId: 'pet',
      layerId: 'pet_body',
    );
    expect(restored.resolveAsset('pet', petBody), 'assets/pet_cat.png');
  });

  test('SceneStateMapper activates floor_lamp lit state when recent unseen partner thought arrives and separates local sky', () {
    const SceneStateMapper mapper = SceneStateMapper();
    final DateTime now = DateTime.utc(2026, 11, 15, 12, 0);

    final SceneStateSnapshot emptyState = mapper.derive(
      events: const <CachedEventEntry>[],
      localDeviceId: 'dev-a',
      nowUtc: now,
      nowLocal: DateTime(2026, 11, 15, 12, 0),
    );
    expect(emptyState.windowLit, isFalse);
    expect(emptyState.floorLampLit, isFalse);
    expect(emptyState.slotStates['floor_lamp'], 'calm');
    expect(emptyState.slotStates['window'], 'day');

    final CachedEventEntry recentPartnerThought = CachedEventEntry(
      envelopeId: 'env-1',
      coupleId: 'couple-1',
      senderDeviceId: 'dev-b',
      channel: EnvelopeChannel.event,
      keyEpoch: 1,
      seq: 1,
      createdAtServer: now.subtract(const Duration(minutes: 10)),
      payload: DecryptedEnvelopePayload(
        schemaVersion: 1,
        eventType: 'thinking_of_you',
        createdAtClient: now.subtract(const Duration(minutes: 10)),
        authorDeviceId: 'dev-b',
        body: const <String, Object?>{'note': 'Un caffè insieme'},
      ),
    );

    final SceneStateSnapshot litState = mapper.derive(
      events: <CachedEventEntry>[recentPartnerThought],
      localDeviceId: 'dev-a',
      nowUtc: now,
      nowLocal: DateTime(2026, 11, 15, 22, 0),
    );
    expect(litState.windowLit, isTrue);
    expect(litState.floorLampLit, isTrue);
    expect(litState.slotStates['floor_lamp'], 'lit');
    expect(litState.slotStates['window'], 'night');
    expect(litState.fromPartner, isTrue);
    expect(litState.latestThought?.payload.body['note'], 'Un caffè insieme');
  });

  for (final ({String label, Size size}) viewport
      in <({String label, Size size})>[
        (label: '9:16 standard phone', size: const Size(390, 693)),
        (label: '9:20 tall phone', size: const Size(360, 800)),
        (label: '16:10 compact tablet landscape', size: const Size(800, 500)),
      ]) {
    testWidgets(
      'HybridSceneCanvas preserves touch areas and card separation at ${viewport.label}',
      (WidgetTester tester) async {
        tester.view.physicalSize = viewport.size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        String? tappedSlotId;
        await tester.pumpWidget(
          MaterialApp(
            theme: DeepSkyTheme.light(),
            home: Scaffold(
              body: SingleChildScrollView(
                child: Column(
                  children: <Widget>[
                    const Card(
                      key: Key('ds2-status-card'),
                      child: Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('Stato tranquillo'),
                      ),
                    ),
                    HybridSceneCanvas(
                      key: const Key('ds2-scene-canvas'),
                      manifest: manifest,
                      packAssetRoot: 'content/packs/ds2_pilot',
                      reduceMotion: true,
                      onSlotTapped: (SceneSlot slot) {
                        tappedSlotId = slot.id;
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final Rect statusRect = tester.getRect(
          find.byKey(const Key('ds2-status-card')),
        );
        final Rect sceneRect = tester.getRect(
          find.byKey(const Key('ds2-scene-canvas')),
        );
        expect(statusRect.overlaps(sceneRect), isFalse);
        expect(
          sceneRect.width / sceneRect.height,
          closeTo(manifest.numericAspectRatio, 0.02),
        );

        final Finder petSlotFinder = find.byKey(const Key('scene-slot-pet'));
        expect(petSlotFinder, findsOneWidget);
        expect(
          sceneRect.contains(tester.getRect(petSlotFinder).center),
          isTrue,
        );

        await tester.ensureVisible(petSlotFinder);
        await tester.tap(petSlotFinder);
        await tester.pumpAndSettle();
        expect(tappedSlotId, 'pet');
      },
    );
  }

  testWidgets(
    'Reduce motion freezes level-1 animations and exposes accessibility semantics',
    (WidgetTester tester) async {
      final SemanticsHandle semanticsHandle = tester.ensureSemantics();
      bool reduceMotion = false;
      try {
        await tester.pumpWidget(
          MaterialApp(
            theme: DeepSkyTheme.light(),
            home: StatefulBuilder(
              builder: (BuildContext context, StateSetter setState) {
                return Scaffold(
                  body: Column(
                    children: <Widget>[
                      ElevatedButton(
                        key: const Key('toggle-reduce-motion'),
                        onPressed: () =>
                            setState(() => reduceMotion = !reduceMotion),
                        child: Text('Reduce: $reduceMotion'),
                      ),
                      Expanded(
                        child: SingleChildScrollView(
                          child: HybridSceneCanvas(
                            manifest: manifest,
                            packAssetRoot: 'content/packs/ds2_pilot',
                            reduceMotion: reduceMotion,
                            slotStates: const <String, String>{'window': 'lit'},
                            onSlotTapped: (_) {},
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        );

        await tester.pump(const Duration(milliseconds: 500));
        await tester.tap(find.byKey(const Key('toggle-reduce-motion')));
        await tester.pumpAndSettle();
        expect(find.text('Reduce: true'), findsOneWidget);

        expect(
          find.bySemanticsLabel(
            'Finestra della stanza, indica un pensiero in arrivo o la luce del cielo',
          ),
          findsOneWidget,
        );
        expect(
          find.bySemanticsLabel(
            'Animale domestico, tocca per cambiare aspetto',
          ),
          findsOneWidget,
        );
      } finally {
        semanticsHandle.dispose();
      }
    },
  );

  testWidgets(
    'Small screens preserve intrinsic 3:4 window aspect ratio without square compression',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final SceneManifest v1Manifest = parser.parseJson(
        File('content/packs/v1/manifest.json').readAsStringSync(),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: DeepSkyTheme.dark(),
          home: Scaffold(
            body: SizedBox(
              width: 360,
              child: HybridSceneCanvas(
                manifest: v1Manifest,
                packAssetRoot: 'content/packs/v1',
                isNight: true,
                reduceMotion: true,
                expandFloorDownward: true,
                extraFloorHeight: 120,
                slotStates: const <String, String>{'window': 'night'},
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)),
      );
      await tester.pumpAndSettle();

      final Iterable<Image> images = tester.widgetList<Image>(
        find.byType(Image),
      );
      expect(images.length, greaterThanOrEqualTo(3));

      int checkedWindowImages = 0;
      for (final Image img in images) {
        final ImageProvider provider = img.image;
        expect(provider, isA<ResizeImage>());
        final ResizeImage resized = provider as ResizeImage;
        expect(resized.policy, ResizeImagePolicy.fit);

        if (resized.imageProvider is AssetImage &&
            (resized.imageProvider as AssetImage).assetName.contains(
              'window_',
            )) {
          checkedWindowImages++;
          final ImageInfo info = await tester.runAsync(() async {
            final ImageStream stream = resized.resolve(
              ImageConfiguration.empty,
            );
            final Completer<ImageInfo> completer = Completer<ImageInfo>();
            late ImageStreamListener listener;
            listener = ImageStreamListener((ImageInfo i, bool _) {
              stream.removeListener(listener);
              completer.complete(i);
            });
            stream.addListener(listener);
            return completer.future;
          }) as ImageInfo;
          final double decodedRatio = info.image.width / info.image.height;
          expect(decodedRatio, closeTo(0.75, 0.02));
          info.dispose();
        }
      }
      expect(checkedWindowImages, 2);
    },
  );

  test('SceneStateMapper derives seasonal christmas_tree and pet_sleeping states by local date', () {
    const SceneStateMapper mapper = SceneStateMapper();

    SceneStateSnapshot deriveAt(DateTime local) => mapper.derive(
      events: const <CachedEventEntry>[],
      localDeviceId: 'dev-a',
      nowUtc: local.toUtc(),
      nowLocal: local,
    );

    // Regular month (November): tree hidden, pet sleeping.
    final SceneStateSnapshot nov = deriveAt(DateTime(2026, 11, 30, 12, 0));
    expect(nov.slotStates['christmas_tree'], 'hidden');
    expect(nov.slotStates['pet_sleeping'], 'sleeping');

    // December 1..30: tree visible, pet christmas.
    for (final DateTime date in <DateTime>[
      DateTime(2026, 12, 1, 0, 5),
      DateTime(2026, 12, 15, 12, 0),
      DateTime(2026, 12, 30, 23, 59),
    ]) {
      final SceneStateSnapshot dec = deriveAt(date);
      expect(dec.slotStates['christmas_tree'], 'visible');
      expect(dec.slotStates['pet_sleeping'], 'christmas');
    }

    // Dec 31: tree still visible, pet switches to new_year.
    final SceneStateSnapshot dec31 = deriveAt(DateTime(2026, 12, 31, 18, 0));
    expect(dec31.slotStates['christmas_tree'], 'visible');
    expect(dec31.slotStates['pet_sleeping'], 'new_year');

    // Jan 1..5: tree hidden, pet new_year.
    for (final DateTime date in <DateTime>[
      DateTime(2027, 1, 1, 0, 1),
      DateTime(2027, 1, 5, 23, 59),
    ]) {
      final SceneStateSnapshot janNewYear = deriveAt(date);
      expect(janNewYear.slotStates['christmas_tree'], 'hidden');
      expect(janNewYear.slotStates['pet_sleeping'], 'new_year');
    }

    // Jan 6: back to regular state.
    final SceneStateSnapshot jan6 = deriveAt(DateTime(2027, 1, 6, 8, 0));
    expect(jan6.slotStates['christmas_tree'], 'hidden');
    expect(jan6.slotStates['pet_sleeping'], 'sleeping');
  });

  testWidgets(
    'HybridSceneCanvas skips touch target for christmas_tree when hidden and renders it when visible',
    (WidgetTester tester) async {
      final SceneManifest v1Manifest = parser.parseJson(
        File('content/packs/v1/manifest.json').readAsStringSync(),
      );

      Widget buildCanvas(Map<String, String> slotStates) {
        return MaterialApp(
          theme: DeepSkyTheme.dark(),
          home: Scaffold(
            body: SizedBox(
              width: 360,
              child: HybridSceneCanvas(
                manifest: v1Manifest,
                packAssetRoot: 'content/packs/v1',
                reduceMotion: true,
                slotStates: slotStates,
              ),
            ),
          ),
        );
      }

      await tester.pumpWidget(
        buildCanvas(const <String, String>{
          'window': 'day',
          'christmas_tree': 'hidden',
          'pet_sleeping': 'sleeping',
        }),
      );
      await tester.pump();
      expect(find.byKey(const Key('scene-slot-christmas_tree')), findsNothing);

      await tester.pumpWidget(
        buildCanvas(const <String, String>{
          'window': 'day',
          'christmas_tree': 'visible',
          'pet_sleeping': 'christmas',
        }),
      );
      await tester.pump();
      expect(
        find.byKey(const Key('scene-slot-christmas_tree')),
        findsOneWidget,
      );
    },
  );

  test('SceneStateMapper sets pet_sleeping to download while an update is downloading', () {
    const SceneStateMapper mapper = SceneStateMapper();

    for (final DateTime date in <DateTime>[
      DateTime(2026, 11, 15, 12, 0),
      DateTime(2026, 12, 25, 12, 0),
      DateTime(2026, 12, 31, 23, 0),
    ]) {
      final SceneStateSnapshot downloading = mapper.derive(
        events: const <CachedEventEntry>[],
        localDeviceId: 'dev-a',
        isDownloadingUpdate: true,
        nowUtc: date.toUtc(),
        nowLocal: date,
      );
      expect(downloading.slotStates['pet_sleeping'], 'download');
    }
  });

  testWidgets(
    'HybridSceneCanvas renders pet_loading sprite and forehead spinner only in download state',
    (WidgetTester tester) async {
      final SceneManifest v1Manifest = parser.parseJson(
        File('content/packs/v1/manifest.json').readAsStringSync(),
      );

      Widget buildCanvas({
        required String petState,
        required bool reduceMotion,
      }) {
        return MaterialApp(
          theme: DeepSkyTheme.dark(),
          home: Scaffold(
            body: SizedBox(
              width: 360,
              child: HybridSceneCanvas(
                manifest: v1Manifest,
                packAssetRoot: 'content/packs/v1',
                reduceMotion: reduceMotion,
                slotStates: <String, String>{
                  'window': 'day',
                  'pet_sleeping': petState,
                },
              ),
            ),
          ),
        );
      }

      await tester.pumpWidget(
        buildCanvas(petState: 'sleeping', reduceMotion: false),
      );
      await tester.pump();
      expect(
        find.byKey(const Key('pet-download-forehead-spinner')),
        findsNothing,
      );

      await tester.pumpWidget(
        buildCanvas(petState: 'download', reduceMotion: false),
      );
      await tester.pump();
      final Finder spinnerFinder = find.byKey(
        const Key('pet-download-forehead-spinner'),
      );
      expect(spinnerFinder, findsOneWidget);
      expect(
        tester.widget<CircularProgressIndicator>(spinnerFinder).value,
        isNull,
      );

      final bool hasPetLoadingAsset = tester
          .widgetList<Image>(find.byType(Image))
          .any((Image img) {
            final ImageProvider provider = img.image;
            if (provider is ResizeImage &&
                provider.imageProvider is AssetImage) {
              return (provider.imageProvider as AssetImage).assetName.endsWith(
                'pet_loading.png',
              );
            }
            if (provider is AssetImage) {
              return provider.assetName.endsWith('pet_loading.png');
            }
            return false;
          });
      expect(hasPetLoadingAsset, isTrue);

      // Respects reduceMotion by freezing the spinner indicator.
      await tester.pumpWidget(
        buildCanvas(petState: 'download', reduceMotion: true),
      );
      await tester.pump();
      expect(
        tester.widget<CircularProgressIndicator>(spinnerFinder).value,
        isNotNull,
      );
    },
  );
}
