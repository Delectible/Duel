import 'dart:async';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/features/settings/settings_screen.dart';
import 'package:duel/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'online/fake_server.dart';
import 'screens.dart';

/// Home under another screen isn't rebuilt for changes nobody can see
/// (it was, all ~400 widgets of it, on every move of an online game and
/// every tick of a slider); it catches up when it shows again.
void main() {
  testWidgets('a scope that is not live notes changes and tells its dependents once it is', (tester) async {
    final account = Account();
    var builds = 0;
    Widget app({required bool live}) => AccountScope(
      account: account,
      live: live,
      child: Builder(
        builder: (context) {
          builds++;
          return Text('${AccountScope.of(context).volume}', textDirection: TextDirection.ltr);
        },
      ),
    );
    await tester.pumpWidget(app(live: true));
    account.volume = 0.2;
    await tester.pump();
    expect(builds, 2);
    expect(find.text('0.2'), findsOneWidget);

    await tester.pumpWidget(app(live: false));
    final before = builds;
    account.volume = 0.3;
    account.volume = 0.4;
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(find.text('0.2'), findsOneWidget, reason: 'not told while quiet');

    await tester.pumpWidget(app(live: true));
    expect(find.text('0.4'), findsOneWidget, reason: 'caught up');
    expect(builds, lessThanOrEqualTo(before + 2));
    // Live again with nothing missed: nobody is rebuilt for it.
    await tester.pumpWidget(app(live: false));
    final quiet = builds;
    await tester.pumpWidget(app(live: true));
    expect(builds, lessThanOrEqualTo(quiet + 1));
  });

  testWidgets('home under Settings: a party or account change rebuilds a handful of widgets, not home', (
    tester,
  ) async {
    usePhone(tester, phones['pixel9pro']!);
    final server = FakeServer();
    final account = Account()..name = 'Luca';
    final party = PartyService(server.player('luca'), account: account);
    await tester.pumpWidget(
      DuelApp(
        account: account,
        setup: PlaySetup(party: party),
        party: party,
      ),
    );
    for (var i = 0; i < 30; i++) {
      unawaited(server.publish());
      await tester.pump(const Duration(milliseconds: 100));
    }

    var dirty = 0;
    debugOnRebuildDirtyWidget = (_, _) => dirty++;
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    Future<int> rebuiltBy(VoidCallback change) async {
      await tester.pump(const Duration(milliseconds: 500));
      dirty = 0;
      change();
      await tester.pump();
      return dirty;
    }

    // On show: home is live (this is what it costs to redraw it all).
    final shown = await rebuiltBy(party.notifyListeners);
    expect(shown, greaterThan(100));

    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    unawaited(nav.push(MaterialPageRoute<void>(builder: (_) => const SettingsScreen())));
    await tester.pumpAndSettle();
    expect(await rebuiltBy(party.notifyListeners), lessThan(40), reason: 'covered: only the watchers');

    final settings = await rebuiltBy(() => account.volume = 0.31);
    expect(settings, lessThan(shown + 200), reason: 'Settings itself, without home on top of it');

    // Back: home shows what changed meanwhile.
    account.name = 'Lucius';
    await tester.pump();
    nav.pop();
    await tester.pumpAndSettle();
    expect(find.textContaining('Lucius'), findsWidgets);
    // And is live again.
    expect(await rebuiltBy(party.notifyListeners), greaterThan(100));

    // Under a dialog it still shows, so it stays live.
    unawaited(
      showDialog<void>(
        context: nav.context,
        builder: (_) => const AlertDialog(title: Text('Hi')),
      ),
    );
    await tester.pumpAndSettle();
    expect(await rebuiltBy(party.notifyListeners), greaterThan(100));

    debugOnRebuildDirtyWidget = null;
    await tester.pumpWidget(const SizedBox());
    party.dispose();
  });
}
