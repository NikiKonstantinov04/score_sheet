import 'dart:ui' show AppExitResponse;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
      await tapText(tester, 'N');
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

  for (final mode in MatchMode.values) {
    testWidgets('Списък: един ред на борд на телефон (${mode.name})', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final deal = Deal.tryParse(
        'N:QJ6.K652.J85.T98 873.J97.AT764.Q4 K5.T83.KQ9.A7652 AT942.AQ4.32.KJ3',
      )!;
      Game played(int board, int level, int tricks, {Deal? deal}) => Game(
        board: Board.auto(board),
        contract: Contract(level: level, suit: Suit.noTrump, redoubled: true),
        declarer: Direction.west,
        tricksWon: tricks,
        hcp: 20,
        deal: deal,
      );
      final match = Match(
        initialGames: [
          played(1, 3, 9),
          played(2, 3, 11, deal: deal),
          played(3, 7, 0),
          Game.passedOut(board: Board.auto(4), hcp: 20),
        ],
      );
      final kare = mode == MatchMode.singleTable;
      await tester.pumpWidget(
        MaterialApp(
          home: MatchScreen(
            mode: mode,
            existingSingleMatch: kare ? match : null,
            existingTable1: kare ? null : match,
            existingTable2: kare ? null : Match(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      for (final text in ['=', '+2', '-13', 'Всички пас']) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      for (var board = 1; board <= 4; board++) {
        expect(
          tester.getSize(find.byKey(Key('game_$board'))).height,
          lessThanOrEqualTo(56),
          reason: 'борд $board',
        );
      }
      // Картите са известни само за борд 2.
      expect(find.byTooltip('Hand'), findsOneWidget);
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
    await tapText(tester, 'Още');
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

  testWidgets('QR импорт: показва съдържанието и се връща с „Върни“', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(500, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: MatchScreen(
          mode: MatchMode.teamMatch,
          existingTable1: Match()..addGame(game(5)),
          existingTable2: Match(),
          savedMatchId: '1',
          savedMatchName: 'Отборен',
        ),
      ),
    );
    Future<List<int>> table1() async {
      final data = await StorageService.loadMatchData('1');
      return Match.fromJson(data!['table1'] as Map<String, dynamic>).games
          .map((g) => g.board.number)
          .toList();
    }

    final state = tester.state(find.byType(MatchScreen)) as dynamic;
    state.importQr('BS2;2;8:P;1:3NS9;3:4HXE10');
    await tester.pumpAndSettle();
    expect(find.text('В кода: маса 2, 3 борда, от 1 до 8.'), findsOneWidget);
    await tester.tap(find.widgetWithText(ListTile, 'Маса 1'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Презапиши');
    expect(await table1(), [1, 3, 8]);

    await tapText(tester, 'Върни');
    expect(await table1(), [5]);

    state.importQr('BS2;1;1:3NS9H999999');
    await tester.pumpAndSettle();
    expect(find.text('Невалиден QR код'), findsOneWidget);
  });

  testWidgets('Маса се пренася с копиран текст', (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    String? clipboard;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard = (call.arguments as Map)['text'] as String;
      }
      return call.method == 'Clipboard.getData' ? {'text': ?clipboard} : null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: MatchScreen(
          mode: MatchMode.teamMatch,
          existingTable1: Match()
            ..addGame(game(1))
            ..addGame(game(5)),
          existingTable2: Match(),
          savedMatchId: '1',
          savedMatchName: 'Отборен',
        ),
      ),
    );

    Future<void> paste() async {
      await tester.tap(find.byTooltip('Обмен на маса'));
      await tester.pumpAndSettle();
      await tapText(tester, 'Постави копиран код');
    }

    clipboard = 'друг текст';
    await paste();
    expect(find.text('Копираният текст не е код на маса'), findsOneWidget);

    await tester.tap(find.byTooltip('Обмен на маса'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Изпрати данни');
    await tester.tap(find.widgetWithText(ListTile, 'Маса 1'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Копирай като текст');
    expect(clipboard, 'BS2;1;1:1SN7H20;5:1SN7H20');

    // Пренесен на два реда по средата на борд.
    clipboard = ' BS2;1;1:1SN7H2\n0;5:1SN7H20\n';
    await paste();
    expect(find.text('В кода: маса 1, 2 борда, от 1 до 5.'), findsOneWidget);
    await tester.tap(find.widgetWithText(ListTile, 'Маса 2'));
    await tester.pumpAndSettle();
    final data = await StorageService.loadMatchData('1');
    final table2 = Match.fromJson(data!['table2'] as Map<String, dynamic>);
    expect(table2.games.map((g) => (g.board.number, g.hcp)), [
      (1, 20),
      (5, 20),
    ]);
  });

  testWidgets('Каре се пренася с копиран текст и се връща с „Върни“', (
    tester,
  ) async {
    String? clipboard;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        clipboard = (call.arguments as Map)['text'] as String;
      }
      return call.method == 'Clipboard.getData' ? {'text': ?clipboard} : null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await openMatch(
      tester,
      Match()
        ..addGame(game(1))
        ..addGame(game(5)),
      const Size(360, 740),
    );

    Future<void> exchange(String option) async {
      await tester.tap(find.byTooltip('Обмен на мача'));
      await tester.pumpAndSettle();
      await tapText(tester, option);
    }

    await exchange('Изпрати данни');
    expect(find.text('QR код за мача'), findsOneWidget);
    await tapText(tester, 'Копирай като текст');
    expect(clipboard, 'BS2;0;1:1SN7H20;5:1SN7H20');

    clipboard = 'BS2;0;2:3SS9H25;3:PH18;7:P';
    await exchange('Постави копиран код');
    expect(
      find.textContaining('В кода: каре, 3 борда, от 2 до 7.'),
      findsOneWidget,
    );
    expect(find.textContaining('бордове тук (2) ще се заменят'), findsOne);
    await tapText(tester, 'Отказ');
    expect(await savedBoards(), [1, 5]);

    await exchange('Постави копиран код');
    await tapText(tester, 'Презапиши');
    expect(await savedBoards(), [2, 3, 7]);
    await tapText(tester, 'Върни');
    expect(await savedBoards(), [1, 5]);

    clipboard = 'BS2;1;2:3NS9';
    await exchange('Постави копиран код');
    expect(
      find.text('Кодът е от отборен мач и не може да се внесе в каре'),
      findsOneWidget,
    );
    expect(await savedBoards(), [1, 5]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Код от каре не влиза в отборен мач', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MatchScreen(
          mode: MatchMode.teamMatch,
          existingTable1: Match(),
          existingTable2: Match(),
          savedMatchId: '1',
          savedMatchName: 'Отборен',
        ),
      ),
    );
    final state = tester.state(find.byType(MatchScreen)) as dynamic;
    state.importQr('BS2;0;1:3NS9H25');
    await tester.pumpAndSettle();
    expect(
      find.text('Кодът е от каре и не може да се внесе в отборен мач'),
      findsOneWidget,
    );
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('QR импорт на двете маси не губи картите', (tester) async {
    tester.view.physicalSize = const Size(500, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final deal = Deal.tryParse(
      'N:QJ6.K652.J85.T98 873.J97.AT764.Q4 K5.T83.KQ9.A7652 AT942.AQ4.32.KJ3',
    )!;
    await tester.pumpWidget(
      MaterialApp(
        home: MatchScreen(
          mode: MatchMode.teamMatch,
          // Борд 7 е от PBN, а картите на борд 5 са въведени на ръка.
          existingTable1: Match()
            ..addGame(game(5).withDeal(deal))
            ..importedDeals[7] = deal,
          existingTable2: Match()..importedDeals[7] = deal,
          savedMatchId: '1',
          savedMatchName: 'Отборен',
        ),
      ),
    );
    final state = tester.state(find.byType(MatchScreen)) as dynamic;
    for (final table in [1, 2]) {
      state.importQr('BS2;$table;5:3NS9;7:P');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, 'Маса $table'));
      await tester.pumpAndSettle();
      if (table == 1) await tapText(tester, 'Презапиши');
    }

    final data = await StorageService.loadMatchData('1');
    final table1 = Match.fromJson(data!['table1'] as Map<String, dynamic>);
    expect(table1.games.map((g) => g.board.number), [5, 7]);
    expect(table1.dealFor(5), deal);
    expect(table1.dealFor(7), deal);
  });

  testWidgets('Повреден запис показва съобщение', (tester) async {
    SharedPreferences.setMockInitialValues({'match_1': '{oops'});
    await tester.pumpWidget(const MaterialApp(home: LoadMatchScreen()));
    await tester.pumpAndSettle();
    await tapText(tester, 'Повреден запис');
    expect(
      find.text('Мачът е повреден и не може да се отвори'),
      findsOneWidget,
    );
  });

  testWidgets('Затваряне на прозореца с промени пита веднъж', (tester) async {
    await openMatch(tester, Match(), const Size(1366, 768));
    expect(await tester.binding.handleRequestAppExit(), AppExitResponse.exit);

    // Промени има и в борда, и в анонсите над него.
    await tapText(tester, 'ДОБАВИ БОРД');
    await tapText(tester, '♠');
    await tapText(tester, 'Още');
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
