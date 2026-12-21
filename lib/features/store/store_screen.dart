import 'dart:math';

import 'package:flutter/material.dart';

import '../../core/account/account.dart';
import '../../core/avatars/faces.dart';
import '../../core/sound/sound.dart';
import '../../core/theme/record.dart';
import '../../core/store/cosmetics.dart';
import '../../core/store/shop.dart';
import '../../core/theme/sheet.dart';
import '../../core/theme/split_page.dart';
import '../../core/theme/toon.dart';
import '../../core/web/desktop.dart';
import '../../core/theme/context_menu.dart';

/// The store's shelves.
enum StoreTab {
  daily('Daily', Icons.today_rounded),
  face('Face', Icons.face_rounded),
  backs('Card backs', Icons.style_rounded),
  felts('Felts', Icons.table_restaurant_rounded),
  music('Music', Icons.music_note_rounded),
  sets('Sets', Icons.collections_bookmark_rounded);

  const StoreTab(this.label, this.icon);

  final String label;
  final IconData icon;
}

/// Spend your pips: face parts, card backs, table felts and music (try
/// anything on before you buy: Listen plays a track for [previewTime]),
/// sets that pay a prize and a badge when finished,
/// and three small daily challenges that pay pips. Your face is still put
/// together in the profile; this is where the fancy parts come from.
class StoreScreen extends StatefulWidget {
  const StoreScreen({super.key, this.tab = StoreTab.daily, this.item});

  final StoreTab tab;

  /// Opened on this item (a locked part tapped in the profile).
  final ShopItem? item;

  @override
  State<StoreScreen> createState() => _StoreScreenState();
}

/// How long Listen plays a track in the Store.
const previewTime = Duration(seconds: 30);

class _StoreScreenState extends State<StoreScreen> with SingleTickerProviderStateMixin {
  late var _tab = widget.tab;
  late var _part = widget.item?.part ?? FacePart.hat;
  late ShopItem? _picked = widget.item;

  /// The track Listen is playing, and how far into its preview.
  Track? _hearing;
  late final _clip = AnimationController(vsync: this, duration: previewTime)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) _stopListening();
    });

  @override
  void initState() {
    super.initState();
    // Sent here from a locked track in Settings: play it.
    final t = widget.item?.track;
    if (t != null) _listen(t);
  }

  @override
  void dispose() {
    Music.preview(null);
    _clip.dispose();
    super.dispose();
  }

  void _listen(Track t) {
    Music.preview(t);
    _hearing = t;
    _clip.forward(from: 0);
  }

  void _stopListening() {
    if (_hearing == null) return;
    Music.preview(null);
    _clip.stop();
    setState(() => _hearing = null);
  }

  void _toggleListen(Track t) {
    Sound.play(Sfx.tap);
    if (_hearing == t) {
      _stopListening();
    } else {
      setState(() => _listen(t));
    }
  }

  void _pick(ShopItem item) {
    Sound.play(Sfx.tap);
    final t = item.track;
    // While listening, picking another track plays that one instead.
    if (_hearing != null) {
      if (t != null) {
        _listen(t);
      } else {
        _stopListening();
      }
    }
    setState(() => _picked = item);
  }

  void _buy(Account account, ShopItem item) {
    final sets = account.buy(item);
    if (sets == null) return;
    Sound.play(Sfx.chips);
    for (final s in sets) {
      Sound.later(Sfx.winMedium, 300);
      _toast('${s.name} set complete! +${account.money(s.prize)}', s.color);
    }
  }

  /// What the shelf on show sells (none on Daily and Sets).
  List<ShopItem> get _shelfItems => switch (_tab) {
    StoreTab.face => Shop.forSale(ItemKind.face, part: _part),
    StoreTab.backs => Shop.forSale(ItemKind.back),
    StoreTab.felts => Shop.forSale(ItemKind.felt),
    StoreTab.music => Shop.forSale(ItemKind.music),
    StoreTab.daily || StoreTab.sets => const [],
  };

  /// Buys everything on the shelf you don't have yet, after asking. What
  /// you're wearing (and the music playing) stays as it is.
  Future<void> _buyAll(Account account, List<ShopItem> items, String what) async {
    final total = items.fold(0, (sum, i) => sum + i.price);
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Toon.card,
        title: Text('Buy all $what?', style: Toon.text(20, weight: FontWeight.w700)),
        content: Text(
          '${items.length} item${items.length == 1 ? '' : 's'} for ${account.money(total)}. '
          'You keep what you have on now.',
          style: Toon.text(16, weight: FontWeight.w500),
        ),
        actions: [
          TextButton(
            key: const Key('buy all no'),
            onPressed: () => Navigator.of(context).pop(false),
            child: Text('Not now', style: Toon.text(16)),
          ),
          TextButton(
            key: const Key('buy all yes'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text('Buy all', style: Toon.text(16, color: Toon.purple)),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    final sets = <Collection>[];
    for (final i in items) {
      sets.addAll(account.buy(i, wear: false) ?? const []);
    }
    Sound.play(Sfx.chips);
    _toast('Bought ${items.length} for ${account.money(total)}', Toon.green);
    for (final s in sets) {
      Sound.later(Sfx.winMedium, 300);
      _toast('${s.name} set complete! +${account.money(s.prize)}', s.color);
    }
  }

  Widget _buyAllButton(Account account) {
    final left = [
      for (final i in _shelfItems)
        if (!account.owns(i)) i,
    ];
    if (left.isEmpty) return const SizedBox.shrink();
    final total = left.fold(0, (sum, i) => sum + i.price);
    final short = total - account.balance;
    final what = switch (_tab) {
      StoreTab.face => _FaceShelf._names[_part]!.toLowerCase(),
      StoreTab.backs => 'card backs',
      StoreTab.felts => 'felts',
      _ => 'tracks',
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Align(
        alignment: Alignment.centerRight,
        child: ToonButton(
          key: const Key('buy all'),
          color: Toon.green,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          tooltip: short > 0 ? 'Need ${account.money(short)} more' : null,
          onPressed: short > 0 ? null : () => _buyAll(account, left, what),
          child: Text(
            'Buy all ${left.length} · ${account.money(total)}',
            style: Toon.text(15, weight: FontWeight.w700, color: Toon.on(Toon.green)),
          ),
        ),
      ),
    );
  }

  /// A right click on an item (a mouse): look at it, buy it or use it.
  List<ContextItem> _menuFor(Account account, ShopItem item) {
    final short = item.price - account.balance;
    final on = account.owns(item) && account.wearing(item);
    return [
      ContextItem(
        'Look at it',
        key: const Key('menu look'),
        icon: Icons.visibility_rounded,
        onTap: () => _pick(item),
      ),
      if (account.owns(item))
        ContextItem(
          on ? 'In use' : (item.kind == ItemKind.face ? 'Wear it' : 'Use it'),
          key: const Key('menu wear'),
          icon: Icons.check_rounded,
          onTap: on ? null : () => account.wear(item),
        )
      else
        ContextItem(
          short > 0 ? 'Need ${account.money(short)} more' : 'Buy for ${account.money(item.price)}',
          key: const Key('menu buy'),
          icon: Icons.shopping_bag_rounded,
          onTap: short > 0 ? null : () => _buy(account, item),
        ),
    ];
  }

  void _toast(String text, Color color) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        backgroundColor: color,
        behavior: SnackBarBehavior.floating,
        content: Text(
          text,
          style: Toon.text(16, weight: FontWeight.w700, color: Toon.on(color)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.of(context);
    final header = Row(
      children: [
        ToonButton(
          color: Toon.card,
          padding: const EdgeInsets.all(8),
          tooltip: 'Back',
          onPressed: () => Navigator.of(context).pop(),
          child: const Icon(Icons.arrow_back_rounded),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text('Store', style: Toon.text(26, weight: FontWeight.w700)),
        ),
        _Balance(account: account),
      ],
    );
    final shelves = [
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final t in StoreTab.values)
            _Chip(
              key: Key('store ${t.name}'),
              label: t.label,
              icon: t.icon,
              on: t == _tab,
              badge: t == StoreTab.daily ? account.dailyReady : 0,
              onTap: () => setState(() => _tab = t),
            ),
        ],
      ),
      const SizedBox(height: 12),
      _buyAllButton(account),
      switch (_tab) {
        StoreTab.daily => _Daily(account: account),
        StoreTab.face => _FaceShelf(
          account: account,
          part: _part,
          picked: _picked,
          onPart: (p) => setState(() => _part = p),
          onPick: _pick,
          menu: (i) => _menuFor(account, i),
        ),
        StoreTab.backs => _Grid(
          account: account,
          items: Shop.all.where((i) => i.kind == ItemKind.back).toList(),
          picked: _picked,
          onPick: _pick,
          menu: (i) => _menuFor(account, i),
        ),
        StoreTab.felts => _Grid(
          account: account,
          items: Shop.all.where((i) => i.kind == ItemKind.felt).toList(),
          picked: _picked,
          onPick: _pick,
          menu: (i) => _menuFor(account, i),
        ),
        StoreTab.music => _MusicShelf(account: account, picked: _picked, onPick: _pick),
        StoreTab.sets => _Sets(account: account, onPick: _pick),
      },
      const SizedBox(height: 16),
    ];
    // The preview stays put while the shelves scroll, so you always see
    // what you're trying on.
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) {
            if (isLandscape(box.biggest)) {
              // Big windows: centred, not a mile wide.
              final side = gutter(box.maxWidth, SplitPage.maxTwo);
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: ListView(
                      padding: EdgeInsets.fromLTRB(side, 16, 10, 16),
                      children: [
                        header,
                        const SizedBox(height: 14),
                        _Preview(
                          account: account,
                          item: _picked,
                          onBuy: _buy,
                          art: 150,
                          hearing: _hearing,
                          clip: _clip,
                          onListen: _toggleListen,
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: ListView(padding: EdgeInsets.fromLTRB(10, 16, side, 16), children: shelves),
                  ),
                ],
              );
            }
            final side = gutter(box.maxWidth, SplitPage.maxOne);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(side, 16, side, 10),
                  child: Column(
                    children: [
                      header,
                      const SizedBox(height: 12),
                      _Preview(
                        account: account,
                        item: _picked,
                        onBuy: _buy,
                        art: box.maxHeight < 780 ? 96 : 120,
                        hearing: _hearing,
                        clip: _clip,
                        onListen: _toggleListen,
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(padding: EdgeInsets.fromLTRB(side, 6, side, 16), children: shelves),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Balance extends StatelessWidget {
  const _Balance({required this.account});

  final Account account;

  @override
  Widget build(BuildContext context) => Container(
    key: const Key('store balance'),
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
    decoration: Toon.box(Toon.yellow, radius: 14, shadow: 3),
    child: RollingNumber(
      value: account.balance,
      format: account.money,
      style: Toon.text(16, weight: FontWeight.w700, color: Toon.inkLight),
    ),
  );
}

class _Chip extends StatelessWidget {
  const _Chip({
    super.key,
    required this.label,
    required this.icon,
    required this.on,
    required this.onTap,
    this.badge = 0,
  });

  final String label;
  final IconData icon;
  final bool on;
  final VoidCallback onTap;
  final int badge;

  @override
  Widget build(BuildContext context) {
    final color = on ? Toon.yellow : Toon.card;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        ToonButton(
          color: color,
          radius: 12,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          onPressed: onTap,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: Toon.on(color)),
              const SizedBox(width: 5),
              Text(label, style: Toon.text(14, color: Toon.on(color))),
            ],
          ),
        ),
        if (badge > 0)
          Positioned(
            right: -6,
            top: -6,
            child: Container(
              width: 22,
              height: 22,
              alignment: Alignment.center,
              decoration: Toon.box(Toon.red, radius: 11, shadow: 0),
              child: Text(
                '$badge',
                style: Toon.text(12, weight: FontWeight.w700, color: Colors.white),
              ),
            ),
          ),
      ],
    );
  }
}

/// The item you're looking at, tried on: your face wearing it, a card in
/// that back, a table in that felt. Buy / Wear underneath.
class _Preview extends StatelessWidget {
  const _Preview({
    required this.account,
    required this.item,
    required this.onBuy,
    required this.art,
    required this.hearing,
    required this.clip,
    required this.onListen,
  });

  /// The tried-on scene's height.
  final double art;

  final Account account;
  final ShopItem? item;
  final void Function(Account, ShopItem) onBuy;

  /// The track Listen is playing, how far into its preview, and the button.
  final Track? hearing;
  final Animation<double> clip;
  final ValueChanged<Track> onListen;

  @override
  Widget build(BuildContext context) {
    final i = item;
    final avatar = i != null && i.kind == ItemKind.face
        ? account.avatar.withPart(i.part!, i.value!)
        : account.avatar;
    final back = i?.back ?? account.cardBack;
    final felt = i?.felt ?? account.felt;
    final track = i?.track;
    return ToonBox(
      padding: const EdgeInsets.all(14),
      child: Column(
        children: [
          SizedBox(
            height: art,
            child: track != null
                ? GestureDetector(
                    onTap: () => onListen(track),
                    child: _RecordScene(track: track, felt: felt, art: art, playing: hearing == track),
                  ).clickable
                : Stack(
                    alignment: Alignment.center,
                    children: [
                      // A table in the felt, a card in the back, your face.
                      Positioned.fill(child: _FeltSwatch(felt: felt, radius: 22)),
                      Positioned(
                        left: 22,
                        child: Transform.rotate(
                          angle: -0.18,
                          child: _BackSwatch(back: back, width: art * 0.39),
                        ),
                      ),
                      Positioned(
                        left: 22 + art * 0.2,
                        child: Transform.rotate(
                          angle: 0.08,
                          child: _BackSwatch(back: back, width: art * 0.39),
                        ),
                      ),
                      Positioned(
                        right: 20,
                        child: TweenAnimationBuilder<double>(
                          key: ValueKey(avatar),
                          tween: Tween(begin: 0.85, end: 1),
                          duration: const Duration(milliseconds: 380),
                          curve: Curves.elasticOut,
                          builder: (context, t, child) => Transform.scale(scale: t, child: child),
                          child: Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: Toon.cardFace,
                              shape: BoxShape.circle,
                              border: Border.all(color: Toon.inkLight, width: 3),
                            ),
                            child: Face.of(avatar, size: art * 0.64),
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
          const SizedBox(height: 12),
          if (i == null)
            Text(
              Desktop.words('Tap anything to try it on.'),
              style: Toon.text(16, weight: FontWeight.w600, color: Toon.muted),
            )
          else
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(i.name, style: Toon.text(20, weight: FontWeight.w700)),
                      Text(
                        account.owns(i) ? 'Yours' : account.money(i.price),
                        style: Toon.text(15, weight: FontWeight.w700, color: Toon.muted),
                      ),
                    ],
                  ),
                ),
                if (i.track != null) ...[
                  _ListenButton(on: hearing == i.track, clip: clip, onTap: () => onListen(i.track!)),
                  const SizedBox(width: 8),
                ],
                _BuyButton(account: account, item: i, onBuy: onBuy),
              ],
            ),
        ],
      ),
    );
  }
}

/// Plays a track's preview (and stops it), a ring counting down its time.
class _ListenButton extends StatelessWidget {
  const _ListenButton({required this.on, required this.clip, required this.onTap});

  final bool on;
  final Animation<double> clip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fill = on ? Toon.purple : Toon.card;
    return ToonButton(
      key: const Key('listen'),
      color: fill,
      tooltip: on ? 'Stop' : 'Listen',
      padding: const EdgeInsets.fromLTRB(10, 8, 14, 8),
      onPressed: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox.square(
            dimension: 26,
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (on)
                  RepaintBoundary(
                    child: AnimatedBuilder(
                      animation: clip,
                      builder: (context, _) => CircularProgressIndicator(
                        value: 1 - clip.value,
                        strokeWidth: 2.5,
                        color: Toon.on(fill),
                        backgroundColor: Toon.on(fill).withValues(alpha: 0.2),
                      ),
                    ),
                  ),
                Icon(on ? Icons.stop_rounded : Icons.play_arrow_rounded, size: 20, color: Toon.on(fill)),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Text(
            on ? 'Stop' : 'Listen',
            style: Toon.text(16, weight: FontWeight.w700, color: Toon.on(fill)),
          ),
        ],
      ),
    );
  }
}

class _BuyButton extends StatelessWidget {
  const _BuyButton({required this.account, required this.item, required this.onBuy});

  final Account account;
  final ShopItem item;
  final void Function(Account, ShopItem) onBuy;

  @override
  Widget build(BuildContext context) {
    if (account.owns(item)) {
      final on = account.wearing(item);
      return ToonButton(
        key: const Key('wear'),
        color: on ? Toon.card : Toon.blue,
        onPressed: on ? null : () => account.wear(item),
        child: Text(switch (item.kind) {
          ItemKind.face => on ? 'Wearing' : 'Wear',
          ItemKind.music => on ? 'Playing' : 'Play',
          _ => on ? 'In use' : 'Use',
        }, style: Toon.text(18, weight: FontWeight.w700)),
      );
    }
    final short = item.price - account.balance;
    return ToonButton(
      key: const Key('buy'),
      color: Toon.green,
      onPressed: short > 0 ? null : () => onBuy(account, item),
      child: Text(
        short > 0 ? 'Need ${account.money(short)} more' : 'Buy',
        style: Toon.text(short > 0 ? 14 : 18, weight: FontWeight.w700),
      ),
    );
  }
}

/// Face parts for sale, one part at a time, each drawn on your own face.
class _FaceShelf extends StatelessWidget {
  const _FaceShelf({
    required this.account,
    required this.part,
    required this.picked,
    required this.onPart,
    required this.onPick,
    this.menu,
  });

  final Account account;
  final FacePart part;
  final ShopItem? picked;
  final ValueChanged<FacePart> onPart;
  final ValueChanged<ShopItem> onPick;
  final List<ContextItem> Function(ShopItem)? menu;

  static const _names = {
    FacePart.color: 'Skin',
    FacePart.eyes: 'Eyes',
    FacePart.nose: 'Nose',
    FacePart.mouth: 'Mouth',
    FacePart.hat: 'Hats',
    FacePart.extra: 'Extras',
  };

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final p in Shop.faceParts)
            ToonButton(
              key: Key('shelf ${p.name}'),
              color: p == part ? Toon.blue : Toon.card,
              radius: 10,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              onPressed: () => onPart(p),
              child: Text(
                _names[p]!,
                style: Toon.text(13, color: Toon.on(p == part ? Toon.blue : Toon.card)),
              ),
            ),
        ],
      ),
      const SizedBox(height: 10),
      _Grid(
        account: account,
        items: Shop.forSale(ItemKind.face, part: part),
        picked: picked,
        onPick: onPick,
        menu: menu,
      ),
    ],
  );
}

/// Items in tiles: what it looks like, then its price or a tick if yours.
class _Grid extends StatelessWidget {
  const _Grid({
    required this.account,
    required this.items,
    required this.picked,
    required this.onPick,
    this.menu,
  });

  final Account account;
  final List<ShopItem> items;
  final ShopItem? picked;
  final ValueChanged<ShopItem> onPick;
  final List<ContextItem> Function(ShopItem)? menu;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final cols = max(3, (box.maxWidth / 96).floor());
      final size = (box.maxWidth - 8 * (cols - 1)) / cols;
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final i in items)
            _Tile(account: account, item: i, size: size, on: i == picked, onPick: onPick, menu: menu),
        ],
      );
    },
  );
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.account,
    required this.item,
    required this.size,
    required this.on,
    required this.onPick,
    this.menu,
  });

  final Account account;
  final ShopItem item;
  final double size;
  final bool on;
  final ValueChanged<ShopItem> onPick;
  final List<ContextItem> Function(ShopItem)? menu;

  @override
  Widget build(BuildContext context) {
    final owned = account.owns(item);
    final art = size - 12;
    final tile = GestureDetector(
      key: Key('item ${item.id}'),
      onTap: () => onPick(item),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        width: size,
        padding: const EdgeInsets.fromLTRB(6, 6, 6, 4),
        decoration: Toon.box(on ? Toon.yellow : Toon.card, radius: 14, shadow: on ? 0 : 3),
        child: Column(
          children: [
            SizedBox(
              width: art,
              height: art * 0.86,
              child: Center(
                child: switch (item.kind) {
                  ItemKind.face => _faceArt(art * 0.86),
                  ItemKind.back => _BackSwatch(back: item.back!, width: art * 0.55),
                  ItemKind.felt => _FeltSwatch(felt: item.felt!, radius: 12),
                  ItemKind.music => Record(color: Color(item.track!.color), size: art * 0.78),
                },
              ),
            ),
            const SizedBox(height: 4),
            owned
                ? Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.check_circle_rounded, size: 16, color: on ? Toon.inkLight : Toon.green),
                      const SizedBox(width: 3),
                      Text('Yours', style: Toon.text(12, color: on ? Toon.inkLight : null)),
                    ],
                  )
                : FittedBox(
                    child: Text(
                      account.money(item.price),
                      style: Toon.text(13, weight: FontWeight.w700, color: on ? Toon.inkLight : null),
                    ),
                  ),
          ],
        ),
      ),
    ).clickable;
    final m = menu;
    return m == null ? tile : ContextMenuRegion(items: () => m(item), child: tile);
  }

  Widget _faceArt(double s) {
    final option = account.avatar.withPart(item.part!, item.value!);
    final closeUp = const {FacePart.eyes, FacePart.nose, FacePart.mouth}.contains(item.part);
    return closeUp
        ? ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Face.part(option, item.part!, size: s),
          )
        : Face.of(option, size: s);
  }
}

/// A face-down card in [back].
class _BackSwatch extends StatelessWidget {
  const _BackSwatch({required this.back, required this.width});

  final CardBack back;
  final double width;

  @override
  Widget build(BuildContext context) {
    final r = width * 0.14;
    return Container(
      width: width,
      height: width * 1.4,
      padding: EdgeInsets.all(width * 0.08),
      decoration: BoxDecoration(
        color: back.color,
        borderRadius: BorderRadius.circular(r),
        border: Border.all(color: Toon.inkLight, width: 2),
        boxShadow: [BoxShadow(color: Toon.inkLight.withValues(alpha: 0.35), offset: const Offset(0, 2))],
      ),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(r * 0.6),
          border: Border.all(color: back.ink.withValues(alpha: 0.9), width: 1.5),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(r * 0.6),
          child: CustomPaint(painter: BackPatternPainter(back), child: const SizedBox.expand()),
        ),
      ),
    );
  }
}

/// A patch of table in [felt], with its rail.
class _FeltSwatch extends StatelessWidget {
  const _FeltSwatch({required this.felt, required this.radius});

  final TableFelt felt;
  final double radius;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: felt.felt,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: felt.rail, width: 7),
    ),
    foregroundDecoration: BoxDecoration(
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: Toon.inkLight, width: 2),
    ),
  );
}

/// Sets: own every piece for a prize and a badge on your profile.
class _Sets extends StatelessWidget {
  const _Sets({required this.account, required this.onPick});

  final Account account;
  final ValueChanged<ShopItem> onPick;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        'Collect every piece of a set for a prize and its badge on your profile.',
        style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
      ),
      const SizedBox(height: 10),
      for (final c in Shop.collections)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _SetCard(account: account, set: c, onPick: onPick),
        ),
    ],
  );
}

class _SetCard extends StatelessWidget {
  const _SetCard({required this.account, required this.set, required this.onPick});

  final Account account;
  final Collection set;
  final ValueChanged<ShopItem> onPick;

  @override
  Widget build(BuildContext context) {
    final have = account.ownedIn(set);
    final done = account.collectionsDone.contains(set);
    return ToonBox(
      key: Key('set ${set.id}'),
      padding: const EdgeInsets.all(10),
      shadow: 3,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SetBadge(set: set, size: 34, earned: done),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(set.name, style: Toon.text(17, weight: FontWeight.w700)),
                    Text(
                      done
                          ? 'Complete! Badge earned'
                          : '$have of ${set.items.length} · prize ${account.money(set.prize)}',
                      style: Toon.text(13, weight: FontWeight.w600, color: done ? Toon.green : Toon.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final id in set.items)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: _SetPiece(account: account, item: Shop.byId[id]!, onPick: onPick),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SetPiece extends StatelessWidget {
  const _SetPiece({required this.account, required this.item, required this.onPick});

  final Account account;
  final ShopItem item;
  final ValueChanged<ShopItem> onPick;

  @override
  Widget build(BuildContext context) {
    final owned = account.owns(item);
    return GestureDetector(
      key: Key('piece ${item.id}'),
      onTap: () => onPick(item),
      child: AspectRatio(
        aspectRatio: 1,
        child: Container(
          decoration: Toon.box(
            owned ? Toon.green.withValues(alpha: 0.35) : Toon.paper,
            radius: 10,
            shadow: 0,
          ),
          padding: const EdgeInsets.all(4),
          child: Stack(
            children: [
              Center(
                child: LayoutBuilder(
                  builder: (context, box) => switch (item.kind) {
                    ItemKind.face => Face.of(
                      account.avatar.withPart(item.part!, item.value!),
                      size: box.maxWidth,
                    ),
                    ItemKind.back => _BackSwatch(back: item.back!, width: box.maxHeight / 1.45),
                    ItemKind.felt => _FeltSwatch(felt: item.felt!, radius: 8),
                    ItemKind.music => Record(color: Color(item.track!.color), size: box.maxHeight * 0.9),
                  },
                ),
              ),
              if (owned)
                const Positioned(
                  right: 0,
                  top: 0,
                  child: Icon(Icons.check_circle_rounded, size: 18, color: Toon.green),
                ),
            ],
          ),
        ),
      ),
    ).clickable;
  }
}

/// A set's badge: its icon in a coin, greyed until earned.
class SetBadge extends StatelessWidget {
  const SetBadge({super.key, required this.set, this.size = 32, this.earned = true});

  final Collection set;
  final double size;
  final bool earned;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: earned ? set.color : Toon.grey,
      shape: BoxShape.circle,
      border: Border.all(color: Toon.inkLight, width: 2),
    ),
    child: Icon(set.icon, size: size * 0.58, color: earned ? Toon.on(set.color) : Toon.muted),
  );
}

/// Today's three challenges: play, collect the pips. New ones tomorrow.
class _Daily extends StatelessWidget {
  const _Daily({required this.account});

  final Account account;

  @override
  Widget build(BuildContext context) {
    final today = account.daily;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Three small goals a day. Finish one and collect its pips. New ones every morning; '
          'nothing carries over and nothing is lost.',
          style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
        ),
        const SizedBox(height: 10),
        for (var i = 0; i < today.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: ToonBox(
              key: Key('daily $i'),
              padding: const EdgeInsets.all(12),
              shadow: 3,
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(today[i].title, style: Toon.text(16, weight: FontWeight.w700)),
                        const SizedBox(height: 6),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: LinearProgressIndicator(
                            value: account.dailyProgress(i) / today[i].goal,
                            minHeight: 10,
                            backgroundColor: Toon.grey,
                            color: Toon.green,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${account.dailyProgress(i)} / ${today[i].goal} · ${account.money(today[i].reward)}',
                          style: Toon.text(13, weight: FontWeight.w600, color: Toon.muted),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  if (account.dailyClaimed(i))
                    const Icon(Icons.check_circle_rounded, color: Toon.green, size: 32)
                  else
                    ToonButton(
                      key: Key('collect $i'),
                      color: Toon.yellow,
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      onPressed: account.dailyDone(i)
                          ? () {
                              if (account.claimDaily(i)) Sound.play(Sfx.collect);
                            }
                          : null,
                      child: Text('Collect', style: Toon.text(15, weight: FontWeight.w700)),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// A set's badge, explained: what it is, the pieces it took, the prize.
Future<void> showSetBadge(BuildContext context, Collection set, Account account) => showToonSheet<void>(
  context,
  height: 0.5,
  builder: (context) => Padding(
    key: Key('badge sheet ${set.id}'),
    padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            SetBadge(set: set, size: 56),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${set.name} set', style: Toon.text(22, weight: FontWeight.w700)),
                  Text(
                    account.collectionsDone.contains(set) ? 'Badge earned' : 'Not collected yet',
                    style: Toon.text(14, weight: FontWeight.w600, color: Toon.muted),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          'Earned by collecting every piece of the set from the Store. Finishing it paid '
          '${account.money(set.prize)}.',
          style: Toon.text(16, weight: FontWeight.w500),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final id in set.items)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: Toon.box(Toon.card, radius: 10, shadow: 0),
                child: Text(Shop.byId[id]!.name, style: Toon.text(14, weight: FontWeight.w600)),
              ),
          ],
        ),
      ],
    ),
  ),
);

/// Tracks for sale, one a row: tap one to pick it (Listen plays it).
class _MusicShelf extends StatelessWidget {
  const _MusicShelf({required this.account, required this.picked, required this.onPick});

  final Account account;
  final ShopItem? picked;
  final ValueChanged<ShopItem> onPick;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        Desktop.words('Written for Duel. Pick one and tap Listen to hear it.'),
        style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
      ),
      const SizedBox(height: 8),
      for (final i in Shop.forSale(ItemKind.music))
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: GestureDetector(
            key: Key('item ${i.id}'),
            onTap: () => onPick(i),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              padding: const EdgeInsets.fromLTRB(8, 8, 12, 8),
              decoration: Toon.box(
                i == picked ? Toon.yellow : Toon.card,
                radius: 14,
                shadow: i == picked ? 0 : 3,
              ),
              child: Row(
                children: [
                  Record(color: Color(i.track!.color), size: 44),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(i.name, style: Toon.text(16, color: i == picked ? Toon.inkLight : null)),
                        Text(
                          i.track!.blurb,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Toon.text(
                            12,
                            weight: FontWeight.w500,
                            color: i == picked ? Toon.inkLight : Toon.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (account.owns(i))
                    Icon(
                      account.wearing(i) ? Icons.volume_up_rounded : Icons.check_circle_rounded,
                      size: 20,
                      color: i == picked ? Toon.inkLight : Toon.green,
                    )
                  else
                    Text(
                      account.money(i.price),
                      style: Toon.text(
                        14,
                        weight: FontWeight.w700,
                        color: i == picked ? Toon.inkLight : null,
                      ),
                    ),
                ],
              ),
            ),
          ).clickable,
        ),
    ],
  );
}

/// The try-on for a track: its record on your felt, turning while it plays.
class _RecordScene extends StatefulWidget {
  const _RecordScene({required this.track, required this.felt, required this.art, required this.playing});

  final Track track;
  final TableFelt felt;
  final double art;
  final bool playing;

  @override
  State<_RecordScene> createState() => _RecordSceneState();
}

class _RecordSceneState extends State<_RecordScene> with SingleTickerProviderStateMixin {
  late final _spin = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));

  @override
  void initState() {
    super.initState();
    if (widget.playing) _spin.repeat();
  }

  @override
  void didUpdateWidget(_RecordScene old) {
    super.didUpdateWidget(old);
    if (widget.playing && !_spin.isAnimating) {
      _spin.repeat();
    } else if (!widget.playing && _spin.isAnimating) {
      _spin.stop();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    alignment: Alignment.center,
    children: [
      _FeltSwatch(felt: widget.felt, radius: 22),
      Center(
        child: RepaintBoundary(
          child: RotationTransition(
            turns: _spin,
            child: Record(color: Color(widget.track.color), size: widget.art * 0.86),
          ),
        ),
      ),
      Positioned(
        right: 14,
        bottom: 10,
        child: Icon(
          widget.playing ? Icons.music_note_rounded : Icons.play_circle_fill_rounded,
          color: Colors.white.withValues(alpha: 0.8),
          size: widget.art * 0.2,
        ),
      ),
    ],
  );
}
