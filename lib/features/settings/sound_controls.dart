import 'dart:math';

import 'package:flutter/material.dart';

import '../../core/account/account.dart';
import '../../core/sound/sound.dart';
import '../../core/store/shop.dart';
import '../../core/theme/record.dart';
import '../../core/theme/sheet.dart';
import '../../core/table/table_bits.dart';
import '../../core/theme/controls.dart';
import '../../core/theme/toon.dart';
import '../store/store_screen.dart';

/// Sound effects (on / off, volume) and music (track, volume): Settings'
/// Sound and Music, and the in-game sound sheet.
class SoundControls extends StatelessWidget {
  const SoundControls({super.key, required this.account});

  final Account account;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: account,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SettingsGroup(
          title: 'Sound',
          children: [
            SettingsRow.toggle(
              switchKey: const Key('sound'),
              icon: account.sound ? Icons.volume_up_rounded : Icons.volume_off_rounded,
              tint: Toon.orange,
              label: 'Sound effects',
              value: account.sound,
              onChanged: (v) => account.sound = v,
              below: account.sound
                  ? _Volume(
                      key: const Key('volume'),
                      value: account.volume,
                      label: 'Sound effects volume',
                      onChanged: (v) => account.volume = v,
                      // Hear how loud that is.
                      onChangeEnd: (_) => Sound.play(Sfx.chips),
                    )
                  : null,
            ),
          ],
        ),
        SettingsGroup(
          title: 'Music',
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
                  child: MusicPicker(account: account),
                ),
                Fold(
                  child: account.music != null
                      ? Padding(
                          padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                          child: _Volume(
                            key: const Key('music volume'),
                            value: account.musicVolume,
                            label: 'Music volume',
                            onChanged: (v) => account.musicVolume = v,
                          ),
                        )
                      : null,
                ),
              ],
            ),
          ],
        ),
      ],
    ),
  );
}

/// A volume: quiet on the left, loud on the right.
class _Volume extends StatelessWidget {
  const _Volume({
    super.key,
    required this.value,
    required this.label,
    required this.onChanged,
    this.onChangeEnd,
  });

  final double value;
  final String label;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(Icons.volume_mute_rounded, size: 20, color: Toon.muted),
      const SizedBox(width: 6),
      Expanded(
        child: ToonSlider(value: value, label: label, onChanged: onChanged, onChangeEnd: onChangeEnd),
      ),
      const SizedBox(width: 8),
      Icon(Icons.volume_up_rounded, size: 20, color: Toon.muted),
    ],
  );
}

/// The music-note button in every game's top bar: track and volumes
/// without leaving the table.
class SoundButton extends StatelessWidget {
  const SoundButton({super.key, this.small = false});

  /// As small as the chips beside it (Hold'em's info row on its side).
  final bool small;

  @override
  Widget build(BuildContext context) => ToonButton(
    key: const Key('sound sheet'),
    color: Toon.card,
    radius: small ? 10 : 14,
    // Narrower in the side panel (a phone on its side), where the top bar
    // is tight.
    padding: small
        ? const EdgeInsets.symmetric(horizontal: 8, vertical: 3)
        : EdgeInsets.all(SidePanel.of(context) ? 5 : 8),
    tooltip: 'Music and sound',
    onPressed: () => showSoundSheet(context),
    child: Icon(Icons.music_note_rounded, size: small ? 18 : null),
  );
}

/// The sound sheet: the game carries on underneath.
Future<void> showSoundSheet(BuildContext context) {
  final account = AccountScope.of(context);
  return showToonSheet<void>(
    context,
    // Only as tall as the controls (scrolls on a short screen).
    height: 0.9,
    fit: true,
    builder: (context) => ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: SoundControls(account: account),
          ),
        ),
      ],
    ),
  );
}

/// The music: a button showing what's on, opening the list of tracks. A
/// track you don't own shows its price and opens the Store on it.
class MusicPicker extends StatelessWidget {
  const MusicPicker({super.key, required this.account});

  final Account account;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final now = account.music;
      final screen = MediaQuery.sizeOf(context);
      return MenuAnchor(
        alignmentOffset: const Offset(0, 6),
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(Toon.card),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
          elevation: const WidgetStatePropertyAll(6),
          padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(vertical: 6)),
          minimumSize: WidgetStatePropertyAll(Size(box.maxWidth, 0)),
          maximumSize: WidgetStatePropertyAll(Size(box.maxWidth, max(240, screen.height * 0.6))),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: Toon.ink, width: Toon.outline),
            ),
          ),
        ),
        menuChildren: [
          _Unroll(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final t in [null, ...Track.values]) _item(context, t, box.maxWidth),
              ],
            ),
          ),
        ],
        builder: (context, menu, _) => ToonButton(
          key: const Key('music menu'),
          color: Toon.card,
          padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
          onPressed: () => menu.isOpen ? menu.close() : menu.open(),
          child: Row(
            children: [
              _art(now, 34),
              const SizedBox(width: 10),
              Expanded(child: _words(now, now?.blurb ?? 'No music', 17)),
              Icon(menu.isOpen ? Icons.arrow_drop_up_rounded : Icons.arrow_drop_down_rounded, size: 32),
            ],
          ),
        ),
      );
    },
  );

  Widget _art(Track? t, double size) => t == null
      ? SizedBox.square(
          dimension: size,
          child: Icon(Icons.music_off_rounded, size: size * 0.7),
        )
      : Record(color: Color(t.color), size: size);

  Widget _words(Track? t, String line, double big, {Color? color}) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        t?.label ?? 'Off',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Toon.text(big, color: color),
      ),
      Text(
        line,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Toon.text(12, weight: FontWeight.w600, color: color ?? Toon.muted),
      ),
    ],
  );

  Widget _item(BuildContext context, Track? t, double width) {
    final item = t == null ? null : ShopItem.ofTrack(t);
    final locked = item != null && !account.owns(item);
    final on = account.music == t;
    return MenuItemButton(
      key: Key('music ${t?.name ?? 'off'}'),
      style: ButtonStyle(
        backgroundColor: WidgetStatePropertyAll(on ? Toon.yellow : Colors.transparent),
        padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 12, vertical: 6)),
        minimumSize: const WidgetStatePropertyAll(Size(0, 52)),
      ),
      onPressed: locked
          ? () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => StoreScreen(tab: StoreTab.music, item: item),
              ),
            )
          : () => account.music = t,
      leadingIcon: _art(t, 28),
      trailingIcon: locked
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  account.money(item.price),
                  style: Toon.text(13, weight: FontWeight.w700, color: Toon.muted),
                ),
                const SizedBox(width: 4),
                Icon(Icons.lock_rounded, size: 16, color: Toon.muted),
              ],
            )
          : on
          ? Icon(Icons.check_rounded, color: Toon.on(Toon.yellow))
          : null,
      child: SizedBox(
        // Room for the record, the price and the lock.
        width: max(60, width - (locked ? 180 : 110)),
        child: _words(t, t?.blurb ?? 'No music', 15, color: on ? Toon.on(Toon.yellow) : null),
      ),
    );
  }
}

/// Opens a drop-down the way the app's popup menus do (Tabletop's ⋮ menus):
/// it fades in and unrolls down from the top, the box growing with it.
class _Unroll extends StatefulWidget {
  const _Unroll({required this.child});

  final Widget child;

  @override
  State<_Unroll> createState() => _UnrollState();
}

class _UnrollState extends State<_Unroll> with SingleTickerProviderStateMixin {
  // Material's popup menu: 300 ms, fading in over the first third.
  late final _open = AnimationController(vsync: this, duration: const Duration(milliseconds: 300))..forward();
  late final _fade = CurvedAnimation(parent: _open, curve: const Interval(0, 1 / 3));
  late final _height = CurvedAnimation(parent: _open, curve: Curves.easeOutCubic);

  @override
  void dispose() {
    _fade.dispose();
    _height.dispose();
    _open.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _fade,
    child: AnimatedBuilder(
      animation: _height,
      builder: (context, child) => ClipRect(
        child: Align(alignment: Alignment.topCenter, heightFactor: _height.value, child: child),
      ),
      child: widget.child,
    ),
  );
}
