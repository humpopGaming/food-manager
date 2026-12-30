import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/app_update_service.dart';

class _FakePlatform implements AppUpdatePlatform {
  AppUpdateCheck result = const AppUpdateCheck(available: false, flexibleAllowed: false, downloaded: false);
  Object? checkError;
  bool acceptDownload = true;
  Object? startError;
  int checks = 0;
  int starts = 0;
  int installs = 0;
  Completer<AppUpdateCheck>? pendingCheck;
  final StreamController<AppUpdateDownloadState> states = StreamController<AppUpdateDownloadState>.broadcast();

  @override
  Future<AppUpdateCheck> check() async {
    checks++;
    final Completer<AppUpdateCheck>? pending = pendingCheck;
    if (pending != null) return pending.future;
    final Object? error = checkError;
    if (error != null) throw error;
    return result;
  }

  @override
  Future<bool> startDownload() async {
    starts++;
    final Object? error = startError;
    if (error != null) throw error;
    return acceptDownload;
  }

  @override
  Stream<AppUpdateDownloadState> downloadStates() => states.stream;

  @override
  Future<void> install() async {
    installs++;
    final Object? error = installError;
    if (error != null) throw error;
  }

  Object? installError;
}

const AppUpdateCheck _available = AppUpdateCheck(available: true, flexibleAllowed: true, downloaded: false);

void main() {
  late _FakePlatform platform;
  late List<String> reported;
  late AppUpdateService service;

  setUp(() {
    platform = _FakePlatform();
    reported = <String>[];
    service = AppUpdateService(
      platform: platform,
      onError: (Object e, StackTrace? s, String ctx) => reported.add(ctx),
    );
  });

  tearDown(() => service.dispose());

  test('no update: nothing is downloaded and no bar is shown', () async {
    await service.checkForUpdate();
    expect(platform.starts, 0);
    expect(service.readyToInstall.value, isFalse);
  });

  test('an update starts downloading in the background, and the bar shows once it is downloaded', () async {
    platform.result = _available;
    await service.checkForUpdate();
    expect(platform.starts, 1);
    expect(service.readyToInstall.value, isFalse);

    platform.states.add(AppUpdateDownloadState.downloading);
    await pumpEventQueue();
    expect(service.readyToInstall.value, isFalse);

    platform.states.add(AppUpdateDownloadState.downloaded);
    await pumpEventQueue();
    expect(service.readyToInstall.value, isTrue);
  });

  test('a check while a download is under way does not start a second one', () async {
    platform.result = _available;
    await service.checkForUpdate();
    await service.checkForUpdate();
    expect(platform.starts, 1);
  });

  test('two checks at the same moment ask Play only once', () async {
    platform.pendingCheck = Completer<AppUpdateCheck>();
    final Future<void> first = service.checkForUpdate();
    final Future<void> second = service.checkForUpdate();
    platform.pendingCheck!.complete(const AppUpdateCheck(available: false, flexibleAllowed: false, downloaded: false));
    await Future.wait(<Future<void>>[first, second]);
    expect(platform.checks, 1);
  });

  test('an update downloaded on an earlier run shows the bar straight away', () async {
    platform.result = const AppUpdateCheck(available: true, flexibleAllowed: true, downloaded: true);
    await service.checkForUpdate();
    expect(service.readyToInstall.value, isTrue);
    expect(platform.starts, 0);
  });

  test('an update that cannot be done in the background is left to Play', () async {
    platform.result = const AppUpdateCheck(available: true, flexibleAllowed: false, downloaded: false);
    await service.checkForUpdate();
    expect(platform.starts, 0);
    expect(reported, isEmpty);
  });

  test('saying no to the update is not asked again until the app is next started', () async {
    platform.result = _available;
    platform.acceptDownload = false;
    await service.checkForUpdate();
    await service.checkForUpdate();
    expect(platform.starts, 1);
    expect(service.readyToInstall.value, isFalse);
    expect(reported, isEmpty);
  });

  test('a failed download is quietly tried again on the next check', () async {
    platform.result = _available;
    await service.checkForUpdate();
    platform.states.add(AppUpdateDownloadState.failed);
    await pumpEventQueue();
    expect(service.readyToInstall.value, isFalse);

    await service.checkForUpdate();
    expect(platform.starts, 2);
    expect(reported, isEmpty);
  });

  test('Restart installs the downloaded update', () async {
    platform.result = const AppUpdateCheck(available: true, flexibleAllowed: true, downloaded: true);
    await service.checkForUpdate();
    await service.installNow();
    expect(platform.installs, 1);
  });

  test('Later hides the bar, and the next check brings it back', () async {
    platform.result = const AppUpdateCheck(available: true, flexibleAllowed: true, downloaded: true);
    await service.checkForUpdate();
    service.later();
    expect(service.readyToInstall.value, isFalse);

    await service.checkForUpdate();
    expect(service.readyToInstall.value, isTrue);
  });

  group('failures never reach the user', () {
    for (final ({String name, Object error}) c in <({String name, Object error})>[
      (name: 'not installed from Play', error: const AppUpdateUnavailableException('-10')),
      (name: 'offline', error: const SocketException('no network')),
      (name: 'slow connection', error: TimeoutException('slow')),
      (name: 'connection dropped mid-response', error: const HttpException('closed')),
      (name: 'TLS handshake failure', error: const HandshakeException('dropped')),
    ]) {
      test('${c.name} is silent and not reported', () async {
        platform.checkError = c.error;
        await service.checkForUpdate();
        expect(service.readyToInstall.value, isFalse);
        expect(reported, isEmpty);
      });
    }

    test('an unexpected check failure is reported and the next check tries again', () async {
      platform.checkError = StateError('boom');
      await service.checkForUpdate();
      expect(reported, <String>['appUpdate.check']);

      platform.checkError = null;
      platform.result = _available;
      await service.checkForUpdate();
      expect(platform.starts, 1);
    });

    test('a failed install is reported and the bar comes back on the next check', () async {
      platform.result = const AppUpdateCheck(available: true, flexibleAllowed: true, downloaded: true);
      platform.installError = StateError('boom');
      await service.checkForUpdate();
      await service.installNow();
      expect(reported, <String>['appUpdate.install']);
    });

    test('an unexpected failure starting the download is reported', () async {
      platform.result = _available;
      platform.startError = StateError('boom');
      await service.checkForUpdate();
      expect(reported, <String>['appUpdate.download']);
      expect(service.readyToInstall.value, isFalse);
    });
  });

  test('debug and test builds never touch Play', () {
    expect(defaultAppUpdatePlatform(releaseMode: false), isA<NoAppUpdatePlatform>());
    expect(defaultAppUpdatePlatform(releaseMode: true), isA<PlayAppUpdatePlatform>());
  });

  test('a Play Store that cannot be bound is "unavailable", not a fault to report (#165)', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const MethodChannel channel = MethodChannel('de.ffuf.in_app_update/methods');
    final TestDefaultBinaryMessenger messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (MethodCall call) async {
      throw PlatformException(code: 'TASK_FAILURE', message: 'Failed to bind to the service.');
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final AppUpdateService play = AppUpdateService(
      platform: const PlayAppUpdatePlatform(),
      onError: (Object e, StackTrace? s, String ctx) => reported.add(ctx),
    );
    addTearDown(play.dispose);

    await expectLater(const PlayAppUpdatePlatform().check(), throwsA(isA<AppUpdateUnavailableException>()));
    await play.checkForUpdate();

    expect(reported, isEmpty);
  });
}
