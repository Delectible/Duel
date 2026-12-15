import 'dart:async';
import 'dart:js_interop';

import 'package:flutter/services.dart';
import 'package:web/web.dart' as web;

/// Sound effects in the browser: one Web Audio context, every recording
/// decoded once, each play a fresh source (low latency, overlapping, no
/// player per sound as audioplayers would make). Browsers keep the context
/// silent until the first tap or key ([unlock]); plays before then are
/// skipped, not queued.
abstract final class WebSfx {
  static web.AudioContext? _context;
  static final _buffers = <String, web.AudioBuffer>{};

  static Future<void> load(Iterable<String> files) async {
    final ctx = _context ??= web.AudioContext();
    for (final f in files) {
      try {
        final data = await rootBundle.load('assets/sounds/$f.mp3');
        final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
        // decodeAudioData takes the buffer over: give it a copy.
        _buffers[f] = await ctx.decodeAudioData(Uint8List.fromList(bytes).buffer.toJS).toDart;
      } on Object {
        // That one stays silent.
      }
    }
  }

  static bool get unlocked => _context?.state == 'running';

  /// From a tap or key press: the browser lets the page make sound now.
  static void unlock() {
    final ctx = _context;
    if (ctx == null || ctx.state == 'running') return;
    unawaited(ctx.resume().toDart.then((_) {}, onError: (Object _) {}));
  }

  static void play(String file, double volume) {
    final ctx = _context, buffer = _buffers[file];
    if (ctx == null || buffer == null || ctx.state != 'running') return;
    try {
      final gain = ctx.createGain()..gain.value = volume;
      gain.connect(ctx.destination);
      ctx.createBufferSource()
        ..buffer = buffer
        ..connect(gain)
        ..start();
    } on Object {
      // Never mind this one.
    }
  }
}
