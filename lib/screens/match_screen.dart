import 'dart:convert' show jsonEncode;
import 'dart:math' show max;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/models.dart';
import '../scoring/scoring.dart';
import '../services/pbn.dart';
import '../services/pbn_file.dart';
import '../services/storage_service.dart';
import '../widgets/board_image.dart';
import '../widgets/contract_text.dart';
import '../widgets/deal_card.dart';
import '../widgets/game_colors.dart';
import '../widgets/match_analysis.dart';
import '../widgets/missing_boards.dart';
import '../widgets/score_side.dart';
import 'adjustments_screen.dart';
import 'game_input_screen.dart';
import 'play_screen.dart';
import 'play_setup_screen.dart';
import 'results_screen.dart';

import 'package:qr_flutter/qr_flutter.dart';

import '../services/qr_service.dart';
import 'qr_scan_screen.dart';

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform, TargetPlatform;

/// Екран за провеждане на мач – показва игрите и позволява добавяне.
/// Пита за име на мач. Връща null при отказ или празно име.
Future<String?> askMatchName(BuildContext context, String initialName) async {
  final controller = TextEditingController(text: initialName);
  final name = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Име на мача'),
      content: TextField(
        controller: controller,
        autofocus: true,
        onSubmitted: (text) => Navigator.pop(context, text.trim()),
        decoration: const InputDecoration(
          labelText: 'Име',
          border: OutlineInputBorder(),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Отказ'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, controller.text.trim()),
          child: const Text('Запази'),
        ),
      ],
    ),
  );
  return name == null || name.isEmpty ? null : name;
}

enum _ImportChoice { cards, results }

class MatchScreen extends StatefulWidget {
  final MatchMode mode;
  final Match? existingSingleMatch;
  final Match? existingTable1;
  final Match? existingTable2;
  final TeamAdjustments existingAdjustments;
  final String? savedMatchId;
  final String? savedMatchName;

  const MatchScreen({
    super.key,
    required this.mode,
    this.existingSingleMatch,
    this.existingTable1,
    this.existingTable2,
    this.existingAdjustments = const TeamAdjustments(),
    this.savedMatchId,
    this.savedMatchName,
  });

  @override
  State<MatchScreen> createState() => _MatchScreenState();
}

class _MatchScreenState extends State<MatchScreen> {
  Match? _singleMatch;
  Match? _table1Match;
  Match? _table2Match;
  late TeamAdjustments _adjustments = widget.existingAdjustments;
  int _selectedTable = 1;

  /// Дали списъкът показва само бордовете „За обсъждане“.
  bool _onlyDiscuss = false;
  String? _savedMatchId;
  String? _savedMatchName;

  bool get _isMobile =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  void initState() {
    super.initState();
    _savedMatchId = widget.savedMatchId;
    _savedMatchName = widget.savedMatchName;
    if (widget.mode == MatchMode.singleTable) {
      _singleMatch = widget.existingSingleMatch ?? Match();
      _singleMatch!.sortGames();
    } else {
      _table1Match = widget.existingTable1 ?? Match();
      _table1Match!.sortGames();
      _table2Match = widget.existingTable2 ?? Match();
      _table2Match!.sortGames();
    }
  }

  TeamMatch get _teamMatch => TeamMatch(
    table1: _table1Match!,
    table2: _table2Match!,
    adjustments: _adjustments,
  );

  Match? _getCurrentMatch() {
    if (widget.mode == MatchMode.singleTable) return _singleMatch;
    return _selectedTable == 1 ? _table1Match : _table2Match;
  }

  /// Масите в мача – една в каре, две при отборно.
  List<Match> get _matches => [?_singleMatch, ?_table1Match, ?_table2Match];

  Deal? _knownDeal(int boardNumber) =>
      _matches.map((m) => m.dealFor(boardNumber)).nonNulls.firstOrNull;

  /// На двете маси се играят едни и същи карти – пазим ги еднакви,
  /// както и внесените от файл.
  void _shareDeal(int boardNumber, Deal? deal) {
    for (final match in _matches) {
      final game = match.getGameByBoardNumber(boardNumber);
      if (game != null && game.deal != deal) {
        match.replaceGame(boardNumber, game.withDeal(deal));
      }
      if (match.importedDeals.containsKey(boardNumber)) {
        if (deal == null) {
          match.importedDeals.remove(boardNumber);
        } else {
          match.importedDeals[boardNumber] = deal;
        }
      }
    }
  }

  /// Брой записани разигравания; намалява, ако някое вече не важи.
  int get _playCount => _matches
      .expand((match) => match.games)
      .where((game) => game.play.isNotEmpty)
      .length;

  void _reportLostPlay(int countBefore) {
    if (_playCount >= countBefore) return;
    _showMessage(
      'Записаното разиграване е изтрито, защото картите или договорът са други',
    );
  }

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  /// Резултатите от файла, които са за този режим, по маса в [_matches].
  /// В каре без HCP няма задължение, затова тези бордове се пропускат.
  ({Map<int, Map<int, Game>> tables, Set<int> withoutHcp}) _usableResults(
    PbnImport import,
  ) {
    if (widget.mode == MatchMode.teamMatch) {
      return (
        tables: {
          for (final table in const [1, 2])
            if (import.results[table] case final games?)
              table - 1: _withKnown(table - 1, games),
        },
        withoutHcp: const {},
      );
    }
    // Файл от отборен мач не е каре, дори част от него да е без маса.
    if (import.results.keys.any((table) => table != 0)) {
      return (tables: const {}, withoutHcp: const {});
    }
    final games = import.results[0] ?? const <int, Game>{};
    final usable = _withKnown(0, {
      for (final MapEntry(:key, :value) in games.entries)
        if (value.hcp != null) key: value,
    });
    return (
      tables: {if (usable.isNotEmpty) 0: usable},
      withoutHcp: {...games.keys}..removeAll(usable.keys),
    );
  }

  /// Без карти във файла остават известните досега, а бележките са само тук.
  Map<int, Game> _withKnown(int table, Map<int, Game> games) => {
    for (final MapEntry(key: number, value: game) in games.entries)
      number: (game.deal == null ? game.withDeal(_knownDeal(number)) : game)
          .withNoteOf(_matches[table].getGameByBoardNumber(number)),
  };

  /// Внася картите от PBN файл, и за още неизиграните бордове, а по избор и
  /// резултатите.
  Future<void> _importPbn() async {
    _hideUndo();
    final import = await pickPbnFile(_showMessage);
    if (import == null || !mounted) return;

    final usable = _usableResults(import);
    final choice = await _confirmImport(
      import,
      usable.tables,
      usable.withoutHcp,
    );
    if (choice == null || !mounted) return;
    await _ensureSaved();
    if (!mounted) return;
    if (_savedMatchId == null) {
      _showMessage('Импортът е отказан – мачът не е запазен');
      return;
    }

    final before = [for (final match in _matches) match.copy()];
    var resultCount = 0;
    setState(() {
      if (choice == _ImportChoice.results) {
        for (final MapEntry(key: table, value: games)
            in usable.tables.entries) {
          for (final MapEntry(key: number, value: game) in games.entries) {
            _matches[table]
              ..removeGameByBoardNumber(number)
              ..addGame(game);
          }
          _matches[table].sortGames();
          resultCount += games.length;
        }
      }
      for (final MapEntry(key: number, value: deal) in import.deals.entries) {
        for (final match in _matches) {
          match.importedDeals[number] = deal;
        }
        _shareDeal(number, deal);
      }
    });
    try {
      await _autoSave();
    } catch (e) {
      _showMessage('Грешка при запис: $e');
      return;
    }
    _showUndo(
      [
        if (resultCount > 0) 'Внесени резултати: $resultCount',
        if (import.deals.isNotEmpty)
          'Внесени раздавания: ${import.deals.length}',
      ].join('\n'),
      () => _restore(before),
    );
  }

  /// Връща всички маси към [before] и записва мача.
  Future<void> _restore(List<Match> before) async {
    setState(() {
      if (widget.mode == MatchMode.singleTable) {
        _singleMatch = before.single;
      } else {
        _table1Match = before.first;
        _table2Match = before.last;
      }
    });
    try {
      await _autoSave();
    } catch (e) {
      _showMessage('Грешка при запис: $e');
    }
  }

  /// Записва изиграните бордове в PBN файл. Картите на неизиграните остават
  /// скрити, затова не влизат в него.
  Future<void> _exportPbn() async {
    _hideUndo();
    final count = _matches.fold(0, (sum, match) => sum + match.gameCount);
    if (count == 0) {
      _showMessage('Няма записани бордове за експорт');
      return;
    }
    final saved = await savePbnFile(
      buildPbn(_matches),
      _savedMatchName ?? 'Мач',
      _showMessage,
    );
    if (saved) _showMessage('Резултати в PBN файла: $count');
  }

  /// Показва какво има във файла и какво ще се промени. [results] са
  /// резултатите, които могат да се внесат, по маса в [_matches].
  Future<_ImportChoice?> _confirmImport(
    PbnImport import,
    Map<int, Map<int, Game>> results,
    Set<int> withoutHcp,
  ) async {
    final deals = import.deals;
    final team = widget.mode == MatchMode.teamMatch;
    String onTable(int table) => team ? ' на маса ${table + 1}' : '';
    // Записаните бордове, които резултатите от файла ще сменят.
    final overwritten = {
      for (final MapEntry(key: table, value: games) in results.entries)
        table: [
          for (final MapEntry(key: number, value: game) in games.entries)
            if (_matches[table].getGameByBoardNumber(number) case final old?
                when jsonEncode(old.toJson()) != jsonEncode(game.toJson()))
              number,
        ],
    };
    final lostPlays = {
      for (final match in _matches)
        for (final game in match.games)
          if (game.play.isNotEmpty &&
              deals[game.board.number] != null &&
              deals[game.board.number] != game.deal)
            game.board.number,
    };
    final replaced = deals.keys.where((n) {
      final known = _knownDeal(n);
      return known != null && known != deals[n];
    });
    // Записаното HCP не се пипа, за да не се сменят резултати без въпрос.
    final otherHcp = (_singleMatch?.games ?? const <Game>[])
        .where((g) {
          final deal = deals[g.board.number];
          return deal != null && g.hcp != null && g.hcp != deal.nsHcp;
        })
        .map((g) => g.board.number);

    return showDialog<_ImportChoice>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(results.isEmpty ? 'Импорт на раздавания' : 'Импорт от PBN'),
        content: SingleChildScrollView(
          child: Text(
            [
              if (deals.isNotEmpty)
                'Раздавания във файла: ${deals.length} '
                    '(бордове ${boardListText(deals.keys)}).',
              for (final MapEntry(key: table, value: games) in results.entries)
                'Резултати${onTable(table)}: ${games.length} '
                    '(бордове ${boardListText(games.keys)}).',
              for (final MapEntry(key: table, value: boards)
                  in overwritten.entries)
                if (boards.isNotEmpty)
                  '„С резултатите“ ще замени записаните${onTable(table)} '
                      'бордове ${boardListText(boards)}.',
              if (results.isEmpty && import.results.isNotEmpty)
                if (withoutHcp.isEmpty)
                  team
                      ? 'Резултатите във файла не са от отборен мач и няма да '
                            'се внесат.'
                      : 'Резултатите във файла са от отборен мач и няма да се '
                            'внесат в каре.',
              if (withoutHcp.isNotEmpty)
                'Без резултат, защото липсва HCP: ${boardListText(withoutHcp)}.',
              if (import.otherZone.isNotEmpty)
                'Без резултат, защото зоната във файла е друга: '
                    '${boardListText(import.otherZone)}.',
              if (import.ambiguous.isNotEmpty)
                'Без резултат, защото във файла има няколко различни: '
                    '${boardListText(import.ambiguous)}.',
              if (replaced.isNotEmpty)
                'Ще се заменят различни карти в бордове ${boardListText(replaced)}.',
              if (lostPlays.isNotEmpty)
                'Ще се изтрие записаното разиграване на бордове '
                    '${boardListText(lostPlays)}.',
              if (otherHcp.isNotEmpty)
                'Записаното HCP не съвпада с картите в бордове '
                    '${boardListText(otherHcp)}. '
                    '${results.isEmpty ? 'То' : 'Със „Само картите“ то'} '
                    'няма да се промени.',
              if (import.invalid.isNotEmpty)
                'Пропуснати с непълни карти или грешен номер: ${boardListText(import.invalid)}.',
              if (import.repeated.isNotEmpty)
                'Срещат се с различни карти, взети са първите: '
                    '${boardListText(import.repeated)}.',
            ].join('\n\n'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Отказ'),
          ),
          if (results.isEmpty && deals.isNotEmpty)
            FilledButton(
              onPressed: () => Navigator.pop(context, _ImportChoice.cards),
              child: const Text('Импортирай'),
            ),
          if (results.isNotEmpty) ...[
            if (deals.isNotEmpty)
              OutlinedButton(
                onPressed: () => Navigator.pop(context, _ImportChoice.cards),
                child: const Text('Само картите'),
              ),
            FilledButton(
              onPressed: () => Navigator.pop(context, _ImportChoice.results),
              child: const Text('С резултатите'),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _autoSave() async {
    if (_savedMatchId == null || _savedMatchName == null) return;

    final currentMatch = _getCurrentMatch();
    if (currentMatch == null) return;

    await StorageService.saveMatch(
      id: _savedMatchId,
      mode: widget.mode,
      singleMatch: widget.mode == MatchMode.singleTable ? currentMatch : null,
      table1: widget.mode == MatchMode.teamMatch ? _table1Match : null,
      table2: widget.mode == MatchMode.teamMatch ? _table2Match : null,
      adjustments: _adjustments,
      name: _savedMatchName!,
    );
  }

  Future<void> _ensureSaved() async {
    if (_savedMatchId != null) return;

    final now = DateTime.now();
    final defaultName =
        'Мач ${now.day}.${now.month}.${now.year} ${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
    final name = await askMatchName(context, defaultName);
    if (!mounted || name == null) return;

    final id = DateTime.now().millisecondsSinceEpoch.toString();
    _savedMatchId = id;
    _savedMatchName = name;

    await _autoSave();
    if (!mounted) return;

    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text('Мачът "$name" е запазен')));
  }

  Future<void> _addGame([int firstBoard = 1]) async {
    final currentMatch = _getCurrentMatch();
    if (currentMatch == null) return;
    _hideUndo();

    await _ensureSaved();
    if (!mounted) return;
    if (_savedMatchId == null) return;

    final usedBoardNumbers = currentMatch.games
        .map((g) => g.board.number)
        .toList();

    var next = false;
    final newGame = await Navigator.of(context).push<Game>(
      MaterialPageRoute(
        builder: (context) => GameInputScreen(
          usedBoardNumbers: usedBoardNumbers,
          showHcpField: widget.mode == MatchMode.singleTable,
          firstBoard: firstBoard,
          onNext: () => next = true,
          knownDeal: _knownDeal,
        ),
      ),
    );

    if (!mounted) return;
    if (newGame == null) return;

    // Не е в _insertGames: „Върни“ не бива да пипа картите на другата маса.
    final playCount = _playCount;
    _shareDeal(newGame.board.number, newGame.deal);
    _reportLostPlay(playCount);
    final saved = await _insertGames(currentMatch, [newGame]);
    if (saved && next && mounted) await _addGame(newGame.board.number + 1);
  }

  /// Добавя игри и записва мача. При грешка показва съобщение и връща false.
  Future<bool> _insertGames(Match match, List<Game> games) async {
    try {
      games.forEach(match.addGame);
      match.sortGames();
      setState(() {});
      await _autoSave();
      return true;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
      return false;
    }
  }

  /// „Върни“ важи само докато сме на списъка – после бордът може да е зает.
  void _hideUndo() => ScaffoldMessenger.of(context).hideCurrentSnackBar();

  Future<void> _removeGame(int boardNumber) async {
    final currentMatch = _getCurrentMatch();
    if (currentMatch == null) return;
    final removed = currentMatch.removeGameByBoardNumber(boardNumber);
    if (removed == null) return;
    await _saveRemoval(currentMatch, [removed], 'Борд $boardNumber е изтрит');
  }

  /// Записва мача след изтриване и предлага „Върни“ за [removed].
  Future<void> _saveRemoval(
    Match match,
    List<Game> removed,
    String message,
  ) async {
    setState(() {});
    try {
      await _autoSave();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
      return;
    }
    _showUndo(message, () => _insertGames(match, removed));
  }

  void _showUndo(String message, VoidCallback onUndo) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(seconds: 6),
          persist: false,
          action: SnackBarAction(
            label: 'Върни',
            onPressed: () {
              if (mounted) onUndo();
            },
          ),
        ),
      );
  }

  Future<void> _clearAllGames() async {
    final currentMatch = _getCurrentMatch();
    if (currentMatch == null || currentMatch.games.isEmpty) return;
    _hideUndo();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Изтриване на всички игри'),
        content: const Text(
          'Сигурни ли сте, че искате да изтриете всички въведени игри за тази маса?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Отказ'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Изтрий'),
          ),
        ],
      ),
    );

    if (!mounted) return;
    if (confirmed == true) {
      final removed = currentMatch.games.toList();
      currentMatch.clear();
      await _saveRemoval(currentMatch, removed, 'Всички игри са изтрити');
    }
  }

  /// Присъдени бордове и корекции във VP (само отборно).
  Future<void> _editAdjustments() async {
    _hideUndo();
    await _ensureSaved();
    if (!mounted || _savedMatchId == null) return;
    final edited = await Navigator.of(context).push<TeamAdjustments>(
      MaterialPageRoute(
        builder: (context) => AdjustmentsScreen(initial: _adjustments),
      ),
    );
    if (edited == null || !mounted) return;
    final old = _adjustments;
    setState(() => _adjustments = edited);
    try {
      await _autoSave();
    } catch (e) {
      if (mounted) setState(() => _adjustments = old);
      _showMessage('Грешка при запис: $e');
    }
  }

  /// Менюто с изиграните бордове с карти. Картите на неизиграните остават
  /// скрити.
  void _playBoards() {
    _hideUndo();
    final matches = _matches.toList();
    final games = analysedGames(matches);
    if (games.isEmpty) {
      _showMessage('Няма изигран борд с въведени карти');
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => PlaySetupScreen(
          games: games,
          onPlay: (g) =>
              _openPlay(matches[(g.table ?? 1) - 1], g.game.board.number),
        ),
      ),
    );
  }

  /// Отваря разиграването на записан борд. Играта се взема от мача сега, а не
  /// от екрана отдолу, защото може вече да има ново записано разиграване.
  Future<void> _openPlay(Match match, int boardNumber, {int? position}) async {
    final game = match.getGameByBoardNumber(boardNumber);
    final deal = _knownDeal(boardNumber);
    if (game == null || game.isPassedOut || deal == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => PlayScreen(
          deal: deal,
          contract: game.contract!,
          declarer: game.declarer!,
          board: game.board,
          bidding: game.bidding,
          lead: game.lead,
          saved: game.play,
          position: position,
          onSave: (cards) => _savePlay(match, boardNumber, deal, cards),
        ),
      ),
    );
  }

  Future<bool> _savePlay(
    Match match,
    int boardNumber,
    Deal deal,
    List<int> cards,
  ) async {
    final old = match.getGameByBoardNumber(boardNumber)!;
    final game = old.withDeal(deal).withPlay(cards);
    match.replaceGame(boardNumber, game);
    try {
      await _autoSave();
    } catch (e) {
      match.replaceGame(boardNumber, old);
      _showMessage('Грешка при запис: $e');
      return false;
    }
    if (mounted) setState(() {});
    _showMessage(
      cards.isEmpty
          ? 'Записаното разиграване е изтрито'
          : playFitsResult(game)
          ? 'Разиграването е запазено'
          : 'Разиграването е запазено, но не отговаря на записаната атака или '
                'взятки и няма да влезе в PBN файла',
    );
    return true;
  }

  void _showResults() {
    // Резултатите показват сегашните маси; „Върни“ би ги сменило отдолу.
    _hideUndo();
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => ResultsScreen(
          mode: widget.mode,
          singleMatch: _singleMatch,
          table1: _table1Match,
          table2: _table2Match,
          adjustments: _adjustments,
          onPlay: _openPlay,
        ),
      ),
    );
  }

  /// Картите и double dummy анализът на изигран борд.
  void _showHand(Match match, Game game, Deal deal) {
    _hideUndo();
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        // Тесни полета, за да се събере диаграмата на телефон.
        insetPadding: const EdgeInsets.all(16),
        contentPadding: const EdgeInsets.all(8),
        scrollable: true,
        title: Text('Борд ${game.board.number}'),
        content: SizedBox(
          width: 420,
          child: DealCard(
            deal: deal,
            board: game.board,
            game: game,
            onEdit: null,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => _shareBoard(game.board.number, deal),
            child: const Text('Сподели'),
          ),
          if (!game.isPassedOut)
            TextButton(
              // Прозорецът остава отдолу и се вижда пак след „Стоп“.
              onPressed: () => _openPlay(match, game.board.number),
              child: const Text('Разиграй'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Затвори'),
          ),
        ],
      ),
    );
  }

  /// Преглед на борда като картинка; при отборно са и двете маси.
  void _shareBoard(int number, Deal deal) {
    final team = widget.mode == MatchMode.teamMatch;
    final String? summary;
    if (team) {
      final match = _teamMatch;
      summary = match.scoredBoards.contains(number)
          ? 'IMP отбор A: ${signedText(match.getBoardImpsForTeamA(number))}'
                '${_adjustments.imps.containsKey(number) ? ' (служебен)' : ''}'
          : null;
    } else {
      final imps = MatchScoring.single(_singleMatch!)
          .getBoardImps(number, perspectiveNS: true);
      summary = 'IMP NS: ${signedText(imps)}';
    }
    showDialog<void>(
      context: context,
      builder: (context) => BoardImageDialog(
        deal: deal,
        games: [
          for (final (index, match) in _matches.indexed)
            if (match.getGameByBoardNumber(number) case final game?)
              (table: team ? index + 1 : null, game: game),
        ],
        summary: summary,
      ),
    );
  }

  Future<void> _editGame(Game game) async {
    final currentMatch = _getCurrentMatch();
    if (currentMatch == null) return;
    _hideUndo();

    final usedBoardNumbers = currentMatch.games
        .map((g) => g.board.number)
        .toList();
    usedBoardNumbers.remove(game.board.number);

    final editedGame = await Navigator.of(context).push<Game>(
      MaterialPageRoute(
        builder: (context) => GameInputScreen(
          usedBoardNumbers: usedBoardNumbers,
          showHcpField: widget.mode == MatchMode.singleTable,
          existingGame: game,
          knownDeal: _knownDeal,
        ),
      ),
    );

    if (!mounted) return;
    if (editedGame == null) return;

    try {
      final playCount = _playCount;
      currentMatch.replaceGame(game.board.number, editedGame);
      _shareDeal(editedGame.board.number, editedGame.deal);
      _reportLostPlay(playCount);
      currentMatch.sortGames();
      setState(() {});
      await _autoSave();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  String get _exchangeTitle =>
      widget.mode == MatchMode.singleTable ? 'Обмен на мача' : 'Обмен на маса';

  Future<void> _showQrOptions() async {
    _hideUndo();

    final bool canScan = !kIsWeb && (Platform.isAndroid || Platform.isIOS);

    final action = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(_exchangeTitle),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 'send'),
            child: const Row(
              children: [
                Icon(Icons.qr_code_2),
                SizedBox(width: 12),
                Text('Изпрати данни'),
              ],
            ),
          ),
          if (canScan)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, 'scan'),
              child: const Row(
                children: [
                  Icon(Icons.qr_code_scanner),
                  SizedBox(width: 12),
                  Text('Сканирай данни'),
                ],
              ),
            ),
          // На Windows няма сканиране, там това е единственият начин.
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 'paste'),
            child: const Row(
              children: [
                Icon(Icons.content_paste),
                SizedBox(width: 12),
                Flexible(child: Text('Постави копиран код')),
              ],
            ),
          ),
        ],
      ),
    );

    if (!mounted) return;
    if (action == 'send') {
      await _sendQrData();
    } else if (action == 'scan') {
      await _scanQrData();
    } else if (action == 'paste') {
      await _pasteCode();
    }
  }

  Future<void> _sendQrData() async {
    // Каре има една маса, с номер 0 в кода.
    final table = widget.mode == MatchMode.singleTable
        ? 0
        : await showDialog<int>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('Изберете маса за изпращане'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    title: const Text('Маса 1'),
                    onTap: () => Navigator.pop(context, 1),
                  ),
                  ListTile(
                    title: const Text('Маса 2'),
                    onTap: () => Navigator.pop(context, 2),
                  ),
                ],
              ),
            ),
          );

    if (table == null) return;

    final match = _tableMatch(table);
    if (match.games.isEmpty) {
      _showMessage(
        table == 0 ? 'Все още няма игри' : 'Няма данни за маса $table',
      );
      return;
    }
    final name = table == 0 ? 'мача' : 'маса $table';

    final payload = QrPayload(tableNumber: table, match: match);
    final qrData = payload.encode();

    if (!mounted) return;

    final copy = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('QR код за $name'),
        content: Container(
          color: Colors.white,
          padding: const EdgeInsets.all(8),
          child: SizedBox(
            width: 250,
            height: 250,
            child: QrImageView(
              data: qrData,
              version: QrVersions.auto,
              errorStateBuilder: (context, error) => const Center(
                child: Text(
                  'Бордовете са твърде много за един QR код',
                  textAlign: TextAlign.center,
                ),
              ),
              backgroundColor: Colors.white,
              eyeStyle: const QrEyeStyle(
                eyeShape: QrEyeShape.square,
                color: Colors.black,
              ),
              dataModuleStyle: const QrDataModuleStyle(
                dataModuleShape: QrDataModuleShape.square,
                color: Colors.black,
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Копирай като текст'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Затвори'),
          ),
        ],
      ),
    );
    if (copy != true) return;
    await Clipboard.setData(ClipboardData(text: qrData));
    _showMessage('Кодът за $name е копиран');
  }

  Future<void> _pasteCode() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    // В кода няма интервали; програмите за съобщения може да го пренесат на
    // няколко реда.
    final code = (data?.text ?? '').replaceAll(RegExp(r'\s+'), '');
    await importQr(
      code,
      invalidMessage: widget.mode == MatchMode.singleTable
          ? 'Копираният текст не е код на мач'
          : 'Копираният текст не е код на маса',
    );
  }

  Future<void> _scanQrData() async {
    final scannedData = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (context) => const QrScanScreen()),
    );

    if (scannedData == null || !mounted) return;
    await importQr(scannedData);
  }

  /// Масата с номера от кода: 1 или 2, а 0 е каре.
  Match _tableMatch(int table) => switch (table) {
    0 => _singleMatch!,
    1 => _table1Match!,
    _ => _table2Match!,
  };

  /// Внася маса или каре от сканиран или копиран код. Кодът може да е от
  /// всеки, затова първо се показва какво има в него, а замяната може да се
  /// върне.
  @visibleForTesting
  Future<void> importQr(
    String scannedData, {
    String invalidMessage = 'Невалиден QR код',
  }) async {
    final payload = QrPayload.decode(scannedData);
    if (payload == null) {
      _showMessage(invalidMessage);
      return;
    }
    final isKare = widget.mode == MatchMode.singleTable;
    if (payload.isKare != isKare) {
      _showMessage(
        isKare
            ? 'Кодът е от отборен мач и не може да се внесе в каре'
            : 'Кодът е от каре и не може да се внесе в отборен мач',
      );
      return;
    }

    payload.match.sortGames();
    final boards = payload.match.games.map((g) => g.board.number);
    final contents = boards.length == 1
        ? 'борд ${boards.first}'
        : '${boards.length} борда, от ${boards.first} до ${boards.last}';

    final targetTable = isKare
        ? await _confirmKareImport(contents)
        : await showDialog<int>(
            context: context,
            builder: (context) => AlertDialog(
              title: const Text('В коя маса да се импортират данните?'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('В кода: маса ${payload.tableNumber}, $contents.'),
                  const SizedBox(height: 8),
                  ListTile(
                    title: const Text('Маса 1'),
                    onTap: () => Navigator.pop(context, 1),
                  ),
                  ListTile(
                    title: const Text('Маса 2'),
                    onTap: () => Navigator.pop(context, 2),
                  ),
                ],
              ),
            ),
          );

    if (targetTable == null || !mounted) return;

    final targetMatch = _tableMatch(targetTable);
    if (!isKare && targetMatch.games.isNotEmpty) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Масата вече съдържа игри'),
          content: const Text('Искате ли да презапишете съществуващите данни?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Отказ'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Презапиши'),
            ),
          ],
        ),
      );

      if (confirm != true) return;
    }

    await _ensureSaved();
    if (!mounted) return;
    if (_savedMatchId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Импортът е отказан – мачът не е запазен'),
        ),
      );
      return;
    }

    // Картите не са в кода; тези на старата маса важат и за новите резултати.
    payload.match.importedDeals.addAll({
      ...targetMatch.importedDeals,
      for (final game in targetMatch.games) game.board.number: ?game.deal,
    });
    // И бележките не са в кода.
    for (final game in payload.match.games) {
      final number = game.board.number;
      payload.match.replaceGame(
        number,
        game.withNoteOf(targetMatch.getGameByBoardNumber(number)),
      );
    }
    if (!await _replaceTable(targetTable, payload.match)) return;
    _showUndo(
      isKare
          ? 'Мачът е импортиран'
          : 'Данните от маса ${payload.tableNumber} са импортирани в маса $targetTable',
      () => _replaceTable(targetTable, targetMatch),
    );
  }

  /// Показва какво има в кода от каре и пита за замяната. Връща 0 (номерът на
  /// масата в каре) или null при отказ.
  Future<int?> _confirmKareImport(String contents) {
    final count = _singleMatch!.gameCount;
    return showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Импорт на мача'),
        content: Text(
          [
            'В кода: каре, $contents.',
            if (count > 0)
              'Всички записани бордове тук ($count) ще се заменят.',
          ].join('\n\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Отказ'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, 0),
            child: Text(count > 0 ? 'Презапиши' : 'Импортирай'),
          ),
        ],
      ),
    );
  }

  /// Сменя цялата маса и записва мача. При грешка показва съобщение и връща
  /// false.
  Future<bool> _replaceTable(int table, Match match) async {
    setState(() {
      switch (table) {
        case 0:
          _singleMatch = match;
        case 1:
          _table1Match = match;
        default:
          _table2Match = match;
      }
    });
    try {
      await _autoSave();
      return true;
    } catch (e) {
      _showMessage('Грешка при запис: $e');
      return false;
    }
  }

  Future<bool> _confirmDeleteGame(int boardNumber) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Изтриване на борд'),
        content: Text(
          'Сигурни ли сте, че искате да изтриете борд $boardNumber?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Отказ'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Изтрий'),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  Future<void> _removeGameWithConfirmation(int boardNumber) async {
    final confirmed = await _confirmDeleteGame(boardNumber);
    if (confirmed && mounted) {
      await _removeGame(boardNumber);
    }
  }

  /// Общият резултат с големи числа или пояснение, ако още няма какво да се брои.
  Widget _buildSummary(ThemeData theme) {
    final isKare = widget.mode == MatchMode.singleTable;
    final String? message;
    if (isKare) {
      message = _singleMatch!.games.isEmpty ? 'Все още няма игри' : null;
    } else {
      final empty = _table1Match!.games.isEmpty || _table2Match!.games.isEmpty;
      message = empty && _adjustments.imps.isEmpty
          ? 'Въведете игри и на двете маси'
          : null;
    }
    if (message != null) {
      return Text(
        message,
        style: theme.textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.bold,
        ),
      );
    }

    final team = isKare ? null : _teamMatch;
    final imps =
        team?.getTotalImpsForTeamA() ??
        MatchScoring.single(_singleMatch!).getTotalImps(perspectiveNS: true);
    final points = team?.victoryPointsByTeam;
    final missing = team == null ? null : missingBoardsText(team);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: ScoreSide(
                label: isKare ? 'NS' : 'Отбор A',
                value: imps,
                victoryPoints: points?.teamA,
              ),
            ),
            Expanded(
              child: ScoreSide(
                label: isKare ? 'EW' : 'Отбор B',
                value: -imps,
                victoryPoints: points?.teamB,
              ),
            ),
          ],
        ),
        if (missing != null)
          Text(
            missing,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLandscape =
        MediaQuery.of(context).orientation == Orientation.landscape;

    return Scaffold(
      backgroundColor: theme.colorScheme.surface,
      appBar: AppBar(
        title: Text(
          widget.mode == MatchMode.singleTable ? 'Каре' : 'Отборен мач',
        ),
        centerTitle: true,
        toolbarHeight: isLandscape ? 44 : kToolbarHeight,
        actions: [
          PopupMenuButton<String>(
            onSelected: (value) {
              if (value == 'play') _playBoards();
              if (value == 'clear') _clearAllGames();
              if (value == 'pbn') _importPbn();
              if (value == 'pbn_export') _exportPbn();
              if (value == 'adjustments') _editAdjustments();
            },
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: 'play',
                child: Row(
                  children: [
                    Icon(Icons.style_outlined),
                    SizedBox(width: 8),
                    Flexible(child: Text('Разиграване по бордове')),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'pbn',
                child: Row(
                  children: [
                    Icon(Icons.file_open_outlined),
                    SizedBox(width: 8),
                    Flexible(child: Text('Импорт от PBN')),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'pbn_export',
                child: Row(
                  children: [
                    Icon(Icons.save_alt),
                    SizedBox(width: 8),
                    Flexible(child: Text('Експорт на мача (PBN)')),
                  ],
                ),
              ),
              if (widget.mode == MatchMode.teamMatch)
                const PopupMenuItem(
                  value: 'adjustments',
                  child: Row(
                    children: [
                      Icon(Icons.gavel_outlined),
                      SizedBox(width: 8),
                      Flexible(child: Text('Служебни резултати')),
                    ],
                  ),
                ),
              const PopupMenuItem(
                value: 'clear',
                child: Row(
                  children: [
                    Icon(Icons.delete_sweep_outlined, color: Colors.red),
                    SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Изтрий всички игри',
                        style: TextStyle(color: Colors.red),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          IconButton(
            icon: const Icon(Icons.qr_code_2),
            onPressed: _showQrOptions,
            tooltip: _exchangeTitle,
          ),
        ],
      ),
      body: PopScope(
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) _hideUndo();
        },
        child: SafeArea(
          child: isLandscape
              ? _buildLandscapeLayout(theme)
              : _buildPortraitLayout(theme),
        ),
      ),
      bottomNavigationBar: isLandscape ? null : _buildPortraitBottomBar(theme),
    );
  }

  /// Portrait layout – вертикален списък + долен панел.
  Widget _buildPortraitLayout(ThemeData theme) {
    return Column(
      children: [
        if (widget.mode == MatchMode.teamMatch) _buildTableSelector(),
        Expanded(child: _buildGamesListOrEmpty(theme)),
      ],
    );
  }

  /// Landscape layout – списък отляво, странична лента отдясно.
  Widget _buildLandscapeLayout(ThemeData theme) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Лява част: селектор + списък с игри
        Expanded(
          child: Column(
            children: [
              if (widget.mode == MatchMode.teamMatch) _buildTableSelector(),
              Expanded(child: _buildGamesListOrEmpty(theme)),
            ],
          ),
        ),
        // Дясна част: странична лента
        _buildLandscapeSidebar(theme),
      ],
    );
  }

  /// Селектор на маса (за отборен режим).
  Widget _buildTableSelector() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: SizedBox(
        width: double.infinity,
        child: SegmentedButton<int>(
          segments: [
            ButtonSegment(
              value: 1,
              label: Text('Маса 1 (${_table1Match?.games.length ?? 0})'),
              icon: const Icon(Icons.table_restaurant),
            ),
            ButtonSegment(
              value: 2,
              label: Text('Маса 2 (${_table2Match?.games.length ?? 0})'),
              icon: const Icon(Icons.table_restaurant),
            ),
          ],
          selected: {_selectedTable},
          onSelectionChanged: (newSelection) {
            setState(() {
              _selectedTable = newSelection.first;
            });
          },
        ),
      ),
    );
  }

  /// Списък с игрите или празно състояние.
  Widget _buildGamesListOrEmpty(ThemeData theme) {
    final currentMatch = _getCurrentMatch();

    if (currentMatch == null) {
      return const Center(child: Text('Няма създаден мач'));
    }

    if (currentMatch.games.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer.withValues(
                  alpha: 0.3,
                ),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.style_outlined,
                size: 48,
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Няма въведени игри',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Натиснете бутона по-долу, за да добавите борд',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }

    final discussCount = currentMatch.games.where((g) => g.discuss).length;
    // Без отбелязани бордове няма филтър и се виждат всички.
    final games = _onlyDiscuss && discussCount > 0
        ? currentMatch.games.where((g) => g.discuss).toList()
        : currentMatch.games;
    final header = discussCount > 0 ? 1 : 0;

    final isKare = widget.mode == MatchMode.singleTable;
    final kareScoring = isKare ? MatchScoring.single(currentMatch) : null;
    // Мястото за иконката е запазено на всички редове, за да са подравнени.
    final anyDeal = currentMatch.games.any(
      (game) => _knownDeal(game.board.number) != null,
    );

    return LayoutBuilder(
      builder: (context, constraints) => ListView.builder(
        // В широк прозорец на Windows редовете са до 800 px.
        padding: EdgeInsets.symmetric(
          horizontal: max(16, (constraints.maxWidth - 800) / 2),
          vertical: 8,
        ),
        itemCount: games.length + header,
        itemBuilder: (context, index) {
          if (index < header) {
            return Align(
              alignment: Alignment.centerLeft,
              child: FilterChip(
                label: Text('За обсъждане ($discussCount)'),
                selected: _onlyDiscuss,
                onSelected: (value) => setState(() => _onlyDiscuss = value),
              ),
            );
          }
          final game = games[index - header];
          return Dismissible(
            key: Key('game_${game.board.number}'),
            direction: DismissDirection.endToStart,
            confirmDismiss: (direction) async {
              return await _confirmDeleteGame(game.board.number);
            },
            background: Container(
              alignment: Alignment.centerRight,
              padding: const EdgeInsets.only(right: 20),
              margin: const EdgeInsets.symmetric(vertical: 2),
              decoration: BoxDecoration(
                color: theme.colorScheme.errorContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                Icons.delete_outline,
                color: theme.colorScheme.onErrorContainer,
              ),
            ),
            onDismissed: (_) => _removeGame(game.board.number),
            child: _buildGameRow(
              theme,
              currentMatch,
              game,
              kareScoring,
              anyDeal,
            ),
          );
        },
      ),
    );
  }

  /// Борд на един ред: номер, договор с резултата му (= / +1 / -2) и точки
  /// или IMP за NS.
  Widget _buildGameRow(
    ThemeData theme,
    Match match,
    Game game,
    MatchScoring? kareScoring,
    bool anyDeal,
  ) {
    final number = game.board.number;
    final deal = _knownDeal(number);
    final muted = theme.colorScheme.onSurfaceVariant;

    // В каре решава IMP спрямо задължението, а не точките.
    final score =
        kareScoring?.getBoardImps(number, perspectiveNS: true) ?? game.nsScore;

    // Колоните са с еднаква ширина; дългото се смалява, вместо да се пренася.
    Widget cell(double width, Alignment alignment, Widget child) => SizedBox(
      width: width,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: alignment,
        child: child,
      ),
    );

    return Card(
      elevation: 0,
      color: theme.colorScheme.surfaceContainerLowest,
      margin: const EdgeInsets.symmetric(vertical: 2),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      child: InkWell(
        onTap: () => _editGame(game),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: EdgeInsets.only(
            left: 8,
            right: anyDeal || !_isMobile ? 0 : 12,
          ),
          child: Row(
            children: [
              cell(
                28,
                Alignment.center,
                Text(
                  '$number',
                  style: theme.textTheme.titleMedium?.copyWith(color: muted),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 6,
                    children: [
                      GameText(game, passText: 'Всички пас'),
                      if (game.discuss)
                        Icon(
                          Icons.flag,
                          size: 18,
                          color: theme.colorScheme.tertiary,
                          semanticLabel: 'За обсъждане',
                        ),
                      if (game.note.isNotEmpty)
                        Icon(
                          Icons.sticky_note_2_outlined,
                          size: 18,
                          color: muted,
                          semanticLabel: 'Има бележка',
                        ),
                    ],
                  ),
                ),
              ),
              if (kareScoring != null)
                cell(
                  56,
                  Alignment.centerRight,
                  Text(
                    'NS ${signedText(game.nsScore)}',
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                ),
              const SizedBox(width: 8),
              cell(
                kareScoring != null ? 62 : 84,
                Alignment.centerRight,
                Text(
                  kareScoring != null
                      ? '${signedText(score)} IMP'
                      : 'NS ${signedText(score)}',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: signColor(context, score),
                  ),
                ),
              ),
              if (anyDeal)
                SizedBox.square(
                  dimension: 48,
                  child: deal == null
                      ? null
                      : IconButton(
                          icon: Icon(
                            Icons.style_outlined,
                            size: 20,
                            color: theme.colorScheme.primary,
                          ),
                          tooltip: 'Hand',
                          onPressed: () => _showHand(match, game, deal),
                        ),
                ),
              if (!_isMobile)
                IconButton(
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => _removeGameWithConfirmation(number),
                  tooltip: 'Изтрий борд',
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Долен панел за portrait.
  Widget _buildPortraitBottomBar(ThemeData theme) {
    return SafeArea(
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              blurRadius: 8,
              offset: const Offset(0, -2),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'РЕЗУЛТАТ В IMP',
                        style: theme.textTheme.labelSmall?.copyWith(
                          letterSpacing: 1.1,
                          fontWeight: FontWeight.bold,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 2),
                      _buildSummary(theme),
                    ],
                  ),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: _showResults,
                  icon: const Icon(Icons.bar_chart_rounded, size: 20),
                  label: const Text('РЕЗУЛТАТИ'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: _addGame,
              icon: const Icon(Icons.add_rounded),
              label: const Text(
                'ДОБАВИ БОРД',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Странична лента за landscape.
  Widget _buildLandscapeSidebar(ThemeData theme) {
    return Container(
      width: 280,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        border: Border(
          left: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'РЕЗУЛТАТ В IMP',
              style: theme.textTheme.labelSmall?.copyWith(
                letterSpacing: 1.1,
                fontWeight: FontWeight.bold,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            // На нисък екран липсващите бордове може да не се съберат.
            Expanded(child: SingleChildScrollView(child: _buildSummary(theme))),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: _showResults,
              icon: const Icon(Icons.bar_chart_rounded, size: 20),
              label: const Text('РЕЗУЛТАТИ'),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(56),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: _addGame,
              icon: const Icon(Icons.add_rounded),
              label: const Text(
                'ДОБАВИ БОРД',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
