import 'dart:async';
import '../../../core/session/away.dart';
import 'dart:math';

import '../../../core/session/auto_skip.dart';
import 'package:flutter/foundation.dart';

import 'package:duel_engine/cards.dart';
import 'package:duel_engine/difficulty.dart';
import '../../../core/theme/toon.dart';
import 'package:duel_engine/poker/bot.dart';
import 'package:duel_engine/poker/cash.dart';
import 'package:duel_engine/poker/hand_eval.dart';
import 'package:duel_engine/poker/odds.dart';
import 'package:duel_engine/poker/poker_hand.dart';
import 'package:duel_engine/poker/reads.dart';
import 'package:duel_engine/poker/show_off.dart';
import 'package:duel_engine/poker/sit_and_go.dart';
import 'package:duel_engine/poker/story.dart';
import 'package:duel_engine/poker/tournament.dart';
import '../../../core/account/achievements.dart';
import '../../../core/avatars/faces.dart';
import '../../../core/online/blocks.dart';
import '../../../core/online/cash_service.dart';
import '../../../core/online/party.dart';
import '../../../core/online/table_beat.dart';
import '../../../core/recap/rating.dart';
import '../../../core/recap/recap.dart';
import '../../../core/table/left_table.dart';
import '../../../core/table/table_bits.dart' show readMs;
import '../poker_notes.dart';
import 'final_table.dart';
import 'lounge_games.dart';
import 'rivals.dart';
import 'table_talk.dart';
import '../../../core/sound/sound.dart';

part 'online_poker.dart';
part 'cash_controller.dart';
part 'online_cash.dart';
part 'tournament_controller.dart';
part 'live_table.dart';

enum TablePhase {
  /// Your deal: shuffle the deck, then tap Deal.
  shuffle,

  /// Cards going out (new hand or new street).
  dealing,

  /// Someone is deciding.
  acting,

  /// Bets sliding into the pot.
  collecting,

  /// Pots flying to the winners.
  payout,

  /// Your tournament is over (won or busted).
  finished,
}

/// Runs a Sit & Go against bots for the table screen: deals, paces the
/// bots, waits for you, settles hands. Seat 0 is you.
String _ordinal(int n) => switch (n) {
  1 => '1st',
  2 => '2nd',
  3 => '3rd',
  _ => '${n}th',
};

class PokerController extends ChangeNotifier {
  PokerController({
    required int bots,
    required this.difficulty,
    Random? rng,
    this.pace = 1,
    this.you = const Persona.you(),
    this.resultTimeout,
    this.rival,
    this.rivalRecord = (theirs: 0, yours: 0),
    this.bountySeat,
    this.boss,
    this.rivalMemory,
    this.finale = false,
    this.finaleRecord = (theirs: 0, yours: 0),
    ReadMemory Function(String name)? memoryOf,
    Map<String, Object?>? saved,
    PokerVariant variant = PokerVariant.holdem,
  }) : _rng = rng ?? Random(),
       assert(bots >= 1 && bots <= 5),
       assert(!finale || bots == Boss.ladder.length) {
    _resumed = saved != null;
    // Saved when bosses still sat beside you: it moves across.
    if (saved != null && boss != null && saved['rivalSeat'] != rivalSeat) saved = _moveBoss(saved);
    _bossMemory = memoryOf;
    personas = [you, ...Persona.bots(bots, _rng)];
    // The Final Table: every boss, up the ladder from seat 1.
    if (finale) {
      for (var i = 1; i < personas.length; i++) {
        personas[i] = FinalTable.at(i).rival.persona;
      }
    }
    // A rival takes its seat (its own name, face and way of playing).
    if (rival case final r?) {
      personas[rivalSeat] = r.persona;
      for (var i = 1; i < personas.length; i++) {
        if (i != rivalSeat && personas[i].name == r.name) personas[i] = Persona.bots(1, Random(i)).single;
      }
    }
    // A game picked up again: the same table.
    if (saved != null) {
      final names = (saved['names']! as List).cast<String>();
      final faces = saved['faces']! as List;
      final looks = (saved['looks']! as List).cast<String>();
      for (var i = 1; i < personas.length && i < names.length; i++) {
        if ((i == rivalSeat && rival != null) || finale) continue;
        personas[i] = Persona(
          name: names[i],
          look: Look.values.asNameMap()[looks[i]] ?? Look.cap,
          avatar: Avatar.fromJson((faces[i] as Map).cast<String, dynamic>()),
        );
      }
    }
    game = SitAndGo(
      names: [for (final p in personas) p.name],
      config: SitAndGoConfig.forPlayers(bots + 1),
      rng: _rng,
      variant: PokerVariant.values.asNameMap()[saved?['game']] ?? variant,
    );
    // Each bot plays its own hidden way (no two alike): you work it out.
    // (A boss's company is quiet: the boss is the show.)
    final deck = [
      for (final s in boss == null ? BotStyle.values : Boss.company)
        if (boss == null || s != rival!.style) s,
    ]..shuffle(_rng);
    _styles = [for (var i = 0; i <= bots; i++) i == 0 ? null : deck[(i - 1) % deck.length]];
    if (rival case final r?) _styles[rivalSeat] = r.style;
    if (finale) {
      for (var i = 1; i < _styles.length; i++) {
        _styles[i] = FinalTable.at(i).rival.style;
      }
    }
    if (saved != null) {
      final styles = (saved['styles']! as List).cast<String?>();
      // A rival or boss has its own style.
      for (var i = finale ? _styles.length : 1; i < _styles.length && i < styles.length; i++) {
        if (i == rivalSeat && rival != null) continue;
        _styles[i] = BotStyle.values.asNameMap()[styles[i]] ?? _styles[i];
      }
      final stacks = (saved['stacks']! as List).cast<int>();
      final places = (saved['places']! as List).cast<int?>();
      for (final p in game.players) {
        p.stack = stacks[p.seat];
        p.place = places[p.seat];
      }
      game.buttonSeat = saved['button']! as int;
      game.handsPlayed = saved['hands']! as int;
      handNumber = game.handsPlayed;
      _shownLevel = game.level;
    }
    // The Final Table: the bosses brought more chips than you.
    if (finale && saved == null) {
      for (final p in game.players.skip(1)) {
        p.stack = FinalTable.bossStack;
      }
    }
    if (boss case final b? when saved == null) {
      for (final p in game.players.skip(1)) {
        p.stack = p.seat == rivalSeat ? b.stack : b.companyStack;
      }
    }
    reads = TableReads(personas.length);
    final b = boss;
    _bots = [
      for (final (i, s) in _styles.indexed)
        s == null
            ? null
            : finale
            // A boss at the Final Table: sharper than at its own.
            ? FinalTable.bot(FinalTable.at(i), _rng, memoryOf?.call(FinalTable.at(i).name))
            : i == rivalSeat && b != null
            // The boss: its habit, its level, and what it remembers of you.
            ? PokerBot(
                style: s,
                difficulty: b.difficulty,
                rng: _rng,
                quirk: b.quirk,
                quirkStrength: b.quirkStrength,
                memory: rivalMemory,
                memoryWeight: b.memoryWeight,
              )
            : PokerBot(
                style: s,
                // A rival plays at the table's level, and remembers you.
                difficulty: difficulty,
                rng: _rng,
                memory: i == rivalSeat ? rivalMemory : null,
                memoryWeight: i == rivalSeat ? rivalMemoryWeight(difficulty) : 0,
              ),
    ];
  }

  /// The Boss Tables: the boss (as [rival]), across from you.
  final Boss? boss;

  /// Where the rival sits: beside you; a boss across the table.
  int get rivalSeat => boss == null ? 1 : Boss.seat;

  /// A boss's game saved with it in seat 1: seats 1 and [Boss.seat] change
  /// places.
  static Map<String, Object?> _moveBoss(Map<String, Object?> saved) {
    final button = saved['button'];
    return {
      for (final e in saved.entries)
        e.key: switch (e.value) {
          final List<Object?> l when l.length > Boss.seat => [
            for (var i = 0; i < l.length; i++) l[i == 1 ? Boss.seat : (i == Boss.seat ? 1 : i)],
          ],
          _ => e.value,
        },
      'button': button == 1 ? Boss.seat : (button == Boss.seat ? 1 : button),
    };
  }

  /// Hold'em or five-card draw.
  PokerVariant get variant => game.variant;
  bool get isDraw => variant == PokerVariant.draw;

  /// The Final Table: all five bosses, seats 1 to 5 ([FinalTable]).
  final bool finale;

  /// How the Final Table has gone for you before (bosses' wins, yours).
  final ({int theirs, int yours}) finaleRecord;

  /// Picked up again from a save.
  var _resumed = false;

  /// The boss in [seat], if there is one.
  Boss? bossAt(int seat) => finale
      ? (seat >= 1 && seat <= Boss.ladder.length ? FinalTable.at(seat) : null)
      : (seat == rivalSeat ? boss : null);

  /// You won the Final Table (last one standing).
  bool get wonFinale => finale && yourPlace == 1;

  /// What the rival (or boss) remembers of you from past games.
  final ReadMemory? rivalMemory;

  /// Called after every hand, between hands (the screen saves the game).
  VoidCallback? afterHand;

  // --- What the table has noted, kept with a game to pick up again ------------

  /// Whose read each seat of [reads] is (tables where people come and go).
  late final List<String> _readsOf = [for (final p in personas) p.name];

  /// Reads of players who aren't at the table now, by name.
  final _awayReads = <String, PlayerReads>{};

  /// [name] sits in [seat]: their read so far, or a fresh one.
  void _sitReads(int seat, String name) {
    final was = _readsOf[seat];
    if (was == name) return;
    if (was.isNotEmpty) _awayReads[was] = reads.players[seat];
    reads.players[seat] = _awayReads.remove(name) ?? PlayerReads();
    _readsOf[seat] = name;
  }

  /// Lines a rival or boss opened with lately (never the same again soon).
  final _openers = <String>[];

  /// Everything the table has seen so far (reads, the last hands, your
  /// decisions, the story), to go with a saved game.
  Map<String, Object?> notes() => {
    'names': [for (final p in personas) p.name],
    'reads': [for (final p in reads.players) p.toJson()],
    'history': [for (final h in reads.history) h.toJson()],
    if (_openers.isNotEmpty) 'said': [..._openers],
    if (_offline) ...{
      'decisions': [for (final d in decisions) d.toJson()],
      'events': [for (final e in events) e.toJson()],
      if (_lowBlinds.isFinite) 'low': _lowBlinds,
      if (_comebackNoted) 'comeback': true,
    },
  };

  /// Carries on from [notes] (before [start]): everyone who's still here
  /// keeps their read, whichever seat they're in now.
  void takeNotes(Map<String, Object?>? j) {
    if (j == null) return;
    try {
      final names = (j['names']! as List).cast<String>();
      final seen = [for (final r in j['reads']! as List) PlayerReads.fromJson(r)];
      final hands = [
        for (final h in j['history']! as List) HandRecord.fromJson((h as Map).cast<Object?, Object?>()),
      ];
      final told = [for (final e in (j['events'] as List?) ?? const []) ?StoryEvent.fromJson(e)];
      final chose = [for (final d in (j['decisions'] as List?) ?? const []) YourDecision.fromJson(d)];
      reads.players[0] = seen[0];
      for (var i = 1; i < names.length; i++) {
        if (names[i].isNotEmpty) _awayReads[names[i]] = seen[i];
      }
      for (var l = 1; l < personas.length; l++) {
        if (_awayReads.remove(personas[l].name) case final r?) reads.players[l] = r;
      }
      // (The history goes by seat: only hands whose players still sit there.)
      bool here(int s) => s == 0 || (s < names.length && s < personas.length && names[s] == personas[s].name);
      reads.history.insertAll(0, hands.where((h) => h.holes.keys.every(here)));
      events.insertAll(0, told);
      decisions.insertAll(0, chose);
      _openers.addAll(((j['said'] as List?) ?? const []).cast<String>());
      if (j['low'] case final num low) _lowBlinds = low.toDouble();
      _comebackNoted = j['comeback'] == true;
    } on Object {
      // Notes that can't be read: the game goes on without them.
    }
  }

  /// One of [lines], not one of the last few it opened with.
  String _opener(List<String> lines) {
    final fresh = [
      for (final l in lines)
        if (!_openers.contains(l)) l,
    ];
    final from = fresh.isEmpty ? lines : fresh;
    // (Not the table's own dice: they shuffle the cards.)
    final line = from[Random().nextInt(from.length)];
    _openers.add(line);
    if (_openers.length > 4) _openers.removeAt(0);
    return line;
  }

  /// A notice for the next hand ("Final table!"), unless the blinds go up.
  String? _nextBanner;

  /// The game as it stands between hands, to pick it up again (bot games;
  /// see the constructor's `saved`).
  Map<String, Object?> snapshot() => {
    'names': [for (final p in personas) p.name],
    'faces': [for (final p in personas) p.avatar.toJson()],
    'looks': [for (final p in personas) p.look.name],
    'styles': [for (final s in _styles) s?.name],
    'stacks': [for (final p in game.players) p.stack],
    'places': [for (final p in game.players) p.place],
    'button': game.buttonSeat,
    'hands': game.handsPlayed,
    if (isDraw) 'game': variant.name,
    if (boss != null) 'rivalSeat': rivalSeat,
  };

  /// The game's name in the top bar.
  String get title => finale
      ? FinalTable.name
      : boss == null
      ? variant.label
      : 'vs ${boss!.name}';

  /// How many started (the game-over card: "of 6 players").
  int get fieldSize => personas.length;

  /// A table set up elsewhere (online: the server's seats, you at 0).
  PokerController._seated({
    required this.difficulty,
    required this.you,
    required List<Persona> seats,
    required int button,
    this.pace = 1,
    this.resultTimeout,
    PokerVariant variant = PokerVariant.holdem,
  }) : _rng = Random(),
       boss = null,
       finale = false,
       finaleRecord = (theirs: 0, yours: 0),
       rivalMemory = null {
    personas = seats;
    game = SitAndGo(
      names: [for (final p in personas) p.name],
      config: SitAndGoConfig.forPlayers(seats.length),
      rng: _rng,
      button: button,
      variant: variant,
    );
    _bots = List.filled(seats.length, null);
    _styles = List.filled(seats.length, null);
    reads = TableReads(seats.length);
    rival = null;
    rivalRecord = (theirs: 0, yours: 0);
    bountySeat = null;
  }

  /// A table set up from a cash table ([CashController]).
  PokerController._cash({
    required this.difficulty,
    required this.you,
    required List<Persona> seats,
    required SitAndGo table,
    required List<BotStyle?> styles,
    required Random rng,
    this.pace = 1,
    this.resultTimeout,
    // ignore: prefer_initializing_formals
  }) : _rng = rng,
       boss = null,
       finale = false,
       finaleRecord = (theirs: 0, yours: 0),
       rivalMemory = null {
    personas = seats;
    game = table;
    reads = TableReads(seats.length);
    _styles = styles;
    _bots = [
      for (final s in styles) s == null ? null : PokerBot(style: s, difficulty: difficulty, rng: _rng),
    ];
    // The Kitchen Table's house rule, said as you sit down.
    if (table.toPlay > 0) _nextBanner = 'No blinds: ${chips(table.toPlay)} to play';
    rival = null;
    rivalRecord = (theirs: 0, yours: 0);
    bountySeat = null;
  }

  /// A cash table (no places, chips in and out).
  bool get isCash => false;

  /// Is [seat] (local) a bot? Online the people aren't.
  bool isBotSeat(int seat) => seat != 0;

  /// Online: people (and the host's bots) rather than your bots.
  bool get online => false;

  /// Watching a table you're not at (a tournament's other tables): seat 0
  /// is another player, drawn like the rest.
  bool get spectating => false;

  GameRecap? _recap;

  /// The finished game for the notebook (who you played and how they
  /// played; the leaderboard): everyone at your table, in finishing order.
  /// Made once; null while it's going.
  GameRecap? get recap {
    if (isCash) return null;
    final lineup = this.lineup;
    if (lineup.isEmpty || !lineup.any((p) => p.you)) return null;
    return _recap ??= () {
      final seatOf = {for (final p in game.players) personas[p.seat]: p.seat};
      return GameRecap(
        gameId: 'holdem',
        title: variant.label,
        difficulty: online ? null : difficulty,
        online: online,
        notes: const PokerNotes(),
        weight: pokerWeight(fieldSize),
        field: _beyond,
        players: [
          for (final p in lineup)
            if (seatOf[p.who] case final seat?)
              RecapPlayer(
                who: p.who,
                place: p.place,
                line: _ordinal(p.place),
                traits: {
                  ...pokerTraits(reads.players[seat], draw: isDraw),
                  if (p.you) ..._yourTraits(p.place),
                },
                you: p.you,
                bot: isBotSeat(seat),
                level: p.you || online ? null : levelOf(seat),
              ),
        ],
      );
    }();
  }

  /// How well the bot in [seat] plays (a boss: its own level; null: a
  /// person, or a bot of the party's).
  Difficulty? levelOf(int seat) => !isBotSeat(seat)
      ? null
      : finale
      ? FinalTable.level
      : bossAt(seat)?.difficulty ?? difficulty;

  /// What you did this game, for the mastery tasks: counted from what the
  /// table wrote down (so a game picked up again has it all).
  Traits _yourTraits(int place) => {
    'knockouts': [
      for (final e in events)
        if (e is KnockOut && e.by == 0) e,
    ].length,
    'bluffs': reads.players[0].bluffWins,
    'riverCalls': [
      for (final d in decisions)
        if (d.street == Street.river && d.action == ActionLabel.call && d.showdown && d.net > 0) d,
    ].length,
    'riverFolds': [
      for (final d in decisions)
        if (d.street == Street.river && d.action == ActionLabel.fold && d.wouldHaveWon == false) d,
    ].length,
    if (boss case final b? when beatRival) ...{'bossBeat': 1, 'bossRung': b.rung + (b.late ? 6 : 1)},
    if (finale && place == 1) 'finale': 1,
    if (place == 1 && _lowBlinds <= 8) 'fromLow': 1,
    // How many were in it (your table can be down to two by the end).
    'field': fieldSize,
    ..._gameTraits(place),
  };

  /// More of them from the kind of game (tournaments).
  Traits _gameTraits(int place) => const {};

  /// Players of the same game who weren't at your table at the end
  /// (tournaments): your rank counts them too.
  List<({double rating, double score})> get _beyond => const [];

  /// Everything's from memory: at Extra Hard the table gives no odds, no
  /// reads and no past hands, until your game is over. (Your bots only, and
  /// a level you picked: a boss's table keeps its help.)
  bool get fromMemory =>
      !online &&
      !spectating &&
      boss == null &&
      !finale &&
      difficulty == Difficulty.extraHard &&
      yourPlace == null;

  /// A hand of yours at a cash table is done ([won]: big blinds, less than
  /// none if it cost you; [table]: what the others there are worth), for
  /// your rank. [id]: which hand online, where one can be shown twice.
  void Function(double won, double table, String? id)? onCashHand;

  void _cashHand(int chips, {String? id}) {
    final theirs = [
      for (final p in game.players)
        if (p.seat != 0 && !p.empty)
          isBotSeat(p.seat)
              ? Ratings.bot('holdem', difficulty).toDouble()
              : (personas[p.seat].avatar.ranks['holdem'] ?? Ratings.start).toDouble(),
    ];
    if (theirs.isEmpty) return;
    onCashHand?.call(chips / game.blinds.$2, theirs.fold(0.0, (a, b) => a + b) / theirs.length, id);
  }

  /// Which hand this is, online.
  String? get _handId => null;

  /// Getting up in the middle of a hand: what you put in stays in the pot,
  /// and in the reckoning.
  void leaving() {
    final p = handPlayer(0);
    if (isCash && p != null && hand?.result == null) _cashHand(p.stack - p.startStack, id: _handId);
  }

  /// Between two hands (cash tables: comings and goings, top-ups).
  void _betweenHands() {}

  /// Out of chips: your game's over (cash tables: buy back in or leave).
  bool get _youBusted => game.players[0].stack == 0;

  // --- Bot games: rival, bounty, the story, achievements -----------------------

  /// The rival (bot games, in [rivalSeat]), and the record so far.
  late final Rival? rival;
  late final ({int theirs, int yours}) rivalRecord;

  /// The bot with a price on its head (bot games).
  late final int? bountySeat;

  /// Who knocked the bounty bot out (0: you).
  int? bountyBy;

  /// Your decisions this game (for Hand of the game).
  final List<YourDecision> decisions = [];

  /// The game's big moments (for the table story).
  final List<StoryEvent> events = [];

  /// The most of each kept: a Sit & Go never gets near them, but a local
  /// cash table goes on as long as you sit there (the oldest go first).
  static const keepDecisions = 1000, keepEvents = 300;

  static void _trim(List<Object> l, int keep) {
    if (l.length > keep) l.removeRange(0, l.length - keep);
  }

  /// Achievements found this game, waiting to be shown (the screen takes
  /// them).
  final List<Achievement> found = [];

  bool get _offline => _bots.any((b) => b != null);

  /// Your fewest big blinds this game.
  double _lowBlinds = double.infinity;
  var _comebackNoted = false;

  /// Everyone's chances when the cards first came up all in.
  Map<int, double> _allInOdds = const {};

  void _found(Achievement a) {
    if (!found.contains(a)) found.add(a);
  }

  /// You finished ahead of the rival (once your game is over).
  bool get beatRival {
    final me = yourPlace;
    if (me == null || rival == null) return false;
    if (me == 1) return true;
    final theirs = game.players[rivalSeat].place;
    return theirs != null && theirs > me;
  }

  /// The table story and Hand of the game, once it's over (bot games).
  List<String> get story => tableStory(
    names: [for (final p in personas) p.name],
    events: events,
    winner: game.players.firstWhere((p) => p.place == 1, orElse: () => game.players[0]).seat,
    hands: game.handsPlayed,
    tilts: [for (final r in reads.players) r.tilts],
  );

  ({String? best, String? worst}) get handOfGame => handOfTheGame(decisions);

  /// Notes your move before it's played.
  YourDecision? _noteDecision(PokerHand h) {
    final me = handPlayer(0);
    if (!_offline || me == null || me.hole.length < 2 || h.drawing) return null;
    final opponents = h.players.where((p) => !p.folded).length - 1;
    final aggressor = reads.aggressor;
    return YourDecision(
      hand: handNumber,
      street: h.street,
      action: ActionLabel.check,
      hole: [...me.hole],
      board: [...h.board],
      equity: isDraw
          ? drawEquity(
              me.hole,
              [
                for (final (k, p) in h.players.indexed)
                  if (k != h.toAct && !p.folded) DrawRead(swapped: p.swapped),
              ],
              done: me.swapped != null,
              rng: Random(handNumber * 97 + decisions.length),
              simulations: 250,
            ).eq
          : equityVsRandom(
              me.hole,
              h.board,
              opponents: opponents,
              rng: Random(handNumber * 97 + decisions.length),
              simulations: 250,
            ),
      toCall: h.legalMoves().callAmount,
      pot: h.pot,
      bigBlind: h.bigBlind,
      against: aggressor != null && aggressor != 0 && h.currentBet > 0 ? personas[aggressor].name : null,
    );
  }

  /// A hand's over: how your decisions turned out, the big moments, and
  /// any achievements.
  void _noteHand(PokerHand h, HandResult r) {
    if (!_offline) return;
    final total = r.pots.fold(0, (s, p) => s + p.amount);
    final main = r.pots.first;
    final winners = [for (final w in main.winners) game.handSeats[w]];
    final me = handIndex(0);
    if (me != null) {
      final p = h.players[me];
      for (final d in decisions.where((d) => d.hand == handNumber)) {
        d.net = (r.winnings[me] ?? 0) - p.committed;
        d.showdown = r.shown.containsKey(me);
        if (d.action == ActionLabel.fold &&
            (isDraw ? d.street == Street.river : h.board.length == 5) &&
            r.showdown &&
            main.hand != null) {
          d.wouldHaveWon = evaluateHand([...d.hole, ...h.board]).score >= main.hand!.score;
        }
      }
    }
    if (winners.length == 1 && total >= h.bigBlind * 10) {
      events.add(
        BigPot(
          winners.single,
          total,
          r.showdown ? main.hand?.describe() : null,
          handNumber,
          personas[winners.single].name,
        ),
      );
    }
    if (winners.length == 1 && _allInOdds.length >= 2) {
      final w = winners.single, chance = _allInOdds[w];
      if (chance != null && chance < 0.3) {
        final loser =
            (_allInOdds.entries.where((e) => e.key != w).toList()..sort((a, b) => b.value.compareTo(a.value)))
                .first
                .key;
        events.add(BadBeat(w, loser, chance));
      }
    }
    final youWon = me != null && (r.winnings[me] ?? 0) > 0;
    if (!youWon) return;
    final hole = h.players[me].hole;
    final weak = _weak(hole, h.board);
    if (!isDraw && {for (final c in hole) c.rank}.containsAll(const {7, 2})) _found(Achievement.sevenDeuce);
    if ((_allInOdds[0] ?? 1) < 0.25) _found(Achievement.underdog);
    if (r.showdown && main.winners.contains(me)) {
      final v = r.shown[me];
      if (v?.category == HandCategory.quads) _found(Achievement.quads);
      if (v?.category == HandCategory.straightFlush && v!.ranks.first == 14) _found(Achievement.royal);
    }
    if (!r.showdown && weak) {
      if (total > h.bigBlind * 4) events.add(Bluff(0, total));
      final rockFolded = [
        for (final (k, p) in h.players.indexed)
          if (p.folded && _styles[game.handSeats[k]] == BotStyle.rock) k,
      ];
      if (rockFolded.isNotEmpty) _found(Achievement.bluffRock);
    }
  }

  /// Very little: nothing made on the board, or a weak pair of cards
  /// before it.
  static bool _weak(List<PlayingCard> hole, List<PlayingCard> board) {
    if (hole.length < 2) return false;
    return hole.length + board.length >= 5
        ? evaluateHand([...hole, ...board]).category == HandCategory.highCard
        : hole[0].rank != hole[1].rank && max(hole[0].rank, hole[1].rank) < 12;
  }

  /// After a hand: who went out and to whom, bounty, rival lines, your
  /// lowest point and comeback; at the end, the game's achievements.
  void _noteBusts(PokerHand h) {
    if (!_offline) return;
    final r = h.result;
    final main = r?.pots.first;
    final by = main != null && main.winners.length == 1 ? game.handSeats[main.winners.single] : null;
    if (finale) _finaleTalk(by);
    for (final seat in justBusted) {
      events.add(
        KnockOut(
          seat,
          by,
          handNumber,
          name: personas[seat].name,
          byName: by == null ? null : personas[by].name,
        ),
      );
      if (seat == bountySeat) {
        bountyBy = by;
        if (by == 0) _found(Achievement.bounty);
      }
      if (rival case final rv? when seat == rivalSeat && by == 0) {
        _sayLine(rivalSeat, rv.lostToYou[_rng.nextInt(rv.lostToYou.length)]);
      }
      if (rival case final rv? when seat == 0 && by == rivalSeat) {
        _sayLine(rivalSeat, rv.beatYou[_rng.nextInt(rv.beatYou.length)]);
      }
    }
    final blinds = game.players[0].stack / game.blinds.$2;
    if (game.players[0].stack > 0) {
      if (blinds < _lowBlinds) _lowBlinds = blinds;
      if (!_comebackNoted && _lowBlinds <= 3 && blinds >= 15) {
        _comebackNoted = true;
        events.add(Comeback(_lowBlinds));
        final left = [
          for (final p in game.players)
            if (p.seat != 0 && p.place == null) p.seat,
        ];
        if (!finale && left.isNotEmpty) _say(left[_rng.nextInt(left.length)], Talk.comeback);
      }
    }
    _trim(events, keepEvents);
    final place = game.players[0].place ?? (game.isOver ? 1 : null);
    if (place == 1 && (game.isOver || game.players.where((p) => p.place == null).length == 1)) {
      _found(Achievement.firstWin);
      if (personas.length == 6) _found(Achievement.fullTable);
      if (difficulty.sharp) _found(Achievement.hardWin);
      if (_lowBlinds <= 2) _found(Achievement.comeback);
    }
  }

  // --- The Final Table ---------------------------------------------------------

  /// What [name] remembers of you (the Final Table's bosses).
  ReadMemory _memoryOf(String name) => _bossMemory?.call(name) ?? ReadMemory();

  ReadMemory Function(String name)? _bossMemory;

  /// Bosses still in the game.
  int get bossesLeft => finale ? game.players.where((p) => p.seat != 0 && p.place == null).length : 0;

  /// The bosses' truce ([FinalTable]): while enough of them are left, a
  /// boss doesn't bet into another with you out of the hand or all in,
  /// unless it's going all in itself.
  bool get truce => finale && bossesLeft >= FinalTable.truceUntil;

  var _checkedDown = -1;

  Move _truce(int seat, PokerHand h, Move m) {
    if (!truce || m.kind != MoveKind.raise) return m;
    final me = handPlayer(0);
    final youAllIn = me != null && me.allIn;
    final p = h.players[h.toAct!];
    final out = FinalTable.truced(
      m,
      youIn: me != null && !me.folded,
      youAllIn: youAllIn,
      shove: m.amount >= p.stack + p.bet,
      toCall: h.legalMoves().callAmount,
      roll: _rng.nextDouble(),
    );
    if (out != m && youAllIn && _checkedDown != handNumber && _rng.nextDouble() < 0.5) {
      // Said once a hand at most.
      _checkedDown = handNumber;
      final (who, line) = FinalTable.checkItDown[_rng.nextInt(FinalTable.checkItDown.length)];
      if (game.players[who].place == null) _sayLine(who, line);
    }
    return out;
  }

  final _scriptTimers = <Timer>[];

  /// Lines said one after another ([gap] ms apart at this table's pace),
  /// skipping bosses already out.
  void _script(List<(int, String)> lines, {int gap = 1900}) {
    // Each line after the last has been read (a long one takes longer).
    var at = 0;
    for (final (k, (seat, text)) in lines.indexed) {
      if (k > 0) at += max(gap, readMs(lines[k - 1].$2) - 1500);
      final ms = at;
      _scriptTimers.add(
        GameTimer(Duration(milliseconds: (ms * pace).round()), () {
          if (_disposed || game.players[seat].place != null) return;
          _sayLine(seat, text);
        }),
      );
    }
  }

  /// After a hand at the Final Table: who said what about the knockouts,
  /// the truce ending, the last boss; or now and then some table talk.
  void _finaleTalk(int? by) {
    final left = [
      for (final p in game.players)
        if (p.seat != 0 && p.place == null) p.seat,
    ];
    final youIn = game.players[0].place == null;
    final lines = <(int, String)>[];
    for (final seat in justBusted) {
      if (seat == 0) {
        if (by != null && by != 0) lines.add((by, FinalTable.gotYou[by]!));
        continue;
      }
      lines.add((seat, FinalTable.out[seat]!));
      if (by == 0 && left.isNotEmpty) {
        final who = left[_rng.nextInt(left.length)];
        lines.add((who, FinalTable.youGotOne[who]!));
      } else if (by != null && by != 0 && by != seat) {
        lines.add((by, FinalTable.gotABoss[by]!));
      }
    }
    if (youIn && justBusted.isNotEmpty) {
      if (left.length == 1) {
        _nextBanner = 'Heads-up: you vs ${personas[left.single].name}';
        lines.add((left.single, FinalTable.headsUp[left.single]!));
      } else if (left.length == FinalTable.truceUntil - 1 && !_truceOff) {
        _truceOff = true;
        _nextBanner = 'The truce is off!';
        final loud = left.reduce((a, b) => game.players[a].stack >= game.players[b].stack ? a : b);
        lines.add((loud, FinalTable.truceOff[loud]!));
      }
    }
    if (lines.isEmpty && youIn && left.length >= 2 && _rng.nextDouble() < 0.22) {
      // Between hands: the bosses chat, or one has a word for you.
      final pairs = [
        for (final b in FinalTable.banter)
          if (left.contains(b.$1) && left.contains(b.$3)) b,
      ];
      if (pairs.isNotEmpty && _rng.nextDouble() < 0.7) {
        final b = pairs[_rng.nextInt(pairs.length)];
        lines.addAll([(b.$1, b.$2), (b.$3, b.$4)]);
      } else {
        final who = left[_rng.nextInt(left.length)];
        final say = FinalTable.atYou[who]!;
        lines.add((who, say[_rng.nextInt(say.length)]));
      }
    }
    if (lines.isNotEmpty) _script(lines, gap: 1700);
  }

  var _truceOff = false;

  /// A bot says [text] (its own words, not from the table talk).
  void _sayLine(int seat, String text) {
    if (_bots[seat] == null) return;
    _showLine(seat, text);
  }

  /// [text] in a bubble by [seat] for a few seconds (anyone: bots, people).
  /// [real]: up for real seconds whatever the table's pace (what people
  /// say).
  void _showLine(int seat, String text, {bool real = false}) {
    talk[seat] = (text: text, id: ++_talkId);
    _talkUntil[seat] = DateTime.now().add(
      Duration(milliseconds: (readMs(text) * 0.7 * (real ? 1 : pace)).round()),
    );
    _talkTimers[seat]?.cancel();
    _talkTimers[seat] = GameTimer(
      Duration(milliseconds: real ? readMs(text, least: 4500) : (readMs(text, least: 4500) * pace).round()),
      () {
        if (_disposed) return;
        talk.remove(seat);
        _notify();
      },
    );
    _notify();
  }

  final Difficulty difficulty;

  /// Your face and name at the table.
  final Persona you;

  /// How long a showdown result waits for Next hand before moving on by
  /// itself: null (bot games) waits for you; online games use 10 seconds so
  /// one player can't hold up the table.
  final Duration? resultTimeout;

  /// Time between cards going out in the deal (milliseconds).
  int get dealGap => LiveHand.dealGap(variant);

  /// Multiplies every delay (0 in tests).
  final double pace;
  final Random _rng;

  late final List<Persona> personas;
  late final SitAndGo game;
  late final List<PokerBot?> _bots;

  /// How each bot plays, by seat (null: a person). Hidden until the game's
  /// over (online: the server tells once it is).
  List<BotStyle?> get styles => _styles;
  late final List<BotStyle?> _styles;

  /// What the table has seen everyone do (read cards, the hand history,
  /// the summary; the bots study it too).
  late final TableReads reads;

  TablePhase phase = TablePhase.dealing;

  /// Hands dealt this tournament, for keys that restart deal animations.
  int handNumber = 0;

  /// Table seats whose cards are face up (showdown, all-in runout).
  final Set<int> revealed = {};

  /// A one-hand notice: "Blinds up!".
  String? banner;

  /// Seats that busted in the last hand.
  List<int> justBusted = const [];

  /// Times you've shuffled the deck this deal.
  int shuffles = 0;

  /// The showdown result is up and waits for [nextHand].
  bool waitingForYou = false;

  /// The hand's over and you may turn your cards up (you lost a showdown,
  /// or everyone folded to you); until you do, they're mucked.
  bool canShowCards = false;

  /// You turned them up this hand.
  bool showedCards = false;

  /// You lost a showdown and kept your cards down.
  bool get youMucked => canShowCards && !showedCards && (hand?.result?.showdown ?? false);

  /// Seconds left before the result moves on by itself (timeout only).
  int? secondsLeft;
  Timer? _countdown;

  /// Blind level the last "Blinds up!" was shown for.
  var _shownLevel = 0;

  Timer? _timer;
  var _disposed = false;

  /// What bots are saying right now: seat -> (words, an id per line so
  /// each pops in once).
  final Map<int, ({String text, int id})> talk = {};
  var _talkId = 0;
  final _talkTimers = <int, Timer>{};

  /// Until when each seat's line is still being read (bots wait to speak
  /// again).
  final _talkUntil = <int, DateTime>{};

  /// All in with cards face up: each contender's chance to win, by seat.
  Map<int, double> odds = const {};

  /// A pot big enough to celebrate: the headline ("BIG WIN!") and who won.
  String? bigWin;
  int? bigWinSeat;

  PokerHand? get hand => game.hand;

  /// Index of [seat] in the current hand, or null if not in it.
  int? handIndex(int seat) {
    final i = game.handSeats.indexOf(seat);
    return hand == null || i < 0 ? null : i;
  }

  HandPlayer? handPlayer(int seat) {
    final i = handIndex(seat);
    return i == null ? null : hand!.players[i];
  }

  int? get actingSeat {
    final i = hand?.toAct;
    return i == null || phase != TablePhase.acting ? null : game.handSeats[i];
  }

  bool get yourTurn => actingSeat == 0;

  bool get youAreIn {
    final me = handPlayer(0);
    return me != null && !me.folded;
  }

  /// Everyone, best first: places for those out, the rest (still
  /// playing) by their chips.
  List<({int place, Persona who, bool you})> get lineup {
    final out = [
      for (final p in game.players)
        if (p.place != null) (place: p.place!, who: personas[p.seat], you: p.seat == 0),
    ];
    final inPlay = [...game.players.where((p) => p.place == null)]
      ..sort((a, b) => b.stack.compareTo(a.stack));
    return [
      for (final (k, p) in inPlay.indexed) (place: k + 1, who: personas[p.seat], you: p.seat == 0),
      ...out..sort((a, b) => a.place.compareTo(b.place)),
    ];
  }

  /// Your place when your tournament is over.
  int? get yourPlace => game.players[0].place;

  void start() {
    if (finale) {
      // The bosses greet you, one after another, as they remember you.
      final known = memoryLine(_memoryOf(FinalTable.at(FinalTable.madame).name));
      _script(
        _resumed
            ? _finaleBack()
            : FinalTable.intro(finaleRecord.yours, finaleRecord.theirs, remembered: known),
      );
      if (!_resumed) _nextBanner = 'Last one standing wins';
      if (!truce) _truceOff = true;
    }
    if (rival case final r? when game.players[rivalSeat].place == null) {
      if (_resumed) {
        // Back at the same table: about the game, not hello all over again.
        final ahead = game.players[rivalSeat].stack > game.players[0].stack;
        _sayLine(rivalSeat, _opener([...r.back, ...ahead ? r.backAhead : r.backBehind]));
      } else {
        // Hello, and (once it knows you) what it remembers of how you play.
        final met = rivalRecord.theirs + rivalRecord.yours > 0;
        final hello = r.hello(rivalRecord.theirs, rivalRecord.yours);
        final known = rivalMemory == null ? null : memoryLine(rivalMemory!, Random());
        _sayLine(
          rivalSeat,
          [
            met ? _opener([hello, ...r.again]) : hello,
            ?known,
          ].join(' '),
        );
      }
    }
    // Saved from the start (and with what was just said).
    afterHand?.call();
    _newHand();
  }

  /// Two bosses still in, about where you all were.
  List<(int, String)> _finaleBack() {
    final left = [
      for (final p in game.players)
        if (p.seat != 0 && p.place == null) p.seat,
    ]..shuffle(Random());
    return [
      for (final seat in left.take(2))
        () {
          final r = FinalTable.at(seat).rival;
          final ahead = game.players[seat].stack > game.players[0].stack;
          return (seat, _opener([...r.back, ...ahead ? r.backAhead : r.backBehind]));
        }(),
    ];
  }

  void _after(int ms, VoidCallback f) {
    _timer?.cancel();
    final d = Duration(milliseconds: _instant ? 0 : (ms * pace).round());
    _timer = GameTimer(d, () {
      if (!_disposed) f();
    });
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  // --- Hooks (the online table answers these from the server) -------------

  /// Catching up to a hand already under way (a live table just opened):
  /// no waits, no sounds, until it's at the moment it's at.
  bool get _instant => false;

  /// The button's come round to you: you shuffle and deal.
  bool get _youDeal => game.nextButtonSeat == 0;

  /// The deck for the next hand (null: shuffled here).
  Deck? _nextDeck() => null;

  /// The cards for the next hand are known.
  bool _canDeal() => true;

  /// Just dealt [h] (online: put your real cards in).
  void _dealt(PokerHand h) {}

  /// The next street's cards (or the showdown) are known.
  bool _canAdvance(PokerHand h) => true;

  /// About to deal a street or show down (online: turn up shown cards).
  void _beforeAdvance(PokerHand h) {}

  /// [seat] is to act: a bot thinks and moves; you get the buttons.
  void _actFor(int seat, PokerHand h) {
    final bot = _bots[seat];
    if (bot == null) {
      hurrying = false; // your move: the bots wait for you again
      Sound.play(Sfx.yourTurn, gain: 0.7);
      return;
    }
    final decision = bot.think(h, reads: reads, seats: game.handSeats);
    var move = _truce(seat, h, decision.move);
    if (boss case final b? when seat != rivalSeat && !h.drawing) {
      final at = game.handSeats.indexOf(rivalSeat);
      move = b.defer(move, h, at < 0 ? null : at, _rng);
    }
    _botMove = () {
      _botMove = null;
      final youBet = _youAreAggressor(h);
      _play(h, move);
      _talkAbout(seat, h, youBet: youBet);
      _afterMove();
    };
    _after(hurrying || AutoSkip.on ? 250 + _rng.nextInt(200) : thinkTime(decision.tempo), _botMove!);
  }

  /// A bot's thinking time from its tempo (0 snap .. 1 tank): 2 to 10
  /// seconds. Some bots' timing gives their hand away; others' doesn't.
  static int thinkTime(double tempo) => 2000 + (8000 * pow(tempo.clamp(0.0, 1.0), 1.8)).round();

  /// Plays [m] in [h], the table noting it down first.
  void _play(PokerHand h, Move m) {
    reads.observe(h, game.handSeats, m);
    final before = h.pot;
    h.apply(m);
    // Chips going in (a bet, call or raise).
    if (h.pot > before) Sound.play(Sfx.chips, gain: m.kind == MoveKind.raise ? 1 : 0.7);
    if (m.kind == MoveKind.swap && !_instant) {
      // Cards away, and as many new ones.
      for (var k = 0; k < Move.count(m.amount); k++) {
        Sound.later(Sfx.deal, ((250 + k * 90) * pace).round(), gain: 0.8);
      }
    }
  }

  /// You made the last bet or raise this street.
  bool _youAreAggressor(PokerHand h) {
    final me = handPlayer(0);
    final label = me?.lastAction?.label;
    return me != null &&
        h.currentBet > 0 &&
        me.bet == h.currentBet &&
        (label == ActionLabel.bet || label == ActionLabel.raise || label == ActionLabel.allIn);
  }

  /// How the bot at [seat] talks (null: a person, or nobody: no lines).
  BotStyle? _talkStyle(int seat) => _bots[seat]?.style;

  /// The dice for what a bot says (online: the same on every phone).
  Random _talkRandom(int seat) => _rng;

  /// Shared tables: you can say a line to the table (tap your face).
  bool get canChat => false;

  /// Says [line] of the table's lines (see [canChat]).
  void say(int line) {}

  /// Tick a move ahead of your turn (shared tables).
  bool get preActions => false;

  /// Sitting out (shared tables): dealt out, seat kept.
  bool get sittingOut => false;

  /// Sit out or come back (shared tables).
  Future<void> setSittingOut(bool out) async {}

  /// A bot's move might get a word in.
  void _talkAbout(int seat, PokerHand h, {required bool youBet}) {
    final p = handPlayer(seat);
    final label = p?.lastAction?.label;
    if (p == null || label == null) return;
    switch (label) {
      case ActionLabel.allIn:
        _say(seat, Talk.allIn, chance: 0.6);
      case ActionLabel.bet || ActionLabel.raise when p.bet >= h.bigBlind * 6:
        _say(seat, Talk.bigRaise, chance: 0.3);
      case ActionLabel.fold when youBet:
        _say(seat, Talk.fold, chance: 0.35);
      default:
    }
  }

  /// [seat] (a bot) says something in its own voice, now and then, and
  /// never more than two at once.
  void _say(int seat, Talk what, {double chance = 1}) {
    final style = _talkStyle(seat);
    final rng = _talkRandom(seat);
    if (style == null || rng.nextDouble() > chance) return;
    if (talk.length >= 2 && !talk.containsKey(seat)) return;
    // Still saying the last thing: let it be read first.
    if (talk.containsKey(seat) && DateTime.now().isBefore(_talkUntil[seat] ?? DateTime(0))) return;
    final text = talkLine(style, what, rng);
    talk[seat] = (text: text, id: ++_talkId);
    _talkUntil[seat] = DateTime.now().add(Duration(milliseconds: (readMs(text) * 0.7 * pace).round()));
    _talkTimers[seat]?.cancel();
    _talkTimers[seat] = GameTimer(Duration(milliseconds: (readMs(text) * pace).round()), () {
      if (_disposed) return;
      talk.remove(seat);
      _notify();
    });
    _notify();
  }

  /// Everyone still in shows their cards: their chances to win.
  void _updateOdds(PokerHand h) {
    final inHand = [
      for (var i = 0; i < h.players.length; i++)
        if (!h.players[i].folded) i,
    ];
    // (Five-card draw: who'd win says nothing until the swap, and after it
    // it's settled.)
    if (isDraw || inHand.length < 2 || inHand.any((i) => !revealed.contains(game.handSeats[i]))) return;
    final chances = winChances(
      [for (final i in inHand) h.players[i].hole],
      h.board,
      rng: _rng,
      simulations: 600,
    );
    odds = {for (final (k, i) in inHand.indexed) game.handSeats[i]: chances[k]};
    if (_allInOdds.isEmpty) _allInOdds = odds;
  }

  /// The skip button: bots play quickly until it's your move again (or the
  /// next hand).
  bool hurrying = false;

  /// Online: the hand's up here, but the person to act may still have the
  /// last one's result on their screen (it goes by itself after a while).
  bool stillReading(int seat) => false;
  VoidCallback? _botMove;

  /// Tables against bots: Auto Skip can be switched on.
  bool get canAutoSkip => _offline;

  /// A bot is thinking and can be hurried along.
  bool get canHurry => phase == TablePhase.acting && _botMove != null && !hurrying;

  void hurry() {
    if (!canHurry) return;
    hurrying = true;
    _after(150, _botMove!);
    _notify();
  }

  /// Seconds left for whoever is acting (online), or null.
  int? get turnSecondsLeft => null;

  /// A person's whole turn (online), for the clock's bar.
  int get turnSeconds => 30;

  /// Waiting for something to arrive before [_parked] can go on.
  VoidCallback? _parked;

  void _park(VoidCallback f) {
    _parked = f;
    _notify();
  }

  // --- Five-card draw: your swap ------------------------------------------------

  /// The cards you've picked to swap (their places in your hand).
  final Set<int> swapPicks = {};

  /// Your turn to swap cards.
  bool get yourSwap => yourTurn && hand!.drawing;

  /// Picks your [k]th card to swap, or puts it back.
  void pickToSwap(int k) {
    if (!yourSwap) return;
    if (!swapPicks.remove(k)) swapPicks.add(k);
    Sound.play(Sfx.place, gain: 0.5);
    _notify();
  }

  /// Puts them all back.
  void unpickSwaps() {
    if (swapPicks.isEmpty) return;
    swapPicks.clear();
    _notify();
  }

  /// Swaps the cards you've picked (none: keeps them all).
  void swapPicked() {
    if (!yourSwap) return;
    final m = Move.swapAt(swapPicks);
    swapPicks.clear();
    act(m);
  }

  /// Your five cards as they lie in front of you: the places in your hand,
  /// high to low as they were dealt (pairs side by side). A new card takes
  /// the place of the one it's for.
  List<int> get yourOrder {
    final hole = handPlayer(0)?.hole ?? const <PlayingCard>[];
    if (_order case (:final hand, :final places) when hand == handNumber && places.length == hole.length) {
      return places;
    }
    final places = [for (var k = 0; k < hole.length; k++) k]
      ..sort((a, b) {
        final x = hole[a], y = hole[b];
        return x.rank != y.rank ? y.rank - x.rank : x.suit.index - y.suit.index;
      });
    if (!hole.any((x) => x.isHidden)) _order = (hand: handNumber, places: places);
    return places;
  }

  ({int hand, List<int> places})? _order;

  /// Betting in five-card draw: before the swap, or after it.
  bool get afterSwap => isDraw && hand?.street == Street.river;

  void _newHand() {
    swapPicks.clear();
    revealed.clear();
    canShowCards = showedCards = false;
    if (_youDeal) {
      // The button's come round to you: you shuffle and deal.
      shuffles = 0;
      phase = TablePhase.shuffle;
      _notify();
      return;
    }
    _deal();
  }

  /// One riffle of the deck (your deal).
  void shuffleDeck() {
    if (phase != TablePhase.shuffle) return;
    shuffles++;
    Sound.play(Sfx.shuffle);
    _notify();
  }

  /// Deals after you've shuffled at least once.
  void deal() {
    if (phase != TablePhase.shuffle || shuffles == 0) return;
    _deal();
  }

  void _deal() {
    if (!_canDeal()) return _park(_deal);
    _parked = null;
    hurrying = false;
    odds = const {};
    _allInOdds = const {};
    bigWin = null;
    bigWinSeat = null;
    final h = game.startHand(deck: _nextDeck());
    _dealt(h);
    reads.startHand(h, game.handSeats);
    handNumber++;
    justBusted = const [];
    final (sb, bb) = game.blinds;
    banner = game.level > _shownLevel ? 'Blinds up! ${chips(sb)} / ${chips(bb)}' : _nextBanner;
    _nextBanner = null;
    _shownLevel = game.level;
    phase = TablePhase.dealing;
    _notify();
    // A card sound for each card as it goes round.
    for (var k = 0; k < (_instant ? 0 : hand!.players.length * variant.cards); k++) {
      // In step with the cards: one every dealGap from the start.
      Sound.later(Sfx.deal, (k * dealGap * pace).round(), gain: 0.8);
    }
    // Wait for the cards to go round before anyone acts.
    _after(LiveHand.dealMs(hand!.players.length, variant), _step);
  }

  /// Time for the bets to melt into the pot.
  static const collectMs = 600;

  void _step() {
    final h = hand!;
    if (h.result != null) {
      _payout();
      return;
    }
    if (h.toAct == null) {
      // Betting round over: collect, then the next street.
      if (!_canAdvance(h)) return _park(_step);
      _parked = null;
      _beforeAdvance(h);
      if (h.isAllInRunout) {
        // Everyone's cards come up: the tension sting, once.
        if (odds.isEmpty) Sound.play(Sfx.tension);
        for (var i = 0; i < h.players.length; i++) {
          if (!h.players[i].folded) revealed.add(game.handSeats[i]);
        }
        _updateOdds(h);
      }
      phase = TablePhase.collecting;
      if (!_instant) Sound.play(Sfx.collect, gain: 0.8);
      _notify();
      _after(collectMs, () {
        h.nextStreet();
        if (h.result == null && !_instant && !h.drawing) Sound.play(Sfx.place);
        if (h.result != null) {
          _payout();
          return;
        }
        phase = TablePhase.dealing;
        // All in: each card turned slowly, the chances updating.
        if (h.isAllInRunout) _updateOdds(h);
        _notify();
        _after(h.isAllInRunout ? 2300 : 400, _step);
      });
      return;
    }
    phase = TablePhase.acting;
    _parked = null;
    _notify();
    _actFor(game.handSeats[h.toAct!], h);
  }

  void _afterMove() {
    final h = hand!;
    if (h.result != null) {
      // Everyone else folded: sweep the bets in first.
      phase = TablePhase.collecting;
      _notify();
      _after(collectMs, _payout);
    } else {
      _step();
    }
  }

  /// Your move. Only while [yourTurn].
  void act(Move move) {
    if (!yourTurn) return;
    final h = hand!;
    final d = _noteDecision(h);
    swapPicks.clear();
    _play(h, move);
    if (d != null) {
      decisions.add(
        YourDecision(
          hand: d.hand,
          street: d.street,
          action: handPlayer(0)?.lastAction?.label ?? ActionLabel.check,
          hole: d.hole,
          board: d.board,
          equity: d.equity,
          toCall: d.toCall,
          pot: d.pot,
          bigBlind: d.bigBlind,
          against: d.against,
        ),
      );
      _trim(decisions, keepDecisions);
    }
    _afterMove();
  }

  void _payout() {
    final h = hand!;
    final r = h.result!;
    final mucked = _mucked(h);
    for (final i in r.shown.keys) {
      if (!mucked.contains(i)) revealed.add(game.handSeats[i]);
    }
    phase = TablePhase.payout;
    reads.endHand(h, game.handSeats, number: handNumber, mucked: mucked);
    _noteHand(h, r);
    final me = handIndex(0);
    canShowCards = _mayShow && me != null && (h.muckable.contains(me) || h.showable == me);
    _celebrate(h, r);
    _payoutSound(h, r);
    odds = const {};
    if (!r.showdown) {
      // Everyone else folded: nothing to read. Yours: Next hand (your cards
      // stay down) or Show cards, and after a few seconds it moves on by
      // itself, cards down.
      if (canShowCards) {
        waitingForYou = true;
        _notify();
        _after(showWindow, nextHand);
        return;
      }
      _notify();
      if (_showOff(h) case final i?) {
        // A bot can't resist: a beat, then its cards go up.
        _after(900, () => _othersShowed(h, i));
        return;
      }
      // Online: someone else may still turn theirs up; give them the time.
      _after(_othersMayShow(h) ? showWindow + 1500 : 1500, _endHand);
      _atPayout();
      return;
    }
    // Who won and with what: wait until you've read it (Next hand).
    waitingForYou = true;
    final timeout = resultTimeout;
    if (timeout != null) {
      secondsLeft = timeout.inSeconds;
      _countdown = awakeTimer(Duration(milliseconds: (1000 * pace).round().clamp(1, 1000)), (t) {
        if (_disposed) return;
        secondsLeft = secondsLeft! - 1;
        if (secondsLeft! <= 0) {
          nextHand();
        } else {
          _notify();
        }
      });
    }
    _notify();
    _atPayout();
  }

  /// Online: anything the table heard before this phone got to the
  /// payout (someone already showed).
  void _atPayout() {}

  /// Chips to the winner, and how it went for you: a small or medium win
  /// (a big pot), a small or medium loss at a showdown.
  void _payoutSound(PokerHand h, HandResult r) {
    Sound.play(Sfx.pot);
    final i = handIndex(0);
    if (i == null) return;
    final big = bigWin != null;
    if ((r.winnings[i] ?? 0) > 0) {
      Sound.later(big ? Sfx.winMedium : Sfx.winSmall, 250);
    } else if (r.showdown && r.shown.containsKey(i)) {
      Sound.later(big ? Sfx.loseMedium : Sfx.loseSmall, 250);
    }
  }

  /// A big pot gets a splash, and the bots have their say.
  void _celebrate(PokerHand h, HandResult r) {
    final total = r.pots.fold(0, (s, p) => s + p.amount);
    final inPlay = game.players.fold(0, (s, p) => s + p.stack) + h.pot;
    final big = total >= max(h.bigBlind * 20, inPlay * 0.3);
    final main = r.pots.first;
    final winners = [for (final w in main.winners) game.handSeats[w]];
    if (big && winners.length == 1) {
      bigWinSeat = winners.single;
      bigWin = bigWinSeat == 0 ? 'BIG WIN!' : 'HUGE POT!';
    }
    if (!r.showdown) {
      for (final w in winners) {
        _say(w, Talk.winSmall, chance: 0.15);
      }
      return;
    }
    for (final w in winners) {
      final chance = odds[w];
      if (chance != null && chance < 0.4) {
        _say(w, Talk.lucky, chance: 0.9);
      } else {
        _say(w, big ? Talk.winBig : Talk.winSmall, chance: big ? 0.7 : 0.3);
      }
    }
    // A bot's bluff, called and turned over.
    final bluffer = reads.aggressor;
    for (final i in r.shown.keys) {
      if (game.handSeats[i] != bluffer || bluffer == 0 || main.winners.contains(i)) continue;
      if (_weak(h.players[i].hole, h.board)) return _say(bluffer!, Talk.caught, chance: 0.8);
    }
    final losers = [
      for (final i in r.shown.keys)
        if (!main.winners.contains(i) && game.handSeats[i] != 0) game.handSeats[i],
    ];
    if (big && losers.isNotEmpty) {
      if (winners.contains(0)) {
        _say(losers[_rng.nextInt(losers.length)], Talk.niceHand, chance: 0.75);
      } else {
        _say(losers.first, Talk.lose, chance: 0.5);
      }
    }
  }

  /// Hands that lost a showdown and stay face down (offline: yours, unless
  /// you show them; bots always show).
  Set<int> _mucked(PokerHand h) => {if (handIndex(0) case final i? when h.muckable.contains(i)) i};

  /// Turns your cards up: they're thrown face up on the table, the bots
  /// have their say if it's worth it, and the next hand follows. What you
  /// show changes how they see you: a shown bluff makes the table call you
  /// lighter (and tilts whoever folded to it), a shown monster gets your
  /// big bets respected.
  void showCards() {
    final h = hand;
    final i = handIndex(0);
    if (!canShowCards || showedCards || h == null || i == null || phase != TablePhase.payout) return;
    showedCards = true;
    revealed.add(0);
    reads.reveal(h, game.handSeats, i);
    _shown(i);
    Sound.play(Sfx.place);
    _reactToShow(h, i);
    // Let the cards land and the table react, then on.
    waitingForYou = false;
    secondsLeft = null;
    _countdown?.cancel();
    _after(2200, _endHand);
    _notify();
  }

  /// What the bots make of the cards you showed ([i]: your hand index).
  void _reactToShow(PokerHand h, int i) {
    final hole = h.players[i].hole;
    if (hole.length < 2) return;
    final r = h.result!;
    final weak = _weak(hole, h.board);
    final strong = hole.length + h.board.length >= 5
        ? evaluateHand([...hole, ...h.board]).category.index >= HandCategory.twoPair.index
        : (hole[0].rank == hole[1].rank && hole[0].rank >= 10) || min(hole[0].rank, hole[1].rank) >= 13;
    final bet = reads.aggressor == 0;
    int? pick(Iterable<int> seats) {
      final list = seats.where((s) => _bots[s] != null).toList();
      return list.isEmpty ? null : list[_rng.nextInt(list.length)];
    }

    if (!r.showdown) {
      // They folded to you.
      final folders = [
        for (final (k, p) in h.players.indexed)
          if (k != i && p.folded) game.handSeats[k],
      ];
      final who = pick(folders);
      if (who == null) return;
      if (weak && bet) {
        // A bluff: whoever folded to it is stung.
        for (final s in folders) {
          final rd = reads.players[s];
          rd.tilt = min(1.0, rd.tilt + (s == who ? 0.35 : 0.15));
        }
        _say(who, Talk.bluffed, chance: 0.95);
      } else if (strong) {
        _say(who, Talk.shownStrong, chance: 0.85);
      } else {
        _say(who, Talk.shownStrong, chance: 0.3);
      }
      return;
    }
    // You lost the showdown and showed anyway.
    final winners = [for (final w in r.pots.first.winners) game.handSeats[w]];
    final who =
        pick(winners) ??
        pick([
          for (final s in game.handSeats)
            if (s != 0) s,
        ]);
    if (who == null) return;
    if (strong) {
      _say(who, Talk.badBeat, chance: 0.9);
    } else if (weak && bet) {
      _say(who, Talk.caughtBluff, chance: 0.9);
    } else {
      _say(who, Talk.caughtBluff, chance: 0.35);
    }
  }

  /// Online: tells the server you showed.
  void _shown(int i) {}

  /// How long the winner everyone folded to has to show their cards
  /// (milliseconds, at normal pace).
  static const showWindow = 5000;

  /// The bot everybody folded to, if it feels like showing what it had
  /// (its place in the hand). Online the referee says.
  int? _showOff(PokerHand h) {
    final i = h.showable;
    if (i == null) return null;
    final style = _bots[game.handSeats[i]]?.style;
    return style != null && _rng.nextDouble() < showOffChance(style, h, i) ? i : null;
  }

  /// Online: another person (not a bot) won with everyone folding and
  /// may still show; the table waits for them.
  bool _othersMayShow(PokerHand h) => false;

  /// Online: someone else turned their cards up (hand index [i]) after
  /// the hand: up they go, and the table stays on them a while to look.
  void _othersShowed(PokerHand h, int i) {
    final seat = game.handSeats[i];
    if (seat == 0 || revealed.contains(seat)) return;
    revealed.add(seat);
    reads.reveal(h, game.handSeats, i);
    Sound.play(Sfx.place);
    if (h.showable == i && isBotSeat(seat)) {
      switch (heldAtEnd(h, i)) {
        case Held.nothing:
          _say(seat, Talk.showBluff, chance: 0.85);
        case Held.monster:
          _say(seat, Talk.showStrong, chance: 0.7);
        case Held.something:
      }
    }
    if (phase != TablePhase.payout) return _notify();
    if (waitingForYou && secondsLeft != null) {
      // The showdown's countdown: time to see them before it moves on.
      secondsLeft = max(secondsLeft!, seeShown ~/ 1000);
    } else if (!waitingForYou) {
      _after(seeShown, _endHand);
    }
    _notify();
  }

  /// What a person who showed too late for the table to turn their
  /// cards up says instead: "I had the King of spades and the 7 of hearts".
  static String shownLine(List<PlayingCard> cards) {
    String name(PlayingCard c) {
      final r = switch (c.rank) {
        14 => 'Ace',
        13 => 'King',
        12 => 'Queen',
        11 => 'Jack',
        _ => '${c.rank}',
      };
      return 'the $r of ${c.suit.name}';
    }

    if (cards.length == 5) return 'I had ${evaluateHand(cards).describe().toLowerCase()}';
    return 'I had ${cards.map(name).join(' and ')}';
  }

  /// How long shown cards stay up for everyone to see (milliseconds).
  static const seeShown = 4000;

  /// You may turn your cards up after a hand (not watching, nor where
  /// nobody else would see them).
  bool get _mayShow => !spectating;

  /// You've read the result: on to the next hand.
  void nextHand() {
    if (!waitingForYou) return;
    waitingForYou = false;
    secondsLeft = null;
    _countdown?.cancel();
    _endHand();
  }

  /// A hand's chips are settled (online: on to the next hand's moves).
  void _handEnded() {}

  void _endHand() {
    final h = hand!;
    if (isCash && !spectating) {
      if (handPlayer(0) case final p?) _cashHand(p.stack - p.startStack, id: _handId);
    }
    justBusted = game.finishHand();
    // (The Final Table's bosses have their own words: _finaleTalk.)
    for (final seat in justBusted) {
      if (!finale) _say(seat, Talk.bust, chance: 0.8);
    }
    _noteBusts(h);
    _handEnded();
    _betweenHands();
    if (!(game.isOver || _youBusted)) afterHand?.call();
    if (game.isOver || _youBusted) {
      // The tournament: the big win, or the big loss.
      Sound.play(yourPlace == 1 ? Sfx.winBig : Sfx.loseBig);
      phase = TablePhase.finished;
      _notify();
      return;
    }
    _newHand();
  }

  /// What the pot's winners get told: "Finn wins 1,240 with Two pair".
  List<String> resultLines() {
    final h = hand;
    final r = h?.result;
    if (h == null || r == null) return const [];
    final lines = <String>[];
    for (final (k, pot) in r.pots.indexed) {
      // A side pot only one player is in is an uncalled bet coming back.
      if (k > 0 && pot.eligible.length == 1) continue;
      final names = pot.winners
          .map((i) => game.handSeats[i] == 0 && !spectating ? 'You' : personas[game.handSeats[i]].name)
          .toList();
      final who = names.length == 1
          ? names.first
          : '${names.sublist(0, names.length - 1).join(', ')} & ${names.last}';
      // No blinds and nobody else paid to play: the money just goes back.
      if (h.toPlay > 0 && !r.showdown && pot.winners.length == 1) {
        final w = h.players[pot.winners.single];
        if (pot.amount == w.committed) {
          final you = names.first == 'You';
          lines.add(
            pot.amount == 0
                ? 'Nobody else stayed in'
                : 'Nobody else stayed: ${names.first} ${you ? 'take' : 'takes'} ${chips(pot.amount)} back',
          );
          continue;
        }
      }
      final wins = names.length == 1 ? (names.first == 'You' ? 'win' : 'wins') : 'split';
      final what = k == 0 ? '' : ' (side pot)';
      final how = pot.hand == null ? '' : ' with ${pot.hand!.describe()}';
      lines.add('$who $wins ${chips(pot.amount)}$what$how');
    }
    return lines;
  }

  /// The winning five cards of the main pot at a showdown.
  Set<PlayingCard> winningCards() {
    final hand = this.hand?.result?.pots.first.hand;
    return hand == null ? const {} : hand.cards.toSet();
  }

  /// Your hand for the cheat sheet: its rank and the cards that make it
  /// (your best five, or just your two cards before the flop).
  ({HandCategory category, bool royal, List<PlayingCard> cards})? yourHand() {
    final me = handPlayer(0);
    final h = hand;
    if (me == null || h == null || me.hole.length < 2 || me.hole.any((c) => c.isHidden)) return null;
    if (me.hole.length + h.board.length >= 5) {
      final v = evaluateHand([...me.hole, ...h.board]);
      final royal = v.category == HandCategory.straightFlush && v.ranks.first == 14;
      return (category: v.category, royal: royal, cards: v.cards);
    }
    final pair = me.hole[0].rank == me.hole[1].rank;
    return (category: pair ? HandCategory.pair : HandCategory.highCard, royal: false, cards: me.hole);
  }

  /// Your hand in words: "Pocket Jacks", "Two pair, Kings and Sevens".
  String? yourHandName() {
    final me = handPlayer(0);
    final h = hand;
    if (me == null || h == null || me.hole.length < 2 || me.hole.any((c) => c.isHidden)) return null;
    if (me.hole.length + h.board.length >= 5) return evaluateHand([...me.hole, ...h.board]).describe();
    final a = me.hole[0], b = me.hole[1];
    if (a.rank == b.rank) return 'Pocket ${rankPlural(a.rank)}';
    final hi = max(a.rank, b.rank), lo = min(a.rank, b.rank);
    return '${rankName(hi)}-${rankName(lo)}${a.suit == b.suit ? ' suited' : ''}';
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _countdown?.cancel();
    for (final t in [..._talkTimers.values, ..._scriptTimers]) {
      t.cancel();
    }
    super.dispose();
  }
}
