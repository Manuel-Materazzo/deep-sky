import 'package:deep_sky/domain/platform_capabilities.dart';
import 'package:deep_sky/domain/push_models.dart';
import 'package:deep_sky/domain/update/apk_update_models.dart';
import 'package:deep_sky/domain/widget/widget_projection.dart';
import 'package:deep_sky/platform/native_bridge.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel channel = MethodChannel(NativeBridge.channelName);
  const NativeBridge bridge = NativeBridge();

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('ping returns pong from native platform channel', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
          if (call.method == 'ping') {
            return 'pong';
          }
          return null;
        });

    expect(await bridge.ping(), 'pong');
  });

  test('getPlatformCapabilities maps native Android metadata', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
          if (call.method == 'getPlatformCapabilities') {
            return <String, Object>{
              'packageName': 'com.vectevo.deep_sky',
              'androidApiLevel': 35,
              'versionName': '1.0.0',
              'versionCode': 1,
              'supportsRequestInstallPackages': true,
            };
          }
          return null;
        });

    final PlatformCapabilities caps = await bridge.getPlatformCapabilities();
    expect(caps.packageName, 'com.vectevo.deep_sky');
    expect(caps.androidApiLevel, 35);
    expect(caps.versionName, '1.0.0');
    expect(caps.versionCode, 1);
    expect(caps.supportsRequestInstallPackages, isTrue);
  });

  test('throws PlatformException when native channel returns null', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async => null);

    expect(bridge.ping(), throwsA(isA<PlatformException>()));
  });

  test(
    'configureRuntimePush passes Firebase options and returns token',
    () async {
      MethodCall? captured;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
            captured = call;
            if (call.method == 'configureRuntimePush') {
              return 'fcm-runtime-token-123';
            }
            if (call.method == 'consumePendingPushToken') {
              return '';
            }
            if (call.method == 'requestNotificationPermission') {
              return true;
            }
            if (call.method == 'getPushStatus') {
              return <String, Object>{
                'configured': true,
                'firebaseInitialized': true,
                'projectId': 'deepsky-proto',
                'appId': '1:123:android:abc',
                'lastKnownToken': 'fcm-runtime-token-123',
                'pendingToken': '',
                'lastWakeupKey': 'wakeup.thinking_of_you',
                'lastWakeupEpochMs': 1763159000000,
                'receivedCount': 2,
                'hasNotificationPermission': true,
              };
            }
            return null;
          });

      const RuntimeFirebaseConfig config = RuntimeFirebaseConfig(
        enabled: true,
        projectId: 'deepsky-proto',
        apiKey: 'api-key',
        appId: '1:123:android:abc',
        senderId: '123',
      );

      final String token = await bridge.configureRuntimePush(config);
      expect(token, 'fcm-runtime-token-123');
      expect(captured?.arguments, <String, String>{
        'projectId': 'deepsky-proto',
        'apiKey': 'api-key',
        'appId': '1:123:android:abc',
        'senderId': '123',
      });

      final NativePushStatus status = await bridge.getPushStatus();
      expect(status.firebaseInitialized, isTrue);
      expect(status.receivedCount, 2);
      expect(status.lastWakeupKey, 'wakeup.thinking_of_you');

      expect(await bridge.consumePendingPushToken(), isNull);
      expect(await bridge.requestNotificationPermission(), isTrue);
    },
  );

  test(
    'installer bridge methods forward storage info and APK install path',
    () async {
      final List<MethodCall> calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
            calls.add(call);
            switch (call.method) {
              case 'canRequestPackageInstalls':
                return true;
              case 'getUpdateStorageInfo':
                return <String, Object>{
                  'stagingDir': '/data/user/0/com.vectevo.deep_sky/files/apk',
                  'availableBytes': 123456789,
                };
              case 'installVerifiedApk':
                return 'session_committed:9';
              default:
                return null;
            }
          });

      expect(await bridge.canRequestPackageInstalls(), isTrue);
      final UpdateStorageInfo storage = await bridge.getUpdateStorageInfo();
      expect(storage.availableBytes, 123456789);
      expect(
        await bridge.installVerifiedApk('/tmp/update.apk'),
        'session_committed:9',
      );
      expect(calls.last.arguments, <String, String>{
        'apkPath': '/tmp/update.apk',
      });
    },
  );

  test('shareText sends text and subject and handles missing plugin', () async {
    expect(
      await bridge.shareText(
        text: 'https://deepsky.vectevo.com/join#token=abc',
      ),
      isFalse,
    );

    MethodCall? captured;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
          captured = call;
          if (call.method == 'shareText') {
            return true;
          }
          return null;
        });

    final bool launched = await bridge.shareText(
      text: 'https://deepsky.vectevo.com/join#token=abc',
      subject: 'Deep Sky',
    );
    expect(launched, isTrue);
    expect(captured?.arguments, <String, Object?>{
      'text': 'https://deepsky.vectevo.com/join#token=abc',
      'subject': 'Deep Sky',
    });
  });

  test(
    'scanQrCode returns decoded payload and propagates permission error',
    () async {
      expect(await bridge.scanQrCode(), isNull);

      MethodCall? captured;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
            captured = call;
            if (call.method == 'scanQrCode') {
              return '  https://deepsky.vectevo.com/join#token=qr_99  ';
            }
            return null;
          });

      final String? scanned = await bridge.scanQrCode(
        title: 'Inquadra codice QR',
        hint: 'Inquadra il QR del partner',
        cancelLabel: 'Annulla',
      );
      expect(scanned, 'https://deepsky.vectevo.com/join#token=qr_99');
      expect(captured?.arguments, <String, Object?>{
        'title': 'Inquadra codice QR',
        'hint': 'Inquadra il QR del partner',
        'cancelLabel': 'Annulla',
      });

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
            throw PlatformException(
              code: 'camera_permission_denied',
              message: 'Denied',
            );
          });

      expect(
        bridge.scanQrCode(),
        throwsA(
          isA<PlatformException>().having(
            (PlatformException e) => e.code,
            'code',
            'camera_permission_denied',
          ),
        ),
      );
    },
  );

  test(
    'setSecureScreen and copySensitiveText forward arguments to native bridge',
    () async {
      final List<MethodCall> calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
            calls.add(call);
            if (call.method == 'copySensitiveText') {
              return true;
            }
            return null;
          });

      await bridge.setSecureScreen(true);
      await bridge.copySensitiveText(
        'twenty four secret words',
        clearAfterSeconds: 30,
      );
      await bridge.setSecureScreen(false);

      expect(calls.map((MethodCall c) => c.method).toList(), <String>[
        'setSecureScreen',
        'copySensitiveText',
        'setSecureScreen',
      ]);
      expect(calls[0].arguments, <String, Object?>{'enabled': true});
      expect(calls[1].arguments, <String, Object?>{
        'text': 'twenty four secret words',
        'clearAfterSeconds': 30,
      });
      expect(calls[2].arguments, <String, Object?>{'enabled': false});
    },
  );

  test('quiet hours, notification language, and notification tap route bridge methods work cleanly', () async {
    final List<MethodCall> calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
          calls.add(call);
          switch (call.method) {
            case 'getQuietHours':
              return <String, Object>{
                'enabled': true,
                'startMinutes': 1350,
                'endMinutes': 450,
              };
            case 'consumePendingNotificationRoute':
              return 'home';
            default:
              return null;
          }
        });

    await bridge.setQuietHours(
      enabled: true,
      startMinutes: 1350,
      endMinutes: 450,
    );
    final qh = await bridge.getQuietHours();
    expect(qh, isNotNull);
    expect(qh!.enabled, isTrue);
    expect(qh.startMinutes, 1350);
    expect(qh.endMinutes, 450);

    await bridge.setNotificationLanguage('en');
    expect(await bridge.consumePendingNotificationRoute(), 'home');

    String? tappedRoute;
    bridge.setNotificationTapListener((String route) {
      tappedRoute = route;
    });
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          NativeBridge.channelName,
          const StandardMethodCodec().encodeMethodCall(
            const MethodCall('onNotificationTap', 'home'),
          ),
          (_) {},
        );
    expect(tappedRoute, 'home');
    bridge.setNotificationTapListener(null);

    expect(calls.map((MethodCall c) => c.method).toList(), <String>[
      'setQuietHours',
      'getQuietHours',
      'setNotificationLanguage',
      'consumePendingNotificationRoute',
    ]);
    expect(calls[0].arguments, <String, Object?>{
      'enabled': true,
      'startMinutes': 1350,
      'endMinutes': 450,
    });
    expect(calls[2].arguments, <String, Object?>{'languageCode': 'en'});
  });

  test('widget and lock-screen wallpaper bridge methods forward args and degrade gracefully', () async {
    // MissingPluginException graceful defaults
    expect(await bridge.requestPinCountdownWidget(), isFalse);
    expect((await bridge.getWidgetCapabilities()).supported, isFalse);
    expect(await bridge.pickLockScreenBasePhoto(), isNull);
    expect(await bridge.loadLockScreenBasePhotoPreview(), isNull);
    expect(
      await bridge.applyLockScreenWallpaper(
        enabled: true,
        backdropMode: LockScreenBackdropMode.sky,
        verticalOffsetPercent: 58,
      ),
      isFalse,
    );
    expect(await bridge.clearLockScreenWallpaper(), isFalse);
    await bridge.clearWidgetData();

    final List<MethodCall> calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
          calls.add(call);
          switch (call.method) {
            case 'syncWidgetSnapshot':
              return true;
            case 'requestPinCountdownWidget':
              return true;
            case 'getWidgetCapabilities':
              return <String, Object>{
                'supported': true,
                'canPinAppWidget': true,
                'activeWidgetCount': 2,
                'supportsLockScreenWidgets': false,
                'supportsLockScreenWallpaper': true,
                'lockScreenWallpaperEnabled': true,
                'backdropMode': 'photo',
                'verticalOffsetPercent': 64,
                'horizontalOffsetPercent': 22,
                'cardShape': 'square',
                'scalePercent': 90,
                'canvasWidth': 1080,
                'canvasHeight': 2400,
                'hasLockScreenBasePhoto': true,
              };
            case 'pickLockScreenBasePhoto':
            case 'loadLockScreenBasePhotoPreview':
              return Uint8List.fromList(<int>[1, 2, 3]);
            case 'applyLockScreenWallpaper':
            case 'clearLockScreenWallpaper':
              return true;
            default:
              return null;
          }
        });

    const WidgetProjection projection = WidgetProjection(
      paired: true,
      languageCode: 'it',
      themeMode: 'dark',
      skyPeriod: 'night',
      discreetHomeWidgets: false,
      showFullDetailsOnLockScreen: false,
      updatedAtEpochMs: 1796749200000,
      countdown: CountdownWidgetSlot(
        countdownId: 'cd-1',
        emoji: '✨',
        title: 'Natale',
        targetAtEpochMs: 1797000000000,
      ),
    );
    expect(
      await bridge.syncWidgetSnapshot(
        projection,
        coverThumbnailBytes: Uint8List.fromList(<int>[9, 8]),
        fromBackground: true,
      ),
      isTrue,
    );
    expect(await bridge.requestPinCountdownWidget(), isTrue);
    expect(
      await bridge.requestPinCountdownWidget(
        variant: CountdownWidgetVariant.cardless,
      ),
      isTrue,
    );
    final WidgetCapabilities caps = await bridge.getWidgetCapabilities();
    expect(caps.supported, isTrue);
    expect(caps.activeWidgetCount, 2);
    expect(caps.backdropMode, LockScreenBackdropMode.photo);
    expect(caps.verticalOffsetPercent, 64);
    expect(caps.horizontalOffsetPercent, 22);
    expect(caps.cardShape, LockScreenCardShape.square);
    expect(caps.scalePercent, 90);
    expect(caps.canvasWidth, 1080);
    expect(caps.canvasHeight, 2400);
    expect(await bridge.pickLockScreenBasePhoto(), isNotNull);
    expect(await bridge.loadLockScreenBasePhotoPreview(), isNotNull);
    expect(
      await bridge.applyLockScreenWallpaper(
        enabled: true,
        backdropMode: LockScreenBackdropMode.photo,
        verticalOffsetPercent: 64,
        horizontalOffsetPercent: 22,
        cardShape: LockScreenCardShape.square,
        scalePercent: 90,
      ),
      isTrue,
    );
    expect(
      await bridge.clearLockScreenWallpaper(deleteBasePhoto: true),
      isTrue,
    );
    await bridge.clearWidgetData();

    expect(calls.map((MethodCall c) => c.method).toList(), <String>[
      'syncWidgetSnapshot',
      'requestPinCountdownWidget',
      'requestPinCountdownWidget',
      'getWidgetCapabilities',
      'pickLockScreenBasePhoto',
      'loadLockScreenBasePhotoPreview',
      'applyLockScreenWallpaper',
      'clearLockScreenWallpaper',
      'clearWidgetData',
    ]);
    expect(calls[1].arguments, <String, Object?>{'variant': 'card'});
    expect(calls[2].arguments, <String, Object?>{'variant': 'cardless'});
  });
}
