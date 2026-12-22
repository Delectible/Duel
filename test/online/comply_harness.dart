import 'dart:async';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/features/home/home_screen.dart';
import 'package:duel/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'fake_server.dart';
import 'social_fakes.dart';

/// Luca's app on screen against the real referee in memory, with other
/// phones driven by their services: the harness for the release's safety
/// screens (delete my data, blocking, the first-run step, the update gate).
class Comply {
  Comply(this.t);

  final WidgetTester t;
  late FakeServer srv;
  late Phone luca;
  final others = <Phone>[];

  /// The four windows every new screen is looked at in.
  static const looks = <(String, Size, bool, bool)>[
    ('light', Size(412, 915), false, false),
    ('dark', Size(412, 915), true, false),
    ('small_land', Size(740, 360), false, false),
    ('desktop', Size(1366, 768), false, true),
  ];

  static void use(WidgetTester tester, (String, Size, bool, bool) look) =>
      look.$4 ? useDesktop(tester, look.$2) : usePhone(tester, look.$2);

  static FakeServer server() => socialServer();

  /// A phone that hasn't started anything (plain unit tests).
  static Future<Phone> quietPhone(FakeServer srv, String name) async =>
      Phone(srv, account: Account()..name = name);

  Future<void> wait([int ms = 300]) async {
    for (var i = 0; i < 4; i++) {
      unawaited(srv.publish());
      await t.pump(Duration(milliseconds: ms ~/ 4));
    }
  }

  Future<T> run<T>(Future<T> Function() f) async {
    late T result;
    var done = false;
    unawaited(
      f().then((v) {
        result = v;
        done = true;
      }),
    );
    for (var i = 0; i < 200 && !done; i++) {
      unawaited(srv.publish());
      await t.pump(const Duration(milliseconds: 20));
    }
    expect(done, isTrue);
    return result;
  }

  /// A phone online and said hello. [uid]: another device of that player.
  Future<Phone> phone(String name, {String? uid, Account? account}) async {
    final p = Phone(srv, uid: uid, account: account ?? (Account()..name = name));
    p.social.start();
    await run(() => p.social.hello(force: true));
    if (!identical(account, luca.account)) others.add(p);
    return p;
  }

  /// Luca's app, online, as the real app runs (a player with no name gets
  /// the first-run screens). [welcome]: a first open (no name yet).
  /// [stepped]: the step before the name (18 or over) is behind them.
  Future<void> open({
    bool dark = false,
    bool welcome = false,
    bool stepped = true,
    FakeServer? server,
  }) async {
    srv = server ?? socialServer();
    final account = Account()..theme = dark ? ThemeChoice.dark : ThemeChoice.light;
    if (!welcome) account.name = 'Luca';
    if (stepped) account.setDeviceNote('age', 'yes');
    luca = Phone(srv, account: account);
    luca.social.start();
    if (!welcome) await run(() => luca.social.hello(force: true));
    await t.pumpWidget(
      DuelApp(
        account: account,
        setup: PlaySetup(party: luca.party),
        party: luca.party,
        welcome: true,
      ),
    );
    await wait();
  }

  Future<void> go(Widget screen) async {
    unawaited(
      Navigator.of(t.element(find.byType(HomeScreen))).push(MaterialPageRoute<void>(builder: (_) => screen)),
    );
    await wait(600);
  }

  /// Scrolls the page on top to [f]: lists build their rows as they come
  /// into view, and a page on its side has two columns.
  Future<void> see(Finder f) async {
    if (f.evaluate().isNotEmpty) return;
    final lists = find.byType(ListView);
    for (var i = lists.evaluate().length - 1; i >= 0 && f.evaluate().isEmpty; i--) {
      for (var n = 0; n < 40 && f.evaluate().isEmpty; n++) {
        await t.drag(lists.at(i), const Offset(0, -220), warnIfMissed: false);
        await t.pump(const Duration(milliseconds: 50));
      }
    }
  }

  /// Scrolls to [f], then taps it.
  Future<void> tap(Finder f) async {
    await see(f);
    await t.ensureVisible(f);
    await wait(100);
    await t.tap(f);
    await wait(500);
  }

  Future<void> close() async {
    await t.pumpWidget(const SizedBox());
    luca.dispose();
    for (final p in others) {
      p.dispose();
    }
    await t.pump(const Duration(seconds: 1));
  }

  /// Every stored document that names [uid] (but the deletion marker).
  List<String> naming(String uid) => [
    for (final e in srv.store.docs.entries)
      if (!e.key.startsWith('deleted/') && (e.key.contains(uid) || '${e.value}'.contains(uid))) e.key,
  ];
}
