import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// The HTTP client for the referee's own calls to Google (Firestore, FCM,
/// IAM): connections are kept open for [idle] between calls instead of
/// dart:io's 15 s, so a table that's ticking every few seconds, or the
/// next move in a slow game, doesn't pay for a new TLS handshake each time.
http.Client googleClient({Duration idle = const Duration(minutes: 3)}) =>
    IOClient(HttpClient()..idleTimeout = idle);
