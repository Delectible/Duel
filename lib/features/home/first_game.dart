import 'package:duel_engine/difficulty.dart';
import 'package:flutter/material.dart';
import '../../core/table/entrance.dart';

import '../../core/account/account.dart';
import '../../core/account/stake.dart';
import '../../core/avatars/faces.dart';
import '../../core/online/doing.dart';
import '../../core/session/places.dart';
import '../../core/session/play_setup.dart';
import '../../core/theme/split_page.dart';
import '../../core/theme/toon.dart';
import '../../games/blackjack/ui/bj_lobby.dart';
import '../../games/bot_game_route.dart';
import '../../games/catalog.dart';
import '../party/party_screen.dart';

/// A new player's one question, right after the name: who are you playing
/// with? Friends opens a party with its invite ready; or one of three quick
/// games is dealt at once, against one easy bot, for nothing. Whoever came
/// by an invite never sees it.
abstract final class FirstGame {
  static const _note = 'first game';

  /// Quick to know: nearly everyone has met them.
  static const ids = ['crazy8', 'connect4', 'blackjack'];

  /// Still to be answered on this device (it waits through a restart).
  static bool asking(Account a) => a.deviceNote(_note) != null;
  static void ask(Account a) => a.setDeviceNote(_note, 'ask');
  static void answered(Account a) => a.setDeviceNote(_note, null);
}

class FirstGameScreen extends StatelessWidget {
  const FirstGameScreen({super.key});

  /// Home comes up in place of this screen; [route] opens over it.
  static void _go(BuildContext context, Route<void>? route) {
    final account = AccountScope.read(context);
    final nav = Navigator.of(context);
    FirstGame.answered(account);
    if (route != null) nav.push(route).ignore();
  }

  void _friends(BuildContext context) {
    PlaySetupScope.read(context)?.mode = PlayMode.friends;
    _go(context, placeRoute(Place.party, (_) => const PartyScreen(start: true)));
  }

  void _play(BuildContext context, GameInfo game) {
    final account = AccountScope.read(context);
    if (game.id == 'blackjack') {
      // The floor under it, for afterwards; the table's what opens.
      return _go(
        context,
        PageRouteBuilder<void>(
          transitionDuration: Duration.zero,
          pageBuilder: (_, _, _) => const DoingMark(
            doing: DoingNow('bj', game: 'blackjack'),
            child: BjLobby(sitAtHome: true),
          ),
        ),
      );
    }
    final setup = PlaySetup()..difficulty = Difficulty.easy;
    final ticket = StakeTicket(
      account: account,
      gameId: game.id,
      stake: 0,
      opponents: 1,
      difficulty: Difficulty.easy,
    );
    _go(
      context,
      TableRoute<void>(
        game: game.id,
        color: game.color,
        art: game.art,
        builder: (_) => botGameScreen(game, setup, ticket, null),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.of(context);
    final hello = [
      Center(child: Face.of(account.avatar, size: 84)),
      const SizedBox(height: 10),
      Text(
        'Hi, ${account.name}!',
        textAlign: TextAlign.center,
        style: Toon.text(28, weight: FontWeight.w700),
      ),
      Text(
        'Who are you playing with?',
        key: const Key('first question'),
        textAlign: TextAlign.center,
        style: Toon.text(18, weight: FontWeight.w500, color: Toon.muted),
      ),
    ];
    final answers = [
      ToonButton(
        key: const Key('first friends'),
        color: Toon.purple,
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        onPressed: () => _friends(context),
        child: Row(
          children: [
            Icon(Icons.celebration_rounded, size: 34, color: Toon.on(Toon.purple)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Friends',
                    style: Toon.text(21, weight: FontWeight.w700, color: Toon.on(Toon.purple)),
                  ),
                  Text(
                    'Start a party and send them the link.',
                    textAlign: TextAlign.start,
                    style: Toon.text(14, weight: FontWeight.w500, color: Toon.on(Toon.purple)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 20),
      Text(
        'Or try a game now',
        textAlign: TextAlign.center,
        style: Toon.text(17, weight: FontWeight.w700),
      ),
      const SizedBox(height: 8),
      IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, id) in FirstGame.ids.indexed) ...[
              if (i > 0) const SizedBox(width: 10),
              Expanded(
                child: _Tile(game: gameById(id)!, onTap: () => _play(context, gameById(id)!)),
              ),
            ],
          ],
        ),
      ),
      const SizedBox(height: 10),
      Text(
        'Against easy bots, with nothing at stake.',
        textAlign: TextAlign.center,
        style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
      ),
      const SizedBox(height: 14),
      Center(
        child: TextButton(
          key: const Key('first look around'),
          onPressed: () => _go(context, null),
          child: Text('Just look around', style: Toon.text(15, color: Toon.muted)),
        ),
      ),
    ];
    Widget column(List<Widget> children) => Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    );
    return Scaffold(
      backgroundColor: Toon.paper,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) => isLandscape(box.biggest)
              ? MaxWidth(
                  max: 1000,
                  child: Row(
                    children: [
                      Expanded(flex: 4, child: column(hello)),
                      Expanded(flex: 6, child: column(answers)),
                    ],
                  ),
                )
              : column([...hello, const SizedBox(height: 26), ...answers]),
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({required this.game, required this.onTap});

  final GameInfo game;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ToonButton(
    key: Key('first ${game.id}'),
    color: game.color,
    padding: const EdgeInsets.fromLTRB(6, 10, 6, 8),
    onPressed: onTap,
    child: Column(
      children: [
        SizedBox(height: 64, child: FittedBox(child: game.art(context))),
        const SizedBox(height: 6),
        Expanded(
          child: Center(
            child: Text(
              game.id == 'blackjack' ? 'Blackjack' : game.name,
              textAlign: TextAlign.center,
              style: Toon.text(15, weight: FontWeight.w700, color: Toon.on(game.color)).copyWith(height: 1.1),
            ),
          ),
        ),
      ],
    ),
  );
}
