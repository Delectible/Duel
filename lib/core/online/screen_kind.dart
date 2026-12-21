import 'dart:ui' show FlutterView, PlatformDispatcher;

import 'package:flutter/material.dart';

import '../web/desktop.dart';

/// What a party member's app runs on: shown by their name in the helpers
/// (a phone, a tablet or a computer icon) and used for the words ("one
/// phone in the middle", "this computer"). Each app tells its party
/// (`screens` in the party, sent with every hello).
enum ScreenKind {
  phone('phone', Icons.smartphone_rounded),
  tablet('tablet', Icons.tablet_mac_rounded),
  desktop('computer', Icons.computer_rounded);

  const ScreenKind(this.noun, this.icon);

  /// "phone", "tablet", "computer".
  final String noun;
  final IconData icon;

  /// One of these shared by everyone at the table: "One phone in the
  /// middle", "One tablet in the middle", "One computer for everyone" (a
  /// computer isn't laid on the table).
  String get oneForAll => this == desktop ? 'One computer for everyone' : 'One $noun in the middle';

  /// This app: a desktop browser is a computer; a big screen a tablet.
  static ScreenKind get here {
    if (debugHere != null) return debugHere!;
    if (Desktop.browser) return desktop;
    final views = _views;
    final view = views.isEmpty ? null : views.first;
    if (view == null) return phone;
    return (view.physicalSize / view.devicePixelRatio).shortestSide >= 600 ? tablet : phone;
  }

  /// The app's windows (the binding's, so tests' sizes count; before
  /// there is one, the engine's).
  static Iterable<FlutterView> get _views {
    try {
      return WidgetsBinding.instance.platformDispatcher.views;
    } catch (_) {
      return PlatformDispatcher.instance.views;
    }
  }

  /// Tests: this app's kind, whatever it runs on.
  static ScreenKind? debugHere;

  static ScreenKind? parse(Object? name) => values.asNameMap()[name];
}

/// A small phone, tablet or computer icon next to a name: whose device the
/// entry is on.
class ScreenIcon extends StatelessWidget {
  const ScreenIcon(this.kind, {super.key, this.size = 14, this.color});

  final ScreenKind? kind;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final k = kind;
    if (k == null) return const SizedBox.shrink();
    return Tooltip(
      message: 'On their ${k.noun}',
      child: Icon(k.icon, size: size, color: color),
    );
  }
}
