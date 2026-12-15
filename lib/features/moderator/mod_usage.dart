import 'dart:math';

import 'package:flutter/material.dart';

import '../../core/online/party.dart';
import '../../core/theme/toon.dart';
import 'mod_bits.dart';
import '../../core/web/desktop.dart';

/// Usage against Google's free tier: the outlook, a bar per limit, the
/// last 14 days, and (folded away) the server's own details.
class UsageTab extends StatelessWidget {
  const UsageTab({super.key, required this.data});

  final Doc data;

  @override
  Widget build(BuildContext context) {
    final outlook = doc(data['outlook']);
    final level = '${outlook['level'] ?? 'low'}';
    final metrics = docs(data['metrics']);
    final exact = data['exact'] == true;
    final color = switch (level) {
      'high' => Toon.red,
      'medium' => Toon.yellow,
      _ => Toon.green,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ToonBox(
          key: const Key('mod outlook'),
          color: color,
          child: Row(
            children: [
              Icon(switch (level) {
                'high' => Icons.warning_rounded,
                'medium' => Icons.trending_up_rounded,
                _ => Icons.check_circle_rounded,
              }, size: 34),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Needing to go paid: ${level[0].toUpperCase()}${level.substring(1)}',
                      style: Toon.text(18, weight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Text('${outlook['reason'] ?? ''}', style: Toon.text(14, weight: FontWeight.w500)),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: Text(
                '${data['note'] ?? ''}',
                style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
              ),
            ),
            if (!exact) const Tag('Estimates', color: Toon.orange),
          ],
        ),
        const ModHeading('Firestore', note: 'per day (resets midnight Pacific) · storage now'),
        for (final m in metrics.where((m) => m['group'] == 'Firestore')) UsageBar(metric: m),
        const ModHeading('Cloud Run', note: 'this month'),
        for (final m in metrics.where((m) => m['group'] == 'Cloud Run')) UsageBar(metric: m),
        const ModHeading('Last 14 days'),
        DailyChart(
          key: const Key('mod chart firestore'),
          days: docs(data['daily']),
          series: const [('reads', 'Reads'), ('writes', 'Writes')],
        ),
        const SizedBox(height: 10),
        DailyChart(
          key: const Key('mod chart requests'),
          days: docs(data['daily']),
          series: const [('requests', 'Requests')],
        ),
        if (data['server'] is Map)
          ModMore(
            title: 'Server details',
            note: 'instances, speed, errors',
            children: [ServerTab(data: doc(data['server']))],
          ),
      ],
    );
  }
}

/// One number against its free limit: a bar for what's used, a tick for
/// where it's heading, and the projection in words.
class UsageBar extends StatelessWidget {
  const UsageBar({super.key, required this.metric});

  final Doc metric;

  @override
  Widget build(BuildContext context) {
    final m = metric;
    final used = asNum(m['used']);
    final limit = asNum(m['limit']) ?? 1;
    final unit = '${m['unit']}';
    final projected = asNum(m['projected']);
    final ratio = used == null ? 0.0 : (used / limit).toDouble();
    final ahead = projected == null ? null : (projected / limit).toDouble();
    final worst = max(ratio, ahead ?? 0);
    final fill = worst >= 0.8
        ? Toon.red
        : worst >= 0.4
        ? Toon.yellow
        : Toon.green;
    final cross = asInt(m['crossOn']);
    final lines = <String>[
      if (used == null)
        'Not measured: Google gives no number for this'
      else if (m['period'] == 'day') ...[
        'Today so far; on course for ${amount(projected, unit)}',
        'Busiest day ${m['busiestDay'] is String ? dayOfMonthLabel('${m['busiestDay']}') : ''}: '
            '${amount(asNum(m['busiest']), unit)} · 7-day average ${amount(asNum(m['average']), unit)}',
      ] else if (m['period'] == 'month')
        'On course for ${amount(projected, unit)} this month',
      if (used != null && m['period'] != 'now')
        cross == null
            ? 'Not reaching the limit at this rate'
            : cross <= DateTime.now().millisecondsSinceEpoch
            ? 'Over the limit at this rate'
            : 'Would reach the limit around ${day(cross)}',
    ];
    return Padding(
      key: Key('mod usage ${m['id']}'),
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text('${m['label']}', style: Toon.text(16, weight: FontWeight.w700)),
              if (m['exact'] != true && used != null) const Tag('estimate', color: Toon.orange),
              const Spacer(),
              Text(
                '${amount(used, unit)} / ${amount(limit, unit)}',
                style: Toon.text(14, weight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 5),
          SizedBox(
            height: 16,
            child: CustomPaint(
              painter: _BarPainter(ratio: ratio, ahead: ahead, fill: fill, track: Toon.grey, ink: Toon.ink),
            ),
          ),
          const SizedBox(height: 4),
          for (final l in lines)
            Text(
              l,
              style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
            ),
        ],
      ),
    );
  }
}

String dayOfMonthLabel(String d) {
  final p = d.split('-');
  if (p.length != 3) return d;
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${months[int.parse(p[1]) - 1]} ${int.parse(p[2])}';
}

class _BarPainter extends CustomPainter {
  _BarPainter({
    required this.ratio,
    required this.ahead,
    required this.fill,
    required this.track,
    required this.ink,
  });

  final double ratio;
  final double? ahead;
  final Color fill, track, ink;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Radius.circular(size.height / 2);
    final whole = RRect.fromRectAndRadius(Offset.zero & size, r);
    canvas.drawRRect(whole, Paint()..color = track);
    final w = size.width * ratio.clamp(0.0, 1.0);
    if (w > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, max(w, size.height), size.height), r),
        Paint()..color = fill,
      );
    }
    canvas.drawRRect(
      whole,
      Paint()
        ..color = ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    // Where it's heading.
    if (ahead case final a? when a > ratio) {
      final x = size.width * a.clamp(0.0, 1.0);
      canvas.drawLine(
        Offset(x.clamp(2, size.width - 2), -2),
        Offset(x.clamp(2, size.width - 2), size.height + 2),
        Paint()
          ..color = ink
          ..strokeWidth = 2.5,
      );
    }
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.ratio != ratio || old.ahead != ahead || old.fill != fill || old.track != track;
}

/// Bars per day for one or two [series] (their own scale, one axis), a
/// legend for two, and the day you tap spelled out underneath.
class DailyChart extends StatefulWidget {
  const DailyChart({super.key, required this.days, required this.series});

  final List<Doc> days;
  final List<(String key, String label)> series;

  /// Two series, checked for colour-blind separation on the card colours
  /// (light and dark each).
  static Color colorOf(int i) => switch ((i, Toon.dark)) {
    (0, false) => const Color(0xFF3B82E0),
    (0, true) => const Color(0xFF4F98F5),
    (_, false) => const Color(0xFFE06A1F),
    (_, true) => const Color(0xFFE8722A),
  };

  @override
  State<DailyChart> createState() => _DailyChartState();
}

/// Room for the left-hand axis labels; the bars start after it.
const _axis = 34.0;

class _DailyChartState extends State<DailyChart> {
  int? _picked;

  @override
  Widget build(BuildContext context) {
    final days = widget.days;
    final series = widget.series;
    final values = [
      for (final (key, _) in series) [for (final d in days) asNum(d[key]) ?? 0],
    ];
    final top = values.expand((v) => v).fold<num>(0, max);
    final picked = _picked == null || _picked! >= days.length ? days.length - 1 : _picked!;
    final caption = days.isEmpty
        ? 'No days yet'
        : '${dayOfMonthLabel('${days[picked]['day']}')}: '
              '${[for (final (i, (_, label)) in series.indexed) '${chips(values[i][picked].round())} ${label.toLowerCase()}'].join(' · ')}';
    return ToonBox(
      shadow: 3,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(series.map((s) => s.$2).join(' and '), style: Toon.text(15, weight: FontWeight.w700)),
              const Spacer(),
              if (series.length > 1)
                for (final (i, (_, label)) in series.indexed) ...[
                  Container(
                    width: 12,
                    height: 12,
                    margin: const EdgeInsets.only(left: 10, right: 4),
                    decoration: BoxDecoration(
                      color: DailyChart.colorOf(i),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  Text(label, style: Toon.text(13, weight: FontWeight.w500)),
                ],
            ],
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, box) => GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (e) => setState(
                () => _picked = days.isEmpty
                    ? null
                    : ((e.localPosition.dx - _axis) / (box.maxWidth - _axis) * days.length).floor().clamp(
                        0,
                        days.length - 1,
                      ),
              ),
              child: SizedBox(
                height: 130,
                width: box.maxWidth,
                child: CustomPaint(
                  painter: _ChartPainter(
                    values: values,
                    top: top,
                    days: [for (final d in days) dayOfMonth('${d['day']}')],
                    picked: picked,
                    colors: [for (var i = 0; i < series.length; i++) DailyChart.colorOf(i)],
                    grid: Toon.grey,
                    text: Toon.muted,
                    ink: Toon.fg,
                  ),
                ),
              ),
            ).clickable,
          ),
          const SizedBox(height: 6),
          Text(
            caption,
            key: const Key('mod chart caption'),
            style: Toon.text(13, weight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

class _ChartPainter extends CustomPainter {
  _ChartPainter({
    required this.values,
    required this.top,
    required this.days,
    required this.picked,
    required this.colors,
    required this.grid,
    required this.text,
    required this.ink,
  });

  final List<List<num>> values;
  final num top;
  final List<String> days;
  final int picked;
  final List<Color> colors;
  final Color grid, text, ink;

  TextPainter _label(String s, Color c) => TextPainter(
    text: TextSpan(
      text: s,
      style: Toon.text(10, weight: FontWeight.w500, color: c),
    ),
    textDirection: TextDirection.ltr,
  )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    const bottom = 16.0, left = _axis;
    final h = size.height - bottom;
    final w = size.width - left;
    // A rounder top so the axis reads as whole numbers.
    final scale = top <= 0 ? 1 : _nice(top);
    final line = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (final f in [0.0, 0.5, 1.0]) {
      final y = h - h * f;
      canvas.drawLine(Offset(left, y), Offset(size.width, y), line);
      final t = _label(compact(scale * f), text);
      t.paint(canvas, Offset(left - t.width - 4, y - t.height / 2));
    }
    final n = days.length;
    if (n == 0) return;
    final slot = w / n;
    final groupW = slot * 0.72;
    final barW = max(2.0, (groupW - 2 * (values.length - 1)) / values.length);
    for (var d = 0; d < n; d++) {
      final x0 = left + slot * d + (slot - groupW) / 2;
      if (d == picked) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(left + slot * d, 0, slot, h), const Radius.circular(4)),
          Paint()..color = grid.withValues(alpha: 0.45),
        );
      }
      for (var s = 0; s < values.length; s++) {
        final v = values[s][d];
        if (v <= 0) continue;
        final bh = max(2.0, h * (v / scale).clamp(0.0, 1.0));
        final x = x0 + s * (barW + 2);
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(x, h - bh, barW, bh),
            topLeft: Radius.circular(min(4, barW / 2)),
            topRight: Radius.circular(min(4, barW / 2)),
          ),
          Paint()..color = colors[s],
        );
      }
      if (d.isEven || d == n - 1 || n <= 8) {
        final t = _label(days[d], d == picked ? ink : text);
        t.paint(canvas, Offset(left + slot * d + (slot - t.width) / 2, h + 3));
      }
    }
  }

  static num _nice(num v) {
    final p = pow(10, (log(v) / ln10).floor());
    for (final m in [1, 2, 2.5, 5, 10]) {
      if (v <= m * p) return m * p;
    }
    return 10 * p;
  }

  @override
  bool shouldRepaint(_ChartPainter old) => true;
}

/// This instance, every instance (from Monitoring) and the latest errors:
/// the bottom of Usage.
class ServerTab extends StatelessWidget {
  const ServerTab({super.key, required this.data});

  final Doc data;

  @override
  Widget build(BuildContext context) {
    final me = doc(data['instance']);
    final fleet = data['fleet'] is Map ? doc(data['fleet']) : null;
    final errors = docs(data['errors']);
    String ms(Object? v) => v == null ? '—' : '${asInt(v)} ms';
    final requests = asInt(me['requests']) ?? 0;
    final errorRate = asNum(fleet?['errorRate']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ModHeading('Every instance', note: 'Cloud Monitoring · last day / hour'),
        if (fleet == null)
          Text(
            '${data['fleetNote'] ?? 'Not available'}',
            style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
          )
        else
          StatGrid(
            tiles: [
              ('Instances now', '${fleet['instances'] ?? '—'}', null),
              ('Cold starts (24 h)', '${fleet['coldStarts'] ?? '—'}', null),
              ('Latency p50 (1 h)', ms(fleet['p50']), null),
              ('Latency p95 (1 h)', ms(fleet['p95']), null),
              ('Requests (24 h)', compact(asNum(fleet['requests']) ?? 0), null),
              (
                'Errors 5xx (24 h)',
                errorRate == null
                    ? '${fleet['errors'] ?? '—'}'
                    : '${fleet['errors']} · ${(errorRate * 100).toStringAsFixed(2)}%',
                (asInt(fleet['errors']) ?? 0) > 0 ? Toon.orange : null,
              ),
            ],
          ),
        const ModHeading('This instance'),
        StatGrid(
          tiles: [
            ('Up for', ago(asInt(me['uptimeMs']), span: true), null),
            ('Revision', '${me['revision'] ?? '—'}', null),
            ('Region', '${me['region'] ?? '—'}', null),
            ('Requests', compact(requests), null),
            ('Latency p50', ms(me['p50']), null),
            ('Latency p95', ms(me['p95']), null),
            (
              'Errors 5xx',
              '${me['serverErrors'] ?? 0}'
                  '${requests > 0 ? ' · ${((asInt(me['serverErrors']) ?? 0) / requests * 100).toStringAsFixed(2)}%' : ''}',
              (asInt(me['serverErrors']) ?? 0) > 0 ? Toon.orange : null,
            ),
            ('Refused (4xx)', '${me['clientErrors'] ?? 0}', null),
          ],
        ),
        ModHeading('Recent errors', note: errors.isEmpty ? 'none since it started' : 'newest first'),
        for (final e in errors)
          ModRow(
            title: '${e['route']}',
            tags: [Tag('${e['status']}', color: Toon.red)],
            lines: ['${e['message']}', ago(asInt(e['at']))],
          ),
      ],
    );
  }
}
