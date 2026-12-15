import 'dart:async';

import 'package:flutter/material.dart';
import 'package:qr/qr.dart';

import '../../core/account/account.dart';
import '../../core/online/doing.dart';
import '../../core/online/party.dart';
import '../../core/online/social.dart';
import '../../core/theme/split_page.dart';
import '../../core/theme/toon.dart';

/// Settings' "Your Duel" buttons: move to a new phone, or move here.
/// Nothing offline.
class MovePhoneButtons extends StatelessWidget {
  const MovePhoneButtons({super.key});

  @override
  Widget build(BuildContext context) {
    final social = Social.of(PartyScope.of(context));
    if (social == null) return const SizedBox.shrink();
    Widget button(String key, IconData icon, String title, String about, Widget screen) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: ToonButton(
        key: Key(key),
        color: Toon.card,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen)),
        child: Row(
          children: [
            Icon(icon),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Toon.text(16)),
                  Text(
                    about,
                    style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded),
          ],
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Your Duel', style: Toon.text(18, weight: FontWeight.w700)),
        const SizedBox(height: 8),
        button(
          'move out',
          Icons.phonelink_rounded,
          'Move to a new phone',
          'Your pips, friends, things you own and your record go with you.',
          const MoveOutScreen(),
        ),
        button(
          'move in',
          Icons.download_rounded,
          'Moving from another phone?',
          'Type in the code your old phone shows.',
          const MoveInScreen(),
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

/// On the old phone: a code (and its QR) for the new phone, good for ten
/// minutes. Your account goes up to Duel's server first.
class MoveOutScreen extends StatefulWidget {
  const MoveOutScreen({super.key});

  @override
  State<MoveOutScreen> createState() => _MoveOutScreenState();
}

class _MoveOutScreenState extends State<MoveOutScreen> {
  ({String code, DateTime until})? _move;
  String? _error;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_start()));
  }

  Future<void> _start() async {
    final social = Social.of(PartyScope.read(context));
    if (social == null) return;
    setState(() => _error = _move = null);
    try {
      final move = await social.moveOut();
      if (!mounted) return;
      setState(() => _move = move);
      _tick?.cancel();
      _tick = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } on OnlineError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on Object {
      if (mounted) setState(() => _error = "Couldn't reach the server. Check your connection and try again.");
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final move = _move;
    final left = move?.until.difference(DateTime.now());
    final over = left != null && left.isNegative;
    if (over) _tick?.cancel();
    return DoingMark(
      doing: DoingNow.menu,
      child: Scaffold(
        body: SplitPage(
          left: [
            _header(context, 'Move to a new phone'),
            const SizedBox(height: 16),
            Text(
              'On your new phone: install Duel, open Settings, tap "Moving from another phone?" '
              'and type in this code. Everything comes with you: your pips, friends, the things '
              'you own, your record and settings.',
              style: Toon.text(16, weight: FontWeight.w500),
            ),
            const SizedBox(height: 12),
            Text(
              'Then this phone starts afresh, as a new player.',
              style: Toon.text(15, weight: FontWeight.w500, color: Toon.muted),
            ),
            const SizedBox(height: 16),
          ],
          right: [
            if (_error != null) ...[
              ToonBox(
                child: Text(_error!, style: Toon.text(16, weight: FontWeight.w500)),
              ),
              const SizedBox(height: 10),
              ToonButton(
                key: const Key('move retry'),
                color: Toon.yellow,
                onPressed: _start,
                child: const Text('Try again'),
              ),
            ] else if (move == null)
              const Center(
                child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()),
              )
            else
              ToonBox(
                color: Toon.yellow,
                child: Column(
                  children: [
                    Text('Your move code', style: Toon.text(15, color: Toon.inkLight)),
                    FittedBox(
                      child: Text(
                        over ? '--------' : move.code,
                        key: const Key('move code'),
                        style: Toon.text(
                          40,
                          weight: FontWeight.w700,
                          color: Toon.inkLight,
                        ).copyWith(letterSpacing: 6),
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (!over)
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: QrPicture(text: move.code, size: 150),
                      ),
                    const SizedBox(height: 8),
                    Text(
                      over
                          ? 'That code has run out.'
                          : 'Works for ${left!.inMinutes}:${(left.inSeconds % 60).toString().padLeft(2, '0')}',
                      style: Toon.text(15, color: Toon.inkLight),
                    ),
                    if (over) ...[
                      const SizedBox(height: 8),
                      ToonButton(
                        key: const Key('move new code'),
                        color: Toon.card,
                        onPressed: _start,
                        child: const Text('New code'),
                      ),
                    ],
                  ],
                ),
              ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}

/// On the new phone: type in the old phone's code and become that player
/// (this phone's own account is replaced).
class MoveInScreen extends StatefulWidget {
  const MoveInScreen({super.key});

  @override
  State<MoveInScreen> createState() => _MoveInScreenState();
}

class _MoveInScreenState extends State<MoveInScreen> {
  final _code = TextEditingController();
  var _busy = false;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    final social = Social.of(PartyScope.read(context));
    if (social == null || _busy) return;
    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    final error = await social.moveIn(_code.text);
    if (!mounted) return;
    setState(() => _busy = false);
    final account = AccountScope.read(context);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(error ?? 'Welcome back${account.name == 'You' ? '' : ', ${account.name}'}!')),
      );
    if (error == null) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  @override
  Widget build(BuildContext context) => DoingMark(
    doing: DoingNow.menu,
    child: Scaffold(
      body: SplitPage(
        left: [
          _header(context, 'Moving here?'),
          const SizedBox(height: 16),
          Text(
            'On your old phone: Settings > Move to a new phone. It shows a code: type it in here.',
            style: Toon.text(16, weight: FontWeight.w500),
          ),
          const SizedBox(height: 12),
          Text(
            "Whatever is on this phone now is replaced by your old phone's Duel.",
            style: Toon.text(15, weight: FontWeight.w500, color: Toon.muted),
          ),
          const SizedBox(height: 16),
        ],
        right: [
          ToonBox(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Move code', style: Toon.text(18, weight: FontWeight.w700)),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: Toon.box(Toon.paper, radius: 12, shadow: 0),
                  child: TextField(
                    key: const Key('move code field'),
                    controller: _code,
                    maxLength: 8,
                    textCapitalization: TextCapitalization.characters,
                    autocorrect: false,
                    enableSuggestions: false,
                    style: Toon.text(24, weight: FontWeight.w700).copyWith(letterSpacing: 4),
                    cursorColor: Toon.fg,
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      counterText: '',
                      hintText: 'ABCD1234',
                    ),
                    onSubmitted: (_) => _go(),
                  ),
                ),
                const SizedBox(height: 12),
                ToonButton(
                  key: const Key('move here'),
                  color: Toon.purple,
                  padding: const EdgeInsets.all(14),
                  onPressed: _busy ? null : _go,
                  child: Text(
                    _busy ? 'Moving…' : 'Move my Duel here',
                    style: Toon.text(18, weight: FontWeight.w700, color: Toon.on(Toon.purple)),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
        ],
      ),
    ),
  );
}

Widget _header(BuildContext context, String title) => Row(
  children: [
    ToonButton(
      color: Toon.card,
      padding: const EdgeInsets.all(8),
      tooltip: 'Back',
      onPressed: () => Navigator.of(context).pop(),
      child: const Icon(Icons.arrow_back_rounded),
    ),
    const SizedBox(width: 12),
    Expanded(
      child: Text(title, style: Toon.text(26, weight: FontWeight.w700)),
    ),
  ],
);

/// Home, on a phone that hasn't played yet: "Moving from another phone?"
/// (once; online only).
class MoveOffer extends StatefulWidget {
  const MoveOffer({super.key});

  static const tip = 'move.offer';

  @override
  State<MoveOffer> createState() => _MoveOfferState();
}

class _MoveOfferState extends State<MoveOffer> {
  void _done(Account account) {
    account.tipShown(MoveOffer.tip);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.of(context);
    final social = Social.of(PartyScope.of(context));
    if (social == null || account.sawTip(MoveOffer.tip) || !account.notebook.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: ToonBox(
        key: const Key('move offer'),
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
        child: Row(
          children: [
            const Icon(Icons.phonelink_rounded),
            const SizedBox(width: 10),
            Expanded(child: Text('Moving from another phone?', style: Toon.text(15))),
            TextButton(
              key: const Key('move offer go'),
              onPressed: () {
                _done(account);
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const MoveInScreen()));
              },
              child: Text('Move it here', style: Toon.text(15, color: Toon.purple)),
            ),
            IconButton(
              key: const Key('move offer close'),
              tooltip: 'Not now',
              onPressed: () => _done(account),
              icon: Icon(Icons.close_rounded, color: Toon.muted),
            ),
          ],
        ),
      ),
    );
  }
}

/// [text] as a QR code (black on the white it's put on).
class QrPicture extends StatelessWidget {
  const QrPicture({super.key, required this.text, this.size = 160});

  final String text;
  final double size;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(size: Size.square(size), painter: _QrPainter(text)),
  );
}

class _QrPainter extends CustomPainter {
  _QrPainter(this.text);

  final String text;
  late final _qr = QrImage(QrCode(payload: QrPayload.fromString(text)));

  @override
  void paint(Canvas canvas, Size size) {
    final n = _qr.moduleCount;
    final cell = size.shortestSide / n;
    final ink = Paint()..color = Colors.black;
    for (var r = 0; r < n; r++) {
      for (var c = 0; c < n; c++) {
        if (_qr.isDark(r, c)) canvas.drawRect(Rect.fromLTWH(c * cell, r * cell, cell + 0.5, cell + 0.5), ink);
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter old) => old.text != text;
}
