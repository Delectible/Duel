// Contact sheets for the game icons (the home tiles' pictures): the
// current set and the three explored directions, each on its real tile at
// grid size and at the small sizes, light and dark.
//
// Not a `_test.dart` file, so CI doesn't run it. To draw the sheets:
//   SHOTS=<dir> flutter test -j 1 test/icon_explore/sheets.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:duel/core/theme/toon.dart';
import 'package:duel/games/catalog.dart';
import 'package:duel/games/tile_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'dir_a.dart' as a;
import 'dir_b.dart' as b;
import 'dir_c.dart' as c;

/// One icon on a sheet: what the tile says and how it's drawn.
class Entry {
  const Entry(this.name, this.sub, this.color, this.art, {this.lounge = false, this.short});

  final String name, sub;
  final Color color;
  final Widget Function() art;

  /// The Poker Lounge's own tile (night blue, a felt panel with a gold line).
  final bool lounge;
  final String? short;
}

const _navy = Color(0xFF14213D), _gold = Color(0xFFF2C14E);

Entry _of(String id, Widget Function() art) {
  final g = games.firstWhere((g) => g.id == id);
  return id == 'holdem'
      ? Entry('Poker Lounge', "Hold'em, every way", g.color, art, lounge: true, short: "Hold'em")
      : Entry(g.name, g.playersLabel, g.color, art);
}

/// Home's tile, as `GameTile` and `_LoungeTile` build it.
Widget tile(Entry e, {double w = 183, double h = 223}) {
  final panel = Container(
    decoration: e.lounge
        ? BoxDecoration(
            color: Toon.green,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _gold, width: 2),
          )
        : BoxDecoration(color: Toon.paper.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(12)),
    child: Padding(
      padding: const EdgeInsets.all(10),
      child: FittedBox(child: e.art()),
    ),
  );
  return SizedBox(
    width: w,
    height: h,
    child: ToonBox(
      color: e.lounge ? _navy : e.color,
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: panel),
          const SizedBox(height: 8),
          Text(
            e.name,
            style: Toon.text(17, weight: FontWeight.w700, color: e.lounge ? _gold : null),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          Text(
            e.sub,
            style: Toon.text(13, weight: FontWeight.w500, color: e.lounge ? const Color(0xFFF7F1E3) : null),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    ),
  );
}

/// "Jump back in"'s chip.
Widget chip(Entry e) => Container(
  margin: const EdgeInsets.only(bottom: 4),
  padding: const EdgeInsets.fromLTRB(5, 5, 12, 5),
  decoration: Toon.box(Toon.card, radius: 14),
  child: Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 40,
        height: 32,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          color: e.color,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: Toon.ink, width: 2),
        ),
        child: FittedBox(child: e.art()),
      ),
      const SizedBox(width: 8),
      Text(e.short ?? e.name, style: Toon.text(15, color: Toon.fg)),
    ],
  ),
);

/// The party's game card's picture.
Widget thumb(Entry e) => Container(
  width: 52,
  height: 52,
  padding: const EdgeInsets.all(6),
  decoration: Toon.box(e.color, radius: 12, shadow: 2),
  child: FittedBox(child: e.art()),
);

/// The picture alone at [scale], on the tile's panel tint.
Widget bare(Entry e, double scale) => Container(
  padding: EdgeInsets.all(6 * scale),
  decoration: BoxDecoration(
    color: e.lounge ? Toon.green : Color.alphaBlend(Toon.paper.withValues(alpha: 0.55), e.color),
    borderRadius: BorderRadius.circular(8),
  ),
  child: SizedBox(
    width: 84 * scale,
    height: 64 * scale,
    child: FittedBox(child: e.art()),
  ),
);

Widget _label(String s) => Padding(
  padding: const EdgeInsets.only(top: 14, bottom: 6),
  child: Text(
    s,
    style: Toon.text(12, weight: FontWeight.w600, color: Toon.muted),
  ),
);

/// One mode's half of a sheet.
Widget block(String title, List<Entry> entries, {required bool zoom}) => Container(
  color: Toon.paper,
  padding: const EdgeInsets.all(16),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        '$title · ${Toon.dark ? 'dark' : 'light'}',
        style: Toon.text(18, weight: FontWeight.w700, color: Toon.fg),
      ),
      _label('Home grid (phone, 183 wide)'),
      Wrap(spacing: 14, runSpacing: 14, children: [for (final e in entries) tile(e)]),
      _label('Home grid on its side / desktop (150 square)'),
      Wrap(spacing: 14, runSpacing: 14, children: [for (final e in entries) tile(e, w: 150, h: 150)]),
      _label('Jump back in · the party card · the picture at 1x and at 28 tall'),
      Wrap(
        spacing: 10,
        runSpacing: 10,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final e in entries) chip(e),
          for (final e in entries) thumb(e),
          for (final e in entries) bare(e, 1),
          for (final e in entries) bare(e, 28 / 64),
        ],
      ),
      if (zoom) ...[
        _label('3x'),
        Wrap(spacing: 10, runSpacing: 10, children: [for (final e in entries) bare(e, 3)]),
      ],
    ],
  ),
);

Future<ui.Image> _capture(WidgetTester tester, Widget child, double width, double dpr) async {
  final key = GlobalKey();
  tester.view.physicalSize = Size(width, 4000) * dpr;
  tester.view.devicePixelRatio = dpr;
  await tester.pumpWidget(
    MaterialApp(
      key: UniqueKey(),
      debugShowCheckedModeBanner: false,
      theme: Toon.theme(),
      home: Material(
        color: Toon.paper,
        child: Align(
          alignment: Alignment.topLeft,
          child: RepaintBoundary(
            key: key,
            child: SizedBox(width: width, child: child),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  return (await tester.runAsync(() => boundary.toImage(pixelRatio: dpr)))!;
}

/// Light above dark, saved as `$SHOTS/[name].png`.
Future<void> sheet(
  WidgetTester tester,
  String name,
  String title,
  List<Entry> entries, {
  double width = 820,
  double? scale,
  bool zoom = true,
}) async {
  final dir = Platform.environment['SHOTS'];
  // DPR=1 for a desktop's pixels (phones are about 3).
  final dpr = scale ?? double.parse(Platform.environment['DPR'] ?? '3');
  addTearDown(() => Toon.dark = false);
  addTearDown(tester.view.reset);
  final shots = <ui.Image>[];
  for (final dark in [false, true]) {
    Toon.dark = dark;
    shots.add(await _capture(tester, block(title, entries, zoom: zoom), width, dpr));
  }
  if (dir == null) return;
  final bytes = await tester.runAsync(() async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    var y = 0.0;
    for (final s in shots) {
      canvas.drawImage(s, Offset(0, y), Paint());
      y += s.height;
    }
    final all = await recorder.endRecording().toImage(shots.first.width, y.round());
    return (await all.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  });
  Directory(dir).createSync(recursive: true);
  File('$dir/$name.png').writeAsBytesSync(bytes!);
}

void main() {
  final only = Platform.environment['ONLY'];
  bool want(String n) => only == null || only.split(',').contains(n);

  if (want('current')) {
    testWidgets('the current four', (tester) async {
      await sheet(tester, 'current', 'Current', [
        _of('holdem', () => const HoldemArt()),
        _of('gofish', () => const FishArt()),
        _of('liars', () => const LiarsArt()),
        _of('blackjack', () => const BlackjackArt()),
      ]);
    });
  }

  if (want('all')) {
    testWidgets('the current family', (tester) async {
      await sheet(
        tester,
        'current_all',
        'Current family',
        [for (final g in games) _of(g.id, () => Builder(builder: g.art))],
        width: 1420,
        scale: 2,
        zoom: false,
      );
    });
  }

  for (final (name, title, arts) in [
    ('A', 'A · Table folk', a.icons),
    ('B', 'B · Die-cut emblems', b.icons),
    ('C', 'C · Little stages', c.icons),
  ]) {
    if (!want(name)) continue;
    testWidgets('direction $name', (tester) async {
      await sheet(tester, name, title, [
        for (final (i, id) in ['holdem', 'gofish', 'liars', 'blackjack'].indexed) _of(id, arts[i]),
      ]);
    });
  }
}
