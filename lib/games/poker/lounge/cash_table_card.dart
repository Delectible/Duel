import 'dart:math';

import 'package:duel_engine/cards.dart';
import 'package:duel_engine/poker/cash.dart';
import 'package:flutter/material.dart';

import '../../../core/account/account.dart';
import '../../../core/avatars/faces.dart';
import '../../../core/cards/card_view.dart';
import '../../../core/sound/sound.dart';
import '../../../core/table/felts.dart';
import '../../../core/theme/toon.dart';
import '../../../core/web/desktop.dart';
import '../ui/cash_screen.dart';
import '../ui/chips.dart';
import 'lounge_modes.dart';

/// Someone at a cash table, as drawn.
Persona cashPersona(CashSeat s) => s.bot
    ? Persona.bot(s.name, Look.values.asNameMap()[s.look] ?? Look.cap)
    : Persona(
        name: s.name,
        look: Look.headband,
        avatar: s.avatar == null ? Avatar.forName(s.name) : Avatar.fromJson(s.avatar!),
      );

/// A cash table in the lobby: a picture of it with everyone who's sitting
/// there, then its name, its stakes, what it costs to sit, and Sit down.
class CashTableCard extends StatelessWidget {
  const CashTableCard({
    super.key,
    required this.table,
    required this.balance,
    required this.onSit,
    this.yours = false,
    this.friends = const {},
  });

  final CashTableState table;
  final int balance;
  final VoidCallback onSit;

  /// You're seated here (shared tables).
  final bool yours;

  /// Your party's people: marked at the table.
  final Set<String> friends;

  static String _lure(CashStake s) => switch (s.level) {
    0 => s.isDraw ? 'No blinds. See your five for free.' : 'No blinds. See your cards for free.',
    1 => 'Where the regulars sit.',
    2 => 'Big pots. Bigger nerves.',
    _ => 'The best seats in the house.',
  };

  @override
  Widget build(BuildContext context) {
    final money = (AccountScope.maybeRead(context) ?? Account()).money;
    final s = table.stake;
    final felt = cashFelt(s);
    final locked = !yours && balance < s.unlockAt;
    final broke = !locked && balance < s.minBuyIn;
    final people = table.people.toList();
    final full = table.filled >= cashSeats && table.seats.nonNulls.every((x) => !x.bot);
    final why = yours
        ? null
        : locked
        ? 'Unlocks at ${money(s.unlockAt)}'
        : broke
        ? 'Needs ${money(s.minBuyIn)} to sit'
        : full
        ? 'Full'
        : null;
    final open = why == null;
    return Semantics(
      button: open,
      child: GestureDetector(
        key: Key('table ${s.name}'),
        onTap: open
            ? () {
                Sound.play(Sfx.tap, gain: 0.6);
                onSit();
              }
            : null,
        child: Container(
          decoration: BoxDecoration(
            color: Lounge.panel,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: open ? Lounge.gold : Lounge.dim.withValues(alpha: 0.4), width: 2.5),
            boxShadow: [BoxShadow(color: Lounge.night, offset: const Offset(0, 5))],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 184,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    RepaintBoundary(
                      child: Opacity(
                        opacity: locked ? 0.4 : 1,
                        child: CashTablePicture(table: table, felt: felt, friends: friends),
                      ),
                    ),
                    if (locked)
                      Center(
                        child: Container(
                          width: 54,
                          height: 54,
                          decoration: BoxDecoration(
                            color: Lounge.night,
                            shape: BoxShape.circle,
                            border: Border.all(color: Lounge.gold, width: 2.5),
                          ),
                          child: const Icon(Icons.lock_rounded, color: Lounge.gold, size: 28),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                s.label,
                                style: Toon.text(22, weight: FontWeight.w700, color: Lounge.lamp),
                              ),
                              Text(
                                _lure(s),
                                style: Toon.text(14, weight: FontWeight.w500, color: Lounge.cream),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (open)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                            decoration: BoxDecoration(
                              color: Lounge.gold,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Lounge.night, width: 2),
                              boxShadow: [BoxShadow(color: Lounge.night, offset: const Offset(0, 3))],
                            ),
                            child: Text(
                              yours ? 'Back to your seat' : 'Sit down',
                              style: Toon.text(15, weight: FontWeight.w700, color: Lounge.night),
                            ),
                          )
                        else
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 130),
                            child: Text(
                              why,
                              textAlign: TextAlign.right,
                              style: Toon.text(14, weight: FontWeight.w700, color: Lounge.gold),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 9),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        _Fact(Icons.toll_rounded, stakeRates(s)),
                        _Fact(
                          Icons.account_balance_wallet_rounded,
                          'Buy in ${chips(s.minBuyIn)}–${chips(s.maxBuyIn)}',
                        ),
                        _Fact(Icons.smart_toy_rounded, '${s.difficulty.label} bots'),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      people.isEmpty
                          ? '${table.filled} at the table · all bots'
                          : '${people.length} ${people.length == 1 ? 'person' : 'people'} here: '
                                '${people.map((p) => friends.contains(p.id) ? '★ ${p.name}' : p.name).join(', ')}',
                      key: Key('table ${s.name} people'),
                      style: Toon.text(
                        13,
                        weight: FontWeight.w600,
                        color: people.isEmpty ? Lounge.dim : Lounge.lamp,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ).tileLift,
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact(this.icon, this.text);

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(color: Lounge.night, borderRadius: BorderRadius.circular(9)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: Lounge.gold),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            text,
            style: Toon.text(12.5, weight: FontWeight.w600, color: Lounge.cream),
          ),
        ),
      ],
    ),
  );
}

/// The table under its lamp: the cloth and rail in the stake's colours,
/// the cards and the pot in the middle, faces in their seats and the empty
/// chairs between them.
class CashTablePicture extends StatelessWidget {
  const CashTablePicture({super.key, required this.table, required this.felt, this.friends = const {}});

  final CashTableState table;
  final Felt felt;
  final Set<String> friends;

  /// The hand on the cloth: the same at a table every time.
  static const _boards = [
    ['9h', '9c', '4s'],
    ['Ks', 'Td', '7h'],
    ['Ah', 'Kh', 'Qh'],
    ['As', 'Ad', 'Js'],
  ];

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final h = box.maxHeight, w = box.maxWidth;
      final tw = min(w * 0.8, 330.0), th = h * 0.66;
      final mid = Offset(w / 2, h * 0.52);
      final face = (h * 0.24).clamp(34.0, 46.0);
      final s = table.stake;
      // Clockwise from the bottom, a little towards the corners.
      Offset spot(int i) {
        final a = pi / 2 + (i + 0.5) * 2 * pi / cashSeats;
        return mid + Offset(cos(a) * tw * 0.5, sin(a) * th * 0.5);
      }

      final card = h * 0.125;
      return Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _RoomPainter(felt, Rect.fromCenter(center: mid, width: tw, height: th), Lounge.night),
            ),
          ),
          Positioned.fromRect(
            rect: Rect.fromCenter(center: mid, width: tw * 0.62, height: th * 0.62),
            child: IgnorePointer(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (s.isDraw)
                    // Five to a hand, nothing shared: a fan face down.
                    SizedBox(
                      width: card * 3.4,
                      height: card * 1.6,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          for (var i = 0; i < 5; i++)
                            Transform.translate(
                              offset: Offset((i - 2) * card * 0.52, (i - 2).abs() * card * 0.06),
                              child: Transform.rotate(
                                angle: (i - 2) * 0.13,
                                child: CardView(
                                  card: PlayingCard.parse(const ['Js', 'Jd', '8c', '5h', '2s'][i]),
                                  width: card,
                                  faceUp: i < 2,
                                ),
                              ),
                            ),
                        ],
                      ),
                    )
                  else
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < 5; i++)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 1.5),
                            child: CardView(
                              card: PlayingCard.parse(i < 3 ? _boards[s.level][i] : '2c'),
                              width: card,
                              faceUp: i < 3,
                            ),
                          ),
                      ],
                    ),
                  const SizedBox(height: 5),
                  Transform.scale(
                    scale: 0.82,
                    child: ChipPile(
                      amount: s.bigBlind * const [13, 14, 17, 26][s.level],
                      stacks: 3,
                      perStack: 4,
                      label: 'Pot ',
                    ),
                  ),
                ],
              ),
            ),
          ),
          for (final (i, seat) in table.seats.indexed)
            Positioned(
              left: spot(i).dx - face / 2,
              top: spot(i).dy - face / 2,
              child: seat == null
                  ? Container(
                      width: face,
                      height: face,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Lounge.night.withValues(alpha: 0.55),
                        border: Border.all(color: Lounge.gold.withValues(alpha: 0.7), width: 2),
                      ),
                      child: Icon(
                        Icons.event_seat_rounded,
                        size: face * 0.5,
                        color: Lounge.gold.withValues(alpha: 0.8),
                      ),
                    )
                  : Container(
                      decoration: seat.bot
                          ? null
                          : BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: friends.contains(seat.id) ? Toon.green : Lounge.gold,
                                width: 3,
                              ),
                            ),
                      child: Face(cashPersona(seat), size: face),
                    ),
            ),
        ],
      );
    },
  );
}

class _RoomPainter extends CustomPainter {
  _RoomPainter(this.felt, this.table, this.night);

  final Felt felt;
  final Rect table;
  final Color night;

  @override
  void paint(Canvas canvas, Size size) {
    final all = Offset.zero & size;
    canvas.drawRect(all, Paint()..color = night);
    // The lamp: its light on the wall behind, and the shade up top.
    canvas.drawRect(
      all,
      Paint()
        ..shader = RadialGradient(
          center: Alignment(0, 2 * table.center.dy / size.height - 1),
          radius: 0.95,
          colors: [
            Color.lerp(felt.lit, Lounge.lamp, 0.45)!.withValues(alpha: 0.5),
            felt.felt.withValues(alpha: 0.22),
            night.withValues(alpha: 0),
          ],
          stops: const [0, 0.55, 1],
        ).createShader(all),
    );
    final r = Radius.circular(table.height / 2);
    final rail = RRect.fromRectAndRadius(table, r);
    canvas.drawRRect(rail.shift(const Offset(0, 9)), Paint()..color = Colors.black.withValues(alpha: 0.45));
    canvas.drawRRect(
      rail,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color.lerp(felt.rail, Colors.white, 0.18)!, felt.rail],
        ).createShader(table),
    );
    final ink = Paint()
      ..color = Toon.inkLight
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5;
    canvas.drawRRect(rail, ink);
    final cloth = rail.deflate(11);
    canvas.drawRRect(
      cloth,
      Paint()
        ..shader = RadialGradient(
          colors: [Color.lerp(felt.lit, Lounge.lamp, 0.14)!, felt.lit, felt.felt],
          stops: const [0, 0.45, 1],
          radius: 0.9,
        ).createShader(cloth.outerRect),
    );
    canvas.drawRRect(cloth, ink..strokeWidth = 2);
    canvas.drawRRect(
      cloth.deflate(table.height * 0.11),
      Paint()
        ..color = felt.line.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    if (felt.gold) {
      canvas.drawRRect(
        rail.deflate(4),
        Paint()
          ..color = felt.line
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6,
      );
    }
  }

  @override
  bool shouldRepaint(_RoomPainter old) => old.felt != felt || old.table != table || old.night != night;
}
