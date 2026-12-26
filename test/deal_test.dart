import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:score_sheet/app.dart';
import 'package:score_sheet/models/models.dart';
import 'package:score_sheet/screens/deal_input_screen.dart';
import 'package:score_sheet/screens/game_input_screen.dart';
import 'package:score_sheet/screens/match_screen.dart';
import 'package:score_sheet/scoring/scoring.dart';
import 'package:score_sheet/services/double_dummy.dart';
import 'package:score_sheet/services/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  // Раздаванията и резултатите са от examples/hands.cpp на DDS 2.9.0.
  final deal1 = Deal.tryParse(
    'N:QJ6.K652.J85.T98 873.J97.AT764.Q4 K5.T83.KQ9.A7652 AT942.AQ4.32.KJ3',
  )!;
  final deal3 = Deal.tryParse(
    'N:73.QJT.AQ54.T752 QT6.876.KJ9.AQ84 5.A95432.7632.K6 AKJ9842.K.T8.J93',
  )!;

  Game game(int board, {Deal? deal}) => Game(
    board: Board.auto(board),
    contract: Contract(level: 2, suit: Suit.spade),
    declarer: Direction.west,
    tricksWon: 7,
    deal: deal,
  );

  void setSize(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Finder card(int index) =>
      find.byKey(ValueKey('${Suit.values[index ~/ 13].name}${index % 13}'));

  Future<void> tapCard(WidgetTester tester, int index) async {
    await tester.ensureVisible(card(index));
    await tester.tap(card(index));
    await tester.pump();
  }

  /// Изчаква истинския isolate с DDS.
  Future<void> waitForAnalysis(WidgetTester tester) async {
    for (var i = 0; i < 100; i++) {
      await tester.pump();
      if (find.text('Изчислява се…').evaluate().isEmpty) return;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
    }
    fail('Анализът не приключи');
  }

  group('Double dummy', () {
    test('таблица и par по посока и цвят', () async {
      final r = await analyseDoubleDummy(deal3, Board.auto(1));
      expect(r.tricks(Direction.west, Suit.spade), 10);
      expect(r.tricks(Direction.north, Suit.heart), 9);
      expect(r.tricks(Direction.south, Suit.diamond), 8);
      expect(r.tricks(Direction.east, Suit.club), 9);
      expect(r.tricks(Direction.north, Suit.noTrump), 4);

      expect(r.parScore, -300);
      final par = r.parContracts.single;
      expect(par.contract.level, 5);
      expect(par.contract.suit, Suit.heart);
      expect(par.contract.doubled, isTrue);
      expect((par.side, par.difference), ('NS', -2));
    });

    test('зоната на борда променя par', () async {
      // Борд 2: NS в зона – защитата с две паднали вече не си струва.
      final r = await analyseDoubleDummy(deal3, Board.auto(2));
      expect(r.parScore, -420);
      final par = r.parContracts.single;
      expect((par.contract.level, par.contract.suit), (4, Suit.spade));
      expect((par.side, par.difference), ('EW', 0));

      // Борд 3: EW в зона – геймът им е 620, защитата остава 300.
      final r3 = await analyseDoubleDummy(deal3, Board.auto(3));
      expect(r3.parScore, -300);
    });
  });

  group('Въвеждане на карти', () {
    late ({Deal? deal})? result;

    Future<void> open(WidgetTester tester, {Deal? initial}) async {
      result = null;
      setSize(tester, const Size(360, 640));
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) =>
                      DealInputScreen(boardNumber: 1, initialDeal: initial),
                ),
              ),
              child: const Text('отвори'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('отвори'));
      await tester.pumpAndSettle();
    }

    testWidgets('39 докосвания, четвъртата ръка се попълва сама', (
      tester,
    ) async {
      await open(tester);
      for (final hand in Direction.values.take(3)) {
        for (var i = 0; i < 52; i++) {
          if (deal1.owners[i] == hand) await tapCard(tester, i);
        }
      }
      await tester.tap(find.text('ЗАПАЗИ КАРТИТЕ'));
      await tester.pumpAndSettle();
      expect(result!.deal, deal1);
    });

    testWidgets('непълно не се записва, чужда карта не се взима', (
      tester,
    ) async {
      await open(tester);
      await tapCard(tester, 0);
      expect(find.text('Остават 51 карти'), findsOneWidget);
      await tester.tap(find.text('Остават 51 карти'));
      await tester.pumpAndSettle();
      expect(result, isNull);

      await tester.tap(find.text('E 0'));
      await tester.pump();
      await tapCard(tester, 0);
      expect(find.text('N 1'), findsOneWidget);
      expect(find.text('E 0'), findsOneWidget);
    });

    testWidgets('размяна на карта в пълно раздаване', (tester) async {
      await open(tester, initial: deal1);
      final nCard = deal1.owners.indexOf(Direction.north);
      final wCard = deal1.owners.indexOf(Direction.west);
      await tapCard(tester, nCard);
      await tester.tap(find.text('W 13'));
      await tester.pump();
      await tapCard(tester, wCard);
      await tapCard(tester, nCard);
      await tester.tap(find.text('ЗАПАЗИ КАРТИТЕ'));
      await tester.pumpAndSettle();
      expect(result!.deal!.owners[nCard], Direction.west);
      expect(result!.deal!.owners[wCard], Direction.north);
    });

    testWidgets('„Изчисти“ връща борд без карти', (tester) async {
      await open(tester, initial: deal1);
      await tester.tap(find.text('Изчисти'));
      await tester.pump();
      await tester.tap(find.text('ЗАПАЗИ КАРТИТЕ'));
      await tester.pumpAndSettle();
      expect(result, isNotNull);
      expect(result!.deal, isNull);
    });
  });

  for (final size in const [Size(360, 740), Size(1366, 768)]) {
    testWidgets('Картата показва анализа при ${size.width}', (tester) async {
      setSize(tester, size);
      await tester.pumpWidget(const BridgeScoreApp());
      await tester.pumpAndSettle();
      tester
          .state<NavigatorState>(find.byType(Navigator).first)
          .push(
            MaterialPageRoute<void>(
              builder: (_) =>
                  GameInputScreen(existingGame: game(1, deal: deal1)),
            ),
          );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.scrollUntilVisible(
        find.text('Разпределение'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await waitForAnalysis(tester);
      await tester.pumpAndSettle();
      expect(find.text('Par: 2♠ EW = (NS -110)'), findsOneWidget);
      expect(
        find.textContaining('Взети 7, възможни 8 (-1)', findRichText: true),
        findsOneWidget,
      );
    });
  }

  testWidgets('Отборно: „Върни“ не изтрива картите на другата маса', (
    tester,
  ) async {
    setSize(tester, const Size(1366, 900));
    // Маса 2 е като след QR – без карти.
    final table1 = Match(initialGames: [game(1, deal: deal1)]);
    final table2 = Match(initialGames: [game(1)]);
    await tester.pumpWidget(
      MaterialApp(
        home: MatchScreen(
          mode: MatchMode.teamMatch,
          existingTable1: table1,
          existingTable2: table2,
          savedMatchId: '1',
          savedMatchName: 'Отборен',
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Маса 2'));
    await tester.pumpAndSettle();
    await tester.drag(find.byKey(const Key('game_1')), const Offset(-1200, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Изтрий').last);
    await tester.pumpAndSettle();
    expect(table2.games, isEmpty);
    await tester.tap(find.text('Върни'));
    await tester.pumpAndSettle();
    expect(table2.games, hasLength(1));
    expect(table1.games.single.deal, deal1);
  });

  testWidgets('Отборно: картите важат и за двете маси', (tester) async {
    setSize(tester, const Size(1366, 900));
    final table1 = Match(
      initialGames: [
        game(1, deal: deal1),
        game(2),
      ],
    );
    final table2 = Match(initialGames: [game(1), game(2)]);
    await tester.pumpWidget(
      MaterialApp(
        home: MatchScreen(
          mode: MatchMode.teamMatch,
          existingTable1: table1,
          existingTable2: table2,
          savedMatchId: '1',
          savedMatchName: 'Отборен',
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Маса 2'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('game_1')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await waitForAnalysis(tester);
    expect(find.textContaining('Par: 2♠ EW'), findsOneWidget);

    await tester.tap(find.text('ЗАПАЗИ РЕЗУЛТАТА'));
    await tester.pumpAndSettle();
    final data = await StorageService.loadMatchData('1');
    for (final table in ['table1', 'table2']) {
      final saved = Match.fromJson(data![table] as Map<String, dynamic>);
      expect(saved.getGameByBoardNumber(1)!.deal, deal1, reason: table);
      expect(saved.getGameByBoardNumber(2)!.deal, isNull, reason: table);
    }
  });
}
