import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:score_sheet/models/models.dart';
import 'package:score_sheet/screens/game_input_screen.dart';
import 'package:score_sheet/screens/results_screen.dart';
import 'package:score_sheet/scoring/scoring.dart';
import 'package:score_sheet/services/double_dummy.dart';

void main() {
  /// Отваря формата и връща функция, която дава записаната игра.
  Future<Game? Function()> open(
    WidgetTester tester, {
    bool kare = true,
    Game? existing,
    Size size = const Size(1366, 768),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Game? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              saved = await Navigator.of(context).push<Game>(
                MaterialPageRoute(
                  builder: (_) => GameInputScreen(
                    showHcpField: kare,
                    existingGame: existing,
                  ),
                ),
              );
            },
            child: const Text('отвори'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('отвори'));
    await tester.pumpAndSettle();
    return () => saved;
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  Future<void> openMore(WidgetTester tester) => tapText(tester, 'Още');

  Finder level(int n) => find.widgetWithText(ChoiceChip, '$n');

  testWidgets('HCP е задължително и се пише директно', (tester) async {
    final saved = await open(tester);
    await tapText(tester, '♠');
    await tapText(tester, 'N');
    await tapText(tester, 'ЗАПАЗИ РЕЗУЛТАТА');
    expect(find.text('Моля, въведете HCP на NS (0–40)'), findsOneWidget);
    expect(saved(), isNull);

    // Над 40 не се приема.
    await tester.enterText(find.byType(TextField), '45');
    await tester.pumpAndSettle();
    await tapText(tester, 'ЗАПАЗИ РЕЗУЛТАТА');
    expect(saved(), isNull);

    await tester.enterText(find.byType(TextField), '34');
    await tester.pumpAndSettle();
    await tapText(tester, 'ЗАПАЗИ РЕЗУЛТАТА');
    expect(saved()!.hcp, 34);
  });

  testWidgets('Отборно: не иска HCP', (tester) async {
    final saved = await open(tester, kare: false);
    await tapText(tester, '♠');
    await tapText(tester, 'N');
    await tapText(tester, 'ЗАПАЗИ РЕЗУЛТАТА');
    expect(saved()!.hcp, isNull);
  });

  testWidgets('Взятките следват договора, докато не са пипани', (tester) async {
    final saved = await open(tester, kare: false);
    await tapText(tester, '♠');
    await tapText(tester, 'N');
    await tester.tap(level(4));
    await tester.pumpAndSettle();
    expect(find.textContaining('10 взятки'), findsOneWidget);
    await tester.tap(level(2));
    await tester.pumpAndSettle();
    expect(find.textContaining('8 взятки'), findsOneWidget);

    // Ръчно 9 взятки – смяната на нивото вече не ги пипа.
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    await tester.tap(level(4));
    await tester.pumpAndSettle();
    expect(find.textContaining('9 взятки'), findsOneWidget);

    // „Върни на =“ пак ги връзва за договора.
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pumpAndSettle();
    await tester.tap(level(3));
    await tester.pumpAndSettle();
    await tapText(tester, 'ЗАПАЗИ РЕЗУЛТАТА');
    expect(saved()!.tricksWon, 9);
  });

  testWidgets('Редакция: записаните взятки не се променят', (tester) async {
    final saved = await open(
      tester,
      kare: false,
      existing: Game(
        board: Board.auto(1),
        contract: Contract(level: 4, suit: Suit.spade),
        declarer: Direction.south,
        tricksWon: 10,
      ),
    );
    await tester.tap(level(2));
    await tester.pumpAndSettle();
    await tapText(tester, 'ЗАПАЗИ РЕЗУЛТАТА');
    expect(saved()!.tricksWon, 10);
  });

  testWidgets('Всички пас: записва се и се връща към договор', (tester) async {
    final saved = await open(tester);
    await tapText(tester, 'Всички пас');
    await tester.enterText(find.byType(TextField), '24');
    await tester.pumpAndSettle();
    expect(find.textContaining('-5 IMP'), findsOneWidget);
    await tapText(tester, 'ЗАПАЗИ РЕЗУЛТАТА');
    expect(saved()!.isPassedOut, isTrue);
    expect(saved()!.hcp, 24);

    // Отваряне за редакция и избор на цвят прави отново договор.
    final again = await open(tester, existing: saved());
    await tapText(tester, '♠');
    await tapText(tester, 'N');
    await tapText(tester, 'ЗАПАЗИ РЕЗУЛТАТА');
    expect(again()!.isPassedOut, isFalse);
    expect(again()!.tricksWon, 7);
  });

  testWidgets('Четири паса в анонсите правят „Всички пас“', (tester) async {
    final saved = await open(tester, kare: false);
    await openMore(tester);
    await tapText(tester, 'Анонси');
    for (var i = 0; i < 4; i++) {
      await tapText(tester, 'Pass');
    }
    await tapText(tester, 'ЗАПАЗИ АНОНСИТЕ');
    await tapText(tester, 'ЗАПАЗИ РЕЗУЛТАТА');
    expect(saved()!.isPassedOut, isTrue);
    expect(saved()!.bidding.length, 4);
  });

  testWidgets('Декларантът е задължителен и няма избран по подразбиране', (
    tester,
  ) async {
    final saved = await open(tester, kare: false);
    await tapText(tester, '♠');
    expect(find.text('1♠ – изберете декларант'), findsOneWidget);
    expect(find.textContaining('NS +'), findsNothing);
    await tapText(tester, 'ЗАПАЗИ РЕЗУЛТАТА');
    expect(find.text('Моля, изберете декларант'), findsOneWidget);
    expect(saved(), isNull);

    await tapText(tester, 'E');
    // Повторно докосване не го маха.
    await tapText(tester, 'E');
    expect(find.text('1♠ от Изток, 7 взятки'), findsOneWidget);
    await tapText(tester, 'ЗАПАЗИ РЕЗУЛТАТА');
    expect(saved()!.declarer, Direction.east);
  });

  testWidgets('„Още“ е затворено при нов борд и отворено, ако има данни', (
    tester,
  ) async {
    await open(tester);
    expect(find.text('анонси, атака, карти, бележка'), findsOneWidget);
    expect(find.text('Анонси'), findsNothing);
    await openMore(tester);
    expect(find.text('Анонси'), findsOneWidget);
    expect(find.text('Първо изберете декларант'), findsOneWidget);
    await openMore(tester);
    expect(find.text('Анонси'), findsNothing);

    await tester.pageBack();
    await tester.pumpAndSettle();

    await open(
      tester,
      existing: Game(
        board: Board.auto(1),
        contract: Contract(level: 4, suit: Suit.spade),
        declarer: Direction.south,
        tricksWon: 10,
        hcp: 25,
        lead: Deal.cardIndex(Suit.heart, 11),
      ),
    );
    expect(find.text('въведени: атака'), findsOneWidget);
    expect(find.text('♥K'), findsOneWidget);
  });

  testWidgets('Задължителното се вижда на телефон без скрол', (tester) async {
    await open(tester, size: const Size(360, 740));
    final bottom = tester.getTopLeft(find.byType(FilledButton).last).dy;
    for (final text in ['Борд 1', 'Договор', 'Декларант', 'Взятки', 'Още']) {
      final rect = tester.getRect(find.text(text));
      expect(rect.top, isNonNegative, reason: text);
      expect(rect.bottom, lessThan(bottom), reason: text);
    }
    expect(find.text('HCP в NS').hitTestable(), findsOneWidget);
    expect(find.text('Още').hitTestable(), findsOneWidget);
    // Всички нива и цветове са на по един ред.
    expect({
      for (var n = 1; n <= 7; n++) tester.getCenter(level(n)).dy,
    }, hasLength(1));
    expect({
      for (final suit in Suit.values)
        tester.getCenter(find.widgetWithText(ChoiceChip, suit.symbol)).dy,
    }, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  for (final density in [VisualDensity.standard, VisualDensity.compact]) {
    testWidgets('Има разстояние между редовете с бутони ($density)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1100, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final desktop = density == VisualDensity.compact;
      await tester.pumpWidget(
        MaterialApp(
          // Както е в приложението на телефон и на Windows.
          theme: ThemeData(
            platform: desktop ? TargetPlatform.windows : TargetPlatform.android,
            visualDensity: density,
          ),
          home: const GameInputScreen(showHcpField: true),
        ),
      );
      await tester.pumpAndSettle();
      final rows = [
        tester.getRect(find.text('Договор')),
        tester.getRect(level(1)),
        tester.getRect(find.widgetWithText(ChoiceChip, Suit.spade.symbol)),
        tester.getRect(find.widgetWithText(FilterChip, 'Контра')),
      ];
      for (var i = 1; i < rows.length; i++) {
        expect(
          rows[i].top - rows[i - 1].bottom,
          greaterThanOrEqualTo(i == 1 ? 4 : 6),
          reason: 'ред $i',
        );
      }
    });
  }

  testWidgets('Резултатите показват „Пас“ в двата режима', (tester) async {
    Match passed(int? hcp) =>
        Match()..addGame(Game.passedOut(board: Board.auto(1), hcp: hcp));

    await tester.pumpWidget(
      MaterialApp(
        home: ResultsScreen(
          mode: MatchMode.singleTable,
          singleMatch: passed(20),
        ),
      ),
    );
    expect(find.text('Пас'), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        home: ResultsScreen(
          mode: MatchMode.teamMatch,
          table1: passed(null),
          table2: passed(null),
        ),
      ),
    );
    expect(find.text('Пас'), findsNWidgets(2));
  });

  testWidgets('Бележка: записва се, а цифрите не сменят нивото', (
    tester,
  ) async {
    final existing = Game(
      board: Board.auto(1),
      contract: Contract(level: 4, suit: Suit.spade),
      declarer: Direction.west,
      tricksWon: 10,
      note: 'Стара',
    );
    final saved = await open(
      tester,
      kare: false,
      existing: existing,
      size: const Size(360, 740),
    );
    expect(find.text('въведени: бележка'), findsOneWidget);
    final note = find.byKey(const ValueKey('note'));
    await tester.ensureVisible(note);
    await tester.tap(note);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.digit3, character: '3');
    await tester.pump();
    await tester.enterText(note, '  Защо не 3NT?  ');
    await tapText(tester, 'За обсъждане');
    await tapText(tester, 'ЗАПАЗИ РЕЗУЛТАТА');
    expect(tester.takeException(), isNull);
    final game = saved()!;
    expect((game.note, game.discuss), ('Защо не 3NT?', true));
    expect(game.contract!.level, 4);
  });

  testWidgets('Атака: избор и изчистване', (tester) async {
    final deal = Deal.tryParse(
      'N:QJ6.K652.J85.T98 873.J97.AT764.Q4 K5.T83.KQ9.A7652 AT942.AQ4.32.KJ3',
    )!;
    // Готовият анализ се помни; иначе pumpAndSettle чака индикатора безкрайно.
    await tester.runAsync(() async {
      await analyseDoubleDummy(deal, Board.auto(1));
      await analysePlay(
        Play(
          deal: deal,
          contract: Contract(level: 2, suit: Suit.spade),
          declarer: Direction.west,
        ),
      );
    });
    final heartK = Deal.cardIndex(Suit.heart, 11);
    final heartA = Deal.cardIndex(Suit.heart, 12);
    final saved = await open(
      tester,
      kare: false,
      size: const Size(360, 740),
      existing: Game(
        board: Board.auto(1),
        contract: Contract(level: 2, suit: Suit.spade),
        declarer: Direction.west,
        tricksWon: 7,
        deal: deal,
      ),
    );
    // Редът е под екрана и списъкът още не го е построил.
    await tester.scrollUntilVisible(
      find.text('Избери'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tapText(tester, 'Избери');
    expect(find.text('Атака от Север'), findsOneWidget);
    // Асо купа е при декларанта и не може да се избере.
    await tester.tap(find.byKey(ValueKey('lead_$heartA')));
    await tester.pumpAndSettle();
    expect(find.text('Атака от Север'), findsOneWidget);
    await tester.tap(find.byKey(ValueKey('lead_$heartK')));
    await tester.pumpAndSettle();
    expect(find.text('♥K'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byTooltip('Изчисти атаката'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Избери');
    await tester.tap(find.byKey(ValueKey('lead_$heartK')));
    await tester.pumpAndSettle();
    await tapText(tester, 'ЗАПАЗИ РЕЗУЛТАТА');
    expect(saved()!.lead, heartK);
  });
}
