import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../profile.dart';
import 'theme.dart';

/// A glow that breathes around its child. Used for the ×2 card.
class Pulse extends StatefulWidget {
  final Widget child;
  final Color color;
  final double radius;
  final double spread;
  const Pulse({super.key, required this.child, required this.color, this.radius = 8, this.spread = 14});

  @override
  State<Pulse> createState() => _PulseState();
}

class _PulseState extends State<Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 700))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  // Its own layer, so the glow repaints alone instead of the whole table.
  Widget build(BuildContext context) => RepaintBoundary(
          child: AnimatedBuilder(
        animation: _c,
        child: RepaintBoundary(child: widget.child),
        builder: (context, child) => DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(widget.radius),
            boxShadow: [
              BoxShadow(
                color: widget.color.withValues(alpha: 0.55 + 0.4 * _c.value),
                blurRadius: widget.spread * (0.5 + _c.value),
                spreadRadius: widget.spread * 0.15 * _c.value,
              ),
            ],
          ),
          child: child,
        ),
      ));
}

/// The HIT button: glowing, and it never quite sits still.
class HitButton extends StatefulWidget {
  final VoidCallback onPressed;
  const HitButton({super.key, required this.onPressed});

  @override
  State<HitButton> createState() => _HitButtonState();
}

class _HitButtonState extends State<HitButton> with SingleTickerProviderStateMixin {
  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1100))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
          child: AnimatedBuilder(
        animation: _c,
        builder: (context, child) {
          final t = _c.value;
          // A quick shake in the first third of each cycle, then rest.
          final shake = t < 0.35 ? sin(t / 0.35 * pi * 6) * 0.045 * (1 - t / 0.35) : 0.0;
          final glow = 0.5 + 0.5 * sin(t * 2 * pi);
          return Transform.rotate(
            angle: shake,
            child: Transform.scale(
              scale: 1 + 0.04 * glow,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(color: C.red.withValues(alpha: 0.55 + 0.4 * glow), blurRadius: 14 + 18 * glow, spreadRadius: 1 + 3 * glow),
                    BoxShadow(color: C.saffron.withValues(alpha: 0.35 * glow), blurRadius: 30),
                  ],
                ),
                child: child,
              ),
            ),
          );
        },
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: C.red,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 34, vertical: 16),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: C.saffron, width: 2.5),
            ),
            textStyle: const TextStyle(fontSize: 24, fontWeight: FontWeight.w900, letterSpacing: 3),
          ),
          onPressed: () {
            HapticFeedback.mediumImpact();
            widget.onPressed();
          },
          child: const Text('HIT'),
        ),
      ));
}

/// The glow behind the table, in the colours the player picked.
class TableBg extends StatelessWidget {
  final Widget child;
  const TableBg({super.key, required this.child});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Profile.I,
        child: child,
        builder: (context, child) => DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              center: const Alignment(0, -0.9),
              radius: 1.3,
              colors: Profile.I.tableTheme.colors,
              stops: const [0, 0.55, 1],
            ),
          ),
          child: child,
        ),
      );
}
