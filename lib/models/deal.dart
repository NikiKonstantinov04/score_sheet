import 'enums.dart';

/// Пълно разпределение на 52-те карти. Пази се като PBN текст.
class Deal {
  /// Рангове от двойка до асо (T = 10).
  static const ranks = '23456789TJQKA';

  /// Кой държи всяка карта: индекс = [cardIndex].
  final List<Direction> owners;

  Deal(List<Direction> owners) : owners = List.unmodifiable(owners) {
    if (owners.length != 52 ||
        Direction.values.any((d) => owners.where((o) => o == d).length != 13)) {
      throw ArgumentError('Всяка ръка трябва да има точно 13 карти.');
    }
  }

  /// [rank] – позиция в [ranks], 0 = двойка, 12 = асо.
  static int cardIndex(Suit suit, int rank) => suit.index * 13 + rank;

  /// Картата с индекс [cardIndex] като текст, напр. `♥10`.
  static String cardText(int card) {
    final rank = ranks[card % 13];
    return '${Suit.values[card ~/ 13].symbol}${rank == 'T' ? '10' : rank}';
  }

  static const _suits = [Suit.spade, Suit.heart, Suit.diamond, Suit.club];

  /// Картите на [hand] в [suit] от най-високата, напр. `AJT32`.
  String holding(Direction hand, Suit suit) => holdingOf(owners, hand, suit);

  /// Като [holding], но и за незавършено раздаване или по време на игра.
  static String holdingOf(List<Direction?> owners, Direction hand, Suit suit) =>
      [
        for (var rank = 12; rank >= 0; rank--)
          if (owners[cardIndex(suit, rank)] == hand) ranks[rank],
      ].join();

  /// Напр. `N:QJ6.K652.J85.T98 873… K5… AT942…` – ръцете са N, E, S, W.
  String toPbn() => pbnOf(owners);

  static String pbnOf(List<Direction?> owners) {
    return 'N:${Direction.values.map((hand) => _suits.map((s) => holdingOf(owners, hand, s)).join('.')).join(' ')}';
  }

  /// Оньорните точки (A=4, K=3, Q=2, J=1) на [hand].
  int hcp(Direction hand) {
    var points = 0;
    for (var card = 0; card < 52; card++) {
      final rank = card % 13;
      if (owners[card] == hand && rank > 8) points += rank - 8;
    }
    return points;
  }

  int get nsHcp => hcp(Direction.north) + hcp(Direction.south);

  /// Чете PBN; първата ръка може да е всяка от четирите. Връща null при липсващо
  /// или повредено разпределение, за да не се губи целият мач заради него.
  static Deal? tryParse(Object? pbn) {
    if (pbn is! String) return null;
    final match = RegExp(r'^\s*([NESW]):(.*)$').firstMatch(pbn);
    if (match == null) return null;
    final first = 'NESW'.indexOf(match[1]!);
    final hands = match[2]!.trim().split(RegExp(r'\s+'));
    if (hands.length != 4) return null;

    final owners = List<Direction?>.filled(52, null);
    for (var i = 0; i < 4; i++) {
      final hand = Direction.values[(first + i) % 4];
      final suits = hands[i].split('.');
      if (suits.length != 4) return null;
      for (var s = 0; s < 4; s++) {
        for (final char in suits[s].split('')) {
          final rank = ranks.indexOf(char);
          if (rank < 0) return null;
          final card = cardIndex(_suits[s], rank);
          if (owners[card] != null) return null;
          owners[card] = hand;
        }
      }
    }
    if (owners.contains(null)) return null;
    try {
      return Deal(owners.cast<Direction>());
    } on ArgumentError {
      return null;
    }
  }

  @override
  bool operator ==(Object other) => other is Deal && other.toPbn() == toPbn();

  @override
  int get hashCode => toPbn().hashCode;
}
