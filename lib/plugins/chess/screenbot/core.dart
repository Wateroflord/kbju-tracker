import 'dart:convert';
import 'dart:typed_data';

import 'package:chess/chess.dart' as ch;

/// Бот для доски на экране: всё, что не зависит от Windows (распознавание, поиск хода).
///
/// Как он понимает доску: в каждой клетке берёт цвет фона по уголкам клетки и считает,
/// сколько точек в середине клетки сильно отличаются от фона — это фигура.
/// Средняя яркость этих точек говорит, белая фигура или чёрная. Подсветка последнего хода
/// не мешает: фон берётся у каждой клетки свой. Тип фигуры (для «пересинхронизации»)
/// узнаётся по силуэту — силуэты запоминаются один раз по начальной позиции.

/// Снимок экрана: пиксели BGRA построчно сверху вниз.
class Shot {
  Shot(this.bgra, this.width, this.height);
  final Uint8List bgra;
  final int width, height;
}

/// Где на снимке доска (в пикселях снимка).
class BoardRect {
  const BoardRect(this.left, this.top, this.width, this.height);
  final int left, top, width, height;

  double get cellW => width / 8;
  double get cellH => height / 8;

  /// Центр клетки на экране (row 0 — верхняя строка доски на экране).
  (int, int) center(int row, int col) => (left + ((col + 0.5) * cellW).round(), top + ((row + 0.5) * cellH).round());

  Map<String, int> toJson() => {'l': left, 't': top, 'w': width, 'h': height};
  static BoardRect? fromJson(Object? j) {
    if (j is! Map) return null;
    int v(String k) => (j[k] as num?)?.toInt() ?? 0;
    final r = BoardRect(v('l'), v('t'), v('w'), v('h'));
    return r.width >= 64 && r.height >= 64 ? r : null;
  }

  @override
  String toString() => '${width}×$height в ($left, $top)';
}

const maskN = 24; // силуэт фигуры — 24×24 точки

/// Что видно в одной клетке.
class SquareInfo {
  SquareInfo(this.fg, this.lum, this.mask);

  /// Доля точек середины клетки, не похожих на фон.
  final double fg;

  /// Средняя яркость этих точек (0–255).
  final double lum;

  /// Силуэт: 1 — точка фигуры.
  final Uint8List mask;
}

/// Клетка доски по строке/столбцу на экране. [flipped] — снизу чёрные (ты играешь чёрными).
String squareAt(int row, int col, bool flipped) => flipped ? '${'abcdefgh'[7 - col]}${row + 1}' : '${'abcdefgh'[col]}${8 - row}';

/// Строка/столбец на экране для клетки «e4».
(int, int) screenOf(String sq, bool flipped) {
  final f = sq.codeUnitAt(0) - 97, r = int.parse(sq.substring(1)) - 1;
  return flipped ? (r, 7 - f) : (7 - r, f);
}

int _lum(int r, int g, int b) => (r * 299 + g * 587 + b * 114) ~/ 1000;

/// Разобрать одну клетку снимка.
SquareInfo analyzeSquare(Shot s, BoardRect rect, int row, int col) {
  final x0 = rect.left + col * rect.cellW, y0 = rect.top + row * rect.cellH;
  final cw = rect.cellW, chh = rect.cellH;
  int px(double x, double y) {
    final xi = x.round().clamp(0, s.width - 1), yi = y.round().clamp(0, s.height - 1);
    return (yi * s.width + xi) * 4;
  }

  // Фон — по уголкам клетки (медиана: в одном уголке может быть буква/цифра координат).
  final corners = <List<int>>[];
  final d = (cw * 0.07).clamp(1.0, 6.0);
  for (final (fx, fy) in const [(0, 0), (1, 0), (0, 1), (1, 1)]) {
    var r = 0, g = 0, b = 0, n = 0;
    for (var k = 0; k < 3; k++) {
      for (var m = 0; m < 3; m++) {
        final x = fx == 0 ? x0 + 1 + d * k / 2 : x0 + cw - 2 - d * k / 2;
        final y = fy == 0 ? y0 + 1 + d * m / 2 : y0 + chh - 2 - d * m / 2;
        final i = px(x, y);
        b += s.bgra[i];
        g += s.bgra[i + 1];
        r += s.bgra[i + 2];
        n++;
      }
    }
    corners.add([r ~/ n, g ~/ n, b ~/ n]);
  }
  int med(int c) {
    final v = [for (final x in corners) x[c]]..sort();
    return (v[1] + v[2]) ~/ 2;
  }

  final br = med(0), bg = med(1), bb = med(2);
  final mask = Uint8List(maskN * maskN);
  var fg = 0, lumSum = 0;
  for (var j = 0; j < maskN; j++) {
    for (var i = 0; i < maskN; i++) {
      final x = x0 + cw * (0.14 + 0.72 * (i + 0.5) / maskN);
      final y = y0 + chh * (0.10 + 0.80 * (j + 0.5) / maskN);
      final p = px(x, y);
      final b = s.bgra[p], g = s.bgra[p + 1], r = s.bgra[p + 2];
      final diff = [(r - br).abs(), (g - bg).abs(), (b - bb).abs()].reduce((a, c) => a > c ? a : c);
      if (diff > 30) {
        mask[j * maskN + i] = 1;
        fg++;
        lumSum += _lum(r, g, b);
      }
    }
  }
  return SquareInfo(fg / (maskN * maskN), fg == 0 ? 0 : lumSum / fg, mask);
}

List<List<SquareInfo>> analyzeBoard(Shot s, BoardRect rect) => [
      for (var row = 0; row < 8; row++) [for (var col = 0; col < 8; col++) analyzeSquare(s, rect, row, col)],
    ];

/// Похожесть силуэтов (пересечение / объединение).
double iou(Uint8List a, Uint8List b) {
  var inter = 0, uni = 0;
  for (var i = 0; i < a.length; i++) {
    if (a[i] == 1 && b[i] == 1) inter++;
    if (a[i] == 1 || b[i] == 1) uni++;
  }
  return uni == 0 ? 0 : inter / uni;
}

/// Что бот запомнил о доске по начальной позиции.
class Calib {
  Calib({required this.occ, required this.lumMid, required this.flipped, required this.templates});

  /// Порог «в клетке есть фигура».
  final double occ;

  /// Порог яркости: светлее — белая фигура.
  final double lumMid;

  /// Снизу чёрные — ты играешь чёрными.
  final bool flipped;

  /// Силуэты фигур: «P», «n» и т. д. → список силуэтов.
  final Map<String, List<Uint8List>> templates;

  Map<String, dynamic> toJson() => {
        'occ': occ,
        'lum': lumMid,
        'flip': flipped,
        't': {for (final e in templates.entries) e.key: [for (final m in e.value) base64Encode(m)]},
      };

  static Calib? fromJson(Object? j) {
    if (j is! Map) return null;
    try {
      return Calib(
        occ: (j['occ'] as num).toDouble(),
        lumMid: (j['lum'] as num).toDouble(),
        flipped: j['flip'] == true,
        templates: {
          for (final e in (j['t'] as Map).entries) '${e.key}': [for (final m in e.value as List) base64Decode('$m')],
        },
      );
    } catch (_) {
      return null;
    }
  }
}

const _back = 'rnbqkbnr';

/// Фигура начальной позиции в клетке экрана (или '.').
String startPieceAt(int row, int col, bool flipped) {
  final sq = squareAt(row, col, flipped);
  final f = sq.codeUnitAt(0) - 97, r = int.parse(sq.substring(1));
  if (r == 2) return 'P';
  if (r == 7) return 'p';
  if (r == 1) return _back[f].toUpperCase();
  if (r == 8) return _back[f];
  return '.';
}

/// Запомнить доску по начальной позиции. Ошибка — текст, что не так.
(Calib?, String?) calibrate(Shot s, BoardRect rect) {
  final a = analyzeBoard(s, rect);
  double avgFg(int row) => a[row].map((x) => x.fg).reduce((p, q) => p + q) / 8;
  // Фигуры должны стоять на двух верхних и двух нижних строках.
  final occRows = [0, 1, 6, 7], emptyRows = [2, 3, 4, 5];
  var minOcc = 1.0, maxEmpty = 0.0;
  for (final r in occRows) {
    for (final x in a[r]) {
      if (x.fg < minOcc) minOcc = x.fg;
    }
  }
  for (final r in emptyRows) {
    for (final x in a[r]) {
      if (x.fg > maxEmpty) maxEmpty = x.fg;
    }
  }
  if (minOcc < 0.04 || minOcc <= maxEmpty * 1.25 + 0.01) {
    return (null, 'Не вижу начальную позицию: проверь, что выделена ровно доска 8×8 без рамки и фигуры стоят как в начале партии. '
        '(фигуры ${(minOcc * 100).round()}%, пустые ${(maxEmpty * 100).round()}%, строки ${[for (var r = 0; r < 8; r++) (avgFg(r) * 100).round()].join('/')})');
  }
  double lumRow(int r) => a[r].map((x) => x.lum).reduce((p, q) => p + q) / 8;
  final top = (lumRow(0) + lumRow(1)) / 2, bottom = (lumRow(6) + lumRow(7)) / 2;
  if ((top - bottom).abs() < 20) {
    return (null, 'Не могу отличить белые фигуры от чёрных (яркость ${top.round()} и ${bottom.round()}). Попробуй другую тему фигур на сайте.');
  }
  final flipped = top > bottom; // светлые сверху — снизу чёрные
  final templates = <String, List<Uint8List>>{};
  for (final r in occRows) {
    for (var c = 0; c < 8; c++) {
      (templates[startPieceAt(r, c, flipped)] ??= []).add(a[r][c].mask);
    }
  }
  return (Calib(occ: (minOcc + maxEmpty) / 2, lumMid: (top + bottom) / 2, flipped: flipped, templates: templates), null);
}

/// Цвет фигуры в клетке: 'w', 'b' или '.'.
String colorOf(SquareInfo x, Calib c) => x.fg < c.occ ? '.' : (x.lum > c.lumMid ? 'w' : 'b');

/// Фигура в клетке по силуэту ('.' — пусто).
String pieceOf(SquareInfo x, Calib c) {
  final col = colorOf(x, c);
  if (col == '.') return '.';
  var best = col == 'w' ? 'P' : 'p';
  var bestScore = -1.0;
  for (final e in c.templates.entries) {
    final white = e.key == e.key.toUpperCase();
    if (white != (col == 'w')) continue;
    for (final m in e.value) {
      final s = iou(x.mask, m);
      if (s > bestScore) {
        bestScore = s;
        best = e.key;
      }
    }
  }
  return best;
}

/// Что видно на доске: клетка «e4» → 'w' / 'b' / '.'.
Map<String, String> observeColors(List<List<SquareInfo>> a, Calib c) => {
      for (var r = 0; r < 8; r++)
        for (var col = 0; col < 8; col++) squareAt(r, col, c.flipped): colorOf(a[r][col], c),
    };

/// Раскладка цветов в позиции партии.
Map<String, String> colorsOfGame(ch.Chess g) => {
      for (var f = 0; f < 8; f++)
        for (var r = 1; r <= 8; r++)
          '${'abcdefgh'[f]}$r': switch (g.get('${'abcdefgh'[f]}$r')) {
            null => '.',
            final p? => p.color == ch.Color.WHITE ? 'w' : 'b',
          },
    };

bool sameColors(Map<String, String> a, Map<String, String> b) => diffCount(a, b) == 0;

/// Сколько клеток не совпадает.
int diffCount(Map<String, String> a, Map<String, String> b) {
  var n = 0;
  for (final e in a.entries) {
    if (b[e.key] != e.value) n++;
  }
  return n;
}

/// Какой ход превратил позицию [fen] в увиденную раскладку.
/// '' — ничего не поменялось; null — ни один ход не подходит.
/// [pieceAt] — фигура по силуэту в клетке (для выбора превращения).
String? matchMove(String fen, Map<String, String> seen, {String Function(String square)? pieceAt}) {
  final g = ch.Chess.fromFEN(fen);
  final still = diffCount(colorsOfGame(g), seen);
  if (still == 0) return '';
  final scored = <(String, int)>[];
  for (final m in g.moves({'verbose': true})) {
    final mm = m as Map;
    final uci = '${mm['from']}${mm['to']}${mm['promotion'] ?? ''}';
    final h = ch.Chess.fromFEN(fen);
    h.move({'from': mm['from'], 'to': mm['to'], if (mm['promotion'] != null) 'promotion': mm['promotion']});
    scored.add((uci, diffCount(colorsOfGame(h), seen)));
  }
  if (scored.isEmpty) return null;
  final best = scored.map((e) => e.$2).reduce((a, b) => a < b ? a : b);
  // Точное совпадение — или одна «шумная» клетка, если ход объясняет картинку намного лучше, чем «ничего не было».
  if (best > 1 || (best == 1 && still < 3)) return null;
  final found = [for (final e in scored) if (e.$2 == best) e.$1];
  // Разные ходы с одинаковым совпадением (кроме превращений) — не угадываем.
  if (found.map((u) => u.substring(0, 4)).toSet().length > 1) return null;
  if (found.length == 1) return found.first;
  // Несколько — это превращение пешки: по силуэту или в ферзя.
  final to = found.first.substring(2, 4);
  final seenPiece = pieceAt?.call(to).toLowerCase();
  for (final u in found) {
    if (seenPiece != null && u.length > 4 && u[4] == seenPiece) return u;
  }
  return found.firstWhere((u) => u.endsWith('q'), orElse: () => found.first);
}

/// Позиция по силуэтам (если бот потерял нить партии или включён не с начала).
/// [myTurn] — сейчас мой ход. Рокировка — если король и ладья на своих местах.
String fenFromScreen(List<List<SquareInfo>> a, Calib c, {required bool myTurn}) {
  final board = List.generate(8, (_) => List.filled(8, '.'));
  for (var r = 0; r < 8; r++) {
    for (var col = 0; col < 8; col++) {
      final sq = squareAt(r, col, c.flipped);
      final f = sq.codeUnitAt(0) - 97, rank = int.parse(sq.substring(1));
      board[8 - rank][f] = pieceOf(a[r][col], c);
    }
  }
  final rows = <String>[];
  for (final row in board) {
    var s = '', empty = 0;
    for (final x in row) {
      if (x == '.') {
        empty++;
      } else {
        if (empty > 0) s += '$empty';
        empty = 0;
        s += x;
      }
    }
    if (empty > 0) s += '$empty';
    rows.add(s);
  }
  String at(String sq) => board[8 - int.parse(sq.substring(1))][sq.codeUnitAt(0) - 97];
  var castle = '';
  if (at('e1') == 'K' && at('h1') == 'R') castle += 'K';
  if (at('e1') == 'K' && at('a1') == 'R') castle += 'Q';
  if (at('e8') == 'k' && at('h8') == 'r') castle += 'k';
  if (at('e8') == 'k' && at('a8') == 'r') castle += 'q';
  final meWhite = !c.flipped;
  final turn = myTurn == meWhite ? 'w' : 'b';
  return '${rows.join('/')} $turn ${castle.isEmpty ? '-' : castle} - 0 1';
}

/// Подходит ли позиция для движка (по королю у каждого, не больше 16 фигур и т. п.).
bool fenLooksOk(String fen) {
  try {
    final g = ch.Chess.fromFEN(fen);
    var wk = 0, bk = 0;
    for (final x in fen.split(' ').first.split('')) {
      if (x == 'K') wk++;
      if (x == 'k') bk++;
    }
    return wk == 1 && bk == 1 && g.moves().isNotEmpty;
  } catch (_) {
    return false;
  }
}
