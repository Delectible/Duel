import 'package:flutter/material.dart';

import '../../core/account/account.dart';
import '../../core/account/surprise_face.dart';
import '../../core/avatars/faces.dart';
import '../../core/legal.dart';
import '../../core/online/join_link.dart';
import '../../core/online/party.dart';
import '../../core/online/social.dart';
import '../../core/theme/ghost_mark.dart';
import '../../core/theme/split_page.dart';
import '../../core/theme/toon.dart';
import '../friends/backup.dart';
import '../friends/link_device.dart';
import '../party/arrival.dart';
import 'first_game.dart';
import 'first_step.dart';

/// The first open (the real app): your name, or link this device to the
/// player you already are on another. Shown in place of [child] until a
/// name is given (or the device is linked).
class FirstRun extends StatelessWidget {
  const FirstRun({super.key, required this.on, required this.child});

  /// The real app (tests open home directly).
  final bool on;
  final Widget child;

  static const tip = 'welcome';

  /// A phone that hasn't been set up: no name, nothing played.
  static bool needed(Account a) => a.newPlayer;

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.of(context);
    if (!on) return child;
    // Once on each device, before the name: 18 or over, and the Terms
    // (1.13: someone who already plays is asked once too).
    if (FirstStep.needed(account)) return const FirstStepScreen();
    if (needed(account)) return const WelcomeScreen();
    if (FirstGame.asking(account)) return const FirstGameScreen();
    return child;
  }
}

class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key});

  static final privacy = Uri.parse(Legal.privacyUrl);

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  final _name = TextEditingController();

  /// A face to start with, already theirs; tap it for another.
  late Avatar _face = surpriseFace(AccountScope.read(context));

  /// Whose party the invite leads to, once the referee says.
  String? _host;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _go(Account account) {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    // "Let's play" with the Terms line under it is the agreeing.
    FirstStep.agreed(account);
    // An invite says who they're playing with; else that's the one question.
    if (JoinLink.pending.value == null && FriendLink.pending.value == null) FirstGame.ask(account);
    account
      ..avatar = _face
      ..name = name
      // The home banner asks the same; this screen has.
      ..tipShown(LinkOffer.tip)
      ..tipShown(FirstRun.tip);
  }

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.of(context);
    final online = Social.of(PartyScope.of(context)) != null;
    final ready = _name.text.trim().isNotEmpty;
    final intro = [
      const Center(child: GhostMark(size: 88)),
      const SizedBox(height: 14),
      Text(
        'Welcome to Duel',
        textAlign: TextAlign.center,
        style: Toon.text(30, weight: FontWeight.w700),
      ),
      const SizedBox(height: 4),
      Text(
        'Cards, dice and someone to beat.',
        textAlign: TextAlign.center,
        style: Toon.text(16, weight: FontWeight.w500, color: Toon.muted),
      ),
    ];
    final form = [
      // Opened by an invite link: whose party it leads to.
      InviteHello(onHost: (host) => setState(() => _host = host)),
      // Backed up with Play Games or Game Center: "Welcome back, Luca?"
      const WelcomeBack(),
      Text('What should we call you?', style: Toon.text(17)),
      const SizedBox(height: 6),
      Row(
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              ToonButton(
                key: const Key('welcome face'),
                color: Toon.card,
                padding: const EdgeInsets.all(5),
                tooltip: 'Another face',
                onPressed: () => setState(() => _face = surpriseFace(account)),
                child: Face.of(_face, size: 46),
              ),
              Positioned(
                right: -7,
                bottom: -5,
                child: IgnorePointer(
                  child: Container(
                    padding: const EdgeInsets.all(3),
                    decoration: Toon.box(Toon.yellow, radius: 9, shadow: 0),
                    child: const Icon(Icons.casino_rounded, size: 16, color: Toon.inkLight),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(width: 14),
          Expanded(
            child: ToonBox(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              shadow: 3,
              child: TextField(
                key: const Key('welcome name'),
                controller: _name,
                maxLength: 14,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.done,
                style: Toon.text(20),
                cursorColor: Toon.fg,
                decoration: const InputDecoration(
                  border: InputBorder.none,
                  counterText: '',
                  hintText: 'A name or nickname',
                ),
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _go(account),
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 14),
      ToonButton(
        key: const Key('welcome go'),
        color: Toon.green,
        onPressed: ready ? () => _go(account) : null,
        child: Text(
          _host == null ? "Let's play" : 'Join $_host’s party',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Toon.text(20, weight: FontWeight.w700),
        ),
      ),
      const SizedBox(height: 18),
      ToonBox(
        key: const Key('welcome link'),
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        child: Row(
          children: [
            const Icon(Icons.devices_rounded),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                online
                    ? 'Played in a browser, or on another device? Link this one: same balance, friends and progress.'
                    : 'Already play on another device? Connect to the internet to link this one.',
                style: Toon.text(14, weight: FontWeight.w500),
              ),
            ),
            TextButton(
              key: const Key('welcome link go'),
              onPressed: online
                  ? () => Navigator.of(
                      context,
                    ).push(MaterialPageRoute<void>(builder: (_) => const LinkInScreen()))
                  : null,
              child: Text('Link it', style: Toon.text(15, color: online ? Toon.purple : Toon.muted)),
            ),
          ],
        ),
      ),
      const SizedBox(height: 18),
      Text(
        'No sign-up. People you play online see your name and face. '
        'Pips are play money: they can\'t be bought, sold or cashed out.',
        textAlign: TextAlign.center,
        style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
      ),
      const SizedBox(height: 8),
      const LegalLine(key: Key('welcome privacy')),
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
              // Big windows: the two halves stay close together.
              ? MaxWidth(
                  max: 1000,
                  child: Row(
                    children: [
                      Expanded(child: column(intro)),
                      Expanded(child: column(form)),
                    ],
                  ),
                )
              : column([...intro, const SizedBox(height: 22), ...form]),
        ),
      ),
    );
  }
}
