import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

/// How long a connection to the referee stays open with nothing on it.
/// dart:io's own is 15 s: a table that checks in every 20 s, or the next
/// move in a game where people think, paid for a new TLS handshake (two
/// round trips on a mobile line) each time, and so did the first call
/// after the wake-up ping. Not longer than this: a connection that a
/// mobile network dropped without a word costs the call that finds out
/// [RefereeHttp.patience], and those mostly go quiet after a minute or more.
const refereeIdle = Duration(seconds: 50);

/// The client for calls to the referee on a phone.
http.Client refereeClient() => IOClient(HttpClient()..idleTimeout = refereeIdle);
