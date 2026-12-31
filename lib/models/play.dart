import 'contract.dart';
import 'deal.dart';
import 'enums.dart';
import 'game.dart';

/// Моментно състояние на едно разиграване: картите са [Deal.cardIndex] по реда,
/// в който са играни. Обектът не се променя, всяка карта дава нов.
class Play {
  final Deal deal;
  final Contract contract;
  final Direction declarer;
  final List<int> cards;

  /// Кой държи всяка още неиграна карта; null за изиграните.
  final List<Direction?> remaining;

  /// Текущата взятка; празна, докато следващата не е започнала.
  final List<(Direction, int)> trick = [];

  /// Последната завършена взятка.
  List<(Direction, int)> lastTrick = const [];

  /// Кой е започнал текущата взятка и кой е на ход.
  Direction leader;
  Direction get turn => Direction.values[(leader.index + trick.length) % 4];

  int nsTricks = 0;
  int ewTricks = 0;

  Play({
    required this.deal,
    required this.contract,
    required this.declarer,
    List<int> cards = const [],
  }) : cards = List.unmodifiable(cards),
       remaining = List.of(deal.owners),
       leader = Game.leaderFor(declarer) {
    cards.forEach(_add);
  }

  /// Картите от запис, ако поредицата е възможна за това раздаване; иначе
  /// празен списък, за да не се губи бордът заради нея.
  static List<int> validCards(
    Object? cards, {
    required Deal? deal,
    required Contract contract,
    required Direction declarer,
  }) {
    if (deal == null || cards is! List || cards.length > 52) return const [];
    try {
      return Play(
        deal: deal,
        contract: contract,
        declarer: declarer,
        cards: cards.cast<int>(),
      ).cards;
    } catch (_) {
      return const [];
    }
  }

  /// Същото разиграване с още една карта.
  Play play(int card) => Play(
    deal: deal,
    contract: contract,
    declarer: declarer,
    cards: [...cards, card],
  );

  static bool isNS(Direction hand) =>
      hand == Direction.north || hand == Direction.south;

  bool get isFinished => nsTricks + ewTricks == 13;

  /// Дали на ход е страната на декларанта.
  bool get declarerSideToPlay => isNS(turn) == isNS(declarer);

  int get declarerTricks => isNS(declarer) ? nsTricks : ewTricks;

  /// Взятките до края, заедно с текущата.
  int get tricksLeft => 13 - nsTricks - ewTricks;

  /// Взятките на декларанта спрямо договора: 0 = точно изпълнен.
  int overContract(int declarerTricks) => declarerTricks - 6 - contract.level;

  /// Дали [card] може да се играе: от ръката на ход и по боята, ако я има.
  bool isLegal(int card) {
    if (isFinished || remaining[card] != turn) return false;
    if (trick.isEmpty) return true;
    final suit = trick.first.$2 ~/ 13;
    if (card ~/ 13 == suit) return true;
    return !remaining.skip(suit * 13).take(13).contains(turn);
  }

  /// Картите, които играчът на ход може да играе.
  List<int> get legalCards => [
    for (var card = 0; card < 52; card++)
      if (isLegal(card)) card,
  ];

  void _add(int card) {
    if (!isLegal(card)) {
      throw ArgumentError('${Deal.cardText(card)} не може да се играе.');
    }
    trick.add((turn, card));
    remaining[card] = null;
    if (trick.length < 4) return;

    var best = trick.first;
    for (final entry in trick.skip(1)) {
      final sameSuit = entry.$2 ~/ 13 == best.$2 ~/ 13;
      final trump = entry.$2 ~/ 13 == contract.suit.index;
      if (sameSuit ? entry.$2 > best.$2 : trump) best = entry;
    }
    isNS(best.$1) ? nsTricks++ : ewTricks++;
    leader = best.$1;
    lastTrick = List.of(trick);
    trick.clear();
  }
}
