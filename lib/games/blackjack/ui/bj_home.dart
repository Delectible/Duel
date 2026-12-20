part of 'bj_controller.dart';

/// A home table on this phone: the kitchen table with a box of play chips,
/// against bots. You start with the setup's stack and top up to it
/// whenever you like between hands; nothing touches your pips (or your
/// pips record), but the session is still written down when you leave.
class HomeBjController extends BjController {
  HomeBjController({
    required this.setup,
    required super.account,
    int? chips,
    super.seated,
    super.rng,
    super.pace,
  }) : _chips = chips ?? setup.stack,
       super(table: setup.table(), rules: setup.rules);

  final HomeSetup setup;

  /// Your play chips (what's on the table this round already off them).
  int _chips;

  /// Times you've topped up this sitting.
  int refills = 0;

  @override
  bool get _pips => false;

  @override
  bool get credit => false;

  @override
  int get balance => _chips;

  @override
  void _take(int n) => _chips -= n;

  @override
  void _paid(int staked, int net) => _chips += staked + net;

  @override
  void topUp() {
    if (!canTopUp) return;
    _chips = setup.stack;
    refills++;
    bet = min(max(bet, table.min), maxBet);
    news = null;
    Sound.play(Sfx.chips);
    _say(-1, 'Fresh chips. Good luck!');
    _notify();
  }
}
