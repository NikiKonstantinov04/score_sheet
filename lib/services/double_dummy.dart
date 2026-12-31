import 'dart:isolate';
import 'dart:math';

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

// По взятките на DDS за всяка карта, докато приложението е отворено.
final _cardCache = <String, List<int>>{};

/// Взятките на декларанта в края след всяка позволена карта, ако после всички
/// играят най-добре, по [Deal.cardIndex]; null за карта, която не може да се
/// играе.
Future<List<int?>> analysePlay(Play play) async {
  final pbn = Deal.pbnOf(play.remaining);
  final trump = DoubleDummy._strains.indexOf(play.contract.suit);
  final first = play.leader.index;
  // DDS подрежда цветовете ♠, ♥, ♦, ♣.
  int swapSuit(int card) =>
      DoubleDummy._strains.indexOf(Suit.values[card ~/ 13]) * 13 + card % 13;
  final trick = [for (final (_, card) in play.trick) swapSuit(card)];
  final tricks = _cardCache['$pbn $trump $first $trick'] ??= await _runCards(
    pbn,
    trump,
    first,
    trick,
  );
  return [
    for (var card = 0; card < 52; card++)
      switch (tricks[swapSuit(card)]) {
        < 0 => null,
        final own when play.declarerSideToPlay => play.declarerTricks + own,
        final own => play.declarerTricks + play.tricksLeft - own,
      },
  ];
}

/// Колко взятки губи с [card] страната на ход; [tricks] са от [analysePlay] за
/// същото [play]. Връща null за карта, която не може да се играе.
int? givenTricks(Play play, List<int?> tricks, int card) {
  final value = tricks[card];
  if (value == null) return null;
  final all = tricks.nonNulls;
  return play.declarerSideToPlay
      ? all.reduce(max) - value
      : value - all.reduce(min);
}

/// Карта от записано разиграване, която подарява взятки.
class PlayMistake {
  final int index; // мястото ѝ в разиграването
  final Direction hand;
  final int card;
  final int given;

  const PlayMistake(this.index, this.hand, this.card, this.given);

  int get trick => index ~/ 4 + 1;
}

/// Грешката в карта [index] от записаното разиграване на [end]; null, ако тя
/// не подарява нищо.
Future<PlayMistake?> mistakeAt(Play end, int index) async {
  final play = Play(
    deal: end.deal,
    contract: end.contract,
    declarer: end.declarer,
    cards: end.cards.sublist(0, index),
  );
  // Единствената възможна карта не е грешка и не иска анализ.
  if (play.legalCards.length == 1) return null;
  final card = end.cards[index];
  final given = givenTricks(play, await analysePlay(play), card)!;
  return given == 0 ? null : PlayMistake(index, play.turn, card, given);
}

Future<List<int>> _runCards(
  String pbn,
  int trump,
  int first,
  List<int> trick,
) => Isolate.run(
  () => analyseCards(pbn, trump: trump, first: first, trick: trick),
);
