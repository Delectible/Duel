import 'dart:async';
import 'dart:math';

// The REST client is marked deprecated in favour of
// google_cloud_firestore_v1, which is still pre-1.0; swap when it's stable.
// ignore: deprecated_member_use
import 'package:googleapis/firestore/v1.dart' as fs;
import 'package:http/http.dart' as http;

import 'store.dart';

/// [Store] on Cloud Firestore (REST). On Cloud Run it signs in as the
/// service's own account; against the emulator it needs no sign-in.
class FirestoreStore implements Store {
  FirestoreStore(http.Client client, {required String projectId, String? emulatorHost})
    : _api = fs.FirestoreApi(
        client,
        rootUrl: emulatorHost == null ? 'https://firestore.googleapis.com/' : 'http://$emulatorHost/',
      ),
      _db = 'projects/$projectId/databases/(default)';

  final fs.FirestoreApi _api;
  final String _db;

  String _name(String path) => '$_db/documents/$path';

  @override
  Future<Doc?> get(String path) async {
    try {
      final d = await _api.projects.databases.documents.get(_name(path));
      return fromFields(d.fields);
    } on fs.DetailedApiRequestError catch (e) {
      if (e.status == 404) return null;
      rethrow;
    }
  }

  /// Reads inside a transaction go through batchGet, as the official SDKs
  /// do (the emulator never answers a transactional single get). With no
  /// [transaction] yet, the read starts one ([_begin]) and its id comes
  /// back with the documents: one round trip less on every call.
  Future<(String, Map<String, Map<String, fs.Value>?>)> _txGet(
    List<String> paths,
    String? transaction,
  ) async {
    final res = await _api.projects.databases.documents.batchGet(
      fs.BatchGetDocumentsRequest(
        documents: [for (final p in paths) _name(p)],
        transaction: transaction,
        newTransaction: transaction == null ? fs.TransactionOptions(readWrite: fs.ReadWrite()) : null,
      ),
      _db,
    );
    final id = transaction ?? res.map((r) => r.transaction).nonNulls.firstOrNull;
    if (id == null) throw StateError('Firestore started no transaction');
    final found = {
      for (final r in res)
        if (r.found?.name case final name?) name: r.found!.fields ?? const <String, fs.Value>{},
    };
    return (id, {for (final p in paths) p: found[_name(p)]});
  }

  /// Tries again this many times when Firestore says someone else changed
  /// (or is changing) what a transaction read.
  static const _tries = 5;

  static final _jitter = Random();

  /// Aborted: someone else changed (or holds) what this transaction read.
  static bool _aborted(Object e) => e is fs.DetailedApiRequestError && e.status == 409;

  @override
  Future<T> transaction<T>(Future<T> Function(Tx tx) body) async {
    Completer<void>? turn;
    try {
      for (var attempt = 1; ; attempt++) {
        // Second tries go one at a time: calls that collided (everyone at a
        // table acting in the same moment) would only collide again side
        // by side, each holding what the others want to write.
        if (attempt == 2) {
          final before = _retries;
          _retries = (turn = Completer<void>()).future;
          // (Not for ever: one stuck call mustn't hold up the rest.)
          await before.timeout(const Duration(seconds: 10), onTimeout: () {});
        }
        if (await _attempt(body, last: attempt >= _tries) case (final T result,)) return result;
        await _pause(attempt);
      }
    } finally {
      turn?.complete();
    }
  }

  /// The line second tries wait in (see [transaction]).
  Future<void> _retries = Future.value();

  /// One go at [body]: its result, or null when Firestore turned it away
  /// and it's worth another go ([last]: that's an error now).
  Future<(T,)?> _attempt<T>(Future<T> Function(Tx tx) body, {required bool last}) async {
    final tx = _FirestoreTx(this);
    final T result;
    try {
      result = await body(tx);
      await tx.settled;
    } catch (e) {
      // Let go of what we read, or the next write waits for the lock.
      await tx.settled.then((_) {}, onError: (Object _) {});
      if (tx.id case final id?) {
        await _api.projects.databases.documents
            .rollback(fs.RollbackRequest(transaction: id), _db)
            .then((_) {}, onError: (Object _) {});
      }
      // A read turned away by another transaction's lock: the same as a
      // commit turned away (the body's own errors are never retried).
      if (!_aborted(e) || last) rethrow;
      return null;
    }
    // Nothing read and nothing to write: nothing to tell Firestore.
    if (tx.id == null && tx.writes.isEmpty) return (result,);
    try {
      await _api.projects.databases.documents.commit(
        fs.CommitRequest(transaction: tx.id, writes: tx.writes),
        _db,
      );
      return (result,);
    } on fs.DetailedApiRequestError catch (e) {
      // Someone else changed what we read (409 ABORTED): try again.
      if (!_aborted(e) || last) rethrow;
      return null;
    }
  }

  /// Longer after each try, and never the same wait twice: two calls that
  /// collided once mustn't collide again in step.
  static Future<void> _pause(int attempt) =>
      Future<void>.delayed(Duration(milliseconds: 25 * attempt + _jitter.nextInt(50 * attempt)));

  // --- JSON <-> Firestore values ------------------------------------------

  static Doc fromFields(Map<String, fs.Value>? fields) => {
    for (final e in (fields ?? const <String, fs.Value>{}).entries) e.key: fromValue(e.value),
  };

  static Object? fromValue(fs.Value v) {
    if (v.nullValue != null) return null;
    if (v.booleanValue != null) return v.booleanValue;
    if (v.integerValue != null) return int.parse(v.integerValue!);
    if (v.doubleValue != null) return v.doubleValue;
    if (v.stringValue != null) return v.stringValue;
    if (v.timestampValue != null) return v.timestampValue;
    if (v.arrayValue != null) {
      return [for (final x in v.arrayValue!.values ?? const <fs.Value>[]) fromValue(x)];
    }
    if (v.mapValue != null) {
      final fields = v.mapValue!.fields;
      // A list that was inside a list (see [toValue]).
      if (fields != null && fields.length == 1 && fields[nestedList]?.arrayValue != null) {
        return fromValue(fields[nestedList]!);
      }
      return fromFields(fields);
    }
    return null;
  }

  /// Firestore can't hold a list directly inside a list, so an inner list
  /// is stored as a one-field map `{_list: [...]}` and unwrapped on the way
  /// back (the app unwraps it too: `unnestLists`).
  static const nestedList = '_list';

  static Map<String, fs.Value> toFields(Map<Object?, Object?> doc) => {
    for (final e in doc.entries) '${e.key}': toValue(e.value),
  };

  static fs.Value toValue(Object? v, {bool inList = false}) => switch (v) {
    null => fs.Value(nullValue: 'NULL_VALUE'),
    final bool b => fs.Value(booleanValue: b),
    final int i => fs.Value(integerValue: '$i'),
    final double d => fs.Value(doubleValue: d),
    final String s => fs.Value(stringValue: s),
    // A real timestamp, so Firestore's auto-delete (TTL) can use it.
    final DateTime t => fs.Value(timestampValue: t.toUtc().toIso8601String()),
    final List<Object?> l when inList => fs.Value(mapValue: fs.MapValue(fields: {nestedList: toValue(l)})),
    final List<Object?> l => fs.Value(
      arrayValue: fs.ArrayValue(values: [for (final x in l) toValue(x, inList: true)]),
    ),
    final Map<Object?, Object?> m => fs.Value(mapValue: fs.MapValue(fields: toFields(m))),
    _ => throw ArgumentError('Not storable: ${v.runtimeType}'),
  };
}

class _FirestoreTx implements Tx {
  _FirestoreTx(this._store);

  final FirestoreStore _store;

  /// The transaction's id: Firestore makes one with the first read.
  String? id;
  final List<fs.Write> writes = [];
  final Map<String, Doc?> _pending = {};

  /// What's been read (null: no such document). A document asked for
  /// again is answered from here: Firestore bills every read, and inside a
  /// transaction it can't have changed.
  final Map<String, Map<String, fs.Value>?> _read = {};

  /// Reads asked for but not sent yet: everything asked for in one go
  /// (`Future.wait`, or one `await` after another's answer) travels as one
  /// request.
  Map<String, Completer<Map<String, fs.Value>?>>? _asked;

  /// Reads on their way, by path (asked again meanwhile: the same answer).
  final Map<String, Future<Map<String, fs.Value>?>> _flying = {};

  /// The request that starts the transaction, while it's out.
  Future<void>? _starting;

  /// Every read sent so far has been answered (or failed).
  Future<void> get settled =>
      Future.wait([..._flying.values.map((f) => f.then((_) {}, onError: (Object _) {}))]);

  @override
  Future<Doc?> get(String path) async {
    if (_pending.containsKey(path)) return _pending[path];
    final Map<String, fs.Value>? fields;
    if (_read.containsKey(path)) {
      fields = _read[path];
    } else {
      fields = await (_flying[path] ??= _ask(path));
    }
    // A fresh copy each time: callers change what they're given.
    return fields == null ? null : FirestoreStore.fromFields(fields);
  }

  Future<Map<String, fs.Value>?> _ask(String path) {
    final asked = _asked ??= () {
      scheduleMicrotask(_send);
      return <String, Completer<Map<String, fs.Value>?>>{};
    }();
    return (asked[path] = Completer()).future;
  }

  Future<void> _send() async {
    final asked = _asked!;
    _asked = null;
    try {
      // The first request starts the transaction; ones asked for while
      // it's out wait for its id.
      if (id == null && _starting != null) await _starting;
      final Future<(String, Map<String, Map<String, fs.Value>?>)> call;
      if (id == null) {
        call = _store._txGet([...asked.keys], null);
        // (Failed: whoever asked hears; the next read starts afresh.)
        _starting = call.then<void>((r) => id = r.$1, onError: (Object _) {});
      } else {
        call = _store._txGet([...asked.keys], id);
      }
      final (_, docs) = await call;
      _read.addAll(docs);
      for (final e in asked.entries) {
        e.value.complete(docs[e.key]);
      }
    } on Object catch (e, st) {
      for (final c in asked.values) {
        if (!c.isCompleted) c.completeError(e, st);
      }
    } finally {
      asked.keys.forEach(_flying.remove);
    }
  }

  @override
  void set(String path, Doc doc) {
    _pending[path] = doc;
    // One write per document in a commit: the last one wins.
    _drop(path);
    writes.add(
      fs.Write(
        update: fs.Document(name: _store._name(path), fields: FirestoreStore.toFields(doc)),
      ),
    );
  }

  @override
  void delete(String path) {
    _pending[path] = null;
    _drop(path);
    writes.add(fs.Write(delete: _store._name(path)));
  }

  void _drop(String path) {
    final name = _store._name(path);
    writes.removeWhere((w) => w.update?.name == name || w.delete == name);
  }
}
