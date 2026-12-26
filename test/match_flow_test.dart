import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:score_sheet/models/models.dart';
import 'package:score_sheet/screens/load_match_screen.dart';
import 'package:score_sheet/screens/match_screen.dart';
import 'package:score_sheet/scoring/scoring.dart';
import 'package:score_sheet/services/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Game game(int board) => Game(
    board: Board.auto(board),
    contract: Contract(level: 1, suit: Suit.spade),
    declarer: Direction.north,
    tricksWon: 7,
    hcp: 20,
  );

  Future<void> save(Match match) => StorageService.saveMatch(
    id: '1',
    mode: MatchMode.singleTable,
    singleMatch: match,
    table1: null,
    table2: null,
    name: 'Стар',
  );

  Future<List<int>> savedBoards() async {
    final data = await StorageService.loadMatchData('1');
    return Match.fromJson(data!['singleMatch'] as Map<String, dynamic>).games
        .map((g) => g.board.number)
        .toList();
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  Future<void> openMatch(WidgetTester tester, Match match, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await save(match);
    await tester.pumpWidget(
      MaterialApp(
        home: MatchScreen(
          mode: MatchMode.singleTable,
          existingSingleMatch: match,
          savedMatchId: '1',
          savedMatchName: 'Стар',
        ),
      ),
    );
  }

  for (final size in const [Size(1366, 768), Size(400, 860)]) {
    testWidgets('Запази и следващ борд, после назад (${size.width})', (
      tester,
    ) async {
      final match = Match()..addGame(game(2));
      await openMatch(tester, match, size);

      // Първи свободен е 1, следващият след него е 3, защото 2 е игран.
      await tapText(tester, 'ДОБАВИ БОРД');
      await tapText(tester, '♠');
      await tester.enterText(find.byType(TextField), '22');
      await tester.pumpAndSettle();
      await tapText(tester, 'ЗАПАЗИ И СЛЕДВАЩ БОРД');

      expect(find.text('Нова игра'), findsOneWidget);
      expect(find.text('Зона: Изток-Запад'), findsOneWidget); // борд 3
      expect(await savedBoards(), [1, 2]);

      // Без промени назад не пита.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Незаписани промени'), findsNothing);
      expect(find.text('ДОБАВИ БОРД'), findsOneWidget);
    });
  }

  testWidgets('Назад с промени пита', (tester) async {
    await openMatch(tester, Match(), const Size(1366, 768));
    await tapText(tester, 'ДОБАВИ БОРД');
    await tapText(tester, '♠');

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tapText(tester, 'Остани');
    expect(find.text('Нова игра'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tapText(tester, 'Излез без запис');
    expect(find.text('Нова игра'), findsNothing);
    expect(await savedBoards(), isEmpty);
  });

  testWidgets('Анонси: назад с промени пита', (tester) async {
    await openMatch(tester, Match(), const Size(1366, 768));
    await tapText(tester, 'ДОБАВИ БОРД');
    await tapText(tester, 'Анонси');
    await tapText(tester, 'Pass');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Незаписани промени'), findsOneWidget);
  });

  testWidgets('Изтрит борд се връща с „Върни“', (tester) async {
    final match = Match()
      ..addGame(game(1))
      ..addGame(game(2));
    await openMatch(tester, match, const Size(400, 860));

    await tester.drag(find.byType(Dismissible).first, const Offset(-390, 0));
    await tester.pumpAndSettle();
    await tapText(tester, 'Изтрий');
    expect(await savedBoards(), [2]);

    await tapText(tester, 'Върни');
    expect(await savedBoards(), [1, 2]);
    expect(find.byType(Dismissible), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('„Изтрий всички игри“ се връща с „Върни“', (tester) async {
    final match = Match()
      ..addGame(game(1))
      ..addGame(game(2));
    await openMatch(tester, match, const Size(400, 860));

    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tapText(tester, 'Изтрий всички игри');
    await tapText(tester, 'Изтрий');
    expect(find.text('Всички игри са изтрити'), findsOneWidget);
    expect(await savedBoards(), isEmpty);

    await tapText(tester, 'Върни');
    expect(await savedBoards(), [1, 2]);
    expect(find.byType(Dismissible), findsNWidgets(2));
  });

  testWidgets('Затваряне на прозореца с промени пита веднъж', (tester) async {
    await openMatch(tester, Match(), const Size(1366, 768));
    expect(await tester.binding.handleRequestAppExit(), AppExitResponse.exit);

    // Промени има и в борда, и в анонсите над него.
    await tapText(tester, 'ДОБАВИ БОРД');
    await tapText(tester, '♠');
    await tapText(tester, 'Анонси');
    await tapText(tester, 'Pass');

    for (final (button, response) in [
      ('Остани', AppExitResponse.cancel),
      ('Излез без запис', AppExitResponse.exit),
    ]) {
      final exit = tester.binding.handleRequestAppExit();
      await tester.pumpAndSettle();
      expect(find.text('Незаписани промени'), findsOneWidget);
      // Второ натискане на X не отваря втори въпрос.
      expect(
        await tester.binding.handleRequestAppExit(),
        AppExitResponse.cancel,
      );
      await tapText(tester, button);
      expect(await exit, response);
      expect(find.text('Незаписани промени'), findsNothing);
    }
  });

  testWidgets('Преименуване пази данните; отказано изтриване пази реда', (
    tester,
  ) async {
    await save(Match()..addGame(game(5)));
    await tester.pumpWidget(const MaterialApp(home: LoadMatchScreen()));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Преименувай'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Нов');
    await tapText(tester, 'Запази');
    expect(find.text('Нов'), findsOneWidget);
    expect(find.text('Стар'), findsNothing);
    expect(await savedBoards(), [5]);

    await tester.drag(find.byType(Dismissible), const Offset(-700, 0));
    await tester.pumpAndSettle();
    await tapText(tester, 'Отказ');
    expect(find.text('Нов'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
