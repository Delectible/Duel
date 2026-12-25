import 'package:duel/core/debug/performance_screen.dart';
import 'package:duel/core/account/account.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/features/friends/friends_screen.dart';
import 'package:duel/features/home/home_screen.dart';
import 'package:duel/features/party/party_screen.dart';
import 'package:duel/features/profile/profile_screen.dart';
import 'package:duel/features/settings/settings_screen.dart';
import 'package:duel/features/store/store_screen.dart';
import 'package:duel/features/tabletop/scorer/scorer_screen.dart';
import 'package:duel/features/tabletop/tabletop_screen.dart';
import 'package:duel/games/bank/ui/bank_screen.dart';
import 'package:duel/games/blackjack/ui/bj_lobby.dart';
import 'package:duel/games/blackjack/ui/bj_screen.dart';
import 'package:duel/games/blitz/ui/blitz_screen.dart';
import 'package:duel/games/bs/ui/bs_screen.dart';
import 'package:duel/games/crazy_eights/ui/eights_screen.dart';
import 'package:duel/games/farkle/ui/farkle_screen.dart';
import 'package:duel/games/four_in_a_row/ui/row_screen.dart';
import 'package:duel/games/go_fish/ui/fish_screen.dart';
import 'package:duel/games/goofspiel/ui/gops_screen.dart';
import 'package:duel/games/liars/ui/liars_screen.dart';
import 'package:duel/games/mahjong/ui/mahjong_screen.dart';
import 'package:duel/games/poker/lounge/cash_lobby.dart';
import 'package:duel/games/poker/lounge/lounge_screen.dart';
import 'package:duel/games/poker/ui/poker_screen.dart';
import 'package:duel/games/hearts/ui/hearts_screen.dart';
import 'package:duel/games/spades/ui/spades_screen.dart';
import 'package:duel/games/sunk/ui/sunk_screen.dart';
import 'package:duel_engine/blackjack/bj_tables.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screens.dart';

/// A screen at rest draws nothing: no frame is asked for while a menu
/// just sits there, or while a bot game waits for you. One stray
/// animation that never stops (a spinner behind something, a pulse)
/// keeps the phone drawing 60-120 times a second for as long as the
/// screen is open (battery, heat), and in the browser redraws the whole
/// window each time.
///
/// If a screen is *meant* to move while it waits (keep it small, in a
/// `RepaintBoundary`, on a slow ticker), name it in [_moves] with why.
const _moves = <String, String>{};

Widget _wrap(Widget home) => AccountScope(
  account: Account(),
  child: PlaySetupScope(
    setup: PlaySetup(),
    child: MaterialApp(debugShowCheckedModeBanner: false, theme: Toon.theme(), home: home),
  ),
);

void main() {
  for (final (name, screen) in [
    ('home', const HomeScreen()),
    ('profile', const ProfileScreen()),
    ('settings', const SettingsScreen()),
    ('performance', const PerformanceScreen()),
    ('store', const StoreScreen(tab: StoreTab.face)),
    ('store music', const StoreScreen(tab: StoreTab.music)),
    ('lounge', const LoungeScreen()),
    ('cash lobby', CashLobbyScreen(now: () => 0)),
    ('blackjack lobby', BjLobby(seed: 2, now: () => 0)),
    ('tabletop', const TabletopScreen()),
    ('scorer', const ScorerHome()),
    ('friends', const FriendsScreen()),
    ('party', const PartyScreen()),
    ('poker', const PokerScreen(bots: 5, difficulty: Difficulty.normal, pace: 0.2, seed: 2)),
    ('eights', const EightsScreen(bots: 3, difficulty: Difficulty.normal, pace: 0.2, seed: 2)),
    ('fish', const FishScreen(bots: 5, difficulty: Difficulty.normal, pace: 0.2, seed: 2)),
    ('row', const RowScreen(difficulty: Difficulty.normal, pace: 0.2, seed: 2)),
    ('spades', const SpadesScreen(bots: 3, difficulty: Difficulty.normal, pace: 0.2, seed: 2)),
    ('hearts', const HeartsScreen(bots: 3, difficulty: Difficulty.normal, pace: 0.2, seed: 2)),
    ('blackjack', BjScreen(table: bjTables.first, bots: 4, pace: 0.2, seed: 2)),
    ('bank', const BankScreen(bots: 5, difficulty: Difficulty.normal, pace: 0.2, seed: 2)),
    ('gops', const GopsScreen(bots: 2, difficulty: Difficulty.normal, pace: 0.2, seed: 2)),
    ('blitz', const BlitzScreen(bots: 3, difficulty: Difficulty.normal, pace: 0.2, seed: 2)),
    ('farkle', const FarkleScreen(bots: 3, difficulty: Difficulty.normal, pace: 0.2, seed: 2)),
    ('liars', const LiarsScreen(bots: 3, pace: 0.2, seed: 2)),
    ('sunk', const SunkScreen(bots: 3, pace: 0.2, seed: 2)),
    ('bs', const BsScreen(bots: 3, difficulty: Difficulty.normal, pace: 0.2, seed: 2)),
    ('mahjong', const MahjongScreen(difficulty: Difficulty.normal, pace: 0.2, seed: 2)),
  ]) {
    testWidgets('$name at rest asks for no frames', skip: _moves.containsKey(name), (tester) async {
      usePhone(tester, phones['pixel9pro']!);
      await tester.pumpWidget(_wrap(screen));
      // Arrive, deal, let the bots play up to your turn.
      for (var i = 0; i < 200; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      // A first-time card (BS's Ghost) waits for its OK.
      if (find.byKey(const Key('intro ok')).evaluate().isNotEmpty) {
        await tester.tap(find.byKey(const Key('intro ok')));
      }
      for (var i = 0; i < 100; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      var asked = 0;
      for (var i = 0; i < 50; i++) {
        if (tester.binding.hasScheduledFrame) asked++;
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(asked, 0, reason: 'frames asked for in 5 s of doing nothing');
      expect(tester.binding.transientCallbackCount, 0, reason: 'animations still running');
      tester.takeException();
    });
  }
}
