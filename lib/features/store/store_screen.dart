import 'dart:math';

import 'package:flutter/material.dart';

import '../../core/account/account.dart';
import '../../core/avatars/faces.dart';
import '../../core/sound/sound.dart';
import '../../core/store/gameplay.dart';
import '../../core/store/shop.dart';
import '../../core/theme/sleeve.dart';
import '../../core/theme/sheet.dart';
import '../../core/theme/split_page.dart';
import '../../core/theme/desktop.dart';
import '../../core/theme/toon.dart';
import '../../core/web/desktop.dart';
import '../../core/theme/context_menu.dart';
import 'record_shop.dart';
import 'store_bits.dart';

/// The store's shelves.
enum StoreTab {
  daily('Daily', Icons.today_rounded),
  face('Face', Icons.face_rounded),
  backs('Backs', Icons.style_rounded),
  felts('Felts', Icons.table_restaurant_rounded),
  music('Music', Icons.album_rounded),
  gameplay('Gameplay', Icons.local_fire_department_rounded),
  sets('Sets', Icons.collections_bookmark_rounded);

  const StoreTab(this.label, this.icon);

  final String label;
  final IconData icon;

  /// Something here can be tried on (the preview shows).
  bool get tries => this != daily && this != gameplay;

  /// What this shelf sells (none: nothing, or a bit of everything).
  ItemKind? get kind => switch (this) {
    face => ItemKind.face,
    backs => ItemKind.back,
    felts => ItemKind.felt,
    music => ItemKind.music,
    _ => null,
  };
}

/// Spend your pips: face parts, card backs, table felts and music (try
/// anything on before you buy: Listen plays a track for [previewTime]),
/// sets that pay a prize and a badge when finished,
/// and three small daily challenges that pay pips. Your face is still put
/// together in the profile; this is where the fancy parts come from.
class StoreScreen extends StatefulWidget {
  const StoreScreen({super.key, this.tab, this.item});

  /// The shelf to open on. None: a daily challenge waiting to be
  /// collected, else the shelf you were last at.
  final StoreTab? tab;

  /// Opened on this item (a locked part tapped in the profile).
  final ShopItem? item;

  @override
  State<StoreScreen> createState() => _StoreScreenState();
}

/// How long Listen plays a track in the Store.
const previewTime = Duration(seconds: 30);

class _StoreScreenState extends State<StoreScreen> with SingleTickerProviderStateMixin {
  late StoreTab _tab = () {
    final account = AccountScope.read(context);
    return widget.tab ??
        (account.dailyReady > 0 ? null : StoreTab.values.asNameMap()[account.lastTab('store')]) ??
        StoreTab.daily;
  }();

  void _show(StoreTab t) {
    if (t == _tab) return;
    AccountScope.read(context).rememberTab('store', t.name);
    if (t != StoreTab.music) _stopListening();
    setState(() => _tab = t);
    // A new shelf starts at its top.
    if (_shelf.hasClients) _shelf.jumpTo(0);
  }

  void _showPart(FacePart p) {
    setState(() => _part = p);
    if (_shelf.hasClients) _shelf.jumpTo(0);
  }

  final _shelf = ScrollController();
  late var _part = widget.item?.part ?? FacePart.hat;
  late ShopItem? _picked = widget.item;

  /// The face parts tried on together (a hat, then shades with it).
  final _look = TryOn();

  /// What the preview is about: the item you picked if this shelf sells
  /// it, else what you have on now.
  ShopItem? _shown(Account account) {
    final p = _picked;
    final kind = _tab.kind;
    if (p != null && (kind == null || p.kind == kind)) return p;
    return switch (_tab) {
      StoreTab.backs => ShopItem.ofBack(account.cardBack),
      StoreTab.felts => ShopItem.ofFelt(account.felt),
      StoreTab.music => ShopItem.ofTrack(account.music ?? Track.lateDeal),
      _ => null,
    };
  }

  /// The track Listen is playing, and how far into its preview.
  Track? _hearing;
  late final _clip = AnimationController(vsync: this, duration: previewTime)
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) _stopListening();
    });

  @override
  void initState() {
    super.initState();
    Music.fetching.addListener(_fetching);
    // Sent here from a locked track in Settings: play it.
    final t = widget.item?.track;
    if (t != null) _listen(t);
    final item = widget.item;
    if (item == null) return;
    if (item.kind == ItemKind.face) _look.add(item);
    // And its shelf scrolled to it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final at = _sent.currentContext;
      if (at != null && at.mounted) Scrollable.ensureVisible(at, alignment: 0.4);
    });
  }

  final _sent = GlobalKey();

  @override
  void dispose() {
    Music.fetching.removeListener(_fetching);
    Music.preview(null);
    _shelf.dispose();
    _clip.dispose();
    super.dispose();
  }

  void _listen(Track t) {
    _hearing = t;
    _clip.forward(from: 0);
    Music.preview(t);
  }

  /// A track the phone doesn't have yet: the preview counts from when it
  /// has come.
  void _fetching() {
    final coming = Music.fetching.value;
    if (_hearing == null || !mounted) return;
    if (coming == _hearing) {
      _clip.value = 0;
    } else if (coming == null && !_clip.isAnimating) {
      if (Music.unreachable) {
        _stopListening();
        _toast('No connection, so no preview right now.', Toon.orange);
      } else {
        _clip.forward(from: 0);
      }
    }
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
    setState(() {
      // Tapped again: off comes that part.
      if (item.kind == ItemKind.face && _look.has(item)) {
        _look.remove(item.part!);
        _picked = _look.items.lastOrNull;
        return;
      }
      _picked = item;
      if (item.kind == ItemKind.face) _look.add(item);
    });
  }

  void _takeOff() {
    Sound.play(Sfx.tap);
    setState(() {
      _look.clear();
      _picked = null;
    });
  }

  /// Everything tried on, bought and worn together.
  void _buyLook(Account account) {
    final items = _look.items.toList();
    final sets = <Collection>[];
    for (final i in items) {
      account.owns(i) ? account.wear(i) : sets.addAll(account.buy(i) ?? const []);
    }
    setState(() {
      _look.clear();
      _picked = null;
    });
    Sound.play(Sfx.chips);
    Haptics.confirm();
    _celebrate(account, sets);
  }

  void _celebrate(Account account, Iterable<Collection> sets) {
    for (final s in sets) {
      Sound.later(Sfx.winMedium, 300);
      _toast('${s.name} set complete! +${account.money(s.prize)}', s.color);
    }
  }

  void _buy(Account account, ShopItem item) {
    final sets = account.buy(item);
    if (sets == null) return;
    // Bought and on: nothing left to take off.
    if (_look.has(item)) setState(() => _look.remove(item.part!));
    Sound.play(Sfx.chips);
    Haptics.confirm();
    _celebrate(account, sets);
  }

  /// What the shelf on show sells (none on Daily and Sets).
  List<ShopItem> get _shelfItems => switch (_tab) {
    StoreTab.face => Shop.forSale(ItemKind.face, part: _part),
    StoreTab.backs => Shop.forSale(ItemKind.back),
    StoreTab.felts => Shop.forSale(ItemKind.felt),
    StoreTab.music => Shop.forSale(ItemKind.music),
    StoreTab.daily || StoreTab.gameplay || StoreTab.sets => const [],
  };

  /// Buys everything on the shelf you don't have yet, after asking. What
  /// you're wearing (and the music playing) stays as it is.
  Future<void> _buyAll(Account account, List<ShopItem> items, String what) async {
    final total = items.fold(0, (sum, i) => sum + i.price);
    final sure = await showToonDialog<bool>(
      context: context,
      builder: (context) => ToonDialog(
        icon: Icons.shopping_bag_rounded,
        tint: Toon.green,
        title: 'Buy all $what?',
        body:
            '${items.length} item${items.length == 1 ? '' : 's'} for ${account.money(total)}. '
            'You keep what you have on now.',
        actions: [
          ToonButton(
            key: const Key('buy all no'),
            color: Toon.card,
            onPressed: () => Navigator.of(context).pop(false),
            child: const FittedBox(child: Text('Not now', maxLines: 1)),
          ),
          ToonButton(
            key: const Key('buy all yes'),
            color: Toon.green,
            onPressed: () => Navigator.of(context).pop(true),
            child: const FittedBox(child: Text('Buy all', maxLines: 1)),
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
    _celebrate(account, sets);
  }

  /// Over a shelf: how much of it is yours, and Buy all. Always one line
  /// high, whatever's on it, so nothing below (or above) moves.
  Widget _shelfHead(Account account) {
    final items = _shelfItems;
    final left = [
      for (final i in items)
        if (!account.owns(i)) i,
    ];
    final total = priceOf(left);
    final short = total - account.balance;
    final what = switch (_tab) {
      StoreTab.face => partNames[_part]!.toLowerCase(),
      StoreTab.backs => 'card backs',
      StoreTab.felts => 'felts',
      _ => 'records',
    };
    return SizedBox(
      height: 46,
      child: Row(
        children: [
          Expanded(
            child: OneLine(
              left.isEmpty
                  ? 'All ${items.length} are yours'
                  : '${items.length - left.length} of ${items.length} yours',
              style: Toon.text(15, weight: FontWeight.w600, color: Toon.muted),
            ),
          ),
          if (left.isNotEmpty)
            ToonButton(
              key: const Key('buy all'),
              color: Toon.green,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              tooltip: short > 0 ? 'Need ${account.money(short)} more' : null,
              onPressed: short > 0 ? null : () => _buyAll(account, left, what),
              child: Text(
                'Buy all ${left.length} · ${account.money(total)}',
                style: Toon.text(14, weight: FontWeight.w700),
              ),
            ),
        ],
      ),
    );
  }

  /// The rest of a set, after asking.
  void _finishSet(Account account, Collection set) => _buyAll(account, [
    for (final id in set.items)
      if (!account.ownsId(id)) Shop.byId[id]!,
  ], 'that\'s left of ${set.name}');

  Future<void> _buyGameplay(Account account, GameplayItem item) async {
    final sure = await showToonDialog<bool>(
      context: context,
      builder: (context) => ToonDialog(
        icon: item.icon,
        tint: item.color,
        title: 'Buy ${item.name}?',
        body: 'It costs ${account.money(item.price)} and it\'s yours for good.',
        actions: [
          ToonButton(
            color: Toon.card,
            onPressed: () => Navigator.of(context).pop(false),
            child: const FittedBox(child: Text('Not now', maxLines: 1)),
          ),
          ToonButton(
            key: Key('buy ${item.id} yes'),
            color: Toon.green,
            onPressed: () => Navigator.of(context).pop(true),
            child: const FittedBox(child: Text('Buy it', maxLines: 1)),
          ),
        ],
      ),
    );
    if (sure != true || !mounted || !account.buyGameplay(item)) return;
    Sound.play(Sfx.chips);
    Sound.later(Sfx.winMedium, 300);
    Haptics.confirm();
    _toast('${item.name} is yours!', item.color);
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
          child: OneLine('Store', style: Toon.text(26, weight: FontWeight.w700)),
        ),
        _Balance(account: account),
      ],
    );
    final shown = _shown(account);
    final nav = SlotTabs<StoreTab>(
      value: _tab,
      onChanged: _show,
      tabs: [
        for (final t in StoreTab.values)
          SlotTab(
            t,
            t.label,
            icon: t.icon,
            badge: t == StoreTab.daily ? account.dailyReady : 0,
            key: Key('store ${t.name}'),
          ),
      ],
    );
    // A face's parts: a row of their own, out of the shelf that fades.
    final parts = SlotTabs<FacePart>(
      value: _part,
      color: Toon.blue,
      onChanged: _showPart,
      tabs: [for (final p in Shop.faceParts) SlotTab(p, partNames[p]!, key: Key('shelf ${p.name}'))],
    );
    Widget grid(List<ShopItem> items) => _Grid(
      account: account,
      look: _look,
      items: items,
      picked: shown,
      sent: widget.item,
      sentKey: _sent,
      onPick: _pick,
      menu: (i) => _menuFor(account, i),
    );
    final shelves = [
      // One shelf eases out as the next comes in.
      Swap(
        child: KeyedSubtree(
          key: ValueKey('shelf ${_tab.name}${_tab == StoreTab.face ? ' ${_part.name}' : ''}'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_shelfItems.isNotEmpty) ...[_shelfHead(account), const SizedBox(height: 6)],
              switch (_tab) {
                StoreTab.daily => _Daily(account: account),
                StoreTab.face => grid(Shop.forSale(ItemKind.face, part: _part)),
                StoreTab.backs => grid([
                  for (final i in Shop.all)
                    if (i.kind == ItemKind.back) i,
                ]),
                StoreTab.felts => grid([
                  for (final i in Shop.all)
                    if (i.kind == ItemKind.felt) i,
                ]),
                StoreTab.music => RecordShop(
                  account: account,
                  picked: shown,
                  hearing: _hearing,
                  onPick: _pick,
                  onListen: _toggleListen,
                  menu: (i) => _menuFor(account, i),
                ),
                StoreTab.gameplay => _Gameplay(account: account, onBuy: (i) => _buyGameplay(account, i)),
                StoreTab.sets => _Sets(
                  account: account,
                  look: _look,
                  onPick: _pick,
                  onFinish: (c) => _finishSet(account, c),
                ),
              },
            ],
          ),
        ),
      ),
      const SizedBox(height: 16),
    ];
    Widget preview(double art) => _Preview(
      account: account,
      item: shown,
      look: _look,
      onBuy: _buy,
      onBuyLook: () => _buyLook(account),
      onTakeOff: _takeOff,
      faceShelf: _tab == StoreTab.face,
      art: art,
      hearing: _hearing,
      clip: _clip,
      onListen: _toggleListen,
    );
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
                        preview(box.maxHeight < 420 ? 130 : 170),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: EdgeInsets.fromLTRB(10, 16, side, 8),
                          child: Column(
                            children: [
                              nav,
                              if (_tab == StoreTab.face) ...[const SizedBox(height: 10), parts],
                            ],
                          ),
                        ),
                        Expanded(
                          child: ListView(
                            controller: _shelf,
                            padding: EdgeInsets.fromLTRB(10, 4, side, 16),
                            children: shelves,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            }
            final side = gutter(box.maxWidth, SplitPage.maxOne);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(side, 16, side, 8),
                  child: Column(
                    children: [
                      header,
                      const SizedBox(height: 12),
                      // Above what changes, so the shelves' tabs never move.
                      nav,
                      if (_tab.tries) ...[
                        const SizedBox(height: 11),
                        preview(box.maxHeight < 700 ? 88 : (box.maxHeight < 780 ? 104 : 128)),
                      ],
                      if (_tab == StoreTab.face) ...[const SizedBox(height: 6), parts],
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    controller: _shelf,
                    padding: EdgeInsets.fromLTRB(side, 4, side, 16),
                    children: shelves,
                  ),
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

/// The item you're looking at, tried on: your face wearing it, a card in
/// that back, a table in that felt. Buy / Wear underneath.
class _Preview extends StatelessWidget {
  const _Preview({
    required this.account,
    required this.item,
    required this.look,
    required this.onBuy,
    required this.onBuyLook,
    required this.onTakeOff,
    required this.faceShelf,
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

  /// Everything tried on: worn together, bought together, or taken off.
  final TryOn look;
  final VoidCallback onBuyLook, onTakeOff;

  /// The Face shelf is on show.
  final bool faceShelf;

  /// The track Listen is playing, how far into its preview, and the button.
  final Track? hearing;
  final Animation<double> clip;
  final ValueChanged<Track> onListen;

  @override
  Widget build(BuildContext context) {
    final i = item;
    // On the face's own shelf (or a face part from a set) it takes the
    // middle, wearing everything tried on; elsewhere it's your own.
    final face = faceShelf || i?.kind == ItemKind.face;
    final avatar = face ? look.over(account) : account.avatar;
    final track = i?.track;
    final toBuy = look.toBuy(account);
    final short = priceOf(toBuy) - account.balance;
    return ToonBox(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          SizedBox(
            height: art,
            child: track != null
                ? GestureDetector(
                    onTap: () => onListen(track),
                    child: Turntable(track: track, height: art, playing: hearing == track),
                  ).clickable.named('Listen to ${track.label}')
                : Stack(
                    alignment: Alignment.center,
                    children: [
                      // A table in the felt, cards in the back, your face.
                      Positioned.fill(child: FeltSwatch(felt: i?.felt ?? account.felt, radius: 20)),
                      Align(
                        alignment: Alignment(face ? -0.86 : -0.62, 0),
                        child: BackFan(back: i?.back ?? account.cardBack, width: art * (face ? 0.3 : 0.44)),
                      ),
                      Align(
                        alignment: Alignment(face ? 0.12 : 0.72, 0),
                        child: FaceFrame(avatar: avatar, size: art * (face ? 0.76 : 0.62)),
                      ),
                      if (face && !look.isEmpty)
                        Positioned(
                          right: 12,
                          top: 12,
                          child: ToonButton(
                            key: const Key('take off'),
                            color: Toon.card,
                            radius: 10,
                            padding: const EdgeInsets.all(4),
                            tooltip: 'Take it all off',
                            onPressed: onTakeOff,
                            child: const Icon(Icons.replay_rounded, size: 18),
                          ),
                        ),
                      if (face && toBuy.length > 1)
                        Positioned(
                          right: 12,
                          bottom: 11,
                          child: ToonButton(
                            key: const Key('buy look'),
                            color: Toon.green,
                            radius: 10,
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            tooltip: short > 0
                                ? 'Need ${account.money(short)} more'
                                : 'Buy all ${toBuy.length} parts for ${account.money(priceOf(toBuy))}',
                            onPressed: short > 0 ? null : onBuyLook,
                            child: Text(
                              'Buy all ${toBuy.length}\n${account.money(priceOf(toBuy))}',
                              textAlign: TextAlign.center,
                              style: Toon.text(12, weight: FontWeight.w700),
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
          const SizedBox(height: 10),
          // The same height with or without something picked.
          TextCap(
            max: 1.1,
            child: SizedBox(
              height: 48,
              child: i == null
                  ? Center(
                      child: Text(
                        Desktop.words('Tap anything to try it on.'),
                        style: Toon.text(16, weight: FontWeight.w600, color: Toon.muted),
                      ),
                    )
                  : Row(
                      children: [
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Flexible(
                                child: OneLine(i.name, style: Toon.text(19, weight: FontWeight.w700)),
                              ),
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
            ),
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

/// Items in tiles: what it looks like, then its price or a tick if yours.
class _Grid extends StatelessWidget {
  const _Grid({
    required this.account,
    required this.look,
    required this.items,
    required this.picked,
    required this.sent,
    required this.sentKey,
    required this.onPick,
    this.menu,
  });

  final Account account;
  final TryOn look;

  /// The item the store was opened on: scrolled to.
  final ShopItem? sent;
  final Key sentKey;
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
            KeyedSubtree(
              key: i == sent ? sentKey : null,
              child: _Tile(
                account: account,
                face: look.over(account),
                item: i,
                size: size,
                on: i.kind == ItemKind.face ? look.over(account).partValue(i.part!) == i.value : i == picked,
                onPick: onPick,
                menu: menu,
              ),
            ),
        ],
      );
    },
  );
}

class _Tile extends StatelessWidget {
  const _Tile({
    required this.account,
    required this.face,
    required this.item,
    required this.size,
    required this.on,
    required this.onPick,
    this.menu,
  });

  final Account account;

  /// Your face with what's tried on.
  final Avatar face;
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
        duration: Motion.of(Motion.normal),
        curve: Motion.ease,
        width: size,
        transform: Matrix4.translationValues(0, on ? 3 : 0, 0),
        padding: const EdgeInsets.fromLTRB(6, 6, 6, 6),
        decoration: Toon.box(on ? Toon.yellow : Toon.card, radius: 14, shadow: on ? 0 : 3),
        child: Column(
          children: [
            SizedBox(
              width: art,
              height: art * 0.86,
              child: Center(
                child: switch (item.kind) {
                  ItemKind.face => PartArt(on: face, part: item.part!, value: item.value!, size: art * 0.86),
                  ItemKind.back => BackFan(back: item.back!, width: art * 0.46),
                  _ => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: FeltSwatch(
                      felt: item.felt!,
                      radius: art * 0.3,
                      rail: 6,
                      child: Center(
                        child: BackSwatch(back: account.cardBack, width: art * 0.2),
                      ),
                    ),
                  ),
                },
              ),
            ),
            const SizedBox(height: 3),
            OneLine(
              item.name,
              style: Toon.text(12, weight: FontWeight.w700, color: on ? Toon.inkLight : null),
            ),
            const SizedBox(height: 2),
            SizedBox(
              height: 20,
              child: account.wearing(item)
                  ? const PriceTag(text: 'On now', owned: true)
                  : PriceTag(text: owned ? 'Yours' : account.money(item.price), owned: owned),
            ),
          ],
        ),
      ),
    ).clickable.named(item.name);
    final m = menu;
    return m == null ? tile : ContextMenuRegion(items: () => m(item), child: tile);
  }
}

/// What makes the games themselves different: each one a card with what
/// you get, bought once.
class _Gameplay extends StatelessWidget {
  const _Gameplay({required this.account, required this.onBuy});

  final Account account;
  final ValueChanged<GameplayItem> onBuy;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        'New ways to play. Buy once, keep for good.',
        style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
      ),
      const SizedBox(height: 10),
      for (final i in gameplayItems) Padding(padding: const EdgeInsets.only(bottom: 12), child: _card(i)),
    ],
  );

  Widget _card(GameplayItem i) {
    final owned = account.ownsGameplay(i);
    final short = i.price - account.balance;
    final deep = Color.lerp(i.color, Toon.inkLight, 0.55)!;
    return Container(
      key: Key('gameplay ${i.id}'),
      margin: const EdgeInsets.only(bottom: 4),
      decoration: Toon.box(i.color, radius: 18),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [deep, Color.lerp(i.color, deep, 0.35)!],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
            child: Row(
              children: [
                Container(
                  width: 68,
                  height: 68,
                  decoration: BoxDecoration(
                    color: i.color,
                    shape: BoxShape.circle,
                    border: Border.all(color: Toon.inkLight, width: 3),
                    boxShadow: const [BoxShadow(color: Toon.inkLight, offset: Offset(0, 4))],
                  ),
                  child: Icon(i.icon, size: 42, color: Toon.cardFace),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        i.name,
                        style: Toon.text(24, weight: FontWeight.w700, color: Toon.cardFace),
                      ),
                      Text(
                        i.blurb,
                        style: Toon.text(15, weight: FontWeight.w600, color: Toon.cardFace),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Container(
            color: Toon.card,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final p in i.points)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 5),
                    child: Row(
                      children: [
                        Icon(Icons.check_circle_rounded, size: 19, color: i.color),
                        const SizedBox(width: 8),
                        Expanded(child: Text(p, style: Toon.text(15))),
                      ],
                    ),
                  ),
                const SizedBox(height: 6),
                if (!owned && short > 0) ...[
                  ToonMeter(value: (account.balance / i.price).clamp(0.0, 1.0)),
                  const SizedBox(height: 8),
                ],
                ToonButton(
                  key: Key('buy ${i.id}'),
                  color: owned ? Toon.card : Toon.green,
                  onPressed: owned || short > 0 ? null : () => onBuy(i),
                  child: Center(
                    child: OneLine(
                      owned
                          ? 'Yours'
                          : short > 0
                          ? '${account.money(short)} to go'
                          : 'Buy · ${account.money(i.price)}',
                      style: Toon.text(17, weight: FontWeight.w700),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Sets: own every piece for a prize and a badge on your profile.
class _Sets extends StatelessWidget {
  const _Sets({required this.account, required this.look, required this.onPick, required this.onFinish});

  final Account account;
  final TryOn look;
  final ValueChanged<Collection> onFinish;
  final ValueChanged<ShopItem> onPick;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        'Finish a set for its prize, and a badge on your profile.',
        style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
      ),
      const SizedBox(height: 10),
      for (final c in Shop.collections)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _SetCard(account: account, look: look, set: c, onPick: onPick, onFinish: () => onFinish(c)),
        ),
    ],
  );
}

class _SetCard extends StatelessWidget {
  const _SetCard({
    required this.account,
    required this.look,
    required this.set,
    required this.onPick,
    required this.onFinish,
  });

  final Account account;
  final TryOn look;
  final VoidCallback onFinish;
  final Collection set;
  final ValueChanged<ShopItem> onPick;

  @override
  Widget build(BuildContext context) {
    final have = account.ownedIn(set);
    final done = account.collectionsDone.contains(set);
    final rest = priceOf([
      for (final id in set.items)
        if (!account.ownsId(id)) Shop.byId[id]!,
    ]);
    final short = rest - account.balance;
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
              if (rest > 0) ...[
                const SizedBox(width: 8),
                ToonButton(
                  key: Key('finish ${set.id}'),
                  color: Toon.green,
                  radius: 11,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  tooltip: short > 0 ? 'Need ${account.money(short)} more' : 'Buy what\'s left of it',
                  onPressed: short > 0 ? null : onFinish,
                  child: Text(
                    '${have == 0 ? 'Buy' : 'Finish'} · ${account.money(rest)}',
                    style: Toon.text(13, weight: FontWeight.w700),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              for (final id in set.items)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: _SetPiece(
                      account: account,
                      item: Shop.byId[id]!,
                      on: look.has(Shop.byId[id]!),
                      onPick: onPick,
                    ),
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
  const _SetPiece({required this.account, required this.item, required this.on, required this.onPick});

  /// Being tried on.
  final bool on;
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
            on
                ? Toon.yellow
                : owned
                ? Color.lerp(Toon.card, Toon.green, 0.35)!
                : Toon.paper,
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
                    ItemKind.back => BackSwatch(back: item.back!, width: box.maxHeight / 1.45),
                    ItemKind.felt => FeltSwatch(felt: item.felt!, radius: 8),
                    ItemKind.music => Sleeve(track: item.track!, size: box.maxHeight * 0.9),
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
    ).clickable.named(owned ? '${item.name}, yours' : item.name);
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

  static String get _untilTomorrow {
    final now = DateTime.now();
    final left = DateTime(now.year, now.month, now.day + 1).difference(now).inMinutes;
    return left < 90 ? '$left min' : '${(left / 60).round()} hours';
  }

  @override
  Widget build(BuildContext context) {
    final today = account.daily;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Three small goals a day. New ones in $_untilTomorrow.',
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
                        ToonMeter(value: account.dailyProgress(i) / today[i].goal),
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
                              if (account.claimDaily(i)) {
                                Sound.play(Sfx.collect);
                                Haptics.confirm();
                              }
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
