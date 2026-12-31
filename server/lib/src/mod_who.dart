import 'dart:convert';
import 'dart:math';

import 'referee.dart';
import 'store.dart';

/// Is there a person behind this player? Nobody can say for sure, but
/// store robots and reviewers leave a pattern: one short visit, then never
/// again under that player (each build brings new ones). So everyone counts
/// as a player, with [newFor] to show it, and only those who never did
/// anything a robot wouldn't are marked.
enum Who {
  /// Probably a person ([confidence] of [likely] or more).
  real,

  /// First seen less than [newFor] ago, and no sign yet: can't tell.
  fresh,

  /// Likely a bot: had its time, and no sign of anyone.
  bot;

  static Who? named(Object? name) => values.where((w) => w.name == name).firstOrNull;

  /// How long a new player has to show it.
  static const newFor = Duration(days: 2);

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

  /// What says there's a person, in words the app can show: from
  /// `players/{uid}`, whether they have [friends], and what their synced
  /// [profile] says they [Played].
  static List<String> signsOf(Doc player, {bool friends = false, Doc? profile}) => [
    for (final (sign, _) in _signs(player, friends, Played.of(profile))) sign,
  ];

  /// Each sign and how much of the doubt it takes away. Measured on 87
  /// made-up store robots in the real app, 5 to 20 minutes each (Dec 2026,
  /// `test/online/who_test.dart`): every one had the daily pips, a third
  /// finished a game, one in 87 won one and none won two, a tenth passed the
  /// device's own rating. So pips and that rating say little; wins, and
  /// anything done with another person (a robot can't know a code), say it
  /// all.
  static List<(String, double)> _signs(Doc player, bool friends, Played played) {
    final first = firstSeen(player), seen = player['seen'];
    final steps = player['steps'] is int ? player['steps']! as int : 0;
    final Played(:won, :finished, :hands, :days) = played;
    String s(int n) => n == 1 ? '' : 's';
    return [
      if (player['touch'] == 'hand') ('touched by hand', .97),
      if (player['touch'] == 'sent') ('tapped only by a program', 0),
      if (friends) ('friends', .85),
      if (steps & Numbers.playedWith != 0)
        ('game', .85)
      else if (steps & Numbers.metSomeone != 0)
        ('party', .7),
      if (won > 0) ('won $won game${s(won)}', won == 1 ? .8 : .97),
      if (finished > 0)
        (
          'finished $finished game${s(finished)}',
          switch (finished) {
            1 => .15,
            2 => .4,
            3 => .55,
            4 => .7,
            _ => .9,
          },
        ),
      if (hands >= 10) ('played $hands hands of Blackjack', hands < 25 ? .5 : .85),
      // Opened again on another day (each robot starts from nothing); only
      // *seen* again says less: a test phone left on does that.
      if (days > 1)
        ('opened Duel on $days days or more', days < 3 ? .6 : .8)
      else if ((first != null && seen is int && seen - first >= another.inMilliseconds) ||
          steps & Numbers.cameBack != 0)
        ('back', .4),
      if (Backups.linksOf(player).isNotEmpty) ('backup', .6),
      if (((player['devices'] as Map?)?.length ?? 0) > 1) ('devices', .6),
    ];
  }

  /// How sure we are there's a person, 0..1: each sign takes away part of
  /// the doubt, so two say more than one. The device's own number (1.16)
  /// counts for half: ten minutes of a robot's tapping gets it to 80.
  /// Nothing here goes down for staying away.
  static double confidence(Doc player, {bool friends = false, Doc? profile}) {
    final human = player['human'];
    var doubt = 1 - (human is int ? min(human, 100) / 200 : 0.0);
    for (final (_, weight) in _signs(player, friends, Played.of(profile))) {
      doubt *= 1 - weight;
    }
    // Only ever tapped by a program: a robot, however well it played. (Some
    // aids for people who can't tap do that too: a friend settles it.)
    if (player['touch'] == 'sent' && !friends && !_withPeople(player)) doubt = 1 - (1 - doubt) * .3;
    // Never 1: nobody can be certain.
    return min((1 - doubt) * 100, 99).round() / 100;
  }

  /// Finished a party game with somebody.
  static bool _withPeople(Doc player) =>
      player['steps'] is int && (player['steps']! as int) & Numbers.playedWith != 0;

  /// Probably a person from here: a game won, a friend, four finished.
  static const likely = .6;

  static Who of(Doc player, int now, {bool friends = false, Doc? profile}) {
    if (confidence(player, friends: friends, profile: profile) >= likely) return real;
    final first = firstSeen(player);
    return first == null || now - first < newFor.inMilliseconds ? fresh : bot;
  }
}

/// What a player did against bots, from their synced account
/// (`profiles/{uid}`, `ProfileMerge` in the app): only these counts are
/// looked at.
class Played {
  const Played({
    this.won = 0,
    this.finished = 0,
    this.hands = 0,
    this.days = 0,
    this.pips = 0,
    this.any = false,
  });

  /// Games won and finished, Blackjack aside (two taps finish a hand);
  /// Four in a Row counts for a quarter.
  final int won, finished;

  /// Hands of Blackjack.
  final int hands;

  /// Opened on at least this many days (from the daily rewards had).
  final int days;

  /// Pips made playing: the daily reward for opening Duel isn't in it.
  final int pips;

  /// Finished any game but Blackjack, Four in a Row too.
  final bool any;

  /// Anything at all worth keeping a player for: only without it may one be
  /// forgotten without a moderator asking.
  bool get something => any || hands >= 5 || days > 1 || pips > 0;

  /// The daily rewards of a streak, as `streakRewards` in the app: the
  /// quickest way to a total, so the fewest days it can stand for.
  static const _daily = [50, 75, 100, 150, 200, 300, 500];

  static Played of(Doc? profile) {
    final Object? data;
    try {
      data = jsonDecode('${profile?['data'] ?? '{}'}');
    } on FormatException {
      return const Played();
    }
    final stats = data is Map ? data['stats'] : null;
    if (stats is! Map) return const Played();
    var any = false;
    var won = 0, finished = 0, hands = 0, days = 0, pips = 0;
    for (final MapEntry(key: game, value: v) in stats.entries) {
      if (v is! Map) continue;
      int n(String k) => v[k] is int ? v[k]! as int : 0;
      if (game != 'blackjack' && n('p') > 0) any = true;
      switch (game) {
        case 'daily':
          for (var left = n('n'); left > 0; days++) {
            left -= _daily[min(days, _daily.length - 1)];
          }
        case 'blackjack':
          hands += n('p');
          pips += max(n('n'), 0);
        case 'connect4':
          // Offered on the first screen, and tapping blindly ends it (now
          // and then with a win): a quarter as much, and the first win is luck.
          won += max(n('w') - 1, 0);
          finished += n('p') ~/ 4;
          pips += max(n('n'), 0);
        default:
          won += n('w');
          finished += n('p');
          pips += max(n('n'), 0);
      }
    }
    return Played(won: won, finished: finished, hands: hands, days: days, pips: pips, any: any);
  }
}
