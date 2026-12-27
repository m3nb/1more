import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../engine/model.dart';
import '../profile.dart';
import 'card_view.dart';
import 'theme.dart';

// ---------------- where the seats go ----------------

/// Seats round a tall table (phones), as fractions of the table area, for the
/// players other than the one at the bottom. Listed clockwise from bottom left.
const _portraitSlots = <int, List<Offset>>{
  1: [Offset(0.5, 0.1)],
  2: [Offset(0.25, 0.1), Offset(0.75, 0.1)],
  3: [Offset(0.2, 0.42), Offset(0.5, 0.1), Offset(0.8, 0.42)],
  4: [Offset(0.2, 0.48), Offset(0.25, 0.11), Offset(0.75, 0.11), Offset(0.8, 0.48)],
  5: [Offset(0.2, 0.6), Offset(0.2, 0.35), Offset(0.5, 0.1), Offset(0.8, 0.35), Offset(0.8, 0.6)],
  // 7 and 8 players: side seats packed upward so your own seat keeps 28% of the height.
  6: [
    Offset(0.2, 0.62), Offset(0.2, 0.39), Offset(0.25, 0.12), //
    Offset(0.75, 0.12), Offset(0.8, 0.39), Offset(0.8, 0.62),
  ],
  7: [
    Offset(0.2, 0.625), Offset(0.2, 0.445), Offset(0.2, 0.265), Offset(0.5, 0.085), //
    Offset(0.8, 0.265), Offset(0.8, 0.445), Offset(0.8, 0.625),
  ],
};

/// Centre of every seat (fractions of the table), indexed by seat number.
/// Seat [bottom] sits nearest the viewer; the others follow clockwise.
List<Offset> seatSpots(int n, int bottom, bool portrait) {
  final me = Offset(0.5, portrait ? 0.895 : 0.875);
  final spots = List<Offset>.filled(n, me);
  if (n < 2) return spots;
  final others = <Offset>[];
  if (portrait) {
    others.addAll(_portraitSlots[(n - 1).clamp(1, 7)]!);
  } else {
    for (var k = 1; k < n; k++) {
      final a = pi / 2 + k * 2 * pi / n;
      others.add(Offset(0.5 + 0.39 * cos(a), 0.5 + 0.38 * sin(a)));
    }
  }
  for (var k = 1; k < n; k++) {
    spots[(bottom + k) % n] = others[k - 1];
  }
  return spots;
}

/// Size of a seat's plate on a table of [table] size.
Size seatSize(Size table, int n, bool portrait, bool me) {
  if (portrait) {
    final w = table.width * (me ? 0.92 : (n == 2 ? 0.6 : 0.4));
    if (me) {
      // Your own seat stays big at every table size; the side seats make room.
      final h = table.height * 0.28;
      return Size(w, h.clamp(84.0, 260.0).toDouble());
    }
    final h = table.height * (n >= 8 ? 0.17 : (n >= 6 ? 0.19 : 0.2));
    return Size(w, h.clamp(84.0, 200.0).toDouble());
  }
  final w = (table.width * (n <= 4 ? 0.28 : 0.21)).clamp(150.0, 320.0).toDouble();
  final h = (table.height * 0.22).clamp(84.0, 190.0).toDouble();
  return Size(me ? min(w * 1.5, table.width * 0.46) : w, h);
}

/// Where every seat's plate lies on a table of [table] size.
List<Rect> seatRects(Size table, int n, int bottom) {
  final portrait = table.width < table.height;
  final spots = seatSpots(n, bottom, portrait);
  return [
    for (var i = 0; i < n; i++)
      () {
        final box = seatSize(table, n, portrait, i == bottom);
        final left = (spots[i].dx * table.width - box.width / 2).clamp(0.0, max(0.0, table.width - box.width));
        final top = (spots[i].dy * table.height - box.height / 2).clamp(0.0, max(0.0, table.height - box.height));
        return Offset(left.toDouble(), top.toDouble()) & box;
      }(),
  ];
}

/// Seats have a smallest readable size, so on a short table (the results panel
/// is open) they would cover each other. This is how much larger to lay the
/// table out, before shrinking it back to fit, so that no two seats touch.
double tableZoom(Size table, int n) {
  for (var z = 1.0; z < 4; z += 0.05) {
    final r = seatRects(table * z, n, 0);
    var clear = true;
    for (var i = 0; i < n && clear; i++) {
      for (var j = i + 1; j < n && clear; j++) {
        clear = !r[i].deflate(0.5).overlaps(r[j].deflate(0.5));
      }
    }
    if (clear) return z;
  }
  return 4;
}

// ---------------- the table ----------------

/// A padded wooden rail round a felt top, in the player's table colours.
class PokerTable extends StatelessWidget {
  const PokerTable({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Profile.I,
        builder: (context, _) {
          final cols = Profile.I.tableTheme.colors;
          return LayoutBuilder(builder: (context, box) {
            final r = min(box.maxWidth, box.maxHeight) / 2;
            final rail = (r * 0.09).clamp(10.0, 22.0).toDouble();
            final inner = max(0.0, r - rail);
            return Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(r),
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF5A3620), Color(0xFF2E1A0D), Color(0xFF170B05)],
                ),
                border: Border.all(color: const Color(0x40FFD9A0), width: 1),
                boxShadow: const [
                  BoxShadow(color: Color(0xB3000000), blurRadius: 34, offset: Offset(0, 16)),
                ],
              ),
              padding: EdgeInsets.all(rail),
              child: Container(
                foregroundDecoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(inner),
                  border: Border.all(color: const Color(0x59FFC83D), width: 1.2),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(inner),
                  child: Stack(fit: StackFit.expand, children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          radius: 1.0,
                          colors: [
                            Color.lerp(cols[0], Colors.white, 0.1)!,
                            cols[0],
                            Color.lerp(cols[1], cols[0], 0.35)!,
                          ],
                          stops: const [0, 0.5, 1],
                        ),
                      ),
                    ),
                    const RepaintBoundary(child: CustomPaint(painter: _FeltPainter())),
                    // The felt sits a little below the rail.
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          radius: 0.8,
                          colors: [Color(0x00000000), Color(0x00000000), Color(0x80000000)],
                          stops: [0, 0.65, 1],
                        ),
                      ),
                    ),
                    // Printed on the felt below the deck, so the pile never covers it.
                    Align(
                      alignment: const Alignment(0, 0.37),
                      child: Text('1More',
                          style: TextStyle(
                            fontSize: r * 0.3,
                            fontWeight: FontWeight.w700,
                            color: Colors.white.withValues(alpha: 0.07),
                          )),
                    ),
                  ]),
                ),
              ),
            );
          });
        },
      );
}

/// Fine speckle so the felt reads as cloth, not flat colour.
class _FeltPainter extends CustomPainter {
  const _FeltPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rnd = Random(7);
    final n = (size.width * size.height / 110).clamp(0, 5000).toInt();
    final light = <Offset>[], dark = <Offset>[];
    for (var i = 0; i < n; i++) {
      final o = Offset(rnd.nextDouble() * size.width, rnd.nextDouble() * size.height);
      (i.isEven ? light : dark).add(o);
    }
    canvas.drawPoints(ui.PointMode.points, light,
        Paint()..color = const Color(0x12FFFFFF)..strokeWidth = 1.4);
    canvas.drawPoints(ui.PointMode.points, dark,
        Paint()..color = const Color(0x1F000000)..strokeWidth = 1.4);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// The draw pile: a few backs stacked with a count on top.
class DeckPile extends StatelessWidget {
  final int count;
  final double width;
  const DeckPile({super.key, required this.count, required this.width});

  @override
  Widget build(BuildContext context) {
    final layers = count == 0 ? 0 : min(4, 1 + count ~/ 15);
    return SizedBox(
      width: width + 8,
      height: width * 1.4 + 8,
      child: Stack(clipBehavior: Clip.none, children: [
        if (layers == 0)
          Container(
            width: width,
            height: width * 1.4,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(width * 0.09),
              border: Border.all(color: Colors.white24, width: 1.5),
            ),
          ),
        for (var k = layers - 1; k >= 0; k--)
          Positioned(left: k * 2.0, top: k * 2.0, child: CardBack(width: width)),
        Positioned(
          right: -6,
          top: -8,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: const Color(0xE6140A05),
              borderRadius: BorderRadius.circular(99),
            ),
            child: Text('$count',
                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: C.saffron, fontFeatures: figures)),
          ),
        ),
      ]),
    );
  }
}

// ---------------- a seat ----------------

/// Round portrait with the player's colour; gold ring while it is their turn.
class SeatAvatar extends StatelessWidget {
  final String name;
  final Color color;
  final double size;
  final bool active;
  final bool cpu;
  final int? seconds;
  const SeatAvatar({
    super.key,
    required this.name,
    required this.color,
    required this.size,
    this.active = false,
    this.cpu = false,
    this.seconds,
  });

  @override
  Widget build(BuildContext context) {
    final initial = name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();
    final a = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: Color.lerp(color, Colors.black, 0.6),
        border: Border.all(color: active ? C.saffron : color, width: size * 0.06),
      ),
      child: Text(initial,
          style: TextStyle(
            fontSize: size * 0.48,
            fontWeight: FontWeight.w600,
            color: Colors.white,
            height: 1,
          )),
    );
    return SizedBox(
      width: size,
      height: size,
      child: Stack(clipBehavior: Clip.none, children: [
        a,
        if (cpu)
          Positioned(
            left: -3,
            bottom: -3,
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: const BoxDecoration(color: Color(0xFF1C0F08), shape: BoxShape.circle),
              child: Icon(Icons.smart_toy, size: size * 0.3, color: C.inkSoft),
            ),
          ),
        if (seconds != null)
          Positioned(
            right: -5,
            bottom: -4,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: seconds! <= 5 ? C.red : const Color(0xFF1C0F08),
                borderRadius: BorderRadius.circular(99),
                border: Border.all(color: Colors.white70, width: 1),
              ),
              child: Text('$seconds',
                  style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w900, color: Colors.white)),
            ),
          ),
      ]),
    );
  }
}

const _grey = ColorFilter.matrix(<double>[
  0.2126, 0.7152, 0.0722, 0, 0, //
  0.2126, 0.7152, 0.0722, 0, 0,
  0.2126, 0.7152, 0.0722, 0, 0,
  0, 0, 0, 0.85, 0,
]);

/// A player's cards for this round, overlapped like a hand on the table so
/// every corner index stays readable. A newly drawn card flies in from the deck.
class HandFan extends StatelessWidget {
  final RoundHand hand;
  final int? lastId;

  /// From the centre of this area to the centre of the deck.
  final Offset toDeck;
  final double maxCard;
  const HandFan({super.key, required this.hand, required this.lastId, required this.toDeck, this.maxCard = 60});

  @override
  Widget build(BuildContext context) {
    final nums = [...hand.nums]..sort((a, b) => a.v - b.v);
    final bust = hand.bust;
    final cards = [...nums, ...hand.mods, ...hand.acts, if (bust != null) bust];
    final k = cards.length;
    if (k == 0) return const SizedBox.expand();
    final dead = hand.status == PStatus.bust;
    return LayoutBuilder(builder: (context, box) {
      final aw = box.maxWidth, ah = box.maxHeight;
      var cw = min(min((ah - 4) / 1.4, aw / (1 + (k - 1) * 0.42)), maxCard);
      cw = max(cw, 12.0);
      final step = k > 1 ? min(cw * 1.06, (aw - cw) / (k - 1)) : 0.0;
      final x0 = (aw - (cw + (k - 1) * step)) / 2;
      final y0 = (ah - cw * 1.4) / 2;
      final mid = (k - 1) / 2;
      final tight = step < cw;
      return Stack(clipBehavior: Clip.none, children: [
        for (var i = 0; i < k; i++)
          AnimatedPositioned(
            key: ValueKey(cards[i].id),
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
            left: x0 + i * step,
            top: y0 + (tight ? (i - mid) * (i - mid) * cw * 0.008 : 0),
            child: Transform.rotate(
              angle: tight ? ((i - mid) * 0.035).clamp(-0.16, 0.16).toDouble() : 0.0,
              child: _card(cards[i], cw, dead && cards[i].id != bust?.id, cards[i].id == bust?.id,
                  toDeck - Offset(x0 + i * step + cw / 2 - aw / 2, y0 + cw * 0.7 - ah / 2)),
            ),
          ),
      ]);
    });
  }

  Widget _card(GameCard c, double cw, bool grey, bool dup, Offset from) {
    final v = CardView(c, width: cw, duplicate: dup, fresh: c.id == lastId, flyFrom: from);
    // Each card on its own layer: a flying card does not repaint the rest.
    return RepaintBoundary(child: grey ? ColorFiltered(colorFilter: _grey, child: v) : v);
  }
}

/// Small tag on a seat (Stayed, Neg, 2nd…).
Widget seatTag(String t, Color bg) => Container(
      margin: const EdgeInsets.only(right: 4),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(4)),
      child: Text(t, style: const TextStyle(color: C.stockInk, fontSize: 11, height: 1.15, fontWeight: FontWeight.w600)),
    );

/// This round's points, styled like a casino chip.
class RoundChip extends StatelessWidget {
  final int value;
  final double size;
  const RoundChip({super.key, required this.value, required this.size});

  @override
  Widget build(BuildContext context) {
    final neg = value < 0;
    final base = neg ? const Color(0xFF8E0B62) : (value == 0 ? const Color(0xFF3A3A44) : const Color(0xFF0E6B4A));
    final txt = value > 0 ? '+$value' : '$value';
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: base,
        border: Border.all(color: Colors.white.withValues(alpha: 0.9), width: size * 0.08),
        boxShadow: const [BoxShadow(color: Color(0x80000000), blurRadius: 4, offset: Offset(0, 2))],
      ),
      child: Container(
        margin: EdgeInsets.all(size * 0.06),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white.withValues(alpha: 0.35), width: 1, style: BorderStyle.solid),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: Text(txt,
                style: TextStyle(fontSize: size * 0.36, fontWeight: FontWeight.w900, color: Colors.white, height: 1)),
          ),
        ),
      ),
    );
  }
}
