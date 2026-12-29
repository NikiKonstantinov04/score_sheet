import 'package:flutter/material.dart';

import '../models/models.dart';
import '../scoring/scoring.dart';
import '../services/double_dummy.dart';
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

  static String _signed(int value) => value > 0 ? '+$value' : '$value';

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final theme = Theme.of(context);
    final team = widget.games.any((g) => g.table != null);
    const bold = TextStyle(fontWeight: FontWeight.bold);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              Icons.insights_outlined,
              size: 20,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: 8),
            Text(
              'Анализ на мача',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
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
    final index = _numbers.indexOf(_selected);

    Widget numberButton(int number) {
      final selected = number == _selected;
      return Semantics(
        button: true,
        selected: selected,
        label: 'Борд $number',
        excludeSemantics: true,
        onTap: () => setState(() => _selected = number),
        child: Material(
          key: ValueKey('board_$number'),
          color: selected ? colors.primary : colors.surfaceContainerLowest,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: BorderSide(
              color: selected ? colors.primary : colors.outlineVariant,
            ),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => setState(() => _selected = number),
            child: SizedBox.square(
              dimension: 40,
              child: Center(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '$number',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: selected ? colors.onPrimary : colors.onSurface,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    VoidCallback? step(int delta) {
      final next = index + delta;
      return next < 0 || next >= _numbers.length
          ? null
          : () => setState(() => _selected = _numbers[next]);
    }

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
            if (_numbers.length > 1) ...[
              Wrap(
                spacing: 4,
                runSpacing: 4,
                alignment: WrapAlignment.center,
                children: [for (final n in _numbers) numberButton(n)],
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420),
                child: Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: step(-1),
                        icon: const Icon(Icons.chevron_left),
                        label: const Text('Предишен'),
                      ),
                    ),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: step(1),
                        icon: const Icon(Icons.chevron_right),
                        iconAlignment: IconAlignment.end,
                        label: const Text('Следващ'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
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
      _signed(value),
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
        DataCell(result == null ? pending : Text(_signed(result.parScore))),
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
              text: ' (${_signed(difference)})',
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
