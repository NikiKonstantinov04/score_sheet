import 'dart:math';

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
import '../widgets/table_layout.dart';
import 'deal_input_screen.dart';
import 'play_screen.dart';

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

  // Попълнени са със записания или оптималния договор, докато не се сменят.
  int? _level;
  Suit? _suit;
  Direction? _declarer;

  /// Дали договорът е сменен на ръка; тогава анализът не го презаписва.
  bool _chosen = false;

  /// Записаната игра, от която е попълнен договорът.
  AnalysedGame? _source;

  @override
  void initState() {
    super.initState();
    _prefill();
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
      _prefill();
    });
  }

  /// С [keep] ръчно избраният договор остава, защото картите са същите или са
  /// само поправени.
  void _select(int number, Deal? deal, {bool keep = false}) {
    setState(() {
      _direction = number < _board ? -1 : 1;
      _board = number;
      _deal = deal;
      if (!keep) _chosen = false;
      _analyse();
      _prefill();
    });
  }

  /// Попълва записания договор на борда, а ако няма – оптималния.
  void _prefill() {
    if (_chosen) return;
    if (_recorded.firstOrNull case final game?) return _use(game);
    _source = null;
    final par = _result?.parContracts.firstOrNull;
    _level = par?.contract.level;
    _suit = par?.contract.suit;
    // Страната може да е и двойка: „NS“ се разиграва от Север.
    _declarer = par == null
        ? null
        : Direction.values['NESW'.indexOf(par.side[0])];
  }

  void _use(AnalysedGame game) {
    _source = game;
    _level = game.game.contract!.level;
    _suit = game.game.contract!.suit;
    _declarer = game.game.declarer;
  }

  void _choose({int? level, Suit? suit, Direction? declarer}) {
    setState(() {
      _chosen = true;
      _level = level ?? _level;
      _suit = suit ?? _suit;
      _declarer = declarer ?? _declarer;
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
    _select(_board, result.deal, keep: true);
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

  bool _matches(AnalysedGame g) =>
      g.game.contract!.level == _level &&
      g.game.contract!.suit == _suit &&
      g.game.declarer == _declarer;

  /// Записаната игра с избрания договор; само нейното разиграване се записва.
  AnalysedGame? get _matching {
    final source = _source;
    return source != null && _matches(source)
        ? source
        : _recorded.where(_matches).firstOrNull;
  }

  void _play() {
    if (_matching case final game?) return widget.onPlay?.call(game);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => PlayScreen(
          deal: _deal!,
          contract: Contract(level: _level!, suit: _suit!),
          declarer: _declarer!,
          board: Board.auto(_board),
        ),
      ),
    );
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
            builder: (context, constraints) => TableLayout.fits(constraints)
                ? _buildColumns()
                : constraints.maxWidth >= 700
                ? _buildWide(constraints)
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
                        padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                        child: _buildContract(compact: true),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  /// Диаграмата е в средата, отляво е менюто, отдясно – договорът.
  Widget _buildColumns() => Padding(
    padding: const EdgeInsets.all(12),
    child: TableLayout(
      left: ListView(children: [_buildBoards()]),
      table: SizedBox(width: 440, child: _buildDeal()),
      right: ListView(children: [_buildContract(compact: false)]),
    ),
  );

  /// Диаграмата е отляво, а менюто и договорът – отдясно.
  /// При хоризонтален телефон се скролва само менюто.
  Widget _buildWide(BoxConstraints constraints) {
    final low = constraints.maxHeight < 480;
    final half = (constraints.maxWidth - 2 * 16 - 24) / 2;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        spacing: 24,
        children: [
          SizedBox(
            // Диаграмата е почти квадратна, а поканата за карти е ниска.
            width: _deal == null
                ? half
                : min(half, constraints.maxHeight - 2 * 16),
            child: FittedBox(
              alignment: Alignment.topCenter,
              child: SizedBox(width: 440, child: _buildDeal()),
            ),
          ),
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: low
                  ? Column(
                      spacing: 8,
                      children: [
                        Expanded(child: ListView(children: [_buildBoards()])),
                        _buildContract(compact: true),
                      ],
                    )
                  : ListView(
                      children: [
                        _buildBoards(),
                        const SizedBox(height: 16),
                        _buildContract(compact: false),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }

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
          onPressed: _board > 1
              ? () => _select(_board - 1, _deal, keep: true)
              : null,
        ),
        const SizedBox(width: 8),
        IconButton.filledTonal(
          icon: const Icon(Icons.add),
          tooltip: 'Следващ борд',
          onPressed: _board < Board.maxNumber
              ? () => _select(_board + 1, _deal, keep: true)
              : null,
        ),
      ],
    );
  }

  /// Записаните игри на борда без тези с четири паса.
  List<AnalysedGame> get _recorded => [
    for (final g in widget.games)
      if (g.game.board.number == _board && !g.game.isPassedOut) g,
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

  static const _letters = ['N', 'E', 'S', 'W'];

  /// Договорът и декларантът са винаги на екрана. С [compact] декларантът и
  /// бутонът са на един ред, за да остане място за диаграмата на телефон.
  Widget _buildContract({required bool compact}) {
    final recorded = _recorded;
    final declarer = DeclarerSelector(
      selected: _declarer,
      onSelected: (d) => _choose(declarer: d),
    );
    final button = _buildButton(compact);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        // При отборно договорът се попълва от едната или другата маса.
        if (recorded.length > 1)
          ChipRow(
            children: [
              for (final g in recorded)
                ChoiceChip(
                  label: chipLabel(
                    Text(
                      'Маса ${g.table}: ${g.game.contract!.level}'
                      '${g.game.contract!.suit.symbol} '
                      '${_letters[g.game.declarer!.index]}',
                    ),
                  ),
                  labelPadding: EdgeInsets.zero,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  showCheckmark: false,
                  selected: g == _matching,
                  onSelected: (_) => setState(() {
                    _chosen = true; // анализът да не върне другата маса
                    _use(g);
                  }),
                ),
            ],
          ),
        LevelChips(
          selected: _level,
          onSelected: (level) => _choose(level: level),
        ),
        // Повторно докосване не маха избраната боя.
        SuitChips(
          selected: _suit,
          onSelected: (suit) => _choose(suit: suit),
        ),
        if (compact)
          Row(
            spacing: 8,
            children: [
              Expanded(child: declarer),
              Expanded(child: button),
            ],
          )
        else ...[
          declarer,
          button,
        ],
      ],
    );
  }

  Widget _buildButton(bool compact) {
    final waiting = _result == null && !_failed && !_chosen;
    final ready = _level != null && _suit != null && _declarer != null;
    final (text, onPressed) = _deal == null
        ? ('Въведи картите', _editDeal)
        : ready
        ? (
            compact
                ? 'Разиграй'
                : 'Разиграй $_level${_suit!.symbol} от '
                      '${_letters[_declarer!.index]}',
            _play,
          )
        : (waiting ? 'Изчислява се…' : 'Изберете договор', null);
    return FilledButton(
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
      onPressed: onPressed,
      child: FittedBox(fit: BoxFit.scaleDown, child: Text(text)),
    );
  }
}
