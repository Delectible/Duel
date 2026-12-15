import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import 'referee.dart';
import 'store.dart';

/// The routes for who you are, friends and invites (see [api]):
///
/// - POST /v1/hello       {name, face, version, platform, doing, away,
///                         installId, fcm?, restoreKey?} -> {owner, friendCode}
/// - POST /v1/restore     {uid, key}                     -> {uid, token}
/// - POST /v1/transfer/start {data}                      -> {code, until}
/// - POST /v1/transfer/claim {code, installId, restoreKey} -> {uid, token, data}
/// - GET or POST /v1/friends                             -> {code, friends}
/// - POST /v1/friends/add    {code} | {uid, party?, match?} -> {friend}
/// - POST /v1/friends/remove {uid}                       -> {}
/// - POST /v1/invite         {to, party?, name, avatar}  -> {party}
void socialRoutes(
  Router r,
  Referee referee,
  Future<Response> Function(Request req, Future<Object?> Function(Player p, Doc body) body) call,
) {
  String? text(Object? v) => v is String && v.isNotEmpty ? v : null;
  r
    ..post('/v1/hello', (Request q) => call(q, referee.hello))
    ..post(
      '/v1/restore',
      (Request q) => call(q, (p, b) => referee.restore(p, '${b['uid'] ?? ''}', '${b['key'] ?? ''}')),
    )
    ..post('/v1/transfer/start', (Request q) => call(q, (p, b) => referee.moveStart(p, '${b['data'] ?? ''}')))
    ..post(
      '/v1/transfer/claim',
      (Request q) => call(
        q,
        (p, b) => referee.moveClaim(
          p,
          '${b['code'] ?? ''}',
          installId: text(b['installId']),
          restoreKey: text(b['restoreKey']),
        ),
      ),
    )
    ..get('/v1/friends', (Request q) => call(q, (p, _) => referee.friendsOf(p)))
    ..post('/v1/friends', (Request q) => call(q, (p, _) => referee.friendsOf(p)))
    ..post(
      '/v1/friends/add',
      (Request q) => call(
        q,
        (p, b) => referee.addFriend(
          p,
          code: text(b['code']),
          uid: text(b['uid']),
          party: text(b['party']),
          match: text(b['match']),
        ),
      ),
    )
    ..post(
      '/v1/friends/remove',
      (Request q) => call(q, (p, b) => referee.removeFriend(p, '${b['uid'] ?? ''}')),
    )
    ..post(
      '/v1/invite',
      (Request q) => call(q, (p, b) => referee.invite(p, '${b['to'] ?? ''}', party: text(b['party']))),
    );
}
