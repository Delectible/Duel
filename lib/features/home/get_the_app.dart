import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/account/account.dart';
import '../../core/debug/web_info.dart';
import '../../core/legal.dart';
import '../../core/online/party.dart';
import '../../core/online/screen_kind.dart';
import '../../core/online/social.dart';
import '../friends/link_device.dart';
import '../../core/theme/toon.dart';
import '../../core/web/web_page.dart';

/// In the browser: a small line on home saying Duel is an app too (Google
/// Play). On an iPhone or iPad, until Duel is in the App Store: add it to
/// the Home Screen (it then opens full screen, and can notify), with the
/// steps; not shown once it's opened from there. Closed once, gone for
/// good.
class GetTheApp extends StatefulWidget {
  const GetTheApp({super.key, this.web = kIsWeb, this.onApple, this.atHome});

  /// Shown only in the browser (tests say so).
  final bool web;

  /// An iPhone or iPad, and opened from its Home Screen (tests say so).
  final bool? onApple, atHome;
  bool get apple => onApple ?? (WebInfo.apple || defaultTargetPlatform == TargetPlatform.iOS);
  bool get standalone => atHome ?? WebInfo.standalone;

  static const tip = 'web.getApp';

  @override
  State<GetTheApp> createState() => _GetTheAppState();
}

class _GetTheAppState extends State<GetTheApp> {
  void _close(Account account) {
    account.tipShown(GetTheApp.tip);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.of(context);
    if (!widget.web || account.sawTip(GetTheApp.tip)) return const SizedBox.shrink();
    final iphone = widget.apple;
    // Already on the Home Screen.
    if (iphone && widget.standalone) return const SizedBox.shrink();
    // Chrome / Edge offer to install Duel (its own window, an icon): say so.
    return ValueListenableBuilder<bool>(
      valueListenable: WebPage.installable,
      builder: (context, installable, _) =>
          installable && !iphone ? _install(account) : _line(context, account, iphone),
    );
  }

  Widget _install(Account account) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: ToonBox(
      key: const Key('install duel'),
      padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
      child: Row(
        children: [
          const Icon(Icons.install_desktop_rounded),
          const SizedBox(width: 10),
          Expanded(child: Text('Install Duel: its own window and icon.', style: Toon.text(15))),
          TextButton(
            key: const Key('install duel go'),
            onPressed: () => unawaited(WebPage.install()),
            child: Text('Install', style: Toon.text(15, color: Toon.purple)),
          ),
          IconButton(
            tooltip: 'Not now',
            onPressed: () => _close(account),
            icon: Icon(Icons.close_rounded, color: Toon.muted),
          ),
        ],
      ),
    ),
  );

  Widget _line(BuildContext context, Account account, bool iphone) {
    // Online: the app as the same player (name, friends, balance, the
    // party you're in), not a stranger's fresh install.
    // (No app to send a phone to while Play's page is for testers only; a
    // computer's code opens in a phone's browser just as well.)
    if (!iphone && !Legal.playPublic && ScreenKind.here != ScreenKind.desktop) return const SizedBox.shrink();
    if (!iphone && Social.of(PartyScope.of(context)) != null) return _carryOn(context, account);
    if (!iphone && !Legal.playPublic) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: ToonBox(
        key: const Key('get the app'),
        padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
        child: Row(
          children: [
            const Icon(Icons.install_mobile_rounded),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                iphone ? 'Put Duel on your Home Screen.' : 'Duel is an app too (iPhone soon).',
                style: Toon.text(15),
              ),
            ),
            if (iphone)
              TextButton(
                key: const Key('get the app go'),
                onPressed: () => unawaited(_homeScreenSteps(context)),
                child: Text('How', style: Toon.text(15, color: Toon.purple)),
              )
            else
              TextButton(
                key: const Key('get the app go'),
                onPressed: () => unawaited(launchUrl(Uri.parse(Legal.playUrl), webOnlyWindowName: '_blank')),
                child: Text('Google Play', style: Toon.text(15, color: Toon.purple)),
              ),
            IconButton(
              key: const Key('get the app close'),
              tooltip: 'Not now',
              onPressed: () => _close(account),
              icon: Icon(Icons.close_rounded, color: Toon.muted),
            ),
          ],
        ),
      ),
    );
  }
}

extension on _GetTheAppState {
  Widget _carryOn(BuildContext context, Account account) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: ToonBox(
      key: const Key('continue in app'),
      padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
      child: Row(
        children: [
          const Icon(Icons.install_mobile_rounded),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              ScreenKind.here == ScreenKind.desktop
                  ? 'Take this player to your phone.'
                  : 'Take this player to the app.',
              style: Toon.text(15),
            ),
          ),
          TextButton(
            key: const Key('continue in app go'),
            onPressed: () =>
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const HandoffScreen())),
            child: Text('Continue', style: Toon.text(15, color: Toon.purple)),
          ),
          IconButton(
            key: const Key('get the app close'),
            tooltip: 'Not now',
            onPressed: () => _close(account),
            icon: Icon(Icons.close_rounded, color: Toon.muted),
          ),
        ],
      ),
    ),
  );
}

/// How to add Duel to an iPhone's Home Screen (Safari, or Chrome on iOS).
Future<void> _homeScreenSteps(BuildContext context) => showToonDialog<void>(
  context: context,
  builder: (context) {
    Widget step(IconData icon, String text) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(icon, size: 26),
          const SizedBox(width: 12),
          Expanded(
            child: Text(text, style: Toon.text(16, weight: FontWeight.w500)),
          ),
        ],
      ),
    );
    return AlertDialog(
      key: const Key('home screen steps'),
      backgroundColor: Toon.card,
      title: Text('Add Duel to your Home Screen', style: Toon.text(20, weight: FontWeight.w700)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          step(Icons.ios_share_rounded, 'Tap Share (the square with an arrow, at the bottom or top).'),
          step(Icons.add_box_outlined, 'Scroll down, tap Add to Home Screen, then Add.'),
          step(
            Icons.touch_app_rounded,
            'Open Duel from its icon: full screen, and it can tell you when friends invite you.',
          ),
        ],
      ),
      actions: [
        TextButton(
          key: const Key('home screen steps ok'),
          onPressed: () => Navigator.of(context).pop(),
          child: Text('Got it', style: Toon.text(16, color: Toon.purple)),
        ),
      ],
    );
  },
);
