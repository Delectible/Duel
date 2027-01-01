import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:duel/core/account/account.dart';
import 'package:duel/core/online/online_link.dart';
import 'package:duel/core/online/party.dart';
import 'package:duel/core/session/away.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel_server/duel_server.dart' as ref;
import 'package:duel/features/tabletop/scorer/scorer_controller.dart';
import 'package:duel/games/blitz/ui/blitz_controller.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/scoreboard/scoreboard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'rig.dart';

void say(String s) => stdout.writeln(s);

/// An evening: the rig, the others playing by themselves, and eyes.
class Eve extends Rig {
  Eve(super.t, {super.seed, this.screen = 'sam'}) {
    srv.lagAll = const Duration(milliseconds: 150);
    srv.listenLagAll = const Duration(milliseconds: 300);
  }
  final String screen;
  final rng = Random(5);

  /// Everyone has a phone of their own to put away.
  final gone = <String, ValueNotifier<bool>>{};
  @override
  PartyService person(String uid, {String? as}) {
    final a = Account()..name = uid;
    accounts[as ?? uid] = a;
    final g = gone[as ?? uid] = ValueNotifier(false);
    return parties[as ?? uid] = uid == screen
        ? PartyService(srv.player(uid), account: a, clock: clock)
        : PartyService(srv.player(uid), account: a, clock: clock, away: g, absent: ValueNotifier(false));
  }

  PartyService get me => parties[screen]!;
  final idle = <String>{}; // people who don't move
  final _next = <String, int>{};
  final _open = <String, Object?>{};
  final faults = <String>[];
  var monkey = false;
  final _force = false;
  int _tap = 0;

  Map<String, Object?>? get doc {
    final id = me.match?['id'] ?? parties.values.map((p) => p.match?['id']).whereType<String>().firstOrNull;
    return id == null ? null : srv.store.docs['matches/$id'];
  }

  Map<String, Object?>? moveFor(PartyService p) {
    final m = p.match;
    if (m == null || m['status'] != 'live' || m['paused'] != null || !p.inGame) return null;
    final game = ref.onlineGames[m['game']]!;
    if (game is ref.ClockedGame) return null;
    final once = const {'gops', 'hearts', 'mahjong', 'bs', 'spades', 'bank'}.contains(m['game']);
    if (!once && !p.waitingOnYou) return null;
    final s = srv.store.docs['secrets/${m['id']}'];
    if (s == null) return null;
    final state = (s['state']! as Map).cast<String, Object?>();
    final seat = p.seat;
    try {
      if (game.result(state) != null) return null;
      if (m['game'] == 'bank' && rng.nextInt(3) == 0) {
        final g = ref.BankOnline.replay(state);
        if (g.canBank(seat)) return {'k': 'bank', 'at': g.rolls, 'round': g.round};
      }
      if (game.turn(state) != seat && !once) return null;
      if (m['game'] == 'spades' && state['order'] == null && state['wants'] != null) {
        return {'kind': 'partner', 'want': -1};
      }
      final mv = game.botMove(state, seat, const {'difficulty': 'easy', 'look': 'cap'}, rng);
      game.play(state, seat, {...mv}..remove('auto'));
      return {...mv}..remove('auto');
    } on Object catch (_) {
      return null;
    }
  }

  void others() {
    for (final e in parties.entries) {
      if (e.key == screen) continue;
      // Their own screens open the game as home does, and close with it.
      final pm = e.value.match;
      if (e.value.inGame || e.value.watching) {
        if (_open[e.key] != pm!['id']) {
          if (_open[e.key] != null) e.value.hidden(e.key);
          _open[e.key] = pm['id'];
          e.value.showing(e.key, '${pm['game']}');
        }
      } else if (e.value.match == null && _open.remove(e.key) != null) {
        e.value.hidden(e.key);
      }
      if (idle.contains(e.key) || srv.cut.contains(e.key)) continue;
      if (ms < (_next[e.key] ?? 0) || e.value.busy) continue;
      final mv = moveFor(e.value);
      if (mv == null) continue;
      _next[e.key] = ms + 900 + rng.nextInt(1200);
      unawaited(e.value.move(mv));
    }
  }

  bool get mine {
    final m = me.match;
    if (m == null) return false;
    return me.waitingOnYou ||
        find.text("I'm here").evaluate().isNotEmpty ||
        m['turn'] == null ||
        const {'gops', 'hearts', 'mahjong', 'bs', 'spades', 'bank', 'holdem', 'tourney'}.contains(m['game']);
  }

  @override
  Future<void> wait([int total = 300, int step = 100]) async {
    for (var i = 0; i < total; i += step) {
      others();
      if ((_force || monkey && mine) && ms >= _tap) {
        _tap = ms + 500;
        await poke();
      }
      await super.wait(step, step);
      Object? e;
      while ((e = t.takeException()) != null) {
        final line = 'EXCEPTION ${'$e'.split('\n').take(4).join(' | ')}';
        if (!faults.contains(line)) {
          faults.add(line);
          say('!!! $line');
        }
      }
    }
  }

  static final _no = RegExp(
    'leave|guide|menu|back|rules|settings|end|emote|sound|help|info|recap|stand|rejoin|home|over|rematch|speed|log|how',
    caseSensitive: false,
  );

  /// A tap at something that can be tapped, as a player trying to play.
  Future<void> poke() async {
    final spots = <(String, Offset)>[];
    void add(Element e, String name) {
      final box = e.renderObject;
      if (box is! RenderBox || !box.hasSize) return;
      final c = box.localToGlobal(box.size.center(Offset.zero));
      spots.add((name, c));
    }

    for (final e in find.byType(ToonButton).hitTestable().evaluate()) {
      final w = e.widget as ToonButton;
      if (w.onPressed == null) continue;
      final n = label(e);
      if (!_no.hasMatch(n)) add(e, n);
    }
    final only = spots.length;
    for (final e in find.byType(GestureDetector).hitTestable().evaluate()) {
      final w = e.widget as GestureDetector;
      if (w.onTap == null && w.onTapUp == null && w.onTapDown == null) continue;
      final n = label(e);
      final c = (e.renderObject! as RenderBox).localToGlobal(Offset.zero);
      if (c.dy < 90 || _no.hasMatch(n)) continue;
      if (parties.keys.any((p) => n.contains(p)) && !(has('Tap a player') && n.contains('Ask'))) continue;
      add(e, n);
    }
    for (final e
        in find
            .byWidgetPredicate((w) => '${w.runtimeType}' == 'CardView' || '${w.runtimeType}'.contains('Tile'))
            .evaluate()) {
      final box = e.renderObject;
      if (box is! RenderBox || !box.hasSize || !box.attached) continue;
      final c = box.localToGlobal(Offset(min(10, box.size.width / 2), box.size.height / 2));
      if (c.dy < 420 || c.dy > 905 || c.dx < 0 || c.dx > 410) continue;
      spots.add(('${e.widget.runtimeType}', c));
    }
    if (spots.isEmpty || sheet) {
      await t.tapAt(const Offset(200, 60));
      return;
    }
    if (spots.take(only).where((s) => RegExp("Skip|Got it|I'm here").hasMatch(s.$1)).firstOrNull
        case final s?) {
      return t.tapAt(s.$2);
    }
    if (has('Tap a player')) {
      final asks = spots.where((s) => s.$1.contains('Ask')).toList();
      if (asks.isNotEmpty) return t.tapAt(asks[rng.nextInt(asks.length)].$2);
    }
    final s = only > 0 && rng.nextInt(3) == 0 ? spots[rng.nextInt(only)] : spots[rng.nextInt(spots.length)];
    if (Platform.environment['POKES'] != null) say('   poke ${s.$1} @${s.$2}');
    await t.tapAt(s.$2);
  }

  bool get sheet => find.byType(BottomSheet).evaluate().isNotEmpty;

  String label(Element e) {
    final w = e.widget;
    final texts = <String>[];
    void walk(Element c) {
      final x = c.widget;
      if (x is Text) texts.add(x.data ?? x.textSpan?.toPlainText() ?? '');
      if (texts.length < 3) c.visitChildren(walk);
    }

    e.visitChildren(walk);
    return [
      if (w.key case final ValueKey<Object?> k) '[${k.value}]',
      if (w is ToonButton && w.tooltip != null) '<${w.tooltip}>',
      texts.join(' '),
    ].join();
  }

  Set<String> get texts {
    final out = <String>{};
    for (final e in find.byType(Text).hitTestable().evaluate()) {
      final w = e.widget as Text;
      final s = (w.data ?? w.textSpan?.toPlainText() ?? '').trim();
      if (s.length > 1) out.add(s);
    }
    return out;
  }

  List<String> get live => [
    for (final e in find.byType(ToonButton).hitTestable().evaluate())
      if ((e.widget as ToonButton).onPressed != null) label(e),
  ];

  void look(String what) {
    final m = doc;
    say('\n=== $what  (t=${ms ~/ 1000}s)');
    say('  TEXT ${texts.join(' | ')}');
    say(
      '  BTN  ${live.where((b) => !b.contains('Music and') && !b.contains('How to play') && !b.contains('[profile]')).join('  ')}',
    );
    say(
      '  REF  ${m?['game']} ${m?['status']} v${m?['version']} turn=${m?['turn']} seats=${m?['seats']} left=${m?['left']} away=${(m?['standIns'] as Map?)?.keys} paused=${m?['paused'] != null} res=${m?['result']}',
    );
    if (Platform.environment['PIPS'] != null) {
      say(
        '  PIPS app ${{for (final e in accounts.entries) e.key: e.value.balance}} ref ${{for (final e in accounts.entries) e.key: srv.store.docs['wallets/${e.key}']?['balance']}}',
      );
    }
    for (final e in accounts.entries) {
      final b = srv.store.docs['wallets/${e.key}']?['balance'];
      if (b != null && b != e.value.balance) say('  ??? pips of ${e.key}: ${e.value.balance} vs $b');
    }
  }

  bool has(Pattern p) => texts.any((s) => s.contains(p));

  Future<bool> tap(Object what, {int after = 1200, bool must = true}) async {
    final f = switch (what) {
      final Finder f => f,
      final String k when find.byKey(Key(k)).evaluate().isNotEmpty => find.byKey(Key(k)),
      final String k when find.byTooltip(k).evaluate().isNotEmpty => find.byTooltip(k),
      _ => find.text('$what'),
    };
    if (f.evaluate().isEmpty) {
      say('  (no $what)');
      if (must) {
        look('MISSING $what');
        fail('no $what on screen');
      }
      return false;
    }
    if (f.hitTestable().evaluate().isEmpty) {
      await t.ensureVisible(f.first);
      await wait(300);
    }
    if (f.hitTestable().evaluate().isEmpty) {
      look('COVERED $what');
      if (must) fail('$what is covered');
      return false;
    }
    await t.tap(f.hitTestable().first);
    await wait(after);
    return true;
  }

  /// Finds [name]'s tile on home and opens its preview.
  Future<void> pick(String name) async {
    for (var i = 0; i < 30 && find.text(name).hitTestable().evaluate().isEmpty; i++) {
      await t.drag(find.byType(Scrollable).hitTestable().last, Offset(0, i < 15 ? -250 : 250));
      await wait(300);
    }
    await t.tap(find.text(name).hitTestable().first);
    await wait(1200);
  }

  void say2(String s) => say('  ## $s');

  Future<void> over(String what) async {
    final from = ms;
    while (ms - from < 120000 && find.byKey(const Key('over leave')).hitTestable().evaluate().isEmpty) {
      if (sheet) await t.tapAt(const Offset(200, 60));
      await wait(1000);
    }
    look('$what over after ${(ms - from) ~/ 1000}s');
  }

  /// Plays (with random taps) until the game's over, [most] seconds at most.
  Future<bool> play(int most, {String? until}) async {
    monkey = true;
    final id = me.match?['id'];
    var v = -1, since = ms;
    for (var i = 0; i < most * 2; i++) {
      await wait(500, 125);
      final m = srv.store.docs['matches/$id'];
      if (m == null || m['status'] != 'live') break;
      if (Platform.environment['EACH'] case final x? when i % (int.parse(x) * 2) == 0) {
        say(
          '  ..${ms ~/ 1000}s v${m['version']} seen v${me.match?['version']} turn ${m['turn']} away ${m['standIns']}: ${texts.take(14).join(' | ')}',
        );
      }
      if (m['version'] != v) {
        v = m['version']! as int;
        since = ms;
      } else if (ms - since > 75000) {
        faults.add('STUCK ${m['game']} v$v for 75 s');
        look('STUCK');
        break;
      }
    }
    monkey = false;
    return srv.store.docs['matches/$id']?['status'] != 'live';
  }
}

void main() {
  tearDown(() => Away.set(false));

  // --- ---------------------------------------------------------------

  for (final g in ['crazy8', 'gofish', 'blitz', 'spades', 'bs', 'liars', 'farkle', 'sunk']) {
    testWidgets('$g: your time ran out once, the table goes on', (t) async {
      final e = Eve(t);
      await e.party(['luca', 'sam', if (g != 'sunk') 'kit', if (g == 'spades') 'max']);
      final luca = e.parties['luca']!;
      expect(await e.run(() => luca.start(g, stake: 10)), isNull);
      if (g == 'spades') {
        await e.wait(4000);
        await e.tap('partner any');
        await e.wait(6000);
      }
      // You look at your cards (a tap on the table now and then), too long.
      var at = -1, missed = false;
      for (var i = 0; i < 300 && !missed; i++) {
        if (i % 20 == 0) await t.tapAt(const Offset(200, 60));
        await e.wait(500);
        final m = e.doc!;
        if (e.ms < 14000 && g == 'spades') continue; // (partners, the deal)
        if (m['turn'] == e.me.seat && at < 0) at = m['version']! as int;
        missed = at >= 0 && (m['version']! as int) > at;
      }
      expect(missed, isTrue);
      expect(find.text("I'm here"), findsNothing);
      e.idle.addAll(['luca', 'kit', 'max']); // nothing new comes in
      await e.wait(10000);
      e.look('10 s after the referee played for me');
      final behind = OnlineLink.open.single.moves.length - OnlineLink.open.single.cursor;
      await e.close();
      expect(behind, 0, reason: 'still shows your turn from before');
    });
  }

  testWidgets('cash: sitting out, Cash out says what you get back', (t) async {
    final e = Eve(t);
    e.person('sam').account.bonus('test', 5000);
    await e.app('sam');
    await e.wait(2000);
    await e.tap('bar bots');
    await e.pick('Poker Lounge');
    await e.tap(find.text('Cash Games'));
    await e.tap(find.textContaining('Kitchen Table'));
    await e.tap(find.text('Sit here'));
    await e.tap('buy in go');
    await e.wait(4000);
    expect(e.me.account.balance, 4100);
    await e.tap('fold');
    await e.tap('sit out');
    for (var i = 0; i < 90 && !e.has('Next hand'); i++) {
      await e.wait(1000);
    }
    await e.wait(20000);
    await e.tap('leave');
    e.look('cash out?');
    final lie = e.has(RegExp('^0 chips'));
    await e.tap('cash out');
    await e.wait(5000);
    final back = e.me.account.balance;
    await e.close();
    expect((lie, back), (false, 5100));
  });

  for (final mode in ['vote', 'first']) {
    testWidgets('a party where it is "$mode": home does not say the host picks', (t) async {
      final e = Eve(t);
      await e.party(['luca', 'sam', 'kit']);
      await e.run(() => e.parties['luca']!.setMode(mode));
      await e.wait(1000);
      e.look(mode);
      final lie = e.has('luca picks the game');
      await e.close();
      expect(lie, isFalse);
    });
  }

  testWidgets('a tied vote: the coin toss it promises is shown, or at least said', (t) async {
    final e = Eve(t);
    await e.party(['luca', 'sam', 'kit']);
    final luca = e.parties['luca']!, kit = e.parties['kit']!;
    await e.run(() => luca.setMode('vote'));
    await e.wait(1000);
    await e.pick('Crazy Eights');
    await e.tap('play');
    await e.run(() => luca.vote('gofish'));
    unawaited(kit.vote('blitz'));
    var told = false;
    for (var i = 0; i < 80; i++) {
      await e.wait(100);
      // (It takes no taps, so it isn't among what can be hit.)
      told |= find.textContaining('A tie: the coin chose').evaluate().isNotEmpty;
    }
    final tossed = luca.lastVote?['tossed'], game = luca.match?['game'];
    e.look('after');
    await e.close();
    expect((tossed, game != null), (true, true));
    expect(told, isTrue);
  });

  testWidgets('you left and the bot in your seat won: not your win tonight', (t) async {
    for (var seed = 1; seed < 12; seed++) {
      final e = Eve(t, seed: seed);
      await e.party(['luca', 'sam', 'kit']);
      final luca = e.parties['luca']!;
      await e.run(() => luca.start('crazy8', stake: 10));
      await e.wait(3000);
      await e.tap('Leave game');
      await e.tap('leave');
      await e.wait(1500);
      await e.run(() => luca.decide('bot'));
      for (var i = 0; i < 400 && e.doc!['status'] == 'live'; i++) {
        await e.wait(1000);
      }
      await e.wait(1500);
      final won = (e.doc!['result']! as Map)['winner'] == (e.doc!['seats']! as List).indexOf('sam');
      if (won) e.look('seed $seed');
      final lie = e.has('You 1');
      await e.close();
      if (!won) continue;
      expect(lie, isFalse);
      return;
    }
    fail('the bot never won');
  });

  testWidgets('spades with four friends: no bots to play against', (t) async {
    final e = Eve(t);
    await e.party(['luca', 'sam', 'kit', 'max']);
    await e.run(() => e.parties['luca']!.start('spades'));
    await e.wait(4000);
    await e.tap('partner any');
    await e.wait(8000);
    e.look('spades');
    final lie = e.has('vs 2 bots');
    await e.close();
    expect(lie, isFalse);
  });

  testWidgets('blitz: picked a card up, your time ran out on it: no longer in your hand, nor picked up', (
    t,
  ) async {
    final e = Eve(t);
    await e.party(['luca', 'sam', 'kit']);
    expect(await e.run(() => e.parties['luca']!.start('blitz')), isNull);
    await e.wait(2000);
    final link = OnlineLink(e.me);
    final c = BlitzController(bots: 2, difficulty: Difficulty.easy, link: link);
    String? ghost;
    for (var i = 0; i < 1500 && ghost == null && !c.game.isOver; i++) {
      final hand = c.hand;
      if (c.yourTurn && c.selected == null && hand.isNotEmpty) c.select(hand[i % hand.length]);
      await e.wait(500);
      final s = c.selected;
      if (s != null && !c.hand.contains(s)) {
        // Your next turn: what does the table say?
        for (var k = 0; k < 200 && !c.yourTurn && !c.game.isOver; k++) {
          await e.wait(500);
        }
        if (c.yourTurn && c.selected != null) {
          ghost = '$s: ${c.commentary()} mustDiscard ${c.mustDiscard} hand ${c.hand}';
        }
      }
    }
    c.dispose();
    link.dispose();
    await e.close();
    expect(ghost, isNull);
  });

  testWidgets('score counter: two taps without a line, neither arrives, neither shows', (t) async {
    final r = Rig(t);
    await r.party(['luca', 'sam']);
    final luca = r.parties['luca']!;
    expect(await r.run(() => luca.helperCall(kind: 'scorer')), isNull);
    await r.wait(1500);
    final c = ScorerController.shared(account: r.accounts['luca']!, party: luca, seat: true);
    await r.wait(1500);
    final me = c.me!;
    r.srv.cut.add('luca');
    unawaited(c.score(me, 1));
    await r.wait(300);
    unawaited(c.score(c.me!, 5));
    await r.wait(40000, 250);
    final offline = c.board.score(me.id);
    r.srv.cut.clear();
    await r.wait(20000, 250);
    final shown = c.board.score(me.id);
    final real = ScoreBoard.fromJson(
      r.srv.store.docs['boards/${luca.partyId}']!['board']! as Map,
    ).score(me.id);
    c.dispose();
    await r.close();
    expect((offline, shown, real), (0, 0, 0));
  });
}
