import 'dart:convert';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:score_sheet/app.dart';
import 'package:score_sheet/models/models.dart';
import 'package:score_sheet/screens/play_screen.dart';
import 'package:score_sheet/screens/play_setup_screen.dart';
import 'package:score_sheet/services/double_dummy.dart';
import 'package:score_sheet/widgets/contract_selector.dart';
import 'package:score_sheet/widgets/deal_diagram.dart';
import 'package:score_sheet/widgets/game_colors.dart';
import 'package:score_sheet/widgets/match_analysis.dart';
import 'package:score_sheet/widgets/play_table.dart';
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

  /// Всяка боя на екрана е с шрифта [suitFonts], иначе на Android е емоджи.
  void expectSuitFont(WidgetTester tester) {
    final texts = tester
        .widgetList<RichText>(find.byType(RichText))
        .where((text) => text.text.toPlainText().contains(RegExp('[♠♥♦♣]')));
    expect(texts, isNotEmpty);
    for (final text in texts) {
      expect(
        text.text.style?.fontFamilyFallback,
        suitFonts,
        reason: text.text.toPlainText(),
      );
    }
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

      await tester.pumpWidget(const BridgeScoreApp());
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Разиграй раздаване'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Разиграй раздаване'));
      await tester.pumpAndSettle();
      expect(find.text('Въведи картите'), findsOneWidget);

      await tester.tap(find.byTooltip('Карти от PBN файл'));
      await settle(tester);
      expect(find.byKey(const ValueKey('board_3')), findsOneWidget);
      // Оптималният договор е попълнен и може да се играе веднага.
      expect(find.textContaining(RegExp('^Разиграй')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('board_3')));
      await settle(tester);
      expect(tester.widget<DealDiagram>(find.byType(DealDiagram)).deal, other);
      final previous = find.text('Предишен');
      await tester.ensureVisible(previous);
      await tester.tap(previous);
      await settle(tester);

      // Договорът се избира направо на страницата.
      Future<void> choose(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await choose(find.widgetWithText(ChoiceChip, '6'));
      // Боята да е и в бутона „Разиграй 6♥ от S“.
      await choose(find.widgetWithText(ChoiceChip, '♥'));
      expectSuitFont(tester);
      await choose(find.widgetWithText(ChoiceChip, 'NT'));
      await choose(
        find.descendant(
          of: find.byType(DeclarerSelector),
          matching: find.text('S'),
        ),
      );
      await tester.ensureVisible(find.textContaining('Разиграй'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Разиграй'));
      await settle(tester);

      String? text(String key) =>
          tester.widget<Text>(find.byKey(ValueKey(key))).data;
      // Всички карти са на екрана без скрол.
      Future<void> playCard(String name) async {
        await tester.tap(find.byKey(ValueKey('play_${card(name)}')));
        await settle(tester);
      }

      expect(find.byType(PlayScreen), findsOneWidget);
      expect(text('expected'), '12 (=)');
      await playCard('♥K');
      expect(text('last_card'), 'Запад ♥K: подарява 1 взятка');
      expectSuitFont(tester);
      expect(text('expected'), '13 (+1)');
      // Север трябва да отговори на купата – другите карти не се играят.
      await playCard('♣A');
      expect(text('expected'), '13 (+1)');
      expect(text('last_card'), 'Запад ♥K: подарява 1 взятка');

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
      expect((text('tricks_ns'), text('tricks_ew')), ('1', '0'));

      await tester.pageBack();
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
      await tester.tap(find.byKey(ValueKey('play_${card(name)}')));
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
      await tester.pageBack();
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
      await tester.pageBack();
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
        await tester.pageBack();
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
      expect(find.text('Взятка 2 / 13'), findsOneWidget);
      await open(tester, saved: state.cards);
      expect(find.text('Взятка 1 / 13'), findsOneWidget);
      await tester.tap(find.byTooltip('Анонси и изиграни взятки'));
      await tester.pumpAndSettle();
      expect(find.text('Изиграни взятки'), findsOneWidget);
      await tester.tapAt(const Offset(200, 20));
      await tester.pumpAndSettle();
      for (var i = 0; i < 4; i++) {
        await tester.tap(find.byIcon(Icons.chevron_right));
        await settle(tester);
      }
      expect(find.text('Взятка 2 / 13'), findsOneWidget);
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
      await tester.tap(find.byKey(ValueKey('play_$next')));
      await settle(tester);
      state = state.play(next);
    }
    final over = state.overContract(state.declarerTricks);
    expect(
      find.textContaining(
        over >= 0 ? 'Договорът е изпълнен' : 'Договорът е паднал',
      ),
      findsOneWidget,
    );
    String? tricks(String side) =>
        tester.widget<Text>(find.byKey(ValueKey('tricks_$side'))).data;
    expect(tricks('ns'), '${state.nsTricks}');
    expect(tricks('ew'), '${state.ewTricks}');
    expect(tester.takeException(), isNull);
  });

  group('Избор на договор', () {
    LevelChips level(WidgetTester tester) =>
        tester.widget(find.byType(LevelChips));
    (int?, Suit?, Direction?) choice(WidgetTester tester) => (
      level(tester).selected,
      tester.widget<SuitChips>(find.byType(SuitChips)).selected,
      tester.widget<DeclarerSelector>(find.byType(DeclarerSelector)).selected,
    );

    Future<void> open(WidgetTester tester, PlaySetupScreen screen) async {
      tester.view.physicalSize = const Size(1366, 768);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: screen));
      await settle(tester);
    }

    testWidgets('изборът се вижда и преди картите', (tester) async {
      await open(tester, const PlaySetupScreen());
      expect(choice(tester), (null, null, null));
      await tester.tap(find.widgetWithText(ChoiceChip, '♠'));
      await tester.pumpAndSettle();
      expect(choice(tester), (null, Suit.spade, null));
      expect(find.text('Въведи картите'), findsOneWidget);
    });

    testWidgets('при отборно се попълва от избраната маса', (tester) async {
      Game game(int number, int level, Suit suit, Direction declarer) => Game(
        board: Board.auto(number),
        contract: Contract(level: level, suit: suit),
        declarer: declarer,
        tricksWon: 6 + level,
      );
      final games = [
        AnalysedGame(game(1, 6, Suit.noTrump, Direction.south), deal, table: 1),
        AnalysedGame(game(1, 4, Suit.spade, Direction.east), deal, table: 2),
        AnalysedGame(game(2, 3, Suit.heart, Direction.west), other, table: 1),
      ];
      final played = <AnalysedGame>[];
      await open(tester, PlaySetupScreen(games: games, onPlay: played.add));
      expect(choice(tester), (6, Suit.noTrump, Direction.south));
      await tester.tap(find.text('Маса 2: 4♠ E'));
      await tester.pumpAndSettle();
      expect(choice(tester), (4, Suit.spade, Direction.east));
      await tester.tap(find.text('Разиграй 4♠ от E'));
      expect(played, [games[1]]);

      // Друг договор се играе без запис към мача.
      await tester.tap(find.widgetWithText(ChoiceChip, '5'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Разиграй 5♠ от E'));
      // В първия кадър новият екран още не се вижда.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await settle(tester);
      expect(played, hasLength(1));
      final play = tester.widget<PlayScreen>(find.byType(PlayScreen));
      expect((play.contract.level, play.onSave), (5, null));
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(choice(tester), (5, Suit.spade, Direction.east));

      // Новият борд идва със своя договор.
      await tester.tap(find.byKey(const ValueKey('board_2')));
      await settle(tester);
      expect(choice(tester), (3, Suit.heart, Direction.west));
      expect(find.textContaining('Маса'), findsNothing);
    });
  });

  // 1280 е границата за три колони.
  for (final (size, columns) in const [
    (Size(1920, 1000), true),
    (Size(1366, 768), true),
    (Size(1280, 720), true),
    (Size(1279, 720), false),
    (Size(740, 360), false),
  ]) {
    testWidgets('Масата и колоните са центрирани при ${size.width}', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final game = Game(
        board: Board.auto(1),
        contract: slam,
        declarer: Direction.south,
        tricksWon: 12,
      );
      await tester.pumpWidget(
        MaterialApp(home: PlaySetupScreen(games: [AnalysedGame(game, deal)])),
      );
      await settle(tester);

      void check(Rect table, Rect side) {
        if (columns) {
          expect(table.center.dx, closeTo(size.width / 2, 1));
          expect(side.left, greaterThan(table.right));
          expect(side.width, inInclusiveRange(300, 420));
        } else {
          // Празното място отляво и отдясно е еднакво.
          expect(table.left, closeTo(size.width - side.right, 1));
        }
        expect(tester.takeException(), isNull);
      }

      final diagram = tester.getRect(
        find
            .ancestor(
              of: find.byType(DealDiagram),
              matching: find.byType(FittedBox),
            )
            .last,
      );
      check(diagram, tester.getRect(find.byType(LevelChips)));

      // Друг договор, за да се отвори разиграване без запис.
      await tester.tap(find.widgetWithText(ChoiceChip, '5'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Разиграй'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await settle(tester);
      final first = tester.getRect(
        find
            .ancestor(
              of: find.byTooltip('В началото'),
              matching: find.byType(Row),
            )
            .first,
      );
      check(tester.getRect(find.byType(PlayTable)), first);
    });
  }

  group('Маса и анимации', () {
    Future<void> open(
      WidgetTester tester, {
      List<int> saved = const [],
      List<Bid> bidding = const [],
      Size size = const Size(360, 640),
      bool disableAnimations = false,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(disableAnimations: disableAnimations),
            child: child!,
          ),
          home: PlayScreen(
            deal: deal,
            contract: slam,
            declarer: Direction.south,
            board: Board.auto(2),
            bidding: bidding,
            saved: saved,
          ),
        ),
      );
      await settle(tester);
    }

    final trick = ['♠5', '♠7', '♠2', '♠A'].map(card).toList();
    Finder onTable(String name) => find.byKey(ValueKey('trick_${card(name)}'));
    // Центърът на картата в координатите на масата.
    Offset place(WidgetTester tester, String name) {
      final table = tester.getRect(find.byType(PlayTable));
      final scale = table.width / PlayTable.phoneSize.width;
      final face = find.descendant(
        of: onTable(name),
        matching: find.byType(DecoratedBox),
      );
      return (tester.getCenter(face) - table.topLeft) / scale;
    }

    double opacity(WidgetTester tester, String name) => tester
        .widget<Opacity>(
          find.descendant(of: onTable(name), matching: find.byType(Opacity)),
        )
        .opacity;

    testWidgets('картата долита, а взятката отива при победителя', (
      tester,
    ) async {
      await open(tester, saved: trick.sublist(0, 3));
      await tester.tap(find.byKey(ValueKey('play_${trick.last}')));
      await tester.pump();
      final start = place(tester, '♠A');
      await tester.pump(const Duration(milliseconds: 400));
      final landed = place(tester, '♠A');
      expect(start.dy, greaterThan(landed.dy + 40)); // от ръката на Юг
      expect(opacity(tester, '♠5'), 1); // взятката още се вижда
      await settle(tester);
      expect(opacity(tester, '♠5'), 0);
      expect(place(tester, '♠5').dy, greaterThan(landed.dy + 40));

      // „Назад“ и повторно отваряне показват картите без движение.
      await tester.tap(find.byIcon(Icons.chevron_left));
      await tester.pump();
      expect(onTable('♠A'), findsNothing);
      expect(opacity(tester, '♠5'), 1);
      await settle(tester);
    });

    testWidgets('при изключени анимации взятката остава на масата', (
      tester,
    ) async {
      await open(tester, saved: trick.sublist(0, 3), disableAnimations: true);
      await tester.tap(find.byKey(ValueKey('play_${trick.last}')));
      await settle(tester);
      expect(opacity(tester, '♠5'), 1);
    });

    testWidgets('стрелките, „В началото“ и автоматичното пускане', (
      tester,
    ) async {
      await open(tester, saved: trick);
      expect(find.text('Взятка 2 / 13'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await settle(tester);
      expect(find.text('На ход: Юг'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await settle(tester);
      expect(find.text('Взятка 2 / 13'), findsOneWidget);
      // Няма карта напред – не прави нищо.
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await settle(tester);

      await tester.tap(find.byTooltip('В началото'));
      await settle(tester);
      expect(find.text('На ход: Запад'), findsOneWidget);
      await tester.tap(find.byTooltip('Пусни сам'));
      await tester.pump();
      expect(find.text('На ход: Север'), findsOneWidget);
      expect(find.byTooltip('Пауза'), findsOneWidget);
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 1500));
      }
      // Стига края на линията и спира само.
      expect(find.byTooltip('Пусни сам'), findsOneWidget);
      await settle(tester);
      expect(find.text('Взятка 2 / 13'), findsOneWidget);
    });

    testWidgets('DD скрива оценките, картите пак се играят', (tester) async {
      await open(tester);
      expect(find.byKey(const ValueKey('expected')), findsOneWidget);
      expect(find.text('='), findsWidgets);
      await tester.tap(find.text('DD'));
      await settle(tester);
      expect(find.byKey(const ValueKey('expected')), findsNothing);
      expect(find.text('='), findsNothing);
      await tester.tap(find.byKey(ValueKey('play_${card('♥K')}')));
      await settle(tester);
      expect(find.textContaining('подарява'), findsNothing);
      expect(find.text('На ход: Север'), findsOneWidget);
    });

    for (final size in const [Size(360, 640), Size(1366, 768)]) {
      testWidgets('всяка боя е на свой ред при ${size.width}', (tester) async {
        await open(tester, size: size); // Запад: ♠543 ♥KT43 ♦KT5 ♣862
        double row(Key key) => tester.getCenter(find.byKey(key)).dy;
        final rows = <double>[];
        for (final (suit, name) in const [
          (Suit.spade, '♠5'),
          (Suit.heart, '♥K'),
          (Suit.diamond, '♦K'),
          (Suit.club, '♣8'),
        ]) {
          rows.add(row(ValueKey('suit_${suit.name}')));
          expect(row(ValueKey('play_${card(name)}')), closeTo(rows.last, 1));
        }
        expect(rows, [...rows]..sort());
        expect(rows.toSet(), hasLength(4));
        expect(tester.takeException(), isNull);
      });
    }

    // 811 е Samsung A54 без лентите на системата. Преди масата беше 344 dp
    // широка, буквите в нея 14 px, а картите отдолу – 60 dp високи.
    for (final (size, tableWidth, letters, maxCard) in const [
      (Size(411, 811), 390, 19, 45),
      (Size(360, 640), 240, 12, 40),
    ]) {
      testWidgets('голяма маса и ниско меню при ${size.width}', (tester) async {
        await open(tester, size: size); // Запад: ♠543 ♥KT43 ♦KT5 ♣862
        final table = tester.getRect(find.byType(PlayTable));
        expect(table.width, greaterThan(tableWidth));
        expect(table.left, greaterThanOrEqualTo(0));
        expect(table.right, lessThanOrEqualTo(size.width));

        // Размерът на буквите на екрана, след мащабирането на масата.
        final rank = find
            .descendant(of: find.byType(PlayTable), matching: find.text('K'))
            .last; // при Запад, на Север дългата боя е смалена
        final style = tester.widget<Text>(rank).style!;
        final shown = tester.getRect(rank).height / style.height!;
        expect(shown, greaterThan(letters));

        final face = find.byKey(ValueKey('play_${card('♥K')}'));
        final rect = tester.getRect(face);
        expect(rect.height, inInclusiveRange(38, maxCard));
        expect(rect.width, greaterThanOrEqualTo(40)); // за пръст
        // Оценката остава по-едра от старите 13 px.
        final value = find.descendant(of: face, matching: find.byType(Text));
        expect(
          tester.widget<Text>(value.last).style!.fontSize,
          greaterThan(14),
        );

        // Всичко е едно под друго и се събира на екрана.
        expect(table.bottom, lessThan(tester.getRect(face).top));
        final tools = tester.getRect(find.byTooltip('В началото'));
        final clubs = find.byKey(ValueKey('play_${card('♣8')}'));
        expect(tester.getRect(clubs).bottom, lessThan(tools.top));
        expect(tools.bottom, lessThanOrEqualTo(size.height));
        expect(find.byType(Scrollable), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('анонсите са в колоната на дилъра', (tester) async {
      // Борд 2: дилър е Изток.
      await open(
        tester,
        bidding: const [Bid.pass(), Bid.bid(6, Suit.noTrump), Bid.pass()],
      );
      await tester.tap(find.byTooltip('Анонси и изиграни взятки'));
      await tester.pumpAndSettle();
      final table = find.byType(Table);
      Offset at(String text) => tester.getCenter(
        find.descendant(of: table, matching: find.text(text)).first,
      );
      expect(at('P').dx, at('E').dx);
      expect(at('6NT').dx, at('S').dx);
    });

    testWidgets('на широк екран се играе и от диаграмата', (tester) async {
      await open(tester, size: const Size(1366, 768));
      await tester.tap(find.byKey(ValueKey('table_${card('♥K')}')));
      await settle(tester);
      expect(find.text('На ход: Север'), findsOneWidget);
      expect(find.text('Изиграни взятки'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
