import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../models/models.dart';
import '../services/double_dummy.dart';
import '../services/image_file.dart';
import 'auction_table.dart';
import 'contract_text.dart';
import 'deal_diagram.dart';
import 'game_colors.dart';

/// Бордът за споделяне: диаграмата, а под нея изиграното на всяка маса.
/// Винаги е в светла тема и без бележката, защото тя е лична.
class BoardImage extends StatelessWidget {
  final Deal deal;

  /// Една игра в каре и до две, с номера на масата, при отборно.
  final List<({int? table, Game game})> games;

  /// Резултатът в IMP, напр. „IMP NS: +4“; null, ако още го няма.
  final String? summary;

  /// null, ако анализът не е успял.
  final DoubleDummy? result;

  const BoardImage({
    super.key,
    required this.deal,
    required this.games,
    required this.summary,
    required this.result,
  });

  static const width = 400.0;

  static final _theme = ThemeData(
    fontFamilyFallback: suitFonts,
    colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2E7D32)),
  );

  @override
  Widget build(BuildContext context) => MediaQuery.withNoTextScaling(
    child: Theme(
      data: _theme,
      child: Material(
        color: Colors.white,
        child: SizedBox(
          width: width,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 12,
              children: [
                DealDiagram(
                  deal: deal,
                  board: games.first.game.board,
                  result: result,
                  failed: result == null,
                  games: [for (final entry in games) entry.game],
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 16,
                  children: [
                    for (final (:table, :game) in games)
                      Expanded(child: _buildGame(table, game)),
                  ],
                ),
                if (summary != null)
                  Text(
                    summary!,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _buildGame(int? table, Game game) => Column(
    spacing: 4,
    children: [
      if (table != null)
        Text(
          'Маса $table',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          spacing: 12,
          children: [
            GameText(game, passText: 'Всички пас'),
            Text('NS ${signedText(game.nsScore)}'),
          ],
        ),
      ),
      if (game.lead case final lead?) Text('Атака ${Deal.cardText(lead)}'),
      if (game.bidding.isNotEmpty)
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 220),
          child: AuctionTable(dealer: game.board.dealer, bidding: game.bidding),
        ),
    ],
  );
}

/// Преглед на [BoardImage] с бутони за споделяне и запис във файл.
class BoardImageDialog extends StatefulWidget {
  final Deal deal;
  final List<({int? table, Game game})> games;
  final String? summary;

  const BoardImageDialog({
    super.key,
    required this.deal,
    required this.games,
    required this.summary,
  });

  @override
  State<BoardImageDialog> createState() => _BoardImageDialogState();
}

class _BoardImageDialogState extends State<BoardImageDialog> {
  final _imageKey = GlobalKey();
  DoubleDummy? _result;
  bool _ready = false; // анализът е приключил, успешно или не
  bool _busy = false;
  String? _error;

  Board get _board => widget.games.first.game.board;

  @override
  void initState() {
    super.initState();
    _analyse();
  }

  Future<void> _analyse() async {
    try {
      _result = await analyseDoubleDummy(widget.deal, _board);
    } catch (_) {
      // Картинката остава без анализа.
    }
    if (mounted) setState(() => _ready = true);
  }

  Future<Uint8List> _render() async {
    final boundary =
        _imageKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 3);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }

  /// Затваря прегледа, ако [send] е свършило работа.
  Future<void> _run(Future<bool> Function(Uint8List bytes) send) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    var done = false;
    try {
      done = await send(await _render());
    } catch (e) {
      _error = 'Не успя: $e';
    }
    if (!mounted) return;
    if (done) return Navigator.pop(context);
    setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = _ready && !_busy;
    return AlertDialog(
      insetPadding: const EdgeInsets.all(16),
      contentPadding: const EdgeInsets.all(8),
      scrollable: true,
      title: const Text('Борд като картинка'),
      content: SizedBox(
        width: BoardImage.width,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_ready)
              FittedBox(
                child: RepaintBoundary(
                  key: _imageKey,
                  child: BoardImage(
                    deal: widget.deal,
                    games: widget.games,
                    summary: widget.summary,
                    result: _result,
                  ),
                ),
              )
            else
              const Padding(
                padding: EdgeInsets.all(32),
                child: CircularProgressIndicator(),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Отказ'),
        ),
        TextButton(
          onPressed: enabled
              ? () => _run((bytes) => savePng(bytes, _board.number))
              : null,
          child: const Text('Запази'),
        ),
        TextButton(
          onPressed: enabled
              ? () => _run((bytes) async {
                  await sharePng(bytes, _board.number);
                  return true;
                })
              : null,
          child: const Text('Сподели'),
        ),
      ],
    );
  }
}
