import 'recap.dart';

/// One thing to do in a game. Counted from finished games, while its
/// layer is the one you're on.
class MasteryTask {
  /// Adds up over games until [need].
  const MasteryTask(this.text, this.count, {this.need = 1}) : inARow = false;

  /// [need] games in a row: one that adds nothing starts it over.
  const MasteryTask.inARow(this.text, this.count, {required this.need}) : inARow = true;

  /// What to do, short and plain ("Win 3 games against Normal bots").
  final String text;
  final int need;
  final bool inARow;

  /// What this game adds.
  final int Function(GameRecap game, PlayRecord record) count;

  int after(int had, GameRecap game, PlayRecord record) {
    if (had >= need) return need;
    final n = count(game, record);
    return (inARow && n <= 0 ? 0 : had + n).clamp(0, need);
  }
}

/// How far up a game's ten layers you are.
class Mastery {
  Mastery({this.layer = 0, List<int>? done}) : done = done ?? [0, 0, 0];

  static const layers = 10, tasks = 3;

  /// Layers cleared (10: all of them).
  int layer;

  /// How far each of this layer's three tasks is.
  List<int> done;

  bool get complete => layer >= layers;

  /// What clearing each layer pays.
  static const rewards = [100, 150, 250, 400, 600, 900, 1300, 1800, 2500, 4000];

  static const names = [
    'Novice',
    'Learner',
    'Regular',
    'Skilled',
    'Sharp',
    'Seasoned',
    'Expert',
    'Ace',
    'Master',
    'Grandmaster',
  ];

  /// The title [cleared] layers have earned ('' before the first).
  static String title(int cleared) => cleared <= 0 ? '' : names[cleared.clamp(1, layers) - 1];

  List<Object?> toJson() => [layer, ...done];

  static Mastery? fromJson(Object? j) {
    if (j case [final int layer, final int a, final int b, final int c]) {
      return Mastery(layer: layer.clamp(0, layers), done: [a, b, c]);
    }
    return null;
  }
}

/// What a game did for its mastery.
class MasteryStep {
  const MasteryStep({required this.layer, required this.before, required this.after, required this.cleared});

  /// The layer it was played on (0 = the first).
  final int layer;
  final List<int> before, after;

  /// The layer's three are all done: on to the next.
  final bool cleared;

  int get reward => cleared ? Mastery.rewards[layer] : 0;
  bool get moved => [for (var i = 0; i < after.length; i++) after[i] != before[i]].contains(true);
}

/// Writes [game] into [m] by the game's [all] layers. Null: nothing to do
/// there (a game without mastery, or all of it done).
MasteryStep? masteryAfter(Mastery m, List<List<MasteryTask>> all, GameRecap game, PlayRecord record) {
  if (m.complete || m.layer >= all.length || game.you == null) return null;
  final layer = m.layer, tasks = all[layer], before = [...m.done];
  m.done = [for (final (i, t) in tasks.indexed) t.after(before[i], game, record)];
  final after = [...m.done];
  final cleared = [for (final (i, t) in tasks.indexed) after[i] >= t.need].every((x) => x);
  if (cleared) {
    m
      ..layer += 1
      ..done = [0, 0, 0];
  }
  return MasteryStep(layer: layer, before: before, after: after, cleared: cleared);
}

/// The usual kinds of task, so every game words and counts them alike.
abstract final class Tasks {
  static int _t(GameRecap g, String key) => g.you?.traits[key] ?? 0;

  /// Against bots of at least [level]: people always count, and online,
  /// with only the party's bots there, their own level does.
  static bool against(GameRecap g, int level) {
    if (g.difficulty case final d?) return d.index >= level;
    final others = g.players.where((p) => !p.you);
    return others.any((p) => !p.bot) || others.every((p) => (p.level?.index ?? 1) >= level);
  }

  /// Won [against] bots of at least [level].
  static bool beat(GameRecap g, int level) => g.youWon && against(g, level);

  static MasteryTask play(String text, int n) => MasteryTask(text, (_, _) => 1, need: n);
  static MasteryTask win(String text, int n) => MasteryTask(text, (g, _) => g.youWon ? 1 : 0, need: n);

  /// Win [n] against bots of level 1 (Normal), 2 (Hard) or 3 (Extra Hard).
  static MasteryTask winAt(String text, int level, int n) =>
      MasteryTask(text, (g, _) => beat(g, level) ? 1 : 0, need: n);

  static MasteryTask winsInARow(String text, int n, {int level = 0}) =>
      MasteryTask.inARow(text, (g, _) => beat(g, level) ? 1 : 0, need: n);

  /// [key] adds up to [n] over games (against bots of [level]).
  static MasteryTask total(String text, String key, int n, {int level = 0}) =>
      MasteryTask(text, (g, _) => against(g, level) ? _t(g, key) : 0, need: n);

  /// [key] reaches [least] in one game, [times] over.
  static MasteryTask inOne(String text, String key, int least, {int times = 1}) =>
      MasteryTask(text, (g, _) => _t(g, key) >= least ? 1 : 0, need: times);

  /// Games like [ok], [n] of them.
  static MasteryTask games(String text, bool Function(GameRecap g, Traits you) ok, {int n = 1}) =>
      MasteryTask(text, (g, _) => ok(g, g.you!.traits) ? 1 : 0, need: n);
}
