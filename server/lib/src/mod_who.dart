import 'referee.dart';
import 'store.dart';

/// Is there a person behind this player? Nobody can say for sure, but
/// store robots and reviewers leave a pattern: one short visit, then never
/// again under that player (each build brings new ones). So what's looked
/// at is what a robot doesn't do, from what `players/{uid}` holds anyway.
enum Who {
  /// At least one thing only a person does ([signsOf]).
  real,

  /// First seen less than a day ago, and no sign yet: can't tell.
  fresh,

  /// One day, no sign of anyone, and nothing since.
  visit;

  static Who? named(Object? name) => values.where((w) => w.name == name).firstOrNull;

  static const newFor = Duration(days: 1);

  /// Back after this long: another day, not the same visit.
  static const another = Duration(hours: 18);

  /// When [player] was first seen (their first device, for players from
  /// before `created`).
  static int? firstSeen(Doc player) {
    final at = [
      if (player['created'] case final int created) created,
      for (final d in ((player['devices'] as Map?) ?? const {}).values)
        if (d is Map && d['added'] is int) d['added'] as int,
    ];
    return at.isEmpty ? null : at.reduce((a, b) => a < b ? a : b);
  }

  /// What says there's a person: `back` (came back another day), `games`
  /// (finished two or more games: 1.16 apps say how many), `party` (with
  /// somebody else), `game` (finished one with them), `backup`, `devices`
  /// (two or more), `friends` ([friends]: read apart).
  static List<String> signsOf(Doc player, {bool friends = false}) {
    final first = firstSeen(player), seen = player['seen'];
    final steps = player['steps'] is int ? player['steps']! as int : 0;
    final played = player['played'];
    return [
      if ((first != null && seen is int && seen - first >= another.inMilliseconds) ||
          steps & Numbers.cameBack != 0)
        'back',
      if (friends) 'friends',
      if (steps & Numbers.playedWith != 0) 'game' else if (steps & Numbers.metSomeone != 0) 'party',
      if (played is int && played >= 2) 'games',
      if (Backups.linksOf(player).isNotEmpty) 'backup',
      if (((player['devices'] as Map?)?.length ?? 0) > 1) 'devices',
    ];
  }

  static Who of(Doc player, List<String> signs, int now) {
    if (signs.isNotEmpty) return real;
    final first = firstSeen(player);
    return first == null || now - first < newFor.inMilliseconds ? fresh : visit;
  }
}
