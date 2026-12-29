/// What the Extra Hard bots have noticed about how you play one game, over
/// your games together: only what the table could see (cards and dice turned
/// up, bids, calls), counted at every level. Old games fade, so a new habit
/// is noticed. Small enough to live in the account.
///
/// Each count is what you did against what a level-headed player would have
/// done in the same spots, so a rate is only a habit once it's well off
/// that ([lean]). Which counts there are is up to each game (`bs_study.dart`,
/// `liars_study.dart`, `gops_study.dart`).
class StudyNotes {
  StudyNotes({this.games = 0, Map<String, List<double>>? counts, List<int>? recent})
    : counts = counts ?? {},
      recent = recent ?? [];

  /// Games in here.
  int games;

  /// Per habit: times seen, how often it was to be expected, how often it
  /// happened.
  final Map<String, List<double>> counts;

  /// Goofspiel's: your latest bids, the newest last (see `gops_study.dart`).
  final List<int> recent;

  /// How much an earlier game still counts after each new one.
  static const fade = 0.9;

  StudyNotes copy() => StudyNotes(
    games: games,
    counts: {
      for (final e in counts.entries) e.key: [...e.value],
    },
    recent: [...recent],
  );

  /// Another game: what came before counts a little less.
  void next() {
    games++;
    for (final c in counts.values) {
      for (var i = 0; i < c.length; i++) {
        c[i] *= fade;
      }
    }
    counts.removeWhere((_, c) => c[0] < 0.05);
  }

  /// Saw [key] come up once: [expected] of a level-headed player, and what
  /// you did ([did]).
  void saw(String key, double expected, double did) {
    final c = counts[key] ??= [0, 0, 0];
    c[0] += 1;
    c[1] += expected;
    c[2] += did;
  }

  double seen(String key) => counts[key]?[0] ?? 0;

  /// How often it happened (0 when never seen).
  double rate(String key) => seen(key) == 0 ? 0 : counts[key]![2] / seen(key);

  /// How often it was to be expected.
  double usual(String key) => seen(key) == 0 ? 0 : counts[key]![1] / seen(key);

  /// How many times more often than to be expected you do it: 1 = like
  /// anyone else, which it stays close to until there's plenty to go on
  /// ([trust]: how many expected times that takes). [from]: where to start
  /// instead of 1 (a wider habit this is a part of).
  double lean(String key, {double trust = 3, double from = 1}) {
    final c = counts[key];
    return c == null ? from : (c[2] + trust * from) / (c[1] + trust);
  }

  /// `[games, {habit: [seen, expected, did] in hundredths}, recent]`.
  List<Object?> toJson() => [
    games,
    {
      for (final e in counts.entries) e.key: [for (final x in e.value) (x * 100).round()],
    },
    if (recent.isNotEmpty) recent,
  ];

  /// Null for anything that isn't one.
  static StudyNotes? fromJson(Object? j) {
    if (j is! List || j.length < 2 || j[0] is! int || j[1] is! Map) return null;
    return StudyNotes(
      games: j[0] as int,
      counts: {
        for (final e in (j[1] as Map).entries)
          if (e.value case [final int n, final int expected, final int did])
            '${e.key}': [n / 100, expected / 100, did / 100],
      },
      recent: j.length > 2 && j[2] is List ? [...(j[2] as List).whereType<int>()] : null,
    );
  }
}
