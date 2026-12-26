import 'package:duel_engine/poker/poker_hand.dart' show PokerVariant;
import 'package:flutter/material.dart';

import 'toon.dart';

/// Which poker the back room plays: Hold'em by blue light, five-card draw
/// by red. Every poker screen takes its colours from here, as every screen
/// takes light or dark from `Toon`. (Getters: after a change the page is
/// built again, [PokerRoomLight] on the way across.)
abstract final class PokerRoom {
  /// The game you've picked (`Account.poker`).
  static PokerVariant get chosen => _chosen;
  static PokerVariant _chosen = PokerVariant.holdem;
  static set chosen(PokerVariant v) {
    _chosen = v;
    if (!_changing) _settle();
  }

  /// A table on screen may play the other one (your party's host picked
  /// it): the last one opened has the light.
  static final _tables = <(Object, PokerVariant)>[];
  static var _changing = false;

  static PokerVariant get playing => _tables.isEmpty ? _chosen : _tables.last.$2;

  /// 0 blue, 1 red.
  static double get red => _red;
  static double _red = 0;
  static void _settle() => _red = playing == PokerVariant.draw ? 1 : 0;

  /// The page behind a poker table (`Toon.paper`), warmed by the red light.
  static Color get paper =>
      mix(Toon.paper, Color.lerp(Toon.paper, const Color(0xFFB3202F), Toon.dark ? 0.2 : 0.16)!);

  static Color mix(Color blue, Color red) =>
      _red == 0 ? blue : (_red == 1 ? red : Color.lerp(blue, red, _red)!);
}

/// The room's light going over from one colour to the other when the game
/// changes: everything in [child] is built again as it does.
class PokerRoomLight extends StatefulWidget {
  const PokerRoomLight({super.key, required this.child});

  final Widget child;

  @override
  State<PokerRoomLight> createState() => PokerRoomLightState();
}

class PokerRoomLightState extends State<PokerRoomLight> with SingleTickerProviderStateMixin {
  late final _a = AnimationController(vsync: this)..addListener(_shine);

  static PokerRoomLightState? of(BuildContext context) =>
      context.findAncestorStateOfType<PokerRoomLightState>();

  /// [change] picks the other game ([PokerRoom.chosen]).
  void go(VoidCallback change) {
    final from = PokerRoom._red;
    PokerRoom._changing = true;
    change();
    PokerRoom._changing = false;
    final to = PokerRoom.playing == PokerVariant.draw ? 1.0 : 0.0;
    _span = (from, to);
    _a.duration = Motion.of(const Duration(milliseconds: 520));
    _a.forward(from: 0);
  }

  (double, double) _span = (0, 0);

  void _shine() {
    final t = Curves.easeInOutCubic.transform(_a.value);
    PokerRoom._red = _a.isCompleted ? _span.$2 : _span.$1 + (_span.$2 - _span.$1) * t;
    void mark(Element e) {
      e.markNeedsBuild();
      e.visitChildren(mark);
    }

    if (mounted) context.visitChildElements(mark);
  }

  @override
  void dispose() {
    if (_a.isAnimating) PokerRoom._settle();
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// A table (or a tournament) of [variant]: the room is lit for it while
/// it's open.
class PokerRoomFor extends StatefulWidget {
  const PokerRoomFor(this.variant, {super.key, required this.child});

  final PokerVariant variant;
  final Widget child;

  @override
  State<PokerRoomFor> createState() => _PokerRoomForState();
}

class _PokerRoomForState extends State<PokerRoomFor> {
  void _light() {
    PokerRoom._tables
      ..removeWhere((t) => identical(t.$1, this))
      ..add((this, widget.variant));
    PokerRoom._settle();
  }

  @override
  void initState() {
    super.initState();
    _light();
  }

  @override
  void didUpdateWidget(PokerRoomFor old) {
    super.didUpdateWidget(old);
    if (old.variant != widget.variant) _light();
  }

  @override
  void dispose() {
    PokerRoom._tables.removeWhere((t) => identical(t.$1, this));
    PokerRoom._settle();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
