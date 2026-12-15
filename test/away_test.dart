import 'package:duel/core/session/away.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() => Away.set(false));

  testWidgets('a game timer due while away waits until the app is back', (tester) async {
    var fired = 0;
    GameTimer(const Duration(seconds: 1), () => fired++);
    Away.set(true);
    await tester.pump(const Duration(seconds: 5));
    expect(fired, 0);
    Away.set(false);
    expect(fired, 1);
    Away.set(true);
    Away.set(false);
    expect(fired, 1);
  });

  testWidgets('cancelled while waiting, it never fires', (tester) async {
    var fired = 0;
    final t = GameTimer(const Duration(seconds: 1), () => fired++);
    Away.set(true);
    await tester.pump(const Duration(seconds: 2));
    expect(t.isActive, isTrue);
    t.cancel();
    Away.set(false);
    expect(fired, 0);
    expect(t.isActive, isFalse);
  });

  testWidgets('cancelled while away, nothing is left listening for the app to come back', (tester) async {
    final before = Away.waiting;
    final timers = [for (var i = 0; i < 5; i++) GameTimer(const Duration(seconds: 1), () {})];
    Away.set(true);
    await tester.pump(const Duration(seconds: 2));
    expect(Away.waiting, before + 5);
    for (final t in timers) {
      t.cancel();
    }
    expect(Away.waiting, before);
    // One that fires when back lets go too.
    var fired = 0;
    GameTimer(const Duration(seconds: 1), () => fired++);
    await tester.pump(const Duration(seconds: 2));
    Away.set(false);
    expect(fired, 1);
    expect(Away.waiting, before);
  });

  testWidgets('a heartbeat skips its ticks while away', (tester) async {
    var ticks = 0;
    final t = awakeTimer(const Duration(seconds: 1), (_) => ticks++);
    await tester.pump(const Duration(seconds: 2));
    Away.set(true);
    await tester.pump(const Duration(seconds: 3));
    Away.set(false);
    await tester.pump(const Duration(seconds: 1));
    t.cancel();
    expect(ticks, 3);
  });
}
