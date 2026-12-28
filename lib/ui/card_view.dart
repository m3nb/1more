import 'dart:math';

import 'package:flutter/material.dart';

import '../engine/model.dart';
import 'effects.dart';
import 'theme.dart';

/// Ink for each number, like the suit colours of a printed deck.
const _numberInk = [
  Color(0xFF5B6270), // 0
  Color(0xFF2F6FD6), // 1
  Color(0xFF1E9E5A), // 2
  Color(0xFFE0442B), // 3
  Color(0xFF8A3FD1), // 4
  Color(0xFFE08A00), // 5
  Color(0xFF0F8F9C), // 6
  Color(0xFFD81B60), // 7
  Color(0xFF3F51B5), // 8
  Color(0xFF6D8B00), // 9
  Color(0xFFC62828), // 10
  Color(0xFF00796B), // 11
  Color(0xFF4A148C), // 12
];

Color numberInk(int v) => _numberInk[v.clamp(0, 12)];

const _paper = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [Color(0xFFFFFEFA), Color(0xFFF4EEE2), Color(0xFFE9E1D1)],
  stops: [0, 0.6, 1],
);

/// Blurred only on large cards: a full table holds dozens of small ones, and
/// blurring every one of them on every frame makes phones stutter.
List<BoxShadow> cardShadow(double w) => [
      if (w < 64)
        BoxShadow(color: const Color(0x59000000), offset: Offset(0, w * 0.04))
      else ...[
      BoxShadow(color: const Color(0x8C000000), offset: Offset(0, w * 0.05), blurRadius: w * 0.1),
      const BoxShadow(color: Color(0x40000000), offset: Offset(0, 1), blurRadius: 1),
      ],
    ];

/// A printed playing card: paper face, corner index, picture panel for specials.
class CardView extends StatelessWidget {
  final GameCard card;
  final double width;
  final bool duplicate;

  /// Just arrived: it flies in face down from [flyFrom] (relative to where it
  /// lands) and turns over on the way. Without [flyFrom] it simply turns over.
  final bool fresh;
  final Offset? flyFrom;

  /// No glow round the ×2, for lists of cards to choose from.
  final bool still;
  const CardView(this.card,
      {super.key,
      this.width = 44,
      this.duplicate = false,
      this.fresh = false,
      this.flyFrom,
      this.still = false});

  List<Color> get _panel {
    switch (card.t) {
      case CardType.num:
      case CardType.add:
        return const [Color(0xFFFFFFFF), Color(0xFFFFFFFF)];
      case CardType.x2:
        return const [Color(0xFFFFE45C), Color(0xFFFF7A1A), Color(0xFFC20F1C)];
      case CardType.sc:
        return const [Color(0xFF5FE39B), Color(0xFF0B7A45)];
      case CardType.flip3:
        return const [Color(0xFFA78BFF), Color(0xFF4320B8)];
      case CardType.freeze:
        return const [Color(0xFF9BE3FF), Color(0xFF1677B8)];
      case CardType.neg:
        return const [Color(0xFFFF7CC8), Color(0xFF8E0B62)];
      case CardType.div2:
        return const [Color(0xFF8C97FF), Color(0xFF1E2380)];
      case CardType.minus:
        return const [Color(0xFF55556A), Color(0xFF101018)];
      case CardType.steal:
        return const [Color(0xFFFFA552), Color(0xFFA8350A)];
      case CardType.swap:
        return const [Color(0xFF5EDCD7), Color(0xFF09636B)];
      case CardType.onemore:
        return const [Color(0xFFFFC34D), Color(0xFFC40F34)];
      case CardType.shield:
        return const [Color(0xFFB9C3D6), Color(0xFF465469)];
    }
  }

  IconData? get _icon {
    switch (card.t) {
      case CardType.sc:
        return Icons.favorite;
      case CardType.flip3:
        return Icons.filter_3;
      case CardType.freeze:
        return Icons.ac_unit;
      case CardType.neg:
        return Icons.remove_circle;
      case CardType.x2:
        return Icons.local_fire_department;
      case CardType.steal:
        return Icons.back_hand;
      case CardType.swap:
        return Icons.swap_horiz;
      case CardType.onemore:
        return Icons.plus_one;
      case CardType.shield:
        return Icons.shield;
      default:
        return null;
    }
  }

  /// What the small corner index shows.
  String get _index {
    switch (card.t) {
      case CardType.num:
      case CardType.add:
      case CardType.x2:
      case CardType.minus:
      case CardType.div2:
        return card.label;
      case CardType.sc:
        return '2nd';
      case CardType.flip3:
        return 'F3';
      case CardType.freeze:
        return 'FRZ';
      case CardType.neg:
        return 'NEG';
      case CardType.steal:
        return 'STL';
      case CardType.swap:
        return 'SWP';
      case CardType.onemore:
        return '+1';
      case CardType.shield:
        return 'SHD';
    }
  }

  Widget _face() {
    final w = width;
    final h = w * 1.4;
    final radius = w * 0.09;
    final plain = card.t == CardType.num || card.t == CardType.add;
    final gold = card.t == CardType.add;
    final ink = card.t == CardType.num ? numberInk(card.v) : (gold ? const Color(0xFFB07A08) : Colors.white);
    final indexInk = plain ? ink : const Color(0xFF2A1A12);
    final idx = _index;
    final idxSize = w * (idx.length >= 3 ? 0.19 : 0.27);

    Widget corner(bool flipped) => Positioned(
          left: flipped ? null : w * 0.07,
          top: flipped ? null : w * 0.04,
          right: flipped ? w * 0.07 : null,
          bottom: flipped ? w * 0.04 : null,
          child: Transform.rotate(
            angle: flipped ? pi : 0,
            child: Text(idx,
                style: TextStyle(
                    fontSize: idxSize, fontWeight: FontWeight.w900, color: indexInk, height: 1, letterSpacing: -0.3)),
          ),
        );

    Widget centre;
    if (plain) {
      final big = card.label;
      centre = Center(
        child: Padding(
          padding: EdgeInsets.only(top: w * 0.08),
          child: Text(big,
              style: TextStyle(
                fontSize: w * (big.length > 2 ? 0.44 : (big.length > 1 ? 0.56 : 0.66)),
                fontWeight: FontWeight.w900,
                color: ink,
                height: 1,
                letterSpacing: -1,
                shadows: w < 64 ? null : [Shadow(color: ink.withValues(alpha: 0.25), offset: Offset(0, w * 0.02), blurRadius: 1)],
              )),
        ),
      );
      if (gold) {
        centre = Stack(fit: StackFit.expand, children: [
          Container(
            margin: EdgeInsets.fromLTRB(w * 0.1, w * 0.28, w * 0.1, w * 0.28),
            decoration: BoxDecoration(
              border: Border.all(color: const Color(0xFFD9A520), width: max(1.0, w * 0.025)),
              borderRadius: BorderRadius.circular(w * 0.08),
            ),
          ),
          centre,
        ]);
      }
    } else {
      // A coloured picture panel inset in the paper, like a court card.
      final asText = card.t == CardType.minus || card.t == CardType.div2;
      final light = card.t == CardType.shield;
      final fg = light ? const Color(0xFF1C2433) : Colors.white;
      final shadow = w < 64 ? null : [Shadow(color: Colors.black.withValues(alpha: 0.35), offset: Offset(0, w * 0.02), blurRadius: 2)];
      Widget art;
      if (asText) {
        art = Text(card.label,
            style: TextStyle(fontSize: w * 0.42, fontWeight: FontWeight.w900, color: fg, height: 1, shadows: shadow));
      } else if (card.t == CardType.x2) {
        art = Column(mainAxisSize: MainAxisSize.min, children: [
          if (w >= 30) Icon(_icon, size: w * 0.3, color: Colors.white),
          Text('×2',
              style: TextStyle(
                  fontSize: w * 0.44, fontWeight: FontWeight.w900, color: Colors.white, height: 1, shadows: shadow)),
        ]);
      } else {
        art = Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(_icon, size: w * 0.42, color: fg, shadows: shadow),
          if (w >= 56)
            Padding(
              padding: EdgeInsets.fromLTRB(2, w * 0.03, 2, 0),
              child: Text(card.label.toUpperCase(),
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  style: TextStyle(fontSize: w * 0.12, fontWeight: FontWeight.w900, color: fg, height: 1.05)),
            ),
        ]);
      }
      centre = Container(
        margin: EdgeInsets.fromLTRB(w * 0.1, w * 0.3, w * 0.1, w * 0.3),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(w * 0.07),
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: _panel),
          border: Border.all(color: Colors.black.withValues(alpha: 0.18), width: 0.8),
        ),
        alignment: Alignment.center,
        child: FittedBox(fit: BoxFit.scaleDown, child: Padding(padding: EdgeInsets.all(w * 0.03), child: art)),
      );
    }

    return Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        gradient: _paper,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: duplicate ? C.red : const Color(0xFFCFC6B4),
          width: duplicate ? max(2.0, w * 0.05) : max(0.6, w * 0.015),
        ),
        boxShadow: [
          if (duplicate) const BoxShadow(color: C.red, blurRadius: 16, spreadRadius: 2),
          ...cardShadow(w),
        ],
      ),
      // A faint sheen across the face.
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0x33FFFFFF), Color(0x00FFFFFF), Color(0x00FFFFFF), Color(0x12000000)],
          stops: [0, 0.35, 0.7, 1],
        ),
      ),
      child: Stack(fit: StackFit.expand, children: [
        centre,
        corner(false),
        if (w >= 40) corner(true),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget c = _face();
    if (card.t == CardType.x2 && !still) {
      c = Pulse(color: const Color(0xFFFF6A00), radius: width * 0.09, spread: width * 0.4, child: c);
    }
    if (duplicate) c = Transform.rotate(angle: -0.12, child: c);
    if (!fresh) return c;
    final from = flyFrom;
    return TweenAnimationBuilder<double>(
      key: ValueKey('in${card.id}'),
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: from == null ? 520 : 640),
      curve: Curves.easeOutCubic,
      child: c,
      builder: (_, t, face) {
        final angle = (1 - t) * pi;
        final showBack = angle > pi / 2;
        final turned = Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.0015)
            ..rotateY(angle),
          child: showBack ? CardBack(width: width) : face,
        );
        if (from == null) {
          return Opacity(
            opacity: (t * 2.5).clamp(0.0, 1.0),
            child: Transform.scale(scale: 0.6 + 0.4 * t, child: turned),
          );
        }
        // Slide from the deck with a little lift, as if tossed onto the felt.
        final lift = sin(t * pi) * width * 0.5;
        return Transform.translate(
          offset: from * (1 - t) - Offset(0, lift),
          child: Transform.rotate(
            angle: (1 - t) * 0.6,
            child: Transform.scale(scale: 1 + 0.18 * sin(t * pi), child: turned),
          ),
        );
      },
    );
  }
}

/// The back of a card: lattice print on deep red inside a white border.
class CardBack extends StatelessWidget {
  final double width;
  const CardBack({super.key, required this.width});

  @override
  Widget build(BuildContext context) {
    final w = width;
    final radius = w * 0.09;
    return Container(
      width: w,
      height: w * 1.4,
      padding: EdgeInsets.all(w * 0.06),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F2E8),
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: const Color(0xFFCFC6B4), width: max(0.6, w * 0.015)),
        boxShadow: cardShadow(w),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius * 0.6),
        child: Stack(fit: StackFit.expand, children: [
          const CustomPaint(painter: _BackPainter()),
          if (w >= 34)
            Center(
              child: Container(
                width: w * 0.42,
                height: w * 0.42,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFF7A0A1F),
                  border: Border.all(color: C.saffron, width: max(1.0, w * 0.03)),
                ),
                child: Text('1',
                    style: TextStyle(color: C.saffron, fontSize: w * 0.26, fontWeight: FontWeight.w900, height: 1)),
              ),
            ),
        ]),
      ),
    );
  }
}

class _BackPainter extends CustomPainter {
  const _BackPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFC21435), Color(0xFF8A0C24), Color(0xFF5A0616)],
        ).createShader(rect),
    );
    final line = Paint()
      ..color = const Color(0x33FFFFFF)
      ..strokeWidth = max(0.6, size.width * 0.02);
    final step = size.width / 4;
    for (var x = -size.height; x < size.width + size.height; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x + size.height, size.height), line);
      canvas.drawLine(Offset(x, 0), Offset(x - size.height, size.height), line);
    }
    canvas.drawRect(
      rect.deflate(size.width * 0.06),
      Paint()
        ..style = PaintingStyle.stroke
        ..color = const Color(0x66FFC83D)
        ..strokeWidth = max(0.6, size.width * 0.025),
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
