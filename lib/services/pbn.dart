import 'dart:convert';

import '../models/models.dart';

/// Раздаванията и резултатите от PBN файл.
typedef PbnImport = ({
  Map<int, Deal> deals,

  /// Бордове с непълни или грешни карти или с невъзможен номер.
  Set<int> invalid,

  /// Бордове, които се срещат с различни карти; взето е първото раздаване.
  Set<int> repeated,

  /// Изиграните бордове по маса и номер: 1 е `Room "Open"`, 2 е `"Closed"`, а
  /// 0 е за файл с една маса. Само в маса 0 има HCP, но може и да липсва.
  Map<int, Map<int, Game>> results,

  /// Бордове с резултат, но с друга зона от тази по номера им – точките биха
  /// били грешни, затова резултатът не е взет.
  Set<int> otherZone,

  /// Бордове с няколко различни резултата на една маса; не е взет нито един.
  Set<int> ambiguous,
});

/// Чете картите и резултатите; останалото във файла се пропуска.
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
    if (deal == null && _unknownDeal.hasMatch(cards)) {
      // Само резултат, без карти – няма какво да се съобщава.
    } else if (deal == null) {
      invalid.add(board);
    } else if (deals.putIfAbsent(board, () => deal) != deal) {
      repeated.add(board);
    }
    board = null;
    cards = null;
  }
  // Ако бордът го има и с верни карти, не е пропуснат.
  invalid.removeAll(deals.keys);
  final results = _parseResults(text, deals);
  return (
    deals: deals,
    invalid: invalid,
    repeated: repeated,
    results: results.tables,
    otherZone: results.otherZone,
    ambiguous: results.ambiguous,
  );
}

/// Раздаване, в което не е дадена нито една ръка.
final _unknownDeal = RegExp(r'^\s*(?:[NESW]:)?[\s-]*$');

/// Един запис от файла: таговете и думите в двете секции.
class _Record {
  final tags = <String, String>{};
  final auction = <String>[];
  final play = <String>[];

  /// Стойността на тага, празна и при „неизвестно“.
  String operator [](String tag) {
    final value = tags[tag]?.trim() ?? '';
    return value == '?' ? '' : value;
  }
}

final _tag = RegExp(r'^\[\s*(\w+)\s*"([^"]*)"');
final _spaces = RegExp(r'\s+');

/// Разделя файла на записи: нов започва след празен ред или при повторен таг.
List<_Record> _readRecords(String text) {
  final records = <_Record>[];
  // Стойност „#“ е като в предишния запис, а „##…“ важи и за следващите.
  final last = <String, String>{};
  final header = <String, String>{};
  var record = _Record();
  List<String>? section;
  var inComment = false;

  void close() {
    if (record.tags.isEmpty) return;
    header.forEach((tag, value) => record.tags.putIfAbsent(tag, () => value));
    records.add(record);
    record = _Record();
    section = null;
  }

  /// Редът без коментарите `{…}` (може и на няколко реда) и `;…`.
  String withoutComments(String line) {
    if (!inComment && !line.contains('{') && !line.contains(';')) return line;
    final result = StringBuffer();
    var quoted = false;
    for (var i = 0; i < line.length; i++) {
      final char = line[i];
      if (inComment) {
        if (char == '}') inComment = false;
        continue;
      }
      if (char == '"') quoted = !quoted;
      if (!quoted && char == ';') break;
      if (!quoted && char == '{') {
        inComment = true;
        result.write(' ');
        continue;
      }
      result.write(char);
    }
    return result.toString();
  }

  for (final raw in const LineSplitter().convert(text)) {
    if (!inComment && raw.startsWith('%')) continue;
    if (!inComment && raw.trim().isEmpty) {
      close();
      continue;
    }
    final line = withoutComments(raw).trim();
    final tag = _tag.firstMatch(line);
    if (tag == null) {
      section?.addAll(line.split(_spaces).where((word) => word.isNotEmpty));
      continue;
    }
    final name = tag[1]!;
    if (name == 'Note') {
      section = null; // бележките са след анонсите или картите
      continue;
    }
    if (record.tags.containsKey(name)) close();
    var value = tag[2]!;
    if (value == '#') {
      value = last[name] ?? '';
    } else if (value.startsWith('##')) {
      header[name] = value = value.substring(2);
    } else if (header.containsKey(name)) {
      header[name] = value;
    }
    record.tags[name] = last[name] = value;
    section = switch (name) {
      'Auction' => record.auction,
      'Play' => record.play,
      _ => null,
    };
  }
  close();
  return records;
}

({Map<int, Map<int, Game>> tables, Set<int> otherZone, Set<int> ambiguous})
_parseResults(String text, Map<int, Deal> deals) {
  final tables = <int, Map<int, Game>>{};
  final otherZone = <int>{};
  final ambiguous = <int>{};
  for (final record in _readRecords(text)) {
    final number = int.tryParse(record['Board']);
    if (number == null || number < 1 || number > Board.maxNumber) continue;
    final table = switch (record['Room'].toLowerCase()) {
      'open' => 1,
      'closed' => 2,
      _ => 0,
    };
    final board = Board.auto(number);
    final deal = deals[number];
    // При повторен борд е взето първото раздаване; резултатът е за друго.
    if ((Deal.tryParse(record['Deal']) ?? deal) != deal) continue;
    final game = _readGame(record, board, deal, withHcp: table == 0);
    if (game == null) continue;
    final zone = switch (record['Vulnerable'].toLowerCase()) {
      'none' || 'love' || '-' => Zones.none,
      'ns' => Zones.ns,
      'ew' => Zones.ew,
      'all' || 'both' => Zones.all,
      _ => board.zone, // не е посочена
    };
    if (zone != board.zone) {
      otherZone.add(number);
      continue;
    }
    final games = tables[table] ??= {};
    final known = games.putIfAbsent(number, () => game);
    if (jsonEncode(known.toJson()) != jsonEncode(game.toJson())) {
      ambiguous.add(number);
    }
  }
  for (final games in tables.values) {
    games.removeWhere((number, _) => ambiguous.contains(number));
  }
  tables.removeWhere((_, games) => games.isEmpty);
  return (tables: tables, otherZone: otherZone, ambiguous: ambiguous);
}

final _contractPattern = RegExp(r'^([1-7])(NT?|[SHDC])(X{0,2})$');

Suit _suitOf(String text) => switch (text) {
  'C' => Suit.club,
  'D' => Suit.diamond,
  'H' => Suit.heart,
  'S' => Suit.spade,
  _ => Suit.noTrump,
};

/// Играта от записа; null, ако няма договор, декларант или взятки.
Game? _readGame(
  _Record record,
  Board board,
  Deal? deal, {
  required bool withHcp,
}) {
  int? hcp;
  if (withHcp) {
    final value = int.tryParse(record[_hcpTag]);
    hcp = value != null && value >= 0 && value <= 40 ? value : deal?.nsHcp;
  }

  final Game Function(List<Bid> bidding) build;
  final text = record['Contract'].replaceAll(_spaces, '').toUpperCase();
  if (text == 'PASS') {
    build = (bidding) =>
        Game.passedOut(board: board, hcp: hcp, bidding: bidding, deal: deal);
  } else {
    final match = _contractPattern.firstMatch(text);
    // „^“ е за разменени декларант и мор.
    final declarerText = record['Declarer'].toUpperCase();
    final declarerIndex = _letters.indexOf(declarerText.replaceFirst('^', ''));
    if (match == null || declarerIndex < 0) return null;
    // „+“ значи, че играта ще продължи и взятките са само дотук.
    if (record.play.contains('+')) return null;
    final declarer = Direction.values[declarerIndex];
    final tricks = _readTricks(record['Result'], declarer);
    if (tricks == null) return null;
    final contract = Contract(
      level: int.parse(match[1]!),
      suit: _suitOf(match[2]!),
      doubled: match[3] == 'X',
      redoubled: match[3] == 'XX',
    );
    final cards = declarerText.startsWith('^')
        ? _noCards
        : _readPlay(record, deal, contract, declarer);
    build = (bidding) => Game(
      board: board,
      contract: contract,
      declarer: declarer,
      tricksWon: tricks,
      hcp: hcp,
      bidding: bidding,
      deal: deal,
      lead: cards.lead,
      play: cards.play,
    );
  }
  final game = build(_readAuction(record, board));
  // Анонси за друг договор не се вземат.
  return _calls(game).isEmpty ? build(const []) : game;
}

/// Взятките на декларанта: `9`, `NS 9`, `EW 4` или `NS 9 EW 4`. „^“ отпред
/// значи, че играчите са се споразумели за друг брой от взетия.
int? _readTricks(String text, Direction declarer) {
  final value = text.replaceAll('^', '').trim().toUpperCase();
  var tricks = int.tryParse(value);
  if (tricks == null) {
    final side = Play.isNS(declarer) ? 'NS' : 'EW';
    for (final match in RegExp(r'(NS|EW)\s*(\d{1,2})').allMatches(value)) {
      final count = int.parse(match[2]!);
      tricks = match[1] == side ? count : tricks ?? 13 - count;
    }
  }
  return tricks == null || tricks < 0 || tricks > 13 ? null : tricks;
}

/// Анонсите от първия; празен списък, ако са непълни или невъзможни.
List<Bid> _readAuction(_Record record, Board board) {
  var seat = _letters.indexOf(record['Auction'].toUpperCase());
  if (seat < 0) return const [];
  final bids = <Bid>[];
  var highest = -1;

  bool finished() =>
      bids.length >= 4 && bids.sublist(bids.length - 3).every((b) => b.isPass);

  for (final word in record.auction) {
    if (word == '*') break;
    if (_isAnnotation(word)) continue;
    final call = word.toUpperCase().replaceFirst(RegExp(r'[!?]+$'), '');
    // Таблицата може да започва преди дилъра.
    if (call == '-' && bids.isEmpty) {
      seat++;
      continue;
    }
    if (finished()) return const [];
    if (call == 'AP') {
      while (!finished()) {
        bids.add(const Bid.pass());
      }
    } else if (call == 'PASS' || call == 'P') {
      bids.add(const Bid.pass());
    } else if (call == 'X') {
      bids.add(const Bid.double());
    } else if (call == 'XX') {
      bids.add(const Bid.redouble());
    } else {
      final match = _contractPattern.firstMatch(call);
      if (match == null || match[3]!.isNotEmpty) return const [];
      final level = int.parse(match[1]!);
      final suit = _suitOf(match[2]!);
      final height = level * 5 + suit.index;
      if (height <= highest) return const [];
      highest = height;
      bids.add(Bid.bid(level, suit));
    }
  }
  return seat % 4 == board.dealer.index ? bids : const [];
}

/// Бележка `=1=`, номер на оценка `$1` или отделна оценка `!?`.
bool _isAnnotation(String word) =>
    RegExp(r'^(?:=\d*=|\$\d+|[!?]+)$').hasMatch(word);

const ({int? lead, List<int> play}) _noCards = (lead: null, play: []);

/// Атаката и разиграването. Всеки ред е една взятка, а колоните са постоянни:
/// първата е на играча от тага, другите са по часовниковата стрелка.
({int? lead, List<int> play}) _readPlay(
  _Record record,
  Deal? deal,
  Contract contract,
  Direction declarer,
) {
  final first = _letters.indexOf(record['Play'].toUpperCase());
  if (first < 0) return _noCards;
  final cards = <int?>[];
  for (final word in record.play) {
    // „^“ е за нарушение (ренонс, атака не на ред); дотам картите са верни.
    if (word == '*' || word.startsWith('^') || cards.length == 52) break;
    if (_isAnnotation(word)) continue;
    if (word == '-') {
      cards.add(null);
      continue;
    }
    final match = RegExp(r'^([SHDC])([2-9TJQKA])[!?]*$')
        .firstMatch(word.toUpperCase());
    if (match == null) return _noCards;
    cards.add(
      Deal.cardIndex(_suitOf(match[1]!), Deal.ranks.indexOf(match[2]!)),
    );
  }

  final leader = Game.leaderFor(declarer);
  final lead = cards.elementAtOrNull((leader.index - first) % 4);
  if (lead == null || (deal != null && deal.owners[lead] != leader)) {
    return _noCards;
  }
  if (deal == null) return (lead: lead, play: const []);

  var state = Play(deal: deal, contract: contract, declarer: declarer);
  while (!state.isFinished) {
    final row = state.cards.length ~/ 4;
    final card = cards.elementAtOrNull(
      row * 4 + (state.turn.index - first) % 4,
    );
    if (card == null) break;
    if (!state.isLegal(card)) return (lead: lead, play: const []);
    state = state.play(card);
  }
  // Само атаката не е разиграване.
  return (lead: lead, play: state.cards.length > 1 ? state.cards : const []);
}

const _letters = ['N', 'E', 'S', 'W']; // по реда на Direction
const _suitLetters = ['C', 'D', 'H', 'S', 'NT']; // по реда на Suit

/// Собствен таг за HCP на NS в каре. Стандартът позволява такива и другите
/// програми ги пропускат; без него задължението се губи за борд без карти.
const _hcpTag = 'NSHCP';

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
    if (room == null && game.hcp != null) '[$_hcpTag "${game.hcp}"]',
    if (room != null) '[Room "$room"]',
    '[Score "NS ${game.nsScore}"]',
    if (calls.isNotEmpty) ...[
      '[Auction "$dealer"]',
      for (var i = 0; i < calls.length; i += 4) calls.skip(i).take(4).join(' '),
    ],
    // Секцията иска известни карти, а атаката да е в правилната ръка.
    if (playFitsResult(game)) ...[
      '[Play "${_letters[leader!.index]}"]',
      ..._playLines(game),
    ] else if (lead != null &&
        leader != null &&
        deal?.owners[lead] == leader) ...[
      '[Play "${_letters[leader.index]}"]',
      '${_suitLetters[lead ~/ 13]}${Deal.ranks[lead % 13]} - - -',
      '*',
    ],
    '',
  ];
}

Play _playOf(Game game) => Play(
  deal: game.deal!,
  contract: game.contract!,
  declarer: game.declarer!,
  cards: game.play,
);

/// Дали записаното разиграване може да е истинското: започва с атаката и може
/// да завърши със записаните взятки. Само такова влиза в PBN файла.
bool playFitsResult(Game game) {
  if (game.play.isEmpty) return false;
  if (game.lead != null && game.lead != game.play.first) return false;
  final play = _playOf(game);
  return game.tricksWon >= play.declarerTricks &&
      game.tricksWon <= play.declarerTricks + play.tricksLeft;
}

/// Взятките по редове; първата колона винаги е на първия атакуващ.
List<String> _playLines(Game game) {
  final end = _playOf(game);
  var state = Play(
    deal: end.deal,
    contract: end.contract,
    declarer: end.declarer,
  );
  final first = state.leader.index;
  final rows = <List<String>>[];
  for (final card in end.cards) {
    if (state.trick.isEmpty) rows.add(List.filled(4, '-'));
    rows.last[(state.turn.index - first) % 4] =
        '${_suitLetters[card ~/ 13]}${Deal.ranks[card % 13]}';
    state = state.play(card);
  }
  return [for (final row in rows) row.join(' '), if (!end.isFinished) '*'];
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
