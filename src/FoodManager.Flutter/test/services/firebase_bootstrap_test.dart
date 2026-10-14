import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:food_manager/services/firebase_bootstrap.dart';

const FirebaseOptions _fallback = FirebaseOptions(
  apiKey: 'key',
  appId: '1:123:android:abc',
  messagingSenderId: '123',
  projectId: 'proj',
);

void main() {
  group('initialiseFirebase', () {
    test('uses the default (resource) initialisation and never touches the fallback when it works', () async {
      int fallbackCalls = 0;

      await initialiseFirebase(
        initDefault: () async {},
        initWithOptions: (FirebaseOptions o) async => fallbackCalls++,
        fallback: _fallback,
      );

      expect(fallbackCalls, 0);
    });

    test('falls back to the baked-in options when the default initialisation fails, and says it did', () async {
      FirebaseOptions? used;
      Object? reported;

      await initialiseFirebase(
        initDefault: () async => throw StateError('no resources'),
        initWithOptions: (FirebaseOptions o) async => used = o,
        fallback: _fallback,
        onDefaultFailed: (Object e, StackTrace s) => reported = e,
      );

      expect(used, _fallback);
      expect(reported, isA<StateError>());
    });

    test('with no fallback configured, the default failure is rethrown unchanged (and left to the caller '
        'to report)', () async {
      Object? reported;

      await expectLater(
        initialiseFirebase(
          initDefault: () async => throw StateError('no resources'),
          initWithOptions: (FirebaseOptions o) async {},
          fallback: null,
          onDefaultFailed: (Object e, StackTrace s) => reported = e,
        ),
        throwsA(isA<StateError>()),
      );
      expect(reported, isNull);
    });

    test('when the fallback fails too, that failure is thrown (after reporting the first)', () async {
      Object? reported;

      await expectLater(
        initialiseFirebase(
          initDefault: () async => throw StateError('no resources'),
          initWithOptions: (FirebaseOptions o) async => throw ArgumentError('bad options'),
          fallback: _fallback,
          onDefaultFailed: (Object e, StackTrace s) => reported = e,
        ),
        throwsA(isA<ArgumentError>()),
      );
      expect(reported, isA<StateError>());
    });
  });

  group('firebaseFallbackOptions', () {
    test('is null unless every value was supplied', () {
      expect(firebaseFallbackOptions(apiKey: '', appId: '', messagingSenderId: '', projectId: ''), isNull);
      expect(firebaseFallbackOptions(apiKey: 'k', appId: 'a', messagingSenderId: '', projectId: 'p'), isNull);
    });

    test('is built from the supplied values', () {
      final FirebaseOptions? o =
          firebaseFallbackOptions(apiKey: 'k', appId: 'a', messagingSenderId: 's', projectId: 'p');

      expect(o?.apiKey, 'k');
      expect(o?.appId, 'a');
      expect(o?.messagingSenderId, 's');
      expect(o?.projectId, 'p');
    });
  });
}
