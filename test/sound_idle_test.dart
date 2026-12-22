import 'dart:async';

import 'package:duel/core/sound/sound.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// A sound that has been played leaves nothing running. (audioplayers
/// follows each player's position on every frame while it thinks it's
/// playing, and in low-latency mode it never hears that a sound ended:
/// every player ever used called Android 120 times a second, for good.)
void main() {
  testWidgets('after a few sounds the app is still: no frames, no calls to the phone', (tester) async {
    final calls = <String, int>{};
    final messenger = tester.binding.defaultBinaryMessenger;
    const codec = StandardMethodCodec();
    Future<ByteData?> answer(ByteData? m) async {
      final call = codec.decodeMethodCall(m);
      calls[call.method] = (calls[call.method] ?? 0) + 1;
      if (call.method == 'create') {
        // Its own event channel, listened to by the player.
        final id = (call.arguments as Map)['playerId'];
        final channel = 'xyz.luan/audioplayers/events/$id';
        messenger.setMockMessageHandler(channel, (m) async => codec.encodeSuccessEnvelope(null));
      }
      if (call.method == 'setSourceUrl') {
        // "Ready", as Android says once it's loaded.
        final id = (call.arguments as Map)['playerId'];
        unawaited(
          Future<void>.microtask(
            () => messenger.handlePlatformMessage(
              'xyz.luan/audioplayers/events/$id',
              codec.encodeSuccessEnvelope({'event': 'audio.onPrepared', 'value': true}),
              (_) {},
            ),
          ),
        );
      }
      return codec.encodeSuccessEnvelope(null);
    }

    for (final c in ['xyz.luan/audioplayers', 'xyz.luan/audioplayers.global']) {
      messenger.setMockMessageHandler(c, answer);
    }
    messenger.setMockMessageHandler(
      'xyz.luan/audioplayers.global/events',
      (m) async => codec.encodeSuccessEnvelope(null),
    );
    messenger.setMockMessageHandler(
      'plugins.flutter.io/path_provider',
      (m) async => codec.encodeSuccessEnvelope('/tmp'),
    );

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => Sound.debugPlayer('tap', times: 3));
    expect(calls['resume'], greaterThan(0), reason: 'the sound played: $calls');
    await tester.pump(const Duration(seconds: 1));
    calls.clear();
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 8));
    }
    expect(calls, isEmpty, reason: 'nothing asked of the phone once a sound is under way');
    expect(tester.binding.hasScheduledFrame, isFalse, reason: 'the screen can rest');
  });
}
