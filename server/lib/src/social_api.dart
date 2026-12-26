import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import 'referee.dart';
import 'store.dart';

/// The routes for who you are, friends and invites (see [api]):
///
/// - POST /v1/hello       {name, face, version, platform, label, doing,
///                         away, installId, fcm?, restoreKey?} -> {owner, friendCode}
/// - POST /v1/push/test    {installId, after?}          -> {sent: ok | badToken | failed | none}
/// - POST /v1/restore     {uid, key}                     -> {uid, token}
/// - POST /v1/link/start                                 -> {code, until}
/// - POST /v1/link/claim  {code, installId, restoreKey, label, platform}
///                                                       -> {uid, token} (a move code: + data, moved)
/// - POST /v1/devices     {installId}                    -> {devices}
/// - POST /v1/devices/remove {id, installId}             -> {devices}
/// - POST /v1/profile     {data, version}                -> {version, at} (409: stale, + the current)
/// - POST /v1/profile/get                                -> {data, version, at} ({version: 0}: none)
/// - POST /v1/transfer/start {data}                      -> {code, until} (1.7)
/// - POST /v1/transfer/claim {code, installId, restoreKey} -> {uid, token, data} (1.7)
/// - GET or POST /v1/friends                             -> {code, friends}
/// - POST /v1/friends/add    {code} | {uid, party?, match?, ticket?} -> {friend}
/// - POST /v1/friends/remove {uid}                       -> {}
/// - POST /v1/gift            {to, item, id}               -> {wallet}
/// - POST /v1/gift/take       {id, had?}                   -> {taken}
/// - POST /v1/invite         {to, party?, mode?, name, avatar} -> {party}
/// - POST /v1/games/look    {proof}                      -> {ticket, service, player?} (see [Backups])
/// - POST /v1/games/keep    {ticket}                     -> {service, link}
/// - POST /v1/games/claim   {ticket, installId, restoreKey, label, platform}
///                                                       -> {uid, token, service, link}
/// - POST /v1/games/off                                  -> {}
/// - POST /v1/games/friends {proof}                      -> {ticket, friends}
void socialRoutes(
  Router r,
  Referee referee,
  Future<Response> Function(Request req, Future<Object?> Function(Player p, Doc body) body) call,
) {
  String? text(Object? v) => v is String && v.isNotEmpty ? v : null;
  Doc proof(Doc b) => b['proof'] is Map
      ? (b['proof']! as Map).cast<String, Object?>()
      : throw const RefereeError(400, 'Send {proof}');
  r
    ..post('/v1/games/look', (Request q) => call(q, (p, b) => referee.gamesLook(p, proof(b))))
    ..post('/v1/games/keep', (Request q) => call(q, (p, b) => referee.gamesKeep(p, '${b['ticket'] ?? ''}')))
    ..post(
      '/v1/games/claim',
      (Request q) => call(
        q,
        (p, b) => referee.gamesClaim(
          p,
          '${b['ticket'] ?? ''}',
          installId: text(b['installId']),
          restoreKey: text(b['restoreKey']),
          label: text(b['label']),
          platform: text(b['platform']),
        ),
      ),
    )
    ..post('/v1/games/off', (Request q) => call(q, (p, _) => referee.gamesOff(p)))
    ..post('/v1/games/friends', (Request q) => call(q, (p, b) => referee.gamesFriends(p, proof(b))))
    // (`features`: the moderators' switches, from this instance's copy.)
    ..post(
      '/v1/hello',
      (Request q) => call(q, (p, b) async {
        final r = await referee.hello(p, b);
        if (r['owner'] == true) await referee.deviceHello(p, b);
        return r['owner'] == true ? {...r, 'features': await referee.featuresForApps()} : r;
      }),
    )
    ..post(
      '/v1/restore',
      (Request q) => call(q, (p, b) => referee.restore(p, '${b['uid'] ?? ''}', '${b['key'] ?? ''}')),
    )
    ..post(
      '/v1/push/test',
      (Request q) => call(
        q,
        (p, b) => referee.testPush(
          p,
          installId: text(b['installId']),
          after: b['after'] is int ? b['after']! as int : 0,
        ),
      ),
    )
    ..post('/v1/link/start', (Request q) => call(q, (p, _) => referee.linkStart(p)))
    ..post(
      '/v1/link/claim',
      (Request q) => call(
        q,
        (p, b) => referee.linkClaim(
          p,
          '${b['code'] ?? ''}',
          installId: text(b['installId']),
          restoreKey: text(b['restoreKey']),
          label: text(b['label']),
          platform: text(b['platform']),
        ),
      ),
    )
    ..post(
      '/v1/devices',
      (Request q) => call(q, (p, b) => referee.devices(p, installId: text(b['installId']))),
    )
    ..post(
      '/v1/devices/remove',
      (Request q) =>
          call(q, (p, b) => referee.removeDevice(p, '${b['id'] ?? ''}', installId: text(b['installId']))),
    )
    ..post('/v1/profile/get', (Request q) => call(q, (p, _) => referee.profile(p)))
    ..post(
      '/v1/profile',
      (Request q) => call(q, (p, b) {
        final data = b['data'], version = b['version'];
        if (data is! String || version is! int) throw const RefereeError(400, 'Send {data, version}');
        return referee.saveProfile(p, data, version);
      }),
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
          ticket: text(b['ticket']),
        ),
      ),
    )
    ..post(
      '/v1/friends/remove',
      (Request q) => call(q, (p, b) => referee.removeFriend(p, '${b['uid'] ?? ''}')),
    )
    ..post(
      '/v1/gift',
      (Request q) => call(
        q,
        (p, b) =>
            referee.sendGift(p, to: '${b['to'] ?? ''}', item: '${b['item'] ?? ''}', id: '${b['id'] ?? ''}'),
      ),
    )
    ..post(
      '/v1/gift/take',
      (Request q) => call(q, (p, b) => referee.takeGift(p, '${b['id'] ?? ''}', had: b['had'] == true)),
    )
    ..post(
      '/v1/invite',
      (Request q) => call(
        q,
        (p, b) =>
            referee.invite(p, '${b['to'] ?? ''}', party: text(b['party']), mode: text(b['mode']) ?? 'host'),
      ),
    );
}
