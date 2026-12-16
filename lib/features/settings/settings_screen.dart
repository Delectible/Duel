import 'dart:math';

import 'package:flutter/material.dart';

import '../../core/account/account.dart';
import '../../core/account/stake.dart';
import '../../core/app_info.dart';
import '../../core/debug/perf.dart';
import '../../core/theme/split_page.dart';
import '../../core/theme/toon.dart';
import '../../core/web/desktop.dart';
import '../home/home_screen.dart';
import '../../core/sound/sound.dart';
import '../../core/store/shop.dart';
import '../../core/theme/record.dart';
import '../friends/link_device.dart';
import '../store/store_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.of(context);
    return Scaffold(
      body: SplitPage(
        left: [
          Row(
            children: [
              ToonButton(
                color: Toon.card,
                padding: const EdgeInsets.all(8),
                tooltip: 'Back',
                onPressed: () => Navigator.of(context).pop(),
                child: const Icon(Icons.arrow_back_rounded),
              ),
              const SizedBox(width: 12),
              Text('Settings', style: Toon.text(26, weight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 20),
          Text('Look', style: Toon.text(18, weight: FontWeight.w700)),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final t in ThemeChoice.values) ...[
                if (t != ThemeChoice.values.first) const SizedBox(width: 8),
                Expanded(
                  child: ToonButton(
                    key: Key('theme ${t.name}'),
                    color: account.theme == t ? Toon.yellow : Toon.card,
                    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                    onPressed: () => account.theme = t,
                    child: Column(
                      children: [
                        Icon(switch (t) {
                          ThemeChoice.system => Icons.brightness_auto_rounded,
                          ThemeChoice.light => Icons.light_mode_rounded,
                          ThemeChoice.dark => Icons.dark_mode_rounded,
                        }),
                        const SizedBox(height: 2),
                        FittedBox(
                          child: Text(
                            t.label,
                            style: Toon.text(
                              15,
                              color: Toon.on(account.theme == t ? Toon.yellow : Toon.card),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),
          Text('Sound', style: Toon.text(18, weight: FontWeight.w700)),
          const SizedBox(height: 8),
          ToonButton(
            key: const Key('sound'),
            color: account.sound ? Toon.yellow : Toon.card,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            onPressed: () => account.sound = !account.sound,
            child: Row(
              children: [
                Icon(account.sound ? Icons.volume_up_rounded : Icons.volume_off_rounded),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Sound effects',
                    textAlign: TextAlign.start,
                    style: Toon.text(16, color: Toon.on(account.sound ? Toon.yellow : Toon.card)),
                  ),
                ),
                Text(
                  account.sound ? 'On' : 'Off',
                  style: Toon.text(
                    16,
                    weight: FontWeight.w700,
                    color: Toon.on(account.sound ? Toon.yellow : Toon.card),
                  ),
                ),
              ],
            ),
          ),
          if (account.sound)
            Row(
              children: [
                const Icon(Icons.volume_down_rounded),
                Expanded(
                  child: Slider(
                    key: const Key('volume'),
                    value: account.volume,
                    activeColor: Toon.purple,
                    onChanged: (v) => account.volume = v,
                    onChangeEnd: (_) => Sound.play(Sfx.chips),
                  ),
                ),
                const Icon(Icons.volume_up_rounded),
              ],
            ),
          const SizedBox(height: 16),
          Text('Music', style: Toon.text(18, weight: FontWeight.w700)),
          const SizedBox(height: 8),
          _MusicPicker(account: account),
          if (account.music != null)
            Row(
              children: [
                const Icon(Icons.volume_down_rounded),
                Expanded(
                  child: Slider(
                    key: const Key('music volume'),
                    value: account.musicVolume,
                    activeColor: Toon.purple,
                    onChanged: (v) => account.musicVolume = v,
                  ),
                ),
                const Icon(Icons.volume_up_rounded),
              ],
            ),
          const SizedBox(height: 16),
          Text("Hold'em", style: Toon.text(18, weight: FontWeight.w700)),
          const SizedBox(height: 8),
          ToonButton(
            key: const Key('poker odds'),
            color: account.pokerOdds ? Toon.yellow : Toon.card,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            onPressed: () => account.pokerOdds = !account.pokerOdds,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Odds, outs and your hand',
                    textAlign: TextAlign.start,
                    style: Toon.text(16, color: Toon.on(account.pokerOdds ? Toon.yellow : Toon.card)),
                  ),
                ),
                Text(
                  account.pokerOdds ? 'On' : 'Off',
                  style: Toon.text(
                    16,
                    weight: FontWeight.w700,
                    color: Toon.on(account.pokerOdds ? Toon.yellow : Toon.card),
                  ),
                ),
              ],
            ),
          ),
          Text(
            'What a call costs against the pot, the cards that would help you, your chance when all in, and '
            'what your hand is. Off: you\'re on your own (the hands chart is still there).',
            style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
          ),
          const SizedBox(height: 16),
          // A desktop browser: carry on while the tab is hidden.
          if (Desktop.browser) ...[
            Text('In the background', style: Toon.text(18, weight: FontWeight.w700)),
            const SizedBox(height: 8),
            ToonButton(
              key: const Key('keep playing'),
              color: account.keepPlaying ? Toon.yellow : Toon.card,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              onPressed: () => account.keepPlaying = !account.keepPlaying,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Keep playing in the background',
                      textAlign: TextAlign.start,
                      style: Toon.text(16, color: Toon.on(account.keepPlaying ? Toon.yellow : Toon.card)),
                    ),
                  ),
                  Text(
                    account.keepPlaying ? 'On' : 'Off',
                    style: Toon.text(
                      16,
                      weight: FontWeight.w700,
                      color: Toon.on(account.keepPlaying ? Toon.yellow : Toon.card),
                    ),
                  ),
                ],
              ),
            ),
            Text(
              'Music, sounds and bot games carry on when Duel\'s tab is hidden or minimised. Online, a bot '
              'holds your seat after 10 seconds until you\'re back. Off: everything pauses.',
              style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
            ),
            const SizedBox(height: 16),
          ],
        ],
        right: [
          Text('Money shown as', style: Toon.text(18, weight: FontWeight.w700)),
          Text(
            'Display only: one pip is one dollar, one euro, one yen.',
            style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
          ),
          const SizedBox(height: 8),
          for (final c in CurrencyChoice.values)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ToonButton(
                key: Key('currency ${c.name}'),
                color: account.currency == c ? Toon.yellow : Toon.card,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                onPressed: () => account.currency = c,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        c == CurrencyChoice.pips ? 'Pips (Duel’s own)' : c.label,
                        textAlign: TextAlign.start,
                        style: Toon.text(16, color: Toon.on(account.currency == c ? Toon.yellow : Toon.card)),
                      ),
                    ),
                    Text(
                      c.format(1240),
                      style: Toon.text(
                        16,
                        weight: FontWeight.w700,
                        color: Toon.on(account.currency == c ? Toon.yellow : Toon.card),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
        // Upright these come after the currencies; on its side, under Look.
        after: [
          const SizedBox(height: 8),
          // Online only: linking devices, your devices.
          const DeviceButtons(),
          // The browser: turning on its notifications.
          const WebPushButton(),
          Text('How money works', style: Toon.text(18, weight: FontWeight.w700)),
          const SizedBox(height: 6),
          const StakeRules(),
          const SizedBox(height: 16),
          // Hidden: the debug menu (and the moderator's desk): hold About
          // 5 s, or right-click it twice.
          DebugDoor(
            key: const Key('debug door'),
            onOpen: () => showDebugSheet(context),
            child: Builder(
              builder: (context) => ToonButton(
                key: const Key('about'),
                color: Toon.card,
                onPressed: () {
                  final door = context.findAncestorStateOfType<DebugDoorState>();
                  if (door != null && door.held) {
                    door.held = false;
                    return;
                  }
                  showAboutSheet(context);
                },
                child: const Text('About ${AppInfo.name} ${AppInfo.version}'),
              ),
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

/// The music: a button showing what's on, opening the list of tracks. A
/// track you don't own shows its price and opens the Store on it.
class _MusicPicker extends StatelessWidget {
  const _MusicPicker({required this.account});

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
              side: const BorderSide(color: Toon.inkLight, width: 2),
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
