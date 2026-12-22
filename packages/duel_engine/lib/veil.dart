import 'cards.dart';

/// What each side of an online card game may know. The referee's engine
/// holds the shuffled deck; a phone's plays the same moves with face-down
/// cards ([PlayingCard.hidden]) wherever it can't see, and is told only
/// what the table sees. The engines (Crazy Eights, Go Fish, Spades, Blitz)
/// ask here each time a card leaves the deck; without a veil (a bot game
/// on one phone) they simply deal.
///
/// - The referee's ([Veil.referee]) hands every card on and notes it:
///   [given] (each player's own, in order: their `hands/{uid}`), and what
///   everyone is told with a move ([takeNotes]).
/// - A phone's ([Veil.phone]) hands out this player's own cards ([mine],
///   as they arrive), the cards turned up for all, and face-down cards for
///   the rest.
///
/// The notes with a move (or the deal), each left out when empty: `up`,
/// the cards turned up; `say`, numbers the phone can't work out (did it
/// fit, how many were handed over, a book's rank; zeros at the end left
/// out); `to`, how many cards each player (engine position) was given.
class Veil {
  Veil.referee() : _referee = true, me = null;

  /// [me] is this phone's player; null when it only watches.
  Veil.phone({this.me}) : _referee = false;

  final bool _referee;
  final int? me;

  // --- The referee's side ----------------------------------------------------------

  /// Every card each player has been given that the others didn't see.
  final given = <int, List<PlayingCard>>{};

  final _up = <PlayingCard>[];
  final _say = <int>[];
  final _to = <int, int>{};

  /// What everyone is told about what happened since the last call.
  Map<String, Object?> takeNotes() {
    while (_say.isNotEmpty && _say.last == 0) {
      _say.removeLast();
    }
    final notes = {
      if (_up.isNotEmpty) 'up': [for (final c in _up) '$c'],
      if (_say.isNotEmpty) 'say': [..._say],
      if (_to.isNotEmpty) 'to': {for (final e in _to.entries) '${e.key}': e.value},
    };
    _up.clear();
    _say.clear();
    _to.clear();
    return notes;
  }

  /// The keys of [takeNotes]: only the referee may write them.
  static const notes = {'up', 'say', 'to'};

  /// How many cards the notes in [m] give the player at [pos].
  static int givenIn(Map<Object?, Object?> m, int pos) => ((m['to'] as Map?)?['$pos'] as int?) ?? 0;

  // --- A phone's side --------------------------------------------------------------

  /// This player's own cards, as far as they've arrived.
  List<PlayingCard> mine = const [];

  /// How many of them have been dealt out here.
  int used = 0;

  /// Reads the notes of the move about to be played.
  void read(Map<Object?, Object?> m) {
    _up
      ..clear()
      ..addAll([for (final c in (m['up'] as List?) ?? const []) PlayingCard.parse('$c')]);
    _say
      ..clear()
      ..addAll(((m['say'] as List?) ?? const []).cast<int>());
  }

  // --- What the engines ask ----------------------------------------------------------

  /// A shuffled [deck], face down: a phone's is all backs.
  List<PlayingCard> cover(List<PlayingCard> deck) =>
      _referee ? deck : List.filled(deck.length, PlayingCard.hidden, growable: true);

  /// [card] goes to [player], face down: the card as this side sees it.
  PlayingCard give(int player, PlayingCard card) {
    if (_referee) {
      (given[player] ??= []).add(card);
      _to[player] = (_to[player] ?? 0) + 1;
      return card;
    }
    if (player != me) return PlayingCard.hidden;
    final i = used++;
    // (A card you'd been shown before you took it is known here first.)
    if (i >= mine.length && card.isHidden) throw StateError('Your card is not here yet');
    return i < mine.length ? mine[i] : card;
  }

  /// [card] is turned up for everyone to see.
  PlayingCard show(PlayingCard card) {
    if (_referee) {
      _up.add(card);
      return card;
    }
    if (_up.isEmpty) throw StateError('A card was turned up that nobody named');
    return _up.removeAt(0);
  }

  /// Something true at the table that a phone may not be able to work out.
  int tell(int fact) {
    if (_referee) {
      _say.add(fact);
      return fact;
    }
    return _say.isEmpty ? 0 : _say.removeAt(0);
  }

  bool ask(bool fact) => tell(fact ? 1 : 0) != 0;
}

/// Takes [card] out of [hand], or one of its face-down cards when it was
/// one of those.
void takeFrom(List<PlayingCard> hand, PlayingCard card) {
  if (!hand.remove(card)) hand.remove(PlayingCard.hidden);
}

/// Some of [hand] is face down here: what may be played from it is for the
/// referee to say.
bool veiled(List<PlayingCard> hand) => hand.contains(PlayingCard.hidden);
