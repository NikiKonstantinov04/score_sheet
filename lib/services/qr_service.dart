import 'dart:convert';

import '../models/models.dart';

/// Маса или каре, които се предават чрез QR код.
///
/// Кодът е къс текст, за да се сканира лесно и при много бордове:
/// `BS2;1;1:3NS9;2:4HXE10H24;3:P` – версия, маса и бордовете. Маса 0 е каре;
/// версиите без обмен в каре не я приемат. Всеки борд е
/// номер, ниво, боя (C D H S N), контра (X, XX), декларант, взятки, H + HCP и
/// L + атаката (`LHT` е ♥10); P е борд с четири паса. Анонсите и картите не се
/// пренасят. Версиите без атака не четат код, в който има поне една.
class QrPayload {
  final int tableNumber; // 1 или 2, а 0 е каре
  final Match match;

  QrPayload({required this.tableNumber, required this.match});

  bool get isKare => tableNumber == 0;

  static const _version = 'BS2';
  static const _suits = 'CDHSN'; // по реда на Suit
  static const _directions = 'NESW'; // по реда на Direction

  static final _gamePattern = RegExp(
    r'^(\d+):(?:P|([1-7])([CDHSN])(X{0,2})([NESW])(\d+))(?:H(\d+))?'
    r'(?:L([CDHS])([2-9TJQKA]))?$',
  );

  String encode() => [
    _version,
    tableNumber,
    for (final game in match.games) _encodeGame(game),
  ].join(';');

  static String _encodeGame(Game game) {
    final contract = game.contract;
    final result = contract == null
        ? 'P'
        : '${contract.level}${_suits[contract.suit.index]}'
              '${contract.redoubled
                  ? 'XX'
                  : contract.doubled
                  ? 'X'
                  : ''}'
              '${_directions[game.declarer!.index]}${game.tricksWon}';
    return '${game.board.number}:$result'
        '${game.hcp == null ? '' : 'H${game.hcp}'}'
        '${switch (game.lead) {
          null => '',
          final lead => 'L${_suits[lead ~/ 13]}${Deal.ranks[lead % 13]}',
        }}';
  }

  /// Връща null при чужд или повреден код и при невъзможни стойности.
  static QrPayload? decode(String text) {
    try {
      // Телефон със старата версия показва JSON.
      final payload = text.startsWith('{')
          ? _decodeJson(text)
          : _decodeText(text);
      return payload._isValid ? payload : null;
    } catch (_) {
      return null;
    }
  }

  bool get _isValid =>
      tableNumber >= 0 &&
      tableNumber <= 2 &&
      match.games.isNotEmpty &&
      match.games.every((game) {
        final hcp = game.hcp ?? 0;
        return game.board.number <= Board.maxNumber && hcp >= 0 && hcp <= 40;
      });

  static QrPayload _decodeText(String text) {
    final parts = text.split(';');
    if (parts.first != _version) throw const FormatException();
    final match = Match();
    for (final part in parts.skip(2)) {
      match.addGame(_decodeGame(part));
    }
    return QrPayload(tableNumber: int.parse(parts[1]), match: match);
  }

  static Game _decodeGame(String text) {
    final fields = _gamePattern.firstMatch(text)!;
    final board = Board.auto(int.parse(fields[1]!));
    final hcp = fields[7] == null ? null : int.parse(fields[7]!);
    if (fields[2] == null) {
      if (fields[8] != null) throw const FormatException(); // пас с атака
      return Game.passedOut(board: board, hcp: hcp);
    }
    return Game(
      board: board,
      contract: Contract(
        level: int.parse(fields[2]!),
        suit: Suit.values[_suits.indexOf(fields[3]!)],
        doubled: fields[4] == 'X',
        redoubled: fields[4] == 'XX',
      ),
      declarer: Direction.values[_directions.indexOf(fields[5]!)],
      tricksWon: int.parse(fields[6]!),
      hcp: hcp,
      lead: fields[8] == null
          ? null
          : Deal.cardIndex(
              Suit.values[_suits.indexOf(fields[8]!)],
              Deal.ranks.indexOf(fields[9]!),
            ),
    );
  }

  static QrPayload _decodeJson(String text) {
    final map = jsonDecode(text) as Map<String, dynamic>;
    // Старата версия не праща карти и анонси; ако ги има, кодът е променян.
    final match = map['match'] as Map<String, dynamic>..remove('deals');
    for (final game in match['games'] as List) {
      (game as Map<String, dynamic>)
        ..remove('deal')
        ..remove('bidding')
        ..remove('note')
        ..remove('discuss');
    }
    return QrPayload(
      tableNumber: map['tableNumber'] as int,
      match: Match.fromJson(match),
    );
  }
}
