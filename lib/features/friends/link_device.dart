import 'dart:async';

import 'package:flutter/material.dart';
import 'package:qr/qr.dart';

import '../../core/account/account.dart';
import '../../core/online/doing.dart';
import '../../core/online/party.dart';
import '../../core/online/social.dart';
import '../../core/theme/split_page.dart';
import '../../core/theme/toon.dart';

/// Settings' "Your devices": link another device, enter another device's
/// code, see and remove your devices. Nothing offline.
class DeviceButtons extends StatelessWidget {
  const DeviceButtons({super.key});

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
                  Text(title, textAlign: TextAlign.start, style: Toon.text(16)),
                  Text(
                    about,
                    textAlign: TextAlign.start,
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
        Text('Your devices', style: Toon.text(18, weight: FontWeight.w700)),
        const SizedBox(height: 8),
        button(
          'link out',
          Icons.devices_rounded,
          'Link a device',
          'Play as you on a tablet, another phone or in a browser: same pips, friends and record.',
          const LinkOutScreen(),
        ),
        button(
          'link in',
          Icons.pin_rounded,
          'Have a code?',
          'Another device shows one: make this device that player.',
          const LinkInScreen(),
        ),
        button(
          'devices',
          Icons.phonelink_setup_rounded,
          'Your devices',
          'Where you play as you. Remove one you no longer use.',
          const DevicesScreen(),
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}

/// On a device already playing: a code (and its QR) for the other device,
/// good for ten minutes.
class LinkOutScreen extends StatefulWidget {
  const LinkOutScreen({super.key});

  @override
  State<LinkOutScreen> createState() => _LinkOutScreenState();
}

class _LinkOutScreenState extends State<LinkOutScreen> {
  ({String code, DateTime until})? _link;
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
    setState(() => _error = _link = null);
    try {
      final link = await social.linkOut();
      if (!mounted) return;
      setState(() => _link = link);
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
    final link = _link;
    final left = link?.until.difference(DateTime.now());
    final over = left != null && left.isNegative;
    if (over) _tick?.cancel();
    return DoingMark(
      doing: DoingNow.menu,
      child: Scaffold(
        body: SplitPage(
          left: [
            _header(context, 'Link a device'),
            const SizedBox(height: 16),
            Text(
              'On the other device, open Duel (the app, or Duel in a browser) and enter this code: '
              'on its first open tap "Link it", or go to Settings > Have a code?',
              style: Toon.text(16, weight: FontWeight.w500),
            ),
            const SizedBox(height: 12),
            Text(
              'Then both play as you: the same pips, friends, things you own and record. '
              'This device stays linked too.',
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
                key: const Key('link retry'),
                color: Toon.yellow,
                onPressed: _start,
                child: const Text('Try again'),
              ),
            ] else if (link == null)
              const Center(
                child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()),
              )
            else
              ToonBox(
                color: Toon.yellow,
                child: Column(
                  children: [
                    Text('Your link code', style: Toon.text(15, color: Toon.inkLight)),
                    FittedBox(
                      child: Text(
                        over ? '--------' : link.code,
                        key: const Key('link code'),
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
                        child: QrPicture(text: link.code, size: 150),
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
                        key: const Key('link new code'),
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

/// On the device being linked: type in the other device's code and play
/// as that player (this device's own account is left behind). A 1.7
/// phone's move code works here too.
class LinkInScreen extends StatefulWidget {
  const LinkInScreen({super.key});

  @override
  State<LinkInScreen> createState() => _LinkInScreenState();
}

class _LinkInScreenState extends State<LinkInScreen> {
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
    final error = await social.linkIn(_code.text);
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
          _header(context, 'Link this device'),
          const SizedBox(height: 16),
          Text(
            'On the device you already play on: Settings > Link a device. It shows a code: type it in here.',
            style: Toon.text(16, weight: FontWeight.w500),
          ),
          const SizedBox(height: 12),
          Text(
            'This device then plays as that player. Whatever is on it now is left behind.',
            style: Toon.text(15, weight: FontWeight.w500, color: Toon.muted),
          ),
          const SizedBox(height: 16),
        ],
        right: [
          ToonBox(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Link code', style: Toon.text(18, weight: FontWeight.w700)),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: Toon.box(Toon.paper, radius: 12, shadow: 0),
                  child: TextField(
                    key: const Key('link code field'),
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
                  key: const Key('link here'),
                  color: Toon.purple,
                  padding: const EdgeInsets.all(14),
                  onPressed: _busy ? null : _go,
                  child: Text(
                    _busy ? 'Linking…' : 'Link this device',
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

/// Your devices: each one's name and when it was last seen, this one
/// marked; Remove takes one off your player (it starts afresh).
class DevicesScreen extends StatefulWidget {
  const DevicesScreen({super.key});

  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends State<DevicesScreen> {
  List<LinkedDevice>? _devices;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_load()));
  }

  Future<void> _load([Future<List<LinkedDevice>> Function(Social s)? how]) async {
    final social = Social.of(PartyScope.read(context));
    if (social == null) return;
    setState(() => _error = null);
    try {
      final list = await (how ?? (s) => s.devices())(social);
      if (mounted) setState(() => _devices = list);
    } on OnlineError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on Object {
      if (mounted) setState(() => _error = "Couldn't reach the server. Check your connection and try again.");
    }
  }

  Future<void> _remove(LinkedDevice d) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Toon.card,
        title: Text(
          'Remove ${d.you ? 'this device' : d.label}?',
          style: Toon.text(20, weight: FontWeight.w700),
        ),
        content: Text(
          d.you
              ? 'This device stops playing as you and starts afresh as a new player. '
                    'Your other devices keep everything.'
              : 'It stops playing as you and starts afresh as a new player the next time it opens Duel. '
                    'You can link it again later.',
          style: Toon.text(16, weight: FontWeight.w500),
        ),
        actions: [
          TextButton(
            key: const Key('cancel remove device'),
            onPressed: () => Navigator.of(context).pop(false),
            child: Text('Keep it', style: Toon.text(16)),
          ),
          TextButton(
            key: const Key('confirm remove device'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text('Remove', style: Toon.text(16, color: Toon.red)),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    await _load((s) => s.removeDevice(d.id));
    if (d.you && mounted) Navigator.of(context).popUntil((r) => r.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final devices = _devices;
    final now = DateTime.now();
    return DoingMark(
      doing: DoingNow.menu,
      child: Scaffold(
        body: SplitPage(
          left: [
            _header(context, 'Your devices'),
            const SizedBox(height: 16),
            Text(
              'Every device here plays as you, with the same pips, friends, things you own and record.',
              style: Toon.text(16, weight: FontWeight.w500),
            ),
            const SizedBox(height: 12),
            Text(
              'Lost one, or sold it? Remove it: it starts afresh as a new player.',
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
                key: const Key('devices retry'),
                color: Toon.yellow,
                onPressed: _load,
                child: const Text('Try again'),
              ),
            ] else if (devices == null)
              const Center(
                child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()),
              )
            else
              for (final d in devices)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: ToonBox(
                    key: Key('device ${d.id}'),
                    padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
                    child: Row(
                      children: [
                        Icon(switch (d.platform) {
                          'web' => Icons.language_rounded,
                          _ when d.label.contains('Pad') || d.label.contains('tablet') =>
                            Icons.tablet_rounded,
                          _ => Icons.smartphone_rounded,
                        }),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(d.you ? '${d.label} (this one)' : d.label, style: Toon.text(16)),
                              Text(
                                d.you ? 'Here now' : 'Last seen ${ago(d.seen, now)}',
                                style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
                              ),
                            ],
                          ),
                        ),
                        TextButton(
                          key: Key('remove device ${d.id}'),
                          onPressed: () => _remove(d),
                          child: Text('Remove', style: Toon.text(15, color: Toon.red)),
                        ),
                      ],
                    ),
                  ),
                ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}

/// "just now", "5 min ago", "3 hours ago", "2 days ago".
String ago(DateTime? when, DateTime now) {
  if (when == null) return 'not yet';
  final d = now.difference(when);
  if (d.inMinutes < 2) return 'just now';
  if (d.inHours < 1) return '${d.inMinutes} min ago';
  if (d.inDays < 1) return '${d.inHours} ${d.inHours == 1 ? 'hour' : 'hours'} ago';
  return '${d.inDays} ${d.inDays == 1 ? 'day' : 'days'} ago';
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

/// Home, on a device that hasn't played yet: "Already play on another
/// device?" (once; online only).
class LinkOffer extends StatefulWidget {
  const LinkOffer({super.key});

  /// (Its old name: whoever closed the move offer isn't asked again.)
  static const tip = 'move.offer';

  @override
  State<LinkOffer> createState() => _LinkOfferState();
}

class _LinkOfferState extends State<LinkOffer> {
  void _done(Account account) {
    account.tipShown(LinkOffer.tip);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final account = AccountScope.of(context);
    final social = Social.of(PartyScope.of(context));
    if (social == null || account.sawTip(LinkOffer.tip) || !account.notebook.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: ToonBox(
        key: const Key('link offer'),
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
        child: Row(
          children: [
            const Icon(Icons.devices_rounded),
            const SizedBox(width: 10),
            Expanded(child: Text('Already play on another device?', style: Toon.text(15))),
            TextButton(
              key: const Key('link offer go'),
              onPressed: () {
                _done(account);
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const LinkInScreen()));
              },
              child: Text('Link it', style: Toon.text(15, color: Toon.purple)),
            ),
            IconButton(
              key: const Key('link offer close'),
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
