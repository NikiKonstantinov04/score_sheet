import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:score_sheet/app.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('Начален екран: избор на режим', (tester) async {
    await tester.pumpWidget(const BridgeScoreApp());
    await tester.pumpAndSettle();

    expect(find.text('Bridge Scorer'), findsOneWidget);
    expect(find.text('Изберете режим на игра'), findsOneWidget);
    expect(find.text('Каре'), findsOneWidget);
    expect(find.text('Отборно'), findsOneWidget);
    expect(find.text('Започни нов мач'), findsOneWidget);
  });

  testWidgets('Каре: отваря екрана на мача', (tester) async {
    await tester.pumpWidget(const BridgeScoreApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Започни нов мач'));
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
    await tester.tap(find.text('Започни нов мач'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ДОБАВИ БОРД'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Запази')); // име на мача
    await tester.pumpAndSettle();

    expect(find.text('Нова игра'), findsOneWidget);
    expect(find.text('Декларант'), findsOneWidget);
    expect(find.text('Анонси'), findsOneWidget);
    expect(find.text('DEALER'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Отборно: отваря екрана с двете маси', (tester) async {
    await tester.pumpWidget(const BridgeScoreApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('Отборно'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Започни нов мач'));
    await tester.pumpAndSettle();

    expect(find.text('Отборен мач'), findsOneWidget);
    expect(find.text('Маса 1 (0)'), findsOneWidget);
    expect(find.text('Маса 2 (0)'), findsOneWidget);
  });
}
