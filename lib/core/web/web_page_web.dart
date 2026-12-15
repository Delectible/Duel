import 'dart:js_interop';
import 'dart:js_interop_unsafe';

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

  /// The browser offers to install Duel as an app (Chrome, Edge: a desktop
  /// or Android). index.html keeps the offer (`window.duelInstall`) and
  /// says when it comes or goes (`duel-install`).
  static final installable = ValueNotifier<bool>(false);

  static void watchInstall() {
    void check() {
      try {
        installable.value = globalContext.getProperty<JSAny?>('duelInstall'.toJS) != null;
      } on Object {
        installable.value = false;
      }
    }

    check();
    web.window.addEventListener('duel-install', ((web.Event _) => check()).toJS);
  }

  /// The browser's own "Install Duel?" (only after a click, as browsers
  /// require).
  static Future<void> install() async {
    try {
      final offer = globalContext.getProperty<JSObject?>('duelInstall'.toJS);
      if (offer == null) return;
      globalContext.setProperty('duelInstall'.toJS, null);
      installable.value = false;
      offer.callMethod<JSAny?>('prompt'.toJS);
    } on Object {
      // Never mind.
    }
  }
}
