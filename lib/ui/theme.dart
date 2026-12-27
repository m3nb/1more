import 'package:flutter/material.dart';

class C {
  static const felt = Color(0xFF12050A);
  static const felt2 = Color(0xFF2B0A14);
  /// Quiet edges: the ink colour, mostly see-through.
  static const line = Color(0x1FFFF6EE);
  static const lineStrong = Color(0x38FFF6EE);
  static const raised = Color(0x0FFFF6EE);
  static const ink = Color(0xFFFFF6EE);
  static const inkSoft = Color(0xFFD0BBB0);
  static const stock = Color(0xFFFFF1DC);
  static const stockInk = Color(0xFF1C080C);
  static const saffron = Color(0xFFFFC83D);
  static const red = Color(0xFFE5173F);
  static const coral = Color(0xFFFF5A6A);
  static const ice = Color(0xFF7FDBFF);
  static const mint = Color(0xFF5BE39A);
  static const plum = Color(0xFFFF6FC4);
  static const violet = Color(0xFFB39BFF);
}

ThemeData buildTheme() {
  final base = ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: ColorScheme.fromSeed(
      seedColor: C.saffron,
      brightness: Brightness.dark,
      primary: C.saffron,
      onPrimary: C.stockInk,
      surface: C.felt2,
      onSurface: C.ink,
    ),
    scaffoldBackgroundColor: C.felt,
    appBarTheme: const AppBarTheme(
      backgroundColor: C.felt,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      titleTextStyle: TextStyle(color: C.ink, fontSize: 20, fontWeight: FontWeight.w600),
    ),
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(bodyColor: C.ink, displayColor: C.ink),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: C.saffron,
        foregroundColor: C.stockInk,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: C.ink,
        side: const BorderSide(color: C.lineStrong),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: const Color(0x33000000),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: C.lineStrong)),
      enabledBorder:
          OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: C.lineStrong)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    ),
    dialogTheme: const DialogThemeData(backgroundColor: C.felt2),
  );
}

/// Panel used for grouped sections.
class Panel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? border;
  final Color? fill;
  const Panel({super.key, required this.child, this.padding = const EdgeInsets.all(16), this.border, this.fill});

  @override
  Widget build(BuildContext context) => Container(
        padding: padding,
        decoration: BoxDecoration(
          color: fill ?? C.raised,
          border: Border.all(color: border ?? C.line, width: border == null ? 1 : 2),
          borderRadius: BorderRadius.circular(16),
        ),
        child: child,
      );
}

class Label extends StatelessWidget {
  final String text;
  const Label(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(text, style: const TextStyle(color: C.inkSoft, fontSize: 14, fontWeight: FontWeight.w500)),
      );
}

/// Pick one of a few options. Every option has the same size, [perRow] to a line.
class ChoiceGrid<T> extends StatelessWidget {
  final Map<T, String> options;
  final T value;
  final ValueChanged<T> onChanged;
  final int perRow;
  const ChoiceGrid(
      {super.key, required this.options, required this.value, required this.onChanged, required this.perRow});

  @override
  Widget build(BuildContext context) {
    final entries = options.entries.toList();
    return Column(children: [
      for (var r = 0; r < entries.length; r += perRow)
        Padding(
          padding: EdgeInsets.only(top: r == 0 ? 0 : 8),
          child: Row(children: [
            for (var k = r; k < r + perRow; k++) ...[
              if (k > r) const SizedBox(width: 8),
              Expanded(child: k < entries.length ? _option(entries[k]) : const SizedBox.shrink()),
            ],
          ]),
        ),
    ]);
  }

  Widget _option(MapEntry<T, String> e) {
    final on = e.key == value;
    return Semantics(
      button: true,
      selected: on,
      child: Material(
        color: on ? C.saffron.withValues(alpha: 0.14) : C.raised,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: on ? C.saffron : C.line, width: on ? 1.5 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => onChanged(e.key),
          child: Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
            alignment: Alignment.center,
            child: Text(e.value,
                textAlign: TextAlign.center,
                style: TextStyle(
                    color: on ? C.saffron : C.ink, fontSize: 15, fontWeight: FontWeight.w600, fontFeatures: figures)),
          ),
        ),
      ),
    );
  }
}

/// Digits of equal width, so scores line up and do not jump as they change.
const figures = [FontFeature.tabularFigures()];

const titleStyle = TextStyle(color: C.saffron, fontSize: 44, fontWeight: FontWeight.w700, height: 1);

/// One colour per seat, so a player is recognisable everywhere on the table.
const playerColors = [
  Color(0xFF86D6F2),
  Color(0xFF73DBA0),
  Color(0xFFE46BB0),
  Color(0xFFB39BFF),
  Color(0xFFFFA94D),
  Color(0xFFC5E063),
  Color(0xFF6FA8FF),
  Color(0xFFFF8FA3),
];

Color playerColor(int seat) => playerColors[seat % playerColors.length];
