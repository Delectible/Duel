import 'package:shelf/shelf.dart';

/// Lets the browser version (duel.dingodigital.app, and `localhost`
/// while developing) call the referee: answers the browser's preflight
/// (OPTIONS) and marks answers to those origins as readable. Phones send
/// no Origin and are untouched. The ID token check still guards every call.
Middleware cors({Set<String> sites = webSites}) =>
    (inner) => (req) async {
      final origin = req.headers['origin'];
      final allowed = origin != null && corsAllows(origin, sites: sites);
      if (req.method == 'OPTIONS') {
        return Response(204, headers: {'vary': 'Origin', if (allowed) ..._preflight(origin)});
      }
      final res = await inner(req);
      if (!allowed) return res;
      return res.change(headers: {'access-control-allow-origin': origin, 'vary': 'Origin'});
    };

/// Where the browser version lives, and its first address (which only
/// forwards now, but a tab opened before the move still plays from it).
const webSites = {'https://duel.darkroomcamera.app', 'https://duel.dingodigital.app'};

/// [origin] may call: one of [sites], or a local dev server on any port.
bool corsAllows(String origin, {Set<String> sites = webSites}) {
  if (sites.contains(origin)) return true;
  final u = Uri.tryParse(origin);
  return u != null &&
      u.scheme == 'http' &&
      (u.host == 'localhost' || u.host == '127.0.0.1') &&
      u.path.isEmpty &&
      !u.hasQuery;
}

Map<String, String> _preflight(String origin) => {
  'access-control-allow-origin': origin,
  'access-control-allow-methods': 'GET, POST, OPTIONS',
  'access-control-allow-headers': 'Authorization, Content-Type',
  'access-control-max-age': '86400',
};
