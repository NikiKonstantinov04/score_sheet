import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/models.dart';
import '../scoring/scoring.dart';
import '../scoring/kare.dart';
import '../widgets/contract_text.dart';
import '../widgets/game_colors.dart';
import '../widgets/match_analysis.dart';
import '../widgets/missing_boards.dart';
import '../widgets/score_side.dart';

class ResultsScreen extends StatelessWidget {
  final MatchMode mode;
  final Match? singleMatch;
  final Match? table1;
  final Match? table2;

  /// Отваря разиграването на борд от дадената маса.
  final void Function(Match match, int boardNumber)? onPlay;

  const ResultsScreen({
    super.key,
    required this.mode,
    this.singleMatch,
    this.table1,
    this.table2,
    this.onPlay,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          mode == MatchMode.singleTable
              ? 'Резултати (Каре)'
              : 'Резултати (Отборно)',
        ),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.share_outlined),
            tooltip: 'Копирай резултатите',
            onPressed: () => _exportResults(context),
          ),
        ],
      ),
      body: SafeArea(
        child: mode == MatchMode.singleTable
            ? _buildSingleTableResults(context)
            : _buildTeamResults(context),
      ),
    );
  }

  /// Връща буквата на декларанта (N/E/S/W).
  /// При четири паса няма декларант.
  String _getDeclarerLetter(Direction? declarer) {
    switch (declarer) {
      case null:
        return '–';
      case Direction.north:
        return 'N';
      case Direction.east:
        return 'E';
      case Direction.south:
        return 'S';
      case Direction.west:
        return 'W';
    }
  }

  /// Договорът като текст за експорта: 4♠ X, или „Пас“ при четири паса.
  String _contractText(Contract? contract) {
    if (contract == null) return 'Пас';
    return '${contract.level}${contract.suit.symbol}'
        '${contract.doubled ? " X" : ""}'
        '${contract.redoubled ? " XX" : ""}';
  }

  /// Зоната накратко, за да не разширява таблицата.
  String _zoneText(Zones zone) => switch (zone) {
    Zones.ns => 'NS',
    Zones.ew => 'EW',
    Zones.none || Zones.all => zone.bgName,
  };

  /// Показва SnackBar.
  void _showSnack(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  /// Число със знак: +4, -4, 0.
  static String _signed(int value) => value > 0 ? '+$value' : '$value';

  /// Експортира резултатите като текст в клипборда.
  Future<void> _exportResults(BuildContext context) async {
    final buffer = StringBuffer();

    if (mode == MatchMode.singleTable) {
      final match = singleMatch;
      if (match == null || match.games.isEmpty) {
        _showSnack(context, 'Няма резултати за експорт');
        return;
      }

      final scoring = MatchScoring.single(match);
      buffer.writeln('Bridge Scorer – Резултати (Каре)');
      buffer.writeln('=' * 60);
      buffer.writeln();
      buffer.writeln(
        'Борд | Договор | От | HCP | Задълж. | Резултат | Нетен | IMP (NS)',
      );
      buffer.writeln('-' * 60);

      for (final game in match.games) {
        final declarerIsNS =
            game.declarer == Direction.north ||
            game.declarer == Direction.south;
        final nsScore = declarerIsNS ? game.score : -game.score;
        final kare = game.hcp != null
            ? calculateKare(
                nsScore: nsScore,
                nsHcp: game.hcp!,
                zone: game.board.zone,
              )
            : null;
        final commitmentStr = kare != null
            ? '${kare.commitment} (${kare.strongSide})'
            : '0';
        final netScore = kare?.netNS ?? nsScore;
        final imp = scoring.getBoardImps(
          game.board.number,
          perspectiveNS: true,
        );
        final contractStr = _contractText(game.contract);

        buffer.writeln(
          '${game.board.number} | $contractStr | ${_getDeclarerLetter(game.declarer)} '
          '| ${game.hcp ?? "-"} | $commitmentStr | $nsScore | $netScore | $imp',
        );
      }

      final impsNS = scoring.getTotalImps(perspectiveNS: true);
      buffer.writeln('-' * 60);
      buffer.writeln(
        'Общо IMP – NS: ${_signed(impsNS)}  |  EW: ${_signed(-impsNS)}',
      );
    } else {
      if (table1 == null || table2 == null) {
        _showSnack(context, 'Няма данни за експорт');
        return;
      }

      final teamMatch = TeamMatch(table1: table1!, table2: table2!);
      final boardNumbers = <int>{};
      boardNumbers.addAll(table1!.games.map((g) => g.board.number));
      boardNumbers.addAll(table2!.games.map((g) => g.board.number));
      final sorted = boardNumbers.toList()..sort();

      buffer.writeln('Bridge Scorer – Резултати (Отборно)');
      buffer.writeln('=' * 60);
      buffer.writeln();
      buffer.writeln('Борд | Маса 1 | От | Маса 2 | От | IMP (A) | IMP (B)');
      buffer.writeln('-' * 60);

      for (final boardNumber in sorted) {
        final game1 = table1!.getGameByBoardNumber(boardNumber);
        final game2 = table2!.getGameByBoardNumber(boardNumber);

        final c1 = game1 != null ? _contractText(game1.contract) : '--';
        final d1 = game1 != null ? _getDeclarerLetter(game1.declarer) : '--';
        final c2 = game2 != null ? _contractText(game2.contract) : '--';
        final d2 = game2 != null ? _getDeclarerLetter(game2.declarer) : '--';

        int impA = 0;
        int impB = 0;
        try {
          impA = teamMatch.getBoardImpsForTeamA(boardNumber);
          impB = -impA;
        } catch (_) {
          // непълен борд – пропускаме
        }

        buffer.writeln('$boardNumber | $c1 | $d1 | $c2 | $d2 | $impA | $impB');
      }

      final teamA = teamMatch.getTotalImpsForTeamA();
      buffer.writeln('-' * 60);
      buffer.writeln(
        'Общо IMP – Отбор A: ${_signed(teamA)}  |  Отбор B: ${_signed(-teamA)}',
      );
      if (teamMatch.victoryPointsByTeam case final points?) {
        buffer.writeln(
          'VP – Отбор A: ${points.teamA.toStringAsFixed(2)}'
          '  |  Отбор B: ${points.teamB.toStringAsFixed(2)}',
        );
      }
      if (missingBoardsText(teamMatch) case final missing?) {
        buffer.writeln(missing);
      }
    }

    await Clipboard.setData(ClipboardData(text: buffer.toString()));
    if (context.mounted) {
      _showSnack(context, 'Резултатите са копирани в клипборда');
    }
  }

  Widget _buildSingleTableResults(BuildContext context) {
    final match = singleMatch;
    if (match == null || match.games.isEmpty) {
      return _buildEmptyState(context);
    }

    final scoring = MatchScoring.single(match);
    final impsNS = scoring.getTotalImps(perspectiveNS: true);
    final impsEW = -impsNS;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _buildTotalCard(
          context,
          title: 'ОБЩО IMP РЕЗУЛТАТ',
          leftLabel: 'Север / Юг',
          leftValue: impsNS,
          rightLabel: 'Изток / Запад',
          rightValue: impsEW,
        ),
        const SizedBox(height: 24),
        Row(
          mainAxisAlignment: MainAxisAlignment.start,
          children: [
            Icon(
              Icons.table_chart_outlined,
              size: 20,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(width: 8),
            Text(
              'Детайли по бордове',
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Card(
          elevation: 0,
          color: Theme.of(context).colorScheme.surfaceContainerLowest,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minWidth: constraints.maxWidth),
                    child: DataTable(
                      headingRowHeight: 48,
                      dataRowMaxHeight: 52,
                      horizontalMargin: 16,
                      columnSpacing: 16,
                      headingRowColor: WidgetStateProperty.all(
                        Theme.of(context).colorScheme.surfaceContainerHighest
                            .withValues(alpha: 0.6),
                      ),
                      columns: const [
                        DataColumn(
                          label: Text(
                            'Борд',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                        DataColumn(
                          label: Text(
                            'Зона',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                        DataColumn(
                          label: Text(
                            'Договор',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                        DataColumn(
                          label: Text(
                            'От',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                        DataColumn(
                          label: Text(
                            'HCP',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          numeric: true,
                        ),
                        DataColumn(
                          label: Text(
                            'Задълж.',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          numeric: true,
                        ),
                        DataColumn(
                          label: Text(
                            'Резултат',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          numeric: true,
                        ),
                        DataColumn(
                          label: Text(
                            'Нетен',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          numeric: true,
                        ),
                        DataColumn(
                          label: Text(
                            'IMP (NS)',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          numeric: true,
                        ),
                      ],
                      rows: match.games.map((game) {
                        final declarerIsNS =
                            game.declarer == Direction.north ||
                            game.declarer == Direction.south;

                        final nsScore = declarerIsNS ? game.score : -game.score;

                        // Задължението е на линията с повече HCP
                        final kare = game.hcp != null
                            ? calculateKare(
                                nsScore: nsScore,
                                nsHcp: game.hcp!,
                                zone: game.board.zone,
                              )
                            : null;
                        final commitmentStr = kare != null
                            ? '${kare.commitment} (${kare.strongSide})'
                            : '0';
                        final netScore = kare?.netNS ?? nsScore;

                        final imp = scoring.getBoardImps(
                          game.board.number,
                          perspectiveNS: true,
                        );

                        return DataRow(
                          cells: [
                            DataCell(
                              CircleAvatar(
                                radius: 14,
                                backgroundColor: Theme.of(context)
                                    .colorScheme
                                    .primaryContainer,
                                child: Text(
                                  '${game.board.number}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onPrimaryContainer,
                                  ),
                                ),
                              ),
                            ),
                            DataCell(Text(_zoneText(game.board.zone))),
                            DataCell(ContractText(game.contract)),
                            DataCell(
                              Text(
                                _getDeclarerLetter(game.declarer),
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            DataCell(Text(game.hcp?.toString() ?? '--')),
                            DataCell(Text(commitmentStr)),
                            DataCell(_buildScoreText(context, nsScore)),
                            DataCell(_buildScoreText(context, netScore)),
                            DataCell(_buildImpBadge(context, imp)),
                          ],
                        );
                      }).toList(),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        ..._buildAnalysis(),
      ],
    );
  }

  Widget _buildTeamResults(BuildContext context) {
    if (table1 == null || table2 == null) {
      return _buildEmptyState(context);
    }

    final teamMatch = TeamMatch(table1: table1!, table2: table2!);
    final teamA = teamMatch.getTotalImpsForTeamA();
    final teamB = -teamA;

    final boardNumbers = <int>{};
    boardNumbers.addAll(table1!.games.map((g) => g.board.number));
    boardNumbers.addAll(table2!.games.map((g) => g.board.number));
    final sortedBoardNumbers = boardNumbers.toList()..sort();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _buildTotalCard(
          context,
          title: 'ОБЩО IMP РЕЗУЛТАТ',
          leftLabel: 'Отбор A',
          leftValue: teamA,
          rightLabel: 'Отбор B',
          rightValue: teamB,
          points: teamMatch.victoryPointsByTeam,
          note: missingBoardsText(teamMatch),
        ),
        const SizedBox(height: 24),
        Row(
          mainAxisAlignment: MainAxisAlignment.start,
          children: [
            Icon(
              Icons.table_chart_outlined,
              size: 20,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(width: 8),
            Text(
              'Сравнение по бордове',
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Card(
          elevation: 0,
          color: Theme.of(context).colorScheme.surfaceContainerLowest,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minWidth: constraints.maxWidth),
                    child: DataTable(
                      headingRowHeight: 48,
                      dataRowMaxHeight: 56,
                      horizontalMargin: 16,
                      columnSpacing: 16,
                      headingRowColor: WidgetStateProperty.all(
                        Theme.of(context).colorScheme.surfaceContainerHighest
                            .withValues(alpha: 0.6),
                      ),
                      columns: const [
                        DataColumn(
                          label: Text(
                            'Борд',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                        DataColumn(
                          label: Text(
                            'Зона',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                        DataColumn(
                          label: Text(
                            'Маса 1',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                        DataColumn(
                          label: Text(
                            'От',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                        DataColumn(
                          label: Text(
                            'Маса 2',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                        DataColumn(
                          label: Text(
                            'От',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                        DataColumn(
                          label: Text(
                            'IMP (A)',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          numeric: true,
                        ),
                        DataColumn(
                          label: Text(
                            'IMP (B)',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          numeric: true,
                        ),
                      ],
                      rows: sortedBoardNumbers.map((boardNumber) {
                        int impA = 0;
                        int impB = 0;
                        bool isComplete = false;
                        try {
                          impA = teamMatch.getBoardImpsForTeamA(boardNumber);
                          impB = -impA;
                          isComplete = true;
                        } catch (_) {}

                        final game1 = table1!.getGameByBoardNumber(boardNumber);
                        final game2 = table2!.getGameByBoardNumber(boardNumber);

                        return DataRow(
                          cells: [
                            DataCell(
                              CircleAvatar(
                                radius: 14,
                                backgroundColor: Theme.of(context)
                                    .colorScheme
                                    .primaryContainer,
                                child: Text(
                                  '$boardNumber',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onPrimaryContainer,
                                  ),
                                ),
                              ),
                            ),
                            DataCell(
                              Text(_zoneText(Board.auto(boardNumber).zone)),
                            ),
                            DataCell(
                              game1 != null
                                  ? ContractText(game1.contract)
                                  : const Text('--'),
                            ),
                            DataCell(
                              Text(
                                game1 != null
                                    ? _getDeclarerLetter(game1.declarer)
                                    : '--',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            DataCell(
                              game2 != null
                                  ? ContractText(game2.contract)
                                  : const Text('--'),
                            ),
                            DataCell(
                              Text(
                                game2 != null
                                    ? _getDeclarerLetter(game2.declarer)
                                    : '--',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            DataCell(
                              isComplete
                                  ? _buildImpBadge(context, impA)
                                  : const Text('--'),
                            ),
                            DataCell(
                              isComplete
                                  ? _buildImpBadge(context, impB)
                                  : const Text('--'),
                            ),
                          ],
                        );
                      }).toList(),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        ..._buildAnalysis(),
      ],
    );
  }

  /// Анализът се показва само за изиграни бордове с въведени карти.
  List<Widget> _buildAnalysis() {
    final matches = [?singleMatch, ?table1, ?table2];
    final games = <AnalysedGame>[];
    for (final (index, match) in matches.indexed) {
      for (final game in match.games) {
        final number = game.board.number;
        final deal = matches.map((m) => m.dealFor(number)).nonNulls.firstOrNull;
        if (deal == null) continue;
        final table = mode == MatchMode.teamMatch ? index + 1 : null;
        games.add(AnalysedGame(game, deal, table: table));
      }
    }
    if (games.isEmpty) return const [];
    // Двете маси на един борд са една до друга.
    games.sort((a, b) {
      final byBoard = a.game.board.number.compareTo(b.game.board.number);
      return byBoard != 0 ? byBoard : (a.table ?? 0).compareTo(b.table ?? 0);
    });
    final onPlay = this.onPlay;
    return [
      const SizedBox(height: 24),
      MatchAnalysis(
        games: games,
        onPlay: onPlay == null
            ? null
            : (g) => onPlay(
                matches[g.table == null ? 0 : g.table! - 1],
                g.game.board.number,
              ),
      ),
    ];
  }

  Widget _buildTotalCard(
    BuildContext context, {
    required String title,
    required String leftLabel,
    required int leftValue,
    required String rightLabel,
    required int rightValue,
    ({double teamA, double teamB})? points,
    String? note,
  }) {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        children: [
          Text(
            title,
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.bold,
              letterSpacing: 1.2,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Expanded(
                child: ScoreSide(
                  label: leftLabel,
                  value: leftValue,
                  victoryPoints: points?.teamA,
                ),
              ),
              Container(
                width: 1,
                height: 50,
                color: theme.colorScheme.outlineVariant,
              ),
              Expanded(
                child: ScoreSide(
                  label: rightLabel,
                  value: rightValue,
                  victoryPoints: points?.teamB,
                ),
              ),
            ],
          ),
          if (note != null) ...[
            const SizedBox(height: 12),
            Text(
              note,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildScoreText(BuildContext context, int score) {
    return Text(
      _signed(score),
      style: TextStyle(
        fontWeight: FontWeight.bold,
        color:
            signColor(context, score) ??
            Theme.of(context).colorScheme.onSurface,
      ),
    );
  }

  Widget _buildImpBadge(BuildContext context, int imp) {
    final color = signColor(context, imp);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color?.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        _signed(imp),
        style: TextStyle(
          fontWeight: FontWeight.bold,
          color: color ?? Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.bar_chart_rounded,
            size: 64,
            color: theme.colorScheme.outlineVariant,
          ),
          const SizedBox(height: 16),
          Text(
            'Няма налични резултати',
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
