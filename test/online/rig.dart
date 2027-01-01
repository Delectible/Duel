import 'package:duel/core/session/away.dart';
import 'dart:async';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/main.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../screens.dart';
import 'fake_server.dart';

/// One phone on screen, the rest by their services, all on one clock.
class Rig {
  Rig(this.t, {int seed = 6}) : srv = FakeServer(seed: seed) {
    usePhone(t, phones['pixel9pro']!);
    srv.ticking = () => _start.add(Duration(milliseconds: ms));
  }
  final WidgetTester t;
  final FakeServer srv;
  static final _start = DateTime.utc(2026, 10, 16, 12);
  int ms = 0;
  DateTime clock() => _start.add(Duration(milliseconds: ms));
  final parties = <String, PartyService>{};
  final accounts = <String, Account>{};

  PartyService person(String uid, {String? as}) {
    final a = Account()..name = uid;
    accounts[as ?? uid] = a;
    return parties[as ?? uid] = PartyService(srv.player(uid), account: a, clock: clock);
  }

  Future<void> wait([int total = 300, int step = 50]) async {
    for (var i = 0; i < total; i += step) {
      ms += step;
      unawaited(srv.publish());
      await t.pump(Duration(milliseconds: step));
    }
  }

  Future<T> run<T>(Future<T> Function() f) async {
    late T result;
    var done = false;
    Object? err;
    unawaited(
      f().then(
        (v) {
          result = v;
          done = true;
        },
        onError: (Object e) {
          err = e;
          done = true;
        },
      ),
    );
    for (var i = 0; i < 600 && !done; i++) {
      await wait(50);
    }
    expect(done, isTrue, reason: 'call never ended');
    if (err != null) throw err!;
    return result;
  }

  Future<void> app(String who) async {
    await t.pumpWidget(
      DuelApp(
        account: accounts[who]!,
        setup: PlaySetup(party: parties[who])..mode = PlayMode.friends,
        party: parties[who],
      ),
    );
    await wait(500);
  }

  /// A party of [who] (first hosts), [bots], on [screen]'s phone.
  Future<void> party(List<String> who, {String screen = 'sam', int bots = 0}) async {
    for (final w in who) {
      person(w);
    }
    await app(screen);
    expect(await run(parties[who.first]!.create), isNull);
    for (final w in who.skip(1)) {
      expect(await run(() => parties[w]!.join(parties[who.first]!.code!)), isNull);
    }
    if (bots > 0) {
      expect(
        await run(
          () => parties[who.first]!.setBots([
            for (var i = 0; i < bots; i++)
              PartyBot(name: 'Bot$i', look: Look.cap, difficulty: Difficulty.easy),
          ]),
        ),
        isNull,
      );
    }
    await wait(300);
  }

  Future<void> close() async {
    Absent.reset();
    await t.pumpWidget(const SizedBox());
    for (final p in parties.values) {
      p.dispose();
    }
    await wait(25000, 1000);
  }

  List<String> get buttons => [
    for (final e in find.byType(ToonButton).hitTestable().evaluate())
      if ((e.widget as ToonButton).onPressed != null)
        '${(e.widget as ToonButton).key ?? (e.widget as ToonButton).tooltip ?? '?'}',
  ];
}
