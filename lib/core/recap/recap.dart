import 'dart:math';

import 'package:duel_engine/difficulty.dart';
import 'package:duel_engine/study.dart';

import '../avatars/faces.dart';
import 'coaching.dart';
import 'mastery.dart';
import 'rating.dart';
import 'streak.dart' show RunNote;

/// How one player played one game: counts of things they did, named by
/// the game (Crazy Eights: 'eights' played, 'draws', ...). Summed over
/// games they become what the notebook remembers.
typedef Traits = Map<String, int>;

/// One player's line at the end of a game.
class RecapPlayer {
  const RecapPlayer({
    required this.who,
    required this.place,
    this.line = '',
    this.traits = const {},
    this.you = false,
    this.bot = true,
    this.level,
    this.rating,
    this.team,
  });

  final Persona who;

  /// 1 = won (ties share a place).
  final int place;

  /// The score in the game's words ("152 points", "4 books").
  final String line;
  final Traits traits;
  final bool you;
  final bool bot;

  /// A bot's own level, where they differ (null: [GameRecap.difficulty]).
  final Difficulty? level;

  /// Their rank, when it's known better than by [level] (a boss).
  final double? rating;

  /// Partners share one (Spades with four). Null: everyone for themselves.
  final int? team;
}

/// A tip for your game: something to keep doing ([good]) or to work on.
class CoachTip {
  const CoachTip(this.title, this.text, {this.good = false, this.todo});

  final String title;
  final String text;

  /// One thing to try next game (see [NextStep]).
  final String? todo;
  final bool good;
}

/// Something to chase in a game, paying [reward] pips once.
class GameFeat {
  const GameFeat(this.id, this.title, this.text, this.reward, this.check);

  /// Unique across games ('eights.sweep').
  final String id;
  final String title;
  final String text;
  final int reward;

  /// Earned by this game (you: [GameRecap.you]; [record]: your all-time
  /// record in the game, this game included).
  final bool Function(GameRecap game, PlayRecord record) check;
}

/// What a game says about play: each game fills these in from its own
/// [Traits] (see [GameNotes.forGame]).
abstract class GameNotes {
  const GameNotes();

  /// A few words each on how someone plays ("Calls BS a lot"), from one
  /// game's traits or many games' summed. Strongest first; empty when
  /// there's too little to go on.
  List<String> notes(Traits t, {required int players});

  /// Improve your game: what you did well and what to work on.
  List<CoachTip> tips(Traits you, {required int players, required bool won});

  /// Your key numbers in the game, each with the range a good player's sits
  /// in ([traits]: this game's, for what it was played like).
  List<Measure> measures(Traits traits, {required int players}) => const [];

  /// The game's own feats (on top of [standardFeats], if [standard]).
  List<GameFeat> feats(String gameId) => const [];

  /// The game's ten layers of three tasks, easiest first (what most
  /// people manage in their first games), the last ones truly hard.
  List<List<MasteryTask>> get mastery => const [];

  /// Whether the standard feats apply (Hold'em has its own achievements).
  bool get standard => true;

  /// Traits that are a best (one game's high), kept as the highest rather
  /// than summed in the notebook.
  Set<String> get highs => const {};

  /// How the standard feats say "win" ('Win a game of Crazy Eights'), for
  /// games where winning means something else (Blackjack: leave up).
  String winOne(String title) => 'Win a game of $title';
  String winMany(String title, String n) => 'Win $n games of $title';
  String get atHard => 'against Hard bots';
}

/// One game's end: everyone's line, best first, and the tips for you.
class GameRecap {
  GameRecap({
    required this.gameId,
    required this.title,
    required this.players,
    this.difficulty,
    this.online = false,
    this.notes,
    this.drawn = false,
    this.skill,
    this.weight = 1,
    this.study,
    this.learned,
    this.field = const [],
    this.beatHard = true,
  });

  /// A win here against Hard bots counts as beating them (false: too short
  /// a sitting to say, at blackjack).
  final bool beatHard;

  /// Others in the same game who weren't at your table (a tournament's):
  /// what they're worth and whether you outlasted them, for the rank.
  final List<({double rating, double score})> field;

  /// How well you played, as a rank of its own, and how much this game says
  /// about it (Blackjack: how close to the book; winning is mostly luck).
  /// Null: the rank moves by who finished ahead of whom.
  final ({double worth, double weight})? skill;

  /// How much of a game it was, for the rank (1 = a whole one).
  final double weight;

  /// What the Extra Hard bots know of how you play, this game included
  /// (BS, Liar's Dice, Goofspiel): kept once it's written down.
  final StudyNotes? study;

  /// The one thing they've picked up, after a game at Extra Hard (null:
  /// nothing that stands out).
  final String? learned;

  /// What it did for your mastery, once written down.
  MasteryStep? mastery;

  /// What it did to your rank, once written down.
  int? rankChange;

  /// Nobody won (Four in a Row's full board): everyone shares 1st, but it
  /// isn't a win.
  final bool drawn;

  final String gameId;

  /// The game's name ("Crazy Eights").
  final String title;
  final List<RecapPlayer> players;

  /// Feats this game earned, once written down (see Account.recordGame;
  /// null until then, so it's only written once).
  List<GameFeat>? earned;

  /// How you played, against your games before this one and the last thing
  /// to try (both known once it's written down).
  Coaching get coaching => _coaching ?? Coaching.of(this);
  Coaching? _coaching;

  /// A word on how it's been going (a run of wins), once written down.
  RunNote? note;

  /// Every feat there is in this game.
  List<GameFeat> get allFeats => featsFor(gameId, title, notes);

  /// Bots' level (null: people only, online).
  final Difficulty? difficulty;
  final bool online;
  final GameNotes? notes;

  RecapPlayer? get you => players.where((p) => p.you).firstOrNull;

  bool get youWon => !drawn && you?.place == 1;

  int get size => players.length;

  /// Notes on [p] from this game alone.
  List<String> notesOn(RecapPlayer p) => notes?.notes(p.traits, players: size) ?? const [];

  List<CoachTip> get tips {
    final me = you;
    if (me == null || notes == null) return const [];
    return notes!.tips(me.traits, players: size, won: youWon);
  }
}

/// Your record in one game, all time (the notebook keeps it).
class PlayRecord {
  int played = 0;
  int won = 0;
  int streak = 0;
  int best = 0;
  int hardWins = 0;
  Traits traits = {};

  /// Your rank, and how far your mastery is.
  Rating rating = Rating();
  Mastery mastery = Mastery();

  /// Hands at cash tables your rank hasn't taken in yet.
  CashRun cash = const CashRun();

  /// What you were last asked to try (Improve your game), till a game shows
  /// whether you did.
  Aim? focus;

  Map<String, Object?> toJson() => {
    'p': played,
    'w': won,
    if (streak > 0) 's': streak,
    if (best > 0) 'b': best,
    if (hardWins > 0) 'h': hardWins,
    if (traits.isNotEmpty) 't': traits,
    if (focus case final f?) 'n': f.toJson(),
    if (rating.games > 0) 'e': rating.toJson(),
    if (mastery.layer > 0 || mastery.done.any((x) => x > 0)) 'ma': mastery.toJson(),
    if (cash.hands > 0) 'c': cash.toJson(),
  };

  static PlayRecord fromJson(Map<String, dynamic> j) => PlayRecord()
    ..played = j['p'] as int? ?? 0
    ..won = j['w'] as int? ?? 0
    ..streak = j['s'] as int? ?? 0
    ..best = j['b'] as int? ?? 0
    ..hardWins = j['h'] as int? ?? 0
    ..traits = _traits(j['t'])
    ..focus = Aim.fromJson(j['n'])
    ..rating = Rating.fromJson(j['e']) ?? Rating()
    ..mastery = Mastery.fromJson(j['ma']) ?? Mastery()
    ..cash = CashRun.fromJson(j['c']);
}

/// Hands played at cash tables: how many, big blinds won over them, and the
/// others' ranks added up.
class CashRun {
  const CashRun({this.hands = 0, this.won = 0, this.table = 0, this.last});

  /// Hands it takes to say anything (about as much poker as a Sit & Go).
  static const block = 50;

  final int hands;
  final double won, table;

  /// The last hand counted (online).
  final String? last;

  CashRun add(double won, double table, String? id) =>
      CashRun(hands: hands + 1, won: this.won + won, table: this.table + table, last: id ?? last);

  List<Object?> toJson() => [hands, (won * 100).round() / 100, table.round(), ?last];

  static CashRun fromJson(Object? j) =>
      j is List && j.length >= 3 && j[0] is int && j[1] is num && j[2] is num
      ? CashRun(
          hands: j[0] as int,
          won: (j[1] as num).toDouble(),
          table: (j[2] as num).toDouble(),
          last: j.length > 3 && j[3] is String ? j[3] as String : null,
        )
      : const CashRun();
}

/// Someone you've played a game with: your record against them and what
/// they've done, summed.
class Acquaintance {
  Acquaintance(this.who);

  Persona who;
  bool bot = true;
  int games = 0;

  /// Games you finished ahead of them / they finished ahead of you.
  int yours = 0;
  int theirs = 0;
  int lastSeen = 0;
  Traits traits = {};

  Map<String, Object?> toJson() => {
    'a': who.avatar.toJson(),
    'k': who.look.name,
    if (!bot) 'person': true,
    'g': games,
    'y': yours,
    'x': theirs,
    'at': lastSeen,
    if (traits.isNotEmpty) 't': traits,
  };

  static Acquaintance? fromJson(String name, Object? v) {
    if (v is! Map) return null;
    final j = v.cast<String, dynamic>();
    final look = Look.values.asNameMap()[j['k']] ?? Look.cap;
    final avatar = j['a'] is Map
        ? Avatar.fromJson((j['a'] as Map).cast<String, dynamic>())
        : Avatar.forName(name);
    return Acquaintance(Persona(name: name, look: look, avatar: avatar))
      ..bot = j['person'] != true
      ..games = j['g'] as int? ?? 0
      ..yours = j['y'] as int? ?? 0
      ..theirs = j['x'] as int? ?? 0
      ..lastSeen = j['at'] as int? ?? 0
      ..traits = _traits(j['t']);
  }
}

Traits _traits(Object? t) => {
  if (t is Map)
    for (final e in t.entries)
      if (e.value is int) e.key as String: e.value as int,
};

void _add(Traits into, Traits more, [Set<String>? highs]) {
  for (final e in more.entries) {
    into[e.key] = highs != null && highs.contains(e.key)
        ? max(into[e.key] ?? 0, e.value)
        : (into[e.key] ?? 0) + e.value;
  }
}

/// Places from scores (ties share a place): highest first, or lowest
/// with [lowWins]; [winner], if given, is first whatever the scores.
List<int> placesFrom(List<num> scores, {bool lowWins = false, int? winner}) => [
  for (var p = 0; p < scores.length; p++)
    p == winner
        ? 1
        : 1 +
              (winner != null ? 1 : 0) +
              [
                for (var q = 0; q < scores.length; q++)
                  if (q != p && q != winner && (lowWins ? scores[q] < scores[p] : scores[q] > scores[p])) q,
              ].length,
];

/// Every feat in a game.
List<GameFeat> featsFor(String gameId, String title, GameNotes? notes) => [
  if (notes?.standard ?? true) ...standardFeats(gameId, title, notes),
  ...?notes?.feats(gameId),
];

/// Feats every game has.
List<GameFeat> standardFeats(String gameId, String title, [GameNotes? notes]) => [
  GameFeat('$gameId.win', 'First win', '${_winOne(notes, title)}.', 25, (g, _) => g.youWon),
  GameFeat(
    '$gameId.hard',
    'Beat the best',
    '${_winOne(notes, title)} ${notes?.atHard ?? 'against Hard bots'}.',
    100,
    (g, _) => g.youWon && (g.difficulty?.sharp ?? false),
  ),
  GameFeat(
    '$gameId.streak',
    'On a roll',
    '${_winMany(notes, title, 'three')} in a row.',
    75,
    (_, r) => r.streak >= 3,
  ),
  GameFeat('$gameId.ten', 'Old hand', '${_winMany(notes, title, 'ten')}.', 150, (_, r) => r.won >= 10),
  GameFeat(
    '$gameId.full',
    'Full table',
    '${_winOne(notes, title)} against four or more players.',
    75,
    (g, _) => g.youWon && g.size >= 5,
  ),
];

String _winOne(GameNotes? n, String title) => n?.winOne(title) ?? 'Win a game of $title';
String _winMany(GameNotes? n, String title, String count) =>
    n?.winMany(title, count) ?? 'Win $count games of $title';

/// Daily streak rewards: day 1, 2, ... (the last repeats).
const streakRewards = [50, 75, 100, 150, 200, 300, 500];

/// What the app remembers about play in every game: your record, the
/// people and bots you've met and how they play, feats earned and the
/// daily streak. Kept in the account (JSON 'book').
class Notebook {
  final Map<String, PlayRecord> records = {};

  /// Per game: name -> acquaintance.
  final Map<String, Map<String, Acquaintance>> people = {};

  /// Feat id -> when earned (ms).
  final Map<String, int> feats = {};

  int streakDays = 0;

  /// Wins in a row over every game (below zero: losses).
  int run = 0;

  /// The last day checked in ('2026-12-14').
  String? lastDay;

  /// The most remembered per game (the least recently seen go first).
  static const keep = 40;

  PlayRecord record(String gameId) => records.putIfAbsent(gameId, PlayRecord.new);

  /// Everyone met in [gameId], most games first.
  List<Acquaintance> met(String gameId) =>
      [...?people[gameId]?.values]..sort((a, b) => b.games.compareTo(a.games));

  Acquaintance? acquaintance(String gameId, String name) => people[gameId]?[name];

  /// Writes [game] down. Returns the feats it earned (each pays once).
  List<GameFeat> write(GameRecap game, {List<GameFeat> also = const []}) {
    final me = game.you;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (me != null) {
      final r = record(game.gameId);
      final said = game._coaching = Coaching.of(game, past: {...r.traits}, asked: r.focus);
      // What you'll be shown to try next; the last one waits if this game
      // couldn't tell and had nothing to say.
      if (said.check != null || said.next != null) r.focus = said.next?.focus;
      r.played += 1;
      _add(r.traits, me.traits, game.notes?.highs);
      if (game.youWon) {
        r
          ..won += 1
          ..streak += 1;
        if (game.beatHard && (game.difficulty?.sharp ?? false)) r.hardWins++;
      } else {
        r.streak = 0;
      }
      run = game.drawn
          ? 0
          : game.youWon
          ? max(run, 0) + 1
          : min(run, 0) - 1;
      r.best = max(r.best, r.streak);
      _rate(game, r.rating);
      game.mastery = masteryAfter(r.mastery, game.notes?.mastery ?? const [], game, r);
    }
    final book = people.putIfAbsent(game.gameId, () => {});
    for (final p in game.players) {
      if (p.you) continue;
      final a = book.putIfAbsent(p.who.name, () => Acquaintance(p.who))
        ..who = p.who
        ..bot = p.bot
        ..games += 1
        ..lastSeen = now;
      if (me != null) {
        if (me.place < p.place) a.yours++;
        if (p.place < me.place) a.theirs++;
      }
      _add(a.traits, p.traits, game.notes?.highs);
    }
    if (book.length > keep) {
      final old = [...book.values]..sort((a, b) => a.lastSeen.compareTo(b.lastSeen));
      for (final a in old.take(book.length - keep)) {
        book.remove(a.who.name);
      }
    }
    final earned = <GameFeat>[];
    final rec = record(game.gameId);
    for (final f in also) {
      if (feats.containsKey(f.id) || me == null) continue;
      if (f.check(game, rec)) {
        feats[f.id] = now;
        earned.add(f);
      }
    }
    return earned;
  }

  /// Your rank after [game]: against everyone you weren't partners with.
  void _rate(GameRecap game, Rating mine) {
    final id = game.gameId, me = game.you!, was = mine.shown;
    if (!rankedGames.containsKey(id)) return;
    double of(RecapPlayer p) =>
        p.rating ??
        (p.bot
                ? Ratings.bot(id, p.level ?? game.difficulty ?? Difficulty.normal)
                : p.who.avatar.ranks[id] ?? Ratings.start)
            .toDouble();
    if (game.skill case final s?) {
      Ratings.showed(mine, s.worth, weight: s.weight);
    } else {
      // Partners: it's the pair that wins, so the pair's rank counts.
      final partners = [
        for (final p in game.players)
          if (!p.you && me.team != null && p.team == me.team) of(p),
      ];
      final pair = [mine.value, ...partners].reduce((a, b) => a + b) / (partners.length + 1);
      Ratings.played(id, mine, weight: game.weight, [
        for (final p in game.players)
          if (!p.you && (me.team == null || p.team != me.team))
            (
              rating: of(p) + mine.value - pair,
              score: game.drawn || p.place == me.place
                  ? 0.5
                  : me.place < p.place
                  ? 1.0
                  : 0.0,
            ),
        ...game.field,
      ]);
    }
    game.rankChange = mine.shown - was;
  }

  /// A hand of yours at a cash table ([won] big blinds against people
  /// worth [table]). Every [CashRun.block] of them, whichever tables and
  /// evenings they came from, move your rank: getting up early hides
  /// nothing. ([id]: the same hand isn't counted twice.)
  void cashHand(String gameId, double won, double table, {String? id}) {
    final r = record(gameId);
    if (id != null && id == r.cash.last) return;
    final c = r.cash = r.cash.add(won, table, id);
    if (c.hands < CashRun.block) return;
    Ratings.sat(r.rating, won: c.won / c.hands, hands: c.hands, table: c.table / c.hands);
    r.cash = CashRun(last: c.last);
  }

  /// You left a game against [bots] of level [d] before its end: for the
  /// rank, everyone finished ahead of you.
  void walkedOut(String gameId, {required int bots, required Difficulty d}) {
    if (!rankedGames.containsKey(gameId) || gameId == 'blackjack') return;
    final theirs = Ratings.bot(gameId, d).toDouble();
    Ratings.played(gameId, record(gameId).rating, [
      for (var i = 0; i < max(1, bots); i++) (rating: theirs, score: 0.0),
    ]);
  }

  /// The first open of a new day: the streak goes on (or starts again
  /// after a day missed). Returns the day's reward, or null if already
  /// checked in today.
  int? checkIn(DateTime now) {
    final today = _day(now);
    if (lastDay == today) return null;
    final yesterday = _day(now.subtract(const Duration(days: 1)));
    streakDays = lastDay == yesterday ? streakDays + 1 : 1;
    lastDay = today;
    return streakRewards[min(streakDays, streakRewards.length) - 1];
  }

  static String _day(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  bool get isEmpty => records.isEmpty && people.isEmpty && feats.isEmpty && lastDay == null;

  Map<String, Object?> toJson() => {
    if (records.isNotEmpty) 'r': {for (final e in records.entries) e.key: e.value.toJson()},
    if (people.isNotEmpty)
      'm': {
        for (final g in people.entries) g.key: {for (final a in g.value.values) a.who.name: a.toJson()},
      },
    if (feats.isNotEmpty) 'f': feats,
    if (streakDays > 0) 'sd': streakDays,
    if (run != 0) 'run': run,
    'day': ?lastDay,
  };

  void load(Object? json) {
    if (json is! Map) return;
    final j = json.cast<String, dynamic>();
    (j['r'] as Map?)?.forEach((k, v) {
      if (v is Map) records[k as String] = PlayRecord.fromJson(v.cast<String, dynamic>());
    });
    (j['m'] as Map?)?.forEach((g, m) {
      if (m is! Map) return;
      final book = people.putIfAbsent(g as String, () => {});
      m.forEach((name, v) {
        if (Acquaintance.fromJson(name as String, v) case final a?) book[name] = a;
      });
    });
    (j['f'] as Map?)?.forEach((k, v) {
      if (v is int) feats[k as String] = v;
    });
    streakDays = j['sd'] as int? ?? 0;
    run = j['run'] as int? ?? 0;
    lastDay = j['day'] as String?;
  }
}
