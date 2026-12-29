import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:score_sheet/app.dart';
import 'package:score_sheet/models/models.dart';
import 'package:score_sheet/screens/play_screen.dart';
import 'package:score_sheet/screens/play_setup_screen.dart';
import 'package:score_sheet/services/double_dummy.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Диалог за файл, който веднага връща [text].
base class FakeFilePicker extends FilePickerPlatform {
  final String text;
  FakeFilePicker(this.text);

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => FakeFile(utf8.encode(text));
}

final class FakeFile extends PlatformFile {
  final Uint8List bytes;
  FakeFile(this.bytes);

  @override
  String get name => 'boards.pbn';
  @override
  Uri get uri => Uri.parse('memory:boards.pbn');
  @override
  Never get xFile => throw UnimplementedError();
  @override
  int? lengthSync() => bytes.length;
  @override
  Future<int?> length() async => bytes.length;
  @override
  Future<Uint8List> readAsBytes() async => bytes;
  @override
  Stream<Uint8List> readAsByteStream() => Stream.value(bytes);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  // Раздаването от снимките на потребителя (Bridge Solver Online), 6NT от Юг.
  final deal = Deal.tryParse(
    'N:7.62.A74.AKQJT54 QJ62.9875.986.93 AKT98.AQJ.QJ32.7 543.KT43.KT5.862',
  )!;
  final other = Deal.tryParse(
    'N:73.QJT.AQ54.T752 QT6.876.KJ9.AQ84 5.A95432.7632.K6 AKJ9842.K.T8.J93',
  )!;

  int card(String text) => [
    for (var i = 0; i < 52; i++)
      if (Deal.cardText(i) == text) i,
  ].single;

  Play play(Contract contract, Direction declarer, [String cards = '']) => Play(
    deal: deal,
    contract: contract,
    declarer: declarer,
    cards: cards.isEmpty ? const [] : cards.split(' ').map(card).toList(),
  );
  final slam = Contract(level: 6, suit: Suit.noTrump);

  group('Правила на разиграването', () {
    test('ред, отговаряне на боята и кой взема', () {
      final start = play(slam, Direction.south);
      expect(start.turn, Direction.west);
      expect(start.isLegal(card('♥K')), isTrue);
      expect(start.isLegal(card('♥A')), isFalse); // на Юг е

      final north = start.play(card('♥K'));
      expect(north.turn, Direction.north);
      expect(north.isLegal(card('♥2')), isTrue);
      expect(north.isLegal(card('♣A')), isFalse); // има купа
      expect(() => north.play(card('♣A')), throwsArgumentError);

      final after = play(slam, Direction.south, '♥K ♥2 ♥5 ♥A');
      expect((after.nsTricks, after.ewTricks), (1, 0));
      expect(after.turn, Direction.south);
      expect(after.trick, isEmpty);
      expect(after.lastTrick, hasLength(4));
      expect(after.isLegal(card('♥K')), isFalse); // вече е играна
      // Първото състояние не се е променило.
      expect(start.cards, isEmpty);
      expect(start.remaining, deal.owners);
    });

    test('козът взема, а чистенето – не', () {
      // Север има една пика: втория път може да цака или да чисти.
      const twoSpades = '♠5 ♠7 ♠2 ♠A ♠8 ♠3 ';
      final hearts = Contract(level: 4, suit: Suit.heart);
      final ruff = play(hearts, Direction.south, '$twoSpades♥2 ♠6');
      expect((ruff.nsTricks, ruff.turn), (2, Direction.north));
      final discard = play(hearts, Direction.south, '$twoSpades♣A ♠J');
      expect((discard.nsTricks, discard.ewTricks), (1, 1));
      expect(discard.turn, Direction.east);
      expect(discard.declarerTricks, 1);
      expect(discard.overContract(9), -1);
    });
  });

  group('Оценка на картите', () {
    test('атаката от снимката: ♠ и ♣ са верни, ♥ и ♦ подаряват', () async {
      final start = play(slam, Direction.south);
      final result = await analysePlay(start);
      for (var i = 0; i < 52; i++) {
        final expected = deal.owners[i] != Direction.west
            ? null
            : switch (Suit.values[i ~/ 13]) {
                Suit.spade || Suit.club => 0,
                _ => 1,
              };
        final value = result[i];
        expect(
          value == null ? null : start.overContract(value),
          expected,
          reason: Deal.cardText(i),
        );
      }
    });

    test('при най-добра игра прогнозата е една и съща до края', () async {
      final random = Random(3);
      for (final (cards, suit, declarer) in [
        (deal, Suit.noTrump, Direction.south),
        (other, Suit.spade, Direction.west),
        (other, Suit.heart, Direction.north),
        (deal, Suit.diamond, Direction.east),
      ]) {
        final table = await analyseDoubleDummy(cards, Board.auto(1));
        final expected = table.tricks(declarer, suit);
        var state = Play(
          deal: cards,
          contract: Contract(level: 1, suit: suit),
          declarer: declarer,
        );
        while (!state.isFinished) {
          final result = await analysePlay(state);
          final values = result.nonNulls;
          final best = values.reduce(state.declarerSideToPlay ? max : min);
          expect(best, expected, reason: '$suit ${state.cards}');
          for (var i = 0; i < 52; i++) {
            expect(result[i] != null, state.isLegal(i));
          }
          final good = [
            for (var i = 0; i < 52; i++)
              if (result[i] == best) i,
          ];
          state = state.play(good[random.nextInt(good.length)]);
        }
        expect(state.cards, hasLength(52));
        expect(state.declarerTricks, expected);
      }
    });
  });

  /// Изчаква истинския isolate с DDS.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 150; i++) {
      await tester.pump(const Duration(milliseconds: 500));
      if (find.byType(CircularProgressIndicator).evaluate().isEmpty) {
        await tester.pumpAndSettle();
        return;
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
    }
    fail('Анализът не приключи');
  }

  for (final size in const [Size(400, 740), Size(740, 360), Size(1366, 768)]) {
    testWidgets('От началния екран до изиграна взятка при ${size.width}', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final old = FilePickerPlatform.instance;
      FilePickerPlatform.instance = FakeFilePicker(
        '[Board "3"]\n[Deal "${other.toPbn()}"]\n'
        '[Board "1"]\n[Deal "${deal.toPbn()}"]\n',
      );
      addTearDown(() => FilePickerPlatform.instance = old);

      Future<void> tap(Finder finder, {bool scroll = true}) async {
        if (scroll) {
          await tester.scrollUntilVisible(
            finder,
            100,
            scrollable: find.byType(Scrollable).last,
          );
          await tester.pump();
        }
        await tester.tap(finder);
        await settle(tester);
      }

      await tester.pumpWidget(const BridgeScoreApp());
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Разиграй раздаване (DDS)'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Разиграй раздаване (DDS)'));
      await tester.pumpAndSettle();
      expect(find.text('Въведете картите'), findsOneWidget);

      await tap(find.byTooltip('Карти от PBN файл'), scroll: false);
      expect(find.text('Изберете договор'), findsOneWidget);
      expect(find.byKey(const ValueKey('file_board_3')), findsOneWidget);

      final list = find
          .descendant(
            of: find.byType(PlaySetupScreen),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('Декларант'),
        100,
        scrollable: list,
      );
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, '6'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, '6'));
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, 'NT'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'NT'));
      await tester.pump();
      await tap(find.text('СТАРТ'), scroll: false);

      String? text(String key) =>
          tester.widget<Text>(find.byKey(ValueKey(key))).data;
      Future<void> playCard(String name) async {
        final finder = find.byKey(ValueKey('play_${card(name)}'));
        await tester.dragUntilVisible(
          finder,
          find.byType(ListView).last,
          const Offset(0, -60),
        );
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await settle(tester);
        // Обратно горе, за да се виждат диаграмата и оценката.
        await tester.drag(find.byType(ListView).last, const Offset(0, 2000));
        await tester.pumpAndSettle();
      }

      expect(find.byType(PlayScreen), findsOneWidget);
      expect(text('expected'), '12 (=)');
      await playCard('♥K');
      expect(text('last_card'), 'Запад ♥K: подарява 1 взятка');
      expect(text('expected'), '13 (+1)');
      // Север трябва да отговори на купата – другите карти не се предлагат.
      expect(find.byKey(ValueKey('play_${card('♣A')}')), findsNothing);
      expect(find.byKey(ValueKey('play_${card('♥2')}')), findsOneWidget);

      await tester.tap(find.byIcon(Icons.chevron_left));
      await settle(tester);
      expect(text('expected'), '12 (=)');
      await tester.tap(find.byIcon(Icons.chevron_right));
      await settle(tester);
      expect(text('expected'), '13 (+1)');
      // Друга карта след „Назад“ започва нова линия.
      await tester.tap(find.byIcon(Icons.chevron_left));
      await settle(tester);
      await playCard('♠5');
      expect(text('last_card'), 'Запад ♠5: без загуба');
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithIcon(OutlinedButton, Icons.chevron_right),
            )
            .onPressed,
        isNull,
      );
      for (final name in ['♠7', '♠2', '♠A']) {
        await playCard(name);
      }
      expect(find.text('NS 1\nEW 0'), findsOneWidget);

      await tester.tap(find.text('Стоп'));
      await settle(tester);
      expect(find.byType(PlaySetupScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  group('Записано разиграване', () {
    /// Екранът отваря [PlayScreen] отгоре, за да се вижда и излизането.
    Future<List<List<int>>> open(
      WidgetTester tester, {
      String? lead,
      List<int> saved = const [],
      bool succeeds = true,
    }) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final stored = <List<int>>[];
      await tester.pumpWidget(const MaterialApp(home: Text('Отдолу')));
      tester
          .state<NavigatorState>(find.byType(Navigator))
          .push(
            MaterialPageRoute<void>(
              builder: (_) => PlayScreen(
                deal: deal,
                contract: slam,
                declarer: Direction.south,
                lead: lead == null ? null : card(lead),
                saved: saved,
                onSave: (cards) async {
                  if (succeeds) stored.add(cards);
                  return succeeds;
                },
              ),
            ),
          );
      // В първия кадър новият екран още не се вижда.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await settle(tester);
      return stored;
    }

    String? text(WidgetTester tester, String key) =>
        tester.widget<Text>(find.byKey(ValueKey(key))).data;

    Future<void> playCard(WidgetTester tester, String name) async {
      final finder = find.byKey(ValueKey('play_${card(name)}'));
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await settle(tester);
    }

    bool canSave(WidgetTester tester) =>
        tester
            .widget<IconButton>(
              find.widgetWithIcon(IconButton, Icons.save_outlined),
            )
            .onPressed !=
        null;

    testWidgets('започва от атаката, „Назад“ я връща', (tester) async {
      await open(tester, lead: '♥K');
      // Оценката на атаката идва след тази на текущия ход.
      for (
        var i = 0;
        i < 100 && text(tester, 'last_card')!.contains('без оц');
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
      }
      expect(text(tester, 'last_card'), 'Запад ♥K: подарява 1 взятка');
      expect(find.text('На ход: Север'), findsOneWidget);
      expect(canSave(tester), isFalse); // само атаката вече е записана
      await tester.tap(find.byIcon(Icons.chevron_left));
      await settle(tester);
      expect(find.text('На ход: Запад'), findsOneWidget);
      // Без промени излизането не пита.
      await tester.tap(find.text('Стоп'));
      await tester.pumpAndSettle();
      expect(find.text('Отдолу'), findsOneWidget);
    });

    testWidgets('атака от друга ръка не се играе', (tester) async {
      await open(tester, lead: '♥A');
      expect(find.text('На ход: Запад'), findsOneWidget);
    });

    testWidgets('запис, замяна и изтриване', (tester) async {
      final stored = await open(tester, lead: '♥K');
      await playCard(tester, '♥2');
      await tester.tap(find.byTooltip('Запази разиграването'));
      await settle(tester);
      expect(stored, [
        [card('♥K'), card('♥2')],
      ]);
      expect(canSave(tester), isFalse);

      // Продължението не пита, другата линия – да.
      await playCard(tester, '♥5');
      await tester.tap(find.byTooltip('Запази разиграването'));
      await settle(tester);
      expect(stored.last, hasLength(3));
      await tester.tap(find.byIcon(Icons.chevron_left));
      await settle(tester);
      await playCard(tester, '♥7');
      await tester.tap(find.byTooltip('Запази разиграването'));
      await settle(tester);
      await tester.tap(find.text('Отказ'));
      await settle(tester);
      expect(stored, hasLength(2));
      await tester.tap(find.byTooltip('Запази разиграването'));
      await settle(tester);
      await tester.tap(find.text('Замени'));
      await settle(tester);
      expect(stored.last, [card('♥K'), card('♥2'), card('♥7')]);

      await tester.tap(find.byTooltip('Изтрий записаното разиграване'));
      await settle(tester);
      await tester.tap(find.text('Изтрий'));
      await settle(tester);
      expect(stored.last, isEmpty);
      expect(find.byTooltip('Изтрий записаното разиграване'), findsNothing);
      await tester.tap(find.text('Стоп'));
      await tester.pumpAndSettle();
      expect(find.text('Отдолу'), findsOneWidget);
    });

    for (final (button, succeeds, count, leaves) in [
      ('Остани', true, 0, false),
      ('Излез без запис', true, 0, true),
      ('Запази', true, 1, true),
      ('Запази', false, 0, false),
    ]) {
      testWidgets('изход с промени: $button, успех: $succeeds', (tester) async {
        final stored = await open(tester, lead: '♥K', succeeds: succeeds);
        await playCard(tester, '♥2');
        await tester.tap(find.text('Стоп'));
        await settle(tester);
        expect(find.text('Незаписани промени'), findsOneWidget);
        await tester.tap(find.text(button));
        await settle(tester);
        expect(stored, hasLength(count));
        expect(find.text('Отдолу'), leaves ? findsOneWidget : findsNothing);
      });
    }

    testWidgets('недовършеното продължава, завършеното е от атаката', (
      tester,
    ) async {
      var state = play(slam, Direction.south);
      while (!state.isFinished) {
        state = state.play(
          List.generate(52, (i) => i).firstWhere(state.isLegal),
        );
      }
      await open(tester, saved: state.cards.sublist(0, 6));
      expect(find.text('2 / 13'), findsOneWidget);
      await open(tester, saved: state.cards);
      expect(find.text('1 / 13'), findsOneWidget);
      expect(find.text('Изиграни взятки'), findsOneWidget);
      for (var i = 0; i < 4; i++) {
        await tester.tap(find.byIcon(Icons.chevron_right));
        await settle(tester);
      }
      expect(find.text('2 / 13'), findsOneWidget);
    });

    testWidgets('без борд няма запис', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: PlayScreen(
            deal: deal,
            contract: slam,
            declarer: Direction.south,
          ),
        ),
      );
      await settle(tester);
      expect(find.byIcon(Icons.save_outlined), findsNothing);
    });
  });

  testWidgets('Край на раздаването', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: PlayScreen(deal: deal, contract: slam, declarer: Direction.south),
      ),
    );
    await settle(tester);
    // Винаги първата възможна карта; прогнозата трябва да стигне резултата.
    var state = play(slam, Direction.south);
    while (!state.isFinished) {
      final next = List.generate(52, (i) => i).firstWhere(state.isLegal);
      final finder = find.byKey(ValueKey('play_$next'));
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await settle(tester);
      state = state.play(next);
    }
    await tester.drag(find.byType(ListView), const Offset(0, 3000));
    await tester.pumpAndSettle();
    final over = state.overContract(state.declarerTricks);
    expect(
      find.textContaining(
        over >= 0 ? 'договорът е изпълнен' : 'договорът е паднал',
      ),
      findsOneWidget,
    );
    expect(find.text('NS ${state.nsTricks}\nEW ${state.ewTricks}'), findsOne);
    expect(tester.takeException(), isNull);
  });
}
