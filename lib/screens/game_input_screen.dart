import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/models.dart';
import '../scoring/kare.dart';
import '../scoring/scoring.dart';
import '../widgets/card_grid.dart';
import '../widgets/deal_card.dart';
import '../widgets/discard_guard.dart';
import '../widgets/game_colors.dart';
import '../widgets/keys.dart';
import 'bidding_input_screen.dart';
import 'deal_input_screen.dart';

/// Формуляр за въвеждане на нова игра.
class GameInputScreen extends StatefulWidget {
  final List<int> usedBoardNumbers;
  final bool showHcpField;
  final Game? existingGame;

  /// Новата игра предлага първия свободен борд от този номер нататък.
  final int firstBoard;

  /// Извиква се преди затваряне със „Запази и следващ борд“.
  /// Без него бутонът не се показва.
  final VoidCallback? onNext;

  /// Картите на борда, ако вече са известни от другата маса или от файл.
  final Deal? Function(int boardNumber)? knownDeal;

  const GameInputScreen({
    super.key,
    this.usedBoardNumbers = const [],
    this.showHcpField = false,
    this.existingGame,
    this.firstBoard = 1,
    this.onNext,
    this.knownDeal,
  });

  @override
  State<GameInputScreen> createState() => _GameInputScreenState();
}

class _GameInputScreenState extends State<GameInputScreen> {
  late Board _currentBoard;

  int _level = 1;
  Suit? _suit;
  Direction _declarer = Direction.north;
  bool _doubled = false;
  bool _redoubled = false;
  bool _passedOut = false; // четири паса – без договор
  List<Bid> _bidding = [];
  int? _lead; // атаката като Deal.cardIndex; незадължителна

  Deal? _deal;
  // false, ако картите са от [GameInputScreen.knownDeal] и важат само за този борд.
  bool _ownDeal = false;

  /// Картите са известни, но бордът още не е записан на тази маса –
  /// не бива да се виждат преди играта.
  bool get _dealHidden =>
      _deal != null &&
      !_ownDeal &&
      _currentBoard.number != widget.existingGame?.board.number;

  int _tricks = 7;
  // true, след като взятките са въведени ръчно – тогава не следват договора.
  bool _tricksEdited = false;

  int? _hcp; // null = още не е въведено (или е невалидно)
  final _hcpController = TextEditingController();
  final _hcpFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    if (widget.existingGame != null) {
      final game = widget.existingGame!;
      _currentBoard = game.board;
      final contract = game.contract;
      if (contract == null) {
        _passedOut = true;
      } else {
        _level = contract.level;
        _suit = contract.suit;
        _doubled = contract.doubled;
        _redoubled = contract.redoubled;
        _declarer = game.declarer!;
        _tricks = game.tricksWon;
        _lead = game.lead;
        // Записаните взятки са факт – смяна на договора не ги променя.
        _tricksEdited = true;
      }
      _hcp = game.hcp;
      _hcpController.text = _hcp?.toString() ?? '';
      _bidding = List.from(game.bidding);
      _deal = game.deal;
      _ownDeal = _deal != null;
    } else {
      int nextBoardNumber = widget.firstBoard;
      while (widget.usedBoardNumbers.contains(nextBoardNumber)) {
        nextBoardNumber++;
      }
      _currentBoard = Board.auto(nextBoardNumber);
      _tricks = 6 + _level;
    }
    _deal ??= widget.knownDeal?.call(_currentBoard.number);
    if (_hcp == null) _fillHcp();
    _initial = _snapshot;
  }

  late final String _initial;

  /// Всичко въведено – за да се познае дали има незаписани промени.
  String get _snapshot => [
    _currentBoard.number,
    _level,
    _suit,
    _doubled,
    _redoubled,
    _passedOut,
    _declarer,
    _tricks,
    _lead,
    _hcpController.text,
    ..._bidding.map((b) => b.display),
    _deal?.toPbn(),
  ].join('|');

  @override
  void dispose() {
    _hcpController.dispose();
    _hcpFocus.dispose();
    super.dispose();
  }

  /// Взятките следват договора („=“), докато не са въведени ръчно.
  void _syncTricks() {
    if (!_tricksEdited) _tricks = 6 + _level;
  }

  void _changeTricks(int delta) {
    setState(() {
      _tricks += delta;
      _tricksEdited = true;
    });
  }

  /// Празното HCP се взема от скритите карти чак при запис.
  bool get _hcpFromHiddenDeal => _dealHidden && _hcpController.text.isEmpty;

  /// В каре HCP на NS следва от картите.
  void _fillHcp() {
    final deal = _deal;
    if (deal == null || _dealHidden || !widget.showHcpField) return;
    _hcp = deal.nsHcp;
    _hcpController.text = '$_hcp';
  }

  /// Бутоните +/−; от празно поле започват от средата (20).
  void _changeHcp(int delta) {
    final value = _hcp == null ? 20 : _hcp! + delta;
    _hcpController.text = '$value';
    setState(() => _hcp = value);
  }

  void _showMessage(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  /// Включва/изключва „Всички пас“. Анонси, които противоречат, се изчистват.
  void _setPassedOut(bool value) {
    if (_passedOut == value) return;
    final clearBidding =
        _bidding.isNotEmpty && _bidding.every((b) => b.isPass) != value;
    setState(() {
      _passedOut = value;
      if (value) {
        _suit = null;
        _doubled = false;
        _redoubled = false;
        _tricksEdited = false;
        _lead = null;
      }
      _syncTricks();
      if (clearBidding) _bidding = [];
    });
    if (clearBidding) {
      _showMessage('Анонсите са изчистени (не отговарят на договора)');
    }
  }

  void _setLevel(int level) {
    setState(() {
      _level = level;
      _syncTricks();
    });
    _setPassedOut(false);
  }

  void _save({bool next = false}) {
    final game = _createGame();
    if (game == null) return;
    if (next) widget.onNext!();
    Navigator.of(context).pop(game);
  }

  /// Клавиши за Windows: 1–7 за нивото, Enter за запис.
  KeyEventResult _onKey(FocusNode page, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final level = int.tryParse(event.character ?? '');
    // Докато се пише HCP, цифрите са за полето.
    if (level != null && level >= 1 && level <= 7 && !_hcpFocus.hasFocus) {
      _setLevel(level);
      return KeyEventResult.handled;
    }
    // Ако с Tab е избран бутон, Enter натиска него.
    if (isEnter(event) && (page.hasPrimaryFocus || _hcpFocus.hasFocus)) {
      _save();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  bool _isSideVulnerable(String side) {
    final zone = _currentBoard.zone;
    final isNS = (side == 'N' || side == 'S');
    switch (zone) {
      case Zones.none:
        return false;
      case Zones.ns:
        return isNS;
      case Zones.ew:
        return !isNS;
      case Zones.all:
        return true;
    }
  }

  Color _sideColor(String side) {
    return _isSideVulnerable(side)
        ? Colors.red.withValues(alpha: 0.25)
        : Colors.green.withValues(alpha: 0.25);
  }

  String get _previewText {
    if (_suit == null && !_passedOut) return 'Изберете цвят';
    final sb = StringBuffer();
    if (_passedOut) {
      sb.write('Всички пас');
    } else {
      sb.write('$_level${_suit!.symbol}');
      if (_doubled) sb.write(' X');
      if (_redoubled) sb.write(' XX');
      sb.write(' от ${_declarer.bgName}');
      sb.write(', $_tricks взятки');
    }
    if (widget.showHcpField) {
      sb.write(' • HCP: ${_hcp ?? '?'}');
    }
    return sb.toString();
  }

  String _differenceText() {
    if (_suit == null) return '$_tricks';
    final required = 6 + _level;
    final diff = _tricks - required;
    if (diff == 0) return '=';
    if (diff > 0) return '+$diff';
    return '$diff';
  }

  Color? _differenceColor() {
    if (_suit == null) return null;
    return signColor(context, _tricks - 6 - _level);
  }

  /// Проверява въведеното и връща играта за запис (null, ако нещо липсва).
  Game? _createGame() {
    final game = _currentGame;
    if (game == null) {
      _showMessage('Моля, изберете цвят');
      return null;
    }
    if (widget.showHcpField && _hcp == null) {
      if (_hcpFromHiddenDeal) {
        _hcp = _deal!.nsHcp;
        return _currentGame;
      }
      _showMessage('Моля, въведете HCP на NS (0–40)');
      _hcpFocus.requestFocus();
      return null;
    }
    return game;
  }

  /// Играта според въведеното дотук; null, ако още няма договор.
  Game? get _currentGame {
    final hcp = widget.showHcpField ? _hcp : null;
    if (_passedOut) {
      return Game.passedOut(
        board: _currentBoard,
        hcp: hcp,
        bidding: _bidding,
        deal: _deal,
      );
    }
    if (_suit == null) return null;
    return Game(
      board: _currentBoard,
      contract: Contract(
        level: _level,
        suit: _suit!,
        doubled: _doubled,
        redoubled: _redoubled,
      ),
      declarer: _declarer,
      tricksWon: _tricks,
      bidding: _bidding,
      hcp: hcp,
      deal: _deal,
      lead: _lead,
    );
  }

  Direction get _leader => Game.leaderFor(_declarer);

  /// Дали [card] може да е атаката. Скритите карти не участват, за да не
  /// се издадат.
  bool _canLead(int card) =>
      _deal == null || _dealHidden || _deal!.owners[card] == _leader;

  /// Избор на атаката от всички карти.
  Future<void> _pickLead() async {
    final card = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Атака от ${_leader.bgName}',
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              CardGrid(
                buildCard: (suit, rank) {
                  final card = Deal.cardIndex(suit, rank);
                  final style = ButtonStyle(
                    padding: const WidgetStatePropertyAll(EdgeInsets.zero),
                    minimumSize: const WidgetStatePropertyAll(Size.zero),
                    shape: WidgetStatePropertyAll(
                      RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  );
                  final onPressed = _canLead(card)
                      ? () => Navigator.pop(context, card)
                      : null;
                  final label = Text(
                    Deal.cardText(card).substring(1),
                    semanticsLabel: Deal.cardText(card),
                  );
                  return Padding(
                    key: ValueKey('lead_$card'),
                    padding: const EdgeInsets.all(2),
                    child: card == _lead
                        ? FilledButton(
                            style: style,
                            onPressed: onPressed,
                            child: label,
                          )
                        : OutlinedButton(
                            style: style,
                            onPressed: onPressed,
                            child: label,
                          ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
    if (card != null && mounted) setState(() => _lead = card);
  }

  /// Отваря екран за въвеждане на анонси.
  Future<void> _editBidding() async {
    final result = await Navigator.of(context).push<List<Bid>>(
      MaterialPageRoute(
        builder: (context) =>
            BiddingInputScreen(board: _currentBoard, initialBidding: _bidding),
      ),
    );
    if (result != null) {
      if (!mounted) return;
      final analysis = analyzeBidding(result, _currentBoard.dealer);
      final allPass = result.length == 4 && result.every((b) => b.isPass);
      // Незавършен търг не се записва – иначе анонсите и договорът се разминават.
      if (result.isNotEmpty && analysis.contract == null && !allPass) {
        _showMessage('Търгът не е завършен – анонсите не са записани');
        return;
      }
      if (allPass) {
        setState(() => _bidding = result);
        _setPassedOut(true);
        return;
      }
      setState(() {
        _bidding = result;

        // Извличаме договора и декларанта от анонсите.
        if (analysis.contract != null) {
          _level = analysis.contract!.level;
          _suit = analysis.contract!.suit;
          _doubled = analysis.contract!.doubled;
          _redoubled = analysis.contract!.redoubled;
          _passedOut = false;
          _syncTricks();
        }
        if (analysis.declarer != null) {
          _declarer = analysis.declarer!;
        }
      });
    }
  }

  /// Отваря екрана за въвеждане на картите.
  Future<void> _editDeal() async {
    final result = await Navigator.of(context).push<({Deal? deal})>(
      MaterialPageRoute(
        builder: (context) => DealInputScreen(
          boardNumber: _currentBoard.number,
          initialDeal: _deal,
        ),
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      _deal = result.deal;
      _ownDeal = true;
      _fillHcp();
    });
  }

  /// При друг борд важат неговите карти, ако са известни.
  void _changeDealBoard(int boardNumber) {
    final known = widget.knownDeal?.call(boardNumber);
    if (known == null && _ownDeal) return;
    // Попълненото от картите HCP е за предишния борд.
    if (_deal != null && _hcp == _deal!.nsHcp) {
      _hcp = null;
      _hcpController.clear();
    }
    _deal = known;
    _ownDeal = false;
    _fillHcp();
  }

  Widget _buildDealCard() => DealCard(
    deal: _dealHidden ? null : _deal,
    board: _currentBoard,
    game: _currentGame,
    onEdit: _dealHidden ? null : _editDeal,
  );

  /// Модален прозорец за бърз и неограничен избор на борд
  void _showBoardPickerModal(BuildContext context) {
    final theme = Theme.of(context);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        return DraggableScrollableSheet(
          initialChildSize: 0.6,
          minChildSize: 0.4,
          maxChildSize: 0.9,
          expand: false,
          builder: (context, scrollController) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: Column(
                children: [
                  Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.outlineVariant,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Изберете борд',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Expanded(
                    child: GridView.builder(
                      controller: scrollController,
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 4,
                            crossAxisSpacing: 10,
                            mainAxisSpacing: 10,
                            childAspectRatio: 1.2,
                          ),
                      itemBuilder: (context, index) {
                        final boardNum = index + 1;
                        final isUsed =
                            widget.usedBoardNumbers.contains(boardNum) &&
                            boardNum != widget.existingGame?.board.number;
                        final isSelected = boardNum == _currentBoard.number;

                        return InkWell(
                          onTap: isUsed
                              ? null
                              : () {
                                  final board = Board.auto(boardNum);
                                  // Анонсите са спрямо дилъра – при друг дилър не важат.
                                  final clearBidding =
                                      _bidding.isNotEmpty &&
                                      board.dealer != _currentBoard.dealer;
                                  setState(() {
                                    if (clearBidding) _bidding = [];
                                    _currentBoard = board;
                                    _changeDealBoard(boardNum);
                                  });
                                  Navigator.pop(context);
                                  if (clearBidding) {
                                    ScaffoldMessenger.of(
                                      this.context,
                                    ).showSnackBar(
                                      const SnackBar(
                                        content: Text(
                                          'Анонсите са изчистени (друг дилър)',
                                        ),
                                      ),
                                    );
                                  }
                                },
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? theme.colorScheme.primary
                                  : isUsed
                                  ? theme.colorScheme.surfaceContainerHighest
                                        .withValues(alpha: 0.4)
                                  : theme.colorScheme.surfaceContainerHigh,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isSelected
                                    ? theme.colorScheme.primary
                                    : theme.colorScheme.outlineVariant,
                              ),
                            ),
                            alignment: Alignment.center,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  '$boardNum',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                    color: isSelected
                                        ? theme.colorScheme.onPrimary
                                        : isUsed
                                        ? theme.colorScheme.onSurface
                                              .withValues(alpha: 0.38)
                                        : theme.colorScheme.onSurface,
                                  ),
                                ),
                                if (isUsed)
                                  Text(
                                    'игран',
                                    style: TextStyle(
                                      fontSize: 10,
                                      color: theme.colorScheme.onSurface
                                          .withValues(alpha: 0.38),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isLandscape =
        MediaQuery.of(context).orientation == Orientation.landscape;

    return FocusScope(
      autofocus: true,
      onKeyEvent: _onKey,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            widget.existingGame != null ? 'Редакция на игра' : 'Нова игра',
          ),
          centerTitle: true,
          toolbarHeight: isLandscape ? 44 : kToolbarHeight,
        ),
        body: DiscardGuard(
          dirty: _snapshot != _initial,
          child: SafeArea(
            child: isLandscape
                ? _buildLandscapeLayout(theme)
                : _buildPortraitLayout(theme),
          ),
        ),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: EdgeInsets.all(isLandscape ? 8 : 16),
            child: _buildSaveButtons(isLandscape),
          ),
        ),
      ),
    );
  }

  Widget _buildSaveButtons(bool isLandscape) {
    final style = ButtonStyle(
      minimumSize: WidgetStatePropertyAll(
        Size.fromHeight(isLandscape ? 44 : 56),
      ),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      textStyle: const WidgetStatePropertyAll(
        TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
      ),
    );

    final saveButton = FilledButton(
      style: style,
      onPressed: _save,
      child: const Text('ЗАПАЗИ РЕЗУЛТАТА'),
    );
    if (widget.onNext == null) return saveButton;

    final nextButton = OutlinedButton(
      style: style,
      onPressed: () => _save(next: true),
      child: const Text('ЗАПАЗИ И СЛЕДВАЩ БОРД'),
    );
    return isLandscape
        ? Row(
            children: [
              Expanded(child: nextButton),
              const SizedBox(width: 12),
              Expanded(child: saveButton),
            ],
          )
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [nextButton, const SizedBox(height: 8), saveButton],
          );
  }

  /// Portrait layout – вертикален списък със секции.
  Widget _buildPortraitLayout(ThemeData theme) {
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      children: [
        _buildBoardHeader(theme),
        const SizedBox(height: 12),
        _buildContractCard(theme),
        const SizedBox(height: 12),
        _buildDeclarerCard(theme),
        const SizedBox(height: 12),
        _buildBiddingCard(theme),
        const SizedBox(height: 12),
        _buildResultCard(theme),
        const SizedBox(height: 12),
        _buildDealCard(),
        const SizedBox(height: 16),
        _buildPreview(theme),
      ],
    );
  }

  /// Landscape layout – 2 реда × 2 колони.
  /// Ред 1: Борд | Контракт
  /// Ред 2: Декларант + Анонси | Резултат
  /// Отдолу: Разпределение и Preview
  Widget _buildLandscapeLayout(ThemeData theme) {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Ред 1: Борд | Контракт
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: _buildBoardHeader(theme)),
                const SizedBox(width: 12),
                Expanded(child: _buildContractCard(theme)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          // Ред 2: Декларант + Анонси | Резултат (без празно място в декларанта)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildDeclarerCard(theme),
                      const SizedBox(height: 12),
                      Expanded(child: _buildBiddingCard(theme)),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(child: _buildResultCard(theme)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _buildDealCard(),
          const SizedBox(height: 12),
          _buildPreview(theme),
        ],
      ),
    );
  }

  /// Live preview контейнер.
  Widget _buildPreview(ThemeData theme) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: theme.colorScheme.primary.withValues(alpha: 0.2),
        ),
      ),
      child: Column(
        children: [
          Text(
            _previewText,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.bold,
              color: theme.colorScheme.onPrimaryContainer,
            ),
          ),
          if (_previewScoreText != null) ...[
            const SizedBox(height: 4),
            Text(
              _previewScoreText!,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w900,
                color: theme.colorScheme.onPrimaryContainer,
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Точки за NS, а в каре и задължение и IMP – за проверка преди запис.
  String? get _previewScoreText {
    final game = _currentGame;
    if (game == null) return null;
    final declarerIsNS =
        _declarer == Direction.north || _declarer == Direction.south;
    final ns = declarerIsNS ? game.score : -game.score;
    String signed(int v) => v >= 0 ? '+$v' : '$v';
    if (!widget.showHcpField) return 'NS ${signed(ns)}';
    final hcp = _hcp;
    if (hcp == null) {
      return 'NS ${signed(ns)} • '
          '${_hcpFromHiddenDeal ? 'HCP от картите' : 'въведете HCP'}';
    }
    final kare = calculateKare(
      nsScore: ns,
      nsHcp: hcp,
      zone: _currentBoard.zone,
    );
    return 'NS ${signed(ns)} • задълж. ${kare.strongSide} ${kare.commitment}'
        ' • ${signed(scoreToImps(kare.netNS))} IMP';
  }

  // ==================== СЕКЦИИ ====================

  Widget _buildBoardHeader(ThemeData theme) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.dividerColor, width: 1.5),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildSideBox('NORTH', isHorizontal: true),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _buildSideBox('WEST', isHorizontal: false),
              Expanded(
                child: InkWell(
                  onTap: () => _showBoardPickerModal(context),
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${_currentBoard.number}',
                          style: theme.textTheme.displaySmall?.copyWith(
                            fontWeight: FontWeight.w900,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.edit_outlined,
                          size: 18,
                          color: theme.colorScheme.primary.withValues(
                            alpha: 0.7,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              _buildSideBox('EAST', isHorizontal: false),
            ],
          ),
          const SizedBox(height: 4),
          _buildSideBox('SOUTH', isHorizontal: true),
          const SizedBox(height: 8),
          Text(
            'Зона: ${_currentBoard.zone.bgName}',
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  bool _isDealerSide(String side) {
    final dealer = _currentBoard.dealer;
    if (side.startsWith('N')) return dealer == Direction.north;
    if (side.startsWith('E')) return dealer == Direction.east;
    if (side.startsWith('S')) return dealer == Direction.south;
    if (side.startsWith('W')) return dealer == Direction.west;
    return false;
  }

  Widget _buildSideBox(String side, {required bool isHorizontal}) {
    final isDealer = _isDealerSide(side);
    final sideLetter = side.substring(0, 1);
    final isVulnerable = _isSideVulnerable(sideLetter);
    final theme = Theme.of(context);

    final Color bgColor;
    final Border border;
    final Color textColor;

    if (isDealer) {
      bgColor = Colors.white;
      final vulColor = isVulnerable ? Colors.red : Colors.green;
      border = Border.all(color: vulColor, width: 2.5);
      textColor = Colors.black;
    } else {
      bgColor = _sideColor(sideLetter);
      border = Border.all(color: theme.dividerColor);
      textColor = theme.colorScheme.onSurface;
    }

    return Container(
      width: isHorizontal ? 100 : 36,
      height: isHorizontal ? 36 : 100,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(6),
        border: border,
      ),
      child: RotatedBox(
        quarterTurns: isHorizontal ? 0 : 1,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              side,
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 12,
                letterSpacing: 1.2,
                color: textColor,
              ),
            ),
            // Името на посоката остава видимо и при дилъра.
            if (isDealer)
              Text(
                'DEALER',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 8,
                  letterSpacing: 1,
                  height: 1,
                  color: textColor,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildContractCard(ThemeData theme) {
    return Card(
      elevation: 0,
      color: theme.colorScheme.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Контракт',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: List.generate(7, (i) {
                final level = i + 1;
                final isSelected = !_passedOut && _level == level;
                return ChoiceChip(
                  label: Text(
                    '$level',
                    style: TextStyle(
                      fontWeight: isSelected ? FontWeight.w900 : null,
                      color: isSelected ? theme.colorScheme.onPrimary : null,
                    ),
                  ),
                  selected: isSelected,
                  selectedColor: theme.colorScheme.primary,
                  showCheckmark: false,
                  onSelected: (_) => _setLevel(level),
                );
              }),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: Suit.values.map((suit) {
                final isSelected = _suit == suit;
                final color = suitColor(context, suit);
                return ChoiceChip(
                  label: Text(
                    suit.symbol,
                    style: TextStyle(
                      color: color,
                      fontSize: 22,
                      fontWeight: isSelected
                          ? FontWeight.bold
                          : FontWeight.normal,
                    ),
                  ),
                  selected: isSelected,
                  showCheckmark: false,
                  onSelected: (selected) {
                    setState(() {
                      _suit = selected ? suit : null;
                    });
                    _setPassedOut(false);
                  },
                  backgroundColor: theme.colorScheme.surfaceContainerHighest
                      .withValues(alpha: 0.5),
                  selectedColor: color.withValues(alpha: 0.15),
                  side: BorderSide(
                    color: isSelected ? color : Colors.transparent,
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                FilterChip(
                  label: Text(
                    'Контра',
                    style: TextStyle(
                      fontWeight: _doubled ? FontWeight.bold : null,
                    ),
                  ),
                  selected: _doubled,
                  onSelected: (value) {
                    setState(() {
                      _doubled = value;
                      if (_doubled) _redoubled = false;
                    });
                    _setPassedOut(false);
                  },
                  selectedColor: Colors.red.withValues(alpha: 0.3),
                  checkmarkColor: Colors.red,
                  side: _doubled
                      ? const BorderSide(color: Colors.red, width: 2)
                      : null,
                ),
                FilterChip(
                  label: Text(
                    'Реконтра',
                    style: TextStyle(
                      fontWeight: _redoubled ? FontWeight.bold : null,
                    ),
                  ),
                  selected: _redoubled,
                  onSelected: (value) {
                    setState(() {
                      _redoubled = value;
                      if (_redoubled) _doubled = false;
                    });
                    _setPassedOut(false);
                  },
                  selectedColor: Colors.blue.withValues(alpha: 0.3),
                  checkmarkColor: Colors.blue,
                  side: _redoubled
                      ? const BorderSide(color: Colors.blue, width: 2)
                      : null,
                ),
                FilterChip(
                  label: Text(
                    'Всички пас',
                    style: TextStyle(
                      fontWeight: _passedOut ? FontWeight.bold : null,
                    ),
                  ),
                  selected: _passedOut,
                  onSelected: _setPassedOut,
                  side: _passedOut
                      ? BorderSide(color: theme.colorScheme.primary, width: 2)
                      : null,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDeclarerCard(ThemeData theme) {
    return Card(
      elevation: 0,
      color: theme.colorScheme.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Декларант',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<Direction>(
                segments: const [
                  ButtonSegment(value: Direction.north, label: Text('N')),
                  ButtonSegment(value: Direction.east, label: Text('E')),
                  ButtonSegment(value: Direction.south, label: Text('S')),
                  ButtonSegment(value: Direction.west, label: Text('W')),
                ],
                selected: {_declarer},
                // При четири паса няма декларант.
                onSelectionChanged: _passedOut
                    ? null
                    : (newSelection) {
                        setState(() {
                          _declarer = newSelection.first;
                        });
                      },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBiddingCard(ThemeData theme) {
    return Card(
      elevation: 0,
      color: theme.colorScheme.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      child: InkWell(
        onTap: _editBidding,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Анонси',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.edit_outlined,
                    size: 20,
                    color: theme.colorScheme.primary.withValues(alpha: 0.7),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (_bidding.isEmpty)
                Text(
                  'Натиснете, за да въведете анонсите',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                )
              else
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: _bidding.map((b) {
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        b.display,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                    );
                  }).toList(),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildResultCard(ThemeData theme) {
    return Card(
      elevation: 0,
      color: theme.colorScheme.surfaceContainerLowest,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Резултат',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                // На тесен телефон надписът минава на нов ред.
                Expanded(
                  child: Text('Взети взятки', style: theme.textTheme.bodyLarge),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_suit != null && _tricks != 6 + _level)
                      IconButton(
                        onPressed: () => setState(() {
                          _tricksEdited = false;
                          _syncTricks();
                        }),
                        icon: Icon(
                          Icons.refresh,
                          color: theme.colorScheme.primary,
                          size: 20,
                        ),
                        tooltip: 'Върни на =',
                      ),
                    IconButton.filledTonal(
                      icon: const Icon(Icons.remove),
                      onPressed: !_passedOut && _tricks > 0
                          ? () => _changeTricks(-1)
                          : null,
                    ),
                    SizedBox(
                      width: 68,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _passedOut ? '–' : '$_tricks',
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          if (_suit != null)
                            Text(
                              _differenceText(),
                              style: theme.textTheme.labelMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: _differenceColor(),
                              ),
                            ),
                        ],
                      ),
                    ),
                    IconButton.filledTonal(
                      icon: const Icon(Icons.add),
                      onPressed: !_passedOut && _tricks < 13
                          ? () => _changeTricks(1)
                          : null,
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Атака', style: theme.textTheme.bodyLarge),
                      if (_lead != null && !_canLead(_lead!))
                        Text(
                          'Не е в ръката на ${_leader.bgName}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.error,
                          ),
                        ),
                    ],
                  ),
                ),
                if (_lead != null)
                  IconButton(
                    onPressed: () => setState(() => _lead = null),
                    icon: const Icon(Icons.close, size: 20),
                    tooltip: 'Изчисти атаката',
                  ),
                OutlinedButton(
                  onPressed: _passedOut ? null : _pickLead,
                  child: Text(_lead == null ? 'Избери' : Deal.cardText(_lead!)),
                ),
              ],
            ),
            if (widget.showHcpField) ...[
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Divider(),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('HCP в NS', style: theme.textTheme.bodyLarge),
                        if (_hcpFromHiddenDeal)
                          Text(
                            'Празно = от картите',
                            style: theme.textTheme.bodySmall,
                          )
                        else if (_hcp == null)
                          Text(
                            'Въведете 0–40',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.error,
                            ),
                          )
                        else if (_deal != null &&
                            !_dealHidden &&
                            _hcp != _deal!.nsHcp)
                          Text(
                            'По картите: ${_deal!.nsHcp}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.error,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton.filledTonal(
                        icon: const Icon(Icons.remove),
                        onPressed: _hcp == 0 ? null : () => _changeHcp(-1),
                      ),
                      Container(
                        width: 68,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: TextField(
                          controller: _hcpController,
                          focusNode: _hcpFocus,
                          textAlign: TextAlign.center,
                          keyboardType: TextInputType.number,
                          textInputAction: TextInputAction.done,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(2),
                          ],
                          decoration: const InputDecoration(
                            hintText: '?',
                            isDense: true,
                            // Рамката и без това добавя по 4 px; повече реже числото.
                            contentPadding: EdgeInsets.symmetric(vertical: 8),
                          ),
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                          // Маркира старото число, за да се презапише.
                          onTap: () => _hcpController.selection = TextSelection(
                            baseOffset: 0,
                            extentOffset: _hcpController.text.length,
                          ),
                          onChanged: (text) {
                            final value = int.tryParse(text);
                            setState(
                              () => _hcp = value != null && value <= 40
                                  ? value
                                  : null,
                            );
                          },
                        ),
                      ),
                      IconButton.filledTonal(
                        icon: const Icon(Icons.add),
                        onPressed: _hcp == 40 ? null : () => _changeHcp(1),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
