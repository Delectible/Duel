import 'dart:js_interop';

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

abstract final class WebPage {
  /// The address's path (`/j/CODE` for a join link).
  static String? get path => web.window.location.pathname;

  /// Shows [path] in the address bar (no reload, no new history entry).
  static void showPath(String path) {
    try {
      web.window.history.replaceState(null, '', path);
    } on Object {
      // Never mind.
    }
  }

  /// Duel was opened in another tab of this browser since this one: that
  /// one is Duel now (both would save over each other's account). This tab
  /// stops saving and says so ([useHere] takes it back).
  static final elsewhere = ValueNotifier<bool>(false);

  static final _id = '${DateTime.now().microsecondsSinceEpoch}';

  /// Kept (a channel nobody holds can be closed by the browser).
  static web.BroadcastChannel? _channel;

  /// Tells the other tabs this one is Duel now, and listens for newer ones.
  static void guardTabs() {
    try {
      final channel = _channel = web.BroadcastChannel('duel.tabs');
      channel.onmessage = ((web.MessageEvent e) {
        final from = e.data.dartify();
        if (from is String && from != _id) elsewhere.value = true;
      }).toJS;
      channel.postMessage(_id.toJS);
    } on Object {
      // No BroadcastChannel: one tab or many, as before.
    }
  }

  /// Back to this tab: it starts afresh from what's saved (the other tab's
  /// latest), and becomes Duel again.
  static void useHere() {
    _channel?.close();
    web.window.location.reload();
  }
}
