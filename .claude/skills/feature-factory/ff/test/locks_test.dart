import 'dart:io';

import 'package:ff/locks.dart';
import 'package:test/test.dart';

import 'fakes/fake_clock.dart';

late Directory common;
late FakeClock clock;
Locks locks() => Locks(common.path, clock, const Duration(minutes: 120));

void main() {
  setUp(() {
    common = Directory.systemTemp.createTempSync('ff_locks_');
    clock = FakeClock();
  });
  tearDown(() => common.deleteSync(recursive: true));

  group('device-test lock', () {
    test('acquire creates the file under <common>/feature-factory', () {
      final r = locks().acquire(LockKind.device, issue: 42, sessionId: 's1');
      expect(r.acquired, isTrue);
      expect(File('${common.path}/feature-factory/device-test.lock.json').existsSync(), isTrue);
      final shown = locks().show(LockKind.device)!;
      expect(shown.issue, 42);
      expect(shown.since, clock.now());
    });

    test('a lock file from before 2026-10-02 (with branchOnDev) still reads', () {
      Directory('${common.path}/feature-factory').createSync(recursive: true);
      File('${common.path}/feature-factory/device-test.lock.json').writeAsStringSync(
          '{"issue":42,"sessionId":"s1","since":"2026-10-01T12:00:00.000Z","branchOnDev":"022-x"}');
      expect(locks().show(LockKind.device)!.issue, 42);
    });

    test('another issue cannot take it and sees the holder', () {
      locks().acquire(LockKind.device, issue: 42, sessionId: 's1');
      final r = locks().acquire(LockKind.device, issue: 43, sessionId: 's2');
      expect(r.acquired, isFalse);
      expect(r.holder!.issue, 42);
    });

    test('same issue re-acquiring is idempotent (resume after a new session)', () {
      locks().acquire(LockKind.device, issue: 42, sessionId: 's1');
      expect(locks().acquire(LockKind.device, issue: 42, sessionId: 's2').acquired, isTrue);
    });

    test('release only by the holder', () {
      locks().acquire(LockKind.device, issue: 42, sessionId: 's1');
      expect(locks().release(LockKind.device, issue: 43), isFalse);
      expect(locks().show(LockKind.device), isNotNull);
      expect(locks().release(LockKind.device, issue: 42), isTrue);
      expect(locks().show(LockKind.device), isNull);
    });

    test('old lock is reported stale but never auto-broken', () {
      locks().acquire(LockKind.device, issue: 42, sessionId: 's1');
      clock.advance(const Duration(minutes: 121));
      expect(locks().show(LockKind.device)!.stale, isTrue);
      final r = locks().acquire(LockKind.device, issue: 43, sessionId: 's2');
      expect(r.acquired, isFalse);
      expect(r.holder!.stale, isTrue);
    });

    test('forceBreak removes it and returns what was held', () {
      locks().acquire(LockKind.device, issue: 42, sessionId: 's1');
      final broken = locks().forceBreak(LockKind.device);
      expect(broken!.issue, 42);
      expect(locks().show(LockKind.device), isNull);
      expect(locks().forceBreak(LockKind.device), isNull);
    });
  });

  group('run lock (one session per issue)', () {
    test('same session re-acquires; another session is refused', () {
      expect(locks().acquire(LockKind.run, issue: 42, sessionId: 's1').acquired, isTrue);
      expect(locks().acquire(LockKind.run, issue: 42, sessionId: 's1').acquired, isTrue);
      final r = locks().acquire(LockKind.run, issue: 42, sessionId: 's2');
      expect(r.acquired, isFalse);
      expect(r.holder!.sessionId, 's1');
    });

    test('run locks are per issue', () {
      locks().acquire(LockKind.run, issue: 42, sessionId: 's1');
      expect(locks().acquire(LockKind.run, issue: 43, sessionId: 's2').acquired, isTrue);
      expect(File('${common.path}/feature-factory/run-43.lock.json').existsSync(), isTrue);
      expect(locks().runLocks().map((l) => l.issue), unorderedEquals([42, 43]));
    });

    test('release by session', () {
      locks().acquire(LockKind.run, issue: 42, sessionId: 's1');
      expect(locks().release(LockKind.run, issue: 42, sessionId: 's2'), isFalse);
      expect(locks().release(LockKind.run, issue: 42, sessionId: 's1'), isTrue);
    });
  });

  test('toJson carries holder fields and stale', () {
    locks().acquire(LockKind.device, issue: 42, sessionId: 's1');
    expect(locks().show(LockKind.device)!.toJson(), {
      'issue': 42,
      'sessionId': 's1',
      'since': '2026-10-01T12:00:00.000Z',
      'stale': false,
    });
  });
}
