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
          final leads = analyseLeads(pbn, trump: trump, first: first);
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

  test('невалидно раздаване хвърля грешка', () {
    expect(() => analyseDeal('X', dealer: 0, vulnerable: 0), throwsStateError);
    expect(() => analyseLeads('X', trump: 0, first: 0), throwsStateError);
  });
}
