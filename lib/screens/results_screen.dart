import 'dart:math' show max;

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
import '../widgets/score_table.dart';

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
    final results = mode == MatchMode.singleTable
        ? _buildSingleTableResults(context)
        : _buildTeamResults(context);
    final analysis = _buildAnalysis();

    final scaffold = Scaffold(
      appBar: AppBar(
        title: Text(
          mode == MatchMode.singleTable
              ? 'Резултати (Каре)'
              : 'Резултати (Отборно)',
        ),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.copy_outlined),
            tooltip: 'Копирай резултатите',
            onPressed: () => _exportResults(context),
          ),
        ],
        bottom: analysis == null
            ? null
            : const TabBar(
                tabs: [
                  Tab(text: 'По бордове'),
                  Tab(text: 'Анализ'),
                ],
              ),
      ),
      body: SafeArea(
        child: analysis == null
            ? results
            : TabBarView(
                children: [
                  results,
                  _buildPage([analysis]),
                ],
              ),
      ),
    );
    // Без карти няма анализ, значи и раздели.
    return analysis == null
        ? scaffold
        : DefaultTabController(length: 2, child: scaffold);
  }

  /// В широк прозорец съдържанието е до 1000 px.
  Widget _buildPage(List<Widget> children) => LayoutBuilder(
    builder: (context, constraints) => ListView(
      padding: EdgeInsets.symmetric(
        horizontal: max(16, (constraints.maxWidth - 1000) / 2),
        vertical: 16,
      ),
      children: children,
    ),
  );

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
        'Общо IMP – NS: ${signedText(impsNS)}  |  EW: ${signedText(-impsNS)}',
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
        'Общо IMP – Отбор A: ${signedText(teamA)}  |  Отбор B: ${signedText(-teamA)}',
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

    return _buildPage([
      _buildTotalCard(
        context,
        title: 'ОБЩО IMP РЕЗУЛТАТ',
        leftLabel: 'Север / Юг',
        leftValue: impsNS,
        rightLabel: 'Изток / Запад',
        rightValue: impsEW,
      ),
      const SizedBox(height: 16),
      ScoreTable(
        impLabel: 'IMP NS',
        columns: const ['Договор'],
        rows: [
          for (final game in match.games)
            ScoreRow(
              number: game.board.number,
              imp: scoring.getBoardImps(game.board.number, perspectiveNS: true),
              cells: [GameText(game)],
              details: _kareDetails(game),
            ),
        ],
      ),
    ]);
  }

  /// Как се стига до IMP: точките минус задължението на по-силната линия.
  List<(String, String)> _kareDetails(Game game) {
    final hcp = game.hcp;
    final kare = hcp == null
        ? null
        : calculateKare(
            nsScore: game.nsScore,
            nsHcp: hcp,
            zone: game.board.zone,
          );
    return [
      ('Точки NS', signedText(game.nsScore)),
      ('HCP на NS', hcp?.toString() ?? '--'),
      (
        'Задължение',
        kare == null ? '0' : '${kare.commitment} (${kare.strongSide})',
      ),
      ('Нетен NS', signedText(kare?.netNS ?? game.nsScore)),
      ('Зона', _zoneText(game.board.zone)),
    ];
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

    if (boardNumbers.isEmpty) return _buildEmptyState(context);

    return _buildPage([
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
      const SizedBox(height: 16),
      ScoreTable(
        impLabel: 'IMP A',
        columns: const ['Маса 1', 'Маса 2'],
        rows: [
          for (final number in sortedBoardNumbers) _teamRow(teamMatch, number),
        ],
      ),
    ]);
  }

  ScoreRow _teamRow(TeamMatch teamMatch, int number) {
    final games = [
      for (final table in [table1!, table2!])
        table.getGameByBoardNumber(number),
    ];
    return ScoreRow(
      number: number,
      // Борд само на едната маса няма IMP.
      imp: games.contains(null) ? null : teamMatch.getBoardImpsForTeamA(number),
      cells: [
        for (final game in games)
          game == null ? const Text('--') : GameText(game),
      ],
      details: [
        for (final (index, game) in games.indexed)
          (
            'NS маса ${index + 1}',
            game == null ? '--' : signedText(game.nsScore),
          ),
        ('Зона', _zoneText(Board.auto(number).zone)),
      ],
    );
  }

  /// Анализът се показва само за изиграни бордове с въведени карти.
  Widget? _buildAnalysis() {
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
    if (games.isEmpty) return null;
    // Двете маси на един борд са една до друга.
    games.sort((a, b) {
      final byBoard = a.game.board.number.compareTo(b.game.board.number);
      return byBoard != 0 ? byBoard : (a.table ?? 0).compareTo(b.table ?? 0);
    });
    final onPlay = this.onPlay;
    return MatchAnalysis(
      games: games,
      onPlay: onPlay == null
          ? null
          : (g) => onPlay(
              matches[g.table == null ? 0 : g.table! - 1],
              g.game.board.number,
            ),
    );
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
