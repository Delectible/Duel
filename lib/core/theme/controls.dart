import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../sound/sound.dart';
import 'toon.dart';

/// Duel's own controls, for the menus: every screen builds from these so
/// they look and move alike. (Buttons and panels: `toon.dart`.)
///
/// - [PageHeader]: a page's back button, title and what sits to the right.
/// - [ToonSwitch]: on / off. [ToonSlider]: an amount. [ToonSegmented]: one
///   of a few, side by side, the pick gliding. [ToonChoice]: one of many,
///   as wrapping tabs.
/// - [SettingsGroup] / [SettingsRow]: a panel of rows, each an icon, a
///   label and a control.
/// - [ToonField]: a text field with a clear button.
/// - [ToonMeter]: how far along. [ToonSpinner]: waiting. [EmptyState]: nothing here yet (or it failed).
/// - [ToonDialog] (shown with `showToonDialog`, toon.dart) / [toonSnack]:
///   questions and notices.

/// What a mouse and a keyboard need from anything tappable: a pointing
/// hand, Tab reaching it, Enter / Space pressing it, a blue ring when it's
/// focused from the keyboard. [radius] rounds the ring.
class Tappable extends StatefulWidget {
  const Tappable({
    super.key,
    required this.onTap,
    required this.child,
    this.radius = 12,
    this.selected,
    this.toggled,
    this.label,
    this.sound = true,
  });

  final VoidCallback? onTap;
  final Widget child;
  final double radius;

  /// For screen readers: picked (a tab), or on / off (a switch).
  final bool? selected, toggled;
  final String? label;

  /// The tap sound.
  final bool sound;

  @override
  State<Tappable> createState() => _TappableState();
}

class _TappableState extends State<Tappable> {
  var _focused = false;

  void _go() {
    final tap = widget.onTap;
    if (tap == null) return;
    if (widget.sound) Sound.play(Sfx.tap, gain: 0.5);
    tap();
  }

  late final _actions = <Type, Action<Intent>>{
    ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) => _go()),
    ButtonActivateIntent: CallbackAction<ButtonActivateIntent>(onInvoke: (_) => _go()),
  };

  @override
  Widget build(BuildContext context) {
    final on = widget.onTap != null;
    return Semantics(
      button: true,
      enabled: on,
      selected: widget.selected,
      toggled: widget.toggled,
      label: widget.label,
      child: FocusableActionDetector(
        enabled: on,
        mouseCursor: on ? SystemMouseCursors.click : MouseCursor.defer,
        onShowFocusHighlight: (f) => setState(() => _focused = f),
        actions: _actions,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: on ? _go : null,
          // Always decorated (a clear ring at rest), so focus never
          // rebuilds what's inside.
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(widget.radius),
              border: Border.all(color: _focused ? Toon.blue : Colors.transparent, width: 3),
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// A page's top row: Back, the title (and a line under it), then
/// [trailing] (a balance, a button).
class PageHeader extends StatelessWidget {
  const PageHeader(this.title, {super.key, this.subtitle, this.trailing, this.size = 26});

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final double size;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      ToonButton(
        color: Toon.card,
        padding: const EdgeInsets.all(8),
        tooltip: 'Back',
        onPressed: () => Navigator.of(context).maybePop(),
        child: const Icon(Icons.arrow_back_rounded),
      ),
      const SizedBox(width: Toon.gap12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Toon.text(size, weight: FontWeight.w700),
            ),
            if (subtitle != null) Text(subtitle!, maxLines: 2, style: Toon.note.copyWith(fontSize: 14)),
          ],
        ),
      ),
      if (trailing != null) ...[const SizedBox(width: Toon.gap8), trailing!],
    ],
  );
}

/// On / off: a track that turns green and a thumb that slides across.
/// Null [onChanged] greys it out.
class ToonSwitch extends StatelessWidget {
  const ToonSwitch({super.key, required this.value, required this.onChanged, this.label});

  final bool value;
  final ValueChanged<bool>? onChanged;

  /// For screen readers (the row's label).
  final String? label;

  static const _w = 54.0, _h = 32.0;

  @override
  Widget build(BuildContext context) {
    final on = onChanged != null;
    final d = Motion.of(Motion.normal);
    return Tappable(
      radius: _h / 2,
      toggled: value,
      label: label,
      onTap: on
          ? () {
              Haptics.tick();
              onChanged!(!value);
            }
          : null,
      child: AnimatedContainer(
        duration: d,
        curve: Motion.ease,
        width: _w,
        height: _h,
        padding: const EdgeInsets.all(2.5),
        decoration: BoxDecoration(
          color: !on ? Toon.grey.withValues(alpha: 0.5) : (value ? Toon.lit : Toon.grey),
          borderRadius: BorderRadius.circular(_h / 2),
          border: Border.all(color: Toon.ink, width: Toon.outline),
        ),
        child: AnimatedAlign(
          duration: d,
          curve: Motion.ease,
          alignment: value ? Alignment.centerRight : Alignment.centerLeft,
          child: Container(
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              color: Toon.cardFace,
              shape: BoxShape.circle,
              border: Border.all(color: Toon.ink, width: 2),
            ),
          ),
        ),
      ),
    );
  }
}

/// An amount from 0 to 1: a chunky track that fills with yellow and a
/// round thumb to drag (or tap anywhere on the track; arrow keys nudge it
/// once focused).
class ToonSlider extends StatefulWidget {
  const ToonSlider({super.key, required this.value, required this.onChanged, this.onChangeEnd, this.label});

  final double value;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;
  final String? label;

  @override
  State<ToonSlider> createState() => _ToonSliderState();
}

class _ToonSliderState extends State<ToonSlider> {
  static const _thumb = 26.0, _track = 12.0, _height = 40.0;
  var _held = false;
  var _focused = false;

  /// Each tenth passed gives one tick.
  int _notch = -1;

  void _to(double x, double width) {
    final v = ((x - _thumb / 2) / (width - _thumb)).clamp(0.0, 1.0);
    final notch = (v * 10).round();
    if (notch != _notch) {
      if (_notch >= 0) Haptics.tick();
      _notch = notch;
    }
    _last = v;
    if (v != widget.value) widget.onChanged(v);
  }

  /// Where the finger last put it (the widget's own value is a frame behind).
  double? _last;

  void _hold(bool held) {
    if (held != _held) setState(() => _held = held);
    if (!held) {
      _notch = -1;
      widget.onChangeEnd?.call(_last ?? widget.value);
      _last = null;
    }
  }

  void _nudge(double by) {
    widget.onChanged((widget.value + by).clamp(0.0, 1.0));
    widget.onChangeEnd?.call((widget.value + by).clamp(0.0, 1.0));
  }

  @override
  Widget build(BuildContext context) => Semantics(
    slider: true,
    label: widget.label,
    value: '${(widget.value * 100).round()}%',
    child: FocusableActionDetector(
      mouseCursor: SystemMouseCursors.click,
      onShowFocusHighlight: (f) => setState(() => _focused = f),
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.arrowLeft): _Nudge(-0.1),
        SingleActivator(LogicalKeyboardKey.arrowRight): _Nudge(0.1),
      },
      actions: {_Nudge: CallbackAction<_Nudge>(onInvoke: (n) => _nudge(n.by))},
      child: LayoutBuilder(
        builder: (context, box) {
          final w = box.maxWidth;
          final x = _thumb / 2 + widget.value.clamp(0.0, 1.0) * (w - _thumb);
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (e) {
              _hold(true);
              _to(e.localPosition.dx, w);
            },
            onTapUp: (_) => _hold(false),
            onTapCancel: () {
              // A drag took over: it lets go itself.
            },
            onHorizontalDragStart: (e) {
              _hold(true);
              _to(e.localPosition.dx, w);
            },
            onHorizontalDragUpdate: (e) => _to(e.localPosition.dx, w),
            onHorizontalDragEnd: (_) => _hold(false),
            onHorizontalDragCancel: () => _hold(false),
            child: SizedBox(
              height: _height,
              child: Stack(
                alignment: Alignment.centerLeft,
                clipBehavior: Clip.none,
                children: [
                  // The track, and its filled part.
                  Container(
                    height: _track,
                    decoration: BoxDecoration(
                      color: Toon.grey,
                      borderRadius: BorderRadius.circular(_track / 2),
                      border: Border.all(color: Toon.ink, width: 2),
                    ),
                  ),
                  Container(
                    width: x + 2,
                    height: _track,
                    decoration: BoxDecoration(
                      color: Toon.picked,
                      borderRadius: BorderRadius.circular(_track / 2),
                      border: Border.all(color: Toon.ink, width: 2),
                    ),
                  ),
                  Positioned(
                    left: x - _thumb / 2,
                    child: AnimatedScale(
                      scale: _held ? 1.15 : 1,
                      duration: Motion.fast,
                      curve: Motion.spring,
                      child: Container(
                        width: _thumb,
                        height: _thumb,
                        decoration: BoxDecoration(
                          color: Toon.cardFace,
                          shape: BoxShape.circle,
                          border: Border.all(color: _focused ? Toon.blue : Toon.ink, width: Toon.outline),
                          boxShadow: [BoxShadow(color: Toon.ink, offset: Offset(0, _held ? 0 : 2))],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );
}

class _Nudge extends Intent {
  const _Nudge(this.by);
  final double by;
}

/// One of a few, side by side in a track: the pick is a yellow tile that
/// glides to wherever you tap. Segments share the width equally.
/// [keyOf] names each segment for tests; [stacked] puts the icon over the
/// label (three roomy choices) instead of beside it.
class ToonSegmented<T> extends StatelessWidget {
  const ToonSegmented({
    super.key,
    required this.values,
    required this.value,
    required this.onChanged,
    required this.label,
    this.icon,
    this.keyOf,
    this.stacked = false,
    this.color = Toon.picked,
    this.size = 15,
  });

  final List<T> values;
  final T value;
  final ValueChanged<T> onChanged;
  final String Function(T) label;
  final IconData Function(T)? icon;
  final Key Function(T)? keyOf;
  final bool stacked;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final n = values.length;
    final at = values.indexOf(value).clamp(0, n - 1);
    final d = Motion.of(Motion.normal);
    Widget segment(T v) {
      final on = v == value;
      final c = on ? Toon.on(color) : Toon.muted;
      final text = AnimatedDefaultTextStyle(
        duration: d,
        style: Toon.text(size, weight: on ? FontWeight.w700 : FontWeight.w600, color: c),
        child: FittedBox(fit: BoxFit.scaleDown, child: Text(label(v), maxLines: 1)),
      );
      final i = icon?.call(v);
      return Expanded(
        child: Tappable(
          key: keyOf?.call(v),
          radius: 11,
          selected: on,
          onTap: on
              ? null
              : () {
                  Haptics.tick();
                  onChanged(v);
                },
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 4, vertical: stacked ? 7 : 9),
            child: i == null
                ? Center(child: text)
                : stacked
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(i, size: 22, color: c),
                      const SizedBox(height: 2),
                      text,
                    ],
                  )
                : Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(i, size: 18, color: c),
                      const SizedBox(width: 5),
                      Flexible(child: text),
                    ],
                  ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Toon.paper,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Toon.ink, width: 2),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: AnimatedAlign(
              duration: d,
              curve: Motion.ease,
              alignment: Alignment(n == 1 ? 0 : -1 + 2 * at / (n - 1), 0),
              child: FractionallySizedBox(
                widthFactor: 1 / n,
                heightFactor: 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: Toon.ink, width: 2),
                  ),
                ),
              ),
            ),
          ),
          Row(children: [for (final v in values) segment(v)]),
        ],
      ),
    );
  }
}

/// One of many, as a tab that wraps with its neighbours: the picked one is
/// yellow and pressed in, the change easing across. [badge] is a red count
/// on its corner.
class ToonChoice extends StatelessWidget {
  const ToonChoice({
    super.key,
    required this.label,
    required this.on,
    required this.onTap,
    this.icon,
    this.badge = 0,
    this.color = Toon.picked,
    this.small = false,
  });

  final String label;
  final IconData? icon;
  final bool on;
  final VoidCallback onTap;
  final int badge;
  final Color color;

  /// A second row of tabs under the main ones (the store's face parts).
  final bool small;

  @override
  Widget build(BuildContext context) {
    final fill = on ? color : Toon.card;
    final fg = Toon.on(fill);
    final d = Motion.of(Motion.normal);
    final depth = small ? 2.0 : 3.0;
    return Tappable(
      selected: on,
      label: label,
      onTap: () {
        if (!on) Haptics.tick();
        onTap();
      },
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Padding(
            padding: EdgeInsets.only(bottom: depth),
            child: AnimatedContainer(
              duration: d,
              curve: Motion.ease,
              transform: Matrix4.translationValues(0, on ? depth : 0, 0),
              padding: EdgeInsets.symmetric(horizontal: small ? 11 : 12, vertical: small ? 5 : 7),
              decoration: Toon.box(fill, radius: 12, shadow: on ? 0 : depth),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[Icon(icon, size: 18, color: fg), const SizedBox(width: 5)],
                  ExcludeSemantics(
                    child: Text(label, style: Toon.text(small ? 13 : 14, color: fg)),
                  ),
                ],
              ),
            ),
          ),
          if (badge > 0) Positioned(right: -5, top: -6, child: CountDot(badge)),
        ],
      ),
    );
  }
}

/// A small red count (things waiting to be collected).
class CountDot extends StatelessWidget {
  const CountDot(this.count, {super.key, this.size = 20});

  final int count;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: Toon.box(Toon.red, radius: size / 2, shadow: 0),
    child: Text(
      '$count',
      style: Toon.text(size * 0.55, weight: FontWeight.w700, color: Toon.white),
    ),
  );
}

/// A titled panel of [SettingsRow]s with hairlines between them.
class SettingsGroup extends StatelessWidget {
  const SettingsGroup({super.key, this.title, required this.children});

  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Toon.gap16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
            child: Text(
              title!,
              style: Toon.text(15, weight: FontWeight.w700, color: Toon.muted),
            ),
          ),
        ToonBox(
          padding: EdgeInsets.zero,
          shadow: 3,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(Toon.radius - Toon.outline),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (i, c) in children.indexed) ...[
                  if (i > 0) Container(height: 1.5, color: Toon.line),
                  c,
                ],
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

/// One setting: an icon on a coloured tile, its name (and at most one
/// short [note]), and its control on the right ([trailing]: a switch, a
/// value, a chevron). A bigger control (a slider, segments) goes [below],
/// folding away when it's null. With [onTap] the whole row is the target.
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    required this.label,
    this.icon,
    this.tint = Toon.blue,
    this.note,
    this.trailing,
    this.below,
    this.onTap,
  });

  /// On / off: the row flips [value] wherever it's tapped. [switchKey]
  /// names the switch.
  factory SettingsRow.toggle({
    Key? key,
    Key? switchKey,
    required String label,
    IconData? icon,
    Color tint = Toon.blue,
    String? note,
    required bool value,
    required ValueChanged<bool> onChanged,
    Widget? below,
  }) => SettingsRow(
    key: key,
    label: label,
    icon: icon,
    tint: tint,
    note: note,
    below: below,
    onTap: () {
      Haptics.tick();
      onChanged(!value);
    },
    trailing: ToonSwitch(key: switchKey, value: value, onChanged: onChanged, label: label),
  );

  /// Opens something: a chevron on the right.
  factory SettingsRow.link({
    Key? key,
    required String label,
    IconData? icon,
    Color tint = Toon.blue,
    String? note,
    String? value,
    required VoidCallback onTap,
  }) => SettingsRow(
    key: key,
    label: label,
    icon: icon,
    tint: tint,
    note: note,
    onTap: onTap,
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (value != null) Text(value, style: Toon.text(15, color: Toon.muted)),
        Icon(Icons.chevron_right_rounded, color: Toon.muted),
      ],
    ),
  );

  final String label;
  final IconData? icon;
  final Color tint;
  final String? note;
  final Widget? trailing;
  final Widget? below;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final top = Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Row(
        children: [
          if (icon != null) ...[IconTile(icon!, tint), const SizedBox(width: Toon.gap12)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(label, style: Toon.label),
                if (note != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(note!, style: Toon.note),
                  ),
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: Toon.gap8), trailing!],
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (onTap == null) top else Tappable(onTap: onTap, radius: 0, sound: false, child: top),
        // Folds open and shut (a volume under its switch).
        Fold(
          child: below == null
              ? null
              : Padding(padding: const EdgeInsets.fromLTRB(12, 0, 12, 12), child: below),
        ),
      ],
    );
  }
}

/// Folds open when it has a [child] and shut when it has none (a volume
/// under its switch, a note that comes and goes). What was in it stays while
/// it shuts, fading as it goes, so there's never an empty box closing.
class Fold extends StatefulWidget {
  const Fold({super.key, required this.child});

  final Widget? child;

  @override
  State<Fold> createState() => _FoldState();
}

class _FoldState extends State<Fold> with SingleTickerProviderStateMixin {
  late final _open = AnimationController(
    vsync: this,
    duration: Motion.normal,
    value: widget.child == null ? 0 : 1,
  );
  late final _height = CurvedAnimation(parent: _open, curve: Motion.ease, reverseCurve: Motion.ease.flipped);
  late final _fade = CurvedAnimation(parent: _open, curve: const Interval(0.4, 1));

  /// What's in it, kept while it shuts.
  late var _last = widget.child;

  @override
  void didUpdateWidget(Fold old) {
    super.didUpdateWidget(old);
    final open = widget.child != null;
    if (open) _last = widget.child;
    if (open == (old.child != null)) return;
    if (Motion.reduce) {
      _open.value = open ? 1 : 0;
      if (!open) _last = null;
    } else if (open) {
      _open.forward();
    } else {
      _open.reverse().whenComplete(() {
        if (mounted && widget.child == null) setState(() => _last = null);
      });
    }
  }

  @override
  void dispose() {
    _height.dispose();
    _fade.dispose();
    _open.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shutting = widget.child == null;
    if (_last == null) return const SizedBox(width: double.infinity);
    return SizeTransition(
      sizeFactor: _height,
      alignment: Alignment.topCenter,
      child: FadeTransition(
        opacity: _fade,
        child: IgnorePointer(
          ignoring: shutting,
          child: ExcludeFocus(
            excluding: shutting,
            child: ExcludeSemantics(
              excluding: shutting,
              // What's in it may grow or shrink while it's open.
              child: AnimatedSize(
                duration: Motion.size(Motion.normal),
                curve: Motion.ease,
                alignment: Alignment.topCenter,
                child: _last,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// An icon on a small coloured tile (a settings row, a list's leading).
class IconTile extends StatelessWidget {
  const IconTile(this.icon, this.color, {super.key, this.size = 34});

  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(size * 0.3),
      border: Border.all(color: Toon.ink, width: 2),
    ),
    child: Icon(icon, size: size * 0.6, color: Toon.on(color)),
  );
}

/// A text field in a panel, with a ✕ to clear it once there's something
/// in it; Done on the keyboard puts the keyboard away.
class ToonField extends StatefulWidget {
  const ToonField({
    super.key,
    required this.controller,
    this.fieldKey,
    this.hint,
    this.maxLength,
    this.onChanged,
    this.onSubmitted,
    this.capitalization = TextCapitalization.none,
    this.action = TextInputAction.done,
    this.size = 20,
    this.autofocus = false,
  });

  final TextEditingController controller;

  /// The [TextField]'s own key (tests type into it).
  final Key? fieldKey;
  final String? hint;
  final int? maxLength;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final TextCapitalization capitalization;
  final TextInputAction action;
  final double size;
  final bool autofocus;

  @override
  State<ToonField> createState() => _ToonFieldState();
}

class _ToonFieldState extends State<ToonField> {
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(_changed);
    widget.controller.addListener(_changed);
  }

  @override
  void didUpdateWidget(ToonField old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_changed);
      widget.controller.addListener(_changed);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    _focus.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final filled = widget.controller.text.isNotEmpty;
    return AnimatedContainer(
      duration: Motion.of(Motion.fast),
      margin: const EdgeInsets.only(bottom: 3),
      padding: const EdgeInsets.only(left: 12, right: 4),
      // The outline turns blue while you type.
      decoration: Toon.box(Toon.card, shadow: 3).copyWith(
        border: Border.all(color: _focus.hasFocus ? Toon.blue : Toon.ink, width: Toon.outline),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              key: widget.fieldKey,
              controller: widget.controller,
              focusNode: _focus,
              autofocus: widget.autofocus,
              maxLength: widget.maxLength,
              textCapitalization: widget.capitalization,
              textInputAction: widget.action,
              style: Toon.text(widget.size, color: Toon.fg),
              cursorColor: Toon.fg,
              decoration: InputDecoration(border: InputBorder.none, counterText: '', hintText: widget.hint),
              onChanged: widget.onChanged,
              onSubmitted: (v) {
                _focus.unfocus();
                widget.onSubmitted?.call(v);
              },
            ),
          ),
          // Always there (faded out when empty), so typing never reflows.
          AnimatedOpacity(
            duration: Motion.of(Motion.fast),
            opacity: filled ? 1 : 0,
            child: IgnorePointer(
              ignoring: !filled,
              child: Tooltip(
                message: 'Clear',
                child: Tappable(
                  key: const Key('clear field'),
                  radius: 16,
                  onTap: () {
                    widget.controller.clear();
                    widget.onChanged?.call('');
                    _focus.requestFocus();
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Icon(Icons.cancel_rounded, size: 20, color: Toon.muted),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// How far along: an outlined bar that fills (easing to each new value).
class ToonMeter extends StatelessWidget {
  const ToonMeter({super.key, required this.value, this.color = Toon.green, this.height = 12});

  /// 0 to 1.
  final double value;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) => Container(
    height: height,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: Toon.grey,
      borderRadius: BorderRadius.circular(height / 2),
      border: Border.all(color: Toon.ink, width: 2),
    ),
    child: TweenAnimationBuilder<double>(
      tween: Tween(end: value.clamp(0.0, 1.0)),
      duration: Motion.of(const Duration(milliseconds: 450)),
      curve: Motion.ease,
      builder: (context, v, _) => FractionallySizedBox(
        alignment: Alignment.centerLeft,
        widthFactor: v,
        child: ColoredBox(color: color),
      ),
    ),
  );
}

/// A button's label while what it sent is on its way: the dots hop in
/// its place and the label keeps its room, so the button doesn't change
/// size. On the control that was pressed (the others just wait), so it's
/// plain the tap was heard.
class Pending extends StatelessWidget {
  const Pending({super.key, required this.on, required this.child});

  final bool on;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.center,
    children: [
      // Hidden, not removed: its size is the button's.
      Visibility.maintain(visible: !on, child: child),
      if (on) const ToonSpinner(key: Key('pending'), size: 6),
    ],
  );
}

/// Waiting: three dots in Duel's colours taking turns to hop. (Still, with
/// motion reduced.) In place of Material's spinning ring.
class ToonSpinner extends StatefulWidget {
  const ToonSpinner({super.key, this.size = 12});

  /// One dot's width.
  final double size;

  @override
  State<ToonSpinner> createState() => _ToonSpinnerState();
}

class _ToonSpinnerState extends State<ToonSpinner> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));

  @override
  void initState() {
    super.initState();
    if (!Motion.reduce) _c.repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  static const _colors = [Toon.yellow, Toon.red, Toon.blue];

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    return Semantics(
      label: 'Loading',
      child: RepaintBoundary(
        child: SizedBox(
          width: s * 4.2,
          height: s * 2,
          child: AnimatedBuilder(
            animation: _c,
            builder: (context, _) => Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < 3; i++)
                  Transform.translate(
                    offset: Offset(0, -s * 0.9 * _hop((_c.value - i * 0.16) % 1)),
                    child: Container(
                      width: s,
                      height: s,
                      decoration: BoxDecoration(
                        color: _colors[i],
                        shape: BoxShape.circle,
                        border: Border.all(color: Toon.ink, width: s > 9 ? 2 : 1.5),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Up and down in the first half of the beat, resting for the second.
  static double _hop(double t) => t > 0.5 ? 0 : 4 * (t * 2) * (1 - t * 2);
}

/// Nothing here yet, or it didn't load: an icon, a line or two, and
/// (maybe) the one thing to do about it. In place of a blank screen.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.line, this.action, this.tint});

  final IconData icon;
  final String title;
  final String? line;

  /// Try again, Add a friend...
  final Widget? action;
  final Color? tint;

  @override
  Widget build(BuildContext context) => Appear(
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: Toon.gap24, vertical: Toon.gap20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconTile(icon, tint ?? Toon.grey, size: 52),
          const SizedBox(height: Toon.gap12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: Toon.text(18, weight: FontWeight.w700),
          ),
          if (line != null) ...[
            const SizedBox(height: Toon.gap4),
            Text(line!, textAlign: TextAlign.center, style: Toon.note.copyWith(fontSize: 14)),
          ],
          if (action != null) ...[const SizedBox(height: Toon.gap16), action!],
        ],
      ),
    ),
  );
}

/// A dialog's panel in Duel's look: a title, what it says, then its
/// buttons in a row (the one that goes ahead last, in colour).
class ToonDialog extends StatelessWidget {
  const ToonDialog({
    super.key,
    this.icon,
    this.tint,
    required this.title,
    this.body,
    this.child,
    this.actions = const [],
  });

  final IconData? icon;
  final Color? tint;
  final String title;
  final String? body;

  /// Anything more under the words (a field, a list).
  final Widget? child;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: Colors.transparent,
    elevation: 0,
    shape: const RoundedRectangleBorder(),
    insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
    child: ToonBox(
      color: Toon.paper,
      radius: 20,
      padding: const EdgeInsets.all(20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (icon != null) ...[
              Center(child: IconTile(icon!, tint ?? Toon.yellow, size: 48)),
              const SizedBox(height: Toon.gap12),
            ],
            Text(
              title,
              textAlign: TextAlign.center,
              style: Toon.text(22, weight: FontWeight.w700),
            ),
            if (body != null) ...[
              const SizedBox(height: Toon.gap8),
              Text(
                body!,
                textAlign: TextAlign.center,
                style: Toon.text(16, weight: FontWeight.w500).copyWith(height: 1.25),
              ),
            ],
            if (child != null) ...[const SizedBox(height: Toon.gap12), child!],
            if (actions.isNotEmpty) ...[
              const SizedBox(height: Toon.gap16),
              Row(
                children: [
                  for (final (i, a) in actions.indexed) ...[
                    if (i > 0) const SizedBox(width: 10),
                    Expanded(child: a),
                  ],
                ],
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

/// A short notice at the bottom (replacing the one showing): plain, or on
/// [color] with an [icon] (green: done; red: it didn't work).
void toonSnack(BuildContext context, String text, {Color? color, IconData? icon, Duration? duration}) {
  final fg = color == null ? null : Toon.on(color);
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        backgroundColor: color,
        // A quick "can't do that" over the buttons it's about: [duration] shortens it.
        duration: duration ?? const Duration(seconds: 4),
        content: Row(
          children: [
            if (icon != null) ...[Icon(icon, size: 20, color: fg ?? Toon.yellow), const SizedBox(width: 8)],
            Expanded(
              child: Text(
                text,
                style: color == null ? null : Toon.text(16, weight: FontWeight.w700, color: fg),
              ),
            ),
          ],
        ),
      ),
    );
}
