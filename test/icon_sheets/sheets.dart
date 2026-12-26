// Contact sheets for the game icons (`lib/games/tile_art.dart`) and the
// Tabletop tools' (`lib/features/tabletop/tool_art.dart`): the whole family
// on its real tiles at grid size and at the small sizes, light and dark,
// and home and Tabletop themselves on a phone and a desktop.
//
// Not a `_test.dart` file, so CI doesn't run it. To draw the sheets:
//   SHOTS=<dir> flutter test -j 1 test/icon_sheets/sheets.dart
// ONLY=family,zoom,home,tools picks sheets; IDS=gofish,bs picks games;
// DPR=1 draws a desktop's pixels (phones are about 3).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:duel/core/account/account.dart';
import 'package:duel/core/session/play_setup.dart';
import 'package:duel/core/theme/desktop.dart';
import 'package:duel/core/theme/toon.dart';
import 'package:duel/features/home/home_screen.dart';
import 'package:duel/features/tabletop/helpers.dart';
import 'package:duel/features/tabletop/tabletop_screen.dart';
import 'package:duel/games/art_kit.dart';
import 'package:duel/games/catalog.dart';
import 'package:duel/games/tile_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// One icon on a sheet: what the tile says and how it's drawn.
class Entry {
  const Entry(this.id, this.name, this.sub, this.color, this.art, {this.lounge = false, this.short});

  final String id, name, sub;
  final Color color;
  final Widget Function() art;

  /// The Poker Lounge's own tile (night blue, a felt panel with a gold line).
  final bool lounge;
  final String? short;
}

const _navy = Color(0xFF14213D), _gold = Color(0xFFF2C14E);

/// The lounge's tile, then every game (home's and the party's).
List<Entry> family() {
  final ids = Platform.environment['IDS']?.split(',');
  return [
    Entry(
      'lounge',
      'Poker Lounge',
      "Hold'em and five-card draw",
      Toon.green,
      () => const LoungeArt(),
      lounge: true,
    ),
    for (final g in [...games, ...partyGames])
      Entry(
        g.id,
        g.name,
        g.playersLabel,
        g.color,
        () => Builder(builder: g.art),
        short: g.id == 'holdem' ? 'Poker' : null,
      ),
  ].where((e) => ids == null || ids.contains(e.id)).toList();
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

/// The coin toss's face (`coin_toss.dart`): the picture on gold.
Widget coin(Entry e) => Container(
  width: 84,
  height: 84,
  decoration: BoxDecoration(
    color: const Color(0xFFFFC745),
    shape: BoxShape.circle,
    border: Border.all(color: Toon.ink.withValues(alpha: 0.5), width: 2),
  ),
  alignment: Alignment.center,
  child: SizedBox(height: 50, child: FittedBox(child: e.art())),
);

/// The picture alone at [scale], on the tile's panel tint.
Widget bare(Entry e, double scale) => Container(
  padding: EdgeInsets.all(6 * scale),
  decoration: BoxDecoration(
    color: e.lounge ? Toon.green : Color.alphaBlend(Toon.paper.withValues(alpha: 0.55), e.color),
    borderRadius: BorderRadius.circular(8),
  ),
  child: SizedBox(
    width: iconW * scale,
    height: iconH * scale,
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

Widget _page(String title, List<Widget> children) => Container(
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
      ...children,
    ],
  ),
);

Widget _wrap(Iterable<Widget> children, [double gap = 12]) => Wrap(
  spacing: gap,
  runSpacing: gap,
  crossAxisAlignment: WrapCrossAlignment.center,
  children: [...children],
);

/// The family at every size the app shows it.
Widget familyPage(String title, List<Entry> all) => _page(title, [
  _label('Home grid (phone, 183 wide)'),
  _wrap(all.map(tile), 14),
  _label('Home grid on its side (150 square)'),
  _wrap(all.map((e) => tile(e, w: 150, h: 150)), 14),
  _label('Jump back in'),
  _wrap(all.map(chip), 10),
  _label('The party card · the coin toss · the picture 24 tall on its panel'),
  _wrap(all.map(thumb), 10),
  const SizedBox(height: 10),
  _wrap(all.map(coin), 10),
  const SizedBox(height: 10),
  _wrap(all.map((e) => bare(e, 24 / iconH)), 10),
]);

/// The pictures side by side on their panels, to judge them as a set.
Widget lineUp(String title, List<Entry> all, double scale) =>
    _page(title, [const SizedBox(height: 10), _wrap(all.map((e) => bare(e, scale)), 10)]);

/// The Tabletop tools as entries (their tile, as `_Tool` builds it, is a
/// game's with its one line).
List<Entry> tools() => [for (final h in helpers) Entry(h.id, h.title, h.line, h.color, h.art)];

/// The helper banner's strip: the picture straight on the tool's colour.
Widget banner(Entry e) => SizedBox(
  width: 330,
  child: ToonBox(
    color: e.color,
    padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
    child: Row(
      children: [
        SizedBox(height: 30, child: FittedBox(child: e.art())),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            '${e.name} is open for your party',
            style: Toon.text(15, weight: FontWeight.w700, color: Toon.on(e.color)),
          ),
        ),
      ],
    ),
  ),
);

Widget toolsPage(List<Entry> all) => _page('Tabletop tools', [
  _label('The grid (phone, 172 x 164)'),
  _wrap(all.map((e) => tile(e, w: 172, h: 164)), 12),
  _label('3x on the panel'),
  _wrap(all.map((e) => bare(e, 3)), 10),
  _label('The helper banner'),
  _wrap(all.map(banner), 10),
  _label('"Only the host opens helpers" (52 tall on paper) · 24 tall on the panel · 24 tall on the colour'),
  _wrap(all.map((e) => SizedBox(height: 52, child: FittedBox(child: e.art()))), 14),
  const SizedBox(height: 10),
  _wrap(all.map((e) => bare(e, 24 / iconH)), 10),
  const SizedBox(height: 10),
  _wrap(all.map(thumb), 10),
]);

Future<ui.Image> _capture(WidgetTester tester, Widget child, double width, double dpr) async {
  final key = GlobalKey();
  tester.view.physicalSize = Size(width, 5000) * dpr;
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

/// [pages] one above the other (each built light, then dark), saved as
/// `$SHOTS/[name].png`.
Future<void> sheet(
  WidgetTester tester,
  String name,
  List<Widget Function()> pages, {
  double width = 1420,
  double? scale,
}) async {
  final dir = Platform.environment['SHOTS'];
  final dpr = scale ?? double.parse(Platform.environment['DPR'] ?? '2');
  addTearDown(() => Toon.dark = false);
  addTearDown(tester.view.reset);
  final shots = <ui.Image>[];
  for (final page in pages) {
    for (final dark in [false, true]) {
      Toon.dark = dark;
      shots.add(await _capture(tester, page(), width, dpr));
    }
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

/// Home as the app shows it (as `desktop_test.dart` wraps it), saved as
/// `$SHOTS/home_[name]_[look].png`.
Future<void> home(WidgetTester tester, String name, Size size, double dpr) async {
  final dir = Platform.environment['SHOTS'];
  addTearDown(() => Toon.dark = false);
  addTearDown(tester.view.reset);
  tester.view.physicalSize = size * dpr;
  tester.view.devicePixelRatio = dpr;
  for (final dark in [false, true]) {
    Toon.dark = dark;
    final account = Account();
    for (final id in ['gops', 'liars', 'holdem']) {
      account
        ..saveBotGame({'game': id, 'bots': 2, 'stake': 0, 'opponents': 2, 'difficulty': 'normal'})
        ..keepBotGame(id);
    }
    await tester.pumpWidget(
      AccountScope(
        key: UniqueKey(),
        account: account,
        child: PlaySetupScope(
          setup: PlaySetup()..botCount = 1,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: Toon.theme(),
            builder: (context, child) => Zoom.app(child: SnackWidth(child: child!)),
            home: const HomeScreen(),
          ),
        ),
      ),
    );
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    if (dir == null) continue;
    final image = await captureImage(tester.element(find.byType(MaterialApp)));
    final bytes = await tester.runAsync(() => image.toByteData(format: ui.ImageByteFormat.png));
    Directory(dir).createSync(recursive: true);
    File('$dir/home_${name}_${dark ? 'dark' : 'light'}.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  }
  await tester.pumpWidget(const SizedBox());
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// The Tabletop screen as the app shows it, saved as
/// `$SHOTS/tabletop_[name]_[look].png`.
Future<void> tabletop(WidgetTester tester, String name, Size size, double dpr) async {
  final dir = Platform.environment['SHOTS'];
  addTearDown(() => Toon.dark = false);
  addTearDown(tester.view.reset);
  tester.view.physicalSize = size * dpr;
  tester.view.devicePixelRatio = dpr;
  for (final dark in [false, true]) {
    Toon.dark = dark;
    await tester.pumpWidget(
      AccountScope(
        key: UniqueKey(),
        account: Account(),
        child: PlaySetupScope(
          setup: PlaySetup(),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: Toon.theme(),
            builder: (context, child) => Zoom.app(child: SnackWidth(child: child!)),
            home: const TabletopScreen(),
          ),
        ),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(tester.takeException(), isNull);
    if (dir == null) continue;
    final image = await captureImage(tester.element(find.byType(MaterialApp)));
    final bytes = await tester.runAsync(() => image.toByteData(format: ui.ImageByteFormat.png));
    Directory(dir).createSync(recursive: true);
    File(
      '$dir/tabletop_${name}_${dark ? 'dark' : 'light'}.png',
    ).writeAsBytesSync(bytes!.buffer.asUint8List());
  }
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  final only = Platform.environment['ONLY'];
  bool want(String n) => only == null || only.split(',').contains(n);

  if (want('family')) {
    testWidgets('the family, every size', (tester) async {
      await sheet(tester, 'family', [() => familyPage('The family', family())]);
    });
  }

  if (want('zoom')) {
    testWidgets('the family, side by side', (tester) async {
      await sheet(tester, 'lineup', [() => lineUp('Side by side', family(), 1.5)]);
      await sheet(tester, 'zoom', [() => lineUp('3x', family(), 3)], width: 1440);
    });
  }

  if (want('home')) {
    for (final (name, size, dpr) in [
      ('phone', const Size(412, 915), 3.0),
      ('phone_all', const Size(412, 2500), 2.0),
      ('phone_side', const Size(915, 412), 3.0),
      ('desktop', const Size(1366, 768), 1.0),
      ('desktop_all', const Size(1366, 1500), 1.0),
    ]) {
      testWidgets('home, $name', (tester) => home(tester, name, size, dpr));
    }
  }

  if (want('tools')) {
    testWidgets('the Tabletop tools, every size', (tester) async {
      await sheet(tester, 'tabletop', [() => toolsPage(tools())], width: 1500);
    });
    for (final (name, size, dpr) in [
      ('small', const Size(360, 740), 3.0),
      ('small_land', const Size(740, 360), 3.0),
      ('desktop', const Size(1366, 768), 1.0),
    ]) {
      testWidgets('Tabletop, $name', (tester) => tabletop(tester, name, size, dpr));
    }
  }
}
