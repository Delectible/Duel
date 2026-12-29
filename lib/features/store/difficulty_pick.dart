import 'dart:async';
import 'dart:math';

import 'package:duel_engine/difficulty.dart';
import 'package:flutter/material.dart';

import '../../core/account/account.dart';
import '../../core/theme/context_menu.dart';
import '../../core/theme/toon.dart';
import 'store_screen.dart';

/// Each level's colour, wherever one is shown.
Color difficultyColor(Difficulty d) => switch (d) {
  Difficulty.easy => Toon.green,
  Difficulty.normal => Toon.yellow,
  Difficulty.hard => Toon.red,
  Difficulty.extraHard => Toon.purple,
};

/// The levels as a menu. Extra Hard carries a lock until it's yours:
/// picking it then opens the store on it instead (and it's picked once
/// you've come back with it). [selected]: the one that's on, for a list to
/// choose from; [label] and [key] say each line another way.
List<ContextItem> difficultyItems(
  BuildContext context, {
  Difficulty? selected,
  bool all = true,
  String Function(Difficulty)? label,
  String keyed = 'level',
  required ValueChanged<Difficulty>? onPick,
}) {
  final account = AccountScope.maybeRead(context);
  return [
    for (final d in Difficulty.values)
      if (all || d != selected)
        () {
          final locked = d == Difficulty.extraHard && !(account?.hasExtraHard ?? true);
          return ContextItem(
            label?.call(d) ?? d.label,
            key: Key('$keyed ${d.name}'),
            leading: Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                color: difficultyColor(d),
                shape: BoxShape.circle,
                border: Border.all(color: Toon.ink, width: 2),
              ),
            ),
            trailing: locked ? Icon(Icons.lock_rounded, size: 18, color: Toon.muted) : null,
            selected: all ? d == selected : null,
            onTap: onPick == null
                ? null
                : () => locked ? unawaited(_unlock(context, account!, onPick)) : onPick(d),
          );
        }(),
  ];
}

/// The store, open on Extra Hard; chosen if you buy it there.
Future<void> _unlock(BuildContext context, Account account, ValueChanged<Difficulty> onPick) async {
  await Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const StoreScreen(tab: StoreTab.gameplay)));
  if (account.hasExtraHard) onPick(Difficulty.extraHard);
}

/// A bot level as a coloured button; tapping it drops the levels down.
/// A new level rolls in ([RollWord]) and the button gives a little. The same height
/// whatever the word (two of them, where it's narrow).
class DifficultyButton extends StatefulWidget {
  const DifficultyButton({
    super.key,
    required this.value,
    required this.onChanged,
    this.padding = const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    this.radius = 14,
    this.size = 16,
    this.narrow = false,
  });

  final Difficulty value;

  /// Null: only shown, not yours to change.
  final ValueChanged<Difficulty>? onChanged;
  final EdgeInsets padding;
  final double radius, size;

  /// Little room: two words go one above the other.
  final bool narrow;

  @override
  State<DifficultyButton> createState() => _DifficultyButtonState();
}

class _DifficultyButtonState extends State<DifficultyButton> with SingleTickerProviderStateMixin {
  /// The give, as a new level lands.
  late final _give = AnimationController(vsync: this, duration: Motion.of(Motion.slow), value: 1);

  @override
  void didUpdateWidget(DifficultyButton old) {
    super.didUpdateWidget(old);
    if (old.value == widget.value) return;
    _give
      ..duration = Motion.of(Motion.slow)
      ..forward(from: 0);
  }

  @override
  void dispose() {
    _give.dispose();
    super.dispose();
  }

  Widget _word() {
    final value = widget.value, color = Toon.on(difficultyColor(value));
    final stacked = widget.narrow && value.label.contains(' ');
    return FittedBox(
      child: Text(
        stacked ? value.label.replaceAll(' ', '\n') : value.label,
        textAlign: TextAlign.center,
        semanticsLabel: value.label,
        style: stacked
            ? Toon.text(widget.size - 3, color: color).copyWith(height: 1)
            : Toon.text(widget.size, color: color),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final line = MediaQuery.textScalerOf(context).scale(widget.size) * 1.25;
    final onChanged = widget.onChanged;
    return AnimatedBuilder(
      animation: _give,
      builder: (context, child) => Transform.scale(scale: 1 - 0.07 * sin(pi * _give.value), child: child),
      child: ToonButton(
        color: difficultyColor(widget.value),
        padding: widget.padding.copyWith(top: widget.padding.top - 4, bottom: widget.padding.bottom - 4),
        radius: widget.radius,
        tooltip: onChanged == null ? null : 'Bot difficulty',
        onPressed: onChanged == null
            ? () {}
            : () => unawaited(
                showMenuBy(context, difficultyItems(context, selected: widget.value, onPick: onChanged)),
              ),
        child: SizedBox(
          height: line + 8,
          child: RollWord(widget.value, child: _word()),
        ),
      ),
    );
  }
}
