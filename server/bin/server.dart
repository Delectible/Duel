import 'dart:async';
import 'dart:io';

import 'package:duel_server/duel_server.dart';
// The REST client is marked deprecated in favour of
// google_cloud_firestore_v1, which is still pre-1.0; swap when it's stable.
// ignore: deprecated_member_use
import 'package:googleapis/firestore/v1.dart' as fs;
import 'package:googleapis_auth/auth_io.dart';
import 'package:http/http.dart' as http;
import 'package:shelf/shelf_io.dart' as io;

/// Starts the referee.
///
/// - `PORT`: set by Cloud Run (default 8080).
/// - `FIREBASE_PROJECT`: the Firebase / Google Cloud project id.
/// - `FIRESTORE_EMULATOR_HOST`: use the local emulator (no sign-in), and
///   trust tokens as uids (for local testing only).
Future<void> main() async {
  final env = Platform.environment;
  final project = env['FIREBASE_PROJECT'] ?? env['GOOGLE_CLOUD_PROJECT'];
  if (project == null) {
    stderr.writeln('Set FIREBASE_PROJECT to the Firebase project id.');
    exit(64);
  }
  final emulator = env['FIRESTORE_EMULATOR_HOST'];
  // cloud-platform: Firestore, and also signing custom tokens (IAM
  // Credentials) and sending notifications (FCM).
  final http.Client client = emulator != null
      ? _EmulatorClient()
      : await clientViaApplicationDefaultCredentials(
          scopes: [fs.FirestoreApi.datastoreScope, 'https://www.googleapis.com/auth/cloud-platform'],
          baseClient: googleClient(),
        );
  // Counts its own requests and Firestore use for the moderator dashboard.
  final stats = ServerStats(env: env);
  final firestore = CountingStore(FirestoreStore(client, projectId: project, emulatorHost: emulator), stats);
  final verifier = emulator != null ? const TrustingVerifier() : FirebaseTokenVerifier(project);
  // Notifications go out once the move (or invite) that made them is saved.
  final store = Outbox(firestore, emulator != null ? const NoPusher() : FcmPusher(client, project));
  final referee = Referee(store)
    ..eraser = emulator != null ? const NoEraser() : IdentityEraser(client, project)
    ..games = emulator != null ? FakeGamesProof() : LiveGamesProof.fromEnv(env)
    ..tokens = emulator != null ? const FakeMinter() : IamTokenMinter(client, email: env['REFEREE_ACCOUNT']);
  final mod = ModDesk.fromEnv(
    referee: referee,
    browser: FirestoreBrowser(client, projectId: project, emulatorHost: emulator, stats: stats),
    stats: stats,
    usage: emulator != null ? null : MonitoringSource(client, project: project, service: stats.service),
  );
  final server = await io.serve(
    api(referee, verifier, mod: mod),
    InternetAddress.anyIPv4,
    int.parse(env['PORT'] ?? '8080'),
  );
  // Cloud Run says so ten seconds before it stops an instance: calls under
  // way finish, and the daily counts still in memory are saved.
  ProcessSignal.sigterm.watch().first.then((_) async {
    await server.close().timeout(const Duration(seconds: 4), onTimeout: () {});
    await referee.saveNumbers(force: true).timeout(const Duration(seconds: 4), onTimeout: () {});
    exit(0);
  }).ignore();
  stdout.writeln('Duel referee for $project on :${server.port}${emulator != null ? ' (emulator)' : ''}');
}

/// The Firestore emulator wants "Bearer owner" for full access.
class _EmulatorClient extends http.BaseClient {
  final _inner = googleClient();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    request.headers['authorization'] = 'Bearer owner';
    return _inner.send(request);
  }
}
