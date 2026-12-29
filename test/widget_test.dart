import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:score_sheet/app.dart';
import 'package:score_sheet/models/models.dart';
import 'package:score_sheet/screens/results_screen.dart';
import 'package:score_sheet/scoring/scoring.dart';
import 'package:score_sheet/services/theme_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Начален екран: избор на режим', (tester) async {
    await tester.pumpWidget(const BridgeScoreApp());
    await tester.pumpAndSettle();

    expect(find.text('Bridge Scorer'), findsOneWidget);
    expect(find.text('Каре'), findsOneWidget);
    expect(find.text('Отборно'), findsOneWidget);
    // Без запазени мачове няма какво да се продължи.
    expect(find.text('Продължи последния мач'), findsNothing);
  });

  testWidgets('Темата се избира от менюто', (tester) async {
    addTearDown(() => ThemeService.themeMode.value = ThemeMode.system);
    await tester.pumpWidget(const BridgeScoreApp());
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Тема'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Тъмна тема'));
    await tester.pumpAndSettle();
    expect(ThemeService.themeMode.value, ThemeMode.dark);
    expect(
      Theme.of(tester.element(find.text('Каре'))).brightness,
      Brightness.dark,
    );
  });

  testWidgets('Каре: отваря екрана на мача', (tester) async {
    await tester.pumpWidget(const BridgeScoreApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Каре'));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(AppBar, 'Каре'), findsOneWidget);
    expect(find.text('Все още няма игри'), findsWidgets);
    expect(find.text('ДОБАВИ БОРД'), findsOneWidget);
  });

  testWidgets('Каре: „Нова игра“ се показва без грешки в хоризонтален екран', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1366, 768);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const BridgeScoreApp());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Каре'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ДОБАВИ БОРД'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Запази')); // име на мача
    await tester.pumpAndSettle();

    expect(find.text('Нова игра'), findsOneWidget);
    expect(find.text('Декларант'), findsOneWidget);
    expect(find.text('Още'), findsOneWidget);
    expect(find.text('Дилър: Север'), findsOneWidget);
    // Полето за HCP побира две удебелени цифри с размер 24 и курсора.
    expect(tester.getSize(find.byType(EditableText)).width, greaterThan(40));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Експорт: отрицателният общ резултат е с правилен знак', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    // 1NT от E, 7 взятки: NS -90 → -3 IMP.
    final match = Match()
      ..addGame(
        Game(
          board: Board.auto(1),
          contract: Contract(level: 1, suit: Suit.noTrump),
          declarer: Direction.east,
          tricksWon: 7,
          hcp: 20,
        ),
      );
    await tester.pumpWidget(
      MaterialApp(
        home: ResultsScreen(mode: MatchMode.singleTable, singleMatch: match),
      ),
    );
    await tester.tap(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.byType(IconButton),
      ),
    );
    await tester.pumpAndSettle();

    expect(copied, contains('Общо IMP – NS: -3  |  EW: +3'));
  });

  testWidgets('Отборно: отваря екрана с двете маси', (tester) async {
    await tester.pumpWidget(const BridgeScoreApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Отборно'));
    await tester.pumpAndSettle();

    expect(find.text('Отборен мач'), findsOneWidget);
    expect(find.text('Маса 1 (0)'), findsOneWidget);
    expect(find.text('Маса 2 (0)'), findsOneWidget);
  });
}
