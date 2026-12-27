import 'dart:math';

import 'package:dds/dds.dart';
import 'package:test/test.dart';

void main() {
  // Раздаванията и очакваните резултати са от examples/hands.cpp на DDS 2.9.0.
  test('раздаване 1: никой в зона, par 2♠ EW', () {
    final r = analyseDeal(
      'N:QJ6.K652.J85.T98 873.J97.AT764.Q4 K5.T83.KQ9.A7652 AT942.AQ4.32.KJ3',
      dealer: 0,
      vulnerable: 0,
    );
    expect(r.tricks, [
      5, 8, 5, 8, //
      6, 6, 6, 6,
      5, 7, 5, 7,
      7, 5, 7, 5,
      6, 6, 6, 6,
    ]);
    expect(r.parScore, -110);
    final c = r.parContracts.single;
    expect((c.undertricks, c.level, c.denom, c.seats), (0, 2, 1, 5));
  });

  test('раздаване 2: дилър E, NS в зона, par 4♠x EW −1', () {
    final r = analyseDeal(
      'E:QJT5432.T.6.QJ82 .J97543.K7532.94 87.A62.QJT4.AT75 AK96.KQ8.A98.K63',
      dealer: 1,
      vulnerable: 2,
    );
    expect(r.tricks, [
      4, 9, 4, 9, //
      10, 2, 10, 2,
      8, 3, 8, 3,
      6, 7, 6, 7,
      9, 3, 9, 3,
    ]);
    expect(r.parScore, 100);
    final c = r.parContracts.single;
    expect((c.undertricks, c.level, c.denom, c.seats), (1, 4, 1, 5));
  });

  test('раздаване 3: par 5♥x NS −2', () {
    final r = analyseDeal(
      'N:73.QJT.AQ54.T752 QT6.876.KJ9.AQ84 5.A95432.7632.K6 AKJ9842.K.T8.J93',
      dealer: 0,
      vulnerable: 0,
    );
    expect(r.tricks, [
      3, 10, 3, 10, //
      9, 4, 9, 4,
      8, 4, 8, 4,
      3, 9, 3, 9,
      4, 8, 4, 8,
    ]);
    expect(r.parScore, -300);
    final c = r.parContracts.single;
    expect((c.undertricks, c.level, c.denom, c.seats), (2, 5, 2, 4));
  });

  test('атака: най-добрата отговаря на таблицата', () {
    const hands = {
      'N:QJ6.K652.J85.T98 873.J97.AT764.Q4 K5.T83.KQ9.A7652 AT942.AQ4.32.KJ3',
      'N:73.QJT.AQ54.T752 QT6.876.KJ9.AQ84 5.A95432.7632.K6 AKJ9842.K.T8.J93',
    };
    for (final pbn in hands) {
      final table = analyseDeal(pbn, dealer: 0, vulnerable: 0).tricks;
      final cards = pbn.substring(2).split(' ');
      for (var trump = 0; trump < 5; trump++) {
        for (var declarer = 0; declarer < 4; declarer++) {
          final first = (declarer + 1) % 4;
          final leads = analyseCards(pbn, trump: trump, first: first);
          // Точно картите на играча, и поредните.
          final suits = cards[first].split('.');
          for (var card = 0; card < 52; card++) {
            final held = suits[card ~/ 13].contains('23456789TJQKA'[card % 13]);
            expect(leads[card] >= 0, held, reason: '$trump $first $card');
          }
          final best = leads.reduce((a, b) => a > b ? a : b);
          expect(13 - best, table[trump * 4 + declarer]);
        }
      }
    }
  });

  test('край на играта: съвпада с пълно изброяване', () {
    // Картите са [цвят * 13 + ранг], цветовете ♠♥♦♣, trump 4 = без коз.
    int winner(List<int> trick, int first, int trump) {
      var best = 0;
      for (var i = 1; i < 4; i++) {
        final sameSuit = trick[i] ~/ 13 == trick[best] ~/ 13;
        if (sameSuit ? trick[i] > trick[best] : trick[i] ~/ 13 == trump) {
          best = i;
        }
      }
      return (first + best) % 4;
    }

    List<int> legal(List<int> hand, List<int> trick) {
      if (trick.isEmpty) return hand;
      final follow = hand.where((c) => c ~/ 13 == trick[0] ~/ 13).toList();
      return follow.isEmpty ? hand : follow;
    }

    // Взятките на NS при най-добра игра.
    int solve(List<List<int>> hands, List<int> trick, int first, int trump) {
      if (trick.length == 4) {
        final next = winner(trick, first, trump);
        return (next.isEven ? 1 : 0) + solve(hands, [], next, trump);
      }
      final turn = (first + trick.length) % 4;
      if (hands[turn].isEmpty) return 0;
      final values = [
        for (final card in legal(hands[turn], trick))
          solve(
            [
              for (final (i, hand) in hands.indexed)
                i == turn ? hand.where((c) => c != card).toList() : hand,
            ],
            [...trick, card],
            first,
            trump,
          ),
      ];
      return values.reduce(turn.isEven ? max : min);
    }

    String pbn(List<List<int>> hands) =>
        'N:${hands.map((hand) => [for (var suit = 0; suit < 4; suit++) (hand.where((c) => c ~/ 13 == suit).toList()..sort((a, b) => b - a)).map((c) => '23456789TJQKA'[c % 13]).join()].join('.')).join(' ')}';

    final random = Random(7);
    for (var round = 0; round < 120; round++) {
      final size = 1 + round % 3; // карти в ръка
      final deck = List.generate(52, (i) => i)..shuffle(random);
      var hands = [
        for (var i = 0; i < 4; i++) deck.sublist(i * size, (i + 1) * size),
      ];
      final trump = random.nextInt(5);
      final first = random.nextInt(4);
      final trick = <int>[];
      for (var i = 0; i < round % 4; i++) {
        final turn = (first + i) % 4;
        final options = legal(hands[turn], trick);
        final card = options[random.nextInt(options.length)];
        hands = [
          for (final (j, hand) in hands.indexed)
            j == turn ? hand.where((c) => c != card).toList() : hand,
        ];
        trick.add(card);
      }

      final turn = (first + trick.length) % 4;
      final result = analyseCards(
        pbn(hands),
        trump: trump,
        first: first,
        trick: trick,
      );
      final options = legal(hands[turn], trick);
      for (var card = 0; card < 52; card++) {
        final reason = '${pbn(hands)} коз $trump, $first, $trick, $card';
        if (!options.contains(card)) {
          expect(result[card], -1, reason: reason);
          continue;
        }
        final ns = solve(
          [
            for (final (i, hand) in hands.indexed)
              i == turn ? hand.where((c) => c != card).toList() : hand,
          ],
          [...trick, card],
          first,
          trump,
        );
        expect(result[card], turn.isEven ? ns : size - ns, reason: reason);
      }
    }
  });

  test('невалидно раздаване хвърля грешка', () {
    expect(() => analyseDeal('X', dealer: 0, vulnerable: 0), throwsStateError);
    expect(() => analyseCards('X', trump: 0, first: 0), throwsStateError);
  });
}
