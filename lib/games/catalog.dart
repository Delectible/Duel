import 'dart:math';

import 'package:flutter/material.dart';

import '../core/account/account.dart';
import '../core/recap/recap.dart';
import 'crazy_eights/eights_notes.dart';
import 'bank/bank_notes.dart';
import 'farkle/farkle_notes.dart';
import 'blackjack/bj_notes.dart';
import 'bs/bs_notes.dart';
import 'go_fish/fish_notes.dart';
import 'liars/liars_notes.dart';
import 'hearts/hearts_notes.dart';
import 'spades/spades_notes.dart';
import 'poker/poker_notes.dart';
import 'blitz/blitz_notes.dart';
import 'goofspiel/gops_notes.dart';
import 'four_in_a_row/row_notes.dart';
import 'mahjong/at_home.dart';
import 'mahjong/mahjong_notes.dart';
import 'mahjong/ui/mahjong_art.dart';
import 'mahjong/ui/mahjong_screen.dart';
import 'sunk/sunk_notes.dart';

import '../core/account/stake.dart';
import '../core/online/party.dart';
import '../core/session/play_setup.dart';
import '../core/theme/toon.dart';
import '../core/help/home_guide.dart';
import 'crazy_eights/at_home.dart';
import 'crazy_eights/ui/eights_screen.dart';
import 'package:duel_engine/poker/poker_hand.dart' show PokerVariant;
import 'package:duel_engine/blackjack/showdown.dart';
import 'package:duel_engine/blitz/blitz.dart';
import 'package:duel_engine/sunk/sunk.dart';

import 'blitz/at_home.dart';
import 'blitz/ui/blitz_screen.dart';
import 'bs/at_home.dart';
import 'bs/ui/bs_screen.dart';
import 'four_in_a_row/at_home.dart';
import 'four_in_a_row/ui/row_screen.dart';
import 'go_fish/at_home.dart';
import 'go_fish/ui/fish_screen.dart';
import 'poker/at_home.dart';
import 'poker/ui/poker_screen.dart';
import 'poker/ui/tourney_party.dart';
import 'hearts/at_home.dart';
import 'spades/at_home.dart';
import 'goofspiel/at_home.dart';
import 'goofspiel/ui/gops_screen.dart';
import 'blackjack/at_home.dart';
import 'blackjack/ui/bj_lobby.dart';
import 'blackjack/ui/bj_screen.dart';
import 'bank/at_home.dart';
import 'bank/ui/bank_screen.dart';
import 'farkle/at_home.dart';
import 'farkle/ui/farkle_screen.dart';
import 'liars/at_home.dart';
import 'liars/ui/liars_screen.dart';
import 'package:duel_engine/liars/liars.dart';
import 'previews.dart';
import 'sunk/at_home.dart';
import 'sunk/ui/sunk_screen.dart';
import 'tile_art.dart';
import 'hearts/ui/hearts_screen.dart';
import 'spades/ui/spades_screen.dart';
import '../core/online/online_link.dart';
import '../core/online/watching.dart';

/// A game on the picker. Adding a game: its folder under lib/games/, plus
/// one entry in [games].
class GameInfo {
  const GameInfo({
    required this.id,
    required this.name,
    required this.blurb,
    required this.minPlayers,
    required this.maxPlayers,
    required this.color,
    required this.art,
    required this.board,
    required this.rules,
    required this.minutes,
    required this.atHome,
    this.open,
    this.playerCounts,
    this.choice,
    this.opponentsFor,
    this.openOnline,
    this.note,
    this.staked = true,
    this.companion,
    this.direct = false,
    this.tabletop = false,
    this.notes,
  });

  /// What the end of a game says about play (notes, tips, feats) and
  /// what the leaderboard remembers.
  final GameNotes? notes;

  /// In Tabletop's games (dice and table games), not on home's grid.
  final bool tabletop;

  /// The tile opens the game itself, no preview (Blackjack: the floor,
  /// which has its own Play at home and How to play).
  final bool direct;

  /// False: no stake in the preview; the game bets your pips itself
  /// (Blackjack).
  final bool staked;

  /// "Play at home" can also start this Tabletop helper for playing in
  /// person (its id in `helpers.dart`; Bank!: the dice and the scores). In
  /// a party it opens for everyone, like any helper.
  final String? companion;

  /// Something about this table size worth knowing up front (Blitz: how
  /// many decks), shown as a chip in the preview.
  final String Function(int players)? note;

  final String id;
  final String name;
  final String blurb;
  final int minPlayers;
  final int maxPlayers;
  final Color color;
  final WidgetBuilder art;

  /// A sample picture of the game in play, for the preview.
  final WidgetBuilder board;

  /// The basics, a few short lines.
  final List<String> rules;

  /// Rough length of a game for this many players.
  final int Function(int players) minutes;

  /// "Play at home": setup, gameplay and winning with your own cards.
  final HomeGuide atHome;

  /// Opens the game for this setup with its stake (and the [choice]
  /// picked in the preview, if the game has one); null = coming soon.
  final Widget Function(PlaySetup setup, StakeTicket stake, int? choice)? open;

  /// Only these table sizes, when not every count from min to max works
  /// (Spades: 2 or 4).
  final Set<int>? playerCounts;

  /// Something to pick in the preview before playing (Spades: points to
  /// play to).
  final GameChoice? choice;

  /// Opponents for the stake's winnings (teams: only the other team);
  /// default everyone else.
  final int Function(int players)? opponentsFor;

  /// The game with your party, online (null = not online yet). Opened on
  /// every phone when the host starts it.
  final Widget Function(PartyService party)? openOnline;

  int opponents(int players) => opponentsFor?.call(players) ?? players - 1;

  bool get available => open != null;

  bool fits(int players) =>
      players >= minPlayers && players <= maxPlayers && (playerCounts?.contains(players) ?? true);

  /// Length for this table (and choice, scaled from the default).
  int minutesFor(int players, int? picked) {
    final base = minutes(players);
    final c = choice;
    // Only point targets scale the length (on / off choices don't).
    if (c == null || picked == null || !c.showValues) return base;
    return max(1, (base * picked / c.values[c.initial]).round());
  }

  /// Why it can't start with this setup: (short badge, full sentence), or
  /// null when Play is on. [tile]: for home's grid, where a guest sees the
  /// games as they are (only the preview's Play! says the host picks).
  (String, String)? blocked(PlaySetup setup, {bool tile = false}) {
    final players = setup.players;
    if (!available) return ('Soon', '$name is coming soon.');
    // With friends it's 2 or more (Blackjack's Showdown too).
    final least = setup.mode == PlayMode.friends ? max(2, minPlayers) : minPlayers;
    if (players < least) {
      return (
        'Needs $least+',
        setup.mode == PlayMode.friends
            ? 'Needs $least+ players: invite a friend, or switch to Bots.'
            : 'Needs $least+ players: add a bot.',
      );
    }
    if (players > maxPlayers) {
      return ('Max $maxPlayers', 'For up to $maxPlayers players: you have $players. Take a bot away.');
    }
    final counts = playerCounts;
    if (counts != null && !counts.contains(players)) {
      final list = (counts.toList()..sort()).join(' or ');
      return ('$list players', '$name is for $list players: you have $players. Change the number of bots.');
    }
    if (setup.mode == PlayMode.friends) {
      final party = setup.party;
      if (openOnline == null) {
        return ('Online soon', '$name with friends is coming soon. Switch to Bots to play it now.');
      }
      if (party == null) return ('Offline', 'Playing with friends needs the internet.');
      // One game at a time (the preview shows this game's own way back in;
      // home's card says which game it is).
      final on = partyGameOn(party);
      if (on != null) {
        if (on == id) {
          return (
            playingBadge(party),
            party.leftGame
                ? 'You left this game. Rejoin takes your seat back as it stands.'
                : party.inGame
                ? 'You’re playing this one.'
                : party.watching
                ? 'This game started before you joined: watch it live. You’ll be in the next one.'
                : 'This game started before you joined. You’ll be in the next one.',
          );
        }
        final playing = gameById(on)?.name ?? 'a game';
        return (
          'After the game',
          'Your party is playing $playing. Other games open once it’s over'
              '${party.isHost ? ', or when you end it (on home or the party screen)' : ''}.',
        );
      }
      if (!tile && party.mode == 'host' && !party.isHost) {
        return ('Host picks', '${party.hostName} picks the game. It starts here by itself.');
      }
    }
    return null;
  }

  /// The badge on the tile of the game your party is playing (the tile
  /// stays lit: it's the way back in).
  static String playingBadge(PartyService party) => outOf(party.match, party.uid) != null
      ? 'You’re out'
      : party.inGame
      ? 'Playing now'
      : party.leftGame
      ? 'You left'
      : 'On now';

  String get playersLabel {
    final counts = playerCounts;
    if (counts != null) return '${(counts.toList()..sort()).join(' or ')} players';
    return minPlayers == maxPlayers ? '$minPlayers players' : '$minPlayers–$maxPlayers players';
  }
}

/// One choice made in the preview before a game starts.
class GameChoice {
  const GameChoice({
    required this.label,
    required this.values,
    required this.names,
    this.initial = 0,
    this.info,
    this.showValues = true,
    this.online = 'target',
    this.sends,
    this.pages = const {},
    this.saved,
  });

  /// The value picked elsewhere and remembered (the Poker Lounge's switch):
  /// the preview goes by it and shows no picker of its own.
  final int Function(Account account)? saved;

  /// What each value is sent as, where it isn't the number itself (none:
  /// the option's left out).
  final Map<int, Object>? sends;

  /// The preview's words and picture for a value, where it's another game.
  final Map<int, ChoicePage> pages;

  /// The option it's sent as online ({target: 250}, {wars: 1}).
  final String online;

  /// Explained behind an (i) next to the choice.
  final String? info;

  /// Show the number with each name ("Quick 150"); off for on / off choices.
  final bool showValues;

  /// "Play to".
  final String label;
  final List<int> values;

  /// "Quick", "Normal", "Long".
  final List<String> names;
  final int initial;

  /// The option for value [v], for an online game.
  Map<String, Object?> optionsFor(int v) => {online: ?(sends == null ? v : sends![v])};
}

/// What a game's preview shows for one of its [GameChoice]s.
class ChoicePage {
  const ChoicePage({
    required this.blurb,
    required this.board,
    required this.rules,
    required this.atHome,
    this.name,
    this.color,
  });

  /// Its own name and colour (null: the game's).
  final String? name;
  final Color? color;

  final String blurb;
  final WidgetBuilder board;
  final List<String> rules;
  final HomeGuide atHome;
}

final games = <GameInfo>[
  GameInfo(
    id: 'holdem',
    notes: const PokerNotes(),
    // Lives in the Poker Lounge (not on home's grid).
    name: 'Poker Sit & Go',
    blurb: 'Two cards and a straight face.',
    minPlayers: 2,
    maxPlayers: 6,
    color: Toon.green,
    art: (_) => const HoldemArt(),
    board: (_) => const HoldemPreview(),
    rules: const [
      'Everyone gets two cards of their own. Five shared cards come out in the middle: three (the flop), '
          'then one (the turn), then one more (the river).',
      'Make the best five-card hand from your two and the five shared. Tap your hand to see the rankings.',
      'Each round, check, bet, call, raise or fold. Win the pot with the best hand at the end, or by making '
          'everyone else fold.',
      'Sit & Go: everyone starts with 1,500 chips and the blinds go up as you play. Last one with chips wins.',
    ],
    // Bot-only runs: ~25 hands heads-up to ~65 six-handed; more players,
    // longer hands.
    minutes: (players) => const {2: 10, 3: 15, 4: 20, 5: 30}[players] ?? 35,
    atHome: holdemAtHome,
    choice: GameChoice(
      label: 'Game',
      values: [for (final v in PokerVariant.values) v.index],
      names: [for (final v in PokerVariant.values) v.short],
      showValues: false,
      online: 'game',
      saved: (account) => account.poker.index,
      sends: {PokerVariant.draw.index: PokerVariant.draw.name},
      pages: {
        PokerVariant.draw.index: ChoicePage(
          name: PokerVariant.draw.label,
          color: Toon.red,
          blurb: 'Five of your own. Swap what you don’t like.',
          board: (_) => const DrawPreview(),
          rules: const [
            'Everyone gets five cards of their own. Nothing is shared.',
            'Bet once, then tap the cards you want to swap for new ones, up to all five. Or keep what you have.',
            'Bet once more. The best five-card hand wins the pot, or make everyone else fold.',
            'Watch how many the others swap: it says a lot.',
            'Sit & Go: 1,500 chips each and the blinds go up. Last one with chips wins.',
          ],
          atHome: drawAtHome,
        ),
      },
    ),
    open: (setup, stake, choice) => PokerScreen(
      bots: setup.botCount,
      difficulty: setup.difficulty,
      stake: stake,
      variant: PokerVariant.values[choice ?? 0],
    ),
    // Joined after it started: the live card until the next one.
    openOnline: (party) => WatchGate(
      party: party,
      gameId: 'holdem',
      builder: (party) => PokerScreen.online(party: party),
    ),
  ),
  GameInfo(
    id: 'blackjack',
    notes: const BjNotes(),
    name: 'Blackjack Tables',
    blurb: 'The dealer has no choice. You do.',
    minPlayers: 1,
    maxPlayers: 6,
    color: Toon.green,
    art: (_) => const BlackjackArt(),
    board: (_) => const BlackjackPreview(),
    rules: const [
      'Casino rules: everyone plays against the dealer, betting straight from your balance. Stay as long as '
          'you like and leave whenever you want.',
      'Get closer to 21 than the dealer without going over. Face cards are 10, an Ace is 1 or 11.',
      'Hit for another card or stand. Double: twice the bet, one more card. Split two of a kind into two hands.',
      'The dealer draws to 17, then stops. Beat them to double your bet; an Ace and a 10 first up is Blackjack, '
          'paying 3 to 2. Set the house rules (soft 17, payout, decks, insurance, surrender) in the lobby.',
      'With your party it\'s a Showdown: everyone stakes in and starts with 1,000 chips at one table, each '
          'playing their own hands against the dealer side by side (no insurance). After the rounds, the most '
          'chips takes the pot.',
    ],
    minutes: (players) => 8 + players,
    atHome: blackjackAtHome,
    staked: false,
    direct: true,
    open: (_, _, _) => const BjLobby(),
    // With the party: Showdown (the preview's stake and rounds).
    choice: const GameChoice(
      label: 'Rounds',
      values: showdownRoundChoices,
      names: ['Quick', 'Normal', 'Long'],
      initial: 1,
      online: 'rounds',
    ),
    openOnline: (party) => OnlineGameFrame(
      party: party,
      gameId: 'blackjack',
      builder: (link, ticket) => BjScreen.party(link: link, stake: ticket),
    ),
  ),
  GameInfo(
    id: 'spades',
    notes: const SpadesNotes(),
    name: 'Spades',
    blurb: 'A bid is a promise.',
    minPlayers: 2,
    maxPlayers: 4,
    color: Toon.teal,
    art: (_) => const SpadesArt(),
    board: (_) => const SpadesPreview(),
    rules: const [
      'Everyone gets 13 cards. Four players: you and a partner (sitting opposite) against two. Two players: each '
          'for yourself.',
      'Bid how many tricks you think you can win, or Nil: none at all, for a big bonus.',
      "Follow the suit that was led if you can. Spades always win; you can't lead them until one has been played.",
      'Make your bid to score 10 a trick; miss it and lose 10 a trick. Extra tricks are bags: 10 of them cost 100.',
    ],
    // Bot games at 250: ~4 hands of 13 tricks.
    minutes: (players) => players == 2 ? 12 : 14,
    atHome: spadesAtHome,
    playerCounts: const {2, 4},
    choice: const GameChoice(
      label: 'Play to',
      values: [150, 250, 500],
      names: ['Quick', 'Normal', 'Long'],
      initial: 1,
    ),
    opponentsFor: (players) => players == 4 ? 2 : 1,
    open: (setup, stake, target) =>
        SpadesScreen(bots: setup.botCount, difficulty: setup.difficulty, stake: stake, target: target ?? 250),
    // Four players pick partners first; then the table.
    openOnline: (party) => OnlineGameFrame(
      party: party,
      gameId: 'spades',
      watchable: true,
      builder: (link, ticket) =>
          link.seated ? SpadesScreen.online(link: link, stake: ticket) : PartnerPicker(party: party),
    ),
  ),
  GameInfo(
    id: 'hearts',
    notes: const HeartsNotes(),
    name: 'Hearts',
    blurb: 'Take none. Or all 26.',
    minPlayers: 3,
    maxPlayers: 4,
    color: const Color(0xFFFF9DB8),
    art: (_) => const HeartsArt(),
    board: (_) => const HeartsPreview(),
    rules: const [
      'Points are bad: every heart you take is 1, the Queen of spades is 13. The fewest points win.',
      'Pass three cards you don\'t want to someone else: left, then right, then across, then a hand with no '
          'passing.',
      'Follow the suit that was led if you can; the highest card of it takes the trick. Can\'t follow? Throw '
          'someone a heart, or the Queen.',
      'Take all 26 points in one hand and you shoot the moon: nothing for you, 26 for everyone else.',
    ],
    // Bot games at 50: ~5 hands of 13 tricks (three players: ~4 of 17).
    minutes: (players) => 10,
    atHome: heartsAtHome,
    choice: const GameChoice(label: 'Play to', values: [50, 100], names: ['Normal', 'Long'], initial: 0),
    open: (setup, stake, target) =>
        HeartsScreen(bots: setup.botCount, difficulty: setup.difficulty, stake: stake, target: target ?? 50),
    openOnline: (party) => OnlineGameFrame(
      party: party,
      gameId: 'hearts',
      watchable: true,
      builder: (link, ticket) => HeartsScreen.online(link: link, stake: ticket),
    ),
  ),
  GameInfo(
    id: 'gofish',
    notes: const FishNotes(),
    name: 'Go Fish',
    blurb: 'Ask nicely. Forget nothing.',
    minPlayers: 2,
    maxPlayers: 6,
    color: Toon.blue,
    art: (_) => const FishArt(),
    board: (_) => const GoFishPreview(),
    rules: const [
      'On your turn, ask a player for a rank you already hold: "Got any Kings?"',
      'If they have any, they hand them all over and you go again. If not: "Go fish!" Draw from the pond.',
      'Collect all four of a rank to make a book. Most books at the end wins.',
    ],
    minutes: (players) => 5 + players * 2,
    atHome: fishAtHome,
    open: (setup, stake, _) => FishScreen(bots: setup.botCount, difficulty: setup.difficulty, stake: stake),
    openOnline: (party) => OnlineGameFrame(
      party: party,
      gameId: 'gofish',
      watchable: true,
      builder: (link, ticket) => FishScreen.online(link: link, stake: ticket),
    ),
  ),
  GameInfo(
    id: 'bs',
    notes: const BsNotes(),
    name: 'BS',
    blurb: 'Say it like you mean it.',
    minPlayers: 2,
    maxPlayers: 6,
    color: const Color(0xFFE0505E),
    art: (_) => const BsArt(),
    board: (_) => const BsPreview(),
    rules: const [
      'Turns ask for Aces, then 2s, 3s… up to Kings and round again. Put 1 to 4 cards face down and say what they '
          'are: "Two 7s". They don\'t have to be.',
      'After every play anyone can call BS! If any card isn\'t what was said, the liar takes the pile. If it was '
          'all true, the caller does.',
      'All four of a rank go to the Ghost. When that rank comes round, feed it any one card.',
      'First to get rid of every card, without being caught on the last play, wins.',
    ],
    minutes: (players) => 6 + players * 2,
    atHome: bsAtHome,
    open: (setup, stake, _) => BsScreen(bots: setup.botCount, difficulty: setup.difficulty, stake: stake),
    openOnline: (party) => OnlineGameFrame(
      party: party,
      gameId: 'bs',
      builder: (link, ticket) => BsScreen.online(link: link, stake: ticket),
    ),
  ),
  GameInfo(
    id: 'crazy8',
    notes: const EightsNotes(),
    name: 'Crazy Eights',
    blurb: 'An eight changes the subject.',
    minPlayers: 2,
    maxPlayers: 4,
    color: Toon.orange,
    art: (_) => const EightsArt(),
    board: (_) => const CrazyEightsPreview(),
    rules: const [
      'Play a card that matches the top of the pile by suit or by number.',
      'Eights are wild: play one any time and choose the next suit.',
      "Can't play? Draw a card. First to get rid of all their cards wins.",
    ],
    minutes: (players) => 3 + players * 2,
    atHome: eightsAtHome,
    open: (setup, stake, _) => EightsScreen(bots: setup.botCount, difficulty: setup.difficulty, stake: stake),
    openOnline: (party) => OnlineGameFrame(
      party: party,
      gameId: 'crazy8',
      watchable: true,
      builder: (link, ticket) => EightsScreen.online(link: link, stake: ticket),
    ),
  ),
  GameInfo(
    id: 'gops',
    notes: const GopsNotes(),
    name: 'Goofspiel',
    blurb: 'Outbid them by one.',
    minPlayers: 2,
    maxPlayers: 3,
    color: Toon.yellow,
    art: (_) => const GopsArt(),
    board: (_) => const GopsPreview(),
    rules: const [
      'The 13 diamonds are the prizes. Everyone else gets a full suit, Ace to King, to bid with.',
      'A prize is turned up. Everyone picks a card from their hand in secret; they are shown together, and the '
          'highest wins the prize. Ace is low, King is high.',
      'Every card bids once, then it\'s gone. A tie for the highest bid: nobody wins it, and it goes with the next '
          'prize to whoever wins that.',
      'After all 13 prizes, the most points wins (Ace 1 up to King 13).',
    ],
    // 13 quick turns.
    minutes: (_) => 5,
    atHome: goofspielAtHome,
    open: (setup, stake, _) => GopsScreen(bots: setup.botCount, difficulty: setup.difficulty, stake: stake),
    openOnline: (party) => OnlineGameFrame(
      party: party,
      gameId: 'gops',
      watchable: true,
      builder: (link, ticket) => GopsScreen.online(link: link, stake: ticket),
    ),
  ),
  GameInfo(
    id: 'blitz',
    notes: const BlitzNotes(),
    name: 'Blitz',
    blurb: 'Their castle, card by card.',
    minPlayers: 2,
    maxPlayers: 6,
    color: Toon.red,
    art: (_) => const BlitzArt(),
    board: (_) => const BlitzPreview(),
    rules: const [
      'Everyone has a castle: a row of cards, face down except the top. Those are your lives. You also hold 4 cards.',
      'On your turn draw one, then: strike a face-up castle card with the same value, scout (throw a card away to '
          'turn one face up), fortify your own castle, or play a pair to draw two and go again.',
      'Aces are wild values. Five cards of one colour: BLITZ, knocking down every face-up card in a castle.',
      'Last castle standing wins. 2–4 players use one deck; 5–6 use two, shuffled together.',
    ],
    minutes: (players) => 4 + players * 2,
    atHome: blitzAtHome,
    note: (players) => Blitz.decksFor(players) == 1 ? '1 deck' : '2 decks shuffled together',
    choice: const GameChoice(
      label: 'Wars',
      values: [0, 1],
      names: ['Off', 'On'],
      info: blitzWarsInfo,
      showValues: false,
      online: 'wars',
    ),
    open: (setup, stake, wars) =>
        BlitzScreen(bots: setup.botCount, difficulty: setup.difficulty, stake: stake, wars: wars == 1),
    openOnline: (party) => OnlineGameFrame(
      party: party,
      gameId: 'blitz',
      watchable: true,
      builder: (link, ticket) => BlitzScreen.online(link: link, stake: ticket),
    ),
  ),
  GameInfo(
    id: 'bank',
    notes: const BankNotes(),
    name: 'Bank!',
    blurb: 'Greed pays. Until a seven.',
    minPlayers: 2,
    maxPlayers: 6,
    color: Toon.purple,
    art: (_) => const BankArt(),
    board: (_) => const BankPreview(),
    rules: const [
      'Every roll of the two dice adds to the bank. Anyone can tap Bank! at any time to keep its total and sit '
          'the rest of the round out.',
      'The first three rolls are safe: a 7 adds 70. After that, a 7 ends the round and whoever hasn\'t banked gets '
          'nothing.',
      'Doubles after the first three rolls double the bank.',
      'Highest score after the last round wins.',
    ],
    minutes: (players) => 6 + players,
    atHome: bankAtHome,
    open: (setup, stake, rounds) =>
        BankScreen(bots: setup.botCount, difficulty: setup.difficulty, stake: stake, rounds: rounds ?? 15),
    companion: 'bank',
    choice: const GameChoice(
      label: 'Rounds',
      values: [10, 15, 20],
      names: ['Quick', 'Normal', 'Long'],
      initial: 1,
      online: 'rounds',
    ),
    openOnline: (party) => OnlineGameFrame(
      party: party,
      gameId: 'bank',
      watchable: true,
      builder: (link, ticket) => BankScreen.online(link: link, stake: ticket),
    ),
  ),
  GameInfo(
    id: 'farkle',
    notes: const FarkleNotes(),
    name: 'Farkle',
    blurb: 'One more roll. Probably.',
    minPlayers: 2,
    maxPlayers: 6,
    color: const Color(0xFF2BA58A),
    art: (_) => const FarkleArt(),
    board: (_) => const FarklePreview(),
    rules: const [
      'Roll six dice. Keep at least one that scores: 1 = 100, 5 = 50, three of a kind = face × 100 (1s: 1000), '
          'straights and three pairs 1500.',
      'Then roll the rest for more, or bank the turn. A roll with nothing to keep is a Farkle: the turn\'s points '
          'are gone. Keep all six: hot dice, roll them all again.',
      'First to the target sets the score to beat; everyone else gets one more turn.',
    ],
    minutes: (players) => 6 + players * 3,
    atHome: farkleAtHome,
    choice: const GameChoice(
      label: 'Play to',
      values: [5000, 10000],
      names: ['Quick', 'Classic'],
      initial: 1,
    ),
    open: (setup, stake, target) => FarkleScreen(
      bots: setup.botCount,
      difficulty: setup.difficulty,
      stake: stake,
      target: target ?? 10000,
    ),
    openOnline: (party) => OnlineGameFrame(
      party: party,
      gameId: 'farkle',
      watchable: true,
      builder: (link, ticket) => FarkleScreen.online(link: link, stake: ticket),
    ),
  ),
  GameInfo(
    id: 'liars',
    notes: const LiarsNotes(),
    name: 'Liar\'s Dice',
    blurb: 'Everyone lies. By how much?',
    minPlayers: 2,
    maxPlayers: 6,
    color: const Color(0xFFD0604C),
    art: (_) => const LiarsArt(),
    board: (_) => const LiarsPreview(),
    rules: const [
      'Everyone shakes dice under a cup and sees only their own.',
      'In turn, bid on the whole table: "three 5s" = at least three 5s under all the cups. Raise the count, or the '
          'face. Ones are wild.',
      'Or call Liar! All cups come up: a short bid costs the bidder a die, a good one costs you. Spot on: call it '
          'exactly to win a die back.',
      'Out of dice, out. The last cup standing wins.',
    ],
    minutes: (players) => 4 + players * 2,
    atHome: liarsAtHome,
    choice: const GameChoice(
      label: 'Dice each',
      values: [3, 4, 5],
      names: ['Quick', 'Short', 'Classic'],
      initial: 2,
      online: 'dice',
    ),
    open: (setup, stake, dice) => LiarsScreen(
      bots: setup.botCount,
      difficulty: setup.difficulty,
      stake: stake,
      rules: LiarsRules(dice: dice ?? 5),
    ),
    openOnline: (party) => OnlineGameFrame(
      party: party,
      gameId: 'liars',
      watchable: true,
      builder: (link, ticket) => LiarsScreen.online(link: link, stake: ticket),
    ),
  ),
  GameInfo(
    id: 'sunk',
    notes: const SunkNotes(),
    name: 'Sunk',
    blurb: 'Surface rich, or not at all.',
    minPlayers: 2,
    maxPlayers: 6,
    color: const Color(0xFF2B8FB3),
    art: (_) => const SunkArt(),
    board: (_) => const SunkPreview(),
    rules: const [
      'Dive: flip a card from the sea, then keep it or the face-up drift card. Or surface to bank your bag.',
      'Each number fits in your bag once. Nothing you can keep? You sink and lose the bag.',
      'There\'s one 1, two 2s … eight 8s: big treasures score more but are likelier to come again.',
      'Six different treasures: +15. Most treasure after the last round wins.',
    ],
    minutes: (players) => 2 + players,
    atHome: sunkAtHome,
    choice: const GameChoice(
      label: 'Rounds',
      values: sunkRoundChoices,
      names: ['Quick', 'Normal', 'Long'],
      initial: 1,
      online: 'rounds',
    ),
    open: (setup, stake, rounds) => SunkScreen(
      bots: setup.botCount,
      difficulty: setup.difficulty,
      stake: stake,
      // (a save from the first rules kept its target score here)
      rounds: sunkRoundChoices.contains(rounds) ? rounds! : sunkRounds,
    ),
    openOnline: (party) => OnlineGameFrame(
      party: party,
      gameId: 'sunk',
      watchable: true,
      builder: (link, ticket) => SunkScreen.online(link: link, stake: ticket),
    ),
  ),
  GameInfo(
    id: 'mahjong',
    notes: const MahjongNotes(),
    name: 'Mahjong',
    blurb: 'Pick a hand. Tell no one.',
    // Always four at the table: bots fill the empty seats.
    minPlayers: 2,
    maxPlayers: 4,
    color: const Color(0xFF2FA37E),
    art: (_) => const MahjongArt(),
    board: (_) => const MahjongPreview(),
    rules: const [
      'American Mahjong: four at the table, 152 tiles with flowers and jokers, and a card of winning lines.',
      'First the Charleston: everyone passes three unwanted tiles right, across and left.',
      'Then draw one, discard one. Call a discard to finish a pung, kong or quint face up; jokers stand in for '
          'any tile in a group of three or more.',
      'Match a line on the card exactly and call Mahjong! The line says what it pays; whoever discarded the '
          'winning tile pays double.',
    ],
    minutes: (_) => 20,
    atHome: mahjongAtHome,
    note: (players) => players < 4 ? 'Bots fill the empty seats' : 'Four at the table',
    opponentsFor: (_) => 3,
    choice: const GameChoice(
      label: 'Length',
      values: [1, 4],
      names: ['One hand', 'Four hands'],
      initial: 1,
      showValues: false,
      info:
          'Four hands: everyone is East once, and the most points at the end wins. One hand: a single deal.',
      online: 'hands',
    ),
    open: (setup, stake, hands) =>
        MahjongScreen(difficulty: setup.difficulty, stake: stake, hands: hands ?? 4),
    openOnline: (party) => OnlineGameFrame(
      party: party,
      gameId: 'mahjong',
      builder: (link, ticket) => MahjongScreen.online(link: link, stake: ticket),
    ),
  ),
  GameInfo(
    id: 'connect4',
    notes: const RowNotes(),
    name: 'Four in a Row',
    blurb: 'They need four too.',
    minPlayers: 2,
    maxPlayers: 2,
    color: Toon.purple,
    art: (_) => const RowArt(),
    board: (_) => const FourInARowPreview(),
    rules: const [
      'Take turns dropping a disc into a column. It falls to the lowest free space.',
      'First to line up four of their colour wins: across, up and down, or diagonally.',
    ],
    minutes: (_) => 5,
    atHome: rowAtHome,
    open: (setup, stake, _) => RowScreen(difficulty: setup.difficulty, stake: stake),
    openOnline: (party) => RowScreen.online(party: party),
  ),
];

/// Party games that aren't tiles of their own: the poker tournament, set
/// up in the Poker Lounge (Friend mode). Opened on every phone like the
/// rest ([gameById]).
final partyGames = <GameInfo>[
  GameInfo(
    id: 'tourney',
    notes: const PokerNotes(),
    name: 'Poker Tournament',
    blurb: 'Outlast the field. And each other.',
    minPlayers: 2,
    maxPlayers: 6,
    color: Toon.green,
    art: (_) => const TourneyArt(),
    board: (_) => const HoldemPreview(),
    rules: const [
      'Your party and bots in a field of 12, 18 or 27, at tables of six. Everyone starts with 1,500 chips.',
      'Every table plays at once; the blinds go up every three minutes. Tables break up as players go, '
          'down to the final table.',
      'Last one with chips wins. With a buy-in, the top three (four of 27) are paid from the pool.',
    ],
    minutes: (_) => 40,
    atHome: holdemAtHome,
    openOnline: (party) => TourneyPartyScreen(party: party),
  ),
];

/// The game your party is playing (its id), if any: from the match when
/// you can see it (you're seated), else from the party's own note (you
/// joined after it started: only those seated read the match).
String? partyGameOn(PartyService party) {
  if (party.playing) return party.match!['game'] as String?;
  final note = party.nowPlaying;
  final m = party.match;
  if (note == null || (m != null && m['id'] == note['match'])) return null;
  return note['game'] as String?;
}

/// A game by its id: home's or a party game.
GameInfo? gameById(Object? id) => [...games, ...partyGames].where((g) => g.id == id).firstOrNull;
