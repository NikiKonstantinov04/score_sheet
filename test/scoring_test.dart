import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:score_sheet/models/adjustments.dart';
import 'package:score_sheet/models/bid.dart';
import 'package:score_sheet/models/match.dart';
import 'package:score_sheet/models/board.dart';
import 'package:score_sheet/models/contract.dart';
import 'package:score_sheet/models/deal.dart';
import 'package:score_sheet/models/enums.dart';
import 'package:score_sheet/models/game.dart';
import 'package:score_sheet/models/play.dart';
import 'package:score_sheet/scoring/breakdown.dart';
import 'package:score_sheet/scoring/scoring.dart';
import 'package:score_sheet/scoring/kare.dart';
import 'package:score_sheet/services/pbn.dart';
import 'package:score_sheet/services/qr_service.dart';

const _pbn =
    'N:QJ6.K652.J85.T98 873.J97.AT764.Q4 K5.T83.KQ9.A7652 AT942.AQ4.32.KJ3';

void main() {
  group('Board', () {
    test('автоматично определя зона и дилър', () {
      final board1 = Board.auto(1);
      expect(board1.zone, Zones.none);
      expect(board1.dealer, Direction.north);

      final board5 = Board.auto(5);
      expect(board5.zone, Zones.ns);
      expect(board5.dealer, Direction.north);
    });

    test('цикличност на зоната', () {
      expect(Board.auto(1).zone, Board.auto(17).zone);
      expect(Board.auto(2).zone, Board.auto(18).zone);
      expect(Board.auto(16).zone, Board.auto(32).zone);
    });

    test('хвърля грешка при номер < 1', () {
      expect(() => Board.auto(0), throwsArgumentError);
    });
  });

  group('Contract', () {
    test('валиден договор', () {
      final c = Contract(level: 4, suit: Suit.spade);
      expect(c.level, 4);
      expect(c.suit, Suit.spade);
      expect(c.doubled, false);
      expect(c.redoubled, false);
    });

    test('невалидно ниво', () {
      expect(() => Contract(level: 0, suit: Suit.club), throwsArgumentError);
      expect(() => Contract(level: 8, suit: Suit.noTrump), throwsArgumentError);
    });

    test('не може едновременно контра и реконтра', () {
      expect(
        () => Contract(
          level: 2,
          suit: Suit.heart,
          doubled: true,
          redoubled: true,
        ),
        throwsArgumentError,
      );
    });
  });

  group('Game scoring', () {
    test('частичен договор', () {
      final board = Board.auto(1); // неуязвим
      final game = Game(
        board: board,
        contract: Contract(level: 2, suit: Suit.diamond),
        declarer: Direction.south,
        tricksWon: 8, // точно
      );
      // 2*20 = 40 + 50 частичен бонус = 90
      expect(game.score, 90);
    });

    test('гейм при уязвими', () {
      final board = Board.auto(2); // NS уязвими
      final game = Game(
        board: board,
        contract: Contract(level: 4, suit: Suit.spade),
        declarer: Direction.north,
        tricksWon: 10,
      );
      // 4*30=120 + 500 гейм бонус (уязвим) = 620
      expect(game.score, 620);
    });

    test('малък шлем', () {
      final board = Board.auto(1); // неуязвим
      final game = Game(
        board: board,
        contract: Contract(level: 6, suit: Suit.noTrump),
        declarer: Direction.south,
        tricksWon: 12,
      );
      // 40 + 5*30 = 190, гейм (>=100) => 300, малък шлем неуязвим => 500, общо 990
      expect(game.score, 990);
    });

    test('паднал без контра, неуязвим', () {
      final board = Board.auto(1); // неуязвим
      final game = Game(
        board: board,
        contract: Contract(level: 3, suit: Suit.heart),
        declarer: Direction.west,
        tricksWon: 7, // 9 необходими, 2 паднали
      );
      // 2 * 50 = 100 отрицателно
      expect(game.score, -100);
    });

    test('паднал без контра, уязвим', () {
      final board = Board.auto(3); // EW уязвими, декларант east
      final game = Game(
        board: board,
        contract: Contract(level: 2, suit: Suit.spade),
        declarer: Direction.east,
        tricksWon: 6, // 8 необходими, 2 паднали
      );
      // 2 * 100 = 200 отрицателно
      expect(game.score, -200);
    });

    test('паднал с контра, неуязвим', () {
      final board = Board.auto(1); // неуязвим
      final game = Game(
        board: board,
        contract: Contract(level: 4, suit: Suit.heart, doubled: true),
        declarer: Direction.south,
        tricksWon: 7, // 10 необходими, 3 паднали
      );
      // 100 + 200 + 200 = 500 отрицателно
      expect(game.score, -500);
    });

    test('паднал с реконтра, уязвим', () {
      final board = Board.auto(2); // NS уязвими, декларант north
      final game = Game(
        board: board,
        contract: Contract(level: 2, suit: Suit.diamond, redoubled: true),
        declarer: Direction.north,
        tricksWon: 6, // 8 необходими, 2 паднали
      );
      // 400 + 600 = 1000 отрицателно
      expect(game.score, -1000);
    });

    test('надвишени взятки при контра', () {
      final board = Board.auto(1); // неуязвим
      final game = Game(
        board: board,
        contract: Contract(level: 2, suit: Suit.club, doubled: true),
        declarer: Direction.south,
        tricksWon: 9, // 8 необходими, 1 надвишена
      );
      // Базови: 2*20 = 40, контра -> 80, частичен бонус 50, insult 50, надвишена 100
      // Общо 80+50+50+100 = 280
      expect(game.score, 280);
    });
  });

  group('scoreToImps', () {
    test('граници', () {
      expect(scoreToImps(0), 0);
      expect(scoreToImps(19), 0);
      expect(scoreToImps(20), 1);
      expect(scoreToImps(49), 1);
      expect(scoreToImps(50), 2);
      expect(scoreToImps(89), 2);
      expect(scoreToImps(90), 3);
    });

    test('всички граници от таблицата на WBF', () {
      // [най-малка разлика, най-голяма разлика, IMP]
      const table = [
        [0, 10, 0],
        [20, 40, 1],
        [50, 80, 2],
        [90, 120, 3],
        [130, 160, 4],
        [170, 210, 5],
        [220, 260, 6],
        [270, 310, 7],
        [320, 360, 8],
        [370, 420, 9],
        [430, 490, 10],
        [500, 590, 11],
        [600, 740, 12],
        [750, 890, 13],
        [900, 1090, 14],
        [1100, 1290, 15],
        [1300, 1490, 16],
        [1500, 1740, 17],
        [1750, 1990, 18],
        [2000, 2240, 19],
        [2250, 2490, 20],
        [2500, 2990, 21],
        [3000, 3490, 22],
        [3500, 3990, 23],
        [4000, 7600, 24],
      ];
      for (final row in table) {
        for (final score in [row[0], row[1]]) {
          expect(scoreToImps(score), row[2], reason: 'разлика $score');
          expect(scoreToImps(-score), -row[2], reason: 'разлика -$score');
        }
      }
    });

    test('отрицателни резултати', () {
      expect(scoreToImps(-100), -3); // abs(100) в [90,130)
      expect(scoreToImps(-420), -9);
    });
  });

  group('Match', () {
    test('добавяне и премахване', () {
      final match = Match();
      final board = Board.auto(1);
      final game = Game(
        board: board,
        contract: Contract(level: 1, suit: Suit.noTrump),
        declarer: Direction.south,
        tricksWon: 7,
      );
      match.addGame(game);
      expect(match.gameCount, 1);
      expect(match.containsBoard(1), true);

      final removed = match.removeGameByBoardNumber(1);
      expect(removed, isNotNull);
      expect(match.gameCount, 0);
      expect(match.containsBoard(1), false);
    });

    test('не позволява дублиран борд', () {
      final match = Match();
      final board1 = Board.auto(1);
      final game1 = Game(
        board: board1,
        contract: Contract(level: 1, suit: Suit.noTrump),
        declarer: Direction.south,
        tricksWon: 7,
      );
      match.addGame(game1);

      final board1Copy = Board.auto(1);
      final game2 = Game(
        board: board1Copy,
        contract: Contract(level: 2, suit: Suit.noTrump),
        declarer: Direction.north,
        tricksWon: 8,
      );
      expect(() => match.addGame(game2), throwsStateError);
    });

    test('totalNSScore', () {
      final match = Match();
      // NS играе 4♠ точно: +420 за NS
      match.addGame(
        Game(
          board: Board.auto(1),
          contract: Contract(level: 4, suit: Suit.spade),
          declarer: Direction.south,
          tricksWon: 10,
        ),
      );
      // EW играе 3NT точно: резултат +400 за EW => -400 за NS
      match.addGame(
        Game(
          board: Board.auto(2),
          contract: Contract(level: 3, suit: Suit.noTrump),
          declarer: Direction.east,
          tricksWon: 9,
        ),
      );
      expect(match.totalNSScore, 420 - 400);
    });
  });

  group('MatchScoring', () {
    test('каре IMP', () {
      final match = Match();
      match.addGame(
        Game(
          board: Board.auto(1),
          contract: Contract(level: 4, suit: Suit.spade),
          declarer: Direction.south,
          tricksWon: 10,
        ),
      );
      final scoring = MatchScoring.single(match);
      expect(scoring.getTotalImps(perspectiveNS: true), 9);
      expect(scoring.getTotalImps(perspectiveNS: false), -9);
    });

    test('отборен мач IMP', () {
      final match1 = Match();
      match1.addGame(
        Game(
          board: Board.auto(1),
          contract: Contract(level: 4, suit: Suit.spade),
          declarer: Direction.south,
          tricksWon: 10,
        ),
      );

      final match2 = Match();
      match2.addGame(
        Game(
          board: Board.auto(1),
          contract: Contract(level: 3, suit: Suit.noTrump),
          declarer: Direction.east,
          tricksWon: 9,
        ),
      );

      final teamMatch = TeamMatch(table1: match1, table2: match2);
      final scoring = MatchScoring.team(teamMatch);
      expect(scoring.getTotalImps(perspectiveNS: true), 13);
      expect(scoring.getTotalImps(perspectiveNS: false), -13);
    });

    test('хвърля грешка при липсваща игра в отборен мач', () {
      final match1 = Match();
      match1.addGame(
        Game(
          board: Board.auto(1),
          contract: Contract(level: 4, suit: Suit.spade),
          declarer: Direction.south,
          tricksWon: 10,
        ),
      );
      final match2 = Match(); // празен

      final teamMatch = TeamMatch(table1: match1, table2: match2);
      final scoring = MatchScoring.team(teamMatch);
      expect(
        () => scoring.getBoardImps(1, perspectiveNS: true),
        throwsStateError,
      );
    });
  });

  group('Наказания с контра/реконтра в зона', () {
    // Борд 4 – всички в зона
    test('4 паднали с контра в зона = -1100', () {
      final game = Game(
        board: Board.auto(4),
        contract: Contract(level: 4, suit: Suit.heart, doubled: true),
        declarer: Direction.north,
        tricksWon: 6,
      );
      expect(game.score, -1100);
    });

    test('5 паднали с контра в зона = -1400', () {
      final game = Game(
        board: Board.auto(4),
        contract: Contract(level: 4, suit: Suit.heart, doubled: true),
        declarer: Direction.north,
        tricksWon: 5,
      );
      expect(game.score, -1400);
    });

    test('4 паднали с реконтра в зона = -2200', () {
      final game = Game(
        board: Board.auto(4),
        contract: Contract(level: 4, suit: Suit.heart, redoubled: true),
        declarer: Direction.north,
        tricksWon: 6,
      );
      expect(game.score, -2200);
    });

    test('4 паднали с контра извън зона = -800', () {
      final game = Game(
        board: Board.auto(1),
        contract: Contract(level: 4, suit: Suit.heart, doubled: true),
        declarer: Direction.north,
        tricksWon: 6,
      );
      expect(game.score, -800);
    });
  });

  group('Каре – задължение на по-силната линия', () {
    test('EW имат 34 HCP, вземат 680 → NS +320', () {
      final r = calculateKare(nsScore: -680, nsHcp: 6, zone: Zones.none);
      expect(r.strongIsNS, false);
      expect(r.commitment, 1000);
      expect(r.netNS, 320);
    });

    test('NS имат 34 HCP, вземат 680 → NS -320', () {
      final r = calculateKare(nsScore: 680, nsHcp: 34, zone: Zones.none);
      expect(r.strongIsNS, true);
      expect(r.commitment, 1000);
      expect(r.netNS, -320);
    });

    test('20–20 HCP → задължение 0', () {
      final r = calculateKare(nsScore: 110, nsHcp: 20, zone: Zones.all);
      expect(r.commitment, 0);
      expect(r.netNS, 110);
    });

    test('Взима се зоната на по-силната линия (EW в зона, 34 HCP)', () {
      // EW в зона, задължение 1500; вземат 620 → EW -880 → NS +880
      final r = calculateKare(nsScore: -620, nsHcp: 6, zone: Zones.ew);
      expect(r.commitment, 1500);
      expect(r.netNS, 880);
    });

    test('IMP в каре използват същата логика', () {
      // Борд 1 (никой в зона), EW декларант, 4♠ +2 = 480
      final match = Match();
      match.addGame(
        Game(
          board: Board.auto(1),
          contract: Contract(level: 4, suit: Suit.spade),
          declarer: Direction.east,
          tricksWon: 12,
          hcp: 6,
        ),
      );
      final scoring = MatchScoring.single(match);
      // EW: 480 - 1000 = -520 → NS +520 → 11 IMP
      expect(scoring.getBoardImps(1, perspectiveNS: true), 11);
    });
  });

  test('QR не пренася анонсите, но запазва играта', () {
    final match = Match()
      ..addGame(
        Game(
          board: Board.auto(3),
          contract: Contract(level: 4, suit: Suit.spade),
          declarer: Direction.south,
          tricksWon: 10,
          bidding: const [Bid.bid(4, Suit.spade), Bid.pass()],
        ),
      );
    final s = QrPayload(tableNumber: 2, match: match).encode();
    expect(s.contains('bidding'), isFalse);
    final back = QrPayload.decode(s)!;
    expect(back.tableNumber, 2);
    expect(back.match.games.single.score, match.games.single.score);
  });

  test('PBN с много празни редове не спира приложението', () {
    final watch = Stopwatch()..start();
    expect(parsePbn('\n' * 2000000).deals, isEmpty);
    // Преди поправката 10 000 реда отнемаха над 2 секунди.
    expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
  });

  group('QR', () {
    Game g(int board, Contract contract, Direction declarer, int tricks) =>
        Game(
          board: Board.auto(board),
          contract: contract,
          declarer: declarer,
          tricksWon: tricks,
        );

    test('всички бои, посоки, контра, HCP и четири паса', () {
      final match = Match(
        initialGames: [
          g(1, Contract(level: 1, suit: Suit.club), Direction.north, 0),
          g(
            2,
            Contract(level: 7, suit: Suit.diamond, doubled: true),
            Direction.east,
            13,
          ),
          g(
            3,
            Contract(level: 4, suit: Suit.heart, redoubled: true),
            Direction.south,
            10,
          ),
          g(16, Contract(level: 4, suit: Suit.spade), Direction.west, 9),
          Game(
            board: Board.auto(17),
            contract: Contract(level: 3, suit: Suit.noTrump),
            declarer: Direction.north,
            tricksWon: 9,
            hcp: 24,
          ),
          Game.passedOut(board: Board.auto(18)),
          Game.passedOut(board: Board.auto(19), hcp: 0),
        ],
      );
      final text = QrPayload(tableNumber: 2, match: match).encode();
      expect(
        text,
        'BS2;2;1:1CN0;2:7DXE13;3:4HXXS10;16:4SW9;17:3NN9H24;18:P;19:PH0',
      );
      final back = QrPayload.decode(text)!;
      expect(back.tableNumber, 2);
      expect(back.match.toJson(), match.toJson());
    });

    test('атаката се пренася, с HCP и без', () {
      Game lead(int board, String card, {int? hcp}) => Game(
        board: Board.auto(board),
        contract: Contract(level: 4, suit: Suit.heart, doubled: true),
        declarer: Direction.south,
        tricksWon: 10,
        hcp: hcp,
        lead: [
          for (var i = 0; i < 52; i++)
            if (Deal.cardText(i) == card) i,
        ].single,
      );
      final match = Match(
        initialGames: [
          lead(1, '♣2'),
          lead(2, '♥10', hcp: 24),
          lead(3, '♦9'),
          lead(4, '♠A', hcp: 0),
        ],
      );
      final text = QrPayload(tableNumber: 1, match: match).encode();
      expect(
        text,
        'BS2;1;1:4HXS10LC2;2:4HXS10H24LHT;3:4HXS10LD9;4:4HXS10H0LSA',
      );
      expect(QrPayload.decode(text)!.match.toJson(), match.toJson());
    });

    test('40 борда са под 500 знака', () {
      // Дотук кодът е с едри точки; границата на един QR код е 2953.
      final match = Match(
        initialGames: [
          for (var n = 1; n <= 40; n++)
            g(
              n,
              Contract(level: 4, suit: Suit.heart, redoubled: true),
              Direction.south,
              10,
            ),
        ],
      );
      final text = QrPayload(tableNumber: 1, match: match).encode();
      expect(text.length, lessThan(500));
      expect(QrPayload.decode(text)!.match.games, hasLength(40));
    });

    test('каре е маса 0 и пренася HCP', () {
      const text = 'BS2;0;1:3NS9H25;2:PH18';
      final back = QrPayload.decode(text)!;
      expect(back.isKare, isTrue);
      expect(back.match.games.map((g) => g.hcp), [25, 18]);
      expect(back.encode(), text);
      expect(QrPayload.decode('BS2;1;1:P')!.isKare, isFalse);
    });

    test('чете кода на старата версия', () {
      final back = QrPayload.decode(
        '{"tableNumber":1,"match":{"games":[{"boardNumber":3,"contract":'
        '{"level":4,"suit":"spade","doubled":true,"redoubled":false},'
        '"declarer":"west","tricksWon":10}]}}',
      )!;
      expect(back.tableNumber, 1);
      expect(back.match.games.single.score, 790);
    });

    test('карти и анонси в стария код не се приемат', () {
      final back = QrPayload.decode(
        '{"tableNumber":1,"match":{"games":[{"boardNumber":1,"contract":'
        '{"level":3,"suit":"noTrump"},"declarer":"north","tricksWon":9,'
        '"deal":"$_pbn","bidding":[{"type":"bid","level":99,'
        '"suit":"spade"}]}],"deals":{"7":"$_pbn"}}}',
      )!;
      expect(back.match.games.single.deal, isNull);
      expect(back.match.games.single.bidding, isEmpty);
      expect(back.match.importedDeals, isEmpty);
    });

    test('чужд или повреден код → null', () {
      for (final bad in [
        '',
        'https://example.com',
        '{"a":1}',
        'BS2',
        'BS2;x',
        'BS3;1;1:P',
        'BS2;1;1:8NS9', // няма ниво 8
        'BS2;1;1:3NS14', // 14 взятки
        'BS2;1;0:P', // няма борд 0
        'BS2;1;1:P;1:P', // повторен борд
        'BS2;1;1:3NS', // отрязан
        'BS2;1', // без бордове би изтрил масата
        '{"tableNumber":1,"match":{}}',
        'BS2;3;1:P', // няма маса 3
        'BS2;-1;1:P',
        'BS2;0', // каре без бордове
        'BS2;1;1000:P',
        'BS2;1;1:3NS9H41',
        'BS2;1;1:PLSA', // няма атака при пас
        'BS2;1;1:3NS9LNA', // няма такава боя
        'BS2;1;1:3NS9LS1',
        'BS2;1;1:3NS9LS',
        'BS2;1;1:3NS9LSAH20', // разменен ред
        '{"tableNumber":1,"match":{"games":[{"boardNumber":1,"passedOut":true,'
            '"hcp":-1}]}}',
      ]) {
        expect(QrPayload.decode(bad), isNull, reason: bad);
      }
    });
  });

  test('Каре: таблицата е симетрична, в зона 37+ HCP → 2000', () {
    expect(getCommitment(37, true), 2000);
    expect(getCommitment(40, true), 2000);
    for (final v in [false, true]) {
      for (var h = 0; h <= 40; h++) {
        expect(
          getCommitment(h, v),
          -getCommitment(40 - h, v),
          reason: 'hcp=$h, зона=$v',
        );
      }
    }
  });

  group('Четири паса', () {
    Match only(Game g) => Match()..addGame(g);

    test('0 точки, без договор и декларант', () {
      final g = Game.passedOut(board: Board.auto(1));
      expect(g.isPassedOut, isTrue);
      expect(g.score, 0);
      expect(only(g).totalNSScore, 0);
    });

    test('каре: задължението се брои и в двете посоки, и в зона', () {
      int imps(int board, int hcp) => MatchScoring.single(
        only(Game.passedOut(board: Board.auto(board), hcp: hcp)),
      ).getTotalImps(perspectiveNS: true);

      expect(imps(1, 20), 0);
      expect(imps(1, 21), -2); // NS дължат 50
      expect(imps(1, 19), 2); // EW дължат 50
      expect(imps(1, 24), -5); // извън зона: 200
      expect(imps(2, 24), -7); // NS в зона: 290
    });

    test('отборно: сравнява се с другата маса', () {
      final played = Game(
        board: Board.auto(1),
        contract: Contract(level: 4, suit: Suit.spade),
        declarer: Direction.south,
        tricksWon: 10,
      );
      final passed = Game.passedOut(board: Board.auto(1));
      int teamA(Game a, Game b) =>
          TeamMatch(table1: only(a), table2: only(b)).getTotalImpsForTeamA();

      expect(teamA(played, passed), 9); // 420 – 0
      expect(teamA(passed, played), -9);
      expect(teamA(passed, passed), 0);
    });

    test('запис, четене и QR', () {
      final g = Game.passedOut(
        board: Board.auto(5),
        hcp: 22,
        bidding: List.filled(4, const Bid.pass()),
      );
      final back = Game.fromJson(g.toJson());
      expect(back.isPassedOut, isTrue);
      expect(back.board.number, 5);
      expect(back.hcp, 22);
      expect(back.bidding.length, 4);

      final qr = QrPayload.decode(
        QrPayload(tableNumber: 1, match: only(g)).encode(),
      )!;
      expect(qr.match.games.single.isPassedOut, isTrue);
    });

    test('стар запис без passedOut се чете', () {
      final g = Game.fromJson({
        'boardNumber': 1,
        'contract': {'level': 3, 'suit': 'noTrump'},
        'declarer': 'north',
        'tricksWon': 9,
      });
      expect(g.isPassedOut, isFalse);
      expect(g.score, 400);
    });
  });

  group('Победни точки (VP)', () {
    // Официалната непрекъсната скала на WBF за 14 и 16 борда, от 0 IMP нагоре.
    const official = {
      14:
          '10.00 10.33 10.66 10.97 11.28 11.58 11.87 12.16 12.44 12.71 12.97 '
          '13.23 13.48 13.72 13.96 14.19 14.42 14.64 14.85 15.06 15.26 15.46 '
          '15.66 15.85 16.03 16.21 16.38 16.55 16.72 16.88 17.04 17.19 17.34 '
          '17.49 17.63 17.77 17.91 18.04 18.17 18.29 18.41 18.53 18.65 18.76 '
          '18.87 18.98 19.08 19.18 19.28 19.38 19.47 19.56 19.65 19.74 19.83 '
          '19.91 19.99 20.00',
      16:
          '10.00 10.31 10.61 10.91 11.20 11.48 11.76 12.03 12.29 12.55 12.80 '
          '13.04 13.28 13.52 13.75 13.97 14.18 14.39 14.60 14.80 15.00 15.19 '
          '15.38 15.56 15.74 15.92 16.09 16.26 16.42 16.58 16.73 16.88 17.03 '
          '17.17 17.31 17.45 17.59 17.72 17.85 17.97 18.09 18.21 18.33 18.44 '
          '18.55 18.66 18.77 18.87 18.97 19.07 19.16 19.25 19.34 19.43 19.52 '
          '19.61 19.69 19.77 19.85 19.93 20.00',
    };

    test('съвпада с официалната таблица', () {
      for (final MapEntry(key: boards, value: table) in official.entries) {
        for (final (imps, vp) in table.split(' ').indexed) {
          expect(
            victoryPoints(imps, boards).toStringAsFixed(2),
            vp,
            reason: '$imps IMP, $boards борда',
          );
        }
      }
    });

    test('двата отбора делят 20, а над границата е 20:0', () {
      for (final boards in [1, 7, 24, 32, 128]) {
        for (var imps = 0; imps <= 200; imps++) {
          final a = victoryPoints(imps, boards);
          expect(a, inInclusiveRange(10, 20));
          expect(a + victoryPoints(-imps, boards), closeTo(20, 1e-9));
        }
        expect(victoryPoints(200, boards), 20);
        expect(victoryPoints(-200, boards), 0);
      }
      expect(() => victoryPoints(0, 0), throwsArgumentError);
    });

    test('броят се само общите бордове', () {
      Match table(Map<int, int> tricks) => Match(
        initialGames: [
          for (final MapEntry(:key, :value) in tricks.entries)
            Game(
              board: Board.auto(key),
              contract: Contract(level: 4, suit: Suit.spade),
              declarer: Direction.south,
              tricksWon: value,
            ),
        ],
      );
      final match = TeamMatch(
        table1: table({1: 10, 2: 10, 7: 10, 3: 10}),
        table2: table({1: 9, 2: 10, 9: 10}),
      );
      expect(match.missingOnTable1, {9});
      expect(match.missingOnTable2, {3, 7});
      // Борд 1: 420 − (−50) = 470 → 10 IMP за два борда.
      final points = match.victoryPointsByTeam!;
      expect(points.teamA, victoryPoints(10, 2));
      expect(points.teamB, victoryPoints(-10, 2));
      expect(
        TeamMatch(
          table1: table({1: 10}),
          table2: table({2: 10}),
        ).victoryPointsByTeam,
        isNull,
      );
    });
  });

  group('Бележка и „За обсъждане“', () {
    final played = Game(
      board: Board.auto(1),
      contract: Contract(level: 4, suit: Suit.spade),
      declarer: Direction.west,
      tricksWon: 10,
      deal: Deal.tryParse(_pbn),
      note: 'Защо не 3NT?',
      discuss: true,
    );
    final passed = Game.passedOut(
      board: Board.auto(2),
      note: 'Отваряне с 11?',
      discuss: true,
    );

    test('запис и четене; старите записи са без тях', () {
      for (final game in [played, passed]) {
        final read = Game.fromJson(
          jsonDecode(jsonEncode(game.toJson())) as Map<String, dynamic>,
        );
        expect((read.note, read.discuss), (game.note, true));
        final old = game.toJson()
          ..remove('note')
          ..remove('discuss');
        expect(Game.fromJson(old).note, '');
        expect(Game.fromJson(old).discuss, isFalse);
      }
    });

    test('остават при други карти и разиграване', () {
      for (final game in [
        played.withDeal(null),
        played.withPlay(const []),
        passed.withDeal(Deal.tryParse(_pbn)),
      ]) {
        expect(game.note, isNotEmpty);
        expect(game.discuss, isTrue);
      }
    });

    test('withNoteOf сменя само бележката', () {
      final other = Game.passedOut(board: Board.auto(1)).withNoteOf(played);
      expect((other.note, other.discuss), (played.note, true));
      expect(other.isPassedOut, isTrue);
      expect(played.withNoteOf(null).note, played.note);
    });

    test('не влизат в QR и PBN', () {
      final match = Match(initialGames: [played]);
      final code = QrPayload(tableNumber: 1, match: match).encode();
      final game = QrPayload.decode(code)!.match.games.single;
      expect((game.note, game.discuss), ('', false));
      expect(buildPbn([match]), isNot(contains('3NT?')));
      final json = jsonEncode({'tableNumber': 1, 'match': match.toJson()});
      expect(QrPayload.decode(json)!.match.games.single.note, '');
    });
  });

  group('Служебни резултати', () {
    Game part(int board, int tricks) => Game(
      board: Board.auto(board),
      contract: Contract(level: 2, suit: Suit.spade),
      declarer: Direction.north,
      tricksWon: tricks,
    );
    // Борд 1 е +110 срещу −50, т.е. 4 IMP за A; борд 2 е само на маса 1.
    TeamMatch match(TeamAdjustments adjustments) => TeamMatch(
      table1: Match(initialGames: [part(1, 8), part(2, 8)]),
      table2: Match(initialGames: [part(1, 7)]),
      adjustments: adjustments,
    );

    test('без промени резултатът е както досега', () {
      final team = match(const TeamAdjustments());
      expect(team.getTotalImpsForTeamA(), 4);
      expect(team.missingOnTable2, {2});
      expect(team.scoredBoards, {1});
      expect(team.victoryPointsByTeam!.teamA, victoryPoints(4, 1));
    });

    test('присъденото замества изиграното и липсващия борд', () {
      final team = match(const TeamAdjustments(imps: {1: -3, 2: 3, 7: 2}));
      expect(team.getBoardImpsForTeamA(1), -3);
      expect(team.getTotalImpsForTeamA(), 2);
      expect(team.getTotalImpsForTeamB(), -2);
      expect(team.missingOnTable2, isEmpty);
      expect(team.allBoards, {1, 2, 7});
      expect(team.victoryPointsByTeam!.teamA, victoryPoints(2, 3));
    });

    test('корекцията във VP е само за своя отбор', () {
      final before = match(const TeamAdjustments()).victoryPointsByTeam!;
      final after = match(const TeamAdjustments(vpA: -0.5))
          .victoryPointsByTeam!;
      expect(after.teamA, closeTo(before.teamA - 0.5, 1e-9));
      expect(after.teamB, before.teamB);
    });

    test('без борд с IMP няма VP, дори с корекция', () {
      final team = TeamMatch(
        table1: Match(),
        table2: Match(),
        adjustments: const TeamAdjustments(vpB: -1),
      );
      expect(team.victoryPointsByTeam, isNull);
    });

    test('запис и четене; старите записи са без тях', () {
      expect(TeamAdjustments.fromJson(null).isEmpty, isTrue);
      expect(const TeamAdjustments().toJson(), isEmpty);
      const saved = TeamAdjustments(imps: {5: -24, 999: 0}, vpA: 1, vpB: -0.25);
      final read = TeamAdjustments.fromJson(
        jsonDecode(jsonEncode(saved)) as Map<String, dynamic>,
      );
      expect(read.imps, saved.imps);
      expect((read.vpA, read.vpB), (1, -0.25));
    });

    test('невъзможните стойности са грешка', () {
      for (final json in <Map<String, dynamic>>[
        {
          'imps': {'5': 25},
        },
        {
          'imps': {'0': 3},
        },
        {
          'imps': {'1000': 3},
        },
        {
          'imps': {'x': 3},
        },
        {'vpA': 20.5},
        {'vpB': double.nan},
      ]) {
        expect(
          () => TeamAdjustments.fromJson(json),
          throwsFormatException,
          reason: '$json',
        );
      }
    });
  });

  group('Атака', () {
    Game game({int? lead}) => Game(
      board: Board.auto(1),
      contract: Contract(level: 4, suit: Suit.spade),
      declarer: Direction.west,
      tricksWon: 10,
      lead: lead,
    );

    test('записва се и се чете', () {
      final lead = Deal.cardIndex(Suit.heart, 8);
      expect(Deal.cardText(lead), '♥10');
      final back = Game.fromJson(game(lead: lead).toJson());
      expect(back.lead, lead);
      expect(back.withDeal(Deal.tryParse(_pbn)).lead, lead);
      // Отляво на Запад е Север.
      expect(Game.leaderFor(back.declarer!), Direction.north);
    });

    test('стар и повреден запис са без атака', () {
      final json = game().toJson();
      expect(json.containsKey('lead'), isFalse);
      for (final bad in [null, -1, 52, 'K', 1.5]) {
        expect(Game.fromJson({...json, 'lead': bad}).lead, isNull);
      }
    });
  });

  group('Разбор на IMP', () {
    test('примерът: договор, атака и игра се събират точно', () {
      // Извън зона, par +420; 3NT е за 400, след атаката 430, взети са 8.
      final parts = ImpBreakdown.of(
        par: 420,
        possible: 400,
        afterLead: 430,
        actual: -50,
      );
      expect((parts.contract, parts.lead, parts.play), (-1, 1, -10));
      expect(parts.total, scoreToImps(-50 - 420));
      final other = -parts;
      expect((other.contract, other.lead, other.play), (1, -1, 10));
    });

    test('без атака ефектът ѝ остава в играта', () {
      final parts = ImpBreakdown.of(par: 420, possible: 400, actual: 430);
      expect((parts.contract, parts.lead, parts.play), (-1, null, 1));
      expect(parts.total, 0);
      expect((-parts).lead, isNull);
    });

    test('сборът е точен и на границите на таблицата', () {
      for (final possible in [-100, 0, 10, 20, 40, 50, 420, 430, 600]) {
        for (final afterLead in [-50, 10, 20, 420, 430, 1430]) {
          for (final actual in [-200, 0, 10, 20, 490, 500]) {
            final parts = ImpBreakdown.of(
              par: 0,
              possible: possible,
              afterLead: afterLead,
              actual: actual,
            );
            expect(parts.total, scoreToImps(actual));
          }
        }
      }
    });

    test('nsScoreWith сменя само взятките', () {
      final game = Game(
        board: Board.auto(3), // EW в зона
        contract: Contract(level: 4, suit: Suit.heart, doubled: true),
        declarer: Direction.east,
        tricksWon: 10,
      );
      expect(nsScoreWith(game, 10), game.nsScore);
      expect(nsScoreWith(game, 9), 200);
      expect(nsScoreWith(Game.passedOut(board: Board.auto(3)), 9), 0);
    });
  });

  group('Разпределение', () {
    const pbn =
        'N:QJ6.K652.J85.T98 873.J97.AT764.Q4 K5.T83.KQ9.A7652 AT942.AQ4.32.KJ3';

    test('чете и записва PBN', () {
      final deal = Deal.tryParse(pbn)!;
      expect(deal.owners[Deal.cardIndex(Suit.spade, 12)], Direction.west);
      expect(deal.owners[Deal.cardIndex(Suit.heart, 11)], Direction.north);
      expect(deal.owners[Deal.cardIndex(Suit.diamond, 12)], Direction.east);
      expect(deal.owners[Deal.cardIndex(Suit.club, 0)], Direction.south);
      expect(deal.toPbn(), pbn);
      expect(Deal.tryParse(deal.toPbn()), deal);
    });

    test('повредено разпределение → null', () {
      for (final bad in [
        null,
        5,
        '',
        'N:',
        pbn.replaceFirst('N:', 'X:'),
        pbn.replaceFirst('QJ6', 'QJ'), // липсва карта
        pbn.replaceFirst('QJ6', 'QJ8'), // повторена карта
        pbn.replaceFirst('QJ6', 'QJ1'), // няма такъв ранг
        // 14 карти в N и 12 в E
        pbn.replaceFirst('QJ6', 'QJ86').replaceFirst('873', '73'),
      ]) {
        expect(Deal.tryParse(bad), isNull, reason: '$bad');
      }
    });

    test('първата ръка може да е всяка', () {
      final hands = pbn.substring(2).split(' ');
      final fromSouth = 'S:${[...hands.skip(2), ...hands.take(2)].join('  ')} ';
      expect(Deal.tryParse(fromSouth), Deal.tryParse(pbn));
    });

    test('HCP на NS', () {
      // N: QJ6 K652 J85 T98 = 7, S: K5 T83 KQ9 A7652 = 12
      expect(Deal.tryParse(pbn)!.nsHcp, 19);
      expect(Direction.values.map(Deal.tryParse(pbn)!.hcp), [7, 7, 12, 14]);
      expect(
        Deal.tryParse(
          'N:AKQJT98765432... .AKQJT98765432.. ..AKQJT98765432. '
          '...AKQJT98765432',
        )!.nsHcp,
        20,
      );
    });

    test('внесените карти се пазят с мача, но не и в QR', () {
      final deal = Deal.tryParse(pbn)!;
      final match = Match()..importedDeals[7] = deal;
      final json = match.toJson();
      expect(Match.fromJson(json).dealFor(7), deal);
      expect(Match.fromJson(json).dealFor(8), isNull);
      expect(Match().toJson().containsKey('deals'), isFalse);

      // Повреден запис на картите не разваля мача.
      final broken = Match.fromJson({
        'games': <dynamic>[],
        'deals': {'1': 'боклук', 'x': pbn, '3': pbn},
      });
      expect(broken.importedDeals.keys, [3]);
      expect(
        Match.fromJson({'games': <dynamic>[], 'deals': 5}).importedDeals,
        isEmpty,
      );

      final payload = QrPayload(tableNumber: 1, match: match);
      expect(payload.encode().contains('deals'), isFalse);
    });

    test('nsScore е от гледна точка на NS', () {
      Game by(Direction declarer) => Game(
        board: Board.auto(1),
        contract: Contract(level: 1, suit: Suit.club),
        declarer: declarer,
        tricksWon: 7,
      );
      expect(by(Direction.north).nsScore, 70);
      expect(by(Direction.south).nsScore, 70);
      expect(by(Direction.east).nsScore, -70);
      expect(by(Direction.west).nsScore, -70);
      expect(Game.passedOut(board: Board.auto(1)).nsScore, 0);
    });

    test('записва се с играта, но не и в QR', () {
      final deal = Deal.tryParse(pbn)!;
      final played = Game(
        board: Board.auto(1),
        contract: Contract(level: 2, suit: Suit.spade),
        declarer: Direction.west,
        tricksWon: 8,
        deal: deal,
      );
      final passed = Game.passedOut(board: Board.auto(2), hcp: 20, deal: deal);
      expect(Game.fromJson(played.toJson()).deal, deal);
      expect(Game.fromJson(passed.toJson()).deal, deal);

      final payload = QrPayload(
        tableNumber: 1,
        match: Match(initialGames: [played, passed]),
      );
      final read = QrPayload.decode(payload.encode())!;
      expect(read.match.games.map((g) => g.deal), [null, null]);
    });

    test('стар или повреден запис се чете без карти', () {
      final json = Game(
        board: Board.auto(1),
        contract: Contract(level: 1, suit: Suit.club),
        declarer: Direction.north,
        tricksWon: 7,
      ).toJson();
      expect(json.containsKey('deal'), isFalse);
      expect(Game.fromJson(json).deal, isNull);
      expect(Game.fromJson({...json, 'deal': 'N:боклук'}).score, 70);
    });

    test('withDeal пази останалото', () {
      final deal = Deal.tryParse(pbn)!;
      final game = Game(
        board: Board.auto(4),
        contract: Contract(level: 4, suit: Suit.heart, doubled: true),
        declarer: Direction.south,
        tricksWon: 9,
        hcp: 23,
        bidding: const [Bid.pass()],
      );
      final json = game.withDeal(deal).toJson()..remove('deal');
      expect(json, game.toJson());
      final passed = Game.passedOut(board: Board.auto(4), hcp: 23);
      expect(passed.withDeal(deal).isPassedOut, isTrue);
      expect(passed.withDeal(deal).withDeal(null).toJson(), passed.toJson());
    });
  });

  group('Записано разиграване', () {
    // 6NT от Юг: ♥K се взема от Юг, после ♠A, ♠3, ♠7, ♠2 и ♠8, ♠4.
    final deal = Deal.tryParse(
      'N:7.62.A74.AKQJT54 QJ62.9875.986.93 AKT98.AQJ.QJ32.7 543.KT43.KT5.862',
    )!;
    const s = 39; // първата пика
    const cards = [37, 26, 29, 38, s + 12, s + 1, s + 5, s + 0, s + 6, s + 2];
    Game played({
      List<int> play = cards,
      int tricks = 12,
      int? lead = 37,
      int board = 1,
    }) => Game(
      board: Board.auto(board),
      contract: Contract(level: 6, suit: Suit.noTrump),
      declarer: Direction.south,
      tricksWon: tricks,
      hcp: 27,
      deal: deal,
      lead: lead,
      play: play,
    );

    test('запис и четене; старите записи са без него', () {
      final json = jsonDecode(jsonEncode(played().toJson()));
      expect(Game.fromJson(json as Map<String, dynamic>).play, cards);
      final old = played(play: const []).toJson();
      expect(old.containsKey('play'), isFalse);
      expect(Game.fromJson(old).play, isEmpty);
    });

    test('невъзможна поредица се чете като празна, бордът остава', () {
      final json = played().toJson();
      for (final bad in [
        null,
        'боклук',
        ['37'],
        [99],
        [-1],
        [38], // ♥A е на Юг, а атакува Запад
        [37, 26, 26],
        [37, s + 5], // Север има купа
        List.filled(60, 37),
      ]) {
        final game = Game.fromJson({...json, 'play': bad});
        expect(game.play, isEmpty, reason: '$bad');
        expect(game.score, played().score);
      }
      expect(Game.fromJson({...json, 'deal': null}).play, isEmpty);
      expect(Game.fromJson({...json, 'declarer': 'north'}).play, isEmpty);
    });

    test('други карти го изтриват, същите – не', () {
      expect(played().withDeal(Deal.tryParse(deal.toPbn())).play, cards);
      expect(played().withDeal(Deal.tryParse(_pbn)).play, isEmpty);
      expect(played().withDeal(null).play, isEmpty);
      final changed = played().withPlay(const []);
      expect(changed.play, isEmpty);
      expect((changed.lead, changed.hcp), (37, 27));
    });

    test('PBN: колоните са постоянни от първия атакуващ', () {
      final text = buildPbn([
        Match(initialGames: [played()]),
      ]);
      expect(
        text,
        contains(
          '[Play "W"]\r\nHK H2 H5 HA\r\nS3 S7 S2 SA\r\nS4 - - S8\r\n*\r\n',
        ),
      );
      expect(parsePbn(text).results[0]![1]!.play, cards);
    });

    test('PBN: влиза само разиграване, което отговаря на резултата', () {
      // Юг вече има 2 взятки, остават 11.
      for (final (game, fits) in [
        (played(tricks: 2), true),
        (played(tricks: 1), false),
        (played(tricks: 13), true),
        (played(lead: null), true),
        (played(lead: 36), false), // записана е друга атака
        (played(play: const []), false),
      ]) {
        expect(playFitsResult(game), fits);
      }
      // ♥K, ♥2, ♥5, ♥J: взятката е за Запад.
      expect(
        playFitsResult(played(play: [37, 26, 29, 35], tricks: 13)),
        isFalse,
      );
      final text = buildPbn([
        Match(initialGames: [played(tricks: 1)]),
      ]);
      expect(text, contains('[Play "W"]\r\nHK - - -\r\n*\r\n'));
    });

    test('PBN: цялото раздаване се връща същото', () {
      var state = Play(
        deal: deal,
        contract: Contract(level: 6, suit: Suit.noTrump),
        declarer: Direction.south,
      );
      while (!state.isFinished) {
        state = state.play(
          List.generate(52, (i) => i).lastWhere(state.isLegal),
        );
      }
      final match = Match(
        initialGames: [
          played(
            play: state.cards,
            lead: state.cards.first,
            tricks: state.declarerTricks,
          ),
        ],
      );
      final back = parsePbn(buildPbn([match])).results[0]!;
      expect(back[1]!.play, hasLength(52));
      expect(back[1]!.toJson(), match.games.single.toJson());
    });

    test('копието на мача не се променя с него', () {
      final match = Match(initialGames: [played()])..importedDeals[2] = deal;
      final copy = match.copy();
      match
        ..clear()
        ..importedDeals.clear();
      expect(copy.games.single.play, cards);
      expect(copy.importedDeals, {2: deal});
    });
  });

  group('Резултати от PBN', () {
    const cards = _pbn;
    String record(
      String tags, {
      int board = 1,
      String deal = 'N:- - - -',
      String sections = '',
    }) => '[Board "$board"]\n[Deal "$deal"]\n$tags\n$sections\n\n';
    Game? only(String text) => parsePbn(text).results[0]?[1];
    const made = '[Declarer "N"]\n[Contract "3NT"]\n[Result "9"]';

    test('каре: експорт и импорт дават същия мач', () {
      final match = Match(
        initialGames: [
          Game(
            board: Board.auto(1),
            contract: Contract(level: 2, suit: Suit.spade, doubled: true),
            declarer: Direction.west,
            tricksWon: 7,
            hcp: 22, // различно от картите
            deal: Deal.tryParse(cards),
            lead: Deal.cardIndex(Suit.heart, 11),
            bidding: const [
              Bid.pass(),
              Bid.pass(),
              Bid.pass(),
              Bid.bid(2, Suit.spade),
              Bid.double(),
              Bid.pass(),
              Bid.pass(),
              Bid.pass(),
            ],
          ),
          // Без карти задължението идва само от HCP.
          Game(
            board: Board.auto(2),
            contract: Contract(level: 3, suit: Suit.club, redoubled: true),
            declarer: Direction.east,
            tricksWon: 0,
            hcp: 0,
          ),
          Game.passedOut(
            board: Board.auto(4),
            hcp: 24,
            bidding: List.filled(4, const Bid.pass()),
          ),
        ],
      );
      final back = parsePbn(buildPbn([match]));
      expect(back.results.keys, [0]);
      expect(
        back.results[0]!.values.map((g) => g.toJson()),
        match.games.map((g) => g.toJson()),
      );
      expect(back.invalid, isEmpty); // липсващите карти не са грешка
      expect(back.otherZone, isEmpty);
      expect(back.ambiguous, isEmpty);
    });

    test('отборно: Open е маса 1, Closed е маса 2, без HCP', () {
      Game game(int tricks) => Game(
        board: Board.auto(5),
        contract: Contract(level: 4, suit: Suit.heart),
        declarer: Direction.south,
        tricksWon: tricks,
        deal: Deal.tryParse(cards),
      );
      final back = parsePbn(
        buildPbn([
          Match(initialGames: [game(10)]),
          Match(initialGames: [game(9)]),
        ]),
      ).results;
      expect(back.keys, unorderedEquals([1, 2]));
      expect(back[1]![5]!.toJson(), game(10).toJson());
      expect(back[2]![5]!.toJson(), game(9).toJson());
    });

    test('форми на взятките', () {
      for (final (text, tricks) in [
        ('9', 9),
        ('^9', 9),
        ('0', 0),
        ('13', 13),
        ('NS 8', 8),
        ('EW 5', 8),
        ('EW 5 NS 8', 8),
        ('NS 8 EW 5', 8),
        ('14', null),
        ('', null),
        ('?', null),
      ]) {
        final game = only(
          record('[Declarer "N"]\n[Contract "3NT"]\n[Result "$text"]'),
        );
        expect(game?.tricksWon, tricks, reason: text);
      }
    });

    test('борд без изигран договор няма резултат', () {
      for (final tags in [
        '',
        '[Declarer ""]\n[Contract ""]\n[Result ""]',
        '[Declarer "?"]\n[Contract "?"]\n[Result "?"]',
        '[Declarer "N"]\n[Contract "8NT"]\n[Result "9"]',
        '[Declarer "N"]\n[Contract "3NT"]',
        '[Contract "3NT"]\n[Result "9"]',
      ]) {
        expect(parsePbn(record(tags)).results, isEmpty, reason: tags);
      }
      // „+“: играта ще продължи, взятките са само дотук.
      expect(only(record(made, sections: '[Play "E"]\nH2 + - -')), isNull);
    });

    test('друга зона и няколко различни резултата се пропускат', () {
      final zone = parsePbn(record('[Vulnerable "All"]\n$made', deal: cards));
      expect(zone.results, isEmpty);
      expect(zone.otherZone, {1});
      expect(zone.deals.keys, [1]); // картите са верни
      for (final (board, name) in [(1, 'Love'), (1, '-'), (4, 'Both')]) {
        final r = parsePbn(record('[Vulnerable "$name"]\n$made', board: board));
        expect(r.results[0]!.keys, [board], reason: name);
      }

      final same = parsePbn(record(made) + record(made));
      expect(same.results[0]!.keys, [1]);
      final other = parsePbn(
        record(made) + record(made.replaceFirst('"9"', '"8"')) + record(made),
      );
      expect(other.results, isEmpty);
      expect(other.ambiguous, {1});
    });

    test('резултат за други карти на същия борд не се взема', () {
      final other = cards
          .replaceFirst('N:QJ6', 'N:QJ7')
          .replaceFirst(' 873.', ' 863.');
      expect(Deal.tryParse(other), isNotNull);
      final r = parsePbn(
        record(made, deal: cards) +
            record(made.replaceFirst('"9"', '"7"'), deal: other),
      );
      expect(r.repeated, {1});
      expect(r.results[0]![1]!.tricksWon, 9);
    });

    test('анонси с бележки, AP и колона преди дилъра', () {
      final game = only(
        record(
          made,
          sections:
              '[Auction "W"]\n- 1C! =1= Pass {силно [Board "7"]\n\n} '
              '1H \$2 ; край\nPass 3NT AP\n[Note "1:силен"]\n'
              '[Play "E"]\nH2 - - -\n*',
        ),
      )!;
      expect(game.bidding.map((b) => b.display), [
        '1♣', 'P', '1♥', 'P', '3NT', 'P', 'P', 'P', //
      ]);
      expect(game.lead, Deal.cardIndex(Suit.heart, 0));
    });

    test('невъзможни анонси се пропускат, резултатът остава', () {
      for (final auction in [
        '[Auction "N"]\n1C Pass 1H Pass\nPass Pass', // друг договор
        '[Auction "E"]\n3NT AP', // не е дилърът
        '[Auction "N"]\n4S Pass 3NT AP', // по-нисък анонс
        '[Auction "N"]\n3NT AP Pass',
        '[Auction "N"]\n3NT Pass +',
        '[Auction "N"]\nабв',
      ]) {
        final game = only(record(made, sections: auction))!;
        expect(game.bidding, isEmpty, reason: auction);
        expect(game.tricksWon, 9);
      }
    });

    test('грешно разиграване: остава само възможното', () {
      Game read(String play) =>
          only(record(made, deal: cards, sections: play))!;
      // Атакува Изток (873.J97.AT764.Q4), после Юг, Запад, Север.
      final good = read('[Play "E"]\nD6 D9 D3 D5\n*');
      expect(good.play, hasLength(4));
      // Колоните може да започват и от друг играч.
      expect(read('[Play "N"]\nD5 D6 D9 D3\n*').play, good.play);
      // Юг има каро и не може да чисти.
      final revoke = read('[Play "E"]\nD6 S5 D3 D5\n*');
      expect(revoke.play, isEmpty);
      expect(revoke.lead, good.lead);
      // Картата не е на Изток.
      final wrong = read('[Play "E"]\nSA - - -\n*');
      expect(wrong.play, isEmpty);
      expect(wrong.lead, isNull);
    });

    test('стойности „#“ и „##“ важат за следващите записи', () {
      final r = parsePbn(
        '[Room "##Open"]\n${record(made)}'
        '${record(made, board: 2)}'
        '${record('$made\n[Room "Closed"]', board: 3)}'
        '${record('$made\n[Room "#"]', board: 4)}',
      );
      expect(r.results[1]!.keys, [1, 2]);
      expect(r.results[2]!.keys, [3, 4]);
    });

    test('голям чужд файл не спира приложението', () {
      final watch = Stopwatch()..start();
      for (final text in [
        '{' * 2000000,
        '"{;' * 600000,
        '[Auction "N"]\n${'Pass ' * 400000}',
        '[Board "1"]\n[Play "N"]\n${'S2 ' * 600000}',
        '[${'A' * 2000000}',
      ]) {
        expect(parsePbn(text).results, isEmpty);
      }
      expect(watch.elapsed, lessThan(const Duration(seconds: 10)));
    });
  });

  group('PBN файл', () {
    const a =
        'N:QJ6.K652.J85.T98 873.J97.AT764.Q4 K5.T83.KQ9.A7652 AT942.AQ4.32.KJ3';
    const b =
        'E:QJT5432.T.6.QJ82 .J97543.K7532.94 87.A62.QJT4.AT75 AK96.KQ8.A98.K63';

    test('чете бордовете и пропуска останалото', () {
      final r = parsePbn('''
% PBN 2.1
[Event "Клубен турнир"]
[Board "1"]
[Dealer "N"]
[Vulnerable "None"]
[Deal "$a"]
[Result ""]
{коментар}

[Board "2"]\r
[Deal "$b"]\r
''');
      expect(r.deals, {1: Deal.tryParse(a), 2: Deal.tryParse(b)});
      expect(r.invalid, isEmpty);
      expect(r.repeated, isEmpty);
    });

    test('Deal може да е преди Board', () {
      final r = parsePbn(
        '[Deal "$a"]\n[Board "4"]\n\n[Deal "$b"]\n[Board "5"]',
      );
      expect(r.deals, {4: Deal.tryParse(a), 5: Deal.tryParse(b)});
    });

    test('непълни и повторени бордове се съобщават', () {
      final r = parsePbn('''
[Board "1"]
[Deal "$a"]
[Board "1"]
[Deal "$a"]
[Board "2"]
[Deal "N:QJ6.K652.J85.T98 - - -"]
[Board "3"]
[Deal "$a"]
[Board "3"]
[Deal "$b"]
''');
      expect(r.deals.keys, [1, 3]);
      expect(r.deals[3], Deal.tryParse(a));
      expect(r.invalid, {2});
      expect(r.repeated, {3});
    });

    group('експорт', () {
      final deal = Deal.tryParse(a)!;
      Game played({int? lead, List<Bid> bidding = const []}) => Game(
        board: Board.auto(2),
        contract: Contract(level: 4, suit: Suit.spade, doubled: true),
        declarer: Direction.west,
        tricksWon: 10,
        deal: deal,
        lead: lead,
        bidding: bidding,
      );
      final heartKing = Deal.cardIndex(Suit.heart, 11); // на Север

      test('каре: целият запис', () {
        final text = buildPbn([
          Match(
            initialGames: [
              played(
                lead: heartKing,
                bidding: const [
                  Bid.pass(),
                  Bid.pass(),
                  Bid.bid(4, Suit.spade),
                  Bid.double(),
                  Bid.pass(),
                  Bid.pass(),
                  Bid.pass(),
                ],
              ),
            ],
          ),
        ]);
        expect(
          text,
          [
            '% PBN 2.1',
            '[Event "Bridge Scorer"]',
            '[Site "?"]',
            '[Date "?"]',
            '[Board "2"]',
            '[West "?"]',
            '[North "?"]',
            '[East "?"]',
            '[South "?"]',
            '[Dealer "E"]',
            '[Vulnerable "NS"]',
            '[Deal "$a"]',
            '[Scoring "?"]',
            '[Declarer "W"]',
            '[Contract "4SX"]',
            '[Result "10"]',
            '[Score "NS -590"]',
            '[Auction "E"]',
            'Pass Pass 4S X',
            'Pass Pass Pass',
            '[Play "N"]',
            'HK - - -',
            '*',
            '',
            '',
          ].join('\r\n'),
        );
      });

      test('без анонси за друг договор и атака от друга ръка', () {
        final text = buildPbn([
          Match(
            initialGames: [
              played(
                lead: Deal.cardIndex(Suit.spade, 12), // на Запад
                bidding: const [
                  Bid.bid(1, Suit.club),
                  Bid.pass(),
                  Bid.pass(),
                  Bid.pass(),
                ],
              ),
            ],
          ),
        ]);
        expect(text, isNot(contains('[Auction')));
        expect(text, isNot(contains('[Play')));
      });

      test('пас и борд без карти', () {
        final text = buildPbn([
          Match(
            initialGames: [
              Game.passedOut(
                board: Board.auto(4),
                bidding: List.filled(4, const Bid.pass()),
              ),
              Game(
                board: Board.auto(3),
                contract: Contract(
                  level: 3,
                  suit: Suit.noTrump,
                  redoubled: true,
                ),
                declarer: Direction.south,
                tricksWon: 9,
                lead: heartKing,
              ),
            ],
          ),
        ]);
        expect(
          text.indexOf('[Board "3"]'),
          lessThan(text.indexOf('[Board "4"]')),
        );
        expect(text, contains('[Contract "3NTXX"]'));
        expect(text, contains('[Vulnerable "EW"]'));
        expect(text, contains('[Deal "N:- - - -"]'));
        expect(text, isNot(contains('[Play')));
        expect(
          text,
          contains('[Declarer ""]\r\n[Contract "Pass"]\r\n[Result ""]'),
        );
        expect(text, contains('[Vulnerable "All"]'));
        expect(text, contains('[Score "NS 0"]'));
        expect(text, contains('[Auction "W"]\r\nPass Pass Pass Pass'));
      });

      test('отборно: двете маси, без картите на неизиграни бордове', () {
        // Маса 2 е като след QR: картите са само на маса 1.
        final text = buildPbn([
          Match(initialGames: [played()])..importedDeals[7] = deal,
          Match(initialGames: [played().withDeal(null)]),
        ]);
        expect('[Board "2"]'.allMatches(text), hasLength(2));
        expect('[Deal "$a"]'.allMatches(text), hasLength(2));
        expect('[Scoring "IMP"]'.allMatches(text), hasLength(2));
        expect(
          text.indexOf('[Room "Open"]'),
          lessThan(text.indexOf('[Room "Closed"]')),
        );
        expect(text, isNot(contains('[Board "7"]')));

        final back = parsePbn(text);
        expect(back.deals, {2: deal});
        expect(back.invalid, isEmpty);
        expect(back.repeated, isEmpty);
      });
    });

    test('чужд файл → нищо', () {
      expect(parsePbn('някакъв текст').deals, isEmpty);
      expect(parsePbn('').deals, isEmpty);
    });
  });

  group('analyzeBidding', () {
    const h1 = Bid.bid(1, Suit.heart);
    const h2 = Bid.bid(2, Suit.heart);
    const p = Bid.pass();

    test('незавършен търг → няма договор', () {
      final r = analyzeBidding([h1, p, h2, p], Direction.north);
      expect(r.contract, isNull);
      expect(r.declarer, isNull);
    });

    test('3 паса след последния анонс → договор', () {
      final r = analyzeBidding([h1, p, h2, p, p, p], Direction.north);
      expect(r.contract!.level, 2);
      expect(r.contract!.suit, Suit.heart);
      expect(r.declarer, Direction.north);
    });
  });
}
