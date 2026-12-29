import 'package:flutter/material.dart';

import '../models/models.dart';
import '../scoring/scoring.dart';
import '../services/double_dummy.dart';
import 'board_picker.dart';
import 'contract_text.dart';
import 'deal_diagram.dart';
import 'game_colors.dart';

/// Един изигран борд с известни карти.
class AnalysedGame {
  final Game game;
  final Deal deal;
  final int? table; // 1 или 2 при отборно, null в каре

  const AnalysedGame(this.game, this.deal, {this.table});

  /// IMP спрямо par за NS в каре и за отбор A в отборно
  /// (отбор A е NS на маса 1 и EW на маса 2).
  int impsVsPar(int parScore) {
    final difference = game.nsScore - parScore;
    return scoreToImps(table == 2 ? -difference : difference);
  }
}

/// Изиграните бордове с известни карти по ред: [matches] е мачът в каре или
/// двете маси при отборно.
List<AnalysedGame> analysedGames(List<Match> matches) {
  final games = [
    for (final (index, match) in matches.indexed)
      for (final game in match.games)
        if (matches
                .map((m) => m.dealFor(game.board.number))
                .nonNulls
                .firstOrNull
            case final deal?)
          AnalysedGame(
            game,
            deal,
            table: matches.length > 1 ? index + 1 : null,
          ),
  ];
  // Двете маси на един борд са една до друга.
  games.sort((a, b) {
    final byBoard = a.game.board.number.compareTo(b.game.board.number);
    return byBoard != 0 ? byBoard : (a.table ?? 0).compareTo(b.table ?? 0);
  });
  return games;
}

/// Диаграма на избрания борд и сравнение на всички с най-добрата игра
/// (double dummy).
class MatchAnalysis extends StatefulWidget {
  final List<AnalysedGame> games;

  /// Отваря разиграването на играта; без него няма бутон „Разиграй“.
  final void Function(AnalysedGame game)? onPlay;

  const MatchAnalysis({super.key, required this.games, this.onPlay});

  @override
  State<MatchAnalysis> createState() => _MatchAnalysisState();
}

class _MatchAnalysisState extends State<MatchAnalysis>
    with AutomaticKeepAliveClientMixin {
  // При скролване избраният борд се помни.
  @override
  bool get wantKeepAlive => true;

  final _diagramKey = GlobalKey();

  // По номер на борд; null = анализът не е успял.
  final _results = <int, DoubleDummy?>{};

  /// Бордовете по ред; картите на един борд са едни и същи за двете маси.
  late final _boards = {for (final g in widget.games) g.game.board.number: g};
  late final _numbers = _boards.keys.toList();
  late int _selected = _numbers.first;

  @override
  void initState() {
    super.initState();
    _analyse();
  }

  /// Борд по борд, за да се появяват резултатите постепенно; избраният е
  /// с предимство.
  Future<void> _analyse() async {
    while (_results.length < _numbers.length) {
      final number = _results.containsKey(_selected)
          ? _numbers.firstWhere((n) => !_results.containsKey(n))
          : _selected;
      final entry = _boards[number]!;
      final board = entry.game.board;
      DoubleDummy? result;
      try {
        result = await analyseDoubleDummy(entry.deal, board);
      } catch (_) {
        // Показва се като „--“, останалите бордове продължават.
      }
      if (!mounted) return;
      setState(() => _results[board.number] = result);
    }
  }

  /// От таблицата диаграмата може да не се вижда, затова екранът се връща.
  void _selectFromTable(int number) {
    setState(() => _selected = number);
    Scrollable.ensureVisible(
      _diagramKey.currentContext!,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final theme = Theme.of(context);
    final team = widget.games.any((g) => g.table != null);
    const bold = TextStyle(fontWeight: FontWeight.bold);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _results.length < _numbers.length
              ? 'Изчислени ${_results.length} от ${_numbers.length} борда…'
              : 'Сравнение с най-добрата игра на всички (par)',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        _buildDiagram(theme),
        const SizedBox(height: 12),
        Card(
          elevation: 0,
          color: theme.colorScheme.surfaceContainerLowest,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: theme.colorScheme.outlineVariant),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: constraints.maxWidth),
                child: DataTable(
                  showCheckboxColumn: false,
                  headingRowHeight: 48,
                  dataRowMaxHeight: 52,
                  horizontalMargin: 12,
                  columnSpacing: 12,
                  headingRowColor: WidgetStatePropertyAll(
                    theme.colorScheme.surfaceContainerHighest.withValues(
                      alpha: 0.6,
                    ),
                  ),
                  columns: [
                    const DataColumn(label: Text('Борд', style: bold)),
                    if (team)
                      const DataColumn(label: Text('Маса', style: bold)),
                    const DataColumn(label: Text('Договор', style: bold)),
                    DataColumn(
                      label: Text(team ? 'IMP (A)' : 'IMP (NS)', style: bold),
                      tooltip: 'Спечелено или загубено спрямо par',
                      numeric: true,
                    ),
                    const DataColumn(
                      label: Text('Взятки', style: bold),
                      tooltip: 'Взети спрямо възможните за декларанта',
                      numeric: true,
                    ),
                    const DataColumn(
                      label: Text('Par (NS)', style: bold),
                      numeric: true,
                    ),
                  ],
                  rows: [
                    for (final entry in widget.games) _buildRow(entry, team),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Номерата на бордовете, „Предишен“ и „Следващ“ и диаграмата на избрания.
  Widget _buildDiagram(ThemeData theme) {
    final colors = theme.colorScheme;

    return Card(
      key: _diagramKey,
      elevation: 0,
      color: colors.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        child: Column(
          spacing: 12,
          children: [
            if (_numbers.length > 1)
              BoardPicker(
                numbers: _numbers,
                selected: _selected,
                onSelected: (number) => setState(() => _selected = number),
              ),
            DealDiagram(
              deal: _boards[_selected]!.deal,
              board: _boards[_selected]!.game.board,
              result: _results[_selected],
              failed:
                  _results.containsKey(_selected) &&
                  _results[_selected] == null,
              games: [
                for (final g in widget.games)
                  if (g.game.board.number == _selected) g.game,
              ],
            ),
            if (widget.onPlay case final onPlay?)
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  for (final g in widget.games)
                    if (g.game.board.number == _selected && !g.game.isPassedOut)
                      OutlinedButton(
                        onPressed: () => onPlay(g),
                        child: Text(
                          g.table == null
                              ? 'Разиграй'
                              : 'Разиграй (маса ${g.table})',
                        ),
                      ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  DataRow _buildRow(AnalysedGame entry, bool team) {
    const bold = TextStyle(fontWeight: FontWeight.bold);
    final game = entry.game;
    final number = game.board.number;
    final result = _results[number];
    final pending = Text(_results.containsKey(number) ? '--' : '…');

    Widget signed(int value) => Text(
      signedText(value),
      style: bold.copyWith(color: signColor(context, value)),
    );

    return DataRow(
      selected: number == _selected,
      onSelectChanged: (_) => _selectFromTable(number),
      cells: [
        DataCell(Text('$number', style: bold)),
        if (team) DataCell(Text('${entry.table}')),
        DataCell(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ContractText(game.contract),
              if (!game.isPassedOut)
                Text(
                  ' ${const ['N', 'E', 'S', 'W'][game.declarer!.index]}',
                  style: bold,
                ),
            ],
          ),
        ),
        DataCell(
          result == null ? pending : signed(entry.impsVsPar(result.parScore)),
        ),
        DataCell(
          game.isPassedOut
              ? const Text('–')
              : result == null
              ? pending
              : _buildTricks(game, result),
        ),
        DataCell(result == null ? pending : Text(signedText(result.parScore))),
      ],
    );
  }

  Widget _buildTricks(Game game, DoubleDummy result) {
    final possible = result.tricks(game.declarer!, game.contract!.suit);
    final difference = game.tricksWon - possible;
    return Text.rich(
      TextSpan(
        text: '${game.tricksWon} / $possible',
        children: [
          if (difference != 0)
            TextSpan(
              text: ' (${signedText(difference)})',
              style: TextStyle(
                color: signColor(context, difference),
                fontWeight: FontWeight.bold,
              ),
            ),
        ],
      ),
    );
  }
}
