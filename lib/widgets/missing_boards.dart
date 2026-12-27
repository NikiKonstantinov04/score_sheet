import '../scoring/scoring.dart';

/// Подредени номера на бордове, напр. `3, 7 и още 5`.
String boardListText(Iterable<int> boards, {int shown = 60}) {
  final sorted = boards.toList()..sort();
  final more = sorted.length - shown;
  return '${sorted.take(shown).join(', ')}${more > 0 ? ' и още $more' : ''}';
}

/// Бордовете, които не влизат в общия резултат, защото ги има само на едната
/// маса; null, ако няма такива.
String? missingBoardsText(TeamMatch match) {
  final lines = [
    for (final (number, missing) in [
      (1, match.missingOnTable1),
      (2, match.missingOnTable2),
    ])
      if (missing.isNotEmpty)
        'Липсват на маса $number: ${boardListText(missing, shown: 12)}',
  ];
  return lines.isEmpty ? null : lines.join('\n');
}
