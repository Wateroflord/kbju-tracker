import 'dart:math';
import 'dart:typed_data';

import 'package:chess/chess.dart' as ch;
import 'package:flutter_test/flutter_test.dart';
import 'package:kbju_tracker/plugins/chess/screenbot/core.dart';

/// Рисует доску «как на сайте»: зелёные клетки, подсветка хода, буквы координат в уголках,
/// у каждой фигуры свой силуэт, белые — светлые с тёмной обводкой, чёрные — тёмные.
Shot render(ch.Chess g, {bool flipped = false, Set<String> highlight = const {}, int cell = 50, int pad = 0}) {
  final size = cell * 8 + pad * 2;
  final px = Uint8List(size * size * 4);
  void put(int x, int y, int r, int gg, int b) {
    if (x < 0 || y < 0 || x >= size || y >= size) return;
    final i = (y * size + x) * 4;
    px[i] = b;
    px[i + 1] = gg;
    px[i + 2] = r;
    px[i + 3] = 255;
  }

  // Вокруг доски — серая «страница».
  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      put(x, y, 48, 46, 43);
    }
  }
  for (var row = 0; row < 8; row++) {
    for (var col = 0; col < 8; col++) {
      final sq = squareAt(row, col, flipped);
      final light = (row + col).isEven;
      var (r, gg, b) = light ? (235, 236, 208) : (115, 149, 82);
      if (highlight.contains(sq)) (r, gg, b) = light ? (245, 246, 130) : (185, 202, 67);
      final x0 = pad + col * cell, y0 = pad + row * cell;
      for (var y = 0; y < cell; y++) {
        for (var x = 0; x < cell; x++) {
          put(x0 + x, y0 + y, r, gg, b);
        }
      }
      // Буквы координат в уголке крайних клеток.
      if (col == 0) {
        for (var y = 2; y < 9; y++) {
          for (var x = 2; x < 6; x++) {
            put(x0 + x, y0 + y, light ? 115 : 235, light ? 149 : 236, light ? 82 : 208);
          }
        }
      }
      final p = g.get(sq);
      if (p == null) continue;
      final white = p.color == ch.Color.WHITE;
      final t = p.type.name;
      final cx = cell / 2, cy = cell / 2;
      bool inside(double x, double y) {
        final dx = x - cx, dy = y - cy;
        return switch (t) {
          'p' => dx * dx + dy * dy < (cell * 0.2) * (cell * 0.2),
          'r' => dx.abs() < cell * 0.27 && dy.abs() < cell * 0.32,
          'n' => dy > -cell * 0.32 && dy < cell * 0.32 && dx.abs() < (dy + cell * 0.32) * 0.45,
          'b' => (dx * dx) / (cell * cell * 0.03) + (dy * dy) / (cell * cell * 0.12) < 1,
          'q' => dx * dx + dy * dy < (cell * 0.36) * (cell * 0.36),
          _ => (dx.abs() < cell * 0.1 && dy.abs() < cell * 0.36) || (dy.abs() < cell * 0.1 && dx.abs() < cell * 0.32),
        };
      }

      for (var y = 0; y < cell; y++) {
        for (var x = 0; x < cell; x++) {
          if (!inside(x.toDouble(), y.toDouble())) continue;
          final edge = !inside(x - 2.0, y.toDouble()) || !inside(x + 2.0, y.toDouble()) || !inside(x.toDouble(), y - 2.0) || !inside(x.toDouble(), y + 2.0);
          final v = edge ? (white ? 30 : 10) : (white ? 250 : 40);
          put(x0 + x, y0 + y, v, v, v);
        }
      }
    }
  }
  return Shot(px, size, size);
}

const startFen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

void main() {
  const rect = BoardRect(0, 0, 400, 400);

  test('запоминает начальную позицию (белыми) и видит её', () {
    final (c, err) = calibrate(render(ch.Chess()), rect);
    expect(err, isNull);
    expect(c!.flipped, isFalse);
    final a = analyzeBoard(render(ch.Chess()), rect);
    expect(sameColors(observeColors(a, c), colorsOfGame(ch.Chess())), isTrue);
    expect(fenFromScreen(a, c, myTurn: true), startFen);
    // Сохранение настроек.
    final back = Calib.fromJson(c.toJson())!;
    expect(back.flipped, isFalse);
    expect(back.templates.keys.toSet(), c.templates.keys.toSet());
  });

  test('чёрными (доска перевёрнута)', () {
    final (c, _) = calibrate(render(ch.Chess(), flipped: true), rect);
    expect(c!.flipped, isTrue);
    final g = ch.Chess();
    g.move({'from': 'e2', 'to': 'e4'});
    final seen = observeColors(analyzeBoard(render(g, flipped: true, highlight: {'e2', 'e4'}), rect), c);
    expect(matchMove(startFen, seen), 'e2e4');
    expect(screenOf('e2', true), (1, 3));
    expect(squareAt(1, 3, true), 'e2');
  });

  test('следит за партией: ходы, взятие, рокировка, подсветка последнего хода', () {
    final (c, _) = calibrate(render(ch.Chess()), rect);
    final moves = ['e2e4', 'e7e5', 'g1f3', 'b8c6', 'f1c4', 'g8f6', 'e1g1', 'f6e4', 'd2d3', 'e4f2', 'f1f2'];
    final g = ch.Chess();
    for (final m in moves) {
      final fen = g.fen;
      expect(g.move({'from': m.substring(0, 2), 'to': m.substring(2, 4)}), isTrue, reason: m);
      final shot = render(g, highlight: {m.substring(0, 2), m.substring(2, 4)});
      final a = analyzeBoard(shot, rect);
      final seen = observeColors(a, c!);
      expect(matchMove(fen, seen), m, reason: 'после $m');
      // Та же картинка ещё раз — ничего не поменялось.
      expect(matchMove(g.fen, seen), '');
    }
  });

  test('превращение пешки и непонятная картинка', () {
    final (c, _) = calibrate(render(ch.Chess()), rect);
    const fen = '7k/P7/8/8/8/8/8/K7 w - - 0 1';
    final g = ch.Chess.fromFEN(fen);
    g.move({'from': 'a7', 'to': 'a8', 'promotion': 'q'});
    final a = analyzeBoard(render(g), rect);
    final m = matchMove(fen, observeColors(a, c!), pieceAt: (sq) {
      final (r, col) = screenOf(sq, false);
      return pieceOf(a[r][col], c);
    });
    expect(m, 'a7a8q');
    // Пропали две фигуры сразу — такого хода нет.
    final seen = colorsOfGame(ch.Chess());
    seen['a1'] = '.';
    seen['h8'] = '.';
    expect(matchMove(startFen, seen), isNull);
  });

  test('доска выделена с запасом в пару пикселей и одна клетка «шумит»', () {
    final shot = render(ch.Chess(), pad: 3);
    const r = BoardRect(2, 4, 401, 398);
    final (c, err) = calibrate(shot, r);
    expect(err, isNull);
    final g = ch.Chess();
    g.move({'from': 'd2', 'to': 'd4'});
    final seen = observeColors(analyzeBoard(render(g, pad: 3, highlight: {'d2', 'd4'}), r), c!);
    expect(matchMove(startFen, seen), 'd2d4');
    // Одна ошибочная клетка (например, стрелка на доске) — ход всё равно узнаётся.
    seen['a5'] = 'w';
    expect(matchMove(startFen, seen), 'd2d4');
  });

  test('не начальная позиция — понятная ошибка', () {
    final g = ch.Chess.fromFEN('8/8/4k3/8/8/4K3/8/8 w - - 0 1');
    final (c, err) = calibrate(render(g), rect);
    expect(c, isNull);
    expect(err, contains('начальную позицию'));
  });

  test('центр клетки на экране', () {
    const r = BoardRect(100, 200, 400, 400);
    expect(r.center(0, 0), (125, 225));
    expect(r.center(7, 7), (475, 575));
    expect(BoardRect.fromJson(r.toJson())!.left, 100);
    expect(max(1, 2), 2);
  });
}
