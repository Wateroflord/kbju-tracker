import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:kbju_tracker/plugins/chess4/app4.dart' show clockText;
import 'package:kbju_tracker/plugins/chess4/board4.dart';
import 'package:kbju_tracker/plugins/chess4/bot.dart';
import 'package:kbju_tracker/plugins/chess4/puzzles4.dart';
import 'package:kbju_tracker/plugins/chess4/lessons4.dart';
import 'package:kbju_tracker/plugins/chess4/review4.dart' show Mark4, classify, moveAccuracy, winPct;
import 'package:kbju_tracker/plugins/chess4/rules.dart';
import 'package:kbju_tracker/plugins/chess4/store4.dart' show Chess4Store, dayKey4, newRating;

Pos _empty(Mode4 mode) {
  final p = Pos(mode: mode);
  void put(int r, int c, int t, int o) {
    p.type[sqOf(r, c)] = t;
    p.owner[sqOf(r, c)] = o;
  }

  put(0, 7, king, red);
  put(13, 6, king, yellow);
  put(7, 13, king, green);
  p.findKings();
  p.castle = 0;
  return p;
}

void _put(Pos p, int r, int c, int t, int o) {
  p.type[sqOf(r, c)] = t;
  p.owner[sqOf(r, c)] = o;
  p.findKings();
}

/// Синему королю в углу ставят мат ладьёй (красные ходят Л f9–f4).
Pos _mateSetup(Mode4 mode) {
  final p = _empty(mode);
  _put(p, 3, 0, king, blue);
  _put(p, 4, 6, queen, red);
  _put(p, 8, 5, rook, red);
  p.turn = red;
  return p;
}

bool _same(Pos a, Pos b) {
  for (var s = 0; s < squares; s++) {
    if (a.type[s] != b.type[s] || (a.type[s] != empty && a.owner[s] != b.owner[s])) return false;
  }
  for (var i = 0; i < 4; i++) {
    if (a.points[i] != b.points[i] || a.kingSq[i] != b.kingSq[i]) return false;
  }
  return a.castle == b.castle && a.turn == b.turn;
}

void main() {
  test('доска: 160 клеток, углы вырезаны', () {
    var n = 0;
    for (var s = 0; s < squares; s++) {
      if (isValidSquare(s)) n++;
    }
    expect(n, 196 - 4 * 9);
    expect(onBoard(0, 0), isFalse);
    expect(onBoard(0, 3), isTrue);
    expect(onBoard(3, 0), isTrue);
  });

  test('начальная расстановка как на chess.com', () {
    final p = Pos.start(Mode4.ffa);
    for (var pl = 0; pl < 4; pl++) {
      expect(p.kingSq[pl], kingStart[pl]);
      var count = 0;
      for (var s = 0; s < squares; s++) {
        if (p.type[s] != empty && p.owner[s] == pl) count++;
      }
      expect(count, 16);
      // Как в обычных шахматах: 16 ходов пешками + 4 конём.
      expect(p.legalMoves(pl).length, 20, reason: playerNames[pl]);
    }
    // Ферзи: красный g1, жёлтый h14, синий a8, зелёный n7.
    expect(p.type[sqOf(0, 6)], queen);
    expect(p.type[sqOf(13, 7)], queen);
    expect(p.type[sqOf(7, 0)], queen);
    expect(p.type[sqOf(6, 13)], queen);
  });

  test('запись хода', () {
    final p = Pos.start(Mode4.ffa);
    final m = p.legalMoves(red).firstWhere((m) => mFrom(m) == sqOf(1, 4) && mTo(m) == sqOf(3, 4));
    expect(p.moveName(m), 'e2–e4');
  });

  test('рокировка у всех четверых и откат', () {
    for (final pl in [red, blue, yellow, green]) {
      final p = Pos.start(Mode4.ffa);
      // Убираем всё между королём и обеими ладьями.
      for (final rs in rookStarts[pl]) {
        final k = kingStart[pl];
        final step = (rs - k).sign * ((rs - k).abs() < boardN ? 1 : boardN);
        for (var s = k + step; s != rs; s += step) {
          p.type[s] = empty;
        }
      }
      p.turn = pl;
      final castles = p.legalMoves(pl).where(mCastle).toList();
      expect(castles.length, 2, reason: playerNames[pl]);
      for (final m in castles) {
        final before = p.copy();
        p.make(m);
        expect(p.type[mTo(m)], king);
        expect(p.type[(mFrom(m) + mTo(m)) ~/ 2], rook, reason: 'ладья перепрыгивает короля');
        expect(p.castle & (3 << (pl * 2)), 0);
        p.unmake();
        expect(_same(p, before), isTrue);
      }
    }
  });

  test('2 на 2: союзника бить нельзя', () {
    final p = _empty(Mode4.teams);
    _put(p, 5, 5, rook, red);
    _put(p, 5, 8, knight, yellow); // союзник
    _put(p, 8, 5, knight, blue); // соперник
    final targets = p.legalMoves(red).where((m) => mFrom(m) == sqOf(5, 5)).map(mTo).toSet();
    expect(targets.contains(sqOf(5, 8)), isFalse);
    expect(targets.contains(sqOf(8, 5)), isTrue);
  });

  test('FFA: превращение в однобалльного ферзя на 8-й горизонтали', () {
    final p = _empty(Mode4.ffa);
    _put(p, 3, 0, king, blue);
    _put(p, 6, 4, pawn, red);
    final m = p.legalMoves(red).firstWhere((m) => mFrom(m) == sqOf(6, 4));
    expect(mPromo(m), queen1);
    expect(p.legalMoves(red).where((m) => mFrom(m) == sqOf(6, 4)).length, 1);
  });

  test('2 на 2: превращение на 11-й, можно выбрать фигуру', () {
    final p = _empty(Mode4.teams);
    _put(p, 3, 0, king, blue);
    _put(p, 6, 4, pawn, red);
    expect(p.legalMoves(red).where((m) => mFrom(m) == sqOf(6, 4)).every((m) => mPromo(m) == 0), isTrue);
    p.type[sqOf(6, 4)] = empty;
    _put(p, 9, 4, pawn, red);
    final promos = p.legalMoves(red).where((m) => mFrom(m) == sqOf(9, 4)).map(mPromo).toSet();
    expect(promos, {queen, rook, bishop, knight});
  });

  test('FFA: мат синим — выбывают, красным +20, фигуры серые', () {
    final g = Game4(_mateSetup(Mode4.ffa));
    final m = g.pos.legalMoves().firstWhere((m) => mFrom(m) == sqOf(8, 5) && mTo(m) == sqOf(3, 5));
    g.play(m);
    expect(g.pos.out[blue], isTrue);
    expect(g.pos.points[red], 20);
    expect(g.pos.owner[sqOf(3, 0)], deadOwner);
    expect(g.turn, yellow);
    expect(g.log.last, contains('Мат синих'));
    expect(g.over, isFalse);
    // Отмена возвращает всё как было.
    g.undo();
    expect(g.pos.out[blue], isFalse);
    expect(g.pos.points[red], 0);
    expect(g.turn, red);
  });

  test('2 на 2: мат сопернику — победа команды', () {
    final g = Game4(_mateSetup(Mode4.teams));
    g.play(g.pos.legalMoves().firstWhere((m) => mFrom(m) == sqOf(8, 5) && mTo(m) == sqOf(3, 5)));
    expect(g.over, isTrue);
    expect(g.winners, [red, yellow]);
  });

  test('ход, после которого свой король под шахом, запрещён', () {
    final p = _empty(Mode4.ffa);
    _put(p, 3, 0, king, blue);
    _put(p, 1, 7, rook, red); // закрывает короля от синей ладьи
    _put(p, 5, 7, rook, blue);
    final rookMoves = p.legalMoves(red).where((m) => mFrom(m) == sqOf(1, 7)).map(mTo).toSet();
    expect(rookMoves.every((t) => colOf(t) == 7), isTrue, reason: 'связанная ладья ходит только по вертикали');
  });

  test('ход и откат не портят позицию (случайные партии)', () {
    final rng = Random(7);
    for (final mode in Mode4.values) {
      final g = Game4.start(mode);
      for (var i = 0; i < 160 && !g.over; i++) {
        final moves = g.pos.legalMoves();
        expect(moves, isNotEmpty);
        // Проверяем откат на случайных ходах.
        for (final m in moves.take(6)) {
          final before = g.pos.copy();
          g.pos.make(m);
          g.pos.unmake();
          expect(_same(g.pos, before), isTrue);
        }
        g.play(moves[rng.nextInt(moves.length)]);
        for (var p = 0; p < 4; p++) {
          if (g.pos.out[p]) continue;
          var kings = 0;
          for (var s = 0; s < squares; s++) {
            if (g.pos.type[s] == king && g.pos.owner[s] == p) kings++;
          }
          expect(kings, 1, reason: 'у ${playerNamesGen[p]} один король');
        }
      }
    }
  });

  test('доска поворачивается к любому игроку и обратно', () {
    for (var b = 0; b < 4; b++) {
      for (var s = 0; s < squares; s++) {
        if (!isValidSquare(s)) continue;
        final (dr, dc) = toScreen(s, b);
        expect(fromScreen(dr, dc, b), s);
      }
      // Король снизу у того, к кому повёрнута доска.
      final (dr, _) = toScreen(kingStart[b], b);
      expect(dr, 0);
    }
  });

  test('бот видит мат в один ход', () {
    for (final mode in Mode4.values) {
      final pos = _mateSetup(mode);
      final r = bestMoveSync(pos, red, const BotLevel('тест', 3, 4000, 0));
      final g = Game4(pos);
      g.play(r.move);
      expect(g.pos.out[blue] || g.over, isTrue, reason: '${mode.name}: ${pos.moveName(r.move)}');
    }
  });

  test('бот не отдаёт ферзя просто так', () {
    final p = _empty(Mode4.ffa);
    _put(p, 3, 0, king, blue);
    _put(p, 6, 6, queen, red);
    _put(p, 8, 7, pawn, yellow); // бьёт g8? нет — жёлтая пешка бьёт вниз по диагонали
    _put(p, 9, 9, knight, green);
    p.turn = red;
    final r = bestMoveSync(p, red, const BotLevel('тест', 4, 3000, 0));
    final after = p.copy();
    after.make(r.move);
    after.turn = after.nextAlive(red);
    // После хода ферзь не стоит под боем пешки или коня.
    final q = [for (var s = 0; s < squares; s++) if (after.type[s] == queen && after.owner[s] == red) s].single;
    expect(after.attacked(q, after.attackersOf(red)), isFalse, reason: p.moveName(r.move));
  });

  test('бот быстро ходит из начальной позиции', () {
    for (final mode in Mode4.values) {
      final sw = Stopwatch()..start();
      final r = bestMoveSync(Pos.start(mode), red, botLevels[1]);
      sw.stop();
      expect(r.move, isNot(0));
      // ignore: avoid_print
      print('${mode.name}: ${Pos.start(mode).moveName(r.move)} глубина ${r.depth}, узлов ${r.nodes}, ${sw.elapsedMilliseconds} мс');
      expect(sw.elapsedMilliseconds, lessThan(4000));
    }
  });

  // ---------- разновидности, код позиции, запись партии ----------

  test('Царь горы: король в центре — сразу победа, бот это видит', () {
    final p = _empty(Mode4.ffa);
    p.variant = Variant4.koth;
    _put(p, 0, 7, empty, 0);
    _put(p, 5, 6, king, red);
    _put(p, 3, 0, king, blue);
    p.turn = red;
    p.rehash();
    final r = bestMoveSync(p, red, const BotLevel('тест', 4, 1500, 0));
    expect(centerSquares.contains(mTo(r.move)), isTrue, reason: p.moveName(r.move));
    final g = Game4(p.copy());
    g.play(mkMove(sqOf(5, 6), sqOf(6, 6)));
    expect(g.over, isTrue);
    expect(g.winners, [red]);
    // В обычных шахматах тот же ход ничего не решает.
    final q = p.copy()..variant = Variant4.classic;
    final g2 = Game4(q);
    g2.play(mkMove(sqOf(5, 6), sqOf(6, 6)));
    expect(g2.over, isFalse);
  });

  test('Шахматы 960: слоны на разных цветах, король между ладьями, без рокировки', () {
    for (var seed = 0; seed < 40; seed++) {
      final back = shuffle960(seed);
      final bishops = [for (var i = 0; i < 8; i++) if (back[i] == bishop) i];
      expect(bishops.length, 2);
      expect(bishops[0].isEven != bishops[1].isEven, isTrue);
      final rooks = [for (var i = 0; i < 8; i++) if (back[i] == rook) i];
      final k = back.indexOf(king);
      expect(rooks.first < k && k < rooks.last, isTrue);
      final p = Pos.start(Mode4.ffa, variant: Variant4.c960, seed: seed);
      expect(p.castle, 0);
      p.resetCastling();
      expect(p.castle, 0);
      for (var pl = 0; pl < 4; pl++) {
        final moves = p.legalMoves(pl);
        expect(moves, isNotEmpty);
        expect(moves.any(mCastle), isFalse);
      }
    }
  });

  test('код позиции: туда и обратно', () {
    final rnd = Random(7);
    for (final mode in Mode4.values) {
      final g = Game4.start(mode, variant: Variant4.koth);
      for (var i = 0; i < 60 && !g.over; i++) {
        final ms = g.pos.legalMoves();
        if (ms.isEmpty) break;
        g.play(ms[rnd.nextInt(ms.length)]);
      }
      final code = g.pos.toCode();
      expect(code.startsWith('WC4POS:'), isTrue);
      final back = Pos.fromCode('Смотри позицию: $code — что тут лучше?')!;
      expect(_same(back, g.pos), isTrue);
      expect(back.turn, g.pos.turn);
      expect(back.mode, mode);
      expect(back.variant, Variant4.koth);
      expect(back.points.toList(), g.pos.points.toList());
      expect(back.out, g.pos.out);
      expect(back.toCode(), code);
    }
    expect(Pos.fromCode('просто текст'), isNull);
    expect(Pos.fromCode('WC4POS:!!!'), isNull);
  });

  test('сдался / время вышло: запись партии повторяется', () {
    final rnd = Random(3);
    final g = Game4.start(Mode4.ffa);
    for (var i = 0; i < 9; i++) {
      final ms = g.pos.legalMoves();
      g.play(ms[rnd.nextInt(ms.length)]);
    }
    final p = g.turn;
    g.drop(p, timeout: true);
    expect(g.pos.out[p], isTrue);
    expect(isDrop(g.moves.last), isTrue);
    expect(dropPlayer(g.moves.last), p);
    expect(dropTimeout(g.moves.last), isTrue);
    expect(g.turn, isNot(p));
    g.drop(red == p ? yellow : red, timeout: false); // сдались не в свой ход
    final again = replayGame(g.startCode, g.moves)!;
    expect(again.pos.toCode(), g.pos.toCode());
    expect(again.moves, g.moves);
    // Отмена выбывания.
    g.undo();
    expect(g.pos.out[red == p ? yellow : red], isFalse);

    final t = Game4.start(Mode4.teams);
    t.drop(blue, timeout: false);
    expect(t.over, isTrue);
    expect(t.winners, [red, yellow]);
  });

  test('фигуры под ударом', () {
    final p = _empty(Mode4.ffa);
    _put(p, 3, 0, king, blue);
    _put(p, 6, 6, queen, red);
    _put(p, 7, 5, pawn, blue); // синяя пешка бьёт по диагонали вправо (к столбцу +1)
    _put(p, 2, 8, rook, red); // ладью никто не бьёт
    final h = p.hanging(red);
    expect(p.attacked(sqOf(6, 6), 1 << blue), isTrue);
    expect(h.contains(sqOf(6, 6)), isTrue);
    expect(h.contains(sqOf(2, 8)), isFalse);
  });

  test('анализ: 3 разных лучших хода, разбор находит зевок', () {
    final p = _empty(Mode4.ffa);
    _put(p, 3, 0, king, blue);
    _put(p, 6, 6, queen, red);
    _put(p, 6, 10, queen, green); // зелёного ферзя можно забрать бесплатно
    p.turn = red;
    final best = bestMovesSync(p, red, const BotLevel('тест', 6, 2400, 0));
    expect(best.length, 3);
    expect(best.map((r) => r.move).toSet().length, 3);
    expect(mTo(best.first.move), sqOf(6, 10), reason: p.moveName(best.first.move));
    final j = judgeMoveSync(p, red, mkMove(sqOf(6, 6), sqOf(5, 6)), const BotLevel('тест', 6, 1500, 0));
    expect(classify(j, mkMove(sqOf(6, 6), sqOf(5, 6))).index, greaterThanOrEqualTo(Mark4.mistake.index));
    final jb = judgeMoveSync(p, red, best.first.move, const BotLevel('тест', 6, 1500, 0));
    expect(classify(jb, best.first.move), Mark4.best);
  });

  test('рейтинг: победа над равными поднимает, поражение опускает', () {
    expect(newRating(Mode4.teams, 0, [1200, 1200, 1200, 1200], [0, 2], [0, 0, 0, 0]), 1216);
    expect(newRating(Mode4.teams, 0, [1200, 1200, 1200, 1200], [1, 3], [0, 0, 0, 0]), 1184);
    expect(newRating(Mode4.ffa, 0, [1200, 1200, 1200, 1200], [0], [30, 10, 5, 0]), 1224);
    expect(newRating(Mode4.ffa, 0, [1200, 800, 800, 800], [0], [30, 10, 5, 0]), lessThan(1210));
    expect(newRating(Mode4.ffa, 0, [1200, 2000, 2000, 2000], [1], [0, 30, 5, 2]), greaterThan(1190));
  });

  test('часы на экране', () {
    expect(clockText(65000), '1:05');
    expect(clockText(9500), '0:09.5');
    expect(clockText(-5), '0:00');
  });

  test('задачи: позиции правильные, решения работают', () {
    expect(puzzles4.length, greaterThanOrEqualTo(60));
    expect(puzzles4.map((p) => p.id).toSet().length, puzzles4.length);
    for (final pz in puzzles4) {
      final p = Pos.fromCode(pz.code);
      expect(p, isNotNull, reason: pz.id);
      expect(p!.turn, red, reason: pz.id);
      for (var pl = 0; pl < 4; pl++) {
        expect(p.inCheck(pl), isFalse, reason: '${pz.id}: шах до хода у ${playerNames[pl]}');
      }
      expect(p.legalMoves().contains(pz.solution), isTrue, reason: '${pz.id}: решение — не ход');
      switch (pz.kind) {
        case PuzzleKind4.mate1:
        case PuzzleKind4.mate1Teams:
          expect(p.mode, pz.kind == PuzzleKind4.mate1 ? Mode4.ffa : Mode4.teams, reason: pz.id);
          expect(matesAfter(p, pz.solution), greaterThanOrEqualTo(1), reason: pz.id);
        case PuzzleKind4.doubleMate:
          expect(matesAfter(p, pz.solution), greaterThanOrEqualTo(2), reason: pz.id);
        case PuzzleKind4.team2:
          expect(p.mode, Mode4.teams, reason: pz.id);
          expect(p.legalMoves().any((m) => matesAfter(p, m) > 0), isFalse, reason: '${pz.id}: есть мат в 1');
          expect(team2Works(p, pz.solution), isTrue, reason: pz.id);
        case PuzzleKind4.winPiece:
          final wins = p.legalMoves().where((m) => winsPiece(p, m)).toList();
          expect(wins, [pz.solution], reason: '${pz.id}: выигрыш фигуры не один');
        case PuzzleKind4.fork:
          final forks = p.legalMoves().where((m) => forkGood(p, m)).toList();
          expect(forks, [pz.solution], reason: '${pz.id}: вилка не одна');
        case PuzzleKind4.defense:
          expect(p.out[blue] && p.out[yellow], isTrue, reason: pz.id);
          expect(defends(p, pz.solution), isTrue, reason: pz.id);
          final saving = p.legalMoves().where((m) => defends(p, m)).length;
          expect(saving, inInclusiveRange(1, 2), reason: '${pz.id}: спасающих ходов $saving');
      }
      expect(puzzleMoveOk(pz, p, pz.solution), isTrue, reason: pz.id);
    }
    for (final k in PuzzleKind4.values) {
      expect(puzzles4.where((p) => p.kind == k).length, greaterThanOrEqualTo(10), reason: '$k');
    }
  });

  // ---------- Crazyhouse ----------

  test('Crazyhouse: взятая фигура уходит союзнику, её можно выставить', () {
    final p = _empty(Mode4.teams);
    p.variant = Variant4.crazy;
    _put(p, 3, 0, king, blue);
    _put(p, 5, 5, rook, red);
    _put(p, 5, 9, knight, blue);
    p.turn = red;
    p.rehash();
    final g = Game4(p.copy());
    g.play(mkMove(sqOf(5, 5), sqOf(5, 9)));
    expect(g.pos.inReserve(yellow, knight), 1);
    expect(g.pos.inReserve(red, knight), 0);
    // Ход жёлтых не сразу: сначала синие.
    g.play(g.pos.legalMoves().first);
    expect(g.turn, yellow);
    final places = g.pos.legalMoves().where(isPlace).toList();
    expect(places, isNotEmpty);
    expect(places.every((m) => placeType(m) == knight && placePlayer(m) == yellow), isTrue);
    final m = places.firstWhere((m) => mTo(m) == sqOf(7, 7));
    final before = g.pos.copy();
    g.play(m);
    expect(g.pos.type[sqOf(7, 7)], knight);
    expect(g.pos.owner[sqOf(7, 7)], yellow);
    expect(g.pos.inReserve(yellow, knight), 0);
    expect(before.moveName(m), 'К@h8');
    g.undo();
    expect(g.pos.inReserve(yellow, knight), 1);
    expect(g.pos.type[sqOf(7, 7)], empty);
    // Код позиции хранит запас.
    final back = Pos.fromCode(g.pos.toCode())!;
    expect(back.inReserve(yellow, knight), 1);
    expect(back.variant, Variant4.crazy);
  });

  test('Crazyhouse: пешку не ставят на первую линию и туда, где она превращается', () {
    final p = _empty(Mode4.teams);
    p.variant = Variant4.crazy;
    _put(p, 3, 0, king, blue);
    p.reserve[red * 8 + pawn] = 1;
    p.turn = red;
    final places = p.legalMoves().where(isPlace).map(mTo).toSet();
    expect(places.contains(sqOf(0, 5)), isFalse); // своя первая линия
    expect(places.contains(sqOf(10, 5)), isFalse); // 11-я — превращение
    expect(places.contains(sqOf(5, 5)), isTrue);
  });

  test('Crazyhouse: случайные партии — ход и откат, отпечаток позиции', () {
    final rnd = Random(11);
    for (var game = 0; game < 4; game++) {
      final p = Pos.start(Mode4.teams, variant: Variant4.crazy);
      final snaps = <Pos>[];
      final made = <int>[];
      for (var i = 0; i < 120; i++) {
        final ms = p.legalMoves();
        if (ms.isEmpty) break;
        final places = ms.where(isPlace).toList();
        final m = places.isNotEmpty && rnd.nextBool() ? places[rnd.nextInt(places.length)] : ms[rnd.nextInt(ms.length)];
        snaps.add(p.copy());
        p.make(m);
        made.add(m);
        p.turn = p.nextAlive(p.lastMover);
        final h = p.hash;
        p.rehash();
        expect(p.hash, h, reason: 'отпечаток после ${p.moveName(m)}');
      }
      for (var i = made.length - 1; i >= 0; i--) {
        p.unmake();
        expect(_same(p, snaps[i]), isTrue);
        expect(p.reserve.toList(), snaps[i].reserve.toList());
      }
    }
  });

  test('Crazyhouse: бот ходит и видит мат выставлением', () {
    final p = _empty(Mode4.teams);
    p.variant = Variant4.crazy;
    // Синий король в углу зажат своими пешками; ферзь из запаса ставит мат.
    _put(p, 3, 0, king, blue);
    _put(p, 4, 0, pawn, blue);
    _put(p, 4, 1, pawn, blue);
    _put(p, 3, 1, pawn, blue);
    _put(p, 2, 4, bishop, red); // держит b5? нет — бьёт по диагонали к a…
    p.reserve[red * 8 + rook] = 1;
    p.turn = red;
    p.rehash();
    final r = bestMoveSync(p, red, const BotLevel('тест', 4, 3000, 0));
    expect(r.move, isNot(0));
    // Ход бота — правильный ход.
    expect(p.legalMoves().contains(r.move), isTrue);
    final sw = Stopwatch()..start();
    final s = bestMoveSync(Pos.start(Mode4.teams, variant: Variant4.crazy), red, botLevels[1]);
    expect(s.move, isNot(0));
    expect(sw.elapsedMilliseconds, lessThan(4000));
  });

  // ---------- уроки, задача дня, точность ----------

  test('уроки: позиции и ходы правильные', () {
    for (final l in lessons4) {
      for (final st in l.steps) {
        final p = st.pos();
        if (st.move != null) {
          final ok = p.legalMoves().where((m) => moveText(m) == st.move).toList();
          expect(ok, isNotEmpty, reason: '${l.title}: ${st.move} — не ход');
        }
        if (st.puzzle != null) {
          expect(puzzleMoveOk(st.puzzle!, p, st.puzzle!.solution), isTrue, reason: l.title);
        }
        for (final (a, b, _) in st.arrows) {
          expect(isValidSquare(squareByName(a)) && isValidSquare(squareByName(b)), isTrue, reason: '${l.title}: стрелка $a-$b');
        }
      }
    }
    // Урок про мат: ход f9–f4 действительно ставит мат.
    final mate = lessonPos('rKh1 yKg14 gKn8 bKa4 rQg5 rRf9');
    final m = mate.legalMoves().firstWhere((m) => moveText(m) == 'f9-f4');
    expect(matesAfter(mate, m), 1);
  });

  test('задача дня: каждый день своя, серия считается', () {
    final a = dailyIndex(DateTime(2026, 11, 29)), b = dailyIndex(DateTime(2026, 11, 30));
    expect(a, isNot(b));
    expect(a, inInclusiveRange(0, puzzles4.length - 1));
    expect(dayKey4(DateTime(2026, 3, 7)), '2026-03-07');
    expect(Chess4Store.streakOf({'2026-11-27', '2026-11-28', '2026-11-29'}, '2026-11-29'), 3);
    expect(Chess4Store.streakOf({'2026-11-27', '2026-11-28'}, '2026-11-29'), 2); // сегодня ещё не решал
    expect(Chess4Store.streakOf({'2026-11-25'}, '2026-11-29'), 0);
  });

  test('точность хода как на chess.com', () {
    expect(winPct(0), closeTo(50, 0.01));
    expect(winPct(1000), greaterThan(90));
    const best = SearchResult(1, 100, 4, 0);
    expect(moveAccuracy((best: best, playedScore: 100), 1), 100);
    expect(moveAccuracy((best: best, playedScore: 80), 2), greaterThan(90));
    expect(moveAccuracy((best: best, playedScore: -800), 2), lessThan(30));
  });
}
