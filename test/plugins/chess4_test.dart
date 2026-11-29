import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:kbju_tracker/plugins/chess4/board4.dart';
import 'package:kbju_tracker/plugins/chess4/bot.dart';
import 'package:kbju_tracker/plugins/chess4/rules.dart';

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
}
