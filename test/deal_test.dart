import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:score_sheet/app.dart';
import 'package:score_sheet/models/models.dart';
import 'package:score_sheet/screens/deal_input_screen.dart';
import 'package:score_sheet/screens/game_input_screen.dart';
import 'package:score_sheet/screens/match_screen.dart';
import 'package:score_sheet/screens/play_screen.dart';
import 'package:score_sheet/screens/results_screen.dart';
import 'package:score_sheet/scoring/scoring.dart';
import 'package:score_sheet/services/double_dummy.dart';
import 'package:score_sheet/services/pbn.dart';
import 'package:score_sheet/services/storage_service.dart';
import 'package:score_sheet/services/theme_service.dart';
import 'package:score_sheet/widgets/board_image.dart';
import 'package:score_sheet/widgets/contract_text.dart';
import 'package:score_sheet/widgets/contract_selector.dart';
import 'package:score_sheet/widgets/deal_card.dart';
import 'package:score_sheet/widgets/deal_diagram.dart';
import 'package:score_sheet/widgets/match_analysis.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Диалог за файл, който веднага връща [text] (null = отказ) и помни записа.
base class FakeFilePicker extends FilePickerPlatform {
  final String? text;
  FakeFilePicker(this.text);

  String? savedName;
  String? savedText;
  Uint8List? savedBytes;

  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileSaving,
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    if (text == null) return null;
    savedName = fileName;
    savedBytes = bytes;
    savedText = utf8.decode(bytes, allowMalformed: true);
    return Uri.parse('memory:saved.pbn');
  }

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
  }) async => text == null ? null : FakeFile(utf8.encode(text!));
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

  // Раздаванията и резултатите са от examples/hands.cpp на DDS 2.9.0.
  final deal1 = Deal.tryParse(
    'N:QJ6.K652.J85.T98 873.J97.AT764.Q4 K5.T83.KQ9.A7652 AT942.AQ4.32.KJ3',
  )!;
  final deal3 = Deal.tryParse(
    'N:73.QJT.AQ54.T752 QT6.876.KJ9.AQ84 5.A95432.7632.K6 AKJ9842.K.T8.J93',
  )!;

  Game game(int board, {Deal? deal, int? hcp}) => Game(
    board: Board.auto(board),
    contract: Contract(level: 2, suit: Suit.spade),
    declarer: Direction.west,
    tricksWon: 7,
    deal: deal,
    hcp: hcp,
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
      expect(find.text('NS -110'), findsOneWidget);
      expect(find.text(' EW'), findsOneWidget);
      expect(
        find.textContaining('Взети 7, възможни 8 (-1)', findRichText: true),
        findsOneWidget,
      );
    });
  }

  // Борд 8: дилър West, без зона, оптимумът е 3NT за NS.
  final deal8 = Deal.tryParse(
    'N:K4.96.8654.AJT32 AQJ.KT8.QJT97.76 9653.AQ32.AK.K84 T872.J754.32.Q95',
  )!;

  for (final (size, theme, textScale) in const [
    (Size(360, 740), ThemeMode.light, 1.0),
    (Size(360, 740), ThemeMode.dark, 1.5),
    (Size(1366, 768), ThemeMode.dark, 1.0),
  ]) {
    testWidgets('Диаграма при ${size.width}, ${theme.name}, ×$textScale', (
      tester,
    ) async {
      setSize(tester, size);
      tester.platformDispatcher.textScaleFactorTestValue = textScale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      ThemeService.themeMode.value = theme;
      addTearDown(() => ThemeService.themeMode.value = ThemeMode.system);
      await tester.pumpWidget(const BridgeScoreApp());
      tester
          .state<NavigatorState>(find.byType(Navigator).first)
          .push(
            MaterialPageRoute<void>(
              builder: (_) => Scaffold(
                body: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    DealCard(
                      deal: deal8,
                      board: Board.auto(8),
                      game: null,
                      onEdit: () {},
                    ),
                  ],
                ),
              ),
            ),
          );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      List<String?> texts(String key) => [
        for (final text in tester.widgetList<Text>(
          find.descendant(
            of: find.byKey(ValueKey(key)),
            matching: find.byType(Text),
          ),
        ))
          text.data,
      ];

      expect(texts('hand_north'), [
        ...['♠', 'K 4', '♥', '9 6'],
        ...['♦', '8 6 5 4', '♣', 'A J 10 3 2'],
      ]);
      expect(texts('hand_east'), [
        ...['♠', 'A Q J', '♥', 'K 10 8'],
        ...['♦', 'Q J 10 9 7', '♣', '7 6'],
      ]);
      expect(texts('hand_south'), [
        ...['♠', '9 6 5 3', '♥', 'A Q 3 2'],
        ...['♦', 'A K', '♣', 'K 8 4'],
      ]);
      expect(texts('hand_west'), [
        ...['♠', '10 8 7 2', '♥', 'J 7 5 4'],
        ...['♦', '3 2', '♣', 'Q 9 5'],
      ]);

      await waitForAnalysis(tester);
      await tester.pumpAndSettle();

      String? value(String key) =>
          tester.widget<Text>(find.byKey(ValueKey(key))).data;
      expect(
        [for (final d in Direction.values) value('hcp_${d.name}')],
        ['8', '13', '16', '3'],
      );
      List<String?> levels(Direction hand) => [
        for (final suit in Suit.values) value('dd_${hand.name}_${suit.name}'),
      ];
      expect(levels(Direction.north), ['4', '2', '2', '1', '3']);
      expect(levels(Direction.south), ['4', '2', '2', '1', '3']);
      expect(levels(Direction.east), List.filled(5, '–'));
      expect(levels(Direction.west), List.filled(5, '–'));

      expect(find.text('Запад'), findsOneWidget);
      expect(find.text('Никой'), findsOneWidget);
      expect(find.text('3NT', findRichText: true), findsOneWidget);
      expect(find.text(' NS'), findsOneWidget);
      expect(find.text('NS +400'), findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byType(FittedBox).first).width,
        lessThanOrEqualTo(420),
      );
    });
  }

  testWidgets('Диаграма без анализ: ръцете се виждат и при грешка', (
    tester,
  ) async {
    for (final failed in [false, true]) {
      await tester.pumpWidget(
        MaterialApp(
          home: DealDiagram(deal: deal8, board: Board.auto(8), failed: failed),
        ),
      );
      expect(find.text('A J 10 3 2'), findsOneWidget);
      expect(
        find.text(failed ? 'Анализът\nне успя' : 'Изчислява се…'),
        findsOneWidget,
      );
    }
  });

  testWidgets('Договорът следва размера на системния шрифт', (tester) async {
    final contract = Contract(level: 3, suit: Suit.noTrump);
    final widths = <double>[];
    for (final scale in [1.0, 2.0]) {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery.withClampedTextScaling(
            minScaleFactor: scale,
            child: Center(child: ContractText(contract)),
          ),
        ),
      );
      widths.add(tester.getSize(find.byType(ContractText)).width);
    }
    expect(widths[1], widths[0] * 2);
  });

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
    expect(find.text('NS -110'), findsOneWidget);

    await tester.tap(find.text('ЗАПАЗИ РЕЗУЛТАТА'));
    await tester.pumpAndSettle();
    final data = await StorageService.loadMatchData('1');
    for (final table in ['table1', 'table2']) {
      final saved = Match.fromJson(data![table] as Map<String, dynamic>);
      expect(saved.getGameByBoardNumber(1)!.deal, deal1, reason: table);
      expect(saved.getGameByBoardNumber(2)!.deal, isNull, reason: table);
    }
  });

  testWidgets('Атака: колко взятки подарява', (tester) async {
    // Срещу 2♠ от Запад играе Север; възможните взятки са 8.
    final leads = (await tester.runAsync(
      () => analysePlay(
        Play(
          deal: deal1,
          contract: Contract(level: 2, suit: Suit.spade),
          declarer: Direction.west,
        ),
      ),
    ))!;
    expect(leads.nonNulls, hasLength(13));
    expect(leads, isNot(contains(7)));
    for (final (lead, text) in [
      (leads.indexOf(8), 'без загуба'),
      (leads.indexOf(9), 'подарява 1 взятка'),
      (deal1.owners.indexOf(Direction.east), 'не е в ръката на Север'),
    ]) {
      expect(lead, isNonNegative, reason: text);
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          home: Scaffold(
            body: SingleChildScrollView(
              child: DealCard(
                deal: deal1,
                board: Board.auto(1),
                game: Game(
                  board: Board.auto(1),
                  contract: Contract(level: 2, suit: Suit.spade),
                  declarer: Direction.west,
                  tricksWon: 7,
                  lead: lead,
                ),
                onEdit: null,
              ),
            ),
          ),
        ),
      );
      await waitForAnalysis(tester);
      await tester.pumpAndSettle();
      expect(
        find.text('Атака ${Deal.cardText(lead)}: $text', findRichText: true),
        findsOneWidget,
      );
    }
  });

  // 400, а не 360: с широкия тестов шрифт заглавието в резултатите не се събира.
  for (final size in const [Size(400, 740), Size(740, 360)]) {
    testWidgets('Отборно: липсващи бордове и VP при ${size.width}', (
      tester,
    ) async {
      setSize(tester, size);
      await tester.pumpWidget(
        MaterialApp(
          home: MatchScreen(
            mode: MatchMode.teamMatch,
            existingTable1: Match(
              initialGames: [for (var i = 1; i <= 20; i++) game(i)],
            ),
            existingTable2: Match(initialGames: [game(1), game(30)]),
            savedMatchId: '1',
            savedMatchName: 'Отборен',
          ),
        ),
      );
      await tester.pumpAndSettle();
      const missing =
          'Липсват на маса 1: 30\n'
          'Липсват на маса 2: 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13 и още 7';
      expect(find.text(missing), findsOneWidget);
      expect(find.text('10.00 VP'), findsNWidgets(2));
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('РЕЗУЛТАТИ'));
      await tester.pumpAndSettle();
      expect(find.text(missing), findsOneWidget);
      expect(find.text('10.00 VP'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    });
  }

  group('HCP от картите в каре', () {
    Future<void> open(WidgetTester tester, GameInputScreen screen) async {
      setSize(tester, const Size(1366, 1100));
      await tester.pumpWidget(MaterialApp(home: screen));
      await waitForAnalysis(tester);
    }

    String hcp(WidgetTester tester) =>
        tester.widget<TextField>(find.byType(TextField).first).controller!.text;

    testWidgets('друг борд: старото HCP не важи, новите карти са скрити', (
      tester,
    ) async {
      await open(
        tester,
        GameInputScreen(
          showHcpField: true,
          existingGame: game(1),
          knownDeal: (board) => {1: deal1, 2: deal3}[board],
        ),
      );
      expect(hcp(tester), '19');
      expect(find.byType(DealDiagram), findsOneWidget);

      Future<void> pickBoard(int number) async {
        await tester.tap(find.byKey(const ValueKey('board_picker')));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.tap(find.text('$number').last);
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await waitForAnalysis(tester);
      }

      // Борд 2 още не е игран – картите и HCP не бива да се издават.
      await pickBoard(2);
      expect(hcp(tester), isEmpty);
      expect(find.byType(DealDiagram), findsNothing);
      await tester.enterText(find.byType(TextField).first, '5');
      await tester.pump();
      expect(find.textContaining('По картите'), findsNothing);
      await tester.enterText(find.byType(TextField).first, '');
      // Борд 3 е без карти.
      await pickBoard(3);
      expect(hcp(tester), isEmpty);
      expect(find.text('Въведете 0–40'), findsOneWidget);
      // Обратно на записания борд.
      await pickBoard(1);
      expect(hcp(tester), '19');
      expect(find.byType(DealDiagram), findsOneWidget);
    });

    testWidgets('записаното HCP не се сменя, само се показва разлика', (
      tester,
    ) async {
      await open(
        tester,
        GameInputScreen(
          showHcpField: true,
          existingGame: game(1, deal: deal1, hcp: 22),
        ),
      );
      expect(hcp(tester), '22');
      expect(find.text('По картите: 19'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, '19');
      await tester.pump();
      expect(find.text('По картите: 19'), findsNothing);
    });
  });

  group('Импорт от PBN', () {
    final file =
        '[Board "1"]\n[Deal "${deal1.toPbn()}"]\n\n'
        '[Board "2"]\n[Deal "${deal3.toPbn()}"]\n';

    Future<void> import(
      WidgetTester tester,
      MatchScreen screen,
      String? text,
    ) async {
      setSize(tester, const Size(1366, 1100));
      final old = FilePickerPlatform.instance;
      FilePickerPlatform.instance = FakeFilePicker(text);
      addTearDown(() => FilePickerPlatform.instance = old);
      await tester.pumpWidget(MaterialApp(home: screen));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Импорт от PBN'));
      await tester.pumpAndSettle();
    }

    MatchScreen kare(Match match) => MatchScreen(
      mode: MatchMode.singleTable,
      existingSingleMatch: match,
      savedMatchId: '1',
      savedMatchName: 'Каре',
    );

    testWidgets('каре: изиграни и бъдещи бордове', (tester) async {
      final match = Match(initialGames: [game(1, deal: deal3, hcp: 22)]);
      await import(tester, kare(match), file);
      expect(
        find.textContaining('Ще се заменят различни карти в бордове 1.'),
        findsOneWidget,
      );
      expect(
        find.textContaining('HCP не съвпада с картите в бордове 1.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Импортирай'));
      await tester.pumpAndSettle();
      expect(find.text('Внесени раздавания: 2'), findsOneWidget);

      final data = await StorageService.loadMatchData('1');
      final saved = Match.fromJson(
        data!['singleMatch'] as Map<String, dynamic>,
      );
      expect(saved.games.single.deal, deal1);
      expect(saved.games.single.hcp, 22);
      expect(saved.dealFor(2), deal3);

      // Новият борд 2 не издава картите и HCP преди записа.
      await tester.pump(const Duration(seconds: 7)); // „Върни“ се скрива
      await tester.pumpAndSettle();
      await tester.tap(find.text('ДОБАВИ БОРД'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, isEmpty);
      expect(find.byType(DealDiagram), findsNothing);
      expect(find.text('анонси, атака, карти, бележка'), findsOneWidget);
      await tester.tap(find.text('Още'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Картите ще се покажат'));
      await tester.pumpAndSettle();
      expect(find.byType(DealInputScreen), findsNothing);

      // След записа HCP е от картите, а „Hand“ показва анализа.
      await tester.tap(find.text('Всички пас'));
      await tester.pump();
      await tester.tap(find.text('ЗАПАЗИ РЕЗУЛТАТА'));
      await tester.pumpAndSettle();
      expect(match.getGameByBoardNumber(2)!.hcp, deal3.nsHcp);
      expect(match.getGameByBoardNumber(2)!.deal, deal3);
      await tester.tap(find.byTooltip('Hand').last);
      await tester.pump();
      await waitForAnalysis(tester);
      final diagram = tester.widget<DealDiagram>(find.byType(DealDiagram));
      expect(diagram.deal, deal3);
      expect(diagram.result, isNotNull);
    });

    testWidgets('„Hand“ на телефон, само за бордове с карти', (tester) async {
      setSize(tester, const Size(360, 740));
      await tester.pumpWidget(
        MaterialApp(
          home: kare(
            Match(
              initialGames: [
                game(1, deal: deal1, hcp: 19),
                game(3),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Hand')); // само един
      await tester.pump();
      await waitForAnalysis(tester);
      await tester.pumpAndSettle();
      expect(find.text('NS -110'), findsOneWidget);
      expect(
        find.text('Взети 7, възможни 8 (-1)', findRichText: true),
        findsOneWidget,
      );

      // Разиграването е с картите и договора на борда и се връща тук.
      await tester.tap(find.text('Разиграй'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final play = tester.widget<PlayScreen>(find.byType(PlayScreen));
      expect(play.deal, deal1);
      expect((play.contract.level, play.contract.suit), (2, Suit.spade));
      expect(play.declarer, Direction.west);
      await tester.pageBack();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(PlayScreen), findsNothing);
      expect(find.byType(DealDiagram), findsOneWidget);

      await tester.tap(find.text('Затвори'));
      await tester.pumpAndSettle();
      expect(find.byType(DealDiagram), findsNothing);
    });

    for (final kareMode in [true, false]) {
      testWidgets('борд като картинка (каре: $kareMode)', (tester) async {
        setSize(tester, const Size(360, 740));
        final picker = FakeFilePicker('');
        FilePickerPlatform.instance = picker;
        final noted = game(1, deal: deal1, hcp: 19).withNoteOf(
          Game.passedOut(
            board: Board.auto(1),
            note: 'Лична бележка',
            discuss: true,
          ),
        );
        // Тъмната тема не бива да влиза в картинката.
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark(),
            home: kareMode
                ? kare(Match(initialGames: [noted]))
                : MatchScreen(
                    mode: MatchMode.teamMatch,
                    existingTable1: Match(initialGames: [noted]),
                    existingTable2: Match(
                      initialGames: [Game.passedOut(board: Board.auto(1))],
                    ),
                  ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Hand'));
        await tester.pump();
        await waitForAnalysis(tester);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Сподели'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final image = find.byType(BoardImage);
        Finder inImage(String text) => find.descendant(
          of: image,
          matching: find.text(text, findRichText: true),
        );
        expect(
          Theme.of(tester.element(inImage('NS +50'))).brightness,
          Brightness.light,
        );
        expect(inImage('Лична бележка'), findsNothing);
        expect(inImage('Маса 1'), kareMode ? findsNothing : findsOneWidget);
        expect(inImage('Всички пас'), kareMode ? findsNothing : findsOneWidget);
        expect(
          // Каре: EW са с 21 HCP и задължение 50, значи NS имат +100.
          inImage(kareMode ? 'IMP NS: +3' : 'IMP отбор A: +2'),
          findsOneWidget,
        );

        // Записът е истински PNG и затваря прегледа.
        await tester.runAsync(() async {
          await tester.tap(find.text('Запази'));
          await Future<void>.delayed(const Duration(seconds: 1));
        });
        await tester.pumpAndSettle();
        expect(picker.savedName, 'Борд 1.png');
        expect(picker.savedBytes!.sublist(1, 4), 'PNG'.codeUnits);
        expect(image, findsNothing);
        expect(find.byType(DealDiagram), findsOneWidget);
      });
    }

    testWidgets('„Hand“ при четири паса е без „Разиграй“', (tester) async {
      setSize(tester, const Size(360, 740));
      await tester.pumpWidget(
        MaterialApp(
          home: kare(
            Match(
              initialGames: [
                Game.passedOut(board: Board.auto(1), hcp: 19, deal: deal1),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Hand'));
      await tester.pump();
      await waitForAnalysis(tester);
      expect(find.byType(DealDiagram), findsOneWidget);
      expect(find.text('Разиграй'), findsNothing);
    });

    for (final cancelled in [false, true]) {
      testWidgets('експорт, отказ: $cancelled', (tester) async {
        final old = FilePickerPlatform.instance;
        final picker = FakeFilePicker(cancelled ? null : '');
        FilePickerPlatform.instance = picker;
        addTearDown(() => FilePickerPlatform.instance = old);
        await tester.pumpWidget(
          MaterialApp(
            home: MatchScreen(
              mode: MatchMode.singleTable,
              existingSingleMatch: Match(initialGames: [game(1, deal: deal1)])
                ..importedDeals[2] = deal3,
              savedMatchId: '1',
              savedMatchName: 'Мач 28.12.2026 16:41',
            ),
          ),
        );
        await tester.tap(find.byType(PopupMenuButton<String>));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Експорт на мача (PBN)'));
        await tester.pumpAndSettle();
        expect(
          find.text('Резултати в PBN файла: 1'),
          cancelled ? findsNothing : findsOneWidget,
        );
        if (cancelled) return;
        expect(picker.savedName, 'Мач 28.12.2026 16-41.pbn');
        expect(picker.savedText, contains('[Deal "${deal1.toPbn()}"]'));
        expect(picker.savedText, isNot(contains(deal3.toPbn())));
      });
    }

    testWidgets('експорт на празен мач', (tester) async {
      await tester.pumpWidget(MaterialApp(home: kare(Match())));
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Експорт на мача (PBN)'));
      await tester.pumpAndSettle();
      expect(find.text('Няма записани бордове за експорт'), findsOneWidget);
    });

    testWidgets('отборно: и за двете маси', (tester) async {
      final table1 = Match(initialGames: [game(1)]);
      final table2 = Match(initialGames: [game(1), game(3)]);
      await import(
        tester,
        MatchScreen(
          mode: MatchMode.teamMatch,
          existingTable1: table1,
          existingTable2: table2,
          savedMatchId: '1',
          savedMatchName: 'Отборен',
        ),
        file,
      );
      await tester.tap(find.text('Импортирай'));
      await tester.pumpAndSettle();
      for (final table in [table1, table2]) {
        expect(table.getGameByBoardNumber(1)!.deal, deal1);
        expect(table.dealFor(2), deal3);
      }
      expect(table2.getGameByBoardNumber(3)!.deal, isNull);
    });

    Future<Match> savedMatch(String table) async {
      final data = await StorageService.loadMatchData('1');
      return Match.fromJson(data![table] as Map<String, dynamic>);
    }

    /// Разиграване от борда (2♠ от Запад): Север атакува, после Изток.
    final started = [
      deal1.owners.indexOf(Direction.north),
      deal1.owners.indexOf(Direction.east),
    ];

    testWidgets('каре: резултати и „Върни“', (tester) async {
      final match = Match(
        initialGames: [
          game(1, deal: deal3, hcp: 22),
          game(6, deal: deal3, hcp: 9),
        ],
      );
      final text = buildPbn([
        Match(
          initialGames: [
            game(1, deal: deal1, hcp: 19),
            Game.passedOut(board: Board.auto(2), hcp: 24),
            game(3), // без HCP няма задължение
            game(6, hcp: 11), // без карти във файла
          ],
        ),
      ]);
      await import(tester, kare(match), text);
      expect(find.textContaining('Резултати: 3 (бордове 1, 2, 6)'), findsOne);
      expect(
        find.textContaining('ще замени записаните бордове 1, 6'),
        findsOne,
      );
      expect(find.textContaining('липсва HCP: 3.'), findsOne);
      await tester.tap(find.text('С резултатите'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Внесени резултати: 3'), findsOneWidget);

      var saved = await savedMatch('singleMatch');
      expect(saved.games.map((g) => (g.board.number, g.hcp)), [
        (1, 19),
        (2, 24),
        (6, 11),
      ]);
      expect(saved.getGameByBoardNumber(1)!.deal, deal1);
      expect(saved.getGameByBoardNumber(6)!.deal, deal3); // остават старите

      await tester.tap(find.text('Върни'));
      await tester.pumpAndSettle();
      saved = await savedMatch('singleMatch');
      expect(saved.games.map((g) => (g.board.number, g.hcp)), [
        (1, 22),
        (6, 9),
      ]);
      expect(saved.getGameByBoardNumber(1)!.deal, deal3);
      expect(saved.importedDeals, isEmpty);
    });

    testWidgets('„Само картите“ не внася резултатите', (tester) async {
      final match = Match();
      await import(
        tester,
        kare(match),
        buildPbn([
          Match(initialGames: [game(1, deal: deal1, hcp: 19)]),
        ]),
      );
      await tester.tap(find.text('Само картите'));
      await tester.pumpAndSettle();
      expect(match.games, isEmpty);
      expect(match.dealFor(1), deal1);
    });

    testWidgets('отборно: резултатите влизат в своята маса', (tester) async {
      final table1 = Match(initialGames: [game(1)]);
      final table2 = Match();
      final text = buildPbn([
        Match(initialGames: [game(1, deal: deal1)]),
        Match(
          initialGames: [
            game(1, deal: deal1),
            game(3),
          ],
        ),
      ]);
      await import(
        tester,
        MatchScreen(
          mode: MatchMode.teamMatch,
          existingTable1: table1,
          existingTable2: table2,
          savedMatchId: '1',
          savedMatchName: 'Отборен',
        ),
        text,
      );
      expect(find.textContaining('на маса 2: 2 (бордове 1, 3)'), findsOne);
      await tester.tap(find.text('С резултатите'));
      await tester.pumpAndSettle();
      expect(table1.games.map((g) => g.board.number), [1]);
      expect(table2.games.map((g) => g.board.number), [1, 3]);
      expect(table2.getGameByBoardNumber(1)!.deal, deal1);

      await tester.tap(find.text('Върни'));
      await tester.pumpAndSettle();
      expect((await savedMatch('table2')).games, isEmpty);

      // Същият файл в каре дава само картите.
      final single = Match();
      await tester.pumpWidget(const SizedBox());
      await import(tester, kare(single), text);
      expect(find.textContaining('са от отборен мач'), findsOneWidget);
      expect(find.text('С резултатите'), findsNothing);
      await tester.tap(find.text('Импортирай'));
      await tester.pumpAndSettle();
      expect((single.gameCount, single.dealFor(1)), (0, deal1));
    });

    testWidgets('разиграването се пази с борда', (tester) async {
      setSize(tester, const Size(400, 860));
      final match = Match(initialGames: [game(1, deal: deal1, hcp: 19)]);
      await tester.pumpWidget(MaterialApp(home: kare(match)));
      await tester.pumpAndSettle();

      Future<PlayScreen> openPlay() async {
        await tester.tap(find.text('Разиграй'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        return tester.widget<PlayScreen>(find.byType(PlayScreen));
      }

      await tester.tap(find.byTooltip('Hand'));
      await tester.pump();
      await waitForAnalysis(tester);
      final play = await openPlay();
      expect(play.saved, isEmpty);
      expect(await play.onSave!(started), isTrue);
      await tester.pump();
      expect((await savedMatch('singleMatch')).games.single.play, started);
      await tester.pageBack();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      // „Hand“ отдолу е отворен преди записа, но взема новото.
      expect((await openPlay()).saved, started);
      await tester.pageBack();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Затвори'));
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();

      Future<void> edit(String option) async {
        await tester.tap(find.byKey(const Key('game_1')));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await waitForAnalysis(tester);
        final chip = find.widgetWithText(ChoiceChip, option);
        await tester.ensureVisible(chip);
        await tester.pump();
        await tester.tap(chip);
        await tester.pump();
        await tester.tap(find.text('ЗАПАЗИ РЕЗУЛТАТА'));
        await tester.pumpAndSettle();
      }

      // Нивото не го променя, козът – да.
      await edit('3');
      expect(match.games.single.contract!.level, 3);
      expect(match.games.single.play, started);
      await edit('NT');
      expect(match.games.single.contract!.suit, Suit.noTrump);
      expect(match.games.single.play, isEmpty);
      expect(
        find.textContaining('Записаното разиграване е изтрито'),
        findsOneWidget,
      );
    });

    testWidgets('„Разиграване по бордове“ от менюто на мача', (tester) async {
      setSize(tester, const Size(400, 860));
      final match = Match(
        initialGames: [
          game(1, deal: deal1, hcp: 19),
          game(2, hcp: 20),
          Game.passedOut(board: Board.auto(3), hcp: 20, deal: deal3),
        ],
      )..importedDeals[8] = deal8;
      await tester.pumpWidget(MaterialApp(home: kare(match)));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Разиграване по бордове'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await waitForAnalysis(tester);
      // Картите на неизиграния борд 8 остават скрити.
      expect(find.byKey(const ValueKey('board_1')), findsOneWidget);
      expect(find.byKey(const ValueKey('board_2')), findsNothing);
      expect(find.byKey(const ValueKey('board_8')), findsNothing);

      // Предлага се изиграният договор и разиграването се пази с борда.
      LevelChips level() => tester.widget(find.byType(LevelChips));
      expect(level().selected, 2);
      await tester.tap(find.text('Разиграй'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final play = tester.widget<PlayScreen>(find.byType(PlayScreen));
      expect((play.deal, play.board!.number), (deal1, 1));
      expect(await play.onSave!(started), isTrue);
      expect(match.games.first.play, started);
      await tester.pageBack();
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      // При четири паса остава само оптималният договор.
      await tester.tap(find.byKey(const ValueKey('board_3')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await waitForAnalysis(tester);
      expect(level().selected, isNotNull);
      expect(find.text('Разиграй'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pump(const Duration(seconds: 6));
    });

    testWidgets('други карти изтриват разиграването след предупреждение', (
      tester,
    ) async {
      final match = Match(
        initialGames: [game(1, deal: deal1, hcp: 19).withPlay(started)],
      );
      await import(
        tester,
        kare(match),
        '[Board "1"]\n[Deal "${deal3.toPbn()}"]\n',
      );
      expect(
        find.textContaining('изтрие записаното разиграване на бордове 1.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Импортирай'));
      await tester.pumpAndSettle();
      expect((await savedMatch('singleMatch')).games.single.play, isEmpty);
      await tester.tap(find.text('Върни'));
      await tester.pumpAndSettle();
      expect((await savedMatch('singleMatch')).games.single.play, started);
    });

    testWidgets('отказ и чужд файл не променят мача', (tester) async {
      final match = Match(initialGames: [game(1)]);
      await import(tester, kare(match), file);
      await tester.tap(find.text('Отказ'));
      await tester.pumpAndSettle();
      expect(match.dealFor(1), isNull);

      await import(tester, kare(match), 'не е PBN');
      expect(
        find.text('Във файла няма раздавания в PBN формат'),
        findsOneWidget,
      );
      await import(tester, kare(match), null);
      expect(find.byType(AlertDialog), findsNothing);
      expect(match.importedDeals, isEmpty);
    });
  });

  group('Анализ на мача', () {
    test('IMP спрямо par', () {
      // EW играят 2♠ с 7 взятки: NS +50, а par е NS −110 → 160 = 4 IMP.
      expect(AnalysedGame(game(1), deal1).impsVsPar(-110), 4);
      expect(AnalysedGame(game(1), deal1, table: 1).impsVsPar(-110), 4);
      // На маса 2 отбор A е EW.
      expect(AnalysedGame(game(1), deal1, table: 2).impsVsPar(-110), -4);
    });

    Future<void> open(WidgetTester tester, ResultsScreen screen) async {
      setSize(tester, const Size(500, 1200));
      await tester.pumpWidget(MaterialApp(home: screen));
      final tab = find.text('Анализ');
      if (tab.evaluate().isEmpty) return; // без карти няма раздели
      await tester.tap(tab);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      for (var i = 0; i < 100; i++) {
        await tester.pump();
        if (find.textContaining('Изчислени').evaluate().isEmpty) return;
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
      }
      fail('Анализът не приключи');
    }

    testWidgets('каре: само бордовете с карти', (tester) async {
      await open(
        tester,
        ResultsScreen(
          mode: MatchMode.singleTable,
          singleMatch: Match(
            initialGames: [
              game(1, deal: deal1, hcp: 19),
              game(3, hcp: 20),
            ],
          ),
        ),
      );
      expect(find.text('7 / 8 (-1)', findRichText: true), findsOneWidget);
      expect(find.text('-110'), findsOneWidget);
      final analysis = tester.widget<MatchAnalysis>(find.byType(MatchAnalysis));
      expect(analysis.games.map((g) => g.game.board.number), [1]);
    });

    testWidgets('отборно: картите от едната маса важат за двете', (
      tester,
    ) async {
      await open(
        tester,
        ResultsScreen(
          mode: MatchMode.teamMatch,
          table1: Match(initialGames: [game(1, deal: deal1)]),
          table2: Match(initialGames: [game(1)]),
        ),
      );
      final analysis = tester.widget<MatchAnalysis>(find.byType(MatchAnalysis));
      expect(analysis.games.map((g) => g.table), [1, 2]);
      // Договорът е колкото par, затова всичко е от играта. „+4“ е в IMP и
      // „Игра“ на маса 1, „-4“ – на маса 2, а сборът за мача е 0.
      expect(find.text('+4'), findsNWidgets(2));
      expect(find.text('-4'), findsNWidgets(2));
      for (final part in ['IMP (A)', 'Договор', 'Атака', 'Игра']) {
        final total = tester.widget<Text>(find.byKey(ValueKey('total_$part')));
        expect(total.data, '0', reason: part);
      }
    });

    testWidgets('атаката е отделно от играта', (tester) async {
      final leads = (await tester.runAsync(
        () => analysePlay(
          Play(
            deal: deal1,
            contract: Contract(level: 2, suit: Suit.spade),
            declarer: Direction.west,
          ),
        ),
      ))!;
      final given = leads.indexOf(9); // възможните са 8
      final base = game(1, deal: deal1, hcp: 19);
      await open(
        tester,
        ResultsScreen(
          mode: MatchMode.singleTable,
          singleMatch: Match(
            initialGames: [
              Game(
                board: base.board,
                contract: base.contract!,
                declarer: base.declarer!,
                tricksWon: 7,
                hcp: 19,
                deal: deal1,
                lead: given,
              ),
              Game.passedOut(board: Board.auto(3), hcp: 20, deal: deal3),
            ],
          ),
        ),
      );
      String total(String part) =>
          tester.widget<Text>(find.byKey(ValueKey('total_$part'))).data!;
      for (var i = 0; i < 100 && total('Игра') == '…'; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
      }
      // 9 взятки са −140 за NS: 30 точки под par, т.е. −1; после +50 е +4.
      expect(
        find.text('${Deal.cardText(given)} -1', findRichText: true),
        findsOneWidget,
      );
      expect(total('Атака'), '-1');
      expect(total('Игра'), '+5');
      expect(int.parse(total('IMP (NS)')), int.parse(total('Договор')) + 4);
    });

    testWidgets('грешките от разиграването отварят своя ход', (tester) async {
      final contract = Contract(level: 2, suit: Suit.spade);
      final start = Play(
        deal: deal1,
        contract: contract,
        declarer: Direction.west,
      );
      final leads = (await tester.runAsync(() => analysePlay(start)))!;
      final bad = leads.indexOf(9);
      // Атаката подарява взятка, следващите карти са най-добрите.
      final line = (await tester.runAsync(() async {
        var play = start.play(bad);
        while (play.cards.length < 6) {
          final tricks = await analysePlay(play);
          play = play.play(
            play.legalCards.firstWhere(
              (c) => givenTricks(play, tricks, c) == 0,
            ),
          );
        }
        return play.cards;
      }))!;
      final opened = <int?>[];
      await open(
        tester,
        ResultsScreen(
          mode: MatchMode.singleTable,
          singleMatch: Match(
            initialGames: [game(1, deal: deal1, hcp: 19).withPlay(line)],
          ),
          onPlay: (match, board, {position}) async => opened.add(position),
        ),
      );
      for (
        var i = 0;
        i < 100 && find.textContaining('Проверени').evaluate().isNotEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump();
      }
      final mistake = find.text(
        'Взятка 1: Север, ${Deal.cardText(bad)} подарява 1 взятка',
        findRichText: true,
      );
      expect(mistake, findsOneWidget);
      expect(find.textContaining('подарява', findRichText: true), findsOne);
      await tester.ensureVisible(mistake);
      await tester.tap(mistake);
      expect(opened, [0]);
      expect(tester.takeException(), isNull);
    });

    testWidgets('„Разиграй“ за всяка маса с договор', (tester) async {
      final table1 = Match(
        initialGames: [
          game(1, deal: deal1),
          Game.passedOut(board: Board.auto(3), deal: deal3),
        ],
      );
      final table2 = Match(initialGames: [game(1), game(3)]);
      final opened = <(Match, int)>[];
      await open(
        tester,
        ResultsScreen(
          mode: MatchMode.teamMatch,
          table1: table1,
          table2: table2,
          onPlay: (match, board, {position}) async =>
              opened.add((match, board)),
        ),
      );
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pump();
        await tester.tap(finder);
        await tester.pump();
      }

      await tap(find.text('Разиграй (маса 1)'));
      await tap(find.text('Разиграй (маса 2)'));
      await tap(find.byKey(const ValueKey('board_3')));
      expect(find.text('Разиграй (маса 1)'), findsNothing); // четири паса
      await tap(find.text('Разиграй (маса 2)'));
      expect(opened, [(table1, 1), (table2, 1), (table2, 3)]);
    });

    testWidgets('диаграма: номера, Предишен, Следващ и ред от таблицата', (
      tester,
    ) async {
      setSize(tester, const Size(400, 740));
      await tester.pumpWidget(const BridgeScoreApp());
      tester
          .state<NavigatorState>(find.byType(Navigator).first)
          .push(
            MaterialPageRoute<void>(
              builder: (_) => ResultsScreen(
                mode: MatchMode.teamMatch,
                table1: Match(
                  initialGames: [
                    game(1, deal: deal1),
                    game(3, deal: deal3),
                    game(5), // без карти – няма го в диаграмата
                    game(8, deal: deal8),
                  ],
                ),
                table2: Match(initialGames: [game(1), game(3), game(8)]),
              ),
            ),
          );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      // Отворен ред, за да се провери, че се помни при смяна на раздела.
      await tester.tap(find.byKey(const ValueKey('result_3')));
      await tester.pump();
      expect(find.byType(MatchAnalysis), findsNothing);
      await tester.tap(find.text('Анализ'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await waitForAnalysis(tester);

      DealDiagram diagram() => tester.widget(find.byType(DealDiagram));
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pump();
        await tester.tap(finder);
        await tester.pump();
        await waitForAnalysis(tester);
        await tester.pumpAndSettle();
      }

      bool enabled(String label) => tester
          .widget<ButtonStyleButton>(
            find.ancestor(
              of: find.text(label),
              matching: find.bySubtype<OutlinedButton>(),
            ),
          )
          .enabled;

      expect(diagram().board.number, 1);
      expect(diagram().games, hasLength(2));
      expect(find.byKey(const ValueKey('board_5')), findsNothing);
      expect((enabled('Предишен'), enabled('Следващ')), (false, true));

      await tap(find.text('Следващ'));
      expect((diagram().board.number, diagram().deal), (3, deal3));
      await tap(find.byKey(const ValueKey('board_8')));
      expect((diagram().board.number, diagram().deal), (8, deal8));
      expect(find.text('NS +400'), findsOneWidget);
      expect((enabled('Предишен'), enabled('Следващ')), (true, false));
      await tap(find.text('Предишен'));
      expect(diagram().board.number, 3);

      // Ред от таблицата връща диаграмата на екрана.
      await tap(
        find
            .descendant(
              of: find.byType(DataTable).last,
              matching: find.text('8'),
            )
            .last,
      );
      expect(diagram().board.number, 8);
      final top = tester.getTopLeft(find.byType(DealDiagram)).dy;
      expect(top, inInclusiveRange(0, 740));
      expect(tester.takeException(), isNull);

      // Отвореният ред и избраният борд се помнят при смяна на раздела.
      await tap(find.text('По бордове'));
      expect(find.textContaining('NS маса 1', findRichText: true), findsOne);
      await tap(find.text('Анализ'));
      expect(diagram().board.number, 8);
    });

    testWidgets('без карти няма анализ', (tester) async {
      await open(
        tester,
        ResultsScreen(
          mode: MatchMode.singleTable,
          singleMatch: Match(initialGames: [game(1, hcp: 20)]),
        ),
      );
      expect(find.byType(MatchAnalysis), findsNothing);
      expect(find.byType(TabBar), findsNothing);
    });
  });
}
