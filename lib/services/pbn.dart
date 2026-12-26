import '../models/board.dart';
import '../models/deal.dart';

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
