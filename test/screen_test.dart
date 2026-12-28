import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one_more/engine/engine.dart';
import 'package:one_more/engine/model.dart';
import 'package:one_more/game/controller.dart';
import 'package:one_more/ui/game_screen.dart';
import 'package:one_more/ui/notice.dart';
import 'package:one_more/ui/table.dart';

GameCard n(int id, int v) => GameCard(id, CardType.num, v);

void main() {
  Future<EngineController> open(WidgetTester t, List<String> types, List<GameCard> draws) async {
    t.view.physicalSize = const Size(375, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final s = GameState(
      players: [for (var i = 0; i < types.length; i++) Player(name: 'P$i', type: types[i])],
      target: 200,
      deck: draws.reversed.toList(),
    );
    final ctl = EngineController(Engine(s, Random(1))..startRound());
    await t.pumpWidget(MaterialApp(home: GameScreen(controller: ctl)));
    return ctl;
  }

  testWidgets('the table keeps its size whoever is playing', (t) async {
    final ctl = await open(t, ['human', 'sage', 'human'], [n(1, 3), n(2, 4), n(3, 5), n(4, 6)]);
    final first = t.getRect(find.byType(PokerTable)); // my forced first card
    ctl.act(0, 'draw');
    await t.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('is thinking'), findsOneWidget);
    expect(t.getRect(find.byType(PokerTable)), first);
    await t.pump(const Duration(seconds: 3)); // the computer draws
    ctl.act(2, 'draw');
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Stay'), findsOneWidget);
    expect(t.getRect(find.byType(PokerTable)), first);
    ctl.dispose();
    await t.pumpWidget(const SizedBox());
  });

  testWidgets("a rival's action card shows a small notice, not a screen", (t) async {
    final ctl = await open(
        t, ['human', 'vex', 'sage'], [n(1, 3), const GameCard(2, CardType.freeze), n(3, 5), n(4, 6), n(5, 7)]);
    ctl.act(0, 'draw');
    await t.pump(const Duration(milliseconds: 1000)); // Vex draws Freeze
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('P1 is choosing a player…'), findsOneWidget);
    expect(find.byType(TargetPicker), findsNothing);
    expect(t.getSize(find.byType(Notice)).height, lessThan(100));
    await t.pump(const Duration(seconds: 2)); // and plays it
    await t.pump(const Duration(milliseconds: 300));
    expect(find.descendant(of: find.byType(Notice), matching: find.textContaining('P1 froze')), findsOneWidget);
    await t.pump(const Duration(seconds: 4));
    ctl.dispose();
    await t.pumpWidget(const SizedBox());
  });
}
