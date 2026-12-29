import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/double_dummy.dart';
import '../services/pbn_file.dart';
import '../widgets/board_picker.dart';
import '../widgets/contract_selector.dart';
import '../widgets/deal_diagram.dart';
import '../widgets/discard_guard.dart';
import '../widgets/match_analysis.dart';
import '../widgets/missing_boards.dart';
import 'deal_input_screen.dart';
import 'play_screen.dart';

typedef _Choice = ({Contract contract, Direction declarer});

/// Бордовете за разиграване: менюто, диаграмата на избрания и договорът.
/// Картите са въведени на ръка, от PBN файл или от мач ([games]).
class PlaySetupScreen extends StatefulWidget {
  /// Изиграните бордове от мача; празно от началния екран.
  final List<AnalysedGame> games;

  /// Отваря разиграването на записаната игра, за да може да се запази.
  final void Function(AnalysedGame game)? onPlay;

  const PlaySetupScreen({super.key, this.games = const [], this.onPlay});

  @override
  State<PlaySetupScreen> createState() => _PlaySetupScreenState();
}

class _PlaySetupScreenState extends State<PlaySetupScreen> {
  late final _fromMatch = widget.games.isNotEmpty;

  // Раздаванията от мача или от последния файл, по номер на борда.
  late Map<int, Deal> _deals = {
    for (final g in widget.games) g.game.board.number: g.deal,
  };

  late int _board = _deals.keys.firstOrNull ?? 1; // определя зоната и дилъра
  late Deal? _deal = _deals[_board];

  /// Накъде се плъзга диаграмата при смяна на борда.
  int _direction = 1;

  DoubleDummy? _result;
  bool _failed = false;

  /// Последно избраният друг договор, за да не се въвежда наново.
  _Choice? _other;

  @override
  void initState() {
    super.initState();
    _analyse();
  }

  Future<void> _analyse() async {
    final deal = _deal;
    final number = _board;
    _result = null;
    _failed = false;
    if (deal == null) return;
    DoubleDummy? result;
    try {
      result = await analyseDoubleDummy(deal, Board.auto(number));
    } catch (_) {
      // Показва се в диаграмата; договорът може да се избере на ръка.
    }
    // Междувременно може да е избран друг борд.
    if (!mounted || number != _board || deal != _deal) return;
    setState(() {
      _result = result;
      _failed = result == null;
    });
  }

  void _select(int number, Deal? deal) {
    setState(() {
      _direction = number < _board ? -1 : 1;
      _board = number;
      _deal = deal;
      _other = null;
      _analyse();
    });
  }

  void _showMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _editDeal() async {
    final result = await Navigator.of(context).push<({Deal? deal})>(
      MaterialPageRoute(
        builder: (context) =>
            DealInputScreen(boardNumber: _board, initialDeal: _deal),
      ),
    );
    if (result == null || !mounted) return;
    _select(_board, result.deal);
  }

  Future<void> _importPbn() async {
    final import = await pickPbnFile(_showMessage);
    if (import == null || !mounted) return;
    if (import.deals.isEmpty) {
      _showMessage('Във файла има само резултати, без карти');
      return;
    }
    final numbers = import.deals.keys.toList()..sort();
    _deals = {for (final n in numbers) n: import.deals[n]!};
    _select(numbers.first, _deals[numbers.first]);
    if (import.invalid.isNotEmpty) {
      _showMessage(
        'Пропуснати с непълни карти или грешен номер: '
        '${boardListText(import.invalid)}',
      );
    }
  }

  void _play(_Choice choice) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => PlayScreen(
          deal: _deal!,
          contract: choice.contract,
          declarer: choice.declarer,
          board: Board.auto(_board),
        ),
      ),
    );
  }

  /// Оптималният договор; null, докато се смята или ако всички пасуват.
  _Choice? get _optimum {
    final par = _result?.parContracts.firstOrNull;
    if (par == null) return null;
    // Страната може да е и двойка: „NS“ се разиграва от Север.
    final declarer = Direction.values['NESW'.indexOf(par.side[0])];
    return (contract: par.contract, declarer: declarer);
  }

  Future<void> _chooseContract() async {
    final choice = await showModalBottomSheet<_Choice>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _ContractSheet(initial: _other ?? _optimum),
    );
    if (choice == null || !mounted) return;
    _other = choice;
    _play(choice);
  }

  /// Картите се въвеждат с десетки докосвания – да не се изгубят с „Назад“.
  bool get _enteredByHand => _deal != null && !_deals.containsValue(_deal);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_fromMatch ? 'Бордове от мача' : 'Разиграване'),
        centerTitle: true,
        actions: [
          if (!_fromMatch) ...[
            if (_deal != null)
              IconButton(
                icon: const Icon(Icons.edit_outlined),
                tooltip: 'Промени картите',
                onPressed: _editDeal,
              ),
            IconButton(
              icon: const Icon(Icons.file_open_outlined),
              tooltip: 'Карти от PBN файл',
              onPressed: _importPbn,
            ),
          ],
        ],
      ),
      body: DiscardGuard(
        dirty: _enteredByHand,
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) => constraints.maxWidth >= 700
                ? _buildWide()
                : Column(
                    children: [
                      Expanded(
                        child: ListView(
                          padding: const EdgeInsets.all(12),
                          children: [
                            _buildBoards(),
                            const SizedBox(height: 8),
                            _buildDeal(),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                        child: _buildButtons(),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  /// Диаграмата е отляво, а менюто и договорът – отдясно.
  Widget _buildWide() => Padding(
    padding: const EdgeInsets.all(16),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 24,
      children: [
        Expanded(
          child: FittedBox(
            alignment: Alignment.topCenter,
            child: SizedBox(width: 440, child: _buildDeal()),
          ),
        ),
        Expanded(
          child: Align(
            alignment: Alignment.topLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: ListView(
                children: [
                  _buildBoards(),
                  const SizedBox(height: 16),
                  _buildButtons(),
                ],
              ),
            ),
          ),
        ),
      ],
    ),
  );

  /// Менюто с бордовете, а без файл – само номерът на въведения борд.
  Widget _buildBoards() {
    if (_fromMatch || _deals.length > 1) {
      return BoardPicker(
        numbers: _deals.keys.toList(),
        selected: _board,
        onSelected: (number) => _select(number, _deals[number]),
      );
    }
    return Row(
      children: [
        Expanded(
          child: Text(
            'Борд $_board • Зона: ${Board.auto(_board).zone.bgName}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        IconButton.filledTonal(
          icon: const Icon(Icons.remove),
          tooltip: 'Предишен борд',
          onPressed: _board > 1 ? () => _select(_board - 1, _deal) : null,
        ),
        const SizedBox(width: 8),
        IconButton.filledTonal(
          icon: const Icon(Icons.add),
          tooltip: 'Следващ борд',
          onPressed: _board < Board.maxNumber
              ? () => _select(_board + 1, _deal)
              : null,
        ),
      ],
    );
  }

  List<AnalysedGame> get _recorded => [
    for (final g in widget.games)
      if (g.game.board.number == _board) g,
  ];

  Widget _buildDeal() {
    final theme = Theme.of(context);
    final deal = _deal;
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: theme.colorScheme.surfaceContainerLowest,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        child: deal == null
            ? Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  spacing: 12,
                  children: [
                    Icon(
                      Icons.style_outlined,
                      size: 48,
                      color: theme.colorScheme.primary,
                    ),
                    const Text(
                      'Въведете картите на борда или отворете PBN файл '
                      'с всички бордове.',
                      textAlign: TextAlign.center,
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.all(16),
                      ),
                      onPressed: _importPbn,
                      icon: const Icon(Icons.file_open_outlined),
                      label: const Text('Отвори PBN файл'),
                    ),
                  ],
                ),
              )
            : AnimatedSwitcher(
                duration: const Duration(milliseconds: 240),
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween(
                      begin: Offset(0.08 * _direction, 0),
                      end: Offset.zero,
                    ).animate(animation),
                    child: child,
                  ),
                ),
                child: DealDiagram(
                  key: ValueKey('diagram_$_board'),
                  deal: deal,
                  board: Board.auto(_board),
                  result: _result,
                  failed: _failed,
                  games: [for (final g in _recorded) g.game],
                ),
              ),
      ),
    );
  }

  static String _name(_Choice choice) {
    final contract = choice.contract;
    final risk = contract.redoubled
        ? ' XX'
        : contract.doubled
        ? ' X'
        : '';
    return '${contract.level}${contract.suit.symbol}$risk от '
        '${const ['N', 'E', 'S', 'W'][choice.declarer.index]}';
  }

  /// Разиграването започва с едно докосване: записаният договор от мача или
  /// оптималният.
  Widget _buildButtons() {
    Widget main(String text, VoidCallback? onPressed) => FilledButton(
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
      onPressed: onPressed,
      child: FittedBox(fit: BoxFit.scaleDown, child: Text(text)),
    );

    if (_deal == null) return main('Въведи картите', _editDeal);

    final recorded = [
      for (final g in _recorded)
        if (!g.game.isPassedOut) g,
    ];
    final optimum = _optimum;
    return Column(
      spacing: 8,
      children: [
        for (final g in recorded)
          main(
            '${g.table == null ? 'Разиграй' : 'Маса ${g.table}:'} '
            '${_name((contract: g.game.contract!, declarer: g.game.declarer!))}',
            () => widget.onPlay?.call(g),
          ),
        Row(
          spacing: 8,
          children: [
            if (recorded.isEmpty && (optimum != null || _waiting))
              Expanded(
                flex: 3,
                child: main(
                  optimum == null
                      ? 'Изчислява се…'
                      : 'Разиграй ${_name(optimum)}',
                  optimum == null ? null : () => _play(optimum),
                ),
              ),
            Expanded(
              flex: 2,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                onPressed: _chooseContract,
                child: const FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('Друг договор'),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  bool get _waiting => _result == null && !_failed;
}

/// Избор на договор и декларант; връща избора при „СТАРТ“.
class _ContractSheet extends StatefulWidget {
  final _Choice? initial;

  const _ContractSheet({required this.initial});

  @override
  State<_ContractSheet> createState() => _ContractSheetState();
}

class _ContractSheetState extends State<_ContractSheet> {
  late int _level = widget.initial?.contract.level ?? 1;
  late Suit? _suit = widget.initial?.contract.suit;
  late Direction _declarer = widget.initial?.declarer ?? Direction.south;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LevelChips(
          selected: _level,
          onSelected: (level) => setState(() => _level = level),
        ),
        const SizedBox(height: 12),
        SuitChips(
          selected: _suit,
          onSelected: (suit) => setState(() => _suit = suit),
        ),
        const SizedBox(height: 16),
        const Text('Декларант'),
        const SizedBox(height: 8),
        DeclarerSelector(
          selected: _declarer,
          onSelected: (d) => setState(() => _declarer = d),
        ),
        const SizedBox(height: 16),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          onPressed: _suit == null
              ? null
              : () => Navigator.pop(context, (
                  contract: Contract(level: _level, suit: _suit!),
                  declarer: _declarer,
                )),
          child: Text(_suit == null ? 'Изберете договор' : 'СТАРТ'),
        ),
      ],
    ),
  );
}
