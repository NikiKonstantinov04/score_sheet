import 'dart:convert';

import '../models/models.dart';

/// Маса, която се предава чрез QR код.
///
/// Кодът е къс текст, за да се сканира лесно и при много бордове:
/// `BS2;1;1:3NS9;2:4HXE10H24;3:P` – версия, маса и бордовете. Всеки борд е
/// номер, ниво, боя (C D H S N), контра (X, XX), декларант, взятки и H + HCP;
/// P е борд с четири паса. Анонсите и картите не се пренасят.
class QrPayload {
  final int tableNumber; // 1 или 2
  final Match match;

  QrPayload({required this.tableNumber, required this.match});

  static const _version = 'BS2';
  static const _suits = 'CDHSN'; // по реда на Suit
  static const _directions = 'NESW'; // по реда на Direction

  static final _gamePattern = RegExp(
    r'^(\d+):(?:P|([1-7])([CDHSN])(X{0,2})([NESW])(\d+))(?:H(\d+))?$',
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
        '${game.hcp == null ? '' : 'H${game.hcp}'}';
  }

  /// Връща null при чужд или повреден код.
  static QrPayload? decode(String text) {
    try {
      // Телефон със старата версия показва JSON.
      if (text.startsWith('{')) return _decodeJson(text);

      final parts = text.split(';');
      if (parts.length < 2 || parts.first != _version) return null;
      final match = Match();
      for (final part in parts.skip(2)) {
        match.addGame(_decodeGame(part));
      }
      return QrPayload(tableNumber: int.parse(parts[1]), match: match);
    } catch (_) {
      return null;
    }
  }

  static Game _decodeGame(String text) {
    final fields = _gamePattern.firstMatch(text)!;
    final board = Board.auto(int.parse(fields[1]!));
    final hcp = fields[7] == null ? null : int.parse(fields[7]!);
    if (fields[2] == null) return Game.passedOut(board: board, hcp: hcp);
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
    );
  }

  static QrPayload _decodeJson(String text) {
    final map = jsonDecode(text) as Map<String, dynamic>;
    return QrPayload(
      tableNumber: map['tableNumber'] as int,
      match: Match.fromJson(map['match'] as Map<String, dynamic>),
    );
  }
}
