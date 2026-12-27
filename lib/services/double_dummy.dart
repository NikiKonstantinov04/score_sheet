import 'dart:isolate';

import 'package:dds/dds.dart';

import '../models/models.dart';

/// Един от par договорите.
class ParContract {
  final Contract contract;
  final String side; // N, E, S, W, NS или EW
  final int difference; // надвзятки (+) или паднали (−)

  const ParContract(this.contract, this.side, this.difference);
}

/// Резултат от double dummy анализа на едно раздаване.
class DoubleDummy {
  final DdsResult _result;

  DoubleDummy(this._result);

  // DDS подрежда цветовете ♠, ♥, ♦, ♣, NT.
  static const _strains = [
    Suit.spade,
    Suit.heart,
    Suit.diamond,
    Suit.club,
    Suit.noTrump,
  ];

  // В par договорите редът е NT, ♠, ♥, ♦, ♣.
  static const _parDenoms = [
    Suit.noTrump,
    Suit.spade,
    Suit.heart,
    Suit.diamond,
    Suit.club,
  ];

  /// Взятките на [declarer] при най-добра игра на всички.
  int tricks(Direction declarer, Suit suit) =>
      _result.tricks[_strains.indexOf(suit) * 4 + declarer.index];

  /// От гледна точка на NS; 0 = всички пас.
  int get parScore => _result.parScore;

  List<ParContract> get parContracts => parScore == 0
      ? const []
      : [
          for (final c in _result.parContracts)
            ParContract(
              Contract(
                level: c.level,
                suit: _parDenoms[c.denom],
                doubled: c.undertricks > 0,
              ),
              const ['N', 'E', 'S', 'W', 'NS', 'EW'][c.seats],
              c.undertricks > 0 ? -c.undertricks : c.overtricks,
            ),
        ];
}

// Готовите анализи, за да не се смята един борд два пъти, докато приложението
// е отворено.
final _cache = <String, DoubleDummy>{};

/// Смята в отделен isolate, защото може да отнеме секунди.
Future<DoubleDummy> analyseDoubleDummy(Deal deal, Board board) async {
  final pbn = deal.toPbn();
  final dealer = board.dealer.index;
  final vulnerable = switch (board.zone) {
    Zones.none => 0,
    Zones.all => 1,
    Zones.ns => 2,
    Zones.ew => 3,
  };
  final key = '$pbn $dealer $vulnerable';
  return _cache[key] ??= DoubleDummy(await _run(pbn, dealer, vulnerable));
}

// Отделна функция, за да не се копира нищо излишно в isolate-а.
Future<DdsResult> _run(String pbn, int dealer, int vulnerable) =>
    Isolate.run(() => analyseDeal(pbn, dealer: dealer, vulnerable: vulnerable));

final _leadCache = <String, List<int>>{};

/// Взятките на декларанта след всяка атака, по [Deal.cardIndex];
/// null за карта, която не е в ръката на играча отляво на [declarer].
Future<List<int?>> analyseLead(Deal deal, Direction declarer, Suit suit) async {
  final pbn = deal.toPbn();
  final trump = DoubleDummy._strains.indexOf(suit);
  final first = Game.leaderFor(declarer).index;
  final leads = _leadCache['$pbn $trump $first'] ??= await _runLeads(
    pbn,
    trump,
    first,
  );
  final result = List<int?>.filled(52, null);
  for (final (card, tricks) in leads.indexed) {
    if (tricks < 0) continue;
    // DDS брои взятките на защитата и подрежда цветовете ♠, ♥, ♦, ♣.
    final index = Deal.cardIndex(DoubleDummy._strains[card ~/ 13], card % 13);
    result[index] = 13 - tricks;
  }
  return result;
}

Future<List<int>> _runLeads(String pbn, int trump, int first) =>
    Isolate.run(() => analyseLeads(pbn, trump: trump, first: first));
