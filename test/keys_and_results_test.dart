import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:score_sheet/app.dart';
import 'package:score_sheet/models/models.dart';
import 'package:score_sheet/screens/match_screen.dart';
import 'package:score_sheet/screens/results_screen.dart';
import 'package:score_sheet/scoring/scoring.dart';
import 'package:score_sheet/services/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  void setSize(WidgetTester tester, Size size) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await tester.pumpAndSettle();
  }

  Future<void> click(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  /// Стига до „Нова игра“ през цялото приложение.
  Future<void> openNewGame(WidgetTester tester) async {
    setSize(tester, const Size(1366, 768));
    await tester.pumpWidget(const BridgeScoreApp());
    await tester.pumpAndSettle();
    await click(tester, find.text('Започни нов мач'));
    await click(tester, find.text('ДОБАВИ БОРД'));
    // Enter приема името на мача.
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.text('Нова игра'), findsOneWidget);
  }

  testWidgets('Клавиши: ниво, HCP, Enter записва', (tester) async {
    await openNewGame(tester);
    await press(tester, LogicalKeyboardKey.digit4);
    await click(tester, find.text('♠'));
    expect(find.textContaining('4♠ от Север, 10 взятки'), findsOneWidget);

    // Без HCP Enter не записва, а праща в полето.
    await press(tester, LogicalKeyboardKey.enter);
    expect(find.text('Нова игра'), findsOneWidget);

    // Цифра в полето за HCP не сменя нивото.
    await press(tester, LogicalKeyboardKey.digit2);
    expect(find.textContaining('4♠ от Север'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '24');
    await tester.pumpAndSettle();

    // След клик извън полето цифрите пак са за нивото.
    await click(tester, find.text('Резултат'));
    await tester.sendKeyEvent(LogicalKeyboardKey.numpad3, character: '3');
    await tester.pumpAndSettle();
    expect(find.textContaining('3♠ от Север'), findsOneWidget);

    await press(tester, LogicalKeyboardKey.enter);
    expect(find.text('Нова игра'), findsNothing);
    final id = (await StorageService.getAllSavedMatches()).single.id;
    final data = await StorageService.loadMatchData(id);
    final game = Match.fromJson(data!['singleMatch'] as Map<String, dynamic>)
        .games
        .single;
    expect(game.contract!.level, 3);
    expect(game.hcp, 24);
  });

  testWidgets('Клавиши: Enter натиска бутона, избран с Tab', (tester) async {
    await openNewGame(tester);
    await click(tester, find.text('♠'));
    await tester.enterText(find.byType(TextField), '20');
    Focus.of(tester.element(find.text('Контра'))).requestFocus();
    await tester.pumpAndSettle();
    await press(tester, LogicalKeyboardKey.enter);
    expect(find.text('Нова игра'), findsOneWidget);
    expect(find.textContaining('1♠ X от'), findsOneWidget);
  });

  testWidgets('Клавиши: Esc връща и пита при промени', (tester) async {
    await openNewGame(tester);
    await click(tester, find.text('Анонси'));
    await press(tester, LogicalKeyboardKey.digit1);
    await click(tester, find.text('♠'));
    expect(find.text('1♠'), findsOneWidget);
    // Незавършен търг не се записва с Enter.
    await press(tester, LogicalKeyboardKey.enter);
    expect(find.text('ЗАВЪРШЕТЕ ТЪРГА (3 ПАСА)'), findsOneWidget);
    for (var i = 0; i < 3; i++) {
      await click(tester, find.text('Pass').last);
    }
    await press(tester, LogicalKeyboardKey.enter);
    expect(find.textContaining('1♠ от Север'), findsOneWidget);

    await press(tester, LogicalKeyboardKey.escape);
    expect(find.text('Незаписани промени'), findsOneWidget);
    // Втори Esc затваря само въпроса.
    await press(tester, LogicalKeyboardKey.escape);
    expect(find.text('Незаписани промени'), findsNothing);
    expect(find.text('Нова игра'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.escape);
    await click(tester, find.text('Излез без запис'));
    expect(find.text('ДОБАВИ БОРД'), findsOneWidget);

    await press(tester, LogicalKeyboardKey.escape);
    expect(find.text('Започни нов мач'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.escape); // на началния нищо
    expect(find.text('Започни нов мач'), findsOneWidget);
  });

  Match lost(int board) => Match()
    ..addGame(
      Game(
        board: Board.auto(board),
        contract: Contract(level: 7, suit: Suit.heart),
        declarer: Direction.north,
        tricksWon: 0,
        hcp: 40,
      ),
    );

  for (final mode in MatchMode.values) {
    testWidgets('Голям резултат на тесен телефон (${mode.name})', (
      tester,
    ) async {
      // Буквите на тестовия шрифт са по-широки от истинските.
      setSize(tester, const Size(400, 700));
      final kare = mode == MatchMode.singleTable;
      final other = Match()..addGame(Game.passedOut(board: Board.auto(2)));
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData.dark(),
          home: MatchScreen(
            mode: mode,
            existingSingleMatch: kare ? lost(2) : null,
            existingTable1: kare ? null : lost(2),
            existingTable2: kare ? null : other,
          ),
        ),
      );
      final score = kare ? 22 : 16; // −1300 − 2000 и −1300 − 0
      expect(find.text('-$score'), findsOneWidget);
      expect(find.text('+$score'), findsOneWidget);
      // В тъмна тема е по-светлото червено.
      expect(
        tester.widget<Text>(find.text('-$score')).style!.color,
        Colors.red.shade400,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Резултатите показват зоната', (tester) async {
    setSize(tester, const Size(1366, 768));
    final match = Match();
    for (final n in [1, 2, 3, 4]) {
      match.addGame(Game.passedOut(board: Board.auto(n), hcp: 20));
    }
    for (final kare in [true, false]) {
      await tester.pumpWidget(
        MaterialApp(
          home: ResultsScreen(
            mode: kare ? MatchMode.singleTable : MatchMode.teamMatch,
            singleMatch: match,
            table1: match,
            table2: match,
          ),
        ),
      );
      expect(find.text('Зона'), findsOneWidget);
      for (final zone in ['Никой', 'NS', 'EW', 'Всички']) {
        expect(find.text(zone), findsOneWidget);
      }
    }
  });
}
