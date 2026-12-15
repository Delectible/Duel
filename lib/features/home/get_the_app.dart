import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/account/account.dart';
import '../../core/theme/toon.dart';

/// In the browser: a small line on home saying Duel is an app too (Google
/// Play; the App Store later). Closed once, gone for good.
class GetTheApp extends StatefulWidget {
  const GetTheApp({super.key, this.web = kIsWeb});

  /// Shown only in the browser (tests say so).
  final bool web;

  static const tip = 'web.getApp';
  static final play = Uri.parse('https://play.google.com/store/apps/details?id=com.dingo.duel');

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
    final iphone = defaultTargetPlatform == TargetPlatform.iOS;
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
                iphone ? 'Duel is coming to the App Store.' : 'Duel is an app too (iPhone soon).',
                style: Toon.text(15),
              ),
            ),
            if (!iphone)
              TextButton(
                key: const Key('get the app go'),
                onPressed: () => unawaited(launchUrl(GetTheApp.play, webOnlyWindowName: '_blank')),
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
