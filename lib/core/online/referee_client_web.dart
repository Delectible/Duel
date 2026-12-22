import 'package:http/http.dart' as http;

/// The client for calls to the referee in the browser (which keeps its
/// connections open by itself).
http.Client refereeClient() => http.Client();
