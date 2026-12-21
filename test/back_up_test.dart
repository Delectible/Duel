import 'dart:async';

import 'package:duel/core/online/doing.dart';
import 'package:duel/core/session/places.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Back goes up, not just back: a jump (a banner, a notification, an
/// invite, a link) rebuilds the stack so back from where it lands goes to
/// that screen's parent, never back through the menus you were in; and it
/// never closes a game, a table or the party's helper.
void main() {
  late NavigatorState nav;

  Widget page(String name) => Scaffold(body: Center(child: Text(name)));

  Future<void> start(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            nav = Navigator.of(context);
            return page('Home');
          },
        ),
      ),
    );
  }

  Future<void> push(WidgetTester tester, Route<void> route) async {
    unawaited(nav.push(route));
    await tester.pumpAndSettle();
  }

  Route<void> menu(String name) => MaterialPageRoute<void>(builder: (_) => page(name));

  Future<void> jumpTo(WidgetTester tester, Place place, String name, {Set<Place> over = const {}}) async {
    unawaited(jump(nav, place, over: over, open: () => nav.push(placeRoute(place, (_) => page(name)))));
    await tester.pumpAndSettle();
  }

  /// The phone's back (or the browser's).
  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  /// The screens on the stack, bottom first.
  List<String> stack() => [
    for (final e in find.byType(Text, skipOffstage: false).evaluate()) (e.widget as Text).data!,
  ];

  testWidgets('after digging through menus, a jump lands over home and back goes home', (tester) async {
    await start(tester);
    await push(tester, menu('Profile'));
    await push(tester, placeRoute(Place.friends, (_) => page('Friends')));
    await jumpTo(tester, Place.party, 'Party');
    expect(stack(), ['Home', 'Party']);
    await back(tester);
    expect(stack(), ['Home']);
  });

  testWidgets('a jump to a screen that is open already goes back to it', (tester) async {
    await start(tester);
    await push(tester, placeRoute(Place.party, (_) => page('Party')));
    await push(tester, placeRoute(Place.friends, (_) => page('Friends')));
    // Invited someone from the party's Friends: back on the party.
    await jumpTo(tester, Place.party, 'Party again');
    expect(stack(), ['Home', 'Party']);
  });

  testWidgets('a helper lands on Tabletop if that is open, else on home', (tester) async {
    await start(tester);
    await push(tester, placeRoute(Place.tabletop, (_) => page('Tabletop')));
    await jumpTo(tester, Place.helper('dice'), 'Dice', over: {Place.tabletop});
    expect(stack(), ['Home', 'Tabletop', 'Dice']);
    await back(tester);
    expect(stack(), ['Home', 'Tabletop']);

    await back(tester);
    await push(tester, placeRoute(Place.party, (_) => page('Party')));
    await push(tester, menu('Settings'));
    await jumpTo(tester, Place.helper('dice'), 'Dice', over: {Place.tabletop});
    expect(stack(), ['Home', 'Dice']);
    await back(tester);
    expect(stack(), ['Home']);
  });

  testWidgets('a jump never closes a game or the party\'s helper: it opens over it', (tester) async {
    await start(tester);
    // A game against bots (its screen says so).
    await push(
      tester,
      MaterialPageRoute<void>(
        builder: (_) => DoingMark(
          doing: const DoingNow('bot', game: 'crazy8'),
          child: page('Game'),
        ),
      ),
    );
    await push(tester, menu('Menu'));
    await jumpTo(tester, Place.friends, 'Friends');
    expect(stack(), ['Home', 'Game', 'Friends']);
    await back(tester);
    expect(stack(), ['Home', 'Game']);

    // The party's helper (or a party game): kept.
    final helper = placeRoute(Place.helper('chips'), (_) => page('Chips'));
    Jump.keep(helper);
    await push(tester, helper);
    await jumpTo(tester, Place.party, 'Party');
    expect(stack(), ['Home', 'Game', 'Chips', 'Party']);
    await back(tester);
    expect(stack(), ['Home', 'Game', 'Chips']);
  });
}
