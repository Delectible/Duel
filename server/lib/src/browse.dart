// The REST client is marked deprecated in favour of
// google_cloud_firestore_v1, which is still pre-1.0; swap when it's stable.
// ignore: deprecated_member_use
import 'package:googleapis/firestore/v1.dart' as fs;
import 'package:http/http.dart' as http;

import 'firestore_store.dart';
import 'store.dart';
import 'usage.dart';

/// A query over one top-level collection, for the moderator's lists:
/// filters (`==`, `<`, `<=`, `>`, `>=`; the field `__id__` is the
/// document's id), at most one order (ties by id, the same way), a page
/// size, and where the last page ended ([after]: that document's ordered
/// value and id).
class DocQuery {
  const DocQuery(
    this.collection, {
    this.where = const [],
    this.orderBy,
    this.descending = false,
    this.limit = 50,
    this.after,
  });

  final String collection;
  final List<(String field, String op, Object? value)> where;
  final String? orderBy;
  final bool descending;
  final int limit;
  final (Object? value, String id)? after;
}

/// A document a query found.
class Found {
  const Found(this.id, this.doc);
  final String id;
  final Doc doc;
}

/// Lists and counts documents (the referee's [Store] only reads by path).
/// Counting uses Firestore's aggregation (one read per 1,000 documents)
/// rather than reading each.
abstract interface class Browser {
  Future<List<Found>> list(DocQuery q);
  Future<int> count(DocQuery q);
}

/// Firestore bills a query at least one read, and a count one per 1,000.
void _bill(ServerStats? stats, {int found = 0, int counted = -1}) {
  if (stats == null) return;
  stats.read(counted >= 0 ? (counted ~/ 1000) + 1 : (found == 0 ? 1 : found));
}

/// [Browser] over a [MemoryStore] (tests, local runs).
class MemoryBrowser implements Browser {
  MemoryBrowser(this.store, {this.stats});

  final MemoryStore store;
  final ServerStats? stats;

  List<Found> _matching(DocQuery q) {
    final prefix = '${q.collection}/';
    final out = <Found>[];
    for (final e in store.docs.entries) {
      if (!e.key.startsWith(prefix) || e.key.substring(prefix.length).contains('/')) continue;
      final id = e.key.substring(prefix.length);
      Object? field(String name) => name == '__id__' ? id : e.value[name];
      final ok = q.where.every((w) {
        final (name, op, value) = w;
        if (name != '__id__' && !e.value.containsKey(name)) return false;
        final c = _compare(field(name), _plain(value));
        return switch (op) {
          '==' => c == 0,
          '<' => c < 0,
          '<=' => c <= 0,
          '>' => c > 0,
          '>=' => c >= 0,
          _ => throw ArgumentError('No such operator: $op'),
        };
      });
      if (!ok || (q.orderBy != null && !e.value.containsKey(q.orderBy))) continue;
      out.add(Found(id, e.value));
    }
    int order(Object? av, String aid, Object? bv, String bid) {
      final c = q.orderBy == null ? 0 : _compare(av, bv);
      final r = c != 0 ? c : aid.compareTo(bid);
      return q.descending ? -r : r;
    }

    out.sort((a, b) => order(a.doc[q.orderBy], a.id, b.doc[q.orderBy], b.id));
    final after = q.after;
    if (after == null) return out;
    return [
      for (final f in out)
        if (order(f.doc[q.orderBy], f.id, _plain(after.$1), after.$2) > 0) f,
    ];
  }

  @override
  Future<List<Found>> list(DocQuery q) async {
    final found = _matching(q).take(q.limit).toList();
    _bill(stats, found: found.length);
    return found;
  }

  @override
  Future<int> count(DocQuery q) async {
    final n = _matching(q).length;
    _bill(stats, counted: n);
    return n;
  }

  /// Times as they're stored here (ISO text).
  static Object? _plain(Object? v) => v is DateTime ? encodeTime(v) : v;

  static int _compare(Object? a, Object? b) {
    if (a == null || b == null) return a == b ? 0 : (a == null ? -1 : 1);
    if (a is num && b is num) return a.compareTo(b);
    if (a is String && b is String) return a.compareTo(b);
    if (a is bool && b is bool) return a == b ? 0 : (a ? 1 : -1);
    return '$a'.compareTo('$b');
  }
}

/// [Browser] on Cloud Firestore (REST: runQuery and runAggregationQuery).
class FirestoreBrowser implements Browser {
  FirestoreBrowser(http.Client client, {required String projectId, String? emulatorHost, this.stats})
    : _api = fs.FirestoreApi(
        client,
        rootUrl: emulatorHost == null ? 'https://firestore.googleapis.com/' : 'http://$emulatorHost/',
      ),
      _db = 'projects/$projectId/databases/(default)';

  final fs.FirestoreApi _api;
  final String _db;
  final ServerStats? stats;

  static const _ops = {
    '==': 'EQUAL',
    '<': 'LESS_THAN',
    '<=': 'LESS_THAN_OR_EQUAL',
    '>': 'GREATER_THAN',
    '>=': 'GREATER_THAN_OR_EQUAL',
  };

  fs.Value _value(DocQuery q, String field, Object? v) => field == '__id__'
      ? fs.Value(referenceValue: '$_db/documents/${q.collection}/$v')
      : FirestoreStore.toValue(v);

  static String _path(String field) => field == '__id__' ? '__name__' : field;

  fs.StructuredQuery _query(DocQuery q, {bool ordered = true}) {
    final filters = [
      for (final (field, op, value) in q.where)
        fs.Filter(
          fieldFilter: fs.FieldFilter(
            field: fs.FieldReference(fieldPath: _path(field)),
            op: _ops[op] ?? (throw ArgumentError('No such operator: $op')),
            value: _value(q, field, value),
          ),
        ),
    ];
    final direction = q.descending ? 'DESCENDING' : 'ASCENDING';
    final after = q.after;
    return fs.StructuredQuery(
      from: [fs.CollectionSelector(collectionId: q.collection.split('/').last)],
      where: filters.isEmpty
          ? null
          : filters.length == 1
          ? filters.single
          : fs.Filter(
              compositeFilter: fs.CompositeFilter(op: 'AND', filters: filters),
            ),
      orderBy: !ordered
          ? null
          : [
              if (q.orderBy != null)
                fs.Order(
                  field: fs.FieldReference(fieldPath: q.orderBy),
                  direction: direction,
                ),
              fs.Order(
                field: fs.FieldReference(fieldPath: '__name__'),
                direction: direction,
              ),
            ],
      startAt: !ordered || after == null
          ? null
          : fs.Cursor(
              before: false,
              values: [
                if (q.orderBy != null) FirestoreStore.toValue(after.$1),
                fs.Value(referenceValue: '$_db/documents/${q.collection}/${after.$2}'),
              ],
            ),
      limit: ordered ? q.limit : null,
    );
  }

  /// A subcollection (`cash/micro/hands`) is queried under its parent.
  String _parent(DocQuery q) {
    final cut = q.collection.lastIndexOf('/');
    return cut < 0 ? '$_db/documents' : '$_db/documents/${q.collection.substring(0, cut)}';
  }

  @override
  Future<List<Found>> list(DocQuery q) async {
    final res = await _api.projects.databases.documents.runQuery(
      fs.RunQueryRequest(structuredQuery: _query(q)),
      _parent(q),
    );
    final found = [
      for (final r in res)
        if (r.document case final d?) Found(d.name!.split('/').last, FirestoreStore.fromFields(d.fields)),
    ];
    _bill(stats, found: found.length);
    return found;
  }

  @override
  Future<int> count(DocQuery q) async {
    final res = await _api.projects.databases.documents.runAggregationQuery(
      fs.RunAggregationQueryRequest(
        structuredAggregationQuery: fs.StructuredAggregationQuery(
          structuredQuery: _query(q, ordered: false),
          aggregations: [fs.Aggregation(alias: 'n', count: fs.Count())],
        ),
      ),
      _parent(q),
    );
    final n = int.tryParse(
      res.map((r) => r.result?.aggregateFields?['n']?.integerValue).nonNulls.firstOrNull ?? '0',
    );
    _bill(stats, counted: n ?? 0);
    return n ?? 0;
  }
}
