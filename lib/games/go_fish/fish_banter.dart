import 'package:duel_engine/go_fish/go_fish.dart';

import '../../core/table/banter.dart';

/// What bots might remark on in the events from [seen] on (all of them
/// public: a card fished in secret is never looked at). You are seat 0.
Moment? fishMoment(List<FishEvent> events, int seen, {required int players}) {
  final books = List.filled(players, 0);
  var behind = false; // you've trailed by two or more
  int best() => [for (var p = 1; p < players; p++) books[p]].fold(0, (a, b) => a > b ? a : b);
  Moment? out;
  for (final (i, e) in events.indexed) {
    final now = i >= seen;
    switch (e) {
      case Booked(:final player):
        final led = books[0] > best();
        books[player]++;
        if (best() - books[0] >= 2) behind = true;
        if (now && player == 0) {
          out = behind && !led && books[0] > best()
              ? (seat: null, lines: const ['You were losing a minute ago.', 'When did that happen?'])
              : out ?? (seat: null, lines: const ['That was quick.', 'And another one gone.']);
        }
      case Fished(player: 0, lucky: true) when now:
        out ??= (seat: null, lines: const ['Of course it was in there.', 'The pond likes you.']);
      case Asked(player: 0, :final given) when now && given >= 3:
        out ??= (seat: null, lines: const ['Three at once. Steady on.', 'That one hurt from here.']);
      default:
        break;
    }
  }
  return out;
}
