import '../models/models.dart';

/// Раздаванията от PBN файл.
typedef PbnImport = ({
  Map<int, Deal> deals,

  /// Бордове с непълни или грешни карти или с невъзможен номер.
  Set<int> invalid,

  /// Бордове, които се срещат с различни карти; взето е първото раздаване.
  Set<int> repeated,
});

/// Чете номерата на бордовете и картите; останалото във файла се пропуска.
PbnImport parsePbn(String text) {
  final deals = <int, Deal>{};
  final invalid = <int>{};
  final repeated = <int>{};

  int? board;
  String? cards;
  // Не \s в началото: то минава и през редовете, а при много празни редове
  // търсенето става квадратично и приложението спира.
  final tags = RegExp(r'^[ \t]*\[(Board|Deal)\s+"([^"]*)"', multiLine: true);
  for (final tag in tags.allMatches(text)) {
    if (tag[1] == 'Board') {
      board = int.tryParse(tag[2]!.trim());
    } else {
      cards = tag[2];
    }
    // Редът на двата реда не е гарантиран, затова чакаме и двата.
    if (board == null || cards == null) continue;
    final deal = board < 1 || board > Board.maxNumber
        ? null
        : Deal.tryParse(cards);
    if (deal == null) {
      invalid.add(board);
    } else if (deals.putIfAbsent(board, () => deal) != deal) {
      repeated.add(board);
    }
    board = null;
    cards = null;
  }
  // Ако бордът го има и с верни карти, не е пропуснат.
  invalid.removeAll(deals.keys);
  return (deals: deals, invalid: invalid, repeated: repeated);
}

const _letters = ['N', 'E', 'S', 'W']; // по реда на Direction
const _suitLetters = ['C', 'D', 'H', 'S', 'NT']; // по реда на Suit

/// Изиграните бордове като PBN 2.1. [tables] е една маса в каре и две при
/// отборно (маса 1 е Open, маса 2 е Closed).
///
/// Стандартът позволява само Latin-1, затова името на мача, което обикновено е
/// на кирилица, не е вътре.
String buildPbn(List<Match> tables) {
  final numbers = {
    for (final table in tables)
      for (final game in table.games) game.board.number,
  }.toList()..sort();
  return [
    '% PBN 2.1',
    for (final number in numbers)
      for (final (index, table) in tables.indexed)
        if (table.getGameByBoardNumber(number) case final game?)
          ..._gameLines(
            game,
            // Картите на двете маси са едни и същи.
            deal: tables.map((t) => t.dealFor(number)).nonNulls.firstOrNull,
            room: tables.length == 1 ? null : const ['Open', 'Closed'][index],
          ),
  ].map((line) => '$line\r\n').join();
}

List<String> _gameLines(Game game, {Deal? deal, String? room}) {
  final contract = game.contract;
  final leader = game.isPassedOut ? null : Game.leaderFor(game.declarer!);
  final lead = game.lead;
  final dealer = _letters[game.board.dealer.index];
  final calls = _calls(game);
  return [
    '[Event "Bridge Scorer"]',
    '[Site "?"]',
    '[Date "?"]',
    '[Board "${game.board.number}"]',
    for (final side in const ['West', 'North', 'East', 'South']) '[$side "?"]',
    '[Dealer "$dealer"]',
    '[Vulnerable "${switch (game.board.zone) {
      Zones.none => 'None',
      Zones.ns => 'NS',
      Zones.ew => 'EW',
      Zones.all => 'All',
    }}"]',
    // „-“ е ръка с неизвестни карти.
    '[Deal "${deal?.toPbn() ?? 'N:- - - -'}"]',
    // Задълженията в каре ги няма сред системите на PBN.
    '[Scoring "${room == null ? '?' : 'IMP'}"]',
    '[Declarer "${contract == null ? '' : _letters[game.declarer!.index]}"]',
    '[Contract "${contract == null ? 'Pass' : _contractText(contract)}"]',
    '[Result "${contract == null ? '' : game.tricksWon}"]',
    if (room != null) '[Room "$room"]',
    '[Score "NS ${game.nsScore}"]',
    if (calls.isNotEmpty) ...[
      '[Auction "$dealer"]',
      for (var i = 0; i < calls.length; i += 4) calls.skip(i).take(4).join(' '),
    ],
    // Секцията иска известни карти, а атаката да е в правилната ръка.
    if (lead != null && leader != null && deal?.owners[lead] == leader) ...[
      '[Play "${_letters[leader.index]}"]',
      '${_suitLetters[lead ~/ 13]}${Deal.ranks[lead % 13]} - - -',
      '*',
    ],
    '',
  ];
}

String _contractText(Contract contract) =>
    '${contract.level}${_suitLetters[contract.suit.index]}'
    '${contract.redoubled
        ? 'XX'
        : contract.doubled
        ? 'X'
        : ''}';

/// Анонсите, ако са завършени и водят до записания договор.
List<String> _calls(Game game) {
  final bids = game.bidding;
  final contract = game.contract;
  if (contract == null) {
    if (bids.length != 4 || !bids.every((bid) => bid.isPass)) return const [];
  } else {
    final result = analyzeBidding(bids, game.board.dealer);
    if (result.contract == null ||
        _contractText(result.contract!) != _contractText(contract) ||
        result.declarer != game.declarer) {
      return const [];
    }
  }
  return [
    for (final bid in bids)
      switch (bid.type) {
        BidType.pass => 'Pass',
        BidType.double => 'X',
        BidType.redouble => 'XX',
        BidType.bid => '${bid.level}${_suitLetters[bid.suit!.index]}',
      },
  ];
}
