import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/avatars/faces.dart';
import '../../core/online/party.dart';
import '../../core/theme/toon.dart';
import '../../core/web/desktop.dart';

// --- Words for numbers ------------------------------------------------------------

/// 1234567 -> 1.2M, 12345 -> 12.3k.
String compact(num n) {
  final a = n.abs();
  if (a >= 1e9) return '${(n / 1e9).toStringAsFixed(1)}B';
  if (a >= 1e6) return '${(n / 1e6).toStringAsFixed(1)}M';
  if (a >= 1e4) return '${(n / 1e3).toStringAsFixed(1)}k';
  return chips(n.round());
}

String bytes(num b) {
  if (b >= 1 << 30) return '${(b / (1 << 30)).toStringAsFixed(2)} GiB';
  if (b >= 1 << 20) return '${(b / (1 << 20)).toStringAsFixed(1)} MiB';
  if (b >= 1 << 10) return '${(b / (1 << 10)).toStringAsFixed(0)} KiB';
  return '${b.round()} B';
}

/// A metric's amount in its unit.
String amount(num? n, String unit) => n == null
    ? '—'
    : switch (unit) {
        'bytes' => bytes(n),
        'seconds' => '${compact(n)} vCPU-s',
        'gibSeconds' => '${compact(n)} GiB-s',
        _ => compact(n),
      };

/// How long ago [ms] was (or how long [ms] lasts, with [span]).
String ago(int? ms, {DateTime? now, bool span = false}) {
  if (ms == null) return '—';
  final d = span ? ms : (now ?? DateTime.now()).millisecondsSinceEpoch - ms;
  final s = (d / 1000).round();
  final text = s < 0
      ? 'soon'
      : s < 60
      ? '${s}s'
      : s < 3600
      ? '${s ~/ 60}m'
      : s < 86400
      ? '${s ~/ 3600}h ${(s % 3600) ~/ 60}m'
      : '${s ~/ 86400}d ${(s % 86400) ~/ 3600}h';
  return span || s < 0 ? text : '$text ago';
}

/// How long until [ms] ("23h 10m"), or "until lifted" for 0.
String left(Object? ms, {DateTime? now}) {
  final until = asInt(ms) ?? 0;
  if (until == 0) return 'until lifted';
  final d = until - (now ?? DateTime.now()).millisecondsSinceEpoch;
  return d <= 0 ? 'over' : '${ago(d, span: true)} left';
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// A date: `Dec 15`.
String day(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${_months[d.month - 1]} ${d.day}';
}

/// `2026-12-15` -> `15`.
String dayOfMonth(String day) => day.split('-').last.replaceFirst(RegExp('^0'), '');

/// The first few letters of a uid.
String short(Object? uid) {
  final s = '${uid ?? ''}';
  return s.length > 8 ? '${s.substring(0, 6)}…' : s;
}

int? asInt(Object? v) => v is int ? v : (v is num ? v.round() : null);
num? asNum(Object? v) => v is num ? v : null;
List<Doc> docs(Object? v) => [for (final x in (v as List?) ?? const []) (x as Map).cast<String, Object?>()];
Doc doc(Object? v) => v is Map ? v.cast<String, Object?>() : const {};

/// What someone is doing, in words.
String doing(Object? d) {
  final m = doc(d);
  final game = m['game'] is String ? ' · ${m['game']}' : '';
  return switch (m['kind']) {
    'party' => 'In a party$game',
    'match' => 'Playing$game',
    'cash' => 'Cash table${m['id'] is String ? ' · ${m['id']}' : ''}',
    'bj' => 'Blackjack${m['id'] is String ? ' · ${m['id']}' : ''}',
    'bot' => 'Bot game$game',
    'menu' => 'In the menus',
    'home' || null => 'Home',
    final k => '$k$game',
  };
}

/// What someone last did, for a player who isn't on now.
String didLast(Object? d) {
  final m = doc(d);
  final game = m['game'] is String ? ' ${m['game']}' : '';
  final id = m['id'] is String ? ' · ${m['id']}' : '';
  return switch (m['kind']) {
    'party' => 'Last in a party${game.isEmpty ? '' : ' ·$game'}',
    'match' => game.isEmpty ? 'Last played online' : 'Last played$game online',
    'cash' => 'Last at a cash table$id',
    'bj' => 'Last at Blackjack$id',
    'bot' => game.isEmpty ? 'Last played a bot game' : 'Last played$game with bots',
    'menu' => 'Last in the menus',
    'home' || null => 'Last on home',
    final k => 'Last: $k$game',
  };
}

/// On the app right now: seen lately (hellos come every 2 min) and not
/// away, as the referee counts someone present.
bool isLive(Doc p) {
  final seen = asInt(p['seen']);
  return p['away'] != true && seen != null && DateTime.now().millisecondsSinceEpoch - seen < 4 * 60 * 1000;
}

/// A row's fill when something's stuck: a solid pink, so its text stays
/// readable (a see-through fill shows the box's shadow through it).
Color stuckTint() => Color.alphaBlend(Toon.red.withValues(alpha: 0.3), Toon.card);

// --- Widgets ------------------------------------------------------------------------

/// A heading inside a tab, with an optional note beside it (under it
/// when there's no room beside).
class ModHeading extends StatelessWidget {
  const ModHeading(this.title, {super.key, this.note});

  final String title;
  final String? note;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 16, 2, 8),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.end,
      spacing: 12,
      runSpacing: 2,
      children: [
        Text(title, style: Toon.text(19, weight: FontWeight.w700)),
        if (note != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Text(
              note!,
              style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
            ),
          ),
      ],
    ),
  );
}

/// Details that matter less, folded away under a plain heading until
/// tapped (open from the start with [open]).
class ModMore extends StatefulWidget {
  const ModMore({super.key, required this.title, this.note, required this.children, this.open = false});

  final String title;
  final String? note;
  final List<Widget> children;
  final bool open;

  @override
  State<ModMore> createState() => _ModMoreState();
}

class _ModMoreState extends State<ModMore> {
  late var _open = widget.open;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 14),
      GestureDetector(
        key: Key('mod more ${widget.title}'),
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _open = !_open),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 6),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: Toon.grey, width: 1.5)),
          ),
          child: Row(
            children: [
              Icon(_open ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: Toon.muted),
              const SizedBox(width: 4),
              Text(
                widget.title,
                style: Toon.text(16, weight: FontWeight.w700, color: Toon.muted),
              ),
              if (widget.note != null) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    widget.note!,
                    textAlign: TextAlign.right,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
                  ),
                ),
              ],
            ],
          ),
        ),
      ).clickable,
      if (_open) ...widget.children,
    ],
  );
}

/// Counts by name as small chips, most first ("android 6", "1.8.1 4").
class CountChips extends StatelessWidget {
  const CountChips({super.key, required this.title, required this.counts, this.name});

  final String title;
  final Object? counts;
  final String Function(String)? name;

  @override
  Widget build(BuildContext context) {
    final entries = doc(counts).entries.toList()
      ..sort((a, b) => (asInt(b.value) ?? 0).compareTo(asInt(a.value) ?? 0));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ModHeading(title),
        if (entries.isEmpty)
          Text('—', style: Toon.text(14, color: Toon.muted))
        else
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final e in entries)
                ToonBox(
                  shadow: 2,
                  radius: 10,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  child: Text('${name?.call(e.key) ?? e.key}  ${e.value}', style: Toon.text(14)),
                ),
            ],
          ),
      ],
    );
  }
}

/// Parts side by side in pairs when there's room (on its side), else one
/// under another.
class ModPairs extends StatelessWidget {
  const ModPairs({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      if (box.maxWidth < 560) {
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
      }
      return Column(
        children: [
          for (var i = 0; i < children.length; i += 2)
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: children[i]),
                const SizedBox(width: 16),
                Expanded(child: i + 1 < children.length ? children[i + 1] : const SizedBox()),
              ],
            ),
        ],
      );
    },
  );
}

/// A number with its label: tiles laid out in a [Wrap].
class StatTile extends StatelessWidget {
  const StatTile(this.label, this.value, {super.key, this.color, this.width = 150});

  final String label;
  final String value;
  final Color? color;
  final double width;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: ToonBox(
      color: color,
      shadow: 3,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Toon.text(13, weight: FontWeight.w500),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(value, style: Toon.text(22, weight: FontWeight.w700)),
          ),
        ],
      ),
    ),
  );
}

/// Tiles that fill the width: two to a row on a phone, more on its side.
class StatGrid extends StatelessWidget {
  const StatGrid({super.key, required this.tiles});

  final List<(String, String, Color?)> tiles;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final per = (box.maxWidth / 160).floor().clamp(2, 5);
      final w = (box.maxWidth - 10 * (per - 1)) / per;
      return Wrap(
        spacing: 10,
        runSpacing: 6,
        children: [for (final (l, v, c) in tiles) StatTile(l, v, color: c, width: w)],
      );
    },
  );
}

/// A small coloured label: "stuck", "estimate", "mod".
class Tag extends StatelessWidget {
  const Tag(this.text, {super.key, this.color = Toon.yellow});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(left: 6),
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: Toon.ink, width: 1.5),
    ),
    child: Text(
      text,
      style: Toon.text(12, weight: FontWeight.w700, color: Toon.on(color)),
    ),
  );
}

/// A row in a list: [title] (with tags), [lines] under it, a face or icon
/// on the left, and an action button on the right.
class ModRow extends StatelessWidget {
  const ModRow({
    super.key,
    required this.title,
    this.tags = const [],
    this.lines = const [],
    this.leading,
    this.trailing,
    this.onTap,
    this.color,
  });

  final String title;
  final List<Widget> tags;
  final List<String> lines;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: ToonBox(
        color: color,
        shadow: 3,
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        child: Row(
          children: [
            if (leading != null) ...[leading!, const SizedBox(width: 10)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    runSpacing: 4,
                    children: [
                      Text(title, style: Toon.text(16, weight: FontWeight.w700)),
                      ...tags,
                    ],
                  ),
                  for (final l in lines) ...[
                    const SizedBox(height: 3),
                    Text(l, style: Toon.text(13, weight: FontWeight.w500)),
                  ],
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 8), trailing!],
          ],
        ),
      ),
    ).clickable,
  );
}

/// A small button for a row's action.
class RowButton extends StatelessWidget {
  const RowButton(this.label, {super.key, required this.onPressed, this.color = Toon.red});

  final String label;
  final VoidCallback? onPressed;
  final Color color;

  @override
  Widget build(BuildContext context) => ToonButton(
    color: color,
    radius: 10,
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    onPressed: onPressed,
    child: Text(label, style: Toon.text(14)),
  );
}

/// A player's face from their `face` JSON (a plain head without one).
Widget faceOf(Object? face, {double size = 38}) {
  Avatar avatar;
  try {
    avatar = face is Map ? Avatar.fromJson(face.cast<String, dynamic>()) : const Avatar();
  } on Object {
    avatar = const Avatar();
  }
  return Face.of(avatar, size: size);
}

/// A field in the desk's look: a card with an outline.
InputDecoration modInput(String hint, {IconData? icon, Widget? suffix}) {
  OutlineInputBorder border(Color c, double w) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: BorderSide(color: c, width: w),
  );
  return InputDecoration(
    hintText: hint,
    hintStyle: Toon.text(15, weight: FontWeight.w500, color: Toon.muted),
    prefixIcon: icon == null ? null : Icon(icon, color: Toon.muted),
    suffixIcon: suffix,
    isDense: true,
    filled: true,
    fillColor: Toon.card,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    border: border(Toon.ink, 2),
    enabledBorder: border(Toon.ink, 2),
    focusedBorder: border(Toon.blue, 2.5),
    counterStyle: Toon.text(11, weight: FontWeight.w500, color: Toon.muted),
  );
}

/// On or off: a knob that slides across.
class ModSwitch extends StatelessWidget {
  const ModSwitch({super.key, required this.value, required this.onChanged});

  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Semantics(
    toggled: value,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onChanged(!value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOut,
        width: 54,
        height: 32,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: value ? Toon.green : Toon.grey,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Toon.ink, width: 2),
        ),
        child: AnimatedAlign(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOut,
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
    ).clickable,
  );
}

/// One of a few: small buttons side by side, the picked one yellow.
class ModChoice<T> extends StatelessWidget {
  const ModChoice({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.name,
  });

  final List<(String label, T value)> options;
  final T value;
  final ValueChanged<T> onChanged;

  /// For keys: `mod <name> <value>`.
  final String? name;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final (label, v) in options)
        ToonButton(
          key: name == null ? null : Key('mod $name $v'),
          color: v == value ? Toon.yellow : Toon.card,
          radius: 10,
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          onPressed: () => onChanged(v),
          child: Text(label, style: Toon.text(14)),
        ),
    ],
  );
}

/// Slides and fades in when it first shows (a new row in a list).
class Appear extends StatelessWidget {
  const Appear({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: const Duration(milliseconds: 220),
    curve: Curves.easeOutCubic,
    builder: (context, t, child) => Opacity(
      opacity: t,
      child: Transform.translate(offset: Offset(0, 8 * (1 - t)), child: child),
    ),
    child: child,
  );
}

/// An id to copy: the start of it, and a tap puts all of it on the
/// clipboard.
class CopyId extends StatelessWidget {
  const CopyId(this.id, {super.key, this.label});

  final String id;
  final String? label;

  @override
  Widget build(BuildContext context) => GestureDetector(
    key: Key('mod copy $id'),
    behavior: HitTestBehavior.opaque,
    onTap: () {
      unawaited(Clipboard.setData(ClipboardData(text: id)));
      modToast(Overlay.of(context, rootOverlay: true), 'Copied ${label ?? 'the id'}', seconds: 2);
    },
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: Toon.grey.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              short(id),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Toon.text(13, weight: FontWeight.w600),
            ),
          ),
          const SizedBox(width: 5),
          Icon(Icons.copy_rounded, size: 14, color: Toon.muted),
        ],
      ),
    ),
  ).clickable;
}

/// What the moderator said in [askAction].
class Asked<T> {
  const Asked(this.reason, this.choice, this.tick, this.text);

  /// Why ('' if none).
  final String reason;

  /// Which of the choices.
  final T? choice;

  /// The tick box, if there was one.
  final bool tick;

  /// The second field, if there was one.
  final String text;
}

/// Asks before an action: [title], what it does in [text], then (each
/// optional) a pick from [choices], a second field ([field]: its hint), a
/// tick box ([tick]) and why ([reason]; required with [needReason]).
/// Null: cancelled.
Future<Asked<T>?> askAction<T>(
  BuildContext context, {
  required String title,
  required String text,
  String go = 'Do it',
  Color color = Toon.red,
  IconData icon = Icons.help_rounded,
  bool reason = true,
  bool needReason = false,
  String? reasonHint,
  List<(String, T)> choices = const [],
  T? choice,
  String? field,
  bool Function(String text)? fieldOk,
  TextInputType? fieldKeys,
  List<TextInputFormatter>? fieldFormat,
  String Function(String text)? goFor,
  String? tick,
}) {
  final why = TextEditingController();
  final other = TextEditingController();
  var picked = choice ?? (choices.isEmpty ? null : choices.first.$2);
  var ticked = false;
  return showDialog<Asked<T>>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        final ready =
            (!needReason || why.text.trim().isNotEmpty) &&
            (field == null || (fieldOk?.call(other.text.trim()) ?? other.text.trim().isNotEmpty));
        return Dialog(
          key: const Key('mod confirm'),
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: ToonBox(
              color: Toon.paper,
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: color,
                            shape: BoxShape.circle,
                            border: Border.all(color: Toon.ink, width: 2),
                          ),
                          child: Icon(icon, size: 20, color: Toon.on(color)),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
                              title,
                              style: Toon.text(20, weight: FontWeight.w700, color: Toon.fg),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      text,
                      style: Toon.text(15, weight: FontWeight.w500, color: Toon.fg),
                    ),
                    if (choices.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      ModChoice<T>(
                        name: 'pick',
                        options: choices,
                        value: picked as T,
                        onChanged: (v) => setState(() => picked = v),
                      ),
                    ],
                    if (field != null) ...[
                      const SizedBox(height: 12),
                      TextField(
                        key: const Key('mod field'),
                        controller: other,
                        autofocus: true,
                        keyboardType: fieldKeys,
                        inputFormatters: fieldFormat,
                        style: Toon.text(16, color: Toon.fg),
                        decoration: modInput(field),
                        onChanged: (_) => setState(() {}),
                      ),
                    ],
                    if (tick != null) ...[
                      const SizedBox(height: 10),
                      GestureDetector(
                        key: const Key('mod tick'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(() => ticked = !ticked),
                        child: Row(
                          children: [
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 120),
                              width: 24,
                              height: 24,
                              decoration: BoxDecoration(
                                color: ticked ? Toon.green : Toon.card,
                                borderRadius: BorderRadius.circular(7),
                                border: Border.all(color: Toon.ink, width: 2),
                              ),
                              child: ticked
                                  ? const Icon(Icons.check_rounded, size: 18, color: Toon.inkLight)
                                  : null,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                tick,
                                style: Toon.text(15, weight: FontWeight.w500, color: Toon.fg),
                              ),
                            ),
                          ],
                        ),
                      ).clickable,
                    ],
                    if (reason) ...[
                      const SizedBox(height: 12),
                      TextField(
                        key: const Key('mod reason'),
                        controller: why,
                        maxLength: 140,
                        style: Toon.text(16, color: Toon.fg),
                        onChanged: (_) => setState(() {}),
                        decoration: modInput(
                          reasonHint ?? (needReason ? 'Why? (goes in the log)' : 'Why? (optional)'),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: ToonButton(
                            key: const Key('mod cancel'),
                            color: Toon.card,
                            onPressed: () => Navigator.of(context).pop(),
                            child: Center(child: Text('Cancel', style: Toon.text(16))),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ToonButton(
                            key: const Key('mod go'),
                            color: color,
                            onPressed: ready
                                ? () => Navigator.of(
                                    context,
                                  ).pop(Asked<T>(why.text.trim(), picked, ticked, other.text.trim()))
                                : null,
                            child: Center(
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(goFor?.call(other.text.trim()) ?? go, style: Toon.text(16)),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}

/// Asks before an action ([title], what it does in [text]). With [reason]
/// the moderator says why (required if [needReason]). Null: cancelled;
/// else the reason ('' if none).
Future<String?> confirmAction(
  BuildContext context, {
  required String title,
  required String text,
  String go = 'Do it',
  bool reason = true,
  bool needReason = false,
  Color color = Toon.red,
  IconData icon = Icons.help_rounded,
}) async => (await askAction<void>(
  context,
  title: title,
  text: text,
  go: go,
  reason: reason,
  needReason: needReason,
  color: color,
  icon: icon,
))?.reason;

/// Runs [act] and says how it went in a toast over everything (a sheet
/// too); with [undo], the toast offers to take it back for a few seconds.
/// Whether it went through.
Future<bool> runAction(
  BuildContext context,
  Future<Doc> Function() act,
  String done, {
  Future<void> Function()? undo,
}) async {
  final overlay = Overlay.of(context, rootOverlay: true);
  try {
    await act();
  } on Object catch (e) {
    modToast(overlay, '$e', bad: true);
    return false;
  }
  modToast(
    overlay,
    done,
    undo: undo == null
        ? null
        : () async {
            try {
              await undo();
              modToast(overlay, 'Undone', seconds: 2);
            } on Object catch (e) {
              modToast(overlay, 'Couldn’t undo: $e', bad: true);
            }
          },
  );
  return true;
}

OverlayEntry? _toast;

/// A line at the foot of the screen, over sheets and dialogs, that goes by
/// itself; the one before it goes at once.
void modToast(OverlayState overlay, String text, {VoidCallback? undo, bool bad = false, int? seconds}) {
  if (!overlay.mounted) return;
  _toast?.remove();
  late final OverlayEntry entry;
  void close() {
    if (_toast == entry) {
      entry.remove();
      _toast = null;
    }
  }

  entry = OverlayEntry(
    builder: (context) => _Toast(
      text: text,
      bad: bad,
      seconds: seconds ?? (undo != null ? 7 : 4),
      onDone: close,
      undo: undo == null
          ? null
          : () {
              close();
              undo();
            },
    ),
  );
  _toast = entry;
  overlay.insert(entry);
}

class _Toast extends StatefulWidget {
  const _Toast({
    required this.text,
    required this.bad,
    required this.seconds,
    required this.onDone,
    this.undo,
  });

  final String text;
  final bool bad;
  final int seconds;
  final VoidCallback onDone;
  final VoidCallback? undo;

  @override
  State<_Toast> createState() => _ToastState();
}

class _ToastState extends State<_Toast> with SingleTickerProviderStateMixin {
  /// Its whole life: slides in, waits, slides out.
  late final _life =
      AnimationController(
          vsync: this,
          duration: Duration(seconds: widget.seconds),
        )
        ..forward().whenCompleteOrCancel(() {
          if (mounted) widget.onDone();
        });

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final edge = 0.25 / widget.seconds;
    final pad = MediaQuery.paddingOf(context);
    return Positioned(
      left: pad.left + 12,
      right: pad.right + 12,
      bottom: pad.bottom + MediaQuery.viewInsetsOf(context).bottom + 12,
      child: AnimatedBuilder(
        animation: _life,
        builder: (context, child) {
          final t = _life.value;
          final shown = Curves.easeOut.transform(
            (t < edge ? t / edge : (t > 1 - edge ? (1 - t) / edge : 1.0)).clamp(0, 1),
          );
          return Opacity(
            opacity: shown,
            child: Transform.translate(offset: Offset(0, 14 * (1 - shown)), child: child),
          );
        },
        child: Align(
          alignment: Alignment.bottomCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Material(
              type: MaterialType.transparency,
              child: GestureDetector(
                onTap: widget.onDone,
                child: Container(
                  key: const Key('mod toast'),
                  padding: const EdgeInsets.fromLTRB(14, 9, 10, 9),
                  decoration: BoxDecoration(
                    color: Toon.inkLight,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Toon.light.withValues(alpha: 0.35), width: 2),
                    boxShadow: const [
                      BoxShadow(color: Color(0x55000000), blurRadius: 10, offset: Offset(0, 4)),
                    ],
                  ),
                  child: Row(
                    children: [
                      Icon(
                        widget.bad ? Icons.error_rounded : Icons.check_circle_rounded,
                        size: 22,
                        color: widget.bad ? Toon.orange : Toon.green,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          widget.text,
                          style: Toon.text(15, weight: FontWeight.w600, color: Toon.light),
                        ),
                      ),
                      if (widget.undo != null) ...[
                        const SizedBox(width: 8),
                        ToonButton(
                          key: const Key('mod undo'),
                          color: Toon.yellow,
                          radius: 10,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                          onPressed: widget.undo,
                          child: Text('Undo', style: Toon.text(14)),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What a tab shows while it has nothing yet, or when its call failed.
class ModEmpty extends StatelessWidget {
  const ModEmpty({super.key, this.error, this.loading = false});

  final String? error;
  final bool loading;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(24),
    child: Center(
      child: loading && error == null
          ? CircularProgressIndicator(color: Toon.fg, strokeWidth: 3)
          : Text(
              error ?? 'Nothing here yet.',
              key: const Key('mod error'),
              textAlign: TextAlign.center,
              style: Toon.text(16, weight: FontWeight.w500, color: Toon.muted),
            ),
    ),
  );
}

/// Nothing to show, said kindly: an icon, a line, and what that means.
class ModBlank extends StatelessWidget {
  const ModBlank(this.title, {super.key, this.note, this.icon = Icons.inbox_rounded});

  final String title;
  final String? note;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 12),
    child: Column(
      children: [
        Icon(icon, size: 34, color: Toon.muted),
        const SizedBox(height: 6),
        Text(
          title,
          textAlign: TextAlign.center,
          style: Toon.text(16, weight: FontWeight.w600, color: Toon.muted),
        ),
        if (note != null) ...[
          const SizedBox(height: 2),
          Text(
            note!,
            textAlign: TextAlign.center,
            style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
          ),
        ],
      ],
    ),
  );
}
