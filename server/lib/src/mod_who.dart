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

  /// The device itself is sure from here (the app's `Humanity`, 0..100: play
  /// time, days, games finished, stakes, settings; only the total is sent).
  static const sure = 60;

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

  /// What says there's a person: `back` (came back another day), `device`
  /// (their own device is [sure], 1.16), `party` (with
  /// somebody else), `game` (finished one with them), `backup`, `devices`
  /// (two or more), `friends` ([friends]: read apart), `pips` (their
  /// [wallet] ever [earned] any).
  static List<String> signsOf(Doc player, {bool friends = false, Doc? wallet}) {
    final first = firstSeen(player), seen = player['seen'];
    final steps = player['steps'] is int ? player['steps']! as int : 0;
    final human = player['human'];
    return [
      if ((first != null && seen is int && seen - first >= another.inMilliseconds) ||
          steps & Numbers.cameBack != 0)
        'back',
      if (earned(wallet)) 'pips',
      if (friends) 'friends',
      if (steps & Numbers.playedWith != 0) 'game' else if (steps & Numbers.metSomeone != 0) 'party',
      if (human is int && human >= sure) 'device',
      if (Backups.linksOf(player).isNotEmpty) 'backup',
      if (((player['devices'] as Map?)?.length ?? 0) > 1) 'devices',
    ];
  }

  /// Whether [wallet] ever took in a pip: a game won, a challenge done. Kept
  /// for good from 1.18.1 (`earned`), so spending it all changes nothing;
  /// before that, anything over what everyone starts with shows it.
  static bool earned(Doc? wallet) {
    if (wallet == null) return false;
    bool over(String k) => wallet[k] is int && (wallet[k]! as int) > Referee.startingBalance;
    return wallet['earned'] == true || over('balance') || over('high') || over('prevHigh');
  }

  /// Whether [wallet] is still just as it was made: nothing won, lost or
  /// bought. Only then may a player be forgotten without anyone asking.
  static bool untouched(Doc? wallet) =>
      wallet == null || (!earned(wallet) && wallet['balance'] == Referee.startingBalance);

  /// How sure we are there's a person, 0..1: each sign takes away part of
  /// the doubt, so two say more than one. The device's own number (1.16)
  /// counts as it is; without one, how long they stayed says a little.
  /// Nothing here goes down for staying away.
  static double confidence(Doc player, List<String> signs) {
    const weight = {
      'pips': .95,
      'backup': .8,
      'friends': .7,
      'game': .7,
      'back': .6,
      'party': .6,
      'devices': .6,
    };
    final human = player['human'], first = firstSeen(player), seen = player['seen'];
    final stayed = first != null && seen is int
        ? (seen - first) / const Duration(hours: 1).inMilliseconds
        : 0.0;
    var doubt = 1 - max(human is int ? min(human / 100, .95) : 0.0, stayed.clamp(0.0, 1.0) * .3);
    for (final s in signs) {
      doubt *= 1 - (weight[s] ?? 0);
    }
    // Never 1: nobody can be certain.
    return min((1 - doubt) * 100, 99).round() / 100;
  }

  /// Probably a person from here. A robot tapping at random for five
  /// minutes ends under it; any one sign above, or a quarter of an hour
  /// with a few games finished, reaches it.
  static const likely = .6;

  static Who of(Doc player, List<String> signs, int now) {
    if (confidence(player, signs) >= likely) return real;
    final first = firstSeen(player);
    return first == null || now - first < newFor.inMilliseconds ? fresh : bot;
  }
}
