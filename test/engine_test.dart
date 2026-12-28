import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:one_more/engine/ai.dart';
import 'package:one_more/engine/engine.dart';
import 'package:one_more/engine/model.dart';

GameCard n(int id, int v) => GameCard(id, CardType.num, v);

/// Build a game whose deck is drawn in exactly the given order.
Engine rigged(List<GameCard> drawOrder, {int players = 2, int target = 200}) {
  final s = GameState(
    players: List.generate(players, (i) => Player(name: 'P$i', type: 'human')),
    target: target,
    deck: drawOrder.reversed.toList(),
  );
  final e = Engine(s, Random(1));
  e.startRound();
  return e;
}

void main() {
  test('deck has 93 cards with the right mix', () {
    final d = buildDeck(Random(3));
    expect(d.length, kDeckSize);
    for (var v = 1; v <= 12; v++) {
      expect(d.where((c) => c.isNumber && c.v == v).length, v);
    }
    expect(d.where((c) => c.isNumber && c.v == 0).length, 1);
    expect(d.where((c) => c.t == CardType.add).length, 5);
    expect(d.where((c) => c.t == CardType.x2).length, 1);
    for (final t in [CardType.sc, CardType.flip3, CardType.freeze, CardType.neg]) {
      expect(d.where((c) => c.t == t).length, 2);
    }
  });

  test('deck modes drop the action cards, then the bonus cards', () {
    expect(buildDeck(Random(1), 1).length, 85);
    expect(buildDeck(Random(1), 1).any((c) => c.isAction), isFalse);
    expect(buildDeck(Random(1), 2).length, 79);
    expect(buildDeck(Random(1), 2).every((c) => c.isNumber), isTrue);
  });

  group('chaos deck', () {
    test('has 107 cards', () {
      expect(buildDeck(Random(1), 3).length, kChaosDeckSize);
    });

    test('÷2 halves the numbers and minus cards subtract', () {
      final h = RoundHand(nums: [n(1, 5), n(2, 8), n(3, 10)], mods: [
        const GameCard(4, CardType.x2),
        const GameCard(5, CardType.div2),
        const GameCard(6, CardType.minus, 6),
        const GameCard(7, CardType.add, 4),
      ]);
      expect(scoreOf(h).value, 23 + 4 - 6);
    });

    test('Shield blocks a Freeze aimed at its holder', () {
      final e = rigged([const GameCard(1, CardType.shield), n(2, 4), n(3, 5), const GameCard(4, CardType.freeze)]);
      e.apply(0, 'draw'); // Shield
      e.apply(1, 'draw'); // 4
      e.apply(0, 'draw'); // 5
      e.apply(1, 'draw'); // Freeze
      e.apply(1, 'target', target: 0);
      expect(e.s.players[0].hand.status, PStatus.active);
      expect(e.s.players[0].hand.shield, 0);
      expect(e.s.evType, 'shield');
    });

    test('Steal takes the highest number', () {
      final e = rigged([n(1, 3), n(2, 9), n(3, 4), const GameCard(4, CardType.steal)], players: 3);
      e.apply(0, 'draw'); // 3
      e.apply(1, 'draw'); // 9
      e.apply(2, 'draw'); // 4
      e.apply(0, 'draw'); // Steal
      e.apply(0, 'target', target: 1);
      expect(e.s.players[0].hand.nums.map((c) => c.v).toList()..sort(), [3, 9]);
      expect(e.s.players[1].hand.nums, isEmpty);
    });

    // P0 holds [mine] and has just drawn Steal; P1 holds [theirs].
    Engine stealing(RoundHand mine, RoundHand theirs, {RoundHand? third}) {
      final hands = [mine, theirs, if (third != null) third];
      final s = GameState(
        players: [for (var i = 0; i < hands.length; i++) Player(name: 'P$i', type: 'human', hand: hands[i]..drawn = 1)],
        target: 200,
        deck: [n(90, 1), const GameCard(91, CardType.steal)],
        phase: 'play',
        order: [for (var i = 0; i < hands.length; i++) i],
        pending: const Decision(DType.turn, 0),
      );
      final e = Engine(s, Random(1));
      e.apply(0, 'draw');
      return e;
    }

    test('Steal takes the chosen card, not just the highest number', () {
      final e = stealing(RoundHand(nums: [n(1, 3)]), RoundHand(nums: [n(2, 9), n(3, 5)]));
      expect(e.s.pending!.kind, 'steal'); // asked even with a single rival
      expect(e.apply(0, 'target', target: 1, card: 3), isTrue);
      expect(e.s.players[0].hand.nums.map((c) => c.v), [3, 5]);
      expect(e.s.players[1].hand.nums.map((c) => c.v), [9]);
    });

    test('Steal refuses a number the thief already holds', () {
      final e = stealing(RoundHand(nums: [n(1, 9)]), RoundHand(nums: [n(2, 9), n(3, 5)]));
      expect(stealOptions(e.s.players[0].hand, e.s.players[1].hand).map((c) => c.id), [3]);
      expect(e.apply(0, 'target', target: 1, card: 2), isFalse);
      expect(e.apply(0, 'target', target: 1, card: 77), isFalse);
      expect(e.s.pending!.kind, 'steal');
    });

    test('Steal can take ×2 and a + card', () {
      final e = stealing(RoundHand(nums: [n(1, 10)]),
          RoundHand(nums: [n(2, 4)], mods: [const GameCard(3, CardType.x2), const GameCard(4, CardType.add, 6)]));
      e.apply(0, 'target', target: 1, card: 3);
      expect(scoreOf(e.s.players[0].hand).value, 20);
      expect(scoreOf(e.s.players[1].hand).value, 10);
    });

    test('Steal can take a second Second Chance, and each one saves', () {
      final e = stealing(RoundHand(nums: [n(1, 7)], acts: [const GameCard(2, CardType.sc)], sc: 1),
          RoundHand(nums: [n(3, 4)], acts: [const GameCard(4, CardType.sc)], sc: 1));
      e.apply(0, 'target', target: 1, card: 4);
      final h = e.s.players[0].hand;
      expect(h.sc, 2);
      expect(e.s.players[1].hand.sc, 0);
      e.apply(1, 'stay');
      for (final left in [1, 0]) {
        e.s.deck = [n(60 + left, 7)];
        e.apply(0, 'draw');
        expect(h.sc, left);
        expect(h.acts.where((c) => c.t == CardType.sc).length, left);
        expect(h.active, isTrue);
      }
    });

    test('Stealing a Negative moves the minus sign', () {
      final e = stealing(RoundHand(nums: [n(1, 7)], acts: [const GameCard(2, CardType.neg)], neg: true),
          RoundHand(nums: [n(3, 4)], acts: [const GameCard(4, CardType.neg)], neg: true));
      e.apply(0, 'target', target: 1, card: 4);
      expect(scoreOf(e.s.players[0].hand).value, 7);
      expect(scoreOf(e.s.players[1].hand).value, 4);
    });

    test('Steal is discarded when only harmful cards are left', () {
      final e = stealing(RoundHand(nums: [n(1, 7)]),
          RoundHand(nums: [n(2, 7)], mods: [const GameCard(3, CardType.minus, 8)]));
      expect(e.s.pending!.type, DType.turn);
      expect(e.s.discard.map((c) => c.t), [CardType.steal]);
    });

    test('Shield blocks a Steal', () {
      final e = stealing(RoundHand(nums: [n(1, 7)]),
          RoundHand(nums: [n(2, 9)], acts: [const GameCard(3, CardType.shield)], shield: 1));
      e.apply(0, 'target', target: 1);
      expect(e.s.players[1].hand.nums.single.v, 9);
      expect(e.s.players[1].hand.shield, 0);
      expect(e.s.evType, 'shield');
    });

    test('The computer skips a rival who only has harmful cards', () {
      final e = stealing(RoundHand(nums: [n(1, 7)]), RoundHand(mods: [const GameCard(3, CardType.minus, 8)]),
          third: RoundHand(nums: [n(4, 5)]));
      e.s.players[0].type = 'vex';
      e.s.players[1].total = 150;
      expect(e.s.pending!.candidates, [1, 2]);
      expect(decideAi(e.s, Random(1)).target, 2);
    });

    test('One More: one card, then the player has to stop', () {
      final e = rigged([n(1, 3), n(2, 9), const GameCard(3, CardType.onemore), n(4, 6)]);
      e.apply(0, 'draw'); // 3
      e.apply(1, 'draw'); // 9
      e.apply(0, 'draw'); // One More
      e.apply(0, 'target', target: 1);
      expect(e.s.players[1].hand.nums.map((c) => c.v).toList(), [9, 6]);
      expect(e.s.players[1].hand.status, PStatus.stayed);
    });

    test('full chaos games finish and never lose a card', () {
      for (var seed = 0; seed < 40; seed++) {
        final rng = Random(seed);
        final players = [
          for (var i = 0; i < 2 + seed % 7; i++)
            Player(name: 'C$i', type: i == 0 && seed.isEven ? 'human' : ['rocky', 'sage', 'vex', 'hex'][i % 4])
        ];
        final e = Engine.newGame(players, 200, rng: rng, deckMode: 3);
        var steps = 0;
        while (e.s.phase != 'gameOver') {
          expect(++steps, lessThan(30000), reason: 'seed $seed did not finish');
          if (e.s.phase == 'roundEnd') {
            e.nextRound();
            continue;
          }
          final m = decideAi(e.s, rng);
          expect(e.apply(e.s.pending!.player, m.type, target: m.target), isTrue);
          if (e.s.phase == 'deal' || e.s.phase == 'play') {
            expect(e.s.cardsInPlay(), kChaosDeckSize, reason: 'seed $seed');
          }
        }
      }
    });

    test('a round limit ends the game', () {
      final e = Engine.newGame([Player(name: 'Solo', type: 'sage')], 99999, rng: Random(3), deckMode: 1, maxRounds: 2);
      var steps = 0;
      while (e.s.phase != 'gameOver' && steps++ < 5000) {
        if (e.s.phase == 'roundEnd') {
          e.nextRound();
          continue;
        }
        final m = decideAi(e.s, Random(steps));
        e.apply(e.s.pending!.player, m.type, target: m.target);
      }
      expect(e.s.phase, 'gameOver');
      expect(e.s.round, 2);
      expect(e.s.winner, 0);
    });
  });

  test('a new match keeps the table and clears the scores', () {
    final e = Engine.newGame(
      [Player(name: 'A', type: 'rocky'), Player(name: 'B', type: 'sage')],
      200,
      rng: Random(9),
      deckMode: 2,
    );
    var steps = 0;
    while (e.s.phase != 'gameOver' && steps++ < 20000) {
      if (e.s.phase == 'roundEnd') {
        e.nextRound();
        continue;
      }
      final m = decideAi(e.s, Random(steps));
      e.apply(e.s.pending!.player, m.type, target: m.target);
    }
    expect(e.s.phase, 'gameOver');
    e.newMatch();
    expect(e.s.phase, 'deal');
    expect(e.s.round, 1);
    expect(e.s.winner, isNull);
    expect(e.s.players.every((p) => p.total == 0), isTrue);
    expect(e.s.cardsInPlay(), 79);
  });

  group('scoring', () {
    test('×2 doubles numbers only, then + cards', () {
      final h = RoundHand(nums: [n(1, 5), n(2, 8), n(3, 10)], mods: [
        const GameCard(4, CardType.x2),
        const GameCard(5, CardType.add, 4),
      ]);
      expect(scoreOf(h).value, 50);
    });

    test('seven different numbers add 15', () {
      final h = RoundHand(nums: [for (var v = 1; v <= 7; v++) n(v, v)]);
      expect(scoreOf(h).value, 28 + 15);
    });

    test('Negative flips the sign; two cancel', () {
      final h = RoundHand(nums: [n(1, 5), n(2, 8)], neg: true);
      expect(scoreOf(h).value, -13);
      h.neg = false;
      expect(scoreOf(h).value, 13);
    });

    test('bust scores 0', () {
      final h = RoundHand(nums: [n(1, 5)], status: PStatus.bust, bust: n(2, 5));
      expect(scoreOf(h).value, 0);
    });

    test('bust with Negative deducts the pre-bust total', () {
      final h = RoundHand(
        nums: [n(1, 5), n(2, 8), n(3, 10)],
        mods: [const GameCard(4, CardType.x2)],
        neg: true,
        status: PStatus.bust,
        bust: n(5, 8),
      );
      expect(scoreOf(h).value, -46);
    });
  });

  group('turns', () {
    test('first draw is mandatory, then draw or stay', () {
      final e = rigged([n(1, 3), n(2, 4), n(3, 5)]);
      expect(e.s.pending!.type, DType.draw);
      expect(e.apply(0, 'stay'), isFalse);
      expect(e.apply(0, 'draw'), isTrue);
      expect(e.apply(1, 'draw'), isTrue);
      expect(e.s.phase, 'play');
      expect(e.s.pending!.type, DType.turn);
      expect(e.s.pending!.player, 0);
    });

    test('duplicate busts the player', () {
      final e = rigged([n(1, 7), n(2, 2), n(3, 7)]);
      e.apply(0, 'draw');
      e.apply(1, 'draw');
      e.apply(0, 'draw');
      expect(e.s.players[0].hand.status, PStatus.bust);
    });

    test('Second Chance absorbs a duplicate', () {
      final e = rigged([n(1, 7), n(2, 2), const GameCard(3, CardType.sc), n(4, 9), n(5, 7)]);
      e.apply(0, 'draw'); // 7
      e.apply(1, 'draw'); // 2
      e.apply(0, 'draw'); // SC
      e.apply(1, 'draw'); // 9
      e.apply(0, 'draw'); // 7 again
      final h = e.s.players[0].hand;
      expect(h.status, PStatus.active);
      expect(e.s.evType, 'saved');
      expect(e.s.evValue, 7);
      expect(h.sc, 0);
      expect(h.nums.map((c) => c.v), [7]);
    });

    test('Freeze asks for a target and freezes them', () {
      final e = rigged([const GameCard(1, CardType.freeze), n(2, 4)]);
      e.apply(0, 'draw');
      expect(e.s.pending!.type, DType.target);
      expect(e.s.pending!.kind, 'freeze');
      e.apply(0, 'target', target: 1);
      expect(e.s.players[1].hand.status, PStatus.frozen);
    });

    test('Freeze skips players who stayed, and lands on the drawer when alone', () {
      final e = rigged([n(1, 3), n(2, 4), n(3, 5), n(4, 6), const GameCard(5, CardType.freeze)], players: 3);
      e.apply(0, 'draw');
      e.apply(1, 'draw');
      e.apply(2, 'draw');
      e.apply(0, 'stay');
      e.apply(1, 'draw'); // 6
      e.apply(2, 'stay');
      e.apply(1, 'draw'); // Freeze: only player 1 is still in
      expect(e.s.pending, isNull);
      expect(e.s.players[1].hand.status, PStatus.frozen);
      expect(e.s.players[0].hand.status, PStatus.stayed);
    });

    test('Freeze target list never includes a player who stayed', () {
      final e = rigged([n(1, 3), n(2, 4), n(3, 5), const GameCard(4, CardType.freeze)], players: 3);
      e.apply(0, 'draw');
      e.apply(1, 'draw');
      e.apply(2, 'draw');
      e.apply(0, 'stay');
      e.apply(1, 'draw'); // Freeze: players 1 and 2 are still in
      expect(e.s.pending!.kind, 'freeze');
      expect(e.s.pending!.candidates, [1, 2]);
    });

    test('Negative skips players who stayed, and lands on the drawer when alone', () {
      final e = rigged([n(1, 3), n(2, 4), n(3, 5), const GameCard(4, CardType.neg)], players: 2);
      e.apply(0, 'draw'); // 3
      e.apply(1, 'draw'); // 4
      e.apply(0, 'stay');
      e.apply(1, 'draw'); // 5
      e.apply(1, 'draw'); // Negative: only player 1 is still in
      // No target question: it went straight to the drawer, whose turn it is again.
      expect(e.s.pending!.type, DType.turn);
      expect(e.s.pending!.player, 1);
      expect(e.s.players[1].hand.neg, isTrue);
      expect(e.s.players[0].hand.neg, isFalse);
    });

    test('Flip 3 draws three cards for the target', () {
      final e = rigged([n(1, 1), const GameCard(2, CardType.flip3), n(3, 3), n(4, 4), n(5, 5)]);
      e.apply(0, 'draw'); // 1
      e.apply(1, 'draw'); // flip 3 -> choose
      e.apply(1, 'target', target: 0);
      expect(e.s.players[0].hand.nums.map((c) => c.v).toList(), [1, 3, 4, 5]);
    });

    test('Negative on a player who later busts deducts their total', () {
      final e = rigged([n(1, 10), const GameCard(2, CardType.neg), n(3, 10), n(4, 6)]);
      e.apply(0, 'draw'); // 10
      e.apply(1, 'draw'); // neg
      e.apply(1, 'target', target: 0);
      e.apply(0, 'draw'); // 10 again -> bust with negative
      expect(scoreOf(e.s.players[0].hand).value, -10);
    });
  });

  group('characters', () {
    GameState table(String chooser) => GameState(
          players: [
            Player(name: 'Bot', type: chooser),
            Player(name: 'Me', type: 'human', total: 20, hand: RoundHand(nums: [n(1, 9)])),
            Player(name: 'Top', type: 'sage', total: 150, hand: RoundHand(nums: [n(2, 5)])),
          ],
          target: 200,
          deck: buildDeck(Random(2)),
        );
    int pick(GameState s, String kind) {
      s.pending = Decision(DType.target, 0, kind: kind, candidates: [0, 1, 2], card: const GameCard(99, CardType.neg));
      return decideAi(s, Random(1)).target!;
    }

    test('Hex aims at the real player', () {
      expect(pick(table('hex'), 'neg'), 1);
      expect(pick(table('hex'), 'flip3'), 1);
    });

    test('Vex aims at the leader', () {
      expect(pick(table('vex'), 'neg'), 2);
      expect(pick(table('vex'), 'flip3'), 2);
    });

    test('Rocky freezes whoever is closest to winning', () {
      expect(pick(table('rocky'), 'freeze'), 2);
    });

    test('Rocky keeps drawing where Sage stops', () {
      GameState hand(String type) => GameState(
            players: [
              Player(name: 'A', type: type, hand: RoundHand(nums: [n(1, 12), n(2, 11), n(3, 10)], drawn: 3)),
              Player(name: 'B', type: 'sage'),
            ],
            target: 200,
            deck: buildDeck(Random(4)),
          )..pending = const Decision(DType.turn, 0);
      expect(decideAi(hand('rocky'), Random(1)).type, 'draw');
      expect(decideAi(hand('sage'), Random(1)).type, 'stay');
    });
  });

  test('state survives a JSON round trip', () {
    final e = Engine.newGame(
      [Player(name: 'A', type: 'human'), Player(name: 'B', type: 'sage')],
      250,
      rng: Random(5),
    );
    final copy = GameState.fromJson(jsonDecode(jsonEncode(e.s.toJson())));
    expect(jsonEncode(copy.toJson()), jsonEncode(e.s.toJson()));
  });

  test('full CPU games finish and never lose a card', () {
    for (var seed = 0; seed < 60; seed++) {
      final rng = Random(seed);
      final players = [
        for (var i = 0; i < 2 + seed % 7; i++)
          Player(name: 'C$i', type: i == 0 && seed.isEven ? 'human' : ['rocky', 'sage', 'vex', 'hex'][i % 4])
      ];
      final e = Engine.newGame(players, kTargets[seed % kTargets.length], rng: rng);
      var steps = 0;
      while (e.s.phase != 'gameOver') {
        expect(++steps, lessThan(20000), reason: 'seed $seed did not finish');
        if (e.s.phase == 'roundEnd') {
          e.nextRound();
          continue;
        }
        final m = decideAi(e.s, rng);
        expect(e.apply(e.s.pending!.player, m.type, target: m.target), isTrue);
        if (e.s.phase == 'deal' || e.s.phase == 'play') {
          expect(e.s.cardsInPlay(), kDeckSize, reason: 'seed $seed');
        }
      }
      expect(e.s.winner, isNotNull);
      expect(e.s.players[e.s.winner!].total, greaterThanOrEqualTo(e.s.target));
    }
  });
}
