import 'dart:async';
import 'dart:math';

import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/thought.dart';
import 'package:duel_engine/sunk/sunk.dart';
import 'package:duel_engine/sunk/sunk_bot.dart';
import '../../../core/session/auto_skip.dart';
import 'package:flutter/foundation.dart';

import '../../../core/avatars/faces.dart';
import '../../../core/online/online_link.dart';
import '../../../core/recap/recap.dart';
import '../../../core/session/away.dart';
import '../../../core/session/think_ahead.dart';
import '../../../core/session/bot_game_save.dart';
import '../../../core/sound/sound.dart';
import '../sunk_notes.dart';

/// What the ghost (Captain Boo, keeper of the wreck) is doing.
enum GhostMood { idle, watching, laughing, spooking, sulking, cheering }

/// Runs Sunk: against bots here, or with your party (the referee deals the
/// sea; this table replays its log from the cards turned up so far). Seat 0
/// is you. A move's events are shown one at a time ([view] is the table as
/// it stood after the one on show): a card turned up, kept or left in the
/// drift, a sinking, Captain Boo's fright.
class SunkController extends ChangeNotifier implements Resumable {
  SunkController({
    int bots = 2,
    this.difficulty = Difficulty.normal,
    this.rounds = sunkRounds,
    this.pace = 1,
    this.you = const Persona.you(),
    Random? rng,
    this.link,
    Map<String, Object?>? saved,
    this.wantsIntro,
  }) : _rng = rng ?? Random() {
    final l = link;
    if (l != null) {
      personas = l.personas(you);
      final n = l.n;
      game = SunkGame(
        players: n,
        sea: const [],
        rounds: l.state['rounds'] as int? ?? sunkRounds,
        first: l.local(l.state['first']! as int),
        track: true,
      );
      game.source = _fromServer;
      game.begin();
      final bots = (l.party.match?['bots'] as List?) ?? const [];
      _botSeats = {
        for (var p = 0; p < n; p++)
          if (bots.length > l.order![l.pos(p)] && bots[l.order![l.pos(p)]] != null) p,
      };
      l.party.addListener(_heard);
      // Back at a game already going: straight to where it is.
      for (var m = l.next(); m != null; m = l.next()) {
        l.cursor++;
        _apply(m);
      }
      // (kept for the end card's recap)
      _caughtUp = [...game.events];
      game.events.clear();
      game.views.clear();
      _askIntro(block: false);
    } else {
      // A save from the first rules can't be played on: start afresh.
      final ok = saved != null && saved['rules'] == sunkRules;
      personas = ok ? personasFromJson(saved['personas'], you) : [you, ...Persona.bots(bots, _rng)];
      try {
        _start(ok ? saved : null);
      } on Object {
        _start();
      }
      if (_askIntro(block: true)) return;
    }
    _after(700, _step);
  }

  final Difficulty difficulty;
  final int rounds;
  final double pace;
  final Persona you;
  final OnlineLink? link;

  /// Watching the party's game (not seated): every seat dives from the
  /// log, seat 0 (the host's) included; nothing to tap.
  bool get watching => link?.watching ?? false;

  /// Seat [p] is you (never, watching).
  bool isYou(int p) => p == 0 && !watching;
  final Random _rng;

  /// Whether the first-game walkthrough should show (an account's first
  /// game of Sunk).
  final bool Function()? wantsIntro;

  late List<Persona> personas;
  late SunkGame game;
  late List<SunkBot?> _bots;
  Set<int> _botSeats = {};

  /// The walkthrough's on show (a bot game waits for it).
  bool intro = false;
  bool _introBlocks = false;

  /// The card just turned up, and whose it is (-1: the drift's first card).
  SunkCard? flipped;
  int flipFor = -1;
  bool flipScared = false;
  int flips = 0;

  /// A sinking, a save, a surfacing, Captain Boo, a new round on show.
  SunkEvent? showing;
  int shows = 0;

  /// The kept card on its way into a bag.
  SunkKept? kept;
  int keeps = 0;

  /// Times a new card has gone face up in the drift (it slides in).
  int drifts = 0;

  GhostMood mood = GhostMood.idle;
  String? ghostSays;
  int ghostSaid = 0;

  /// Who's thinking.
  int? thinking;

  /// Each seat's last line.
  final Map<int, String> speech = {};
  int speechId = 0;

  /// The table as it stood after the event on show (null: as it is now).
  SunkView? _shown;
  SunkView? _live;
  int _liveAt = -1;

  /// What the table shows.
  SunkView get view {
    final s = _shown;
    if (s != null) return s;
    final mark = game.events.length * 1000 + game.turn * 10 + (game.offer == null ? 0 : 1);
    if (_live == null || _liveAt != mark) {
      _live = SunkView(game);
      _liveAt = mark;
    }
    return _live!;
  }

  /// Busy showing what happened.
  bool _playing = false;

  /// Your move's on its way.
  bool _sent = false;

  Timer? _timer;
  var _disposed = false;

  /// Events of a game rejoined online, before this table caught up.
  List<SunkEvent> _caughtUp = const [];

  /// Specials explained once each per game, the first time they turn up.
  final Set<SunkKind> _met = {};

  GameRecap? _recap;
  SunkGame? _recapOf;

  /// The finished game for the end card: places, points, how everyone
  /// dived (made once per game, so it's written down once).
  GameRecap? get recap {
    final g = game;
    if (!g.isOver) return null;
    if (_recap != null && identical(_recapOf, g)) return _recap;
    final traits = sunkTraits(g, before: _caughtUp);
    final places = placesFrom(g.scores);
    final seats = [for (var p = 0; p < players; p++) p]..sort((a, b) => places[a].compareTo(places[b]));
    _recapOf = g;
    return _recap = GameRecap(
      gameId: 'sunk',
      title: 'Sunk',
      difficulty: online ? null : difficulty,
      online: online,
      drawn: g.winners.length > 1,
      notes: const SunkNotes(),
      players: [
        for (final p in seats)
          RecapPlayer(
            who: personas[p],
            place: places[p],
            line: '${g.scores[p]} pts',
            traits: traits[p],
            you: isYou(p),
            bot: isBot(p),
          ),
      ],
    );
  }

  int get players => game.players;
  bool get online => link != null;
  bool isBot(int p) => _botSeats.contains(p);

  bool get yourTurn =>
      !game.isOver &&
      isYou(game.turn) &&
      game.diving(0) &&
      !_playing &&
      !_sent &&
      !(intro && _introBlocks) &&
      (link == null || link!.next() == null);

  bool get canDive => yourTurn && game.offer == null;
  bool get choosing => yourTurn && game.offer != null;

  /// Who dives after [p] (null: nobody else is down; [p] again if alone).
  int? nextDiver(int p) {
    for (var i = 1; i <= players; i++) {
      final q = (p + i) % players;
      if (game.diving(q)) return q;
    }
    return null;
  }

  /// The sea's seed, who went first, the bots' styles and every move so
  /// far (bot games): the whole game, to play back.
  int _seed = 0, _first = 0;
  final List<Map<String, Object?>> _moves = [];

  @override
  int get saveMark => _moves.length;

  @override
  Map<String, Object?>? snapshot() => online || game.isOver
      ? null
      : {
          'rules': sunkRules,
          'seed': _seed,
          'first': _first,
          'personas': personasToJson(personas),
          'styles': [for (final b in _bots) b?.style.name],
          'moves': [..._moves],
        };

  /// Plays [c] for whoever's turn it is (and keeps it, in a bot game).
  void _choose(SunkChoice c) {
    if (!online) _moves.add(c.toJson());
    sunkPlay(game, c);
  }

  void _start([Map<String, Object?>? saved]) {
    _caughtUp = const [];
    _met.clear();
    _seed = saved?['seed'] as int? ?? newSeed(_rng);
    _first = saved?['first'] as int? ?? _rng.nextInt(personas.length);
    final styles = (saved?['styles'] as List?) ?? const [];
    // The sea's own shuffles, so a game played back deals the same cards.
    final sea = Random(_seed);
    game = SunkGame(
      players: personas.length,
      sea: sunkDeck()..shuffle(sea),
      rounds: rounds,
      first: _first,
      track: true,
    )..reshuffle = (c) => c.shuffle(sea);
    game.begin();
    _bots = [
      for (var p = 0; p < personas.length; p++)
        p == 0
            ? null
            : SunkBot(
                me: p,
                difficulty: difficulty,
                style: p < styles.length
                    ? SunkStyle.values.asNameMap()[styles[p]] ?? SunkStyle.values[p % 3]
                    : SunkStyle.values[(p + _rng.nextInt(3)) % 3],
                rng: _rng,
              ),
    ];
    _botSeats = {for (var p = 1; p < personas.length; p++) p};
    _moves.clear();
    // Picked up again: every move so far, at once.
    for (final m in saved == null ? const <Map<String, Object?>>[] : movesOf(saved)) {
      _choose(SunkChoice.fromJson(m));
    }
    // (kept for the end card's recap)
    _caughtUp = [...game.events];
    game.events.clear();
    game.views.clear();
    speech.clear();
    flipped = null;
    kept = null;
    showing = null;
    _shown = null;
    mood = GhostMood.idle;
    _say(_pick(['Welcome to my wreck…', 'Treasure? Oh, there\'s treasure.', 'Dive, if you dare!']));
  }

  void playAgain() {
    if (online) return;
    _timer?.cancel();
    _start();
    _after(600, _step);
    _notify();
  }

  /// Shows the walkthrough if it's wanted; [block]: the game waits for it.
  bool _askIntro({required bool block}) {
    if (!(wantsIntro?.call() ?? false)) return false;
    intro = true;
    _introBlocks = block;
    return block;
  }

  /// The walkthrough's been read (or skipped).
  void closeIntro() {
    if (!intro) return;
    intro = false;
    if (_introBlocks) {
      _introBlocks = false;
      _after(400, _step);
    }
    _notify();
  }

  /// [ms] as it'll be waited: a bot's turn goes quicker with [AutoSkip].
  int _rush(int ms) {
    if (link != null) return ms;
    return !isYou(game.turn) && !game.isOver && !intro ? AutoSkip.ms(ms) : ms;
  }

  void _after(int ms, VoidCallback f) {
    _timer?.cancel();
    _timer = GameTimer(Duration(milliseconds: (_rush(ms) * pace).round()), () {
      if (!_disposed) f();
    });
  }

  /// [_after], with [thought] worked out meanwhile.
  void _think<M>(int ms, Thought<M> thought, void Function(M) f) {
    _timer?.cancel();
    _timer = ThinkAhead(thought, Duration(milliseconds: (_rush(ms) * pace).round()), (m) {
      if (!_disposed) f(m);
    });
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  String _pick(List<String> lines) => lines[_rng.nextInt(lines.length)];

  void _say(String s) {
    ghostSays = s;
    ghostSaid++;
  }

  void _speak(int p, String s) {
    speech[p] = s;
    speechId++;
  }

  String name(int p) => isYou(p) ? 'You' : personas[p].name;

  /// [p]'s name, in the middle of a sentence ("your" / "Sam's").
  String whose(int p) => isYou(p) ? 'your' : '${personas[p].name}\'s';

  // --- Online ----------------------------------------------------------------------

  int _takenAt = 0;

  SunkCard? _fromServer() {
    final taken = (link!.state['taken'] as List?) ?? const [];
    if (_takenAt >= taken.length) return null;
    final id = taken[_takenAt++];
    return id == null ? null : SunkCard.parse(id as String);
  }

  void _heard() {
    if (_disposed) return;
    _notify();
  }

  /// Plays a logged move.
  void _apply(Map<String, Object?> m) => sunkPlay(game, SunkChoice.fromJson(m));

  // --- The table moves on ------------------------------------------------------

  void _step() {
    if (_disposed || (intro && _introBlocks)) return;
    if (game.isOver) return _finish();
    final l = link;
    if (l != null) {
      final m = l.next();
      if (m == null) {
        l.waiting = _step;
        if (isYou(game.turn) && game.diving(0)) _yourTurn();
        _notify();
        return;
      }
      final p = m['p']! as int;
      final think = isBot(p) ? 600 + ((m['tempo'] as int? ?? 40) * 14) : 250;
      thinking = isYou(p) ? null : p;
      _notify();
      _after(isYou(p) ? 0 : think, () {
        thinking = null;
        l.cursor++;
        _sent = false;
        final before = game.events.length;
        _apply(m);
        _play(before);
      });
      return;
    }
    final p = game.turn;
    if (p == 0) {
      _yourTurn();
      _notify();
      return;
    }
    final bot = _bots[p]!;
    final choice = bot.difficulty == Difficulty.extraHard ? bot.think(game) : Settled(bot.decide(game));
    thinking = p;
    _notify();
    final ms = game.offer != null
        ? 500 + (bot.tempo(game) * 700).round()
        : 550 + (bot.tempo(game) * 1300).round();
    _think(ms, choice, (choice) {
      thinking = null;
      if (choice.kind == 'surface' && game.worth(p) >= 18 && _rng.nextDouble() < 0.5) {
        _speak(p, _pick(['I\'m out!', 'Up I go.', 'Enough for me.', 'Air!']));
      }
      final before = game.events.length;
      _choose(choice);
      _play(before);
    });
  }

  void _yourTurn() {
    mood = GhostMood.watching;
    Sound.play(Sfx.yourTurn, gain: 0.6);
  }

  /// Shows the events from [from] on, one at a time, then moves on.
  void _play(int from) {
    _playing = true;
    final list = game.events.sublist(from);
    final views = game.views.length == game.events.length ? game.views.sublist(from) : null;
    var i = 0;
    void next() {
      if (_disposed) return;
      if (i >= list.length) {
        _playing = false;
        _shown = null;
        showing = null;
        if (game.offer == null) flipped = null;
        kept = null;
        _notify();
        _after(250, _step);
        return;
      }
      _shown = views?[i];
      final ms = _show(list[i++]);
      _notify();
      _after(ms, next);
    }

    next();
  }

  /// Puts [e] on show; how long it stays.
  int _show(SunkEvent e) {
    switch (e) {
      case SunkFlipped(:final card, :final player, :final scared):
        flipped = card;
        flipFor = player;
        flipScared = scared;
        flips++;
        kept = null;
        if (player >= 0) showing = null;
        if (player < 0) drifts++;
        Sound.play(Sfx.deal);
        if (card.isTreasure && card.value >= 7) mood = GhostMood.sulking;
        if (card.kind == SunkKind.air && _met.add(SunkKind.air)) {
          _say('Spare Air? It saves you from one sinking…');
          return 1500;
        }
        return player < 0 ? 450 : (scared ? 650 : 800);
      case SunkChoosing():
        return 200;
      case SunkKept(:final card, :final fromDrift):
        kept = e;
        keeps++;
        if (fromDrift) drifts++;
        flipped = null;
        Sound.play(card.kind == SunkKind.air ? Sfx.collect : Sfx.place, gain: 0.8);
        return 500;
      case SunkBusted(:final player, :final lost, :final scared):
        showing = e;
        shows++;
        if (!scared) drifts++;
        flipped = null;
        mood = GhostMood.laughing;
        _say(
          lost >= 20
              ? _pick(['HA! It\'s mine again!', 'Glug glug glug…', 'Back to the deep with you!'])
              : _pick(['Hehehe.', 'Sunk!', 'Too greedy!']),
        );
        Sound.play(isYou(player) ? Sfx.loseSmall : Sfx.clash);
        if (!isYou(player) && isBot(player) && _rng.nextDouble() < 0.6) {
          _speak(player, _pick(['NO!', 'Ugh, a ${e.card.value}!', 'Glub.']));
        }
        return 1500;
      case SunkSaved():
        showing = e;
        shows++;
        if (flipFor == e.player && !flipScared) drifts++;
        flipped = null;
        Sound.play(Sfx.pot, gain: 0.7);
        _say(_pick(['A spare tank? Cheater…', 'Lucky breath.']));
        return 1200;
      case SunkSurfaced(:final player, :final points, :final haul):
        showing = e;
        shows++;
        mood = haul ? GhostMood.sulking : GhostMood.idle;
        if (haul) _say(_pick(['Six treasures?! My wreck!', 'A full haul?! Rude.']));
        Sound.play(isYou(player) ? (points >= 30 ? Sfx.winMedium : Sfx.winSmall) : Sfx.chips);
        return haul ? 1500 : 900;
      case SunkBoo(:final victims):
        showing = e;
        shows++;
        mood = GhostMood.spooking;
        _say(
          _met.add(SunkKind.boo) && victims.isNotEmpty
              ? 'BOO! Everyone else, flip one. No choosing!'
              : 'BOO!',
        );
        Sound.play(Sfx.tension);
        return victims.isEmpty ? 900 : 1300;
      case SunkRoundOver():
        showing = e;
        shows++;
        mood = GhostMood.idle;
        flipped = null;
        speech.clear();
        if (!game.isOver) {
          _say(_pick(['Again! Dive again!', 'Back down you come…', 'More treasure for me to guard…']));
        }
        Sound.play(Sfx.shuffle, gain: 0.6);
        return 1700;
      case SunkReshuffled():
        showing = e;
        shows++;
        _say('Back into the sea it all goes…');
        Sound.play(Sfx.shuffle, gain: 0.6);
        return 1000;
    }
  }

  void _finish() {
    final you = game.winners.any(isYou);
    mood = you || watching ? GhostMood.sulking : GhostMood.cheering;
    _say(
      you
          ? 'You\'ve emptied my wreck…'
          : watching
          ? '${name(game.winners.first)} has emptied my wreck…'
          : 'The deep wins again!',
    );
    Sound.play(you || watching ? Sfx.winBig : Sfx.loseBig);
    _notify();
  }

  // --- Your moves -----------------------------------------------------------------

  void dive() {
    if (canDive) _mine({'kind': 'dive'});
  }

  void surface() {
    if (canDive && game.bags[0].isNotEmpty) _mine({'kind': 'surface'});
  }

  /// Keep the drift card ([drift]) or the one you just turned up.
  void keep({required bool drift}) {
    if (choosing) _mine({'kind': 'pick', 'drift': drift});
  }

  void _mine(Map<String, Object?> m) {
    mood = GhostMood.idle;
    final l = link;
    if (l == null) {
      final before = game.events.length;
      _choose(SunkChoice.fromJson(m));
      _play(before);
      return;
    }
    // Online the referee turns the card up: wait for it to come back.
    _sent = true;
    _notify();
    unawaited(
      l.party.move({...m}).then((e) {
        if (e != null && !_disposed) {
          _sent = false;
          l.onReset?.call();
        }
      }),
    );
  }

  /// The chance your next dive sinks you.
  double get risk => game.bustChance(0);

  // --- Words ---------------------------------------------------------------------

  String commentary() {
    final g = game;
    if (g.isOver && !_playing) {
      final w = g.winners;
      if (w.length > 1) return 'A tie on ${g.scores[w.first]}: ${w.map(name).join(' & ')}.';
      return isYou(w.single)
          ? 'You win with ${g.scores[0]}!'
          : '${name(w.single)} wins with ${g.scores[w.single]}.';
    }
    final s = showing;
    if (_playing && s != null) {
      return switch (s) {
        SunkBusted(:final player, :final card, :final lost, :final scared) =>
          '${name(player)} ${scared ? 'got a fright: a' : 'found only a'} second ${card.value}: sunk!'
              '${lost > 0 ? ' $lost lost.' : ''}',
        SunkSaved(:final player) =>
          '${name(player)} ${isYou(player) ? 'breathe' : 'breathes'} from a Spare Air tank: saved!',
        SunkSurfaced(:final player, :final points, :final haul) =>
          '${name(player)} ${isYou(player) ? 'surface' : 'surfaces'} with $points'
              '${haul ? ': six different, a full haul (+$sunkHaulBonus)!' : '.'}',
        SunkBoo(:final victims) =>
          victims.isEmpty
              ? 'Captain Boo! Nobody else is down there to scare.'
              : 'Captain Boo! Everyone else still diving must flip a card and keep it.',
        SunkRoundOver(:final round) =>
          g.isOver ? 'That was the last round!' : 'Everyone\'s up. Round ${round + 1} of ${g.rounds}!',
        SunkReshuffled() => 'The sea ran dry: the wreck\'s cards are shuffled back in.',
        _ => '',
      };
    }
    final k = kept;
    if (_playing && k != null) {
      final what = k.card.isTreasure ? 'the ${k.card.value}' : 'Spare Air';
      final left = k.left;
      return '${name(k.player)} ${isYou(k.player) ? 'keep' : 'keeps'} $what'
          '${left == null || k.scared ? '.' : ', leaving ${_label(left)} in the drift.'}';
    }
    if (_sent) return 'Diving…';
    if (!watching && !g.diving(0)) {
      return g.state[0] == SunkState.busted
          ? 'You sank this round. Watching the others…'
          : 'You\'re up on the boat. Watching the others…';
    }
    if (choosing) {
      final next = nextDiver(0);
      return 'Keep one. The other stays face up'
          '${next == null || next == 0 ? ' (for your next dive)' : ' for ${personas[next].name}'}.';
    }
    if (yourTurn) {
      final w = g.worth(0);
      if (w == 0) return 'Your dive: flip a card from the sea.';
      if (g.keeps(0, g.drift)) return 'Bag: $w. The drift card fits your bag, so a dive is safe.';
      if (g.air[0] > 0) return 'Bag: $w. Your Spare Air makes this dive safe.';
      return 'Bag: $w. ${(risk * 100).round()}% chance a dive sinks you. Dive or surface?';
    }
    final t = thinking ?? g.turn;
    return '${name(t)} ${isYou(t) ? 'are' : 'is'} diving…';
  }

  static String _label(SunkCard c) => switch (c.kind) {
    SunkKind.treasure => 'a ${c.value}',
    SunkKind.air => 'Spare Air',
    SunkKind.boo => 'Captain Boo',
  };

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    link?.party.removeListener(_heard);
    super.dispose();
  }
}
