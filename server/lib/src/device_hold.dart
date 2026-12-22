part of 'referee.dart';

/// A suspension follows the device (1.13). Suspending a player notes the
/// ids of the installs they've used (`sus.devices`, at most [most]); a
/// different player saying hello from one of those installs (a wiped
/// sign-in, "start afresh") is suspended too, until the same time, with
/// `from` naming the first. Lifting either lifts both ([_family]).
///
/// Lazy and free for everyone else: hello checks this instance's copy of
/// the moderators' document (read at most every [Sanctions.configFresh]
/// anyway), so an ordinary hello costs no read. Inheriting costs one
/// transaction (two reads, two writes), once a new player.
///
/// The limits, honestly: the install id is made by the app and kept in its
/// own storage, so clearing the app's data (or a new browser profile, or
/// another device) gives a new one, and a modified app can send any id.
/// This stops the easy way round a suspension, not a determined one.
extension DeviceHold on Referee {
  /// The switch: off, suspensions are per player only (as before 1.13).
  static bool on = true;

  /// Most installs noted with one suspension.
  static const most = 10;

  /// The installs [player] has used, worth noting ('phone' is what an old
  /// app without an id is filed under: everyone's, so never held).
  List<String> _installsOf(Doc? player) => !on
      ? const []
      : [
          for (final id in Players.devicesOf(player).keys.take(most))
            if (id != 'phone' && id.length >= 8) id,
        ];

  /// The suspended player whose device [install] is, from this instance's
  /// copy: (uid, their `sus`).
  (String, Doc)? _heldDevice(String install) {
    for (final e in Sanctions._held(_modConfigs[this]?.doc ?? const {}).entries) {
      final sus = _stillOn(e.value['sus']);
      if (sus != null && ((sus['devices'] as List?) ?? const []).contains(install)) return (e.key, sus);
    }
    return null;
  }

  /// After [p]'s hello from the install in [b]: a held device passes its
  /// suspension on, and a suspended player's new device joins the list.
  Future<void> deviceHello(Player p, Doc b) async {
    final install = b['installId'];
    if (!on || install is! String || install == 'phone' || install.length < 8 || install.length > 64) return;
    final mine = heldAgainst(p.uid)['sus'] as Doc?;
    if (mine != null) {
      final known = [...((mine['devices'] as List?) ?? const []).whereType<String>()];
      if (known.contains(install) || known.length >= most) return;
      await _hold(p.uid, (entry, _) {
        if (_stillOn(entry['sus']) case final sus?) {
          entry['sus'] = {
            ...sus,
            'devices': [...known, install],
          };
        }
      });
      return;
    }
    final found = _heldDevice(install);
    if (found == null) return;
    final (uid, sus) = found;
    final root = sus['from'] is String ? sus['from']! as String : uid;
    await _hold(p.uid, (entry, player) {
      entry['sus'] = {
        'until': sus['until'] ?? 0,
        'at': _now,
        'by': sus['by'],
        'byName': sus['byName'],
        'reason': 'Same device as ${sus['who'] ?? 'a suspended player'}',
        'who': ?player?['name'],
        'from': root,
        'devices': [install],
      };
    });
    // ignore: avoid_print
    print('Device hold: ${p.uid} from the device of $root');
  }

  /// Everyone whose suspension is one with [uid]'s: who it came from, and
  /// who got it from them.
  List<String> _family(String uid) {
    final held = Sanctions._held(_modConfigs[this]?.doc ?? const {});
    final from = (held[uid]?['sus'] as Map?)?['from'];
    final root = from is String ? from : uid;
    return [
      for (final e in held.entries)
        if (e.key != uid && (e.key == root || (e.value['sus'] as Map?)?['from'] == root)) e.key,
    ];
  }
}
