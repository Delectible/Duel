import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr/qr.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/account/account.dart';
import '../../core/debug/web_info.dart';
import '../../core/online/doing.dart';
import '../../core/online/handoff_link.dart';
import '../../core/online/join_link.dart';
import '../../core/online/party.dart';
import '../../core/online/screen_kind.dart';
import '../../core/online/social.dart';
import '../../core/theme/split_page.dart';
import '../../core/theme/toon.dart';

/// Settings' "Your devices": one button to the one screen that has it all.
/// Nothing offline.
class DeviceButtons extends StatelessWidget {
  const DeviceButtons({super.key});

  @override
  Widget build(BuildContext context) {
    final social = Social.of(PartyScope.of(context));
    if (social == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: ToonButton(
        key: const Key('devices'),
        color: Toon.card,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        onPressed: () =>
            Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const DevicesScreen())),
        child: Row(
          children: [
            const Icon(Icons.devices_rounded),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Your devices', textAlign: TextAlign.start, style: Toon.text(16)),
                  Text(
                    // The others, from this one.
                    'Play as you on ${switch (ScreenKind.here) {
                      ScreenKind.desktop => 'your phone, a tablet or another browser',
                      ScreenKind.tablet => 'your phone, another tablet or in a browser',
                      ScreenKind.phone => 'a tablet, another phone or in a browser',
                    }}; link one, or enter a code.',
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
  }
}

/// The browser's notifications (Settings): on a tap, as browsers want.
/// On an iPhone, Safari only has them once Duel is on the Home Screen.
class WebPushButton extends StatefulWidget {
  const WebPushButton({super.key});

  @override
  State<WebPushButton> createState() => _WebPushButtonState();
}

class _WebPushButtonState extends State<WebPushButton> {
  var _asking = false;

  @override
  Widget build(BuildContext context) {
    final social = Social.of(PartyScope.of(context));
    if (!kIsWeb || social == null) return const SizedBox.shrink();
    final state = WebInfo.notifications, framed = WebInfo.framed;
    final (title, line) = switch (state) {
      'granted' => ('Notifications on', 'Invites and your turn reach you here.'),
      // A browser never asks inside another page's frame.
      _ when framed => ('Turn on notifications', 'Opens Duel in your browser. Turn them on there.'),
      'denied' => ('Notifications blocked', 'Allow them for this site in your browser settings.'),
      null when WebInfo.apple && !WebInfo.standalone => (
        'Notifications',
        'On iPhone: tap Share, then Add to Home Screen, and open Duel from there.',
      ),
      null => ('Notifications', 'This browser has none.'),
      _ => ('Turn on notifications', 'Hear about invites and your turn.'),
    };
    final canAsk = state == 'default' || framed && state != 'granted';
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: ToonButton(
        key: const Key('web push'),
        color: Toon.card,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        onPressed: !canAsk || _asking
            ? null
            : () async {
                if (framed) return LinkCodeCard.open('${JoinLink.site}/');
                setState(() => _asking = true);
                await social.askForNotifications(force: true);
                if (mounted) setState(() => _asking = false);
              },
        child: Row(
          children: [
            Icon(state == 'granted' ? Icons.notifications_active_rounded : Icons.notifications_rounded),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, textAlign: TextAlign.start, style: Toon.text(16)),
                  Text(
                    line,
                    textAlign: TextAlign.start,
                    style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A code (and its QR) for the other device, good for ten minutes, with
/// Copy. [start]: ask for one at once; else a "Show a code" button first.
class LinkCodeCard extends StatefulWidget {
  const LinkCodeCard({super.key, this.start = false, this.appButton});

  final bool start;

  /// An "Open Duel" button that hands this player to the app on the same
  /// phone (null: an Android phone's or tablet's browser; tests say).
  final bool? appButton;

  /// Opens the app with the handoff link (tests put their own here).
  static Future<void> Function(String url) open = (url) => launchUrl(Uri.parse(url));

  @override
  State<LinkCodeCard> createState() => _LinkCodeCardState();
}

class _LinkCodeCardState extends State<LinkCodeCard> {
  ({String code, DateTime until})? _link;
  String? _error;
  var _asked = false;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    if (widget.start) WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_start()));
  }

  Future<void> _start() async {
    final social = Social.of(PartyScope.read(context));
    if (social == null) return;
    setState(() => (_error = _link = null, _asked = true));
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
      if (mounted) setState(() => _error = OnlineError.unreachable);
    }
  }

  void _copy(String code) {
    unawaited(Clipboard.setData(ClipboardData(text: code)));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Code copied')));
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
    if (!_asked) {
      return ToonButton(
        key: const Key('link out'),
        color: Toon.yellow,
        padding: const EdgeInsets.all(14),
        onPressed: _start,
        child: Text('Show a code', style: Toon.text(18, weight: FontWeight.w700)),
      );
    }
    if (_error != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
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
        ],
      );
    }
    if (link == null) {
      return const Center(
        child: Padding(padding: EdgeInsets.all(24), child: ToonSpinner()),
      );
    }
    return ToonBox(
      color: Toon.yellow,
      child: Column(
        children: [
          Text('Your link code', style: Toon.text(15, color: Toon.inkLight)),
          FittedBox(
            child: Text(
              over ? '--------' : link.code,
              key: const Key('link code'),
              style: Toon.text(40, weight: FontWeight.w700, color: Toon.inkLight).copyWith(letterSpacing: 6),
            ),
          ),
          if (!over) ...[
            const SizedBox(height: 4),
            // The same phone: straight into the app as you (or to Google
            // Play, and this button again once it's installed).
            if (widget.appButton ??
                (kIsWeb &&
                    defaultTargetPlatform == TargetPlatform.android &&
                    ScreenKind.here != ScreenKind.desktop)) ...[
              ToonButton(
                key: const Key('link open app'),
                color: Toon.green,
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                onPressed: () => unawaited(LinkCodeCard.open(HandoffLink.intent(link.code))),
                child: Text('Open Duel', style: Toon.text(18, weight: FontWeight.w700)),
              ),
              const SizedBox(height: 8),
            ],
            ToonButton(
              key: const Key('link copy'),
              color: Toon.card,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              onPressed: () => _copy(link.code),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.copy_rounded, size: 18),
                  const SizedBox(width: 6),
                  Text('Copy', style: Toon.text(15)),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
              // The handoff link: a phone's camera opens it (in Duel if
              // it's there, else in its browser) and the device is linked.
              child: QrPicture(key: const Key('link qr'), text: HandoffLink.url(link.code), size: 150),
            ),
            const SizedBox(height: 6),
            Text(
              'Or point the other device’s camera here.',
              textAlign: TextAlign.center,
              style: Toon.text(13, color: Toon.inkLight),
            ),
          ],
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
    );
  }
}

/// On a device already playing: just the code (the devices screen has it
/// too).
class LinkOutScreen extends StatelessWidget {
  const LinkOutScreen({super.key});

  @override
  Widget build(BuildContext context) => DoingMark(
    doing: DoingNow.menu,
    child: Scaffold(
      body: SplitPage(
        left: [
          _header(context, 'Link a device'),
          const SizedBox(height: 16),
          Text(_linkOutHow, style: Toon.text(16, weight: FontWeight.w500)),
          const SizedBox(height: 16),
        ],
        right: const [LinkCodeCard(start: true), SizedBox(height: 16)],
      ),
    ),
  );
}

const _linkOutHow =
    'On the other device, open Duel (the app, or Duel in a browser) and enter this code: on its first '
    'open tap "Link it", or go to Settings > Your devices. Both then play as you: the same balance, '
    'friends, things you own and record.';

/// From the browser: carry this player over to the app (the phone's own,
/// or a phone beside a computer). The same code as [LinkOutScreen], said
/// for someone who has never heard of linking.
class HandoffScreen extends StatelessWidget {
  const HandoffScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final desk = ScreenKind.here == ScreenKind.desktop;
    return DoingMark(
      doing: DoingNow.menu,
      child: Scaffold(
        body: SplitPage(
          left: [
            _header(context, desk ? 'Continue on your phone' : 'Continue in the app'),
            const SizedBox(height: 16),
            Text(
              desk
                  ? 'Point your phone’s camera at the code. Duel opens there as you: the same name, '
                        'friends, balance and party. No app on it yet? It opens in the phone’s browser, '
                        'still as you.'
                  : 'Open Duel and it carries on as you: the same name, friends, balance and party. '
                        'No app yet? The button goes to the store; once it’s installed, come back to '
                        'this page and press it again.',
              style: Toon.text(16, weight: FontWeight.w500),
            ),
            const SizedBox(height: 8),
            Text(
              'Or copy the code, open the app, and on its first screen choose Link it, then Paste.',
              style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
            ),
            const SizedBox(height: 16),
          ],
          right: const [LinkCodeCard(start: true), SizedBox(height: 16)],
        ),
      ),
    );
  }
}

/// Typing in the other device's code: this device then plays as that
/// player (its own account is left behind). A 1.7 phone's move code works
/// here too.
class LinkCodeEntry extends StatefulWidget {
  const LinkCodeEntry({super.key});

  @override
  State<LinkCodeEntry> createState() => _LinkCodeEntryState();
}

class _LinkCodeEntryState extends State<LinkCodeEntry> {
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
    // A pasted handoff link works as well as its code.
    final error = await social.linkIn(HandoffLink.codeFrom(_code.text));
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

  /// What was copied on the other device (its code, or the handoff link).
  Future<void> _paste() async {
    final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    final code = HandoffLink.codeFrom(text).toUpperCase().replaceAll(RegExp('[^A-Z0-9]'), '');
    if (!mounted) return;
    if (code.length != 8) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('No code copied yet. Copy it on the other device first.')),
        );
      return;
    }
    _code.text = code;
    await _go();
  }

  @override
  Widget build(BuildContext context) => ToonBox(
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
        const SizedBox(height: 8),
        // Copied in the browser ("Continue in the app"): no typing.
        Align(
          alignment: Alignment.centerLeft,
          child: ToonButton(
            key: const Key('link paste'),
            color: Toon.card,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            onPressed: _busy ? null : _paste,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.content_paste_rounded, size: 18),
                const SizedBox(width: 6),
                Text('Paste', style: Toon.text(15)),
              ],
            ),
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
  );
}

/// On the device being linked, from the welcome screen: just the code
/// entry.
class LinkInScreen extends StatelessWidget {
  const LinkInScreen({super.key});

  @override
  Widget build(BuildContext context) => DoingMark(
    doing: DoingNow.menu,
    child: Scaffold(
      body: SplitPage(
        left: [
          _header(context, 'Link this device'),
          const SizedBox(height: 16),
          Text(_linkInHow, style: Toon.text(16, weight: FontWeight.w500)),
          const SizedBox(height: 16),
        ],
        right: const [LinkCodeEntry(), SizedBox(height: 16)],
      ),
    ),
  );
}

const _linkInHow =
    'On the device you already play on: Settings > Your devices > Show a code. Type it in here. '
    'This device then plays as that player; whatever is on it now is left behind.';

/// Your devices, all in one: each device (name, last seen, this one
/// marked) with Remove; a code to link another; and entering another
/// device's code.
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
      if (mounted) setState(() => _error = OnlineError.unreachable);
    }
  }

  Future<void> _remove(LinkedDevice d) async {
    final yes = await showToonDialog<bool>(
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
            const SizedBox(height: 12),
            Text(
              'Every device here plays as you, with the same balance, friends, things you own and record. '
              'Lost one, or sold it? Remove it: it starts afresh as a new player.',
              style: Toon.text(15, weight: FontWeight.w500, color: Toon.muted),
            ),
            const SizedBox(height: 12),
            ..._list(devices, now),
            const SizedBox(height: 16),
          ],
          right: [
            Text('Link another device', style: Toon.text(18, weight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(
              _linkOutHow,
              style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
            ),
            const SizedBox(height: 10),
            const LinkCodeCard(),
            const SizedBox(height: 20),
            Text('Have a code?', style: Toon.text(18, weight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(
              'Another device shows one: type it in to make this device that player. '
              'Whatever is on this one now is left behind.',
              style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
            ),
            const SizedBox(height: 10),
            const LinkCodeEntry(),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }

  List<Widget> _list(List<LinkedDevice>? devices, DateTime now) => [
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
        child: Padding(padding: EdgeInsets.all(24), child: ToonSpinner()),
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
                  _ when d.label.contains('Pad') || d.label.contains('tablet') => Icons.tablet_rounded,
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
  ];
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
