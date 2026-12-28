import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:one_more/engine/model.dart';
import 'package:one_more/ui/card_view.dart';
import 'package:one_more/ui/notice.dart';

GameCard n(int id, int v) => GameCard(id, CardType.num, v);

void main() {
  GameState table() => GameState(
        players: [
          Player(name: 'Me', type: 'human', total: 30, hand: RoundHand(nums: [n(1, 9)])),
          Player(name: 'Low', type: 'sage', total: 5, hand: RoundHand(nums: [n(2, 12)])),
          Player(name: 'Top', type: 'sage', total: 80, hand: RoundHand(nums: [n(3, 9), n(4, 5)], mods: [const GameCard(5, CardType.x2)])),
          Player(name: 'Tie', type: 'sage', total: 5, hand: RoundHand(nums: [n(6, 3)])),
        ],
        target: 200,
        deck: [],
      );

  Future<List<List<int?>>> open(WidgetTester t, GameState s, Decision d) async {
    t.view.physicalSize = const Size(375, 640);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final picks = <List<int?>>[];
    await t.pumpWidget(MaterialApp(
      home: Scaffold(body: TargetPicker(state: s, decision: d, help: 'Help', onPick: (k, [c]) => picks.add([k, c]))),
    ));
    return picks;
  }

  test('players are listed from most points to fewest', () {
    expect(byPoints(table(), [0, 1, 2, 3]), [2, 0, 1, 3]);
  });

  testWidgets('an ordinary card goes to the tapped player at once', (t) async {
    final picks = await open(
        t, table(), const Decision(DType.target, 0, kind: 'neg', candidates: [0, 1, 2, 3], card: GameCard(9, CardType.neg)));
    expect(t.getTopLeft(find.text('Top')).dy, lessThan(t.getTopLeft(find.text('Me (you)')).dy));
    await t.tap(find.text('Low'));
    expect(picks, [[1, null]]);
  });

  testWidgets('Steal asks for the player, then the card, and hides duplicates', (t) async {
    const d = Decision(DType.target, 0, kind: 'steal', candidates: [1, 2, 3], card: GameCard(9, CardType.steal));
    final picks = await open(t, table(), d);
    // Every rival's cards are on show: 1 + 3 + 1, and the Steal itself.
    expect(find.byType(CardView), findsNWidgets(6));
    await t.tap(find.text('Top'));
    await t.pump();
    expect(picks, isEmpty);
    final shown = t.widgetList<CardView>(find.byType(CardView)).map((c) => c.card.id).toSet();
    expect(shown, {9, 4, 5}); // not the 9 I already hold
    await t.tap(find.text('Choose another player'));
    await t.pump();
    await t.tap(find.text('Top'));
    await t.pump();
    await t.tap(find.byWidgetPredicate((w) => w is CardView && w.card.id == 5));
    expect(picks, [[2, 5]]);
  });
}
