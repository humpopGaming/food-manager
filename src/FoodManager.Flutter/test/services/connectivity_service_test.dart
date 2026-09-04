import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/connectivity_service.dart';

class _FakeProbe implements ConnectivityProbe {
  _FakeProbe({this.online = true});

  bool online;
  bool throwOnCheck = false;
  final StreamController<bool> _controller = StreamController<bool>.broadcast();

  void emit(bool value) => _controller.add(value);

  @override
  Future<bool> isOnline() async {
    if (throwOnCheck) throw StateError('probe boom');
    return online;
  }

  @override
  Stream<bool> onChange() => _controller.stream;
}

Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  test('seeds isOffline from the initial probe', () async {
    final probe = _FakeProbe(online: false);
    final service = ConnectivityService(probe: probe);
    await _settle();
    expect(service.isOffline.value, isTrue);
    service.dispose();
  });

  test('a stream event flips isOffline and an offline→online transition fires onBackOnline once',
      () async {
    int backOnline = 0;
    final probe = _FakeProbe(online: false);
    final service = ConnectivityService(
      probe: probe,
      onBackOnline: () async => backOnline++,
    );
    await _settle();
    expect(service.isOffline.value, isTrue);

    probe.emit(true);
    await _settle();
    expect(service.isOffline.value, isFalse);
    expect(backOnline, 1);

    // Already online — another "online" event must not re-fire the callback.
    probe.emit(true);
    await _settle();
    expect(backOnline, 1);

    probe.emit(false);
    await _settle();
    expect(service.isOffline.value, isTrue);
    expect(backOnline, 1);

    service.dispose();
  });

  test('a throwing probe leaves isOffline false (fail open)', () async {
    final probe = _FakeProbe()..throwOnCheck = true;
    final service = ConnectivityService(probe: probe);
    await _settle();
    expect(service.isOffline.value, isFalse);
    service.dispose();
  });
}
