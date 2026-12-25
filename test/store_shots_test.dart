import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:duel/core/account/account.dart';
import 'package:duel/core/avatars/faces.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/features/friends/friends_screen.dart';
import 'package:duel/features/home/home_screen.dart';
import 'package:duel/features/tabletop/tabletop_screen.dart';
import 'package:duel/games/liars/ui/liars_screen.dart';
import 'package:duel/games/mahjong/ui/mahjong_screen.dart';
import 'package:duel/games/poker/ui/poker_screen.dart';
import 'package:duel/games/spades/ui/spades_screen.dart';
import 'package:duel/main.dart';
import 'package:duel_engine/difficulty.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'mahjong/mahjong_screen_test.dart' as mj;
import 'online/social_fakes.dart';
import 'poker/poker_screen_test.dart' show shuffleAndDeal, yourTurn;

/// The screens in the store pictures: `STORE=dir flutter test
/// test/store_shots_test.dart` saves dir/DEVICE_NAME.png, and
/// `node tool/store/pictures.cjs dir` makes the pictures from them (Play and
/// the App Store, `fastlane/metadata/`). Skipped without STORE.
void main() {
  final dir = Platform.environment['STORE'];

  /// The part of each picture the device fills (logical px).
  const devices = {
    'phone': Size(390, 722),
    'tablet': Size(640, 940),
    'iphone': Size(402, 860),
    'ipad': Size(744, 900),
  };

  const you = Avatar(color: AvatarColor.mint, hat: Hat.headphones, mouth: Mouth.grin);
  Account me() => Account()
    ..name = 'Sam'
    ..avatar = you;

  Widget wrap(Widget home) => AccountScope(
    account: me(),
    child: PlaySetupScope(
      setup: PlaySetup()..botCount = 3,
      child: MaterialApp(debugShowCheckedModeBanner: false, theme: Toon.theme(), home: home),
    ),
  );

  for (final MapEntry(key: device, value: size) in devices.entries) {
    group(device, skip: dir == null, () {
      void use(WidgetTester tester) {
        final scale = size.width > 700 ? 2.5 : 3.0;
        tester.view
          ..physicalSize = size * scale
          ..devicePixelRatio = scale;
        addTearDown(tester.view.reset);
      }

      Future<void> save(WidgetTester tester, String name) async {
        final image = await captureImage(tester.element(find.byType(MaterialApp)));
        final bytes = await tester.runAsync(() => image.toByteData(format: ui.ImageByteFormat.png));
        Directory(dir!).createSync(recursive: true);
        File('$dir/${device}_$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
      }

      Future<void> pumpFor(WidgetTester tester, int ms) async {
        for (var t = 0; t < ms; t += 50) {
          await tester.pump(const Duration(milliseconds: 50));
        }
      }

      testWidgets('friends', (tester) async {
        use(tester);
        final srv = socialServer();
        Future<void> run(Future<Object?> f) async {
          var done = false;
          unawaited(f.whenComplete(() => done = true));
          for (var i = 0; i < 200 && !done; i++) {
            unawaited(srv.publish());
            await tester.pump(const Duration(milliseconds: 20));
          }
        }

        final host = Phone(srv, account: me()..setDeviceNote('age', 'yes'));
        host.social.start();
        await run(host.social.hello(force: true));
        final friends = [
          for (final (name, face) in const [
            ('Ana', Avatar(color: AvatarColor.umber, hat: Hat.bun, eyes: Eyes.happy, extra: Extra.earrings)),
            ('Ben', Avatar(color: AvatarColor.peach, hat: Hat.cap, extra: Extra.beard)),
            ('Cleo', Avatar(color: AvatarColor.lilac, hat: Hat.wizard, eyes: Eyes.wink)),
            ('Dev', Avatar(color: AvatarColor.tan, hat: Hat.beanie, extra: Extra.glasses)),
            ('Mia', Avatar(color: AvatarColor.pink, hat: Hat.flower, mouth: Mouth.laugh)),
            ('Theo', Avatar(color: AvatarColor.sky, hat: Hat.cowboy, extra: Extra.mustache)),
          ])
            Phone(
              srv,
              account: Account()
                ..name = name
                ..avatar = face,
            ),
        ];
        for (final p in friends) {
          p.social.start();
          await run(p.social.hello(force: true));
          await run(p.social.friends.addByCode(host.social.friendCode!));
        }
        await tester.pumpWidget(
          DuelApp(
            account: host.account,
            setup: PlaySetup(party: host.party),
            party: host.party,
          ),
        );
        // "New friend" banners: out of the way.
        await run(Future<void>.delayed(const Duration(seconds: 3)));
        await pumpFor(tester, 12000);
        unawaited(
          Navigator.of(
            tester.element(find.byType(HomeScreen)),
          ).push(MaterialPageRoute<void>(builder: (_) => const FriendsScreen())),
        );
        await pumpFor(tester, 1500);
        await save(tester, 'friends');
        await tester.pumpWidget(const SizedBox());
        host.dispose();
        for (final p in friends) {
          p.dispose();
        }
        await tester.pump(const Duration(seconds: 1));
      });

      testWidgets('home and Tabletop', (tester) async {
        use(tester);
        await tester.pumpWidget(wrap(const HomeScreen()));
        await tester.pumpAndSettle();
        await save(tester, 'home');
        await tester.pumpWidget(wrap(const TabletopScreen()));
        await tester.pumpAndSettle();
        await save(tester, 'tabletop');
      });

      testWidgets("Hold'em", (tester) async {
        use(tester);
        await tester.pumpWidget(
          wrap(const PokerScreen(bots: 5, difficulty: Difficulty.normal, pace: 0.2, seed: 11)),
        );
        for (var i = 0, turns = 0; i < 20000 && turns < 2; i++) {
          await tester.pump(const Duration(milliseconds: 20));
          if (await shuffleAndDeal(tester)) continue;
          if (!yourTurn()) continue;
          turns++;
          await pumpFor(tester, 400);
          if (turns < 2) await tester.tap(find.byKey(const Key('call')));
        }
        await save(tester, 'holdem');
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 5));
      });

      testWidgets("Liar's Dice", (tester) async {
        use(tester);
        await tester.pumpWidget(
          wrap(const LiarsScreen(bots: 5, difficulty: Difficulty.normal, pace: 0.05, seed: 5)),
        );
        bool on(Key k) => switch (find.byKey(k).evaluate().firstOrNull?.widget) {
          final ToonButton b => b.onPressed != null,
          _ => false,
        };
        final counting = find.textContaining(RegExp('Counting… [2-9]'));
        for (var i = 0; i < 20000 && counting.evaluate().isEmpty; i++) {
          await tester.pump(const Duration(milliseconds: 10));
          if (on(const Key('liar'))) {
            await tester.tap(find.byKey(const Key('liar')));
          } else if (on(const Key('bid'))) {
            await tester.tap(find.byKey(const Key('bid')));
          }
        }
        await save(tester, 'liars');
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 5));
      });

      testWidgets('Mahjong', (tester) async {
        use(tester);
        await tester.pumpWidget(wrap(const MahjongScreen(difficulty: Difficulty.normal, pace: 0, seed: 7)));
        await mj.open(tester);
        final c = mj.controllerOf(tester);
        mj.setMidGame(c);
        await tester.pumpAndSettle();
        await save(tester, 'mahjong');
      });

      testWidgets('Spades', (tester) async {
        use(tester);
        await tester.pumpWidget(
          wrap(const SpadesScreen(bots: 3, difficulty: Difficulty.normal, pace: 0.2, seed: 2)),
        );
        await pumpFor(tester, 4000);
        await save(tester, 'spades');
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 5));
      });
    });
  }
}
