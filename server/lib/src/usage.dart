import 'dart:collection';
import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:shelf/shelf.dart';

import 'store.dart';

// --- The free tier -------------------------------------------------------------

/// Google Cloud's always-free limits that matter to Duel (checked
/// 2026-12 from memory of the pricing pages; Luca: worth a look at
/// cloud.google.com/firestore/pricing and cloud.google.com/run/pricing).
///
/// - Firestore (one free database per project, the `(default)` one):
///   50,000 document reads, 20,000 writes and 20,000 deletes a day (the
///   day resets at midnight Pacific time), 1 GiB stored, 10 GiB outbound
///   data a month. Unsure: whether TTL deletes count against the delete
///   quota (we assume they do), and Firestore egress has no Monitoring
///   metric we can read, so it shows as "not measured".
/// - Cloud Run (request-based billing; per billing account, monthly):
///   2 million requests, 180,000 vCPU-seconds, 360,000 GiB-seconds, 1 GiB
///   egress from North America. Unsure: the vCPU / GiB-second numbers are
///   the Tier 1 figures (us-east4 is Tier 1).
abstract final class FreeTier {
  static const reads = 50000;
  static const writes = 20000;
  static const deletes = 20000;
  static const storedBytes = 1 << 30;
  static const firestoreEgress = 10 * (1 << 30);
  static const requests = 2000000;
  static const vcpuSeconds = 180000;
  static const gibSeconds = 360000;
  static const runEgress = 1 << 30;

  /// The referee's memory (online.yml deploys it with 512 MiB).
  static const memoryGib = 0.5;
}

// --- Pacific time (where Google's daily quotas reset) ----------------------------

/// Pacific time's offset from UTC at [t]: -7 h in daylight saving time
/// (second Sunday in March, 2 am, to the first Sunday in November, 2 am),
/// else -8 h.
Duration pacificOffset(DateTime t) {
  final utc = t.toUtc();
  DateTime sunday(int month, int nth) {
    var d = DateTime.utc(utc.year, month);
    while (d.weekday != DateTime.sunday) {
      d = d.add(const Duration(days: 1));
    }
    return d.add(Duration(days: 7 * (nth - 1)));
  }

  final start = sunday(3, 2).add(const Duration(hours: 10));
  final end = sunday(11, 1).add(const Duration(hours: 9));
  return !utc.isBefore(start) && utc.isBefore(end) ? const Duration(hours: -7) : const Duration(hours: -8);
}

/// The Pacific wall clock at [t] (in a UTC DateTime's fields).
DateTime pacificWall(DateTime t) => t.toUtc().add(pacificOffset(t));

/// The Pacific day [t] falls in: `2026-12-15`.
String pacificDay(DateTime t) {
  final w = pacificWall(t);
  return '${w.year}-${_two(w.month)}-${_two(w.day)}';
}

String _two(int n) => n.toString().padLeft(2, '0');

/// Midnight Pacific at the start of [t]'s day (as a UTC instant).
DateTime pacificMidnight(DateTime t) {
  final w = pacificWall(t);
  final wall = DateTime.utc(w.year, w.month, w.day);
  // Midnight is before the 2 am switch, so the offset 8 hours on is right.
  return wall.subtract(pacificOffset(wall.add(const Duration(hours: 8))));
}

/// The first of [t]'s month, midnight Pacific (billing months).
DateTime pacificMonthStart(DateTime t) {
  final w = pacificWall(t);
  final wall = DateTime.utc(w.year, w.month);
  return wall.subtract(pacificOffset(wall.add(const Duration(hours: 8))));
}

int _daysInMonth(DateTime t) {
  final w = pacificWall(t);
  return DateTime.utc(w.year, w.month + 1, 0).day;
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// `2026-12-15` -> `Dec 15`.
String shortDay(String day) {
  final p = day.split('-');
  return p.length == 3 ? '${_months[int.parse(p[1]) - 1]} ${int.parse(p[2])}' : day;
}

// --- What the referee counts itself --------------------------------------------------

/// One Pacific day's use.
class DayUse {
  int reads = 0, writes = 0, deletes = 0, requests = 0, egressBytes = 0;

  /// Time spent answering requests (an upper bound on vCPU-seconds: two
  /// requests at once are counted twice).
  double busySeconds = 0;

  Doc toJson() => {'reads': reads, 'writes': writes, 'deletes': deletes, 'requests': requests};
}

/// This instance's own counts since it started: requests, how long they
/// took, the errors, and the Firestore reads / writes / deletes it made
/// (through [CountingStore]). Exact for this instance; when Cloud
/// Monitoring can't be read the usage tab shows these as estimates.
class ServerStats {
  ServerStats({DateTime Function()? clock, Map<String, String> env = const {}})
    : _clock = clock ?? DateTime.now,
      revision = env['K_REVISION'] ?? 'local',
      service = env['K_SERVICE'] ?? 'duel-referee',
      region = env['REGION'] ?? 'us-east4' {
    startedAt = _clock();
  }

  final DateTime Function() _clock;
  late final DateTime startedAt;
  final String revision, service, region;

  final days = <String, DayUse>{};
  var requests = 0, clientErrors = 0, serverErrors = 0;
  final _latencies = ListQueue<int>();
  final errors = ListQueue<Doc>();

  static const keepLatencies = 2000, keepErrors = 50;

  DayUse get _today {
    final day = pacificDay(_clock());
    if (days.length > 40) days.remove(days.keys.first);
    return days.putIfAbsent(day, DayUse.new);
  }

  void read([int n = 1]) => _today.reads += n;
  void wrote([int n = 1]) => _today.writes += n;
  void deleted([int n = 1]) => _today.deletes += n;

  /// Notes an error for the dashboard (newest first, the last [keepErrors]).
  void error(String route, int status, Object message) {
    var text = '$message'.split('\n').first;
    if (text.length > 300) text = '${text.substring(0, 300)}…';
    errors.addFirst({
      'at': _clock().millisecondsSinceEpoch,
      'route': route,
      'status': status,
      'message': text,
    });
    while (errors.length > keepErrors) {
      errors.removeLast();
    }
  }

  /// Counts every request: how long, how it ended, errors.
  Middleware get middleware =>
      (inner) => (req) async {
        final sw = Stopwatch()..start();
        final route = routeOf(req);
        try {
          final res = await inner(req);
          _done(sw, res.statusCode, res.contentLength ?? 0);
          if (res.statusCode >= 500) error(route, res.statusCode, 'HTTP ${res.statusCode}');
          return res;
        } on Object catch (e) {
          _done(sw, 500, 0);
          error(route, 500, e);
          rethrow;
        }
      };

  void _done(Stopwatch sw, int status, int bytes) {
    final day = _today;
    requests++;
    day.requests++;
    day.egressBytes += bytes;
    day.busySeconds += sw.elapsedMicroseconds / 1e6;
    if (status >= 500) {
      serverErrors++;
    } else if (status >= 400) {
      clientErrors++;
    }
    _latencies.addLast(sw.elapsedMilliseconds);
    while (_latencies.length > keepLatencies) {
      _latencies.removeFirst();
    }
  }

  /// A request's path with ids taken out: `/v1/matches/:id/move`.
  static String routeOf(Request req) =>
      '/${req.url.pathSegments.map((s) => s.length >= 12 ? ':id' : s).join('/')}';

  /// The [p]th percentile (0..1) of recent request times, in ms.
  int? percentile(double p) {
    if (_latencies.isEmpty) return null;
    final sorted = [..._latencies]..sort();
    return sorted[min(sorted.length - 1, (p * sorted.length).floor())];
  }

  Doc toJson() {
    final now = _clock();
    return {
      'startedAt': startedAt.millisecondsSinceEpoch,
      'uptimeMs': now.difference(startedAt).inMilliseconds,
      'revision': revision,
      'service': service,
      'region': region,
      'requests': requests,
      'clientErrors': clientErrors,
      'serverErrors': serverErrors,
      'p50': percentile(0.5),
      'p95': percentile(0.95),
      'today': (days[pacificDay(now)] ?? DayUse()).toJson(),
    };
  }

  /// What this instance has seen, as if it were the whole bill.
  CloudUsage estimate() {
    final month = pacificMonthStart(_clock());
    final inMonth = [
      for (final e in days.entries)
        if (e.key.compareTo(pacificDay(month)) >= 0) e.value,
    ];
    final busy = inMonth.fold(0.0, (s, d) => s + d.busySeconds);
    return CloudUsage(
      days: days,
      vcpuSeconds: busy,
      gibSeconds: busy * FreeTier.memoryGib,
      egressBytes: inMonth.fold<int>(0, (s, d) => s + d.egressBytes),
    );
  }
}

/// A [Store] that counts the reads, writes and deletes going through it
/// (every attempt of a transaction, as Firestore bills reads).
class CountingStore implements Store {
  CountingStore(this.inner, this.stats);

  final Store inner;
  final ServerStats stats;

  @override
  Future<Doc?> get(String path) {
    stats.read();
    return inner.get(path);
  }

  @override
  Future<T> transaction<T>(Future<T> Function(Tx tx) body) =>
      inner.transaction((tx) => body(_CountingTx(tx, stats)));
}

class _CountingTx implements Tx {
  _CountingTx(this._inner, this._stats);

  final Tx _inner;
  final ServerStats _stats;
  final _seen = <String>{};

  @override
  Future<Doc?> get(String path) {
    // Read again inside one transaction: the store answers from what it has.
    if (_seen.add(path)) _stats.read();
    return _inner.get(path);
  }

  @override
  void set(String path, Doc doc) {
    _stats.wrote();
    _inner.set(path, doc);
  }

  @override
  void delete(String path) {
    _stats.deleted();
    _inner.delete(path);
  }
}

// --- Google Cloud's own numbers --------------------------------------------------------

/// Usage from Google (or this instance's [ServerStats.estimate]).
class CloudUsage {
  CloudUsage({
    required this.days,
    this.vcpuSeconds,
    this.gibSeconds,
    this.egressBytes,
    this.storedBytes,
    this.fleet,
  });

  /// Pacific day -> Firestore reads / writes / deletes and Cloud Run requests.
  final Map<String, DayUse> days;

  /// This month so far (Cloud Run).
  final double? vcpuSeconds, gibSeconds;
  final int? egressBytes;

  /// Firestore data and indexes stored now.
  final int? storedBytes;

  /// Every instance of the referee (Cloud Run).
  final Doc? fleet;
}

/// Where the usage numbers come from: Cloud Monitoring in production; a
/// fake in tests.
abstract interface class UsageSource {
  Future<CloudUsage> fetch(DateTime now);
}

class MonitoringError implements Exception {
  const MonitoringError(this.status, this.message);
  final int status;
  final String message;

  @override
  String toString() => status == 403
      ? "No permission to read Cloud Monitoring (the referee's account needs roles/monitoring.viewer)"
      : 'Cloud Monitoring said $status: $message';
}

/// Cloud Monitoring's API (monitoring.googleapis.com/v3, read with the
/// referee's own account: it needs roles/monitoring.viewer). Reading is
/// free but has quotas, so callers cache the answer for a few minutes.
///
/// Metric names (cloud.google.com/monitoring/api/metrics_gcp): Firestore
/// `document/read_count`, `write_count`, `delete_count` (falling back to
/// the newer `*_ops_count` names if those are empty) and
/// `storage/data_and_index_storage_bytes`; Cloud Run `request_count`,
/// `request_latencies`, `container/cpu/allocation_time` (vCPU-s),
/// `container/memory/allocation_time` (GiB-s), `container/network/
/// sent_bytes_count` (kind "internet" where labelled),
/// `container/instance_count`, `container/startup_latencies` (one per cold
/// start).
class MonitoringSource implements UsageSource {
  MonitoringSource(this.client, {required this.project, this.service = 'duel-referee'});

  final http.Client client;
  final String project;
  final String service;

  String get _run => 'resource.type="cloud_run_revision" AND resource.labels.service_name="$service"';

  @override
  Future<CloudUsage> fetch(DateTime now) async {
    now = now.toUtc();
    final monthStart = pacificMonthStart(now);
    final twoWeeks = pacificMidnight(now.subtract(const Duration(days: 14)));
    final start = monthStart.isBefore(twoWeeks) ? monthStart : twoWeeks;

    Future<List<_Point>> hourly(String metric, {String? fallback, String extra = ''}) async {
      final pts = await _series('metric.type="$metric"$extra', start: start, end: now, period: 3600);
      if (pts.isNotEmpty || fallback == null) return pts;
      return _series('metric.type="$fallback"$extra', start: start, end: now, period: 3600);
    }

    // The core numbers: if these fail (no permission), the whole answer does.
    final reads = await hourly(
      'firestore.googleapis.com/document/read_count',
      fallback: 'firestore.googleapis.com/document/read_ops_count',
    );
    final rest = await Future.wait([
      hourly(
        'firestore.googleapis.com/document/write_count',
        fallback: 'firestore.googleapis.com/document/write_ops_count',
      ),
      hourly(
        'firestore.googleapis.com/document/delete_count',
        fallback: 'firestore.googleapis.com/document/delete_ops_count',
      ),
      hourly('run.googleapis.com/request_count', extra: ' AND $_run'),
      hourly('run.googleapis.com/container/cpu/allocation_time', extra: ' AND $_run'),
      hourly('run.googleapis.com/container/memory/allocation_time', extra: ' AND $_run'),
      _optional(
        () async =>
            (await _series(
              'metric.type="run.googleapis.com/container/network/sent_bytes_count" AND $_run'
              ' AND metric.labels.kind="internet"',
              start: monthStart,
              end: now,
              period: 3600,
            )).nullIfEmpty ??
            await _series(
              'metric.type="run.googleapis.com/container/network/sent_bytes_count" AND $_run',
              start: monthStart,
              end: now,
              period: 3600,
            ),
      ),
    ]);
    final days = <String, DayUse>{};
    void add(List<_Point>? pts, void Function(DayUse d, num v) f) {
      for (final p in pts ?? const <_Point>[]) {
        // Hourly windows: the day the middle of the hour falls in.
        f(days.putIfAbsent(pacificDay(p.end.subtract(const Duration(minutes: 30))), DayUse.new), p.value);
      }
    }

    add(reads, (d, v) => d.reads += v.round());
    add(rest[0], (d, v) => d.writes += v.round());
    add(rest[1], (d, v) => d.deletes += v.round());
    add(rest[2], (d, v) => d.requests += v.round());
    double? month(List<_Point>? pts) =>
        pts?.where((p) => p.end.isAfter(monthStart)).fold<double>(0, (s, p) => s + p.value);
    final memory = month(rest[4]);
    final more = await Future.wait([_stored(now), _fleet(now)]);
    return CloudUsage(
      days: days,
      vcpuSeconds: month(rest[3]),
      // Reported in bytes x seconds or GiB x seconds depending on the
      // metric's unit: huge numbers are bytes.
      gibSeconds: memory == null ? null : (memory > 1e9 ? memory / (1 << 30) : memory),
      egressBytes: month(rest[5])?.round(),
      storedBytes: more[0] as int?,
      fleet: more[1] as Doc?,
    );
  }

  Future<T?> _optional<T>(Future<T> Function() f) async {
    try {
      return await f();
    } on Object {
      return null;
    }
  }

  Future<int?> _stored(DateTime now) => _optional<int?>(() async {
    final pts = await _series(
      'metric.type="firestore.googleapis.com/storage/data_and_index_storage_bytes"',
      start: now.subtract(const Duration(hours: 26)),
      end: now,
      period: 3600,
      aligner: 'ALIGN_MEAN',
    );
    return pts.isEmpty ? null : (pts..sort((a, b) => a.end.compareTo(b.end))).last.value.round();
  });

  Future<Doc?> _fleet(DateTime now) => _optional(() async {
    final day = now.subtract(const Duration(days: 1));
    final r = await Future.wait([
      _optional(
        () => _series(
          'metric.type="run.googleapis.com/container/instance_count" AND $_run',
          start: now.subtract(const Duration(minutes: 15)),
          end: now,
          period: 60,
          aligner: 'ALIGN_MAX',
        ),
      ),
      _optional(
        () => _series(
          'metric.type="run.googleapis.com/container/startup_latencies" AND $_run',
          start: day,
          end: now,
          period: 86400,
          aligner: 'ALIGN_DELTA',
          count: true,
        ),
      ),
      for (final pc in [50, 95])
        _optional(
          () => _series(
            'metric.type="run.googleapis.com/request_latencies" AND $_run',
            start: now.subtract(const Duration(hours: 1)),
            end: now,
            period: 3600,
            aligner: 'ALIGN_DELTA',
            reducer: 'REDUCE_PERCENTILE_$pc',
          ),
        ),
      _optional(
        () => _series(
          'metric.type="run.googleapis.com/request_count" AND $_run',
          start: day,
          end: now,
          period: 86400,
          groupBy: 'metric.labels.response_code_class',
        ),
      ),
    ]);
    num? latest(List<_Point>? pts) =>
        pts == null || pts.isEmpty ? null : (pts..sort((a, b) => a.end.compareTo(b.end))).last.value;
    final byClass = r[4] ?? const <_Point>[];
    final requests = byClass.fold<num>(0, (s, p) => s + p.value).round();
    final errors = byClass.where((p) => p.group == '5xx').fold<num>(0, (s, p) => s + p.value).round();
    return {
      'instances': latest(r[0])?.round(),
      'coldStarts': r[1]?.fold<num>(0, (s, p) => s + p.value).round(),
      'p50': latest(r[2])?.round(),
      'p95': latest(r[3])?.round(),
      'requests': r[4] == null ? null : requests,
      'errors': r[4] == null ? null : errors,
      'errorRate': r[4] == null || requests == 0 ? null : errors / requests,
    };
  });

  Future<List<_Point>> _series(
    String filter, {
    required DateTime start,
    required DateTime end,
    required int period,
    String aligner = 'ALIGN_SUM',
    String reducer = 'REDUCE_SUM',
    String? groupBy,
    bool count = false,
  }) async {
    final out = <_Point>[];
    String? page;
    for (var i = 0; i < 5; i++) {
      final url = Uri.https('monitoring.googleapis.com', '/v3/projects/$project/timeSeries', {
        'filter': filter,
        'interval.startTime': start.toUtc().toIso8601String(),
        'interval.endTime': end.toUtc().toIso8601String(),
        'aggregation.alignmentPeriod': '${period}s',
        'aggregation.perSeriesAligner': aligner,
        'aggregation.crossSeriesReducer': reducer,
        'aggregation.groupByFields': ?groupBy,
        'pageToken': ?page,
      });
      final res = await client.get(url).timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) {
        var message = res.body;
        try {
          message = '${((jsonDecode(res.body) as Map)['error'] as Map)['message']}';
        } on Object {
          // Not JSON: keep the text.
        }
        throw MonitoringError(res.statusCode, message.length > 200 ? message.substring(0, 200) : message);
      }
      final json = (jsonDecode(res.body) as Map).cast<String, Object?>();
      for (final ts in (json['timeSeries'] as List?) ?? const []) {
        final series = (ts as Map).cast<String, Object?>();
        final labels = ((series['metric'] as Map?)?['labels'] as Map?) ?? const {};
        final group = labels.values.firstOrNull as String?;
        for (final p in (series['points'] as List?) ?? const []) {
          final point = (p as Map).cast<String, Object?>();
          final value = (point['value'] as Map?)?.cast<String, Object?>() ?? const {};
          final dist = value['distributionValue'] as Map?;
          final v = count || dist != null
              ? num.tryParse('${dist?['count'] ?? 0}')
              : num.tryParse('${value['int64Value'] ?? value['doubleValue'] ?? ''}');
          final endAt = DateTime.tryParse('${(point['interval'] as Map?)?['endTime']}');
          if (v != null && endAt != null) out.add(_Point(endAt, v, group));
        }
      }
      page = json['nextPageToken'] as String?;
      if (page == null || page.isEmpty) break;
    }
    return out;
  }
}

class _Point {
  _Point(this.end, this.value, this.group);
  final DateTime end;
  final num value;
  final String? group;
}

extension on List<_Point> {
  List<_Point>? get nullIfEmpty => isEmpty ? null : this;
}

// --- The report -------------------------------------------------------------------

/// The usage tab: each number against its free limit, a projection, a
/// 14-day chart, and how likely Duel is to need a paid plan. [exact]:
/// Google's own numbers (else this instance's estimate).
Doc usageReport({required DateTime now, required CloudUsage use, required bool exact, String? note}) {
  final dayStart = pacificMidnight(now);
  final elapsed = (now.difference(dayStart).inSeconds / 86400).clamp(0.0, 1.0);
  // The last 14 Pacific days, today last (noon each, so DST can't skip one).
  final last14 = [for (var i = 13; i >= 0; i--) pacificDay(dayStart.subtract(Duration(hours: 24 * i - 12)))];
  final metrics = <Doc>[];

  for (final (id, label, limit) in [
    ('reads', 'Document reads', FreeTier.reads),
    ('writes', 'Document writes', FreeTier.writes),
    ('deletes', 'Document deletes', FreeTier.deletes),
  ]) {
    int of(String day) => (use.days[day]?.toJson()[id] as int?) ?? 0;
    final values = [for (final d in last14) of(d)];
    final used = values.last;
    final before = values.sublist(0, values.length - 1);
    var busiest = 0;
    for (var i = 1; i < values.length; i++) {
      if (values[i] > values[busiest]) busiest = i;
    }
    // Today so far, run on to midnight (early in the day: yesterday's).
    final projected = elapsed >= 2 / 24 ? (used / elapsed).round() : max(used, before.last);
    final week = before.sublist(before.length - 7);
    final average = week.reduce((a, b) => a + b) / week.length;
    final slope = _slope(before);
    final top = max(values[busiest], projected);
    DateTime? cross;
    if (projected >= limit) {
      cross = now;
    } else if (slope > 0 && average < limit) {
      final days = (limit - average) / slope;
      if (days <= 365) cross = now.add(Duration(hours: (days * 24).round()));
    }
    final busyDay = last14[busiest];
    metrics.add({
      'id': id,
      'group': 'Firestore',
      'label': label,
      'period': 'day',
      'used': used,
      'limit': limit,
      'unit': 'count',
      'exact': exact,
      'projected': projected,
      'average': average.round(),
      'busiest': values[busiest],
      'busiestDay': busyDay,
      'ratio': top / limit,
      'crossOn': cross?.millisecondsSinceEpoch,
      'reason': values[busiest] >= projected
          ? '${label.split(' ').last.capitalized} at ${_pct(values[busiest] / limit)} of the daily limit '
                'on the busiest day (${shortDay(busyDay)})'
          : '${label.split(' ').last.capitalized} on course for ${_pct(projected / limit)} of the daily limit today',
    });
  }

  metrics.add(
    _plain(
      'stored',
      'Firestore',
      'Data stored',
      use.storedBytes,
      FreeTier.storedBytes,
      'bytes',
      exact && use.storedBytes != null,
      'Stored data at',
      'of 1 GiB',
    ),
  );
  metrics.add(
    _plain(
      'firestoreEgress',
      'Firestore',
      'Data sent',
      null,
      FreeTier.firestoreEgress,
      'bytes',
      false,
      '',
      '',
    ),
  );

  final monthStart = pacificMonthStart(now);
  final monthDays = _daysInMonth(now);
  final monthElapsed = max(now.difference(monthStart).inMinutes / 1440, 1 / 24);
  final monthKey = pacificDay(monthStart);
  final requests = use.days.entries
      .where((e) => e.key.compareTo(monthKey) >= 0)
      .fold<int>(0, (s, e) => s + e.value.requests);
  for (final (id, label, used, limit, unit) in <(String, String, num?, num, String)>[
    ('requests', 'Requests', requests, FreeTier.requests, 'count'),
    ('vcpu', 'vCPU time', use.vcpuSeconds, FreeTier.vcpuSeconds, 'seconds'),
    ('memory', 'Memory time', use.gibSeconds, FreeTier.gibSeconds, 'gibSeconds'),
    ('runEgress', 'Data sent', use.egressBytes, FreeTier.runEgress, 'bytes'),
  ]) {
    if (used == null) {
      metrics.add(_plain(id, 'Cloud Run', label, null, limit, unit, false, '', '', period: 'month'));
      continue;
    }
    final rate = used / monthElapsed;
    final projected = rate * monthDays;
    final daysToLimit = rate > 0 ? limit / rate : double.infinity;
    final cross = daysToLimit <= monthDays
        ? monthStart.add(Duration(minutes: (daysToLimit * 1440).round()))
        : null;
    metrics.add({
      'id': id,
      'group': 'Cloud Run',
      'label': label,
      'period': 'month',
      'used': used,
      'limit': limit,
      'unit': unit,
      'exact': exact,
      'projected': projected.round(),
      'ratio': projected / limit,
      'crossOn': cross?.millisecondsSinceEpoch,
      'reason':
          'Cloud Run ${label.toLowerCase()} on course for ${_pct(projected / limit)} of the monthly free tier',
    });
  }

  final known = metrics.where((m) => m['used'] != null && m['ratio'] != null).toList()
    ..sort((a, b) => (b['ratio']! as num).compareTo(a['ratio']! as num));
  final worst = known.firstOrNull;
  final ratio = (worst?['ratio'] as num?) ?? 0;
  final level = ratio >= 0.8
      ? 'high'
      : ratio >= 0.4
      ? 'medium'
      : 'low';
  return {
    'at': now.millisecondsSinceEpoch,
    'exact': exact,
    'note': ?note,
    'today': pacificDay(now),
    'metrics': metrics,
    'daily': [
      for (final d in last14) {'day': d, ...(use.days[d] ?? DayUse()).toJson()},
    ],
    'outlook': {
      'level': level,
      'reason': worst == null
          ? 'Nothing measured yet'
          : '${worst['reason']}${ratio >= 1 ? ': over the free tier' : ''}${exact ? '' : ' (estimate)'}',
    },
  };
}

Doc _plain(
  String id,
  String group,
  String label,
  num? used,
  num limit,
  String unit,
  bool exact,
  String before,
  String after, {
  String period = 'now',
}) => {
  'id': id,
  'group': group,
  'label': label,
  'period': period,
  'used': used,
  'limit': limit,
  'unit': unit,
  'exact': exact,
  'ratio': used == null ? null : used / limit,
  'reason': used == null ? null : '$before ${_pct(used / limit)} $after',
};

String _pct(num r) => '${(r * 100).round()}%';

/// Least-squares slope of [ys] over 0, 1, 2… (change per day).
double _slope(List<int> ys) {
  final n = ys.length;
  if (n < 2) return 0;
  final mx = (n - 1) / 2;
  final my = ys.reduce((a, b) => a + b) / n;
  var sxy = 0.0, sxx = 0.0;
  for (var i = 0; i < n; i++) {
    sxy += (i - mx) * (ys[i] - my);
    sxx += (i - mx) * (i - mx);
  }
  return sxy / sxx;
}

extension on String {
  String get capitalized => isEmpty ? this : '${this[0].toUpperCase()}${substring(1)}';
}
