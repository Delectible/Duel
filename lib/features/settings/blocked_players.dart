import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/avatars/faces.dart';
import '../../core/online/blocks.dart';
import '../../core/online/party.dart';
import '../../core/theme/sheet.dart';
import '../../core/theme/toon.dart';

/// Settings > Your data > Blocked players: who you've blocked, with
/// Unblock on each.
class BlockedRow extends StatelessWidget {
  const BlockedRow({super.key});

  @override
  Widget build(BuildContext context) {
    final blocks = Blocks.of(PartyScope.of(context));
    if (blocks == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: blocks,
      builder: (context, _) => SettingsRow.link(
        key: const Key('blocked players'),
        icon: Icons.block_rounded,
        tint: Toon.orange,
        label: 'Blocked players',
        value: blocks.list.isEmpty ? 'None' : '${blocks.list.length}',
        onTap: () =>
            unawaited(showToonSheet<void>(context, fit: true, builder: (_) => _BlockedSheet(blocks))),
      ),
    );
  }
}

class _BlockedSheet extends StatefulWidget {
  const _BlockedSheet(this.blocks);

  final Blocks blocks;

  @override
  State<_BlockedSheet> createState() => _BlockedSheetState();
}

class _BlockedSheetState extends State<_BlockedSheet> {
  String? _busy;
  String? _error;

  Future<void> _unblock(String uid) async {
    if (_busy != null) return;
    setState(() {
      _busy = uid;
      _error = null;
    });
    final error = await widget.blocks.set(uid, on: false);
    if (!mounted) return;
    setState(() {
      _busy = null;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.blocks,
    builder: (context, _) {
      final list = widget.blocks.list;
      return SingleChildScrollView(
        key: const Key('blocked sheet'),
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.paddingOf(context).bottom),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Blocked players', style: Toon.text(24, weight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(
                  list.isEmpty
                      ? 'Nobody. Block someone from their card: tap their face at a table or in a party.'
                      : 'They can’t add you, invite you or share a party with you, and they aren’t told.',
                  style: Toon.text(14, weight: FontWeight.w500, color: Toon.muted),
                ),
                const SizedBox(height: 12),
                for (final b in list)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(
                      children: [
                        Face(
                          Persona(name: b.name, look: Look.headband, avatar: Avatar.forName(b.name)),
                          size: 40,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            b.name,
                            overflow: TextOverflow.ellipsis,
                            style: Toon.text(18, weight: FontWeight.w600),
                          ),
                        ),
                        ToonButton(
                          key: Key('unblock ${b.uid}'),
                          color: Toon.card,
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          onPressed: _busy == null ? () => unawaited(_unblock(b.uid)) : null,
                          child: Pending(
                            on: _busy == b.uid,
                            child: Text('Unblock', style: Toon.text(15)),
                          ),
                        ),
                      ],
                    ),
                  ),
                if (_error != null)
                  Text(
                    _error!,
                    style: Toon.text(14, weight: FontWeight.w600, color: Toon.red),
                  ),
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerRight,
                  child: ToonButton(
                    key: const Key('intro ok'),
                    color: Toon.card,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                    onPressed: () => Navigator.of(context).maybePop(),
                    child: Text('Done', style: Toon.text(16)),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
