import 'dart:async';

import 'package:flutter/material.dart';

import '../account/account.dart';
import '../table/table_bits.dart';
import '../theme/toon.dart';
import '../web/desktop.dart';

/// One small tip in someone's first game of something: [text], when the
/// moment it's about comes ([when]).
class FirstTip {
  const FirstTip(this.id, this.text, {required this.when});

  final String id;
  final String text;
  final bool when;
}

/// Over a game's commentary strip ([child]) while someone plays it for the
/// first time: [tips], each once ever, at its moment. It takes no taps,
/// covers nothing on the table, and is gone when you've made your move or
/// after a good read.
class FirstTips extends StatefulWidget {
  const FirstTips({
    super.key,
    required this.game,
    required this.tips,
    required this.child,
    this.on = true,
    this.least = 0,
  });

  /// The game's id (its record says whether this is the first).
  final String game;
  final List<FirstTip> tips;
  final Widget child;

  /// False: only watching. (With friends they show too: each comes on your
  /// own turn, reads in a couple of seconds and waits for nothing.)
  final bool on;

  /// The strip is at least this tall all through a first game (a table
  /// whose own strip is too slim for a tip, and that shouldn't jump).
  final double least;

  static const showFor = Duration(seconds: 9);

  @override
  State<FirstTips> createState() => _FirstTipsState();
}

class _FirstTipsState extends State<FirstTips> {
  late final Account? _account = AccountScope.maybeRead(context);
  late final bool _first =
      widget.on && _account != null && (_account.notebook.records[widget.game]?.played ?? 0) == 0;

  /// Up now, and the one whose moment this still is (read, and gone).
  FirstTip? _up;
  String? _had;
  Timer? _hide;

  @override
  void initState() {
    super.initState();
    _look();
  }

  @override
  void didUpdateWidget(FirstTips old) {
    super.didUpdateWidget(old);
    _look();
  }

  void _look() {
    if (!_first) return;
    final now = widget.tips.where((t) => t.when);
    if (_had != null) {
      if (now.any((t) => t.id == _had)) return;
      _had = null;
      _up = null;
      _hide?.cancel();
    }
    final next = now.where((t) => !_account!.sawTip(_key(t))).firstOrNull;
    if (next == null) return;
    _up = next;
    _had = next.id;
    _hide = Timer(FirstTips.showFor, () {
      if (mounted) setState(() => _up = null);
    });
    // Not while building: the account tells its listeners.
    scheduleMicrotask(() => _account!.tipShown(_key(next)));
  }

  String _key(FirstTip t) => 'first.${widget.game}.${t.id}';

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tip = _up;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        _first && widget.least > 0
            ? ConstrainedBox(
                constraints: BoxConstraints(minHeight: widget.least),
                child: Align(alignment: Alignment.center, heightFactor: 1, child: widget.child),
              )
            : widget.child,
        if (tip != null)
          Positioned.fill(
            child: IgnorePointer(
              child: Pop(
                key: ValueKey('tip ${tip.id}'),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                  child: ToonBox(
                    key: const Key('first tip'),
                    color: Toon.purple,
                    shadow: 3,
                    padding: const EdgeInsets.fromLTRB(10, 2, 10, 2),
                    child: Row(
                      children: [
                        const Icon(Icons.lightbulb_rounded, size: 24, color: Toon.yellow),
                        const SizedBox(width: 8),
                        Expanded(
                          // Wrapped to the strip's width; smaller only if
                          // that's still too tall.
                          child: LayoutBuilder(
                            builder: (context, box) => FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: SizedBox(
                                width: box.maxWidth,
                                child: Text(
                                  Desktop.words(tip.text),
                                  style: Toon.text(15, weight: FontWeight.w600, color: Toon.inkLight),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
