import 'dart:math';
import 'dart:typed_data';

/// Which launch animation plays: the whole thing (the first launch of the
/// day, and the first ever), or its own short gesture (every other launch).
enum LaunchCut {
  /// Looks about, winds up, jumps; the fan flicks open at the top; he
  /// lands, "Duel" pops up, a line of table chatter; then the hand-off.
  full(2.2),

  /// A quick duck, a hop with the fan flicking open, the landing that
  /// pops "Duel" up, and straight off its rebound into the hand-off.
  short(0.6);

  const LaunchCut(this.length);

  /// Seconds the cut plays before it may hand off to the app.
  final double length;
}

/// Something landed (the tick on the main landing; tests read these).
class LaunchContact {
  const LaunchContact(this.time, this.what, this.speed);

  /// Seconds from the start.
  final double time;

  /// 'ghost', or 'letter 0'..'letter 3'.
  final String what;

  /// How fast it came down (scene px/s).
  final double speed;

  @override
  String toString() => '$what at ${time.toStringAsFixed(3)} s (${speed.round()} px/s)';
}

/// The launch animation's physics: Duel's ghost, the five cards he fans
/// out behind him, the four letters of "Duel", the line under them and
/// the curtain itself, as bodies with positions and velocities stepped
/// 240 times a second.
///
/// Nothing here is an easing curve. The ghost is a mass under gravity with
/// a soft body (a spring in his squash, which always keeps his area); he
/// crouches because his "muscle" asks the spring to, leaves the ground on
/// a thrust that ramps up and down, comes back down on gravity alone and
/// bounces with a restitution well under one. The cards hang on a pivot
/// behind him: a lead card on a torsion spring, the others dragged along
/// until each reaches its own stop. The letters are popped off the ground
/// by his landing, land with friction (which takes their slide and their
/// spin) and rock upright. So positions and velocities are continuous
/// everywhere; the only sudden changes of velocity are contacts
/// ([contacts]).
///
/// The same every time, on every screen rate: [advanceTo] takes whole
/// steps of [dt] up to the time asked for and the getters blend the last
/// two steps, so what shows at a time is a function of that time alone.
///
/// Scene units (a phone upright shows them about 1.25 px each); heights
/// are up from the ground; angles are radians, clockwise.
class LaunchSim {
  LaunchSim(this.cut) {
    for (var i = 0; i < cards; i++) {
      _s[_card + i * 4] = stowed;
    }
    _solveLetters();
    _p.setAll(0, _s);
  }

  final LaunchCut cut;

  // --- The stage (scene units) ------------------------------------------------

  static const hz = 240;
  static const dt = 1 / hz;

  /// The ghost's base, below the middle of the screen: he starts where the
  /// phone's own launch screen shows the icon.
  static const ground = 64.0;

  /// The fan's pivot, above his base (it rides his squash).
  static const pivot = 56.0;
  static const cards = 5;
  static const fanRadius = 70.0;
  static const fanStep = 0.42;

  /// Stowed: lying on their side behind him, out of sight.
  static const stowed = -pi / 2;

  static const letters = 4;

  /// The wordmark's baseline, below the ground.
  static const baseline = 66.0;

  /// How far the curtain's scalloped hem hangs below its edge, and the
  /// shadow under that.
  static const hem = 26.0, hemShadow = 22.0;

  /// How far above the middle of the screen the jump and the fan reach,
  /// and to each side (the screen is scaled to fit them).
  static const headroom = 266.0, elbowRoom = 165.0;

  /// From the ground up to the top of the screen, and the screen's
  /// height: how far the ghost and the curtain have to go to be gone.
  double top = 560, height = 760;

  // --- The numbers ------------------------------------------------------------

  static const gravity = 2800.0;

  /// How much of his landing speed he keeps (a soft body: not much), and
  /// how long a landing presses him into the ground before he comes off it.
  static const bounce = 0.4;
  static const pressed = 0.075;

  /// A rebound slower than this doesn't leave the ground.
  static const stays = 185.0;

  static const _squashRate = 2 * pi * 5.2;
  static const _leanRate = 2 * pi * 3.2;
  static const _splitRate = 2 * pi * 6;

  /// The jump: when he ducks, when he pushes off, for how long, how hard
  /// (peak, px/s²), how deep the duck (log squash).
  ({double crouch, double push, double pushFor, double peak, double depth}) get _jump => switch (cut) {
    LaunchCut.full => (crouch: 0.38, push: 0.59, pushFor: 0.09, peak: 22500, depth: 0.28),
    LaunchCut.short => (crouch: 0.0, push: 0.09, pushFor: 0.08, peak: 13600, depth: 0.22),
  };

  /// When the fan is let go.
  double get _fanAt => switch (cut) {
    LaunchCut.full => 0.78,
    LaunchCut.short => 0.1,
  };

  static const _letterGravity = 3000.0;
  static const _letterBounce = 0.42;
  static const _letterStays = 60.0;
  static const _letterFriction = 0.5;

  /// Each letter's pop: up, outwards, turning (the D is heaviest).
  static const _hop = [250.0, 290.0, 300.0, 335.0];
  static const _out = [-30.0, -10.0, 9.0, 27.0];
  static const _spin = [-0.5, 0.3, -0.25, 0.45];

  /// A beat between one letter and the next, and how high they're thrown
  /// (the short cut's landing is a smaller one).
  double get _letterGap => cut == LaunchCut.full ? 0.05 : 0.03;
  double get _letterThrow => cut == LaunchCut.full ? 1 : 0.7;

  /// The short cut's letters wait for his rebound to land first.
  double get _letterWait => cut == LaunchCut.full ? 0 : 0.03;

  // --- State ------------------------------------------------------------------

  static const _gh = 0, _gvh = 1, _gq = 2, _gvq = 3, _gl = 4, _gvl = 5, _gs = 6, _gvs = 7;
  static const _card = 8; // + 4 i: angle, its speed, radius, its speed
  static const _letter = 28; // + 10 j: grown, h, x, turn, squash, each with its speed
  static const _line = 68, _lift = 70, _eyeX = 72, _eyeY = 74, _lid = 76;
  static const _size = 78;

  final _s = Float64List(_size)
    ..[_gs] = 5
    ..[_lid] = 1;
  final _p = Float64List(_size);
  var _steps = 0;
  var _blend = 1.0;

  var _grounded = true;
  double? _landed; // his first landing
  double? _offAt; // pressed into the ground by a landing: when he comes off it,
  var _off = 0.0; // and how fast
  var _squint = -1.0; // screwing his eyes up until then
  double? _flyAt, _liftAt;
  final _born = List.filled(letters, false);
  final _down = List.filled(letters, false);

  /// When the hand-off may begin (seconds): the app sets it once start-up
  /// is done; never before the cut's own [LaunchCut.length].
  double exitAt = double.infinity;

  /// Everything that landed, in order.
  final contacts = <LaunchContact>[];

  /// Seconds simulated so far (whole steps).
  double get time => _steps * dt;

  /// The hand-off has begun: he's winding up to go, or going.
  bool get leaving => time >= exitAt;

  /// The curtain has left the screen.
  bool get done => _s[_lift] >= height + hem + hemShadow + 4;

  /// Steps on to [seconds] (whole steps; the getters blend the rest).
  void advanceTo(double seconds) {
    final want = seconds * hz;
    final whole = want.floor();
    while (_steps < whole + 1 && !done) {
      _step();
    }
    // Between the last two steps: _p is at (_steps - 1), _s at _steps.
    _blend = done ? 1 : (want - (_steps - 1)).clamp(0.0, 1.0);
  }

  double _v(int i) => _p[i] + (_s[i] - _p[i]) * _blend;

  // --- What shows -------------------------------------------------------------

  /// The ghost's base above the ground.
  double get ghostHeight => _v(_gh);

  /// His squash, as a logarithm: he's e^q tall and e^-q wide, so his area
  /// never changes.
  double get ghostSquash => _v(_gq);
  double get ghostLean => _v(_gl);

  /// His RGB split (the icon's is 5).
  double get ghostSplit => _v(_gs);

  /// Where his eyes look, from where the icon's do (its grid units: his
  /// body is 112 wide), and how open they are (1; 0 = shut).
  double get eyeAside => _v(_eyeX);
  double get eyeDown => _v(_eyeY);
  double get eyeOpen => _v(_lid).clamp(0.0, 1.2);

  /// Card [i]'s angle about the pivot (from upright), and how far up its
  /// own length its middle sits from the pivot.
  double cardAngle(int i) => _v(_card + i * 4);
  double cardRadius(int i) => _v(_card + i * 4 + 2);

  /// Where card [i] ends up in the fan.
  static double fanAngle(int i) => (i - 2) * fanStep;

  /// Letter [j]: how grown (0..1 and a little over), how high off the
  /// baseline, how far from its place sideways, its turn, its squash
  /// (as the ghost's).
  double letterGrown(int j) => _v(_letter + j * 10);
  double letterHeight(int j) => _v(_letter + j * 10 + 2);
  double letterAside(int j) => _v(_letter + j * 10 + 4);
  double letterTurn(int j) => _v(_letter + j * 10 + 6);
  double letterSquash(int j) => _v(_letter + j * 10 + 8);

  /// The line of chatter: how grown.
  double get lineGrown => _v(_line);

  /// How far the curtain has lifted.
  double get lift => _v(_lift);

  /// His shadow on the ground: how wide (1 = at rest) and how dark (0..1).
  /// High up it's spread wide and faint; it tightens and darkens as he
  /// comes down.
  double get shadowWidth => exp(-ghostSquash) * (1 + ghostHeight / (ghostHeight + 260));
  double get shadowDark => 1 / (1 + ghostHeight / 60);

  // --- One step ---------------------------------------------------------------

  static double _pulse(double u) => u <= 0 || u >= 1 ? 0 : sin(pi * u) * sin(pi * u);
  static double _ramp(double u) => u <= 0 ? 0 : (u >= 1 ? 1 : u * u * (3 - 2 * u));

  /// A damped spring's pull on [i] (its speed at [i] + 1) towards [to].
  void _spring(int i, double to, double rate, double damping) {
    final s = _s;
    s[i + 1] += (-rate * rate * (s[i] - to) - 2 * damping * rate * s[i + 1]) * dt;
    s[i] += s[i + 1] * dt;
  }

  void _step() {
    final s = _s;
    _p.setAll(0, s);
    final t = _steps * dt;
    _steps++;

    // What he means to do: duck, push off, look about.
    final jump = _jump;
    var squashTo = 0.0, squashDamping = 0.34, leanTo = 0.0, thrust = 0.0;
    var told = false;
    if (t >= jump.crouch && t < jump.push) {
      squashTo = -jump.depth;
      squashDamping = 0.85;
      told = true;
    } else if (t >= jump.push && t < jump.push + jump.pushFor) {
      thrust = jump.peak * _pulse((t - jump.push) / jump.pushFor);
      squashTo = 0.2;
      squashDamping = 0.6;
      told = true;
    }
    // His eyes: they go first, and the rest of him follows.
    var lookAside = 0.0, lookDown = 0.0, eyesOpen = 1.0;
    if (cut == LaunchCut.full) {
      // A look to one side, then the other.
      if (t < 0.17) lookAside = -6;
      if (t >= 0.17 && t < 0.34) lookAside = 11;
      if (t >= 0.05 && t < 0.22) leanTo = -0.19;
      if (t >= 0.22 && t < 0.38) leanTo = 0.16;
    }
    // Up at where he's going, down at where he'll land.
    if (t >= jump.crouch + 0.06 && t < jump.push) lookDown = -5;

    // The hand-off: from the ground, a duck and away; in the air, off the
    // next landing (its squash is the wind-up).
    if (t >= exitAt && _flyAt == null && _grounded && _offAt == null) _flyAt = t + 0.09;
    if (_flyAt case final fly?) {
      if (t < fly) {
        squashTo = -0.24;
        squashDamping = 0.85;
      } else {
        // Enough to be past the top of the screen in about a quarter of a second.
        thrust = gravity + 2 * (top + 40) / (0.27 * 0.27) * _ramp((t - fly) / 0.06);
        squashTo = 0.18;
        squashDamping = 0.6;
      }
      told = true;
      lookDown = -6;
      _liftAt ??= fly + 0.05;
    }

    // The ghost, up and down. A landing presses him into the ground for a
    // moment (his body squashing and springing back) before he comes off
    // it with what's left of his speed.
    var push = thrust - gravity;
    if (_offAt case final off?) {
      push = 0;
      if (t >= off) {
        _offAt = null;
        _grounded = false;
        s[_gvh] = _off;
        contacts.add(LaunchContact(t, 'ghost off', _off));
      }
    } else if (_grounded) {
      if (push > 0) {
        _grounded = false;
      } else {
        push = 0;
      }
    }
    var hit = 0.0;
    if (!_grounded) {
      s[_gvh] += push * dt;
      s[_gh] += s[_gvh] * dt;
      if (s[_gh] < 0 && s[_gvh] < 0) {
        hit = -s[_gvh];
        s[_gh] = 0;
        s[_gvh] = 0;
        _grounded = true;
        // Off this landing, if it's time to go; else a bounce, if there's
        // enough left for one.
        final leave = t >= exitAt && _flyAt == null;
        if (leave) _flyAt = t + pressed;
        if (leave || bounce * hit > stays) {
          _offAt = t + pressed;
          _off = bounce * hit;
        }
        contacts.add(LaunchContact(t, 'ghost', hit));
        // (Only the big landing screws his eyes up.)
        if (_landed == null) _squint = t + 0.1;
        _landed ??= t;
      }
      lookDown = s[_gvh] > 0 ? -5 : 5;
    }

    // His body: stretched by speed in the air, squashed by the landing,
    // breathing once all is still.
    if (!told) {
      if (!_grounded) {
        squashTo = min(0.2, s[_gvh].abs() / 3200);
      } else if (_landed case final landed?) {
        final calm = _ramp((t - landed - 0.9) / 0.5);
        squashTo = 0.02 * calm * sin(2 * pi * 0.5 * (t - landed - 0.9));
      }
    }
    if (hit > 0) s[_gvq] -= 0.022 * hit;
    _spring(_gq, squashTo, _squashRate, squashDamping);
    final leadPull = _fan(t, hit, push + (_grounded ? 0 : gravity));
    // The fan whipping open rocks him the other way.
    s[_gvl] -= 0.012 * leadPull * dt;
    _spring(_gl, leanTo, _leanRate, 0.55);

    // Eyes screwed up on a landing; a blink once he's settled, and now
    // and then while he waits.
    if (t < _squint) eyesOpen = 0.3;
    if (_landed case final landed?) {
      final since = t - landed - 0.66;
      if (since >= 0 && since % 2.7 < 0.075) eyesOpen = 0.05;
    }
    _spring(_eyeX, lookAside, 2 * pi * 6, 0.7);
    _spring(_eyeY, lookDown, 2 * pi * 6, 0.7);
    _spring(_lid, eyesOpen, 2 * pi * 10, 0.75);

    // The split widens with speed, jolts on a landing, shimmers at rest.
    if (hit > 0) s[_gvs] += 0.09 * hit;
    _spring(_gs, 5 + min(4.0, s[_gvh].abs() / 260) + 0.8 * sin(2 * pi * 0.62 * t), _splitRate, 0.7);

    // His first landing pops the letters up, one after another.
    if (_landed case final landed?) {
      for (var j = 0; j < letters; j++) {
        if (!_born[j] && t >= landed + _letterWait + j * _letterGap) {
          _born[j] = true;
          final at = _letter + j * 10;
          s[at + 3] = _hop[j] * _letterThrow;
          s[at + 5] = _out[j];
          s[at + 7] = _spin[j];
        }
      }
      if (cut == LaunchCut.full && t >= landed + 0.4) _spring(_line, 1, 2 * pi * 4, 0.8);
    }

    // The curtain, pulled up after him.
    var lifting = 0.0;
    if (_liftAt case final at? when t >= at) {
      lifting = 2 * (height + hem + hemShadow) / (0.32 * 0.32) * _ramp((t - at) / 0.08);
      s[_lift + 1] += lifting * dt;
      s[_lift] += s[_lift + 1] * dt;
    }
    for (var j = 0; j < letters; j++) {
      if (_born[j]) _stepLetter(s, _letter + j * 10, j, t, lifting);
    }
  }

  /// The cards. The lead (the front one) swings open on its own spring;
  /// each of the others is dragged along a little behind until it reaches
  /// its own place, where it stops (and rings). They slide out along
  /// themselves as they come up. What the ghost does to them: [hit], his
  /// landing speed this step; [weight], how hard he's being pushed up
  /// (they feel it as weight). Returns the lead's angular acceleration.
  double _fan(double t, double hit, double weight) {
    final s = _s;
    final open = t >= _fanAt;
    final lead = s[_card + (cards - 1) * 4];
    var leadPull = 0.0;
    // Still, they sway a little, each a moment after its neighbour.
    final sway = _landed == null ? 0.0 : _ramp((t - _landed! - 0.9) / 0.5);
    for (var i = 0; i < cards; i++) {
      final at = _card + i * 4;
      final place = fanAngle(i) * (1 + 0.03 * sway * sin(2 * pi * 0.5 * t - i * 0.7));
      final leads = i == cards - 1;
      final to = !open ? stowed : (leads ? place : min(place, lead - (cards - 1 - i) * 0.03));
      if (hit > 0) {
        // A landing flares the fan and knocks it down a little.
        final up = _ramp((s[at] - stowed) / (fanAngle(0) - stowed));
        s[at + 1] += 0.0011 * hit * (i - 2) * up;
        s[at + 3] -= 0.3 * hit * up;
      }
      final before = s[at + 1];
      _spring(at, to, leads ? 2 * pi * 1.9 : 2 * pi * 5.5, leads ? 0.6 : 0.45);
      if (leads) leadPull = (s[at + 1] - before) / dt;
      final up = _ramp((s[at] - stowed) / (fanAngle(0) - stowed));
      s[at + 3] -= 0.2 * weight * up * dt;
      _spring(at + 2, fanRadius * up, 2 * pi * 6, 0.55);
    }
    return leadPull;
  }

  /// A letter in the air, landing, sliding, rocking upright ([lifting]:
  /// how hard the curtain under it is being pulled up).
  void _stepLetter(Float64List s, int at, int j, double t, double lifting) {
    // Grows out of the ground as it's thrown up.
    _letterSpring(s, at, 1, 2 * pi * 5.5, 0.62);
    var hit = 0.0;
    if (!_down[j]) {
      s[at + 3] -= _letterGravity * dt;
      s[at + 2] += s[at + 3] * dt;
      s[at + 4] += s[at + 5] * dt;
      s[at + 6] += s[at + 7] * dt;
      if (s[at + 2] < 0 && s[at + 3] < 0) {
        hit = -s[at + 3];
        s[at + 2] = 0;
        final back = _letterBounce * hit;
        if (back > _letterStays) {
          s[at + 3] = back;
        } else {
          s[at + 3] = 0;
          _down[j] = true;
        }
        // The ground grips: it takes some of the slide, and the spin with it.
        final grip = min(s[at + 5].abs(), _letterFriction * (1 + _letterBounce) * hit);
        s[at + 5] -= s[at + 5].sign * grip;
        // Landing on its low corner tips it back towards upright.
        s[at + 7] = 0.4 * s[at + 7] - 0.02 * hit * s[at + 6];
        if (identical(s, _s)) contacts.add(LaunchContact(t, 'letter $j', hit));
      }
    } else {
      // Down: what's left of the slide rubs off; it rocks upright.
      final rub = _letterFriction * _letterGravity * dt;
      s[at + 5] = s[at + 5].abs() <= rub ? 0 : s[at + 5] - s[at + 5].sign * rub;
      s[at + 4] += s[at + 5] * dt;
      _letterSpring(s, at + 6, 0, 2 * pi * 7, 0.5);
    }
    // Stretched by speed, squashed by landing, and by the curtain
    // starting up under it.
    if (hit > 0) s[at + 9] -= 0.011 * hit;
    s[at + 9] -= 0.012 * lifting * dt;
    _letterSpring(s, at + 8, _down[j] ? 0 : min(0.12, s[at + 3].abs() / 2600), 2 * pi * 8, 0.42);
  }

  static void _letterSpring(Float64List s, int i, double to, double rate, double damping) {
    s[i + 1] += (-rate * rate * (s[i] - to) - 2 * damping * rate * s[i + 1]) * dt;
    s[i] += s[i + 1] * dt;
  }

  /// Where each letter has to start, sideways, to slide to a stop exactly
  /// in its place: found by letting it go from nowhere and seeing how far
  /// it travels.
  void _solveLetters() {
    final trial = Float64List(_size);
    for (var j = 0; j < letters; j++) {
      final at = _letter + j * 10;
      trial.fillRange(at, at + 10, 0);
      trial[at + 3] = _hop[j] * _letterThrow;
      trial[at + 5] = _out[j];
      trial[at + 7] = _spin[j];
      for (var n = 0; n < 2 * hz; n++) {
        _stepLetter(trial, at, j, 0, 0);
      }
      // It waits there, unseen (no size yet), until it's thrown.
      _s[at + 4] = -trial[at + 4];
      _down[j] = false;
    }
  }
}
