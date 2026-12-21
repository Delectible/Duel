import 'dart:math';

import 'package:duel_engine/deck_table/deck_table.dart';
import 'package:flutter/material.dart';

import '../../../../core/online/screen_kind.dart';
import '../../../../core/sound/sound.dart';
import '../../../../core/theme/desktop.dart';
import '../../../../core/theme/toon.dart';
import '../../../../core/web/desktop.dart';

/// Before a deal: who's playing, what game, which deck. One phone: the
/// names are typed here. A party: everyone in it, tap to sit someone out.
class DeckSetup extends StatefulWidget {
  const DeckSetup({
    super.key,
    required this.shared,
    required this.seats,
    this.out = const {},
    this.game,
    this.spec,
    this.custom = const {},
    required this.onDeal,
    this.onCancel,
  });

  final bool shared;

  /// Who's at the table: (id, name).
  final List<(String, String)> seats;

  /// Party: who sat out last time.
  final Set<String> out;
  final String? game;
  final DeckSpec? spec;
  final Map<String, Object?> custom;

  /// The deal ({op: deal, ...}) and, on one phone, the names.
  final void Function(Map<String, Object?> deal, List<String>? names) onDeal;
  final VoidCallback? onCancel;

  @override
  State<DeckSetup> createState() => _DeckSetupState();
}

class _DeckSetupState extends State<DeckSetup> {
  late String _game = widget.game ?? 'holdem';
  late DeckSpec _spec = widget.spec ?? DeckGame.byId(_game)?.spec ?? const DeckSpec();
  late int _n = (widget.custom['n'] as int?) ?? 7;
  late bool _up = widget.custom['up'] == true;
  late bool _pile = (widget.custom['pile'] as int? ?? 0) > 0;
  late final List<String> _names = [for (final (_, n) in widget.seats) n];
  late final Set<String> _out = {...widget.out};

  int get _players => widget.shared ? widget.seats.length - _out.length : _names.length;

  DeckGame get _chosen =>
      _game == 'custom' ? DeckGame.custom(n: _n, up: _up, pile: _pile ? 1 : 0) : DeckGame.byId(_game)!;

  /// Cards the deal needs ([_chosen] for [_players]), against the deck.
  (int, int) get _needs {
    final g = _chosen;
    final each = g.count(_players, _spec.size);
    return (each * _players + g.startPile + (g.house ? 2 : 0), each);
  }

  void _pick(DeckGame g) => setState(() {
    Sound.play(Sfx.tap, gain: 0.5);
    _game = g.id;
    if (g.id != 'custom') _spec = g.spec;
  });

  Future<void> _rename(int i) async {
    final name = await _askName(
      context,
      title: i < _names.length ? 'Name' : 'Who else is playing?',
      initial: i < _names.length ? _names[i] : '',
    );
    if (name == null || name.isEmpty || !mounted) return;
    setState(() {
      if (i < _names.length) {
        _names[i] = name;
      } else {
        _names.add(name);
      }
    });
  }

  void _deal() {
    final g = _chosen;
    widget.onDeal({
      'op': 'deal',
      'game': g.id,
      'spec': _spec.toJson(),
      if (g.id == 'custom') ...{'n': _n, 'up': _up, 'pile': _pile ? 1 : 0},
      if (widget.shared)
        'seats': [
          for (final (id, _) in widget.seats)
            if (!_out.contains(id)) id,
        ],
    }, widget.shared ? null : [..._names]);
  }

  Widget _title(String s) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 14, 2, 6),
    child: Text(s, style: Toon.text(17, weight: FontWeight.w700)),
  );

  Widget _option(String key, String label, bool on, VoidCallback onTap) => Padding(
    padding: const EdgeInsets.only(right: 6, bottom: 6),
    child: ToonButton(
      key: Key(key),
      color: on ? Toon.yellow : Toon.card,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      onPressed: onTap,
      child: Text(
        label,
        style: Toon.text(14, weight: FontWeight.w700, color: on ? Toon.inkLight : null),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final (need, each) = _needs;
    final enough = need <= _spec.size && _players > 0;
    final g = _chosen;
    return LayoutBuilder(
      builder: (context, box) {
        // A form: a form's width in a big window, 820 at most on a phone.
        final side = gutter(box.maxWidth, min(820, formMax(box.maxWidth)));
        final inner = box.maxWidth - side * 2;
        final cols = inner > 700 ? 4 : (inner > 470 ? 3 : 2);
        final tileW = (inner - 8 * (cols - 1)) / cols;
        return Column(
          children: [
            Expanded(
              child: MouseDragScroll(
                child: ListView(
                  padding: EdgeInsets.fromLTRB(side, 0, side, 12),
                  children: [
                    ToonBox(
                      color: Toon.card,
                      shadow: 2,
                      padding: const EdgeInsets.all(10),
                      child: Row(
                        children: [
                          Icon(widget.shared ? Icons.groups_rounded : ScreenKind.here.icon, size: 30),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              widget.shared
                                  ? 'Everyone\'s own screen: your hand is on yours only, the table on all. '
                                        'You deal.'
                                  : '${ScreenKind.here.oneForAll}: the table\'s on it, and each hand stays '
                                        'hidden till its player peeks.',
                              style: Toon.text(14, weight: FontWeight.w500),
                            ),
                          ),
                        ],
                      ),
                    ),
                    _title(
                      widget.shared
                          ? Desktop.words('Who\'s playing (tap to sit someone out)')
                          : 'Who\'s playing',
                    ),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (widget.shared)
                          for (final (id, name) in widget.seats)
                            ToonChip(
                              key: Key('seat in $id'),
                              label: _out.contains(id) ? '$name: out' : name,
                              icon: _out.contains(id) ? Icons.chair_outlined : Icons.check_rounded,
                              color: _out.contains(id) ? Toon.card : Toon.green,
                              onTap: () => setState(() => _out.contains(id) ? _out.remove(id) : _out.add(id)),
                            )
                        else ...[
                          for (final (i, name) in _names.indexed)
                            ToonChip(
                              key: Key('name $i'),
                              label: name,
                              color: Toon.green,
                              onTap: () => _rename(i),
                              onDeleted: _names.length > 1 ? () => setState(() => _names.removeAt(i)) : null,
                            ),
                          if (_names.length < 10)
                            ToonChip(
                              key: const Key('add name'),
                              label: 'Add',
                              icon: Icons.add_rounded,
                              onTap: () => _rename(_names.length),
                            ),
                        ],
                      ],
                    ),
                    _title('What are you playing?'),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final game in [
                          ...deckGames,
                          DeckGame.custom(n: _n, up: _up, pile: _pile ? 1 : 0),
                        ])
                          SizedBox(
                            width: tileW,
                            child: _GameTile(
                              game: game,
                              chosen: game.id == _game,
                              fits: game.fits(_players),
                              onTap: () => _pick(game),
                            ),
                          ),
                      ],
                    ),
                    if (_game == 'custom') ...[
                      _title('Your own deal'),
                      Row(
                        children: [
                          Text('Cards each', style: Toon.text(15)),
                          const SizedBox(width: 10),
                          ToonButton(
                            key: const Key('fewer'),
                            color: Toon.card,
                            padding: const EdgeInsets.all(6),
                            repeat: true,
                            onPressed: _n > 0 ? () => setState(() => _n--) : null,
                            child: const Icon(Icons.remove_rounded),
                          ),
                          SizedBox(
                            width: 44,
                            child: Text(
                              '$_n',
                              key: const Key('cards each'),
                              textAlign: TextAlign.center,
                              style: Toon.text(22, weight: FontWeight.w700),
                            ),
                          ),
                          ToonButton(
                            key: const Key('more'),
                            color: Toon.card,
                            padding: const EdgeInsets.all(6),
                            repeat: true,
                            onPressed: _n < 54 ? () => setState(() => _n++) : null,
                            child: const Icon(Icons.add_rounded),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        children: [
                          _option(
                            'custom pile',
                            'Turn one up for a pile',
                            _pile,
                            () => setState(() => _pile = !_pile),
                          ),
                          _option('custom up', 'Deal face up', _up, () => setState(() => _up = !_up)),
                        ],
                      ),
                    ],
                    _title('Deck: ${_spec.label}'),
                    Wrap(
                      children: [
                        for (final low in DeckSpec.lows)
                          _option(
                            'low $low',
                            low == 2 ? 'All 52' : '${(15 - low) * 4} ($low up)',
                            _spec.low == low,
                            () => setState(() => _spec = _spec.copyWith(low: low)),
                          ),
                      ],
                    ),
                    Wrap(
                      children: [
                        for (final j in [0, 1, 2])
                          _option(
                            'jokers $j',
                            j == 0
                                ? 'No jokers'
                                : '$j joker${j == 1 ? '' : 's'}${_spec.decks > 1 ? ' a deck' : ''}',
                            _spec.jokers == j,
                            () => setState(() => _spec = _spec.copyWith(jokers: j)),
                          ),
                        for (final d in [1, 2])
                          _option(
                            'decks $d',
                            d == 1 ? 'One deck' : 'Two decks',
                            _spec.decks == d,
                            () => setState(() => _spec = _spec.copyWith(decks: d)),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            // The deal, always in reach.
            Container(
              padding: EdgeInsets.fromLTRB(side, 8, side, 10),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: Toon.ink.withValues(alpha: 0.15))),
              ),
              child: Row(
                children: [
                  if (widget.onCancel != null) ...[
                    ToonButton(
                      key: const Key('setup cancel'),
                      color: Toon.card,
                      onPressed: widget.onCancel,
                      child: const Text('Back'),
                    ),
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: ToonButton(
                      key: const Key('deal'),
                      color: Toon.yellow,
                      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                      onPressed: enough ? _deal : null,
                      child: Column(
                        children: [
                          Text(
                            each == 0 ? 'Shuffle' : 'Shuffle and deal',
                            style: Toon.text(
                              18,
                              weight: FontWeight.w700,
                              color: enough ? Toon.inkLight : null,
                            ),
                          ),
                          Text(
                            enough
                                ? '${g.name} · $_players player${_players == 1 ? '' : 's'}${each > 0 ? ' · $each each' : ''}'
                                : 'Not enough cards: $need needed, the deck has ${_spec.size}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Toon.text(
                              13,
                              weight: FontWeight.w500,
                              color: enough ? Toon.inkLight : null,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _GameTile extends StatelessWidget {
  const _GameTile({required this.game, required this.chosen, required this.fits, required this.onTap});

  final DeckGame game;
  final bool chosen, fits;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bg = chosen ? Toon.yellow : Toon.card;
    final fg = Toon.on(bg);
    return GestureDetector(
      key: Key('game ${game.id}'),
      onTap: onTap,
      child: Opacity(
        opacity: fits || chosen ? 1 : 0.5,
        child: Container(
          height: 92,
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
          decoration: Toon.box(bg, radius: 14, shadow: chosen ? 0 : 3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                game.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Toon.text(16, weight: FontWeight.w700, color: fg),
              ),
              const SizedBox(height: 2),
              Expanded(
                child: Text(
                  game.line,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Toon.text(12.5, weight: FontWeight.w500, color: chosen ? fg : Toon.muted),
                ),
              ),
              Text(
                game.id == 'custom'
                    ? 'Any number'
                    : fits
                    ? '${game.min}–${game.max} players'
                    : 'For ${game.min}–${game.max} players',
                style: Toon.text(11.5, weight: FontWeight.w600, color: chosen ? fg : Toon.muted),
              ),
            ],
          ),
        ),
      ),
    ).clickable;
  }
}

Future<String?> _askName(BuildContext context, {required String title, String initial = ''}) {
  final c = TextEditingController(text: initial);
  return showToonDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: Toon.paper,
      title: Text(title),
      content: TextField(
        key: const Key('dealer name'),
        controller: c,
        autofocus: true,
        maxLength: 16,
        textCapitalization: TextCapitalization.words,
        onSubmitted: (v) => Navigator.of(context).pop(v.trim()),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        TextButton(
          key: const Key('dealer name ok'),
          onPressed: () => Navigator.of(context).pop(c.text.trim()),
          child: const Text('OK'),
        ),
      ],
    ),
  );
}
