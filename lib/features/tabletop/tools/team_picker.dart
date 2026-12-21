import 'dart:math';

import 'package:flutter/material.dart';

import '../../../core/account/account.dart';
import '../../../core/session/play_setup.dart';
import '../../../core/sound/sound.dart';
import '../../../core/theme/toon.dart';
import '../scorer/presets.dart';
import 'shared_tool.dart';
import 'tool_page.dart';

/// Fair teams: the names (your party's to start with, kept for next time),
/// how many teams, and a shuffle that deals everyone out, as even as the
/// numbers allow.
class TeamPicker extends StatefulWidget {
  const TeamPicker({super.key, this.seed});

  final int? seed;

  @override
  State<TeamPicker> createState() => _TeamPickerState();
}

class _TeamPickerState extends State<TeamPicker> {
  late final Random _rng = Random(widget.seed);
  late final Account _account = AccountScope.read(context);
  late final List<String> _names = _load();
  var _teams = 2;
  List<List<String>>? _made;
  var _shuffles = 0;

  late final SharedTool _t = SharedTool.of(context, 'teams')..addListener(_heard);

  @override
  void initState() {
    super.initState();
    _t;
    // A watcher arriving late: what the host has picked so far.
    WidgetsBinding.instance.addPostFrameCallback((_) => _heard());
  }

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  /// Tell the party (the host's phone).
  void _share() => _t.send({'names': _names, 'teams': _teams, 'made': _made, 'shuffles': _shuffles});

  void _heard() {
    final s = _t.state;
    if (!_t.watching || s == null || !mounted) return;
    setState(() {
      final names = s['names'];
      if (names is List) {
        _names
          ..clear()
          ..addAll([for (final n in names) '$n']);
      }
      _teams = s['teams'] as int? ?? _teams;
      final made = s['made'];
      _made = made is List ? [for (final t in made) (t as List).map((n) => '$n').toList()] : null;
      final shuffles = s['shuffles'] as int? ?? _shuffles;
      if (shuffles != _shuffles && _made != null) {
        Sound.play(Sfx.shuffle);
        Sound.later(Sfx.place, 400);
      }
      _shuffles = shuffles;
    });
  }

  List<String> _load() {
    // With your party: everyone in it.
    final shared = sharedParty(PlaySetupScope.read(context)?.party);
    if (shared != null) return memberNames(shared);
    final saved = _account.toolState('teams')?['names'];
    if (saved is List && saved.length >= 2) return [for (final n in saved) '$n'];
    final party = context.dependOnInheritedWidgetOfExactType<PlaySetupScope>()?.notifier?.party;
    final members = party?.members.map((m) => m.persona.name).toList();
    return startingNames(context, party: members, me: _account.name);
  }

  void _save() => _account.saveToolState('teams', {'names': _names});

  void _make() {
    final shuffled = [..._names]..shuffle(_rng);
    final teams = List.generate(_teams, (_) => <String>[]);
    for (final (i, n) in shuffled.indexed) {
      teams[i % _teams].add(n);
    }
    setState(() {
      _made = teams;
      _shuffles++;
    });
    _share();
    Sound.play(Sfx.shuffle);
    Sound.later(Sfx.place, 400);
  }

  Future<void> _add() async {
    final c = TextEditingController();
    final name = await showToonDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Toon.paper,
        title: const Text('Add a name'),
        content: TextField(
          key: const Key('team name'),
          controller: c,
          autofocus: true,
          maxLength: 20,
          textCapitalization: TextCapitalization.words,
          onSubmitted: (v) => Navigator.of(context).pop(v.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          TextButton(
            key: const Key('team name ok'),
            onPressed: () => Navigator.of(context).pop(c.text.trim()),
            child: const Text('Add'),
          ),
        ],
      ),
    );
    if (name != null && name.isNotEmpty) {
      setState(() => _names.add(name));
      _save();
      _share();
    }
  }

  void _setTeams(int n) {
    setState(() => _teams = n);
    _share();
  }

  @override
  Widget build(BuildContext context) {
    final made = _made;
    final side = ToolPage.formSide(context);
    return ToolPage(
      title: 'Team picker',
      subtitle: _t.watching ? 'The host picks · you watch' : 'Fair teams, picked at random',
      form: true,
      child: ListView(
        padding: EdgeInsets.fromLTRB(side, 0, side, 20),
        children: [
          Row(
            children: [
              Text('Teams', style: Toon.text(17, weight: FontWeight.w700)),
              const Spacer(),
              ToonButton(
                color: Toon.card,
                padding: const EdgeInsets.all(8),
                onPressed: _teams > 2 && !_t.watching ? () => _setTeams(_teams - 1) : null,
                child: const Icon(Icons.remove_rounded, size: 18),
              ),
              SizedBox(
                width: 40,
                child: Text(
                  '$_teams',
                  textAlign: TextAlign.center,
                  style: Toon.text(22, weight: FontWeight.w700),
                ),
              ),
              ToonButton(
                key: const Key('more teams'),
                color: Toon.card,
                padding: const EdgeInsets.all(8),
                onPressed: _teams < min(6, _names.length) && !_t.watching
                    ? () => _setTeams(_teams + 1)
                    : null,
                child: const Icon(Icons.add_rounded, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (i, n) in _names.indexed)
                ToonChip(
                  label: n,
                  onDeleted: _names.length > 2 && !_t.watching
                      ? () {
                          setState(() => _names.removeAt(i));
                          _save();
                          _share();
                        }
                      : null,
                ),
              if (!_t.watching)
                ToonChip(
                  key: const Key('add name'),
                  icon: Icons.add_rounded,
                  label: 'Add',
                  color: Toon.yellow,
                  onTap: _add,
                ),
            ],
          ),
          const SizedBox(height: 14),
          if (_t.watching)
            Center(
              child: WatchingNote(made == null ? 'Waiting for the host to pick' : 'The host picked these'),
            )
          else
            ToonButton(
              key: const Key('make teams'),
              color: Toon.green,
              padding: const EdgeInsets.symmetric(vertical: 14),
              onPressed: _names.length >= _teams ? _make : null,
              child: Text(made == null ? 'Make teams' : 'Shuffle again'),
            ),
          const SizedBox(height: 14),
          if (made != null)
            for (final (t, team) in made.indexed)
              _TeamCard(key: ValueKey('team $t $_shuffles'), index: t, names: team),
        ],
      ),
    );
  }
}

/// One team: its colour, its name, its people dropping in one by one.
class _TeamCard extends StatelessWidget {
  const _TeamCard({super.key, required this.index, required this.names});

  final int index;
  final List<String> names;

  static const _names = ['Red', 'Blue', 'Green', 'Gold', 'Purple', 'Pink'];

  @override
  Widget build(BuildContext context) {
    final color = scoreColor(index);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 380 + index * 120),
      curve: Curves.easeOutBack,
      builder: (context, t, child) => Transform.translate(
        offset: Offset(0, (1 - t) * 40),
        child: Opacity(opacity: t.clamp(0.0, 1.0), child: child),
      ),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(12),
        decoration: Toon.box(color, radius: 16, shadow: 3),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Team ${_names[index % _names.length]}',
              style: Toon.text(18, weight: FontWeight.w700, color: Toon.on(color)),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final (i, n) in names.indexed)
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: Duration(milliseconds: 300 + index * 120 + i * 160),
                    curve: Curves.elasticOut,
                    builder: (context, t, child) => Transform.scale(scale: t.clamp(0.0, 1.3), child: child),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: Toon.box(Toon.cardFace, radius: 12, shadow: 1),
                      child: Text(
                        n,
                        style: Toon.text(15, weight: FontWeight.w700, color: Toon.inkLight),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
