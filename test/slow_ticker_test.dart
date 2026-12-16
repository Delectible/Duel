import 'package:duel/core/theme/slow_ticker.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

class _Loop extends StatefulWidget {
  const _Loop({required this.ticks});
  final List<Duration> ticks;
  @override
  State<_Loop> createState() => _LoopState();
}

class _LoopState extends State<_Loop> with SlowTickerProviderStateMixin {
  late final AnimationController _spin =
      AnimationController(vsync: this, duration: const Duration(seconds: 1))
        ..addListener(() => widget.ticks.add(_spin.lastElapsedDuration ?? Duration.zero))
        ..repeat();

  @override
  void initState() {
    super.initState();
    _spin;
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}

void main() {
  testWidgets('a slow loop ticks about 30 times a second, not every frame', (tester) async {
    final ticks = <Duration>[];
    await tester.pumpWidget(_Loop(ticks: ticks));
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 1000 ~/ 60));
    }
    expect(ticks.length, inInclusiveRange(25, 35));
    await tester.pumpWidget(const SizedBox());
    expect(tester.binding.transientCallbackCount, 0);
  });
}
