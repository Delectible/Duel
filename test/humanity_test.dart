import 'dart:async';

import 'package:duel/core/session/hand.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:duel/core/account/account.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Android says where a tap came from; no answer holds nothing up', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    addTearDown(Hand.reset);
    const device = MethodChannel('duel/device');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(device, null));
    var asked = 0;
    Future<String?> tap(Future<String?> Function() says) async {
      messenger.setMockMethodCallHandler(device, (call) {
        if (call.method == 'touch') asked++;
        return says();
      });
      Hand.down(const PointerDownEvent());
      await pumpEventQueue();
      return Hand.touch;
    }

    expect(await tap(() => Completer<String?>().future), isNull);
    expect(await tap(() => throw PlatformException(code: 'gone')), isNull);
    expect(await tap(() async => 'sent'), 'sent');
    expect(await tap(() async => 'hand'), 'hand');
    expect(await tap(() async => 'sent'), 'hand');
    expect(asked, 4);
    debugDefaultTargetPlatformOverride = null;
  });

  test('a hand on an iPhone: fingertips differ, a program taps the same every time', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    addTearDown(Hand.reset);
    void tap(double size) => Hand.down(PointerDownEvent(radiusMajor: size));
    for (var i = 0; i < 50; i++) {
      tap(20);
    }
    expect(Hand.touch, isNull);
    tap(20.8);
    tap(31.2);
    expect(Hand.touch, 'hand');
    debugDefaultTargetPlatformOverride = null;
  });

  final t = DateTime(2026, 12, 25, 12);

  /// Taps for [minutes] minutes.
  void play(Account a, int minutes, DateTime from) {
    for (var i = 0; i < minutes * 3; i++) {
      a.touched(from.add(Duration(seconds: i * 20)));
    }
  }

  test('a store robot tapping at random for five minutes is never sure to be a person', () {
    final a = Account(store: MemoryStore())..firstOpenToday(t);
    play(a, 5, t);
    a
      ..sound = false
      ..haptics = false
      ..theme = ThemeChoice.dark
      ..togglePin('gin')
      ..placeStake(10);
    for (var i = 0; i < 300; i++) {
      a.moved();
    }
    expect(a.human, inInclusiveRange(10, Humanity.sure - 10));
  });

  test('a person is: a quarter of an hour and a few games, or coming back', () {
    final a = Account(store: MemoryStore())..firstOpenToday(t);
    expect(a.human, 0);
    play(a, 15, t);
    for (var i = 0; i < 3; i++) {
      a.stats('gin').played++;
    }
    expect(a.human, Humanity.sure);

    final b = Account(store: MemoryStore())..firstOpenToday(t);
    play(b, 5, t);
    b.stats('gin').played++;
    expect(b.human, lessThan(Humanity.sure));
    b.firstOpenToday(t.add(const Duration(days: 1)));
    b.firstOpenToday(t.add(const Duration(days: 2)));
    expect(b.human, greaterThanOrEqualTo(Humanity.sure));
  });

  test('kept on the device, and not in the synced profile', () {
    final store = MemoryStore();
    final a = Account(store: store)..firstOpenToday(t);
    play(a, 12, t);
    a.firstOpenToday(t.add(const Duration(days: 1)));
    final was = a.human;
    expect(was, 50);
    expect(Account(store: store).human, was);
    expect('${a.profile()}', isNot(contains('human')));
  });
}
