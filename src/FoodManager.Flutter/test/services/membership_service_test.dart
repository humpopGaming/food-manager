import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/connectivity_service.dart';
import 'package:food_manager/models/household_info.dart';
import 'package:food_manager/services/household_repository.dart';
import 'package:food_manager/services/membership_service.dart';

import '../test_support.dart';

class _FakeProbe implements ConnectivityProbe {
  _FakeProbe({required this.online});
  final bool online;

  @override
  Future<bool> isOnline() async => online;

  @override
  Stream<bool> onChange() => const Stream<bool>.empty();
}

ConnectivityProbe buildFakeProbe({required bool online}) => _FakeProbe(online: online);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(createTempDocumentsDir);

  Future<HttpServer> startServer(
    void Function(HttpRequest request) onRequest,
  ) async {
    final HttpServer server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen(onRequest);
    return server;
  }

  Future<T> withRealHttp<T>(Future<T> Function() body) async {
    final HttpOverrides? previous = HttpOverrides.current;
    HttpOverrides.global = null;
    try {
      return await body();
    } finally {
      HttpOverrides.global = previous;
    }
  }

  test('getMembers() returns the deserialized list on success', () async {
    final HouseholdRepository householdRepository = HouseholdRepository();
    final ConnectivityService connectivityService = ConnectivityService(probe: buildFakeProbe(online: true));

    final HouseholdInfo info = await householdRepository.read();
    String? receivedSecret;
    final HttpServer server = await startServer((HttpRequest request) async {
      receivedSecret = request.headers.value(deviceSecretHeader);
      request.response.statusCode = 200;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(<Map<String, dynamic>>[
        <String, dynamic>{'memberId': 'member-1', 'label': 'Mum', 'isOwner': true, 'isYou': false, 'joinedAt': '2026-08-01T09:00:00Z'},
        <String, dynamic>{'memberId': 'member-2', 'label': "Sam's phone", 'isOwner': false, 'isYou': true, 'joinedAt': '2026-09-05T14:22:00Z'},
      ]));
      await request.response.close();
    });

    final MembershipService service = MembershipService(
      householdRepository: householdRepository,
      connectivityService: connectivityService,
      baseUrl: 'http://127.0.0.1:${server.port}',
    );

    final List<MembershipInfo> members = await withRealHttp(() => service.getMembers('household-1'));

    expect(members, hasLength(2));
    expect(members[0].memberId, 'member-1');
    expect(members[0].isOwner, isTrue);
    expect(members[1].label, "Sam's phone");
    expect(members[1].isYou, isTrue);
    expect(receivedSecret, info.deviceSecret);

    await server.close(force: true);
  });

  test('removeMember() calls DELETE for the member id, proving the caller with its secret', () async {
    final HouseholdRepository householdRepository = HouseholdRepository();
    final ConnectivityService connectivityService = ConnectivityService(probe: buildFakeProbe(online: true));
    final HouseholdInfo info = await householdRepository.read();

    String? receivedMethod;
    Uri? receivedUri;
    String? receivedSecret;
    final HttpServer server = await startServer((HttpRequest request) async {
      receivedMethod = request.method;
      receivedUri = request.uri;
      receivedSecret = request.headers.value(deviceSecretHeader);
      request.response.statusCode = 204;
      await request.response.close();
    });

    final MembershipService service = MembershipService(
      householdRepository: householdRepository,
      connectivityService: connectivityService,
      baseUrl: 'http://127.0.0.1:${server.port}',
    );

    await withRealHttp(() => service.removeMember('household-1', 'member-2'));

    expect(receivedMethod, 'DELETE');
    expect(receivedUri!.path, '/households/household-1/members/member-2');
    expect(receivedUri!.queryParameters['callerDeviceId'], info.deviceId);
    expect(receivedSecret, info.deviceSecret);

    await server.close(force: true);
  });

  test('leave() calls DELETE on "me" with this device as the caller', () async {
    final HouseholdRepository householdRepository = HouseholdRepository();
    final ConnectivityService connectivityService = ConnectivityService(probe: buildFakeProbe(online: true));
    final HouseholdInfo info = await householdRepository.read();

    Uri? receivedUri;
    final HttpServer server = await startServer((HttpRequest request) async {
      receivedUri = request.uri;
      request.response.statusCode = 204;
      await request.response.close();
    });

    final MembershipService service = MembershipService(
      householdRepository: householdRepository,
      connectivityService: connectivityService,
      baseUrl: 'http://127.0.0.1:${server.port}',
    );

    await withRealHttp(() => service.leave('household-1'));

    expect(receivedUri!.path, '/households/household-1/members/me');
    expect(receivedUri!.queryParameters['callerDeviceId'], info.deviceId);

    await server.close(force: true);
  });

  test('removeMember() throws MembershipOfflineException instead of calling out while offline', () async {
    final HouseholdRepository householdRepository = HouseholdRepository();
    final ConnectivityService connectivityService = ConnectivityService(probe: buildFakeProbe(online: false));
    await Future<void>.delayed(Duration.zero); // let the initial probe result land

    bool serverHit = false;
    final HttpServer server = await startServer((HttpRequest request) async {
      serverHit = true;
      request.response.statusCode = 204;
      await request.response.close();
    });

    final MembershipService service = MembershipService(
      householdRepository: householdRepository,
      connectivityService: connectivityService,
      baseUrl: 'http://127.0.0.1:${server.port}',
    );

    await expectLater(service.removeMember('household-1', 'member-2'), throwsA(isA<MembershipOfflineException>()));
    expect(serverHit, isFalse);

    await server.close(force: true);
  });

  test('getMembers() falls back to the last-known-good cache while offline', () async {
    final HouseholdRepository householdRepository = HouseholdRepository();

    // First, go online and populate the cache.
    final HttpServer server = await startServer((HttpRequest request) async {
      request.response.statusCode = 200;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(<Map<String, dynamic>>[
        <String, dynamic>{'deviceId': 'owner-device', 'label': 'Mum', 'isOwner': true, 'joinedAt': '2026-08-01T09:00:00Z'},
      ]));
      await request.response.close();
    });
    final ConnectivityService onlineConnectivity = ConnectivityService(probe: buildFakeProbe(online: true));
    final MembershipService onlineService = MembershipService(
      householdRepository: householdRepository,
      connectivityService: onlineConnectivity,
      baseUrl: 'http://127.0.0.1:${server.port}',
    );
    await withRealHttp(() => onlineService.getMembers('household-1'));
    await server.close(force: true);

    // Now go offline — a fresh service instance (simulating app restart)
    // sharing the same on-disk cache should still return the cached members.
    final ConnectivityService offlineConnectivity = ConnectivityService(probe: buildFakeProbe(online: false));
    await Future<void>.delayed(Duration.zero);
    final MembershipService offlineService = MembershipService(
      householdRepository: householdRepository,
      connectivityService: offlineConnectivity,
      baseUrl: 'http://127.0.0.1:1', // unreachable — must not be hit
    );

    final List<MembershipInfo> cached = await offlineService.getMembers('household-1');

    expect(cached, hasLength(1));
    expect(cached.first.label, 'Mum');
  });

  test('getMembers() treats a 404 as the household being gone: nothing reported, cached members dropped (#130)',
      () async {
    final HouseholdRepository householdRepository = HouseholdRepository();
    final List<String> reported = <String>[];
    int status = 200;
    final HttpServer server = await startServer((HttpRequest request) async {
      request.response.statusCode = status;
      if (status == 200) {
        request.response.write(jsonEncode(<Map<String, dynamic>>[
          <String, dynamic>{'deviceId': 'owner-device', 'label': 'Mum', 'isOwner': true, 'joinedAt': '2026-08-01T09:00:00Z'},
        ]));
      }
      await request.response.close();
    });
    final MembershipService service = MembershipService(
      householdRepository: householdRepository,
      connectivityService: ConnectivityService(probe: buildFakeProbe(online: true)),
      baseUrl: 'http://127.0.0.1:${server.port}',
      onError: (Object e, StackTrace? s, String context) => reported.add('$context: $e'),
    );

    await withRealHttp(() => service.getMembers('household-1'));
    await withRealHttp(() => service.getMembers('household-2'));
    status = 404;
    final List<MembershipInfo> gone = await withRealHttp(() => service.getMembers('household-1'));
    await server.close(force: true);

    expect(gone, isEmpty);
    expect(reported, isEmpty);

    // Offline later: the gone household has no stale members; the other keeps its cache.
    final MembershipService offline = MembershipService(
      householdRepository: householdRepository,
      connectivityService: ConnectivityService(probe: buildFakeProbe(online: false)),
      baseUrl: 'http://127.0.0.1:1',
    );
    await Future<void>.delayed(Duration.zero);
    expect(await offline.getMembers('household-1'), isEmpty);
    expect(await offline.getMembers('household-2'), hasLength(1));
  });

  for (final (String name, Future<void> Function(MembershipService) call) in <(String, Future<void> Function(MembershipService))>[
    ('removeMember()', (MembershipService s) => s.removeMember('household-1', 'member-2')),
    ('leave()', (MembershipService s) => s.leave('household-1')),
  ]) {
    test('$name treats a 404 as already gone: it completes and the cached members are dropped (#152)', () async {
      final HouseholdRepository householdRepository = HouseholdRepository();
      int status = 200;
      final HttpServer server = await startServer((HttpRequest request) async {
        request.response.statusCode = status;
        if (status == 200) {
          request.response.write(jsonEncode(<Map<String, dynamic>>[
            <String, dynamic>{'memberId': 'member-2', 'label': 'Sam', 'isOwner': false, 'joinedAt': '2026-08-01T09:00:00Z'},
          ]));
        }
        await request.response.close();
      });
      final MembershipService service = MembershipService(
        householdRepository: householdRepository,
        connectivityService: ConnectivityService(probe: buildFakeProbe(online: true)),
        baseUrl: 'http://127.0.0.1:${server.port}',
      );
      await withRealHttp(() => service.getMembers('household-1'));
      status = 404;

      await withRealHttp(() => call(service));
      await server.close(force: true);

      final MembershipService offline = MembershipService(
        householdRepository: householdRepository,
        connectivityService: ConnectivityService(probe: buildFakeProbe(online: false)),
        baseUrl: 'http://127.0.0.1:1',
      );
      await Future<void>.delayed(Duration.zero);
      expect(await offline.getMembers('household-1'), isEmpty);
    });
  }

  test('removeMember() still throws on any other failure', () async {
    final HttpServer server = await startServer((HttpRequest request) async {
      request.response.statusCode = 500;
      await request.response.close();
    });
    final MembershipService service = MembershipService(
      householdRepository: HouseholdRepository(),
      connectivityService: ConnectivityService(probe: buildFakeProbe(online: true)),
      baseUrl: 'http://127.0.0.1:${server.port}',
    );

    await expectLater(withRealHttp(() => service.removeMember('household-1', 'member-2')),
        throwsA(isA<MembershipRequestException>()));
    await server.close(force: true);
  });

  test('MembershipRequestException names its status so a report says what failed', () {
    expect(MembershipRequestException(statusCode: 403, body: '').toString(), contains('403'));
  });

  for (final int status in <int>[403, 500]) {
    test('getMembers() reports a $status with its status and still serves the cached members', () async {
      final HouseholdRepository householdRepository = HouseholdRepository();
      final List<String> reported = <String>[];
      final HttpServer server = await startServer((HttpRequest request) async {
        request.response.statusCode = status;
        await request.response.close();
      });
      final MembershipService service = MembershipService(
        householdRepository: householdRepository,
        connectivityService: ConnectivityService(probe: buildFakeProbe(online: true)),
        baseUrl: 'http://127.0.0.1:${server.port}',
        onError: (Object e, StackTrace? s, String context) => reported.add('$context: $e'),
      );

      final List<MembershipInfo> members = await withRealHttp(() => service.getMembers('household-1'));
      await server.close(force: true);

      expect(members, isEmpty);
      expect(reported, hasLength(1));
      expect(reported.single, contains('membership.get_members'));
      expect(reported.single, contains('$status'));
    });
  }
}
