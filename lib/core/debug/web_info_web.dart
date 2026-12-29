import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

/// What the browser says about itself (for the debug menu, bug reports and
/// web push).
abstract final class WebInfo {
  static String? get userAgent => web.window.navigator.userAgent;

  /// Cross-origin isolated: the page got its own thread for drawing
  /// (`_headers` COOP / COEP); false means the slower path.
  static bool? get isolated => web.window.crossOriginIsolated;

  static String? get address => web.window.location.href;

  static void reload() => web.window.location.reload();

  /// Notifications here: 'granted', 'denied' or 'default' (not asked yet);
  /// null where the browser has none (an iPhone's Safari outside a Home
  /// Screen app).
  static String? get notifications => globalContext.has('Notification') ? web.Notification.permission : null;

  /// Shown inside another page (dingodigital.app's installed app;
  /// web/moved.js says).
  static bool get framed => globalContext['duelFramed'].dartify() == true;

  /// The strips round the page (status bar, gesture bar) take [rgb]; in
  /// dingodigital.app's frame they're its, so it's told (web/moved.js).
  static void pageColour(int rgb) {
    if (rgb == _colour || !globalContext.has('duelColour')) return;
    _colour = rgb;
    globalContext.callMethod('duelColour'.toJS, '#${rgb.toRadixString(16).padLeft(6, '0')}'.toJS);
  }

  static int? _colour;

  // --- Full speed in Chrome on Android (web/frames.js) --------------------------

  static JSObject? get _frames => globalContext['duelFrames'] as JSObject?;

  /// Chrome on Android, which holds pages to 60 frames a second.
  static bool get fasterOffered => _frames?['offered'].dartify() == true;

  /// This page started with it on.
  static bool get fasterOn => _frames?['on'].dartify() == true;

  /// From the next start: it's chosen before Duel loads.
  static void setFaster(bool on) => _frames?.callMethod('set'.toJS, on.toJS);

  /// It couldn't keep up on this phone, so it's at 60 for two weeks.
  static bool get fasterRests => _frames?['resting'].dartify() == true;

  /// How it's going, for the Performance report. Null: it's off.
  static String? get fasterSays {
    final f = _frames;
    if (f != null && !fasterOn && fasterRests) return 'resting, it could not keep up here lately';
    if (f == null || !fasterOn) return null;
    num n(String k) => (f[k].dartify() as num?) ?? 0;
    final beat = n('hz') == 0 ? 'rate not known yet' : '${n('hz').round()} beats a second';
    return '${fasterRests ? 'on, but it could not keep up: at 60 now' : 'on'}, frames from the ${f['clock'].dartify()}, $beat, ${n('shown').round()} pictures shown, '
        '${n('slipped').round()} of them a beat late, ${n('moves').round()} finger moves '
        '${n('lag').toStringAsFixed(1)} ms back, early word ${n('early') > 0 ? 'used' : 'not used'}';
  }

  /// Opened from the Home Screen (installed as an app).
  static bool get standalone {
    if (web.window.matchMedia('(display-mode: standalone)').matches) return true;
    final nav = web.window.navigator as JSObject;
    return nav.has('standalone') && nav['standalone'].dartify() == true;
  }

  /// An iPhone or iPad (iPads say they're Macs, but have touch).
  static bool get apple {
    final ua = web.window.navigator.userAgent;
    return ua.contains('iPhone') ||
        ua.contains('iPad') ||
        (ua.contains('Macintosh') && web.window.navigator.maxTouchPoints > 1);
  }
}
