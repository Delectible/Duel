import 'package:flutter/widgets.dart';

/// Flutter's `InheritedNotifier` with an off switch: hands [notifier] down
/// the tree and rebuilds whoever asked for it when it changes, but only
/// while [live]. Not live, changes are only noted; live again, dependents
/// rebuild once to catch up.
///
/// Why: a screen under another one is still in the tree, and Flutter
/// rebuilds it on every change of what it depends on although nobody can
/// see it. Home sits under every screen and depends on the account and
/// the party, which change with every move of an online game and every
/// tick of a slider ([QuietWhenCovered] turns it off there).
abstract class LiveScope<T extends Listenable> extends InheritedWidget {
  const LiveScope({super.key, this.notifier, this.live = true, required super.child});

  final T? notifier;

  /// Whether dependents hear of changes as they happen.
  final bool live;

  @override
  bool updateShouldNotify(LiveScope<T> oldWidget) => oldWidget.notifier != notifier;

  @override
  InheritedElement createElement() => _LiveScopeElement<T>(this);
}

class _LiveScopeElement<T extends Listenable> extends InheritedElement {
  _LiveScopeElement(LiveScope<T> widget) : super(widget) {
    widget.notifier?.addListener(_heard);
  }

  /// Changed since dependents were last told (while live).
  var _dirty = false;

  /// Changed while not live: owed to dependents once it's live again.
  var _missed = false;

  LiveScope<T> get _scope => widget as LiveScope<T>;

  @override
  void update(LiveScope<T> newWidget) {
    final old = _scope.notifier, now = newWidget.notifier;
    if (old != now) {
      old?.removeListener(_heard);
      now?.addListener(_heard);
    }
    if (newWidget.live && _missed) {
      _missed = false;
      _dirty = true;
    }
    super.update(newWidget);
  }

  @override
  Widget build() {
    if (_dirty) notifyClients(_scope);
    return super.build();
  }

  void _heard() {
    if (!_scope.live) {
      _missed = true;
      return;
    }
    _dirty = true;
    markNeedsBuild();
  }

  @override
  void notifyClients(LiveScope<T> oldWidget) {
    super.notifyClients(oldWidget);
    _dirty = false;
  }

  @override
  void unmount() {
    _scope.notifier?.removeListener(_heard);
    super.unmount();
  }
}
