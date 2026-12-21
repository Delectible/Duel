import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../../core/account/account.dart';
import '../../core/online/party.dart';
import '../../core/online/screen_kind.dart';
import '../../core/theme/split_page.dart';
import '../../core/theme/toon.dart';
import 'mod_admin.dart';
import 'mod_bits.dart';
import 'mod_controller.dart';
import 'mod_overview.dart';
import 'mod_parties.dart';
import 'mod_people.dart';
import 'mod_tables.dart';
import 'mod_usage.dart';
import '../../core/web/desktop.dart';

/// The debug menu's Moderator entry: the dashboard on a moderator's phone,
/// else the password first. [api] for tests; else the party's referee.
Future<void> openModerator(BuildContext context, {ModApi? api}) async {
  final party = PartyScope.read(context);
  final account = AccountScope.maybeRead(context);
  final use = api ?? (party == null ? null : RefereeModApi(party));
  if (use == null) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text('Online is off on this ${ScreenKind.here.noun}: no moderator tools.')),
    );
    return;
  }
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => account?.moderator == true ? ModDashboard(api: use) : ModLoginScreen(api: use),
    ),
  );
}

/// The back button and a title, as the other screens have them.
class _Title extends StatelessWidget {
  const _Title(this.title, {this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Row(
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
        child: Text(
          title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Toon.text(26, weight: FontWeight.w700),
        ),
      ),
      ?trailing,
    ],
  );
}

/// The password, once per device: right, and this player is a moderator
/// from then on.
class ModLoginScreen extends StatefulWidget {
  const ModLoginScreen({super.key, required this.api, this.message});

  final ModApi api;

  /// Why we're here (e.g. this device was a moderator and was revoked).
  final String? message;

  @override
  State<ModLoginScreen> createState() => _ModLoginScreenState();
}

class _ModLoginScreenState extends State<ModLoginScreen> {
  final _field = TextEditingController();
  String? _error;
  var _busy = false;

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  Future<void> _unlock() async {
    final password = _field.text.trim();
    if (password.isEmpty || _busy) return;
    setState(() => (_busy = true, _error = null));
    final account = AccountScope.maybeRead(context);
    try {
      await widget.api.call('register', {'password': password, 'name': account?.name ?? 'Moderator'});
      account?.moderator = true;
      if (!mounted) return;
      await Navigator.of(
        context,
      ).pushReplacement(MaterialPageRoute<void>(builder: (_) => ModDashboard(api: widget.api)));
    } on Object catch (e) {
      if (mounted) setState(() => (_busy = false, _error = '$e'));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: ListView(
        key: const Key('mod login'),
        padding: const EdgeInsets.all(16),
        children: [
          const _Title('Moderator'),
          const SizedBox(height: 24),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: ToonBox(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Icon(Icons.shield_rounded, size: 44),
                    const SizedBox(height: 8),
                    Text(
                      'Moderators only',
                      textAlign: TextAlign.center,
                      style: Toon.text(22, weight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      widget.message ??
                          'Enter the moderator password once. This player stays a moderator on any device '
                              'they move to, until another moderator revokes it.',
                      textAlign: TextAlign.center,
                      style: Toon.text(14, weight: FontWeight.w500),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      key: const Key('mod password'),
                      controller: _field,
                      obscureText: true,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: const InputDecoration(
                        hintText: 'Password',
                        prefixIcon: Icon(Icons.key_rounded),
                      ),
                      onSubmitted: (_) => unawaited(_unlock()),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        _error!,
                        key: const Key('mod login error'),
                        style: Toon.text(14, color: Toon.red),
                      ),
                    ],
                    const SizedBox(height: 14),
                    ToonButton(
                      key: const Key('mod unlock'),
                      color: Toon.yellow,
                      onPressed: _busy ? null : () => unawaited(_unlock()),
                      child: Text(_busy ? 'Checking…' : 'Unlock'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// The moderator dashboard: an overview first (anything needing a look,
/// the main numbers, who's online), then parties, players, the shared
/// tables, usage against the free tier (and the server), and the log.
/// Pull to refresh; the open tab refreshes itself every 30 seconds.
class ModDashboard extends StatefulWidget {
  const ModDashboard({super.key, required this.api, this.every = const Duration(seconds: 30)});

  final ModApi api;
  final Duration every;

  @override
  State<ModDashboard> createState() => _ModDashboardState();
}

class _ModDashboardState extends State<ModDashboard> {
  late final _c = ModController(widget.api, every: widget.every)..addListener(_changed);
  var _leaving = false;

  @override
  void initState() {
    super.initState();
    _c.start();
  }

  void _changed() {
    if (!mounted) return;
    if (_c.refused && !_leaving) {
      // Revoked: back to the password.
      _leaving = true;
      AccountScope.maybeRead(context)?.moderator = false;
      unawaited(
        Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => ModLoginScreen(
              api: widget.api,
              message: "This player isn't a moderator any more. Enter the password to come back.",
            ),
          ),
        ),
      );
      return;
    }
    setState(() {});
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Widget _tabButton(ModTab t, {bool wide = false}) => Padding(
    padding: wide ? const EdgeInsets.only(bottom: 6) : const EdgeInsets.only(right: 8),
    child: ToonButton(
      key: Key('mod tab ${t.name}'),
      color: t == _c.tab ? Toon.yellow : Toon.card,
      radius: 12,
      padding: EdgeInsets.symmetric(horizontal: 12, vertical: wide ? 8 : 6),
      onPressed: () => _c.tab = t,
      child: Text(t.label, style: Toon.text(15)),
    ),
  );

  String _status() {
    final d = _c.data[_c.tab];
    if (_c.loading.contains(_c.tab)) return 'Updating…';
    if (d == null) return '';
    final at = asInt(d['at']);
    final reads = asInt(d['reads']);
    return [
      if (at != null) 'Updated ${ago(at)}',
      if (d['cached'] == true) 'from the server’s cache',
      if (reads != null && d['cached'] != true) '$reads reads',
    ].join(' · ');
  }

  Widget _body() {
    final d = _c.data[_c.tab];
    final error = _c.errors[_c.tab];
    if (d == null) return ModEmpty(error: error, loading: _c.loading.contains(_c.tab));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: ToonBox(
              color: Toon.orange,
              child: Text(error, style: Toon.text(14)),
            ),
          ),
        switch (_c.tab) {
          ModTab.overview => OverviewTab(data: d, controller: _c),
          ModTab.parties => PartiesTab(data: d, controller: _c),
          ModTab.players => PlayersTab(controller: _c),
          ModTab.tables => TablesTab(data: d, controller: _c),
          ModTab.usage => UsageTab(data: d),
          ModTab.admin => AdminTab(
            key: ValueKey('notice ${doc(d['notice'])['at']}'),
            data: d,
            controller: _c,
          ),
        },
      ],
    );
  }

  Widget _content(EdgeInsets padding) => RefreshIndicator(
    onRefresh: _c.refresh,
    child: ListView(
      key: Key('mod body ${_c.tab.name}'),
      physics: const AlwaysScrollableScrollPhysics(),
      padding: padding,
      children: [
        Text(
          _status(),
          key: const Key('mod status'),
          style: Toon.text(13, weight: FontWeight.w500, color: Toon.muted),
        ),
        const SizedBox(height: 8),
        _body(),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final refresh = ToonButton(
      key: const Key('mod refresh'),
      color: Toon.card,
      padding: const EdgeInsets.all(8),
      tooltip: 'Refresh',
      onPressed: () => unawaited(_c.refresh()),
      child: const Icon(Icons.refresh_rounded),
    );
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) {
            if (isLandscape(box.biggest)) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: 200,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                      children: [
                        _Title('Mod', trailing: refresh),
                        const SizedBox(height: 14),
                        for (final t in ModTab.values) _tabButton(t, wide: true),
                      ],
                    ),
                  ),
                  // Big windows: the lists at most 960 wide, by the rail.
                  Expanded(
                    child: LayoutBuilder(
                      builder: (context, pane) =>
                          _content(EdgeInsets.fromLTRB(8, 14, max(16.0, pane.maxWidth - 8 - 960), 24)),
                    ),
                  ),
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: _Title('Moderator', trailing: refresh),
                ),
                MouseDragScroll(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(16, 0, 8, 6),
                    child: Row(children: [for (final t in ModTab.values) _tabButton(t)]),
                  ),
                ),
                Expanded(child: _content(const EdgeInsets.fromLTRB(16, 6, 16, 24))),
              ],
            );
          },
        ),
      ),
    );
  }
}
