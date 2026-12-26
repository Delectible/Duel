import 'dart:math';

import 'package:flutter/material.dart';

import '../../core/account/account.dart';
import '../../core/account/surprise_face.dart';
import '../../core/avatars/faces.dart';
import '../../core/sound/sound.dart';
import '../../core/store/shop.dart';
import '../../core/theme/desktop.dart' show OneLine, TextCap;
import '../../core/theme/split_page.dart';
import '../../core/theme/toon.dart';
import '../../core/web/desktop.dart';
import '../store/store_bits.dart';

/// Make your face: it stays in view, big, while you go through its parts.
/// What's yours goes on with a tap; anything else is tried on (several at
/// once) and bought right here. Undo steps back.
class FaceScreen extends StatefulWidget {
  const FaceScreen({super.key});

  @override
  State<FaceScreen> createState() => _FaceScreenState();
}

class _FaceScreenState extends State<FaceScreen> {
  late var _part = FacePart.values.asNameMap()[AccountScope.read(context).lastTab('face')] ?? FacePart.color;
  final _look = TryOn();
  final _grid = ScrollController();

  /// The faces before this one, for Undo.
  final _before = <Avatar>[];

  @override
  void dispose() {
    _grid.dispose();
    super.dispose();
  }

  void _wear(Account account, Avatar face) {
    if (face == account.avatar) return;
    _before.add(account.avatar);
    if (_before.length > 30) _before.removeAt(0);
    account.avatar = face;
  }

  void _undo(Account account) => setState(() {
    if (!_look.isEmpty) {
      _look.clear();
    } else if (_before.isNotEmpty) {
      account.avatar = _before.removeLast();
    }
  });

  void _tap(Account account, ShopItem item) {
    Haptics.tick();
    Sound.play(Sfx.tap, gain: 0.5);
    setState(() {
      if (_look.has(item)) {
        _look.remove(item.part!);
      } else if (account.owns(item)) {
        _look.remove(item.part!);
        _wear(account, account.avatar.withPart(item.part!, item.value!));
      } else {
        _look.add(item);
      }
    });
  }

  void _buy(Account account) {
    final before = account.avatar;
    final sets = <Collection>[];
    for (final i in _look.toBuy(account)) {
      sets.addAll(account.buy(i) ?? const []);
    }
    if (account.avatar != before) _before.add(before);
    setState(_look.clear);
    Sound.play(Sfx.chips);
    Haptics.confirm();
    for (final s in sets) {
      Sound.later(Sfx.winMedium, 300);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: s.color,
          behavior: SnackBarBehavior.floating,
          content: Text(
            '${s.name} set complete! +${account.money(s.prize)}',
            style: Toon.text(16, weight: FontWeight.w700, color: Toon.on(s.color)),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.of(context);
    final face = _look.over(account);
    final header = PageHeader(
      'Face',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ToonButton(
            key: const Key('undo face'),
            color: Toon.card,
            padding: const EdgeInsets.all(8),
            tooltip: 'Undo',
            onPressed: _look.isEmpty && _before.isEmpty ? null : () => _undo(account),
            child: const Icon(Icons.undo_rounded),
          ),
          const SizedBox(width: 8),
          ToonButton(
            key: const Key('surprise me'),
            color: Toon.yellow,
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
            tooltip: 'A random face from what you own',
            onPressed: () => setState(() {
              _look.clear();
              _wear(account, surpriseFace(account));
            }),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.casino_rounded, size: 21),
                const SizedBox(width: 6),
                Text('Surprise', style: Toon.text(15, weight: FontWeight.w700)),
              ],
            ),
          ),
        ],
      ),
    );
    final parts = SlotTabs<FacePart>(
      value: _part,
      tabs: [
        for (final p in FacePart.values)
          SlotTab(p, partNames[p]!, icon: _icons[p], key: Key('tab ${p.name}')),
      ],
      onChanged: (p) {
        account.rememberTab('face', p.name);
        setState(() => _part = p);
        if (_grid.hasClients) _grid.jumpTo(0);
      },
    );
    // (A local: the grid easing out still draws the part it was built for.)
    final part = _part;
    final options = Swap(
      child: LayoutBuilder(
        key: ValueKey(part),
        builder: (context, box) {
          final cols = max(4, (box.maxWidth / 92).floor());
          final size = (box.maxWidth - 8 * (cols - 1)) / cols;
          return Wrap(
            key: Key('grid ${part.name}'),
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final v in Shop.valuesOf(part)) _option(account, face, ShopItem.face(part, v), size),
            ],
          );
        },
      ),
    );
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) {
            if (isLandscape(box.biggest)) {
              final side = gutter(box.maxWidth, SplitPage.maxTwo);
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(side, 16, 10, 16),
                      child: Column(
                        children: [
                          header,
                          const SizedBox(height: 14),
                          _stage(account, face, (box.maxHeight - 200).clamp(110, 260)),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        Padding(padding: EdgeInsets.fromLTRB(10, 16, side, 8), child: parts),
                        Expanded(
                          child: ListView(
                            controller: _grid,
                            padding: EdgeInsets.fromLTRB(10, 6, side, 16),
                            children: [options],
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
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(side, 16, side, 8),
                  child: Column(
                    children: [
                      header,
                      const SizedBox(height: 12),
                      _stage(account, face, box.maxHeight < 700 ? 116 : 164),
                      const SizedBox(height: 8),
                      parts,
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    controller: _grid,
                    padding: EdgeInsets.fromLTRB(side, 6, side, 16),
                    children: [options],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// The face on its stage, and under it what's being tried on.
  Widget _stage(Account account, Avatar face, double size) {
    final toBuy = _look.toBuy(account);
    final total = priceOf(toBuy), short = total - account.balance;
    return ToonBox(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          SizedBox(
            height: size + 28,
            width: double.infinity,
            child: FeltSwatch(
              felt: account.felt,
              radius: 20,
              child: Center(
                child: FaceFrame(avatar: face, size: size * 0.86),
              ),
            ),
          ),
          const SizedBox(height: 10),
          TextCap(
            max: 1.1,
            child: SizedBox(
              height: 46,
              child: toBuy.isEmpty
                  ? Center(
                      child: OneLine(
                        Desktop.words('Tap a part to wear it. Priced ones, try on first.'),
                        style: Toon.text(15, weight: FontWeight.w600, color: Toon.muted),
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
                                child: OneLine(
                                  toBuy.map((i) => i.name).join(', '),
                                  style: Toon.text(17, weight: FontWeight.w700),
                                ),
                              ),
                              Text(
                                'Trying on · ${account.money(total)}',
                                maxLines: 1,
                                style: Toon.text(14, weight: FontWeight.w600, color: Toon.muted),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        ToonButton(
                          key: const Key('buy look'),
                          color: Toon.green,
                          onPressed: short > 0 ? null : () => _buy(account),
                          child: Text(
                            short > 0
                                ? 'Need ${account.money(short)} more'
                                : toBuy.length == 1
                                ? 'Buy'
                                : 'Buy all ${toBuy.length}',
                            style: Toon.text(short > 0 ? 14 : 17, weight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _option(Account account, Avatar face, ShopItem item, double size) {
    final part = item.part!, v = item.value!;
    final on = face.partValue(part) == v;
    final locked = !account.owns(item);
    return GestureDetector(
      key: Key('pick ${part.name} ${v.name}'),
      onTap: () => _tap(account, item),
      child: AnimatedContainer(
        duration: Motion.of(Motion.normal),
        curve: Motion.ease,
        width: size,
        height: size,
        padding: const EdgeInsets.all(4),
        transform: Matrix4.translationValues(0, on ? 3 : 0, 0),
        decoration: Toon.box(on ? Toon.yellow : Toon.card, radius: 14, shadow: on ? 0 : 3),
        child: Semantics(
          button: true,
          selected: on,
          label: locked ? '${item.name}, ${account.money(item.price)}' : item.name,
          child: ExcludeSemantics(
            child: Stack(
              alignment: Alignment.center,
              children: [
                Padding(
                  padding: EdgeInsets.only(bottom: locked ? 11 : 0),
                  child: PartArt(on: face, part: part, value: v, size: size - (locked ? 23 : 12)),
                ),
                if (locked)
                  Positioned(
                    bottom: 0,
                    height: 18,
                    child: PriceTag(text: chips(item.price), icon: Icons.lock_rounded, size: 11),
                  ),
                if (v.name == 'none')
                  Positioned(
                    bottom: 0,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      decoration: Toon.box(Toon.paper, radius: 7, shadow: 0),
                      child: Text('None', style: Toon.text(11)),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    ).clickable;
  }

  static const _icons = {
    FacePart.color: Icons.palette_rounded,
    FacePart.shape: Icons.circle_outlined,
    FacePart.eyes: Icons.visibility_rounded,
    FacePart.nose: Icons.water_drop_rounded,
    FacePart.mouth: Icons.mood_rounded,
    FacePart.hat: Icons.checkroom_rounded,
    FacePart.extra: Icons.auto_awesome_rounded,
  };
}
