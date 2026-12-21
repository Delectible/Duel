import 'package:duel_engine/deck_table/deck_table.dart';
import 'package:flutter/material.dart';

import '../../../../core/help/game_guide.dart';
import '../../../../core/online/screen_kind.dart';

/// A move a player makes with their own cards, as the dealer offers it:
/// [pick] moves need cards picked first.
class DeckMove {
  const DeckMove(this.id, this.label, this.icon, this.long, {this.pick = false});

  final String id, label, long;
  final IconData icon;
  final bool pick;

  /// [game]'s word for it ("Lay down" for Rummy's show).
  String labelIn(DeckGame? game) => game?.labels[id] ?? label;
}

/// Every move, as the More sheet lists them.
const deckMoves = [
  DeckMove('play', 'Play', Icons.arrow_upward_rounded, 'Play them into the middle', pick: true),
  DeckMove('discard', 'Discard', Icons.layers_rounded, 'Put them on the pile, face up', pick: true),
  DeckMove('show', 'Show', Icons.visibility_rounded, 'Lay them face up in front of you', pick: true),
  DeckMove('give', 'Give', Icons.redo_rounded, 'Give them to someone', pick: true),
  DeckMove(
    'pass',
    'Pass',
    Icons.swap_horiz_rounded,
    'Pass them on (everyone\'s arrive once everyone has passed)',
    pick: true,
  ),
  DeckMove('swap', 'Swap', Icons.autorenew_rounded, 'Swap them for as many from the deck', pick: true),
  DeckMove('muck', 'Put away', Icons.visibility_off_rounded, 'Put them away face down', pick: true),
  DeckMove('draw', 'Draw', Icons.add_rounded, 'Draw a card from the deck'),
  DeckMove('hit', 'Hit', Icons.add_circle_outline_rounded, 'Take a card from the deck, face up'),
  DeckMove('take', 'Take top', Icons.reply_rounded, 'Take the top card of the pile'),
  DeckMove('top', 'Turn card', Icons.flip_rounded, 'Turn your top card into the middle'),
  DeckMove('topDown', 'Face down', Icons.flip_to_back_rounded, 'Put your top card in the middle face down'),
  DeckMove('showHand', 'Show hand', Icons.front_hand_rounded, 'Show your whole hand'),
  DeckMove('fold', 'Fold', Icons.close_rounded, 'Fold: your hand away, face down'),
  DeckMove('takeTrick', 'Take trick', Icons.call_received_rounded, 'Take the trick (what\'s in the middle)'),
  DeckMove(
    'takeCards',
    'Take them',
    Icons.call_received_rounded,
    'Take what\'s in the middle under your pile',
  ),
];

DeckMove deckMove(String id) => deckMoves.firstWhere((m) => m.id == id);

/// The moves a game puts up front, with nothing picked or with cards picked.
List<String> frontMoves(DeckGame? game, {required bool picked}) {
  final g = game ?? DeckGame.custom();
  return picked ? g.picks : g.actions;
}

/// What to do now, in a line or two, for whoever holds this phone.
String deckHint(
  DeckView v, {
  required String? me,
  required bool host,
  required bool shared,
  required String hostName,
  required int picked,
  bool covered = false,
}) {
  final g = v.game;
  if (!v.dealt || g == null) {
    return host ? 'Pick a game, then deal' : 'Waiting for $hostName to pick a game and deal';
  }
  final mine = v.seat(me);
  if (mine == null) return 'You\'ll get a seat at the next deal';
  if (mine.out) return 'You\'re sitting this one out';
  if (covered) {
    return shared ? g.tip : '${mine.name}: hold your cards to peek, or tap Open. Others look away!';
  }
  if (v.passPhase && g.pass > 0) {
    if (!mine.passed) {
      if (picked == 0) return 'Pick ${g.pass} cards to pass on';
      return picked == g.pass ? 'Now pass them' : 'Pick ${g.pass}: $picked so far';
    }
    final waiting = [for (final s in v.toPass) s.name];
    if (waiting.isNotEmpty) return 'Waiting for ${_and(waiting)} to pass';
  }
  if (picked > 0) {
    final words = [for (final id in g.picks) deckMove(id).labelIn(g)];
    return '$picked picked: ${words.isEmpty ? 'see More' : _or(words)}';
  }
  final step = v.nextStep;
  if (step != null) {
    return host
        ? '${g.tip} Then: ${step.label.toLowerCase()}.'
        : '${g.tip} ${_cap(hostName)} deals next: ${step.label.toLowerCase()}.';
  }
  if (g.steps.isNotEmpty) {
    return host ? 'All dealt. Show hands, then a new hand' : 'All dealt: show your hand or fold';
  }
  return g.tip;
}

String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
String _and(List<String> xs) =>
    xs.length < 2 ? xs.join() : '${xs.take(xs.length - 1).join(', ')} and ${xs.last}';
String _or(List<String> xs) =>
    xs.length < 2 ? xs.join() : '${xs.take(xs.length - 1).join(', ')} or ${xs.last}';

/// The ? sheet: the game being played, then how the dealer works.
List<GuideStage> dealerGuide(DeckGame? game) {
  final here = ScreenKind.here;
  final lay = here == ScreenKind.desktop
      ? 'Everyone shares this computer'
      : 'Lay the ${here.noun} in the middle';
  return [
    if (game != null) GuideStage('game', game.name, game.how, icon: Icons.style_rounded),
    const GuideStage(
      'setup',
      'Pick a game',
      'Choose what you\'re playing and the dealer deals the right number each, turns up what the game '
          'needs and offers its moves (the flop, the house\'s card, passing in Hearts). Your own deal: any '
          'number each. The deck can have jokers, two decks, or fewer cards (Euchre\'s 24).',
      icon: Icons.grid_view_rounded,
    ),
    GuideStage(
      'phone',
      'One ${here.noun}',
      '$lay: the deck, the pile and the middle of the table are on it. Hands stay hidden: hold your '
          'cards to peek, or Open them to play while everyone else looks away. Next (bottom right) hides '
          'them and hands over; pick a name at the top to jump to anyone.',
      icon: here.icon,
    ),
    const GuideStage(
      'party',
      'Everyone\'s own screen',
      'In a party your hand is on your own screen only and everyone sees the table. The host deals and '
          'runs the table (the flop, new hands); you move your own cards.',
      icon: Icons.groups_rounded,
    ),
    const GuideStage(
      'cards',
      'Your cards',
      'Tap cards to pick them, then play them into the middle, put them on the pile, lay them down in '
          'front of you, give or pass them. With nothing picked: draw, take the pile\'s top card, show or '
          'fold. More lists every move.',
      icon: Icons.touch_app_rounded,
    ),
    const GuideStage(
      'table',
      'The table',
      'The deck (tap it to draw), the pile (face up: tap to take its top card), cards put away face down '
          '(burned, folded), the middle (a board, a trick, the house) and what each player has laid down.',
      icon: Icons.table_restaurant_rounded,
    ),
    const GuideStage(
      'undo',
      'Mistakes and new hands',
      'Undo takes back the last move: yours, or anyone\'s if you\'re the host. New hand gathers every '
          'card, shuffles and deals again, the next player dealing.',
      icon: Icons.undo_rounded,
    ),
  ];
}
