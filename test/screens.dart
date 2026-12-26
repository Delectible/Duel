import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:duel/games/catalog.dart';
import 'package:flutter_test/flutter_test.dart';

/// Phone sizes the screen tests run at (logical px), upright and on their
/// side (landscape).
const phones = {
  'pixel9pro': Size(412, 915),
  'small': Size(360, 740),
  'pixel9pro_land': Size(915, 412),
  'small_land': Size(740, 360),
};

/// Desktop browser windows (logical px) for the browser build: laptops,
/// monitors, a tall half-screen window, an ultra-wide and a short wide one.
/// Kept apart from [phones] so the phone tests don't multiply.
const desktops = {
  'laptop_small': Size(1024, 640),
  'hd': Size(1280, 720),
  'short_wide': Size(1280, 600),
  'laptop': Size(1366, 768),
  'fullhd': Size(1920, 1080),
  'qhd': Size(2560, 1440),
  'half_tall': Size(960, 1080),
  'ultrawide': Size(2560, 1080),
};

/// A desktop window of [size] (shots at one pixel per logical px).
void useDesktop(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void usePhone(WidgetTester tester, Size size) {
  tester.view.physicalSize = size * 3;
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

/// With SHOTS=dir set, saves what's on screen as dir/[name].png (for
/// looking at layouts without a phone).
Future<void> shot(WidgetTester tester, String name) async {
  final dir = Platform.environment['SHOTS'];
  if (dir == null) return;
  final image = await captureImage(tester.element(find.byType(MaterialApp)));
  final bytes = await tester.runAsync(() => image.toByteData(format: ui.ImageByteFormat.png));
  Directory(dir).createSync(recursive: true);
  File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
}

/// Scrolls the page to [f] (its rows are only built near the screen) and
/// brings it fully into view. [by] < 0: it's further up.
Future<void> reveal(WidgetTester tester, Finder f, {double by = 200}) async {
  if (f.evaluate().isEmpty) {
    await tester.scrollUntilVisible(f, by, scrollable: find.byType(Scrollable).first);
  }
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
}

/// Taps a card in a fanned hand where a player would: its left edge (the
/// next card covers the rest).
Future<void> tapCard(WidgetTester tester, Finder card) =>
    tester.tapAt(tester.getTopLeft(card.first) + const Offset(10, 26));

/// Opens [game]'s preview from home: from its tile, or (Hold'em) through
/// the Poker Lounge (in Friend mode its tile opens the preview). [settle] waits for the screen (default pumpAndSettle).
Future<void> openFromHome(
  WidgetTester tester,
  String gameId,
  String name, [
  Future<void> Function()? settle,
]) async {
  final wait = settle ?? () => tester.pumpAndSettle();
  // Tabletop's games open from the Tabletop screen.
  if (games.any((g) => g.id == gameId && g.tabletop)) {
    await tester.tap(find.byKey(const Key('tabletop')));
    await wait();
  }
  // (Its tile's name, not "Jump back in"'s.)
  final tile = gameId == 'holdem'
      ? find.byKey(const Key('poker lounge'))
      : find.byKey(Key('continue $gameId')).evaluate().isEmpty
      ? find.text(name)
      : find.byKey(ValueKey('tile $gameId'));
  // Home's tiles ease up into place on the first show: scroll to where
  // they end up, not to where they start.
  await wait();
  await tester.scrollUntilVisible(tile, 150, scrollable: find.byType(Scrollable).last);
  await wait();
  await tester.tap(tile);
  await wait();
  // With a party the lounge tile opens the Sit & Go's preview itself.
  if (gameId != 'holdem' || find.byKey(const Key('lounge sitgo')).evaluate().isEmpty) return;
  await tester.ensureVisible(find.byKey(const Key('lounge sitgo')));
  await wait();
  await tester.tap(find.byKey(const Key('lounge sitgo')));
  await wait();
}

/// Cash tables: picks the first open seat, if the seat sheet is up.
Future<void> pickSeat(WidgetTester tester, [Future<void> Function()? settle]) async {
  final seats = find.byWidgetPredicate(
    (w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('pick seat '),
  );
  if (seats.evaluate().isEmpty) return;
  await tester.tap(seats.first);
  await (settle ?? () => tester.pumpAndSettle())();
}
