import 'package:flutter/material.dart';

import '../models/models.dart';
import '../scoring/breakdown.dart';
import '../scoring/scoring.dart';
import '../services/double_dummy.dart';
import 'board_picker.dart';
import 'contract_text.dart';
import 'deal_diagram.dart';
import 'game_colors.dart';
import 'missing_boards.dart';
import 'play_mistakes.dart';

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

  /// Записаната атака или първата карта от разиграването.
  int? get lead => game.lead ?? game.play.firstOrNull;

  /// Разликата от [impsVsPar] по части. [leadTricks] са взятките на декларанта
  /// след атаката; null, ако тя не е известна.
  ImpBreakdown breakdown(DoubleDummy result, int? leadTricks) {
    final contract = game.contract;
    final forNS = ImpBreakdown.of(
      par: result.parScore,
      possible: contract == null
          ? 0
          : nsScoreWith(game, result.tricks(game.declarer!, contract.suit)),
      afterLead: leadTricks == null ? null : nsScoreWith(game, leadTricks),
      actual: game.nsScore,
    );
    return table == 2 ? -forNS : forNS;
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
  /// С [position] се вижда ходът след толкова изиграни карти.
  final void Function(AnalysedGame game, {int? position})? onPlay;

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

  /// Взятките на декларанта след атаката; null = няма известна атака или
  /// анализът не е успял. Докато се смята, играта я няма тук.
  final _leads = <(int, int?), int?>{};

  static (int, int?) _key(AnalysedGame g) => (g.game.board.number, g.table);

  /// Бордовете по ред; картите на един борд са едни и същи за двете маси.
  /// Бордовете не се сменят, но разиграването им може.
  Map<int, AnalysedGame> get _boards => {
    for (final g in widget.games) g.game.board.number: g,
  };
  late final _numbers = _boards.keys.toList();
  late int _selected = _numbers.first;

  @override
  void initState() {
    super.initState();
    _analyse();
  }

  @override
  void didUpdateWidget(MatchAnalysis old) {
    super.didUpdateWidget(old);
    // Първата карта от ново разиграване може да е неизвестна досега атака.
    final leads = {for (final g in old.games) _key(g): g.lead};
    final changed = widget.games.where((g) => leads[_key(g)] != g.lead);
    if (changed.isEmpty) return;
    for (final g in changed) {
      _leads.remove(_key(g));
    }
    if (_results.length == _numbers.length) _analyseLeads();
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
    await _analyseLeads();
  }

  /// Атаките са след всички бордове, за да се появи таблицата по-бързо.
  Future<void> _analyseLeads() async {
    while (true) {
      final entry = widget.games
          .where((g) => !_leads.containsKey(_key(g)))
          .firstOrNull;
      if (entry == null) return;
      final lead = entry.lead;
      int? tricks;
      if (lead != null && !entry.game.isPassedOut) {
        try {
          final leads = await analysePlay(
            Play(
              deal: entry.deal,
              contract: entry.game.contract!,
              declarer: entry.game.declarer!,
            ),
          );
          tricks = leads[lead]; // null, ако не е в ръката на атакуващия
        } catch (_) {
          // Ефектът на атаката остава в „Игра“.
        }
      }
      if (!mounted) return;
      setState(() => _leads[_key(entry)] = tricks);
    }
  }

  /// Частите на IMP; null, докато се смятат или ако анализът не е успял.
  ImpBreakdown? _breakdown(AnalysedGame entry) {
    final result = _results[entry.game.board.number];
    return result == null || !_leads.containsKey(_key(entry))
        ? null
        : entry.breakdown(result, _leads[_key(entry)]);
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
        _buildTotals(theme, team),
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
                    const DataColumn(label: Text('Изиграно', style: bold)),
                    DataColumn(
                      // За кого е, пише в сбора отгоре.
                      label: const Text('IMP', style: bold),
                      tooltip:
                          'Спечелено или загубено спрямо par за '
                          '${team ? 'отбор A' : 'NS'}',
                      numeric: true,
                    ),
                    const DataColumn(
                      label: Text('Договор', style: bold),
                      tooltip: 'IMP от договора при най-добра игра',
                      numeric: true,
                    ),
                    const DataColumn(
                      label: Text('Атака', style: bold),
                      tooltip: 'IMP от подареното с първата карта',
                      numeric: true,
                    ),
                    const DataColumn(
                      label: Text('Игра', style: bold),
                      tooltip: 'IMP от разиграването и защитата',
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

  /// Сборът на частите за целия мач, без бордовете с неуспял анализ.
  Widget _buildTotals(ThemeData theme, bool team) {
    final failed = [
      for (final MapEntry(:key, :value) in _results.entries)
        if (value == null) key,
    ];
    final ready =
        _results.length == _numbers.length &&
        widget.games.every((g) => _leads.containsKey(_key(g)));
    final parts = widget.games.map(_breakdown).nonNulls;
    int sum(int Function(ImpBreakdown part) value) =>
        parts.fold(0, (total, part) => total + value(part));

    Widget total(String label, int value) => Expanded(
      child: Column(
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(label, style: theme.textTheme.bodySmall),
          ),
          Text(
            ready ? signedText(value) : '…',
            key: ValueKey('total_$label'),
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.bold,
              color: ready ? signColor(context, value) : null,
            ),
          ),
        ],
      ),
    );

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        spacing: 4,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              total(team ? 'IMP (A)' : 'IMP (NS)', sum((p) => p.total)),
              total('Договор', sum((p) => p.contract)),
              total('Атака', sum((p) => p.lead ?? 0)),
              total('Игра', sum((p) => p.play)),
            ],
          ),
          if (failed.isNotEmpty)
            Text(
              'Без анализ: ${boardListText(failed, shown: 12)}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
        ],
      ),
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
            for (final g in widget.games)
              // Само атаката не е разиграване.
              if (g.game.board.number == _selected && g.game.play.length > 1)
                PlayMistakes(
                  key: ValueKey((_key(g), g.game.play.join(','))),
                  title: g.table == null
                      ? 'Грешки в разиграването'
                      : 'Грешки в разиграването (маса ${g.table})',
                  play: Play(
                    deal: g.deal,
                    contract: g.game.contract!,
                    declarer: g.game.declarer!,
                    cards: g.game.play,
                  ),
                  onSelected: widget.onPlay == null
                      ? null
                      : (index) => widget.onPlay!(g, position: index),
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

    final parts = _breakdown(entry);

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
        DataCell(GameText(game)),
        DataCell(
          result == null ? pending : signed(entry.impsVsPar(result.parScore)),
        ),
        DataCell(parts == null ? pending : signed(parts.contract)),
        DataCell(parts == null ? pending : _buildLead(entry, parts.lead)),
        DataCell(parts == null ? pending : signed(parts.play)),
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

  /// Картата и ефектът ѝ; [imps] е null, ако атаката не може да се оцени.
  Widget _buildLead(AnalysedGame entry, int? imps) {
    final lead = entry.lead;
    if (lead == null || entry.game.isPassedOut) return const Text('–');
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: Deal.cardText(lead),
            style: TextStyle(
              color: suitColor(context, Suit.values[lead ~/ 13]),
            ),
          ),
          TextSpan(
            text: ' ${imps == null ? '--' : signedText(imps)}',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: imps == null ? null : signColor(context, imps),
            ),
          ),
        ],
      ),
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
