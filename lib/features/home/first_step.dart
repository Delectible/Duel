import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../core/account/account.dart';
import '../../core/legal.dart';
import '../../core/theme/ghost_mark.dart';
import '../../core/theme/toon.dart';
import '../party/arrival.dart';

/// The step before a name, once on each device: "Are you 18 or over?"
/// (Duel has poker and blackjack for pretend money) and the Terms, in one
/// screen with one tap. The answer stays on the device as a yes or a no:
/// no birth date is asked, nothing is sent. [Legal.askAge] turns it off.
abstract final class FirstStep {
  static const _age = 'age', _terms = 'terms';

  /// Still to pass on this device.
  static bool needed(Account a) => Legal.askAge && a.deviceNote(_age) != 'yes';

  /// Said they're under 18.
  static bool refused(Account a) => a.deviceNote(_age) == 'no';

  static void answer(Account a, {required bool adult}) {
    a.setDeviceNote(_age, adult ? 'yes' : 'no');
    if (adult) agreed(a);
  }

  static void askAgain(Account a) => a.setDeviceNote(_age, null);

  /// They tapped through with the Terms line in front of them.
  static void agreed(Account a) => a.setDeviceNote(_terms, Legal.termsVersion);

  static bool hasAgreed(Account a) => a.deviceNote(_terms) == Legal.termsVersion;
}

/// "By playing you agree to the Terms of Use and Privacy Policy", the two
/// names as links.
class LegalLine extends StatefulWidget {
  const LegalLine({super.key, this.lead = 'By playing you agree to the'});

  final String lead;

  @override
  State<LegalLine> createState() => _LegalLineState();
}

class _LegalLineState extends State<LegalLine> {
  late final _terms = TapGestureRecognizer()..onTap = () => unawaited(Legal.open(Legal.termsUrl));
  late final _privacy = TapGestureRecognizer()..onTap = () => unawaited(Legal.open(Legal.privacyUrl));

  @override
  void dispose() {
    _terms.dispose();
    _privacy.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final plain = Toon.text(13, weight: FontWeight.w500, color: Toon.muted);
    final link = Toon.text(
      13,
      weight: FontWeight.w700,
      color: Toon.fg,
    ).copyWith(decoration: TextDecoration.underline, decorationColor: Toon.muted);
    return Text.rich(
      key: const Key('legal line'),
      TextSpan(
        style: plain,
        children: [
          TextSpan(text: '${widget.lead} '),
          TextSpan(
            text: 'Terms of Use',
            style: link,
            recognizer: _terms,
            semanticsLabel: 'Terms of Use, link',
          ),
          const TextSpan(text: ' and '),
          TextSpan(
            text: 'Privacy Policy',
            style: link,
            recognizer: _privacy,
            semanticsLabel: 'Privacy Policy, link',
          ),
          const TextSpan(text: '.'),
        ],
      ),
      textAlign: TextAlign.center,
    );
  }
}

class FirstStepScreen extends StatelessWidget {
  const FirstStepScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.of(context);
    final no = FirstStep.refused(account);
    final money = account.currency.noun == 'pips' ? 'pretend money' : 'play money';
    final children = no
        ? [
            const Center(child: GhostMark(size: 72)),
            const SizedBox(height: 14),
            Text(
              'See you in a few years',
              key: const Key('age sorry'),
              textAlign: TextAlign.center,
              style: Toon.text(26, weight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(
              'Duel’s card rooms are for adults, so this is as far as it goes for now. '
              'Thanks for being straight with us.',
              textAlign: TextAlign.center,
              style: Toon.text(16, weight: FontWeight.w500, color: Toon.muted),
            ),
            if (Legal.ageRetry) ...[
              const SizedBox(height: 18),
              TextButton(
                key: const Key('age again'),
                onPressed: () => FirstStep.askAgain(account),
                child: Text('I tapped the wrong one', style: Toon.text(14, color: Toon.muted)),
              ),
            ],
          ]
        : [
            // Opened by an invite link: whose party it leads to, first.
            const InviteHello(),
            const Center(child: GhostMark(size: 72)),
            const SizedBox(height: 14),
            Text(
              'One thing first',
              textAlign: TextAlign.center,
              style: Toon.text(28, weight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(
              'Duel has poker and blackjack, played for $money. Are you 18 or over?',
              key: const Key('age ask'),
              textAlign: TextAlign.center,
              style: Toon.text(17, weight: FontWeight.w500),
            ),
            const SizedBox(height: 18),
            ToonButton(
              // The sweep and the join-link walk pass first-run steps by this key.
              key: const Key('intro ok'),
              color: Toon.green,
              onPressed: () => FirstStep.answer(account, adult: true),
              child: Text('I’m 18 or over', style: Toon.text(20, weight: FontWeight.w700)),
            ),
            const SizedBox(height: 10),
            ToonButton(
              key: const Key('age no'),
              color: Toon.card,
              onPressed: () => FirstStep.answer(account, adult: false),
              child: Text('Not yet', style: Toon.text(17)),
            ),
            const SizedBox(height: 16),
            const LegalLine(lead: 'By going on you agree to the'),
            const SizedBox(height: 6),
            Text(
              'Nothing is bought, won or cashed out for real. Your answer stays on this device.',
              textAlign: TextAlign.center,
              style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
            ),
          ];
    return Scaffold(
      key: const Key('first step'),
      backgroundColor: Toon.paper,
      body: SafeArea(
        child: Center(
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
        ),
      ),
    );
  }
}
