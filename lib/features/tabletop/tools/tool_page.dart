import 'package:flutter/material.dart';

import '../../../core/theme/split_page.dart';
import '../../../core/theme/toon.dart';
import '../../../core/web/desktop.dart';
import '../../settings/sound_controls.dart';
import '../helper_session.dart';
import 'shared_tool.dart';

/// A Tabletop tool's page: back, a title and a line under it, then the tool.
/// A game-like helper (the chip bank, the card dealer) has the music button
/// too.
class ToolPage extends StatelessWidget {
  const ToolPage({
    super.key,
    required this.title,
    required this.subtitle,
    required this.child,
    this.actions = const [],
    this.background,
    this.party = true,
    this.music,
    this.form = false,
  });

  /// A form (names, a button: the team picker): in a big window the header
  /// lines up with it, [formSide] in from each side; the child pads its
  /// own scroll view by [formSide] (so the wheel works anywhere).
  final bool form;

  /// A form's side padding in this window.
  static double formSide(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return gutter(width, formMax(width));
  }

  /// The party button at the end of the actions.
  final bool party;

  /// The music button before it (null: if the helper is game-like).
  final bool? music;

  final String title, subtitle;
  final Widget child;
  final List<Widget> actions;
  final Color? background;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: background,
    body: SafeArea(
      child: Column(
        children: [
          Padding(
            padding: form
                ? EdgeInsets.fromLTRB(formSide(context) - 4, 10, formSide(context) - 4, 8)
                : const EdgeInsets.fromLTRB(12, 10, 12, 8),
            child: Row(
              children: [
                ToonButton(
                  color: Toon.card,
                  padding: const EdgeInsets.all(8),
                  tooltip: 'Back',
                  onPressed: () => HelperFrame.leave(context),
                  child: const Icon(Icons.arrow_back_rounded),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Toon.text(
                          22,
                          weight: FontWeight.w700,
                          color: background == null ? null : Colors.white,
                        ),
                      ),
                      Text(
                        Desktop.words(subtitle),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Toon.text(
                          13,
                          weight: FontWeight.w500,
                          color: background == null ? Toon.muted : Colors.white70,
                        ),
                      ),
                    ],
                  ),
                ),
                ...actions,
                if (music ?? HelperFrame.kindOf(context)?.gameLike ?? false)
                  const Padding(padding: EdgeInsets.only(left: 6), child: SoundButton()),
                if (party) const PartyButton(),
              ],
            ),
          ),
          Expanded(child: child),
        ],
      ),
    ),
  );
}

/// Names to start a tool with: the party's members, else your name and
/// a friend.
List<String> startingNames(BuildContext context, {List<String>? party, String? me}) {
  if (party != null && party.length >= 2) return party;
  return [if (me != null && me != 'You') me else 'Player 1', 'Player 2', 'Player 3', 'Player 4'];
}
