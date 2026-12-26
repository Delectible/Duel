import 'dart:async';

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
class DifficultyButton extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final stacked = narrow && value.label.contains(' ');
    final text = Toon.text(stacked ? size - 3 : size, color: Toon.on(difficultyColor(value)));
    return ToonButton(
      color: difficultyColor(value),
      // (The same height either way.)
      padding: stacked ? padding.copyWith(top: padding.top - 4, bottom: padding.bottom - 4) : padding,
      radius: radius,
      tooltip: onChanged == null ? null : 'Bot difficulty',
      onPressed: onChanged == null
          ? () {}
          : () =>
                unawaited(showMenuBy(context, difficultyItems(context, selected: value, onPick: onChanged))),
      child: FittedBox(
        child: stacked
            ? Text(
                value.label.replaceAll(' ', '\n'),
                textAlign: TextAlign.center,
                semanticsLabel: value.label,
                style: text.copyWith(height: 1),
              )
            : Text(value.label, style: text),
      ),
    );
  }
}
