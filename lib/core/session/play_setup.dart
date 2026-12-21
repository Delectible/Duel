import 'package:flutter/widgets.dart';

import 'package:duel_engine/difficulty.dart';

import '../online/party.dart';

/// Who you're playing with: bots, or a friend in a party.
enum PlayMode { bots, friends }

/// How a party chooses the next game.
enum PickRule {
  host('Host decides'),
  vote('Vote'),
  firstCome('First come');

  const PickRule(this.label);

  final String label;
}

/// The connection bar's state: shared by every screen.
class PlaySetup extends ChangeNotifier {
  PlaySetup({PartyService? party}) {
    this.party = party;
  }

  static const maxBots = 5;

  /// Your online party (null until online has started, or offline).
  PartyService? get party => _party;
  PartyService? _party;

  set party(PartyService? p) {
    if (p == _party) return;
    _party?.removeListener(notifyListeners);
    _party = p?..addListener(notifyListeners);
    notifyListeners();
  }

  PlayMode _mode = PlayMode.bots;
  Difficulty _difficulty = Difficulty.normal;
  int _botCount = 1;
  PickRule _pickRule = PickRule.host;

  /// In a party (or on the way back into one): Friend, whatever the bar
  /// last said. Bots means leaving the party first (the bar asks).
  bool get inParty => _party != null && (_party!.inParty || _party!.account.partyId != null);

  PlayMode get mode => inParty ? PlayMode.friends : _mode;
  Difficulty get difficulty => _difficulty;
  int get botCount => _botCount;
  PickRule get pickRule => _pickRule;

  /// People in your party (just you until a friend joins).
  int get partySize => party != null && party!.inParty ? party!.size : 1;

  /// Players at the table, you included.
  int get players => mode == PlayMode.bots ? 1 + _botCount : partySize;

  set mode(PlayMode v) => _set(() => _mode = v);
  set difficulty(Difficulty v) => _set(() => _difficulty = v);
  set botCount(int v) => _set(() => _botCount = v.clamp(1, maxBots));
  set pickRule(PickRule v) => _set(() => _pickRule = v);

  void _set(VoidCallback change) {
    change();
    notifyListeners();
  }
}

class PlaySetupScope extends InheritedNotifier<PlaySetup> {
  const PlaySetupScope({super.key, required PlaySetup setup, required super.child}) : super(notifier: setup);

  static PlaySetup of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PlaySetupScope>()!.notifier!;

  static PlaySetup? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PlaySetupScope>()?.notifier;

  static PlaySetup? read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<PlaySetupScope>()?.notifier;
}
