import 'package:flutter/material.dart';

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

/// A heading inside a tab, with an optional note beside it.
class ModHeading extends StatelessWidget {
  const ModHeading(this.title, {super.key, this.note});

  final String title;
  final String? note;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 14, 2, 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Flexible(
          child: Text(title, style: Toon.text(19, weight: FontWeight.w700)),
        ),
        if (note != null) ...[
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              note!,
              textAlign: TextAlign.right,
              style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
            ),
          ),
        ],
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
}) {
  final field = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        key: const Key('mod confirm'),
        backgroundColor: Toon.paper,
        title: Text(title, style: Toon.text(20, weight: FontWeight.w700)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(text, style: Toon.text(15, weight: FontWeight.w500)),
            if (reason)
              TextField(
                key: const Key('mod reason'),
                controller: field,
                maxLength: 140,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: needReason ? 'Why? (goes in the log)' : 'Why? (optional)',
                ),
              ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          TextButton(
            key: const Key('mod go'),
            onPressed: needReason && field.text.trim().isEmpty
                ? null
                : () => Navigator.of(context).pop(field.text.trim()),
            child: Text(go),
          ),
        ],
      ),
    ),
  );
}

/// Runs [act] and says how it went in a snack bar.
Future<void> runAction(BuildContext context, Future<Doc> Function() act, String done) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await act();
    messenger.showSnackBar(SnackBar(content: Text(done)));
  } on Object catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('$e')));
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
          ? const CircularProgressIndicator()
          : Text(
              error ?? 'Nothing here yet.',
              key: const Key('mod error'),
              textAlign: TextAlign.center,
              style: Toon.text(16, weight: FontWeight.w500, color: Toon.muted),
            ),
    ),
  );
}
