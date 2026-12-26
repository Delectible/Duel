import 'dart:async';
import 'dart:io';

import 'package:duel/core/debug/performance_screen.dart';
import 'package:duel/core/account/account.dart';
import 'package:duel/core/account/stake.dart';
import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/help/home_guide.dart';
import 'package:duel/core/table/table_bits.dart';
import 'package:duel/features/moderator/mod_controller.dart';
import 'package:duel/features/moderator/moderator.dart';
import 'package:duel/games/poker/ui/cash_screen.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/theme/desktop.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/features/friends/friends_screen.dart';
import 'package:duel/features/home/home_screen.dart';
import 'package:duel/features/party/party_screen.dart';
import 'package:duel/features/profile/face_screen.dart';
import 'package:duel/features/profile/profile_screen.dart';
import 'package:duel/features/settings/settings_screen.dart';
import 'package:duel/features/store/store_screen.dart';
import 'package:duel/features/tabletop/scorer/scorer_screen.dart';
import 'package:duel/features/tabletop/tabletop_screen.dart';
import 'package:duel/games/bank/ui/bank_companion.dart';
import 'package:duel/games/bank/ui/bank_screen.dart';
import 'package:duel/games/blackjack/ui/bj_lobby.dart';
import 'package:duel/games/blackjack/ui/bj_screen.dart';
import 'package:duel/games/blitz/ui/blitz_screen.dart';
import 'package:duel/games/bs/ui/bs_screen.dart';
import 'package:duel/games/catalog.dart';
import 'package:duel/games/crazy_eights/ui/eights_screen.dart';
import 'package:duel/games/farkle/ui/farkle_screen.dart';
import 'package:duel/games/four_in_a_row/ui/row_screen.dart';
import 'package:duel/games/go_fish/ui/fish_screen.dart';
import 'package:duel/games/goofspiel/ui/gops_screen.dart';
import 'package:duel/games/liars/ui/liars_screen.dart';
import 'package:duel/games/mahjong/ui/mahjong_screen.dart';
import 'package:duel/games/poker/lounge/cash_lobby.dart';
import 'package:duel/games/poker/lounge/lounge_play.dart';
import 'package:duel/games/poker/lounge/lounge_screen.dart';
import 'package:duel/games/poker/ui/poker_screen.dart';
import 'package:duel/games/hearts/ui/hearts_screen.dart';
import 'package:duel/games/spades/ui/spades_screen.dart';
import 'package:duel/games/sunk/ui/sunk_screen.dart';
import 'package:duel/main.dart';
import 'package:duel_engine/blackjack/bj_tables.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'moderator_test.dart' show FakeModApi;
import 'online/social_fakes.dart';
import 'recap/recap_test.dart' show game;
import 'screens.dart';

/// The browser build in desktop windows: every screen and game at every
/// size in [desktops], light and dark, with no layout errors; SHOTS=dir
/// saves a picture of each (`desktop_<screen>_<look>_<size>.png`).
/// By default (CI) four sizes that cover the extremes; DESKTOPS=all runs
/// all eight, DESKTOPS=hd,qhd only those.
Widget _wrap(Widget home, Account a) => AccountScope(
  account: a,
  child: PlaySetupScope(
    setup: PlaySetup(),
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: Toon.theme(),
      // As in DuelApp.
      builder: (context, child) => Zoom.app(child: SnackWidth(child: child!)),
      home: home,
    ),
  ),
);

Map<String, Size> get _sizes {
  final env = Platform.environment['DESKTOPS'];
  final only = env == 'all' ? null : (env ?? 'laptop_small,short_wide,qhd,ultrawide').split(',');
  return {
    for (final e in desktops.entries)
      if (only == null || only.contains(e.key)) e.key: e.value,
  };
}

Future<void> _frames(WidgetTester tester, int n) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets('a big window: forms keep a form\'s width and SnackBars don\'t span it; phones keep theirs', (
    tester,
  ) async {
    double widthOf(Finder f) => tester.getSize(f).width;
    for (final (where, size, desk) in [
      ('fullhd', desktops['fullhd']!, true),
      ('pixel9pro_land', phones['pixel9pro_land']!, false),
    ]) {
      desk ? useDesktop(tester, size) : usePhone(tester, size);
      await tester.pumpWidget(_wrap(const TabletopScreen(), Account()));
      await _frames(tester, 10);
      await tester.ensureVisible(find.byKey(const Key('tool teams')));
      await tester.tap(find.byKey(const Key('tool teams')));
      await _frames(tester, 20);
      final teams = widthOf(find.byKey(const Key('make teams')));
      expect(teams, desk ? lessThanOrEqualTo(720) : greaterThan(800), reason: where);
      ScaffoldMessenger.of(
        tester.element(find.byKey(const Key('make teams'))),
      ).showSnackBar(const SnackBar(content: Text('Saved')));
      await _frames(tester, 10);
      // The bar itself (the SnackBar's box spans the window round it).
      final snack = widthOf(
        find.descendant(of: find.byType(SnackBar), matching: find.byType(Material)).first,
      );
      expect(snack, desk ? lessThanOrEqualTo(560) : greaterThan(800), reason: where);
      await tester.pumpWidget(const SizedBox());
      await _frames(tester, 30);
      await tester.pumpWidget(_wrap(const ScorerSetup(), Account()));
      await _frames(tester, 10);
      final start = widthOf(find.byKey(const Key('start board')));
      expect(start, desk ? lessThanOrEqualTo(720) : greaterThan(800), reason: where);
      await tester.pumpWidget(const SizedBox());
      await _frames(tester, 30);
    }
  });

  for (final dark in [false, true]) {
    final look = dark ? 'dark' : 'light';
    // A group per look: a setUp outside one runs before every test, both
    // looks', so all of them were dark.
    group(look, () {
      setUp(() => Toon.dark = dark);
      tearDown(() => Toon.dark = false);

      for (final MapEntry(key: desk, value: size) in _sizes.entries) {
        for (final (name, screen) in [
          ('home', const HomeScreen()),
          ('profile', const ProfileScreen()),
          ('settings', const SettingsScreen()),
          ('performance', const PerformanceScreen()),
          ('store', const StoreScreen(tab: StoreTab.face)),
          ('store_records', const StoreScreen(tab: StoreTab.music)),
          ('store_gameplay', const StoreScreen(tab: StoreTab.gameplay)),
          ('store_sets', const StoreScreen(tab: StoreTab.sets)),
          ('face', const FaceScreen()),
          ('store_music', const StoreScreen(tab: StoreTab.music)),
          ('lounge', const LoungeScreen()),
          ('cash_lobby', CashLobbyScreen(now: () => 0)),
          ('tournaments', const TournamentScreen()),
          ('bosses', const BossTablesScreen()),
          ('bj_lobby', BjLobby(seed: 2, now: () => 0)),
          ('tabletop', const TabletopScreen()),
          ('scorer', const ScorerHome()),
          ('scorer_setup', const ScorerSetup()),
          ('bank_setup', const BankCompanionSetup()),
        ]) {
          testWidgets('$name, $look, $desk', (tester) async {
            useDesktop(tester, size);
            await tester.pumpWidget(_wrap(screen, Account()));
            await _frames(tester, 40);
            await shot(tester, 'desktop_${name}_${look}_$desk');
            expect(tester.takeException(), isNull);
          });
        }

        testWidgets('tabletop tools, $look, $desk', (tester) async {
          useDesktop(tester, size);
          await tester.pumpWidget(_wrap(const TabletopScreen(), Account()));
          await _frames(tester, 10);
          for (final tool in ['first', 'teams', 'dice', 'coin', 'wheel', 'dealer', 'chips']) {
            await tester.ensureVisible(find.byKey(Key('tool $tool')));
            await _frames(tester, 10);
            await tester.tap(find.byKey(Key('tool $tool')));
            await _frames(tester, 20);
            await shot(tester, 'desktop_tool_${tool}_${look}_$desk');
            expect(tester.takeException(), isNull, reason: tool);
            await tester.pageBack();
            await _frames(tester, 20);
          }
        });

        testWidgets('moderator, $look, $desk', (tester) async {
          useDesktop(tester, size);
          await tester.pumpWidget(
            _wrap(ModDashboard(api: FakeModApi(), every: const Duration(hours: 1)), Account()),
          );
          await _frames(tester, 8);
          for (final t in ModTab.values) {
            await tester.ensureVisible(find.byKey(Key('mod tab ${t.name}')));
            await tester.tap(find.byKey(Key('mod tab ${t.name}')));
            await _frames(tester, 8);
            await shot(tester, 'desktop_mod_${t.name}_${look}_$desk');
            expect(tester.takeException(), isNull, reason: t.name);
          }
          await tester.pumpWidget(const SizedBox());
        });

        testWidgets('end card, $look, $desk', (tester) async {
          useDesktop(tester, size);
          final a = Account();
          await tester.pumpWidget(
            _wrap(
              Scaffold(
                body: Zoom.game(
                  child: GameOverCard(
                    face: const Persona.you(),
                    title: 'You win!',
                    subtitle: 'Crazy Eights · first to empty your hand',
                    ticket: StakeTicket(
                      account: a,
                      gameId: 'crazy8',
                      stake: 10,
                      opponents: 1,
                      difficulty: Difficulty.normal,
                    ),
                    won: true,
                    onAgain: () {},
                    onLeave: () {},
                    recap: game(myPlace: 1),
                  ),
                ),
              ),
              a,
            ),
          );
          await _frames(tester, 20);
          await shot(tester, 'desktop_endcard_${look}_$desk');
          expect(tester.takeException(), isNull);
        });

        testWidgets('cash table, $look, $desk', (tester) async {
          useDesktop(tester, size);
          final a = Account()..cashIn(50);
          await tester.pumpWidget(
            _wrap(CashScreen(table: LocalCashTables.at(0)[0], buyIn: 50, pace: 0.2, seed: 1), a),
          );
          await _frames(tester, 60);
          await shot(tester, 'desktop_cash_${look}_$desk');
          expect(tester.takeException(), isNull);
        });

        for (final (name, screen) in [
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
          testWidgets('$name, $look, $desk', (tester) async {
            useDesktop(tester, size);
            await tester.pumpWidget(_wrap(screen, Account()));
            await _frames(tester, 80);
            await shot(tester, 'desktop_${name}_${look}_$desk');
            if (name == 'poker' && find.byKey(const Key('hand chart')).evaluate().isNotEmpty) {
              await tester.tap(find.byKey(const Key('hand chart')));
              await _frames(tester, 20);
              await shot(tester, 'desktop_hand_chart_${look}_$desk');
              expect(tester.takeException(), isNull);
              Navigator.of(tester.element(find.byType(PokerScreen))).pop();
              await _frames(tester, 20);
            }
            if (find.byKey(const Key('intro ok')).evaluate().isNotEmpty) {
              await tester.tap(find.byKey(const Key('intro ok')));
              await _frames(tester, 10);
            }
            await tester.tap(find.byKey(const Key('guide')));
            await _frames(tester, 20);
            expect(find.text('You are here'), findsWidgets);
            await shot(tester, 'desktop_${name}_guide_${look}_$desk');
            expect(tester.takeException(), isNull);
          });
        }

        // Previews (rules, sample board) open from home in the whole app.
        testWidgets('previews, $look, $desk', (tester) async {
          useDesktop(tester, size);
          await tester.pumpWidget(
            DuelApp(
              account: Account()..theme = dark ? ThemeChoice.dark : ThemeChoice.light,
              setup: PlaySetup()..botCount = 1,
            ),
          );
          await tester.pumpAndSettle();
          for (final game in games.where((g) => !g.direct && !g.tabletop)) {
            await openFromHome(tester, game.id, game.name);
            await shot(tester, 'desktop_preview_${game.id}_${look}_$desk');
            expect(tester.takeException(), isNull, reason: game.name);
            if (game.id == 'spades') {
              await tester.tap(find.byKey(const Key('play at home')));
              await tester.pumpAndSettle();
              await shot(tester, 'desktop_athome_${look}_$desk');
              expect(tester.takeException(), isNull);
              Navigator.of(tester.element(find.byType(HomeGuideScreen))).pop();
              await tester.pumpAndSettle();
            }
            await tester.ensureVisible(find.byKey(const Key('nevermind')));
            await tester.pumpAndSettle();
            await tester.tap(find.byKey(const Key('nevermind')));
            await tester.pumpAndSettle();
            // Hold'em comes back to the lounge.
            if (game.id == 'holdem') {
              Navigator.of(tester.element(find.byType(LoungeScreen))).pop();
              await tester.pumpAndSettle();
            }
          }
        });

        testWidgets('welcome, $look, $desk', (tester) async {
          useDesktop(tester, size);
          await tester.pumpWidget(
            DuelApp(
              account: Account()..theme = dark ? ThemeChoice.dark : ThemeChoice.light,
              setup: PlaySetup(),
              welcome: true,
            ),
          );
          await _frames(tester, 20);
          // The step before the name (18 or over), then the name.
          await shot(tester, 'desktop_first_step_${look}_$desk');
          expect(tester.takeException(), isNull);
          await tester.tap(find.byKey(const Key('intro ok')));
          await _frames(tester, 20);
          expect(find.byKey(const Key('welcome name')), findsOneWidget);
          await shot(tester, 'desktop_welcome_${look}_$desk');
          expect(tester.takeException(), isNull);
        });

        testWidgets('friends and party, $look, $desk', (tester) async {
          useDesktop(tester, size);
          final srv = socialServer();
          final account = Account()
            ..name = 'Luca'
            ..theme = dark ? ThemeChoice.dark : ThemeChoice.light;
          final luca = Phone(srv, account: account);
          final sam = Phone(srv, account: Account()..name = 'Sam');
          Future<void> wait([int ms = 600]) async {
            for (var i = 0; i < 6; i++) {
              unawaited(srv.publish());
              await tester.pump(Duration(milliseconds: ms ~/ 6));
            }
          }

          Future<void> run(Future<Object?> Function() f) async {
            var done = false;
            unawaited(f().then((_) => done = true));
            for (var i = 0; i < 200 && !done; i++) {
              unawaited(srv.publish());
              await tester.pump(const Duration(milliseconds: 20));
            }
          }

          for (final p in [luca, sam]) {
            p.social.start();
            await run(() => p.social.hello(force: true));
          }
          await run(() => sam.social.friends.addByCode(luca.social.friendCode!));
          await tester.pumpWidget(
            DuelApp(
              account: luca.account,
              setup: PlaySetup(party: luca.party),
              party: luca.party,
            ),
          );
          await wait();
          Future<void> go(Widget screen) async {
            unawaited(
              Navigator.of(
                tester.element(find.byType(HomeScreen)),
              ).push(MaterialPageRoute<void>(builder: (_) => screen)),
            );
            await wait();
          }

          await go(const FriendsScreen());
          await shot(tester, 'desktop_friends_${look}_$desk');
          expect(tester.takeException(), isNull);
          Navigator.of(tester.element(find.byType(FriendsScreen))).pop();
          await wait();
          await run(luca.party.create);
          await run(() => sam.party.join(luca.party.code!));
          await go(const PartyScreen());
          await wait();
          await shot(tester, 'desktop_party_${look}_$desk');
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
          luca.dispose();
          sam.dispose();
          await tester.pump(const Duration(seconds: 1));
        });
      }
    });
  }
}
