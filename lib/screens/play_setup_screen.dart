import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/pbn_file.dart';
import '../widgets/contract_selector.dart';
import '../widgets/deal_card.dart';
import '../widgets/discard_guard.dart';
import '../widgets/missing_boards.dart';
import 'deal_input_screen.dart';
import 'play_screen.dart';

/// Подготовка за разиграване: картите (на ръка или от PBN) и договорът.
class PlaySetupScreen extends StatefulWidget {
  const PlaySetupScreen({super.key});

  @override
  State<PlaySetupScreen> createState() => _PlaySetupScreenState();
}

class _PlaySetupScreenState extends State<PlaySetupScreen> {
  int _board = 1; // определя зоната и дилъра за par
  Deal? _deal;
  // Раздаванията от последния файл, за да се сменят без нов избор на файл.
  Map<int, Deal> _fileDeals = const {};

  int _level = 1;
  Suit? _suit;
  Direction _declarer = Direction.south;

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
    setState(() => _deal = result.deal);
  }

  Future<void> _importPbn() async {
    final import = await pickPbnFile(_showMessage);
    if (import == null || !mounted) return;
    if (import.deals.isEmpty) {
      _showMessage('Във файла има само резултати, без карти');
      return;
    }
    setState(() {
      final numbers = import.deals.keys.toList()..sort();
      _fileDeals = {for (final n in numbers) n: import.deals[n]!};
      _selectFileBoard(numbers.first);
    });
    if (import.invalid.isNotEmpty) {
      _showMessage(
        'Пропуснати с непълни карти или грешен номер: '
        '${boardListText(import.invalid)}',
      );
    }
  }

  void _selectFileBoard(int number) {
    _board = number;
    _deal = _fileDeals[number];
  }

  void _start() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (context) => PlayScreen(
          deal: _deal!,
          contract: Contract(level: _level, suit: _suit!),
          declarer: _declarer,
        ),
      ),
    );
  }

  /// Картите се въвеждат с десетки докосвания – да не се изгубят с „Назад“.
  bool get _enteredByHand => _deal != null && !_fileDeals.containsValue(_deal);

  @override
  Widget build(BuildContext context) {
    final ready = _deal != null && _suit != null;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Разиграване'),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.file_open_outlined),
            tooltip: 'Карти от PBN файл',
            onPressed: _importPbn,
          ),
        ],
      ),
      body: DiscardGuard(
        dirty: _enteredByHand,
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  _buildBoard(),
                  const SizedBox(height: 12),
                  DealCard(
                    deal: _deal,
                    board: Board.auto(_board),
                    game: null,
                    onEdit: _editDeal,
                  ),
                  const SizedBox(height: 20),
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
                ],
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
            ),
            onPressed: ready ? _start : null,
            child: Text(
              _deal == null
                  ? 'Въведете картите'
                  : _suit == null
                  ? 'Изберете договор'
                  : 'СТАРТ',
            ),
          ),
        ),
      ),
    );
  }

  /// Номерът на борда, а след импорт – бордовете от файла.
  Widget _buildBoard() {
    if (_fileDeals.length > 1) {
      return Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final number in _fileDeals.keys)
            ChoiceChip(
              key: ValueKey('file_board_$number'),
              label: Text('$number'),
              showCheckmark: false,
              selected: number == _board,
              onSelected: (_) => setState(() => _selectFileBoard(number)),
            ),
        ],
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
          onPressed: _board > 1 ? () => setState(() => _board--) : null,
        ),
        const SizedBox(width: 8),
        IconButton.filledTonal(
          icon: const Icon(Icons.add),
          tooltip: 'Следващ борд',
          onPressed: _board < Board.maxNumber
              ? () => setState(() => _board++)
              : null,
        ),
      ],
    );
  }
}
