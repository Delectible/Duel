import 'package:duel/core/legal.dart';
import 'package:duel/core/online/features.dart';
import 'package:duel/features/home/update_gate.dart';
import 'package:duel/features/settings/settings_screen.dart';
import 'package:duel_server/duel_server.dart' as server show Features;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'comply_harness.dart';

/// The moderators' minimum and latest versions (1.13): below the minimum
/// the app stops at "Update Duel"; below the latest, a nudge once a day.
void main() {
  final opened = <Uri>[];
  setUp(() {
    opened.clear();
    Legal.launcher = (u) async {
      opened.add(u);
      return true;
    };
    Updates.version = '1.13.0';
    UpdateNudge.clock = () => DateTime(2026, 12, 22, 10);
  });
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('older: by number, not by letter', () {
    expect(Features.older('1.13.0', '2.0.0'), isTrue);
    expect(Features.older('1.9.5', '1.13.0'), isTrue);
    expect(Features.older('2.0.0', '2.0.0'), isFalse);
    expect(Features.older('2.0.1+88', '2.0'), isFalse);
    expect(Features.older('2.0.0', 'soon'), isFalse);
  });

  for (final look in Comply.looks) {
    testWidgets('below the minimum, ${look.$1}: Update Duel and nothing else; lifted, home again', (
      tester,
    ) async {
      Comply.use(tester, look);
      final c = Comply(tester);
      await c.open(dark: look.$3);
      expect(find.byKey(const Key('update screen')), findsNothing, reason: 'nothing set: nobody is stopped');
      await c.go(const SettingsScreen());
      // A moderator sets the minimum; the next hello brings it.
      await c.run(() => server.Features(c.srv.referee).setFeatures(minVersion: '2.0.0'));
      await c.run(() => c.luca.social.hello(force: true));
      await c.wait(600);
      expect(find.byKey(const Key('update screen')), findsOneWidget);
      expect(find.byType(SettingsScreen), findsNothing);
      expect(find.text('Pick a game'), findsNothing);
      await shot(tester, 'update_screen_${look.$1}');
      await tester.tap(find.byKey(const Key('update go')));
      await tester.pump();
      expect('${opened.single}', contains('play.google.com/store/apps/details?id=com.dingo.duel'));
      // It's remembered on the device: the next start stops there at once.
      expect(Updates.mustUpdate(Features.of(c.luca.party)), isTrue);
      expect(c.luca.account.deviceNote('features'), contains('2.0.0'));
      // The app updated (or the minimum lifted): home again.
      Updates.version = '2.0.0';
      await c.run(() => server.Features(c.srv.referee).setFeatures(latestVersion: '2.0.0'));
      await c.run(() => c.luca.social.hello(force: true));
      await c.wait(600);
      expect(find.byKey(const Key('update screen')), findsNothing);
      expect(find.text('Pick a game'), findsOneWidget);
      expect(find.byKey(const Key('update nudge')), findsNothing);
      await c.close();
    });
  }

  testWidgets('below the latest: a nudge on home, once a day, gone at a tap', (tester) async {
    usePhone(tester, phones['pixel9pro']!);
    final c = Comply(tester);
    await c.open();
    expect(find.byKey(const Key('update nudge')), findsNothing);
    await c.run(() => server.Features(c.srv.referee).setFeatures(latestVersion: '1.13.2'));
    await c.run(() => c.luca.social.hello(force: true));
    await c.wait(600);
    expect(find.byKey(const Key('update nudge')), findsOneWidget);
    expect(find.text('Pick a game'), findsOneWidget, reason: 'nothing is blocked');
    await shot(tester, 'update_nudge');
    await tester.tap(find.byKey(const Key('nudge later')));
    await c.wait(600);
    expect(find.byKey(const Key('update nudge')), findsNothing);
    // Not again today, whatever the referee says; tomorrow, once more.
    await c.run(() => c.luca.social.hello(force: true));
    await c.wait();
    expect(find.byKey(const Key('update nudge')), findsNothing);
    UpdateNudge.clock = () => DateTime(2026, 12, 23, 9);
    c.luca.account.setDeviceNote('poke', '1');
    await c.wait(600);
    expect(find.byKey(const Key('update nudge')), findsOneWidget);
    await tester.tap(find.byKey(const Key('nudge update')));
    await c.wait(600);
    expect(opened, hasLength(1));
    expect(find.byKey(const Key('update nudge')), findsNothing);
    await c.close();
  });

  test('the store for each device: TestFlight on an iPhone until there is an App Store id', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect('${Legal.storeUrl}', Legal.appStoreId.isEmpty ? 'itms-beta://' : contains('apps.apple.com'));
    expect(Legal.testFlight, isTrue, reason: '1.13 goes to testers');
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    expect('${Legal.storeUrl}', 'https://play.google.com/store/apps/details?id=com.dingo.duel');
    expect('${Legal.rateUrl}', contains('com.dingo.duel'));
    debugDefaultTargetPlatformOverride = null;
  });
}
