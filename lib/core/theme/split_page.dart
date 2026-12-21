import 'package:flutter/material.dart';

import 'desktop.dart';

export 'desktop.dart' show MaxWidth, formMax, gutter, roomy;

/// Whether [size] is a phone on its side (wide enough for two columns).
bool isLandscape(Size size) => size.width > size.height * 1.15 && size.width >= 600;

/// A scrolling page: one column upright ([left], [right], then [after]),
/// two side by side in landscape ([left] + [after] | [right]), each
/// scrolling on its own.
class SplitPage extends StatelessWidget {
  const SplitPage({super.key, required this.left, required this.right, this.after = const []});

  final List<Widget> left;
  final List<Widget> right;
  final List<Widget> after;

  /// Big windows: one column at most this wide, two at most [maxTwo].
  static const maxOne = 720.0, maxTwo = 1160.0;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: LayoutBuilder(
      builder: (context, box) {
        // The lists fill the window (scrolling anywhere); their padding
        // centres the content in a big one.
        if (!isLandscape(box.biggest)) {
          final side = gutter(box.maxWidth, maxOne);
          return ListView(
            padding: EdgeInsets.fromLTRB(side, 16, side, 16),
            children: [...left, ...right, ...after],
          );
        }
        final side = gutter(box.maxWidth, maxTwo);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: ListView(padding: EdgeInsets.fromLTRB(side, 16, 10, 16), children: [...left, ...after]),
            ),
            Expanded(
              child: ListView(padding: EdgeInsets.fromLTRB(10, 16, side, 16), children: right),
            ),
          ],
        );
      },
    ),
  );
}
