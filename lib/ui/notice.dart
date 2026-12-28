import 'package:flutter/material.dart';

import '../engine/ai.dart';
import '../engine/model.dart';
import 'card_view.dart';
import 'theme.dart';

/// A small strip at the top of the screen that says which card came up and
/// what it did. The table stays in full view.
class Notice extends StatelessWidget {
  final GameCard card;
  final String title;
  final String line;
  final bool bad;
  const Notice({super.key, required this.card, required this.title, required this.line, this.bad = false});

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 420),
          padding: const EdgeInsets.fromLTRB(12, 8, 16, 8),
          decoration: BoxDecoration(
            color: const Color(0xFF1C0D10),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: bad ? C.coral : C.lineStrong),
          ),
          child: Row(children: [
            CardView(card, width: 40),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: bad ? C.coral : C.saffron, fontSize: 16, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(line, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, height: 1.25)),
                ],
              ),
            ),
          ]),
        ),
      );
}

/// The players a card can go to, highest total first, then highest round points.
List<int> byPoints(GameState s, List<int> seats) => [...seats]..sort((a, b) {
    final t = s.players[b].total - s.players[a].total;
    if (t != 0) return t;
    final v = valueOf(s, b) - valueOf(s, a);
    return v != 0 ? v : a - b;
  });

/// Asks the player holding an action card who it goes to. A Steal then asks
/// which card to take.
class TargetPicker extends StatefulWidget {
  final GameState state;
  final Decision decision;
  final String? help;
  final void Function(int target, [int? card]) onPick;
  const TargetPicker({super.key, required this.state, required this.decision, required this.onPick, this.help});

  @override
  State<TargetPicker> createState() => _TargetPickerState();
}

class _TargetPickerState extends State<TargetPicker> {
  int? _from;
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  GameState get s => widget.state;
  Decision get d => widget.decision;
  bool get _steal => d.kind == 'steal';

  @override
  void initState() {
    super.initState();
    // With one rival to rob, go straight to their cards.
    if (_steal && d.candidates.length == 1 && s.players[d.candidates.first].hand.shield == 0) {
      _from = d.candidates.first;
    }
  }

  void _choose(int k) {
    // A Shield blocks the Steal whatever card is chosen.
    if (_steal && s.players[k].hand.shield == 0) {
      setState(() => _from = k);
    } else {
      widget.onPick(k);
    }
  }

  @override
  Widget build(BuildContext context) {
    final from = _from;
    final name = s.players[d.player].name;
    final card = d.card!;
    return ColoredBox(
      color: const Color(0xF20B0406),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                CardView(card, width: 56),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(card.label,
                        style: const TextStyle(color: C.saffron, fontSize: 24, fontWeight: FontWeight.w700, height: 1.1)),
                    const SizedBox(height: 4),
                    Text(from == null ? '$name, pick a player' : '$name, pick a card from ${s.players[from].name}',
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500)),
                    if (widget.help != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                            from == null ? widget.help! : 'Numbers you already hold are not shown.',
                            style: const TextStyle(color: C.inkSoft, fontSize: 13)),
                      ),
                  ]),
                ),
              ]),
              const SizedBox(height: 16),
              Flexible(
                child: Scrollbar(
                  controller: _scroll,
                  thumbVisibility: true,
                  child: SingleChildScrollView(
                  controller: _scroll,
                  child: from == null
                      ? Column(children: [for (final k in byPoints(s, d.candidates)) _player(k)])
                      : _cards(from),
                ),
                ),
              ),
              if (from != null && d.candidates.length > 1)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: OutlinedButton(
                      onPressed: () => setState(() => _from = null), child: const Text('Choose another player')),
                ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _player(int k) {
    final p = s.players[k];
    final hand = p.hand;
    final nums = [...hand.nums]..sort((a, b) => a.v - b.v);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: const Color(0xFF24141A),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: C.lineStrong),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _choose(k),
          child: Container(
            constraints: const BoxConstraints(minHeight: 52),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [
                  Expanded(
                    child: Text(p.name + (k == d.player ? ' (you)' : ''),
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: playerColor(k), fontSize: 17, fontWeight: FontWeight.w600)),
                  ),
                  Text('${valueOf(s, k)} now · ${p.total} total',
                      style: const TextStyle(color: C.inkSoft, fontSize: 13, fontFeatures: figures)),
                ]),
                if (_steal) ...[
                  const SizedBox(height: 4),
                  Wrap(spacing: 4, runSpacing: 4, children: [
                    for (final c in [...nums, ...hand.mods, ...hand.acts]) CardView(c, width: 30, still: true),
                  ]),
                  if (hand.shield > 0)
                    const Padding(
                      padding: EdgeInsets.only(top: 4),
                      child: Text('Their Shield will block the Steal.', style: TextStyle(color: C.coral, fontSize: 13)),
                    ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _effect(int from, GameCard c) {
    switch (c.t) {
      case CardType.sc:
        return 'Saves you once';
      case CardType.flip3:
      case CardType.onemore:
      case CardType.freeze:
        return 'Already used';
      default:
        final g = stealGain(s.players[d.player].hand, s.players[from].hand, c);
        return g == 0 ? 'No change' : '${g > 0 ? '+' : '−'}${g.abs()} for you';
    }
  }

  Widget _cards(int from) {
    final options = stealOptions(s.players[d.player].hand, s.players[from].hand);
    options.sort((a, b) => a.isNumber && b.isNumber ? b.v - a.v : (a.isNumber ? 0 : 1) - (b.isNumber ? 0 : 1));
    return Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
      for (final c in options)
        Semantics(
          button: true,
          label: 'Steal ${c.label}',
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => widget.onPick(from, c.id),
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: SizedBox(
                width: 88,
                child: Column(children: [
                  CardView(c, width: 72, still: true),
                  const SizedBox(height: 8),
                  Text(_effect(from, c),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: C.inkSoft, fontSize: 13, fontFeatures: figures)),
                ]),
              ),
            ),
          ),
        ),
    ]);
  }
}
