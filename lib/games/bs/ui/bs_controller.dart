import 'dart:async';
import '../../../core/session/bot_game_save.dart';
import '../../../core/session/away.dart';
import '../../../core/session/think_ahead.dart';
import 'dart:math';

import 'package:duel_engine/bs/bs.dart';
import 'package:duel_engine/bs/bs_bot.dart';
import 'package:duel_engine/bs/bs_phone.dart';
import 'package:duel_engine/bs/bs_study.dart';
import 'package:duel_engine/bs/bs_talk.dart';
import 'package:duel_engine/cards.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/study.dart';
import 'package:duel_engine/thought.dart';
import '../../../core/session/auto_skip.dart';
import 'package:flutter/foundation.dart';

import '../../../core/avatars/faces.dart';
import '../../../core/online/online_link.dart';
import '../../../core/recap/recap.dart';
import '../../../core/sound/sound.dart';
import '../../../core/web/desktop.dart';
import '../bs_notes.dart';

enum BsStage {
  dealing,

  /// Cards going down, answers coming in.
  playing,

  /// Someone called: the cards turn up and the pile goes to whoever was wrong.
  reveal,

  over,
}

/// Seats for flights: players are 0 up, these are the middle.
const bsPileSeat = -1, bsGhostSeat = -2;

/// Cards crossing the table (face down unless [cards] are shown).
class BsFlight {
  const BsFlight(this.id, {required this.from, required this.to, required this.count, this.cards});

  final int id;
  final int from, to;
  final int count;

  /// Face up (fours going to the Ghost), else null.
  final List<PlayingCard>? cards;
}

/// Runs a game of BS: with your party (the referee deals and keeps the
/// log; this table plays it back with your own cards) or against bots
/// here. Seat 0 is you.
class BsController extends ChangeNotifier implements Resumable {
  /// Where the keyboard is in your hand (← →).
  final focus = HandFocus();

  BsController({
    int bots = 2,
    this.difficulty = Difficulty.normal,
    this.pace = 1,
    this.you = const Persona.you(),
    Random? rng,
    this.link,
    this.wantsIntro,
    this.studied,
    Map<String, Object?>? saved,
  }) : _rng = rng ?? Random() {
    final l = link;
    if (l != null) {
      personas = l.personas(you);
      final bots = (l.party.match?['bots'] as List?) ?? const [];
      _botSeats = {
        for (var p = 0; p < l.n; p++)
          if (bots.length > l.order![l.pos(p)] && bots[l.order![l.pos(p)]] != null) p,
      };
      l.party.addListener(_heard);
      _startOnline();
    } else {
      personas = saved == null
          ? [you, ...Persona.bots(bots, _rng)]
          : personasFromJson(saved['personas'], you);
      _start(saved);
    }
  }

  /// The deck's seed, who went first, the bots' styles and every play and
  /// answer so far (bot games): the whole game, to play back.
  int _seed = 0, _first = 0;
  final List<Map<String, Object?>> _moves = [];

  void _record(Map<String, Object?> m) {
    if (link == null) _moves.add(m);
  }

  @override
  int get saveMark => Object.hash(round, _moves.length);

  @override
  Map<String, Object?>? snapshot() => online || game.isOver
      ? null
      : {
          'seed': _seed,
          'first': _first,
          'personas': personasToJson(personas),
          'styles': [for (final b in _bots) b?.style.name],
          'moves': [..._moves],
          if (difficulty == Difficulty.extraHard) 'study': _study.toJson(),
        };

  /// What the bots know of how you play, from the games before this one
  /// (bot games; it only changes how Extra Hard plays). Asked for at each
  /// new game; a saved game keeps its own.
  final StudyNotes Function()? studied;
  StudyNotes _study = StudyNotes();
  BsStudy _watch = BsStudy();

  void _play(int p, List<PlayingCard> cards) {
    game.play(p, cards);
    _watch.follow(game);
    _record({
      'p': p,
      'kind': 'play',
      'cards': [for (final c in cards) '$c'],
    });
  }

  void _answerFor(int p, bool call) {
    game.answer(p, call: call);
    _watch.follow(game);
    _record({'p': p, 'kind': 'answer', 'call': call});
  }

  final Difficulty difficulty;
  final double pace;
  final Persona you;
  final OnlineLink? link;
  final Random _rng;

  /// Whether the first-time explainer [id] should still be shown
  /// (`ghost`: meet the Ghost; `feed`: a Ghost turn). Null: never.
  final bool Function(String id)? wantsIntro;

  /// The explainer on screen, if any. Bot games wait for [closeIntro];
  /// online the table goes on underneath.
  String? intro;

  /// For the `feed` explainer: the rank that went to the Ghost and whose turn it is.
  int introRank = 0, introSeat = 0;
  VoidCallback? _resume;
  final Set<String> _intros = {};

  late List<Persona> personas;
  late BsGame game;
  BsPhone? _phone;
  List<BsBot?> _bots = const [];
  Set<int> _botSeats = {};

  BsStage stage = BsStage.dealing;

  /// Bumped per deal (animation keys).
  int round = 0;

  /// The cards you've picked to play.
  final Set<PlayingCard> selected = {};

  /// What each seat said last; the Ghost speaks as [bsGhostSeat].
  final Map<int, String> speech = {};
  int speechId = 0;

  /// Who's thinking (dots over them).
  int? thinking;

  final List<BsFlight> flights = [];
  var _flightId = 0;

  /// Four of a kind just handed to the Ghost (the pop): seat, rank, id.
  (int, int, int)? bookPop;
  var _bookId = 0;

  /// The call being shown: who called, the play, cards turned so far,
  /// whether the verdict's out.
  BsResolved? reveal;
  int turned = 0;
  bool verdict = false;

  /// Your answer window: bumped per window (the countdown restarts).
  int window = 0;
  bool _answered = false;
  Timer? _answerTimer;

  /// How long you get to call BS.
  Duration get answerTime => Duration(milliseconds: (6000 * pace).round());

  Timer? _timer;
  var _disposed = false;
  var _seen = 0;

  /// Calls shown so far (seeds reactions, the same on every phone).
  var _calls = 0;

  int get players => game.players;
  bool get online => link != null;
  bool isBot(int p) => _botSeats.contains(p);

  /// Plays your own hand proved were lies (more claimed than you left
  /// out there), for the recap.
  final Set<BsPlay> _proven = {};

  GameRecap? _recap;
  BsGame? _recapOf;

  /// The finished game for the end card: the winner, then fewest cards
  /// left; how everyone played (made once per game, so it's written down
  /// once).
  GameRecap? get recap {
    if (!game.isOver) return null;
    final r = _recap;
    if (r != null && identical(_recapOf, game)) return r;
    final traits = bsTraits(game, told: stats.told, proven: _proven);
    final left = [for (final h in game.hands) h.length];
    final places = placesFrom(left, lowWins: true, winner: game.winner);
    _recapOf = game;
    final study = online ? null : _watch.learn(studied?.call() ?? _study);
    return _recap = GameRecap(
      gameId: 'bs',
      title: 'BS',
      difficulty: online ? null : difficulty,
      online: online,
      notes: const BsNotes(),
      study: study,
      learned: study != null && difficulty == Difficulty.extraHard ? BsStudy.words(study) : null,
      players: [
        for (final p in [for (var p = 0; p < players; p++) p]..sort((a, b) => places[a].compareTo(places[b])))
          RecapPlayer(
            who: personas[p],
            place: places[p],
            line: p == game.winner ? 'Out' : '${left[p]} ${left[p] == 1 ? 'card' : 'cards'} left',
            traits: traits[p],
            you: p == 0,
            bot: isBot(p),
          ),
      ],
    );
  }

  /// Online: moves waiting to be shown (it isn't really your turn yet).
  bool get _pending => link != null && link!.next() != null;

  bool get yourTurn => stage == BsStage.playing && game.canPlay(0) && thinking == null && !_pending;

  /// The rank to play has gone to the Ghost: give it one card.
  bool get feeding => game.ghostTurn;

  /// You can call BS on the play just made.
  bool get canAnswer =>
      stage == BsStage.playing &&
      !_answered &&
      !_answeredThere &&
      game.canAnswer(0) &&
      thinking == null &&
      !_pending;

  /// Online: the referee already has your answer to this play (from another
  /// go at this screen, or the clock ran out).
  bool get _answeredThere {
    final mine = link?.party.mine;
    return mine != null && mine['answer'] != null && mine['at'] == game.plays;
  }

  void _start([Map<String, Object?>? saved]) {
    _seed = saved?['seed'] as int? ?? newSeed(_rng);
    _first = saved?['first'] as int? ?? _rng.nextInt(personas.length);
    final styles = (saved?['styles'] as List?) ?? const [];
    _study = StudyNotes.fromJson(saved?['study']) ?? studied?.call() ?? StudyNotes();
    _watch = BsStudy();
    game = BsGame.deal(personas.length, BsGame.shuffled(Random(_seed)), first: _first);
    _bots = [
      for (var p = 0; p < personas.length; p++)
        p == 0
            ? null
            : BsBot(
                me: p,
                difficulty: difficulty,
                style: p < styles.length
                    ? BsStyle.values.asNameMap()[styles[p]] ?? BsStyle.values[p % 3]
                    : BsStyle.values[(p + _rng.nextInt(3)) % 3],
                rng: _rng,
                study: difficulty == Difficulty.extraHard ? _study : null,
              ),
    ];
    _botSeats = {for (var p = 1; p < personas.length; p++) p};
    _moves.clear();
    if (saved == null) return _dealt();
    // Picked up again: every play and answer so far, at once.
    for (final m in movesOf(saved)) {
      final p = m['p']! as int;
      if (m['kind'] == 'play') {
        _play(p, [for (final c in m['cards']! as List) PlayingCard.parse('$c')]);
      } else {
        _answerFor(p, m['call'] == true);
      }
    }
    round++;
    _seen = game.events.length;
    stage = BsStage.playing;
    _after(400, _step);
  }

  void _dealt() {
    _proven.clear();
    round++;
    stage = BsStage.dealing;
    selected.clear();
    speech.clear();
    flights.clear();
    reveal = null;
    bookPop = null;
    thinking = null;
    _answered = false;
    _seen = 0;
    Sound.play(Sfx.shuffle);
    Sound.later(Sfx.deal, 500);
    _after(1700, _openingBooks);
  }

  /// Shows the explainer [id] the first time it matters. True when a bot
  /// game should wait for it ([then] runs once it's closed).
  bool _intro(String id, VoidCallback then) {
    if (intro != null || _intros.contains(id) || !(wantsIntro?.call(id) ?? false)) return false;
    _intros.add(id);
    intro = id;
    introRank = game.rank;
    introSeat = game.turn;
    if (online) {
      _notify();
      return false;
    }
    _resume = then;
    _timer?.cancel();
    _notify();
    return true;
  }

  /// The explainer's been read: the table carries on.
  void closeIntro() {
    if (intro == null) return;
    intro = null;
    final r = _resume;
    _resume = null;
    _notify();
    if (r != null) _after(250, r);
  }

  /// Fours dealt to someone go to the Ghost before anyone plays.
  void _openingBooks() {
    if (_intro('ghost', _openingBooks)) return;
    final books = game.events.whereType<BsBooked>().toList();
    _seen = game.events.length;
    stage = BsStage.playing;
    if (books.isEmpty) return _step();
    var i = 0;
    void next() {
      if (i >= books.length) return _step();
      final b = books[i++];
      _showBook(b);
      _notify();
      _after(1500, next);
    }

    next();
  }

  void playAgain() {
    if (online) return;
    _timer?.cancel();
    _answerTimer?.cancel();
    intro = null;
    _resume = null;
    _start();
    _notify();
  }

  /// [ms] as it'll be waited: a bot's turn goes quicker with [AutoSkip].
  int _rush(int ms) {
    if (link != null) return ms;
    return stage == BsStage.playing && !yourTurn && !canAnswer && !feeding ? AutoSkip.ms(ms) : ms;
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

  void _say(int seat, String text) {
    speech[seat] = text;
    speechId++;
  }

  // --- Online -------------------------------------------------------------------

  List<List<PlayingCard>> _cards(String key) => [
    for (final l in (link!.party.mine?[key] as List?) ?? const [])
      [for (final c in l as List) PlayingCard.parse('$c')],
  ];

  List<List<PlayingCard>> get _played => _cards('played');
  List<List<PlayingCard>> get _got => _cards('got');

  /// The referee's entry with its seats turned round to this phone.
  Map<String, Object?> _localize(Map<String, Object?> m) {
    final callers = m['callers'] as List?;
    if (callers == null) return m;
    return {
      ...m,
      'callers': [for (final c in callers) link!.local(c as int)],
    };
  }

  bool _waitingForCards = false;

  void _startOnline() {
    final l = link!;
    final dealt = [for (final c in (l.party.mine?['dealt'] as List?) ?? const []) PlayingCard.parse('$c')];
    if (dealt.isEmpty) {
      // Your cards aren't in yet.
      _waitingForCards = true;
      game = BsGame(hands: [for (var p = 0; p < l.n; p++) const []]);
      return;
    }
    final phone = _phone = BsPhone.start(
      players: l.n,
      first: l.local(l.state['first']! as int),
      me: 0,
      dealt: dealt,
      ghost: l.state['ghost'] as int? ?? 0,
      opening: [
        for (final b in (l.state['opening'] as List?) ?? const [])
          (l.local((b as List)[0] as int), b[1] as int),
      ],
    );
    game = phone.game;
    if (l.moves.isEmpty) return _dealt();
    // Back at a game already going: straight to where it is.
    round++;
    for (var m = l.next(); m != null; m = l.next()) {
      final e = _localize(m);
      if (!phone.ready(e, played: _played, got: _got)) break;
      l.cursor++;
      phone.apply(e, played: _played, got: _got);
    }
    _seen = game.events.length;
    stage = BsStage.playing;
    _intro('ghost', _step);
    _after(400, _step);
  }

  /// Online: something new from the referee (a move, your cards).
  void _heard() {
    if (_disposed) return;
    if (_waitingForCards) {
      if (((link!.party.mine?['dealt'] as List?) ?? const []).isEmpty) return;
      _waitingForCards = false;
      _startOnline();
      _notify();
      return;
    }
    if (_waitingForMine) {
      _waitingForMine = false;
      _step();
      return;
    }
    _notify();
  }

  bool _waitingForMine = false;

  // --- The table moves on --------------------------------------------------------

  void _step() {
    if (_disposed || stage == BsStage.over) return;
    if (game.isOver) return _finish();
    final l = link;
    if (l != null) return _stepOnline(l);
    if (game.phase == BsPhase.answer) return _answers();
    if (feeding && _intro('feed', _step)) return;
    final p = game.turn;
    if (p == 0) return _yourTurn();
    final bot = _bots[p]!;
    final feed = feeding;
    void put(List<PlayingCard> cards, int? line) {
      thinking = null;
      _play(p, cards);
      _shown(p, line);
    }

    int? lineFor(List<PlayingCard> cards) => feed
        ? null
        : bsClaimLine(bot, lied: bot.bluffed, last: cards.length == game.hands[p].length, rng: _rng);
    if (bot.difficulty == Difficulty.extraHard) {
      thinking = p;
      _notify();
      return _think(
        (feed ? 700 : 1000) + _rng.nextInt(1500),
        bot.thinkPlay(game),
        (cards) => put(cards, lineFor(cards)),
      );
    }
    final cards = bot.play(game);
    final line = lineFor(cards);
    thinking = p;
    _notify();
    _after((feed ? 700 : 1000) + (bot.tempo * 2600).round(), () => put(cards, line));
  }

  void _stepOnline(OnlineLink l) {
    // One chain at a time: whatever was waiting to wake us is this call.
    l.waiting = null;
    _waitingForMine = false;
    if (feeding && game.phase == BsPhase.play) _intro('feed', _step);
    final m = l.next();
    if (m == null) {
      l.waiting = _step;
      if (game.canPlay(0)) {
        _yourTurn();
      } else {
        if (canAnswer) _openWindow();
        _notify();
      }
      return;
    }
    final e = _localize(m);
    final phone = _phone!;
    if (!phone.ready(e, played: _played, got: _got)) {
      // Your own cards from the referee are a moment behind.
      _waitingForMine = true;
      return;
    }
    l.cursor++;
    final p = e['p']! as int;
    switch (e['kind']) {
      case 'play':
      case 'feed':
        if (p == 0) {
          // Ours, already shown (a reset: replay it).
          phone.apply(e, played: _played, got: _got);
          _seen = game.events.length;
          return _after(150, _step);
        }
        final think = isBot(p) ? 1000 + ((e['tempo'] as int? ?? 40) * 24) : 300;
        thinking = p;
        _notify();
        _after(e['kind'] == 'feed' ? 700 : think, () {
          thinking = null;
          phone.apply(e, played: _played, got: _got);
          _shown(p, e['say'] as int?);
        });
      case 'resolve':
        _closeWindow();
        phone.apply(e, played: _played, got: _got);
        _afterAnswers();
    }
  }

  /// Cards just went down (a play, or one for the Ghost).
  void _shown(int p, int? line) {
    final e = game.events.skip(_seen).toList();
    _seen = game.events.length;
    final fed = e.whereType<BsFed>().firstOrNull;
    if (fed != null) {
      flights.add(BsFlight(_flightId++, from: p, to: bsGhostSeat, count: 1));
      Sound.play(Sfx.place, gain: 0.7);
      Sound.later(Sfx.drop, 350, gain: 0.5);
      _say(bsGhostSeat, _ghostLines[_rng.nextInt(_ghostLines.length)]);
      speech.remove(p);
      _trim();
      _notify();
      if (game.isOver) return _after(1200, _finish);
      return _after(1100, _step);
    }
    final play = game.last!;
    if (p != 0 && game.count(0, play.rank) + play.count > 4) _proven.add(play);
    flights.add(BsFlight(_flightId++, from: p, to: bsPileSeat, count: play.count));
    Sound.deal(play.count, gapMs: 90);
    speech.remove(bsGhostSeat);
    final claim = bsClaim(play.count, play.rank);
    _say(p, p == 0 ? '$claim.' : bsSay(line, claim));
    _answered = false;
    _trim();
    _notify();
    if (link != null || difficulty != Difficulty.extraHard || game.phase != BsPhase.answer) {
      return _after(650, _step);
    }
    // Whether to call takes some thinking: while the cards fly.
    final on = [
      for (final q in game.waitingOn)
        if (q != 0) q,
    ];
    _think(650, Together([for (final q in on) _bots[q]!.thinkCall(game)]), (calls) {
      for (final (i, q) in on.indexed) {
        _verdicts[q] = calls[i];
      }
      _step();
    });
  }

  /// What the bots made of the play on the table (Extra Hard).
  final Map<int, bool> _verdicts = {};

  /// Answers to the play: the bots' here (secret till everyone's in), and
  /// yours if it isn't your play.
  void _answers() {
    for (final p in game.waitingOn) {
      if (p != 0) _answerFor(p, _verdicts[p] ?? _bots[p]!.call(game));
    }
    _verdicts.clear();
    if (game.phase == BsPhase.answer && game.canAnswer(0)) {
      _openWindow();
      _notify();
      return;
    }
    // Your play: a moment's suspense while they decide.
    _notify();
    _after(900 + _rng.nextInt(700), _afterAnswers);
  }

  void _openWindow() {
    if (_answerTimer != null) return;
    window++;
    Sound.play(Sfx.yourTurn, gain: 0.45);
    _answerTimer = GameTimer(answerTime, () {
      _answerTimer = null;
      if (canAnswer) believe();
    });
  }

  void _closeWindow() {
    _answerTimer?.cancel();
    _answerTimer = null;
  }

  void callBs() => _answer(true);
  void believe() => _answer(false);

  void _answer(bool call) {
    if (!canAnswer) return;
    _closeWindow();
    _answered = true;
    if (call) {
      _say(0, 'BS!');
      Sound.play(Sfx.tap);
    }
    final l = link;
    if (l != null) {
      unawaited(
        l.party.move({'kind': call ? 'call' : 'pass'}).then((e) {
          if (e != null && !_disposed && game.phase == BsPhase.answer && game.canAnswer(0)) {
            // Too late (the clock ran out) or refused: the table moves on.
            _notify();
          }
        }),
      );
      _notify();
      return;
    }
    _answerFor(0, call);
    _notify();
    _after(call ? 350 : 250, _afterAnswers);
  }

  /// The answers are in: the cards come up, or nobody called.
  void _afterAnswers() {
    final e = game.events.skip(_seen).toList();
    _seen = game.events.length;
    final r = e.whereType<BsResolved>().lastOrNull;
    if (r == null) return _step();
    if (!r.called) {
      final won = e.whereType<BsWon>().isNotEmpty;
      if (won) {
        _say(r.play.player, r.play.player == 0 ? 'I\'m out!' : 'And that\'s me out!');
        // Won from under a pile everyone saw you pick up.
        final most = game.biggestPickup[0];
        if (!online && r.play.player == 0 && most >= 10) {
          _say(1 + _calls % (players - 1), 'You picked up $most cards. And still.');
        }
        _notify();
        return _after(1400, _finish);
      }
      _notify();
      return _after(500, _step);
    }
    _calls++;
    stage = BsStage.reveal;
    reveal = r;
    turned = 0;
    verdict = false;
    speech.clear();
    for (final c in r.callers) {
      _say(c, 'BS!');
    }
    Sound.play(Sfx.tension);
    _notify();
    final books = e.whereType<BsBooked>().toList();
    final won = e.whereType<BsWon>().isNotEmpty;
    void turn() {
      if (turned < r.play.count) {
        turned++;
        Sound.play(Sfx.place, gain: 0.6);
        _notify();
        _after(300, turn);
        return;
      }
      verdict = true;
      _verdictSound(r);
      _react(r);
      _notify();
      _after(1300, () {
        // The pile goes to whoever was wrong.
        flights.add(BsFlight(_flightId++, from: bsPileSeat, to: r.taker!, count: min(r.pile, 6)));
        Sound.play(Sfx.collect);
        reveal = null;
        stage = BsStage.playing;
        speech.removeWhere((_, said) => said == 'BS!');
        _trim();
        _notify();
        var wait = 900;
        for (final (i, b) in books.indexed) {
          GameTimer(Duration(milliseconds: ((700 + i * 1300) * pace).round()), () {
            if (_disposed) return;
            _showBook(b);
            _notify();
          });
          wait += 1300;
        }
        _after(wait, won ? _finish : _step);
      });
    }

    _after(900, turn);
  }

  void _verdictSound(BsResolved r) {
    final big = r.pile >= 10;
    final taker = r.taker!;
    final caller = r.caller!;
    if (taker == 0) {
      Sound.play(big ? Sfx.loseMedium : Sfx.loseSmall);
    } else if ((caller == 0 && r.lied!) || (r.play.player == 0 && !r.lied!)) {
      Sound.play(big ? Sfx.winMedium : Sfx.winSmall);
    } else {
      Sound.play(Sfx.clash);
    }
  }

  /// A bot or two has something to say about it (seeded: the same on
  /// every phone).
  void _react(BsResolved r) {
    final rng = Random(_calls * 7919 + r.pile);
    String pick(List<String> lines) => lines[rng.nextInt(lines.length)];
    final player = r.play.player, caller = r.caller!;
    if (r.lied!) {
      if (isBot(player) && rng.nextDouble() < 0.75) {
        _say(player, pick(['Worth a try!', 'Caught.', 'Oops.', 'Fine, fine.', 'How did you know?']));
      }
      if (isBot(caller) && rng.nextDouble() < 0.6) {
        _say(
          caller,
          pick(
            // Three or four at once, and not true.
            r.play.count >= 3
                ? const ['Greedy.', 'You had me at two.']
                : const ['Knew it!', 'Pick \'em up!', 'Nice try.', 'Ha! Called it.'],
          ),
        );
      }
    } else {
      if (isBot(player) && rng.nextDouble() < 0.75) {
        _say(player, pick(['Told you!', 'Every word true.', 'Honest as ever.', 'Enjoy the cards!']));
      }
      if (isBot(caller) && rng.nextDouble() < 0.6) {
        _say(caller, pick(['Ugh.', 'I was so sure!', 'Really?!', 'Not again.']));
      }
    }
  }

  void _showBook(BsBooked b) {
    bookPop = (b.player, b.rank, _bookId++);
    flights.add(
      BsFlight(
        _flightId++,
        from: b.player,
        to: bsGhostSeat,
        count: 4,
        cards: [for (final s in Suit.values) PlayingCard(b.rank, s)],
      ),
    );
    Sound.play(Sfx.book);
    _say(bsGhostSeat, 'Four ${bsRankPlural(b.rank)}… mine!');
    _trim();
  }

  void _trim() {
    if (flights.length > 8) flights.removeRange(0, flights.length - 8);
  }

  void _finish() {
    if (stage == BsStage.over) return;
    stage = BsStage.over;
    thinking = null;
    _closeWindow();
    Sound.play(game.winner == 0 ? Sfx.winBig : Sfx.loseBig);
    _notify();
  }

  // --- Your turn -------------------------------------------------------------------

  void _yourTurn() {
    if (selected.isEmpty || !selected.every(game.hands[0].contains)) _suggest();
    Sound.play(Sfx.yourTurn, gain: 0.7);
    _notify();
  }

  /// What to start from: every card of the rank you hold; with none, the
  /// card a sharp player would bluff with (or feed the Ghost).
  void _suggest() {
    selected.clear();
    final hand = [for (final c in game.hands[0]) ?c];
    final real = hand.where((c) => c.rank == game.rank).take(bsMaxPlay);
    if (!feeding && real.isNotEmpty) {
      selected.addAll(real);
      return;
    }
    final hint = BsBot(me: 0, difficulty: Difficulty.hard, rng: Random(game.plays)).play(game);
    if (hint.isNotEmpty) selected.add(hint.first);
  }

  void toggle(PlayingCard c) {
    if (!yourTurn) return;
    if (feeding) {
      selected
        ..clear()
        ..add(c);
    } else if (!selected.remove(c)) {
      if (selected.length >= bsMaxPlay) return;
      selected.add(c);
    }
    Sound.play(Sfx.tap, gain: 0.5);
    _notify();
  }

  bool get canPlaySelected => yourTurn && (feeding ? selected.length == 1 : selected.isNotEmpty);

  /// Some of the picked cards aren't the rank.
  bool get bluffing => !feeding && selected.any((c) => c.rank != game.rank);

  void playSelected() {
    if (!canPlaySelected) return;
    final cards = sortByRank(selected);
    selected.clear();
    final l = link;
    if (l != null) {
      l.send({
        'kind': 'play',
        'cards': [for (final c in cards) '$c'],
      });
      _phone!.playMine(cards);
    } else {
      _play(0, cards);
    }
    _shown(0, null);
  }

  // --- What the screen reads ---------------------------------------------------------

  /// Your cards of the rank just claimed.
  int get heldOfClaim => game.last == null ? 0 : game.count(0, game.last!.rank);

  /// The claim can't be true: you hold too many of them.
  bool get impossible {
    final l = game.last;
    return l != null && game.phase == BsPhase.answer && heldOfClaim + l.count > 4;
  }

  /// The next turns: seat and rank, starting with the one being played (or
  /// the next one while a play's answered).
  List<(int, int)> get upcoming {
    final answering = game.phase == BsPhase.answer;
    var seat = answering ? (game.last!.player + 1) % players : game.turn;
    var rank = answering ? bsNext(game.rank) : game.rank;
    return [
      for (var i = 0; i < min(players + 1, 5); i++)
        () {
          final r = (seat, rank);
          seat = (seat + 1) % players;
          rank = bsNext(rank);
          return r;
        }(),
    ];
  }

  /// Seats that have answered the play (online: who we're waiting on).
  Set<int> get answered {
    final l = link;
    if (l == null) return {...game.answers.keys};
    return {for (final p in (l.state['answered'] as List?) ?? const []) l.local(p as int)};
  }

  /// End-of-game numbers per seat (online: the referee's, which saw every
  /// card).
  ({List<int> told, List<int> caught, List<int> good, List<int> bad, List<int> pickup}) get stats {
    final l = link;
    final s = l?.state['stats'] as Map?;
    if (l == null || s == null) {
      return (
        told: game.liesTold,
        caught: game.liesCaught,
        good: game.goodCalls,
        bad: game.badCalls,
        pickup: game.biggestPickup,
      );
    }
    List<int> local(String k) {
      final a = (s[k] as List).cast<int>();
      return [for (var p = 0; p < players; p++) a[l.pos(p)]];
    }

    return (
      told: local('liesTold'),
      caught: local('liesCaught'),
      good: local('goodCalls'),
      bad: local('badCalls'),
      pickup: local('biggestPickup'),
    );
  }

  /// Who stood out: (award, seat, why).
  List<(String, int, String)> get awards {
    final s = stats;
    final out = <(String, int, String)>[];
    int? best(int Function(int p) score) {
      int? b;
      for (var p = 0; p < players; p++) {
        if (score(p) > 0 && (b == null || score(p) > score(b))) b = p;
      }
      return b;
    }

    final liar = best((p) => (s.told[p] - s.caught[p]) * 10 + s.told[p]);
    if (liar != null && s.told[liar] - s.caught[liar] > 0) {
      final away = s.told[liar] - s.caught[liar];
      out.add(('Smoothest liar', liar, '$away ${away == 1 ? 'lie' : 'lies'} got away'));
    }
    final eye = best((p) => s.good[p] * 10 - s.bad[p]);
    if (eye != null && s.good[eye] > 0) {
      out.add(('Sharpest eye', eye, '${s.good[eye]} ${s.good[eye] == 1 ? 'lie' : 'lies'} caught'));
    }
    final pick = best((p) => s.pickup[p]);
    if (pick != null && s.pickup[pick] >= 5) {
      out.add(('Biggest pickup', pick, '${s.pickup[pick]} cards at once'));
    }
    return out;
  }

  String name(int p) => p == 0 ? 'You' : personas[p].name;

  String commentary() {
    final g = game;
    switch (stage) {
      case BsStage.dealing:
        return 'Dealing… Aces first, then 2s, 3s, all the way to Kings.';
      case BsStage.over:
        return g.winner == 0 ? 'Out of cards: you win!' : '${name(g.winner!)} ran out of cards and wins.';
      case BsStage.reveal:
        final r = reveal!;
        final who = name(r.play.player);
        if (!verdict) return '${name(r.caller!)} ${r.caller == 0 ? 'call' : 'calls'} BS on $who!';
        final cards = '${r.pile} card${r.pile == 1 ? '' : 's'}';
        return r.lied!
            ? 'A lie! $who ${r.play.player == 0 ? 'take' : 'takes'} the pile: $cards.'
            : 'True! ${name(r.caller!)} ${r.caller == 0 ? 'take' : 'takes'} the pile: $cards.';
      case BsStage.playing:
        final t = thinking;
        if (t != null) {
          return feeding
              ? '${name(t)} feeds the Ghost…'
              : '${name(t)} is putting down ${bsRankPlural(g.rank)}…';
        }
        if (g.phase == BsPhase.answer) {
          final l = g.last!;
          final claim = bsClaim(l.count, l.rank);
          if (canAnswer) return '${name(l.player)}: "$claim". Believe it, or call BS?';
          if (l.player == 0) return 'You said $claim. Will anyone call it?';
          final waiting = [
            for (final p in g.responders)
              if (p != 0 && !answered.contains(p)) name(p),
          ];
          if (online && waiting.isNotEmpty) return 'Waiting on ${waiting.join(', ')}…';
          return '${name(l.player)} said $claim…';
        }
        if (yourTurn) {
          if (feeding) {
            return 'All the ${bsRankPlural(g.rank)} are with the Ghost: give it any one card.';
          }
          final n = g.count(0, g.rank);
          return n == 0
              ? 'Your turn: ${bsRankPlural(g.rank)}. You have none… time to bluff!'
              : 'Your turn: ${bsRankPlural(g.rank)}. You have $n.';
        }
        return '${name(g.turn)} to play ${bsRankPlural(g.rank)}…';
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _answerTimer?.cancel();
    link?.party.removeListener(_heard);
    super.dispose();
  }
}

const _ghostLines = ['Ooh, for me?', 'Mmm. Delicious.', 'Mine now.', 'Thank youuu.', 'Boo! I mean, thanks.'];
