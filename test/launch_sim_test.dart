import 'dart:math';

import 'package:duel/core/startup/launch_sim.dart';
import 'package:flutter_test/flutter_test.dart';

/// The launch animation's physics, looked at the way a supervisor would:
/// step by step (240 a second), every moving thing's position, speed and
/// acceleration.
void main() {
  const dt = LaunchSim.dt;

  /// Everything that moves, by name.
  Map<String, double> read(LaunchSim s) => {
    'ghost height': s.ghostHeight,
    'ghost squash': s.ghostSquash,
    'ghost lean': s.ghostLean,
    'ghost split': s.ghostSplit,
    'eye aside': s.eyeAside,
    'eye down': s.eyeDown,
    'eye open': s.eyeOpen,
    for (var i = 0; i < LaunchSim.cards; i++) ...{
      'card $i angle': s.cardAngle(i),
      'card $i radius': s.cardRadius(i),
    },
    for (var j = 0; j < LaunchSim.letters; j++) ...{
      'letter $j grown': s.letterGrown(j),
      'letter $j height': s.letterHeight(j),
      'letter $j aside': s.letterAside(j),
      'letter $j turn': s.letterTurn(j),
      'letter $j squash': s.letterSquash(j),
    },
    'line grown': s.lineGrown,
    'lift': s.lift,
  };

  /// The whole run, a row a step, until the curtain has gone.
  (LaunchSim, List<Map<String, double>>) run(LaunchCut cut, {double? exitAt}) {
    final sim = LaunchSim(cut)..exitAt = exitAt ?? cut.length;
    final rows = <Map<String, double>>[];
    for (var n = 0; n < 240 * 12; n++) {
      sim.advanceTo(n * dt);
      if (sim.done) break;
      rows.add(read(sim));
    }
    expect(sim.done, isTrue, reason: 'the curtain goes');
    return (sim, rows);
  }

  /// The fastest anything may go (units/s) and the hardest it may be pushed
  /// between contacts (units/s²). Generous over what the cuts do, far under
  /// what a jump from one curve to another looks like at this step: the old
  /// animation's two were 330,000 and 470,000 px/s² here.
  double speedLimit(String name) => switch (name) {
    'ghost height' => 7000,
    'lift' => 5200,
    'ghost squash' => 28,
    'ghost lean' => 5,
    'ghost split' => 80,
    'eye open' => 30,
    _ when name.startsWith('eye') => 400,
    _ when name.endsWith('angle') => 24,
    _ when name.endsWith('radius') => 1500,
    _ when name.endsWith('grown') => 20,
    _ when name.endsWith('height') => 340,
    _ when name.endsWith('aside') => 40,
    _ when name.endsWith('turn') => 2.2,
    _ => 4,
  };
  double pushLimit(String name) => switch (name) {
    'ghost height' => 24000,
    'lift' => 16000,
    'ghost squash' => 700,
    'ghost lean' => 190,
    'ghost split' => 6200,
    'eye open' => 4200,
    _ when name.startsWith('eye') => 36000,
    _ when name.endsWith('angle') => 850,
    _ when name.endsWith('radius') => 54000,
    _ when name.endsWith('grown') => 1450,
    _ when name.endsWith('height') => 3100,
    _ when name.endsWith('aside') => 1600,
    _ when name.endsWith('turn') => 150,
    _ => 360,
  };

  for (final cut in LaunchCut.values) {
    group(cut.name, () {
      test('nothing teleports, and no speed changes at once but at a contact', () {
        final (sim, rows) = run(cut);
        // The steps where something touched something: his landings (which
        // shake everything he carries and throw the letters up, each a
        // beat after the last) and each letter's own.
        final touched = <int>{};
        for (final c in sim.contacts) {
          final n = (c.time / dt).round();
          touched.addAll([n, n + 1, n + 2]);
        }
        for (var j = 0; j < LaunchSim.letters; j++) {
          final born = rows.indexWhere((r) => r['letter $j grown']! > 0);
          touched.addAll([born - 1, born, born + 1]);
        }
        for (var n = 2; n < rows.length; n++) {
          for (final name in rows[n].keys) {
            final now = rows[n][name]!, last = rows[n - 1][name]!, before = rows[n - 2][name]!;
            final at = '$name at ${(n * dt).toStringAsFixed(3)} s';
            expect(((now - last) / dt).abs(), lessThan(speedLimit(name)), reason: 'speed of $at');
            if (touched.contains(n)) continue;
            expect(
              ((now - 2 * last + before) / (dt * dt)).abs(),
              lessThan(pushLimit(name)),
              reason: 'push on $at',
            );
          }
        }
      });

      test('he bounces as a soft body does: each one lower, by the same share', () {
        final (sim, rows) = run(cut);
        final landings = [
          for (final c in sim.contacts)
            if (c.what == 'ghost') c,
        ];
        // The whole cut's jump has a bounce in it; the short one's hop
        // hasn't the speed.
        expect(landings.length, cut == LaunchCut.full ? 2 : 1);
        // How high he got before each landing.
        final tops = <double>[];
        var from = 0;
        for (final c in landings) {
          final n = (c.time / dt).round();
          tops.add(rows.sublist(from, n + 1).map((r) => r['ghost height']!).reduce(max));
          from = n + 1;
        }
        for (var i = 1; i < tops.length; i++) {
          expect(tops[i], lessThan(tops[i - 1] * 0.25), reason: 'bounce $i: $tops');
          // Restitution: he leaves at a fixed share of the speed he came in at.
          expect(landings[i].speed / landings[i - 1].speed, closeTo(LaunchSim.bounce, 0.02));
        }
        // After the last one he stays down until the hand-off.
        final last = (landings.last.time / dt).round();
        final leaves = (cut.length / dt).floor();
        for (var n = last + 2; n < leaves; n++) {
          expect(rows[n]['ghost height'], 0, reason: 'down at ${n * dt}');
        }
      });

      test('the letters hop, each bounce lower, and end exactly in place', () {
        final (sim, rows) = run(cut);
        for (var j = 0; j < LaunchSim.letters; j++) {
          final hits = [
            for (final c in sim.contacts)
              if (c.what == 'letter $j') c,
          ];
          expect(hits.length, greaterThanOrEqualTo(2), reason: 'letter $j bounces');
          for (var i = 1; i < hits.length; i++) {
            expect(hits[i].speed, lessThan(hits[i - 1].speed * 0.5));
          }
          final end = rows.last;
          expect(end['letter $j height'], 0);
          expect(end['letter $j aside']!.abs(), lessThan(1e-6), reason: 'slid to its place');
          expect(end['letter $j turn']!.abs(), lessThan(0.01));
          expect(end['letter $j grown'], closeTo(1, 0.01));
          // The ground takes its slide: it never slides back.
          final slide = [for (final r in rows) r['letter $j aside']!];
          for (var n = 1; n < slide.length; n++) {
            expect(slide[n].abs(), lessThanOrEqualTo(slide[n - 1].abs() + 1e-9));
          }
        }
      });

      test('nothing starts or lands on the same frame as something else', () {
        final (sim, rows) = run(cut);
        const frame = 1 / 60;
        // Landings: his, and each letter's first.
        final seen = <String>{};
        final landings = [
          for (final c in sim.contacts)
            if (c.what == 'ghost' || seen.add(c.what)) c.time,
        ]..sort();
        for (var i = 1; i < landings.length; i++) {
          expect(landings[i] - landings[i - 1], greaterThan(frame), reason: 'landings $landings');
        }
        // Starts: each letter thrown, each card arriving at its place.
        final thrown = [
          for (var j = 0; j < LaunchSim.letters; j++) rows.indexWhere((r) => r['letter $j grown']! > 0) * dt,
        ];
        final arrived = [
          for (var i = 0; i < LaunchSim.cards; i++)
            rows.indexWhere((r) => (r['card $i angle']! - LaunchSim.fanAngle(i)).abs() < 0.05) * dt,
        ]..sort();
        for (final times in [thrown, arrived]) {
          for (var i = 1; i < times.length; i++) {
            expect(times[i] - times[i - 1], greaterThan(frame), reason: '$times');
          }
        }
      });

      test('a duck before each jump; a stretch going up; a squash on landing', () {
        final (sim, rows) = run(cut);
        final squash = [for (final r in rows) r['ghost squash']!];
        final height = [for (final r in rows) r['ghost height']!];
        // Each time he leaves the ground he was squashed down just before:
        // ducking to jump, pressed in by a landing, ducking to take off.
        var jumps = 0;
        for (var n = 12; n < rows.length; n++) {
          final rested = height.sublist(n - 12, n).every((h) => h == 0);
          if (!rested || height[n] == 0) continue;
          jumps++;
          final low = squash.sublist(max(0, n - 30), n).reduce(min);
          expect(low, lessThan(-0.15), reason: 'ducked before ${n * dt}');
        }
        expect(jumps, cut == LaunchCut.full ? 3 : 2, reason: 'the jump, (its bounce,) the take-off');
        final landed = (sim.contacts.first.time / dt).round();
        expect(
          squash.sublist(landed - 36, landed).reduce(max),
          greaterThan(0.12),
          reason: 'stretched falling',
        );
        // (As hard as he landed.)
        final pressed = squash.sublist(landed, landed + 30).reduce(min);
        expect(pressed, lessThan(cut == LaunchCut.full ? -0.2 : -0.12), reason: 'squashed landing');
        expect(pressed, greaterThan(-0.36), reason: 'but not flat');
      });

      test('the final picture holds still before the hand-off, and the cut keeps its length', () {
        final (sim, rows) = run(cut);
        final leaves = (cut.length / dt).floor();
        // The curtain doesn't move before the cut has played.
        expect(rows[leaves]['lift'], 0);
        expect(sim.time, greaterThan(cut.length + 0.3));
        expect(sim.time, lessThan(cut.length + 0.6), reason: 'the hand-off is quick');
        // The fan is open before the curtain moves.
        final then = rows[leaves];
        final lifts = rows.firstWhere((r) => r['lift']! > 0);
        for (var i = 0; i < LaunchSim.cards; i++) {
          expect(lifts['card $i angle'], closeTo(LaunchSim.fanAngle(i), 0.04));
          expect(lifts['card $i radius'], closeTo(LaunchSim.fanRadius, 6));
        }
        if (cut == LaunchCut.full) {
          // A quarter of a second where nothing more than breathes.
          for (var n = leaves - 60; n < leaves; n++) {
            for (final name in rows[n].keys) {
              // (His split shimmers all the while, as the icon's seems to,
              // and he blinks.)
              if (name == 'ghost split' || name.startsWith('eye')) continue;
              final speed = ((rows[n][name]! - rows[n - 1][name]!) / dt).abs();
              expect(speed, lessThan(speedLimit(name) * 0.02), reason: '$name at ${n * dt}');
            }
          }
          expect(then['line grown'], closeTo(1, 0.02));
        }
        // And the word is up, every letter landed.
        for (var j = 0; j < LaunchSim.letters; j++) {
          expect(lifts['letter $j grown'], greaterThan(0.9), reason: 'letter $j is up');
          expect(lifts['letter $j height'], lessThan(1.5), reason: 'letter $j is down');
        }
      });

      test('it all stays on the stage until the hand-off', () {
        final (_, rows) = run(cut);
        final leaves = (cut.length / dt).floor();
        for (var n = 0; n < leaves; n++) {
          final r = rows[n];
          final tall = exp(r['ghost squash']!);
          // His head, and the highest corner of any card (half its
          // diagonal past its middle), above the middle of the screen.
          var top = r['ghost height']! + 128 * tall - LaunchSim.ground;
          var side = 56 / tall;
          for (var i = 0; i < LaunchSim.cards; i++) {
            final a = r['ghost lean']! + r['card $i angle']!;
            final mid = r['ghost height']! + LaunchSim.pivot * tall + cos(a) * r['card $i radius']!;
            top = max(top, mid + 49 - LaunchSim.ground);
            side = max(side, (sin(a) * r['card $i radius']!).abs() + 49);
          }
          expect(top, lessThan(LaunchSim.headroom), reason: 'height at ${n * dt}');
          expect(side, lessThan(LaunchSim.elbowRoom), reason: 'width at ${n * dt}');
        }
      });

      test('the same at 60, 90 and 120 frames a second, and with frames dropped', () {
        List<double> at(LaunchSim s, double t) => (s..advanceTo(t), read(s).values.toList()).$2;
        final straight = LaunchSim(cut)..exitAt = cut.length;
        final sixty = LaunchSim(cut)..exitAt = cut.length;
        final ninety = LaunchSim(cut)..exitAt = cut.length;
        final fast = LaunchSim(cut)..exitAt = cut.length;
        final rough = LaunchSim(cut)..exitAt = cut.length;
        final dice = Random(7);
        var roughAt = 0.0;
        for (var f = 1; f < 60 * (cut.length + 0.3); f++) {
          final t = f / 60;
          // Straight there, never having shown a frame before.
          final want = at(LaunchSim(cut)..exitAt = cut.length, t);
          expect(at(sixty, t), want);
          at(fast, t - 1 / 120);
          expect(at(fast, t), want);
          at(ninety, t - 2 / 180);
          at(ninety, t - 1 / 180);
          expect(at(ninety, t), want);
          // Uneven frames, now and then a long stall.
          while (roughAt < t - 0.012) {
            roughAt += 0.004 + dice.nextDouble() * (dice.nextInt(12) == 0 ? 0.3 : 0.02);
            if (roughAt < t) at(rough, roughAt);
          }
          expect(at(rough, t), want);
          expect(at(straight, t), want);
        }
      });

      test('held up by start-up: alive but calm, then away without a cut', () {
        // Start-up takes 4 s: he waits, breathing; the fan sways.
        final (sim, rows) = run(cut, exitAt: 4.0);
        final waiting = rows.sublist((2.6 / dt).round(), (4.0 / dt).round());
        final breath = [for (final r in waiting) r['ghost squash']!];
        expect(breath.reduce(max) - breath.reduce(min), inInclusiveRange(0.02, 0.06));
        final sway = [for (final r in waiting) r['card 4 angle']!];
        expect(sway.reduce(max) - sway.reduce(min), inInclusiveRange(0.01, 0.08));
        for (final r in waiting) {
          expect(r['ghost height'], 0);
          expect(r['lift'], 0);
        }
        expect(sim.time, inInclusiveRange(4.3, 4.6));
        // Whenever it comes (any step of a second and a half, in the air or
        // not), the hand-off is as smooth as the rest.
        for (var k = 0; k < 40; k++) {
          final exitAt = cut.length + k * 0.037;
          final (sim, rows) = run(cut, exitAt: exitAt);
          final touched = {
            for (final c in sim.contacts) ...[
              (c.time / dt).round(),
              (c.time / dt).round() + 1,
              (c.time / dt).round() + 2,
            ],
          };
          for (var n = (exitAt / dt).floor(); n < rows.length; n++) {
            if (touched.contains(n)) continue;
            for (final name in ['ghost height', 'lift', 'ghost squash']) {
              final push = (rows[n][name]! - 2 * rows[n - 1][name]! + rows[n - 2][name]!) / (dt * dt);
              expect(push.abs(), lessThan(pushLimit(name)), reason: '$name at ${n * dt}, leaving at $exitAt');
            }
          }
          expect(sim.time - exitAt, inInclusiveRange(0.3, 0.75));
        }
      });
    });
  }

  test('the whole cut plays about two and a half seconds, the short one about one', () {
    expect(run(LaunchCut.full).$1.time, inInclusiveRange(2.2, 2.8));
    expect(run(LaunchCut.short).$1.time, inInclusiveRange(0.8, 1.15));
  });

  test('his shadow tightens and darkens as he comes down', () {
    final sim = LaunchSim(LaunchCut.full);
    var lastHeight = 0.0, lastDark = 0.0;
    var falling = 0;
    final widths = <double>[];
    for (var n = 0; n < 240 * 2; n++) {
      sim.advanceTo(n * dt);
      // Falling, clear of the launch's stretch and the landing's squash.
      if (sim.ghostHeight < lastHeight && sim.ghostHeight > 20 && sim.contacts.isEmpty) {
        falling++;
        expect(sim.shadowDark, greaterThan(lastDark));
        widths.add(sim.shadowWidth);
      }
      (lastHeight, lastDark) = (sim.ghostHeight, sim.shadowDark);
    }
    expect(falling, greaterThan(50));
    expect(widths.last, lessThan(widths.first * 0.75), reason: 'tighter');
    expect(sim.shadowDark, 1, reason: 'darkest on the ground');
  });
}
