import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/account/account.dart';
import '../../core/sound/sound.dart';
import '../../core/store/shop.dart';
import '../../core/theme/context_menu.dart';
import '../../core/theme/record.dart';
import '../../core/theme/sheet.dart';
import '../../core/table/table_bits.dart';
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
class MusicPicker extends StatefulWidget {
  const MusicPicker({super.key, required this.account});

  final Account account;

  @override
  State<MusicPicker> createState() => _MusicPickerState();
}

class _MusicPickerState extends State<MusicPicker> {
  var _open = false;

  Account get account => widget.account;

  Future<void> _choose(BuildContext button) async {
    setState(() => _open = true);
    await showMenuBy(button, matchWidth: true, [
      for (final t in [null, ...Track.values]) _item(t),
    ]);
    if (mounted) setState(() => _open = false);
  }

  @override
  Widget build(BuildContext context) {
    final now = account.music;
    return Builder(
      builder: (button) => ToonButton(
        key: const Key('music menu'),
        color: Toon.card,
        padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
        onPressed: () => unawaited(_choose(button)),
        child: Row(
          children: [
            _art(now, 34),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    now?.label ?? 'Off',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Toon.text(17),
                  ),
                  // (A Store track comes from the site the first time.)
                  ValueListenableBuilder(
                    valueListenable: Music.fetching,
                    builder: (context, coming, _) => Text(
                      now != null && coming == now ? 'Downloading…' : now?.blurb ?? 'No music',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Toon.text(12, weight: FontWeight.w600, color: Toon.muted),
                    ),
                  ),
                ],
              ),
            ),
            AnimatedRotation(
              turns: _open ? 0.5 : 0,
              duration: Motion.of(Motion.normal),
              child: const Icon(Icons.arrow_drop_down_rounded, size: 32),
            ),
          ],
        ),
      ),
    );
  }

  Widget _art(Track? t, double size) => t == null
      ? SizedBox.square(
          dimension: size,
          child: Icon(Icons.music_off_rounded, size: size * 0.7),
        )
      : Record(color: Color(t.color), size: size);

  ContextItem _item(Track? t) {
    final item = t == null ? null : ShopItem.ofTrack(t);
    final locked = item != null && !account.owns(item);
    return ContextItem(
      t?.label ?? 'Off',
      key: Key('music ${t?.name ?? 'off'}'),
      note: t?.blurb ?? 'No music',
      leading: _art(t, 28),
      selected: locked ? null : account.music == t,
      trailing: locked
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  account.money(account.priceOf(item)),
                  style: Toon.text(13, weight: FontWeight.w700, color: Toon.muted),
                ),
                const SizedBox(width: 4),
                Icon(Icons.lock_rounded, size: 16, color: Toon.muted),
              ],
            )
          : null,
      onTap: locked
          ? () {
              if (!mounted) return;
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => StoreScreen(tab: StoreTab.music, item: item),
                ),
              );
            }
          : () => account.music = t,
    );
  }
}
