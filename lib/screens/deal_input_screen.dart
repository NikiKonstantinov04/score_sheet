import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/models.dart';
import '../widgets/discard_guard.dart';
import '../widgets/game_colors.dart';
import '../widgets/keys.dart';

/// Въвеждане на картите: избира се ръка и се докосват картите ѝ.
/// Връща `(deal: null)`, ако картите са изчистени, и null при отказ.
class DealInputScreen extends StatefulWidget {
  final int boardNumber;
  final Deal? initialDeal;

  const DealInputScreen({
    super.key,
    required this.boardNumber,
    this.initialDeal,
  });

  @override
  State<DealInputScreen> createState() => _DealInputScreenState();
}

class _DealInputScreenState extends State<DealInputScreen> {
  static const _letters = ['N', 'E', 'S', 'W'];
  static const _suits = [Suit.spade, Suit.heart, Suit.diamond, Suit.club];

  late List<Direction?> _owners = List.of(
    widget.initialDeal?.owners ?? List.filled(52, null),
  );
  late final String _initial = _owners.join();
  Direction _hand = Direction.north;

  @override
  void initState() {
    super.initState();
    _initial; // изчислява се преди първата промяна
  }

  int _count(Direction hand) => _owners.where((o) => o == hand).length;

  int get _missing => _owners.where((o) => o == null).length;

  bool get _canSave => _missing == 0 || _missing == 52;

  void _toggle(int card) {
    setState(() {
      if (_owners[card] == _hand) {
        _owners[card] = null;
        return;
      }
      _owners[card] = _hand;

      final open = Direction.values.where((d) => _count(d) < 13).toList();
      if (open.length == 1) {
        // Останалите карти са за последната ръка.
        _owners = [for (final o in _owners) o ?? open.single];
      } else {
        // Пълна ръка – минаваме на следващата непълна.
        while (!open.contains(_hand)) {
          _hand = Direction.values[(_hand.index + 1) % 4];
        }
      }
    });
  }

  void _save() {
    if (!_canSave) return;
    final Deal? deal = _missing == 0 ? Deal(_owners.cast<Direction>()) : null;
    Navigator.of(context).pop((deal: deal));
  }

  /// Enter записва, освен ако с Tab е избрана карта или бутон.
  KeyEventResult _onKey(FocusNode page, KeyEvent event) {
    if (event is! KeyDownEvent || !isEnter(event) || !page.hasPrimaryFocus) {
      return KeyEventResult.ignored;
    }
    _save();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    return FocusScope(
      autofocus: true,
      onKeyEvent: _onKey,
      child: Scaffold(
        appBar: AppBar(
          title: Text('Карти – борд ${widget.boardNumber}'),
          centerTitle: true,
          actions: [
            TextButton(
              onPressed: _missing == 52
                  ? null
                  : () => setState(() {
                      _owners = List.filled(52, null);
                      _hand = Direction.north;
                    }),
              child: const Text('Изчисти'),
            ),
          ],
        ),
        body: DiscardGuard(
          dirty: _owners.join() != _initial,
          child: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: SizedBox(
                    width: double.infinity,
                    child: SegmentedButton<Direction>(
                      showSelectedIcon: false,
                      segments: [
                        for (final d in Direction.values)
                          ButtonSegment(
                            value: d,
                            label: Text('${_letters[d.index]} ${_count(d)}'),
                          ),
                      ],
                      selected: {_hand},
                      onSelectionChanged: (s) =>
                          setState(() => _hand = s.first),
                    ),
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: LayoutBuilder(
                      builder: (context, constraints) => Column(
                        children: [
                          for (final suit in _suits)
                            _buildSuit(suit, constraints.maxWidth),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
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
              onPressed: _canSave ? _save : null,
              child: Text(
                _canSave ? 'ЗАПАЗИ КАРТИТЕ' : 'Остават $_missing карти',
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSuit(Suit suit, double width) {
    const symbolWidth = 28.0;
    // На телефон боята е на два реда, за да се уцелват картите с пръст.
    final perRow = width >= 600 ? 13 : 7;
    final cardWidth = ((width - symbolWidth) / perRow).floorToDouble();

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          SizedBox(
            width: symbolWidth,
            child: Text(
              suit.symbol,
              style: TextStyle(fontSize: 22, color: suitColor(context, suit)),
            ),
          ),
          Expanded(
            child: Wrap(
              children: [
                for (var rank = 12; rank >= 0; rank--)
                  SizedBox(
                    width: cardWidth,
                    height: 44,
                    child: _buildCard(suit, rank),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCard(Suit suit, int rank) {
    final colors = Theme.of(context).colorScheme;
    final card = Deal.cardIndex(suit, rank);
    final owner = _owners[card];
    final mine = owner == _hand;
    final taken = owner != null && !mine;
    final enabled = mine || (owner == null && _count(_hand) < 13);
    final label = Deal.ranks[rank] == 'T' ? '10' : Deal.ranks[rank];

    return Padding(
      padding: const EdgeInsets.all(2),
      child: Semantics(
        button: true,
        enabled: enabled,
        selected: mine,
        label:
            '${suit.symbol}$label'
            '${owner == null ? '' : ', ${owner.bgName}'}',
        excludeSemantics: true,
        onTap: enabled ? () => _toggle(card) : null,
        child: Material(
          key: ValueKey('${suit.name}$rank'),
          color: mine
              ? colors.primary
              : taken
              ? colors.surfaceContainerHighest.withValues(alpha: 0.5)
              : colors.surfaceContainerLowest,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: BorderSide(
              color: mine ? colors.primary : colors.outlineVariant,
            ),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: enabled ? () => _toggle(card) : null,
            child: Center(
              child: Text(
                // Чужда карта показва и ръката, в която е.
                taken ? '$label\n${_letters[owner.index]}' : label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: taken ? 12 : 17,
                  height: 1.1,
                  fontWeight: FontWeight.bold,
                  color: mine
                      ? colors.onPrimary
                      : taken
                      ? colors.onSurfaceVariant
                      : colors.onSurface,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
