import 'package:ff/clock.dart';

class FakeClock implements Clock {
  DateTime current;
  FakeClock([DateTime? start]) : current = start ?? DateTime.utc(2026, 10, 1, 12);
  @override
  DateTime now() => current;
  void advance(Duration d) => current = current.add(d);
}
