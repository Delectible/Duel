import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../../core/account/account.dart';
import '../../core/avatars/faces.dart';
import '../../core/online/friends_service.dart';
import '../../core/online/party.dart';
import '../../core/online/social.dart';
import '../../core/session/places.dart';
import '../../core/sound/sound.dart';
import '../../core/store/shop.dart';
import '../../core/table/table_bits.dart' show Pop, SuitConfetti;
import '../../core/theme/sheet.dart';
import '../../core/theme/toon.dart';
import '../../core/web/desktop.dart';
import '../friends/friends_screen.dart';
import 'store_bits.dart';

/// Something from the store for a friend: who, then a last look at the
/// price, then it's wrapped and on its way. [to]: known already (you came
/// from their tile). True once it's sent.
Future<bool> giveGift(BuildContext context, ShopItem item, {Friend? to}) async {
  final social = Social.of(PartyScope.read(context));
  if (social == null) return false;
  final friend = to ?? await _pickFriend(context, social, item);
  if (friend == null || !context.mounted) return false;
  final sent = await showToonDialog<bool>(
    context: context,
    builder: (_) => _Wrap(friend: friend, item: item, social: social, account: AccountScope.read(context)),
  );
  if (sent != true || !context.mounted) return false;
  Sound.play(Sfx.chips);
  Haptics.confirm();
  toonSnack(
    context,
    '${friend.name} has a present to open.',
    color: Toon.green,
    icon: Icons.card_giftcard_rounded,
  );
  return true;
}

Future<Friend?> _pickFriend(BuildContext context, Social social, ShopItem item) {
  if (!social.friends.loaded) unawaited(social.friends.refresh());
  return showToonSheet<Friend>(
    context,
    height: 0.6,
    builder: (context) => ListenableBuilder(
      listenable: social.friends,
      builder: (context, _) {
        final friends = [...social.friends.list]
          ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        return ListView(
          key: const Key('gift friends'),
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          children: [
            Text('Who is this for?', style: Toon.text(22, weight: FontWeight.w700)),
            const SizedBox(height: 12),
            if (friends.isEmpty)
              social.friends.loaded
                  ? EmptyState(
                      icon: Icons.group_rounded,
                      title: 'No friends here yet',
                      line: 'Add one with their friend code, then give them something nice.',
                      action: ToonButton(
                        key: const Key('gift add friend'),
                        color: Toon.green,
                        onPressed: () {
                          final nav = Navigator.of(context)..pop();
                          nav.push(placeRoute(Place.friends, (_) => const FriendsScreen()));
                        },
                        child: const Text('Add a friend'),
                      ),
                    )
                  : const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: ToonSpinner(size: 16)),
                    ),
            for (final f in friends)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: ToonButton(
                  key: Key('gift to ${f.name}'),
                  color: Toon.card,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  onPressed: () => Navigator.of(context).pop(f),
                  child: Row(
                    children: [
                      Face(f.persona, size: 40),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          f.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Toon.text(18, weight: FontWeight.w700),
                        ),
                      ),
                      Icon(Icons.chevron_right_rounded, color: Toon.muted),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}

/// The last look before it goes: what, to whom, what it costs.
class _Wrap extends StatefulWidget {
  const _Wrap({required this.friend, required this.item, required this.social, required this.account});

  final Friend friend;
  final ShopItem item;
  final Social social;
  final Account account;

  @override
  State<_Wrap> createState() => _WrapState();
}

class _WrapState extends State<_Wrap> {
  /// This present's own: trying again after an error never pays twice.
  final _id = 'g${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 30)}';
  var _busy = false;
  String? _error;

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await widget.social.friends.give(widget.friend.uid, widget.item, _id);
    if (!mounted) return;
    if (error == null) return Navigator.of(context).pop(true);
    setState(() {
      _busy = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.item, account = widget.account;
    final short = item.price - account.balance;
    return ToonDialog(
      title: '${item.fullName} for ${widget.friend.name}',
      body: short > 0
          ? 'It costs ${account.money(item.price)}. You need ${account.money(short)} more.'
          : '${account.money(item.price)}, and it’s theirs for good. '
                'If they have it already, you get your ${account.currency.noun} back.',
      actions: [
        ToonButton(
          key: const Key('gift no'),
          color: Toon.card,
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: const FittedBox(child: Text('Not now', maxLines: 1)),
        ),
        ToonButton(
          key: const Key('gift yes'),
          color: Toon.green,
          onPressed: _busy || short > 0 ? null : _send,
          child: Pending(
            on: _busy,
            child: FittedBox(child: Text(_error == null ? 'Give it' : 'Try again', maxLines: 1)),
          ),
        ),
      ],
      child: Column(
        children: [
          SizedBox(
            height: (MediaQuery.sizeOf(context).height - 290).clamp(70.0, 110.0),
            child: Center(
              child: ItemArt(
                item: item,
                size: (MediaQuery.sizeOf(context).height - 296).clamp(64.0, 104.0),
                face: item.kind == ItemKind.face ? widget.friend.avatar : account.avatar,
                back: account.cardBack,
              ),
            ),
          ),
          if (_error case final e?) ...[
            const SizedBox(height: 8),
            Text(
              e,
              key: const Key('gift error'),
              textAlign: TextAlign.center,
              style: Toon.text(15, weight: FontWeight.w600, color: Toon.red),
            ),
          ],
        ],
      ),
    );
  }
}

/// Opens the presents waiting for you, one after another.
Future<void> openGifts(BuildContext context) async {
  final social = Social.of(PartyScope.read(context));
  final account = AccountScope.read(context);
  if (social == null) return;
  while (context.mounted && social.friends.gifts.isNotEmpty) {
    final more = await showToonDialog<bool>(
      context: context,
      builder: (_) => _Unwrap(gift: social.friends.gifts.first, friends: social.friends, account: account),
    );
    if (more != true) return;
  }
}

/// A present: the box, a tap, and what was in it.
class _Unwrap extends StatefulWidget {
  const _Unwrap({required this.gift, required this.friends, required this.account});

  final Gift gift;
  final FriendsService friends;
  final Account account;

  @override
  State<_Unwrap> createState() => _UnwrapState();
}

class _UnwrapState extends State<_Unwrap> {
  var _open = false;
  var _had = false;
  final _sets = <Collection>[];

  void _unwrap() {
    final before = widget.account.collectionsDone.toSet();
    _had = widget.friends.open(widget.gift);
    _sets.addAll(widget.account.collectionsDone.where((c) => !before.contains(c)));
    Sound.play(Sfx.winMedium);
    Haptics.confirm();
    setState(() => _open = true);
  }

  @override
  Widget build(BuildContext context) {
    final Gift(:item, :from) = widget.gift;
    final account = widget.account;
    final more = widget.friends.gifts.isNotEmpty;
    final wearable = !_had && !account.wearing(item);
    return ToonDialog(
      title: !_open ? 'A present from $from' : item.fullName,
      body: !_open
          ? 'Go on, open it.'
          : _had
          ? 'You have one already, so $from gets the ${account.currency.noun} back. Still a kind thought!'
          : [
              'From $from. It’s yours for good.',
              for (final s in _sets) '${s.name} set complete! +${account.money(s.prize)}',
            ].join('\n'),
      actions: [
        if (!_open) ...[
          ToonButton(
            key: const Key('gift later'),
            color: Toon.card,
            onPressed: () => Navigator.of(context).pop(false),
            child: const FittedBox(child: Text('Later', maxLines: 1)),
          ),
          ToonButton(
            key: const Key('gift open'),
            color: Toon.green,
            onPressed: _unwrap,
            child: const FittedBox(child: Text('Open it', maxLines: 1)),
          ),
        ] else ...[
          ToonButton(
            key: const Key('gift keep'),
            color: wearable ? Toon.card : Toon.green,
            onPressed: () => Navigator.of(context).pop(true),
            child: FittedBox(child: Text(more ? 'Next one' : 'Lovely', maxLines: 1)),
          ),
          if (wearable)
            ToonButton(
              key: const Key('gift wear'),
              color: Toon.green,
              onPressed: () {
                account.wear(item);
                Navigator.of(context).pop(true);
              },
              child: FittedBox(
                child: Text(switch (item.kind) {
                  ItemKind.face => 'Put it on',
                  ItemKind.music => 'Play it',
                  _ => 'Use it',
                }, maxLines: 1),
              ),
            ),
        ],
      ],
      child: SizedBox(
        // (Short screens: the buttons stay in view.)
        height: (MediaQuery.sizeOf(context).height - 265).clamp(84.0, 150.0),
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (_open && !_had) const Positioned.fill(child: SuitConfetti()),
            if (_open)
              Pop(
                child: ItemArt(
                  item: item,
                  size: min(130, MediaQuery.sizeOf(context).height * 0.27),
                  face: account.avatar,
                  back: account.cardBack,
                ),
              )
            else
              GestureDetector(
                onTap: _unwrap,
                child: GiftBox(
                  size: min(128, MediaQuery.sizeOf(context).height * 0.26),
                  color: giftColor(widget.gift.id),
                ),
              ).clickable.named('Open the present'),
          ],
        ),
      ),
    );
  }
}

/// A present's paper: its own, always the same.
Color giftColor(String id) => const [
  Toon.red,
  Toon.purple,
  Toon.blue,
  Toon.green,
  Toon.orange,
][id.codeUnits.fold(0, (a, c) => (a * 31 + c) & 0xFFFF) % 5];

/// A wrapped present: paper, ribbon, bow.
class GiftBox extends StatelessWidget {
  const GiftBox({super.key, required this.size, this.color = Toon.red});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _GiftPainter(color));
}

class _GiftPainter extends CustomPainter {
  const _GiftPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 100);
    final line = Paint()
      ..color = Toon.inkLight
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeJoin = StrokeJoin.round;
    void shape(Path p, Color c) => canvas
      ..drawPath(p, Paint()..color = c)
      ..drawPath(p, line);
    Path box(double l, double t, double r, double b, double corner) =>
        Path()..addRRect(RRect.fromLTRBR(l, t, r, b, Radius.circular(corner)));
    const ribbon = Toon.yellow;
    canvas.drawOval(
      const Rect.fromLTRB(12, 88, 88, 98),
      Paint()..color = Colors.black.withValues(alpha: 0.18),
    );
    // The box, its far side in shade, the ribbon down the middle.
    shape(box(14, 46, 86, 93, 6), color);
    canvas.drawRRect(
      RRect.fromLTRBR(16, 48, 84, 56, const Radius.circular(3)),
      Paint()..color = Colors.black.withValues(alpha: 0.16),
    );
    shape(Path()..addRect(const Rect.fromLTRB(42, 47, 58, 92)), ribbon);
    // The lid.
    shape(box(8, 32, 92, 50, 6), Color.lerp(color, Colors.white, 0.14)!);
    shape(Path()..addRect(const Rect.fromLTRB(41, 33, 59, 49)), ribbon);
    // The bow.
    for (final s in [-1.0, 1.0]) {
      Offset at(double x, double y) => Offset(50 + s * x, y);
      final a = at(4, 27), b = at(12, 4), c = at(38, 2), d = at(32, 20), e = at(28, 32), f = at(12, 32);
      shape(
        Path()
          ..moveTo(a.dx, a.dy)
          ..cubicTo(b.dx, b.dy, c.dx, c.dy, d.dx, d.dy)
          ..cubicTo(e.dx, e.dy, f.dx, f.dy, a.dx, a.dy)
          ..close(),
        ribbon,
      );
    }
    shape(Path()..addOval(const Rect.fromLTRB(42, 19, 58, 34)), Color.lerp(ribbon, Colors.white, 0.35)!);
  }

  @override
  bool shouldRepaint(_GiftPainter old) => old.color != color;
}
