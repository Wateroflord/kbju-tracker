import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

/// Шахматы на четверых по правилам chess.com (4PC).
///
/// Доска 14×14 без углов 3×3. Красные снизу, синие слева, жёлтые сверху,
/// зелёные справа; ходят по часовой: красные → синие → жёлтые → зелёные.
/// «Каждый сам за себя» (FFA): очки за взятия и маты, пешка превращается
/// на своей 8-й горизонтали (в центре) в «однобалльного» ферзя.
/// «2 на 2»: союзник напротив (красные + жёлтые против синих + зелёных),
/// превращение на 11-й горизонтали, мат любому сопернику — победа.
/// Взятия на проходе нет (как на chess.com).

const int boardN = 14;
const int squares = boardN * boardN;

/// Типы фигур.
const int empty = 0, pawn = 1, knight = 2, bishop = 3, rook = 4, queen = 5, king = 6, queen1 = 7;

/// Хозяин «мёртвых» (серых) фигур выбывшего игрока.
const int deadOwner = 4;

const red = 0, blue = 1, yellow = 2, green = 3;
const playerNames = ['Красные', 'Синие', 'Жёлтые', 'Зелёные'];
const playerNamesGen = ['красных', 'синих', 'жёлтых', 'зелёных'];

enum Mode4 { ffa, teams }

/// Разновидности: обычные, «Царь горы» (король в центре — победа), «960» (случайная расстановка).
enum Variant4 { classic, koth, c960, crazy }

const variantNames = {Variant4.classic: 'Обычные', Variant4.koth: 'Царь горы', Variant4.c960: 'Шахматы 960', Variant4.crazy: 'Crazyhouse'};

/// Crazyhouse — только «2 на 2»: взятые фигуры уходят союзнику, он может выставить их на доску.
bool variantFits(Variant4 v, Mode4 m) => v != Variant4.crazy || m == Mode4.teams;

/// Центр доски для «Царя горы».
const centerSquares = [6 * 14 + 6, 6 * 14 + 7, 7 * 14 + 6, 7 * 14 + 7];

bool onBoard(int r, int c) => r >= 0 && r < boardN && c >= 0 && c < boardN && !((r < 3 || r > 10) && (c < 3 || c > 10));
int sqOf(int r, int c) => r * boardN + c;
int rowOf(int s) => s ~/ boardN;
int colOf(int s) => s % boardN;

String squareName(int s) => '${'abcdefghijklmn'[colOf(s)]}${rowOf(s) + 1}';

/// Союзники в «2 на 2»: красные+жёлтые (0,2) и синие+зелёные (1,3).
int teamOf(int p) => p & 1;

/// Куда ходит пешка игрока (строка, столбец).
const pawnFwd = [(1, 0), (0, 1), (-1, 0), (0, -1)];
const pawnCaps = [
  [(1, -1), (1, 1)],
  [(1, 1), (-1, 1)],
  [(-1, -1), (-1, 1)],
  [(1, -1), (-1, -1)],
];

/// Номер горизонтали клетки с точки зрения игрока (0 — его первая).
int rankFor(int p, int s) => switch (p) {
      red => rowOf(s),
      blue => colOf(s),
      yellow => boardN - 1 - rowOf(s),
      _ => boardN - 1 - colOf(s),
    };

/// Очки FFA за взятие живой фигуры.
const capturePoints = [0, 1, 3, 5, 5, 9, 0, 1];

const _rookDirs = [(1, 0), (-1, 0), (0, 1), (0, -1)];
const _bishopDirs = [(1, 1), (1, -1), (-1, 1), (-1, -1)];
const _knightJumps = [(1, 2), (2, 1), (2, -1), (1, -2), (-1, -2), (-2, -1), (-2, 1), (-1, 2)];

/// Заранее посчитанные лучи, прыжки коня и короля для каждой клетки.
class _Tables {
  _Tables() {
    for (var s = 0; s < squares; s++) {
      final r = rowOf(s), c = colOf(s);
      final ok = onBoard(r, c);
      valid[s] = ok ? 1 : 0;
      final rr = <Int16List>[];
      for (final (dr, dc) in [..._rookDirs, ..._bishopDirs]) {
        final ray = <int>[];
        if (ok) {
          var y = r + dr, x = c + dc;
          while (onBoard(y, x)) {
            ray.add(sqOf(y, x));
            y += dr;
            x += dc;
          }
        }
        rr.add(Int16List.fromList(ray));
      }
      rays.add(rr);
      knights.add(Int16List.fromList([
        if (ok)
          for (final (dr, dc) in _knightJumps)
            if (onBoard(r + dr, c + dc)) sqOf(r + dr, c + dc),
      ]));
      kings.add(Int16List.fromList([
        if (ok)
          for (final (dr, dc) in [..._rookDirs, ..._bishopDirs])
            if (onBoard(r + dr, c + dc)) sqOf(r + dr, c + dc),
      ]));
    }
  }
  final valid = Uint8List(squares);
  final rays = <List<Int16List>>[]; // 0..3 — как ладья, 4..7 — как слон
  final knights = <Int16List>[];
  final kings = <Int16List>[];
}

final _t = _Tables();

/// Случайные ключи для «отпечатка» позиции (таблица перестановок бота).
class _Zobrist {
  _Zobrist() {
    final r = Random(4041);
    int next() => (r.nextInt(1 << 32) << 31) ^ r.nextInt(1 << 32);
    for (var i = 0; i < piece.length; i++) {
      piece[i] = next();
    }
    for (var i = 0; i < 256; i++) {
      castle[i] = next();
    }
    for (var i = 0; i < 4; i++) {
      turn[i] = next();
    }
    for (var i = 0; i < reserve.length; i++) {
      reserve[i] = next();
    }
  }
  final piece = List<int>.filled(5 * 8 * squares, 0);
  final castle = List<int>.filled(256, 0);
  final turn = List<int>.filled(4, 0);

  /// Запас фигур Crazyhouse: (игрок·8 + фигура)·16 + сколько.
  final reserve = List<int>.filled(4 * 8 * 16, 0);
  int res(int idx, int count) => count == 0 ? 0 : reserve[idx * 16 + min(count, 15)];
  int key(int owner, int type, int sq) => piece[(owner * 8 + type) * squares + sq];
}

final zobrist = _Zobrist();
bool isValidSquare(int s) => s >= 0 && s < squares && _t.valid[s] == 1;

/// Ход: from | to << 8 | promo << 16 | castle << 20.
int mkMove(int from, int to, {int promo = 0, bool castle = false}) => from | to << 8 | promo << 16 | (castle ? 1 << 20 : 0);
int mFrom(int m) => m & 0xFF;
int mTo(int m) => (m >> 8) & 0xFF;
int mPromo(int m) => (m >> 16) & 0xF;
bool mCastle(int m) => (m >> 20) & 1 == 1;

/// Crazyhouse: «выставить фигуру из запаса». from = 200 + игрок·8 + фигура (клеток всего 196).
const placeBase = 200;
int mkPlace(int player, int type, int to) => mkMove(placeBase + player * 8 + type, to);
bool isPlace(int m) => m >= 0 && mFrom(m) >= placeBase;
int placePlayer(int m) => (mFrom(m) - placeBase) ~/ 8;
int placeType(int m) => (mFrom(m) - placeBase) % 8;

/// Начальные клетки короля и ладей каждого игрока (для рокировки).
const kingStart = [7, 84, 188, 111]; // (0,7) (6,0) (13,6) (7,13)
const rookStarts = [
  [3, 10],
  [42, 140],
  [185, 192],
  [55, 153],
];

/// Шаг вдоль первой линии игрока (для рокировки).
const _lineStep = [1, boardN, 1, boardN];

/// Ладья, с которой король рокируется ходом from→to.
int _rookFor(int p, int from, int to) => rookStarts[p].firstWhere((r) => (r - from).sign == (to - from).sign);

class _Undo {
  _Undo(this.move, this.capType, this.capOwner, this.castle, this.points, this.kingSq, this.quiet, this.lastMover, this.turn, this.hash, [this.resIdx = -1]);
  final int move, capType, capOwner, castle, points, kingSq, quiet, lastMover, turn, hash;

  /// Crazyhouse: в чей запас (игрок·8 + фигура) ушла взятая фигура, −1 — никуда.
  final int resIdx;
}

/// Позиция.
class Pos {
  Pos({required this.mode, this.variant = Variant4.classic})
      : type = Uint8List(squares),
        owner = Uint8List(squares),
        out = List<bool>.filled(4, false),
        points = Int32List(4),
        kingSq = Int16List.fromList([-1, -1, -1, -1]),
        reserve = Uint8List(32);

  Mode4 mode;
  Variant4 variant;
  final Uint8List type;
  final Uint8List owner;
  int turn = red;

  /// Выбыл (мат, пат или сдался).
  final List<bool> out;

  /// Очки FFA.
  final Int32List points;
  final Int16List kingSq;

  /// Crazyhouse: запас фигур, индекс игрок·8 + фигура.
  final Uint8List reserve;
  int inReserve(int p, int t) => reserve[p * 8 + t];

  /// Для бота: выставлять фигуры только рядом с королями соперников (иначе ходов слишком много).
  bool placeNear = false;

  /// Права на рокировку: бит p*2+i — ладья rookStarts[p][i].
  int castle = 0xFF;

  /// Ходов подряд без взятий и ходов пешками (для ничьей по скуке).
  int quiet = 0;

  /// Кто ходил последним (кому засчитать мат).
  int lastMover = -1;

  /// Отпечаток расстановки (без учёта очереди).
  int hash = 0;

  final List<_Undo> _undo = [];

  void rehash() {
    var h = zobrist.castle[castle & 0xFF];
    for (var s = 0; s < squares; s++) {
      if (type[s] != empty) h ^= zobrist.key(owner[s], type[s], s);
    }
    for (var i = 0; i < 32; i++) {
      h ^= zobrist.res(i, reserve[i]);
    }
    hash = h;
  }

  /// Начальная позиция. В «960» первая линия перемешана (у всех одинаково), без рокировки.
  factory Pos.start(Mode4 mode, {Variant4 variant = Variant4.classic, int? seed}) {
    final p = Pos(mode: mode, variant: variant);
    void put(int r, int c, int t, int o) {
      final s = sqOf(r, c);
      p.type[s] = t;
      p.owner[s] = o;
    }

    final back = variant == Variant4.c960 ? shuffle960(seed ?? Random().nextInt(960)) : const [rook, knight, bishop, queen, king, bishop, knight, rook];
    final backRev = back.reversed.toList();
    for (var i = 0; i < 8; i++) {
      put(0, 3 + i, back[i], red);
      put(1, 3 + i, pawn, red);
      put(13, 3 + i, backRev[i], yellow);
      put(12, 3 + i, pawn, yellow);
      put(3 + i, 0, backRev[i], blue);
      put(3 + i, 1, pawn, blue);
      put(3 + i, 13, back[i], green);
      put(3 + i, 12, pawn, green);
    }
    p.findKings();
    if (variant == Variant4.c960) p.castle = 0;
    p.rehash();
    return p;
  }

  Pos copy() {
    final p = Pos(mode: mode, variant: variant);
    p.type.setAll(0, type);
    p.owner.setAll(0, owner);
    p.turn = turn;
    for (var i = 0; i < 4; i++) {
      p.out[i] = out[i];
    }
    p.points.setAll(0, points);
    p.kingSq.setAll(0, kingSq);
    p.reserve.setAll(0, reserve);
    p.castle = castle;
    p.quiet = quiet;
    p.lastMover = lastMover;
    p.hash = hash;
    return p;
  }

  void findKings() {
    kingSq.fillRange(0, 4, -1);
    for (var s = 0; s < squares; s++) {
      if (type[s] == king && owner[s] < 4) kingSq[owner[s]] = s;
    }
  }

  /// Права на рокировку заново: король и ладья стоят на своих местах.
  void resetCastling() {
    castle = 0;
    if (variant == Variant4.c960) return;
    for (var p = 0; p < 4; p++) {
      final k = kingStart[p];
      if (type[k] != king || owner[k] != p) continue;
      for (var i = 0; i < 2; i++) {
        final r = rookStarts[p][i];
        if (type[r] == rook && owner[r] == p) castle |= 1 << (p * 2 + i);
      }
    }
  }

  bool enemies(int a, int b) => a != b && !(mode == Mode4.teams && teamOf(a) == teamOf(b));

  /// Маска игроков, которые угрожают игроку p.
  int attackersOf(int p) {
    var m = 0;
    for (var q = 0; q < 4; q++) {
      if (!out[q] && enemies(p, q)) m |= 1 << q;
    }
    return m;
  }

  bool _att(int s, int mask) {
    final o = owner[s];
    return o < 4 && (mask >> o) & 1 == 1;
  }

  /// Бьёт ли клетку s кто-то из игроков маски.
  bool attacked(int s, int mask) {
    if (mask == 0) return false;
    for (final t in _t.knights[s]) {
      if (type[t] == knight && _att(t, mask)) return true;
    }
    for (final t in _t.kings[s]) {
      if (type[t] == king && _att(t, mask)) return true;
    }
    final rays = _t.rays[s];
    for (var d = 0; d < 8; d++) {
      for (final t in rays[d]) {
        final ty = type[t];
        if (ty == empty) continue;
        if (_att(t, mask)) {
          if (d < 4 && (ty == rook || ty == queen || ty == queen1)) return true;
          if (d >= 4 && (ty == bishop || ty == queen || ty == queen1)) return true;
        }
        break;
      }
    }
    final r = rowOf(s), c = colOf(s);
    for (var q = 0; q < 4; q++) {
      if ((mask >> q) & 1 == 0) continue;
      for (final (dr, dc) in pawnCaps[q]) {
        final y = r - dr, x = c - dc;
        if (!onBoard(y, x)) continue;
        final t = sqOf(y, x);
        if (type[t] == pawn && owner[t] == q) return true;
      }
    }
    return false;
  }

  /// Самая дешёвая фигура из маски, которая бьёт клетку s (её ценность), или −1.
  int cheapestAttacker(int s, int mask) {
    var best = -1;
    void see(int t) {
      final v = value[type[t]] == 0 ? 2000 : value[type[t]];
      if (best < 0 || v < best) best = v;
    }

    final r = rowOf(s), c = colOf(s);
    for (var q = 0; q < 4; q++) {
      if ((mask >> q) & 1 == 0) continue;
      for (final (dr, dc) in pawnCaps[q]) {
        final y = r - dr, x = c - dc;
        if (onBoard(y, x) && type[sqOf(y, x)] == pawn && owner[sqOf(y, x)] == q) see(sqOf(y, x));
      }
    }
    for (final t in _t.knights[s]) {
      if (type[t] == knight && _att(t, mask)) see(t);
    }
    final rays = _t.rays[s];
    for (var d = 0; d < 8; d++) {
      for (final t in rays[d]) {
        final ty = type[t];
        if (ty == empty) continue;
        if (_att(t, mask) && ((d < 4 && (ty == rook || ty == queen || ty == queen1)) || (d >= 4 && (ty == bishop || ty == queen || ty == queen1)))) see(t);
        break;
      }
    }
    for (final t in _t.kings[s]) {
      if (type[t] == king && _att(t, mask)) see(t);
    }
    return best;
  }

  /// Фигуры игрока p «под ударом»: их бьют, а защиты нет или бьёт фигура дешевле.
  Set<int> hanging(int p) {
    final res = <int>{};
    if (out[p]) return res;
    final enemies = attackersOf(p);
    var own = 1 << p;
    if (mode == Mode4.teams) own |= 1 << ((p + 2) % 4);
    for (var s = 0; s < squares; s++) {
      if (owner[s] != p) continue;
      final t = type[s];
      if (t == empty || t == king) continue;
      final a = cheapestAttacker(s, enemies);
      if (a < 0) continue;
      if (!attacked(s, own) || a < value[t]) res.add(s);
    }
    return res;
  }

  /// Клетки, которые бьёт фигура на клетке s (для задач «вилка»).
  Set<int> attacksFrom(int s) {
    final t = type[s], o = owner[s];
    final res = <int>{};
    if (t == empty || o >= 4) return res;
    switch (t) {
      case pawn:
        final r = rowOf(s), c = colOf(s);
        for (final (dr, dc) in pawnCaps[o]) {
          if (onBoard(r + dr, c + dc)) res.add(sqOf(r + dr, c + dc));
        }
      case knight:
        res.addAll(_t.knights[s]);
      case king:
        res.addAll(_t.kings[s]);
      default:
        final from = t == bishop ? 4 : 0;
        final to = t == rook ? 4 : 8;
        for (var d = from; d < to; d++) {
          for (final x in _t.rays[s][d]) {
            res.add(x);
            if (type[x] != empty) break;
          }
        }
    }
    return res;
  }

  /// Кто из соперников бьёт короля игрока p (маска).
  int checkersOf(int p) {
    final k = kingSq[p];
    if (k < 0) return 0;
    var m = 0;
    final a = attackersOf(p);
    for (var q = 0; q < 4; q++) {
      if ((a >> q) & 1 == 1 && attacked(k, 1 << q)) m |= 1 << q;
    }
    return m;
  }

  bool inCheck(int p) {
    final k = kingSq[p];
    return k >= 0 && !out[p] && attacked(k, attackersOf(p));
  }

  bool _canTake(int p, int t) {
    final ty = type[t];
    if (ty == empty) return false;
    final o = owner[t];
    if (o == deadOwner) return true; // серые можно бить (очков не дают)
    if (!enemies(p, o)) return false;
    return ty != king; // живого короля не бьют — ему ставят мат
  }

  int get promoRank => mode == Mode4.ffa ? 7 : 10;

  /// Все ходы игрока p без проверки, не остаётся ли свой король под шахом.
  void pseudoMoves(int p, List<int> out, {bool capturesOnly = false}) {
    final promoRank = this.promoRank;
    for (var s = 0; s < squares; s++) {
      if (owner[s] != p) continue;
      final ty = type[s];
      if (ty == empty) continue;
      switch (ty) {
        case pawn:
          final r = rowOf(s), c = colOf(s);
          final (fr, fc) = pawnFwd[p];
          void addPawn(int to) {
            if (rankFor(p, to) == promoRank) {
              if (mode == Mode4.ffa) {
                out.add(mkMove(s, to, promo: queen1));
              } else {
                out.add(mkMove(s, to, promo: queen));
                out.add(mkMove(s, to, promo: knight));
                out.add(mkMove(s, to, promo: rook));
                out.add(mkMove(s, to, promo: bishop));
              }
            } else {
              out.add(mkMove(s, to));
            }
          }

          if (!capturesOnly || rankFor(p, s) == promoRank - 1) {
            final y = r + fr, x = c + fc;
            if (onBoard(y, x) && type[sqOf(y, x)] == empty) {
              addPawn(sqOf(y, x));
              if (!capturesOnly && rankFor(p, s) == 1) {
                final y2 = y + fr, x2 = x + fc;
                if (onBoard(y2, x2) && type[sqOf(y2, x2)] == empty) out.add(mkMove(s, sqOf(y2, x2)));
              }
            }
          }
          for (final (dr, dc) in pawnCaps[p]) {
            final y = r + dr, x = c + dc;
            if (!onBoard(y, x)) continue;
            final t = sqOf(y, x);
            if (_canTake(p, t)) addPawn(t);
          }
        case knight:
          for (final t in _t.knights[s]) {
            if (type[t] == empty ? !capturesOnly : _canTake(p, t)) out.add(mkMove(s, t));
          }
        case king:
          for (final t in _t.kings[s]) {
            if (type[t] == empty ? !capturesOnly : _canTake(p, t)) out.add(mkMove(s, t));
          }
          if (!capturesOnly && s == kingStart[p]) _castles(p, out);
        default:
          final rays = _t.rays[s];
          final from = ty == rook ? 0 : (ty == bishop ? 4 : 0);
          final to = ty == rook ? 4 : 8;
          for (var d = from; d < to; d++) {
            for (final t in rays[d]) {
              if (type[t] == empty) {
                if (!capturesOnly) out.add(mkMove(s, t));
                continue;
              }
              if (_canTake(p, t)) out.add(mkMove(s, t));
              break;
            }
          }
      }
    }
    if (variant == Variant4.crazy && !capturesOnly) _places(p, out);
  }

  /// Crazyhouse: выставить фигуру из запаса на пустую клетку.
  /// Пешку — не на свою первую линию и не туда, где она уже превращается.
  void _places(int p, List<int> out) {
    var any = false;
    for (var t = pawn; t <= queen; t++) {
      if (reserve[p * 8 + t] > 0) any = true;
    }
    if (!any) return;
    final near = placeNear ? _nearEnemyKings(p) : null;
    final promoRank = this.promoRank;
    for (var s = 0; s < squares; s++) {
      if (type[s] != empty || !isValidSquare(s)) continue;
      if (near != null && !near.contains(s)) continue;
      for (var t = pawn; t <= queen; t++) {
        if (reserve[p * 8 + t] == 0) continue;
        if (t == pawn) {
          final r = rankFor(p, s);
          if (r < 1 || r >= promoRank) continue;
        }
        out.add(mkPlace(p, t, s));
      }
    }
  }

  /// Клетки вокруг королей соперников (на 2 клетки) — туда бот выставляет фигуры.
  Set<int> _nearEnemyKings(int p) {
    final res = <int>{};
    for (var q = 0; q < 4; q++) {
      if (!enemies(p, q) || out[q] || kingSq[q] < 0) continue;
      final r0 = rowOf(kingSq[q]), c0 = colOf(kingSq[q]);
      for (var r = r0 - 2; r <= r0 + 2; r++) {
        for (var c = c0 - 2; c <= c0 + 2; c++) {
          if (onBoard(r, c)) res.add(sqOf(r, c));
        }
      }
    }
    return res;
  }

  void _castles(int p, List<int> out) {
    final k = kingStart[p];
    if (type[k] != king || owner[k] != p) return;
    final mask = attackersOf(p);
    for (var i = 0; i < 2; i++) {
      if ((castle >> (p * 2 + i)) & 1 == 0) continue;
      final rs = rookStarts[p][i];
      if (type[rs] != rook || owner[rs] != p) continue;
      final step = rs > k ? _lineStep[p] : -_lineStep[p];
      var clear = true;
      for (var s = k + step; s != rs; s += step) {
        if (type[s] != empty) {
          clear = false;
          break;
        }
      }
      if (!clear) continue;
      if (attacked(k, mask) || attacked(k + step, mask) || attacked(k + 2 * step, mask)) continue;
      out.add(mkMove(k, k + 2 * step, castle: true));
    }
  }

  /// Сделать ход (без смены очереди и проверок выбывания — это делает Game4/поиск).
  void make(int m) {
    final from = mFrom(m), to = mTo(m), promo = mPromo(m);
    if (from >= placeBase) {
      _makePlace(m);
      return;
    }
    final p = owner[from];
    final ty = type[from];
    final capType = type[to], capOwner = owner[to];
    // Crazyhouse: взятая фигура уходит в запас союзника (ферзь из пешки — пешкой).
    var resIdx = -1;
    if (variant == Variant4.crazy && capType != empty && capOwner != deadOwner) {
      resIdx = ((p + 2) % 4) * 8 + (capType == queen1 ? pawn : capType);
    }
    _undo.add(_Undo(m, capType, capOwner, castle, points[p], kingSq[p], quiet, lastMover, turn, hash, resIdx));
    final oldCastle = castle;
    var h = hash ^ zobrist.key(p, ty, from);
    if (capType != empty) h ^= zobrist.key(capOwner, capType, to);
    h ^= zobrist.key(p, promo != 0 ? promo : ty, to);
    if (capType != empty && capOwner != deadOwner && mode == Mode4.ffa) points[p] += capturePoints[capType];
    quiet = (capType != empty || ty == pawn) ? 0 : quiet + 1;
    type[to] = promo != 0 ? promo : ty;
    owner[to] = p;
    type[from] = empty;
    owner[from] = 0;
    if (ty == king) {
      kingSq[p] = to;
      castle &= ~(3 << (p * 2));
      if (mCastle(m)) {
        final step = (to - from) ~/ 2;
        final rs = _rookFor(p, from, to);
        type[from + step] = rook;
        owner[from + step] = p;
        type[rs] = empty;
        owner[rs] = 0;
        h ^= zobrist.key(p, rook, rs) ^ zobrist.key(p, rook, from + step);
      }
    }
    // Ладья ушла или её съели — рокировки с этой стороны больше нет.
    for (var q = 0; q < 4; q++) {
      for (var i = 0; i < 2; i++) {
        final rs = rookStarts[q][i];
        if (rs == from || rs == to) castle &= ~(1 << (q * 2 + i));
      }
    }
    if (castle != oldCastle) h ^= zobrist.castle[oldCastle & 0xFF] ^ zobrist.castle[castle & 0xFF];
    if (resIdx >= 0) {
      h ^= zobrist.res(resIdx, reserve[resIdx]);
      reserve[resIdx]++;
      h ^= zobrist.res(resIdx, reserve[resIdx]);
    }
    hash = h;
    lastMover = p;
  }

  void _makePlace(int m) {
    final p = placePlayer(m), t = placeType(m), to = mTo(m);
    final idx = p * 8 + t;
    _undo.add(_Undo(m, empty, 0, castle, points[p], kingSq[p], quiet, lastMover, turn, hash));
    var h = hash ^ zobrist.res(idx, reserve[idx]);
    reserve[idx]--;
    h ^= zobrist.res(idx, reserve[idx]) ^ zobrist.key(p, t, to);
    type[to] = t;
    owner[to] = p;
    quiet = t == pawn ? 0 : quiet + 1;
    hash = h;
    lastMover = p;
  }

  void unmake() {
    final u = _undo.removeLast();
    final m = u.move;
    final from = mFrom(m), to = mTo(m);
    if (from >= placeBase) {
      reserve[placePlayer(m) * 8 + placeType(m)]++;
      type[to] = empty;
      owner[to] = 0;
      castle = u.castle;
      quiet = u.quiet;
      lastMover = u.lastMover;
      turn = u.turn;
      hash = u.hash;
      return;
    }
    if (u.resIdx >= 0) reserve[u.resIdx]--;
    final p = owner[to];
    final moved = mPromo(m) != 0 ? pawn : type[to];
    type[from] = moved;
    owner[from] = p;
    type[to] = u.capType;
    owner[to] = u.capOwner;
    if (moved == king && mCastle(m)) {
      final step = (to - from) ~/ 2;
      final rs = _rookFor(p, from, to);
      type[rs] = rook;
      owner[rs] = p;
      type[from + step] = empty;
      owner[from + step] = 0;
    }
    castle = u.castle;
    points[p] = u.points;
    kingSq[p] = u.kingSq;
    quiet = u.quiet;
    lastMover = u.lastMover;
    turn = u.turn;
    hash = u.hash;
  }

  /// Ходы игрока p, после которых его король не под шахом.
  List<int> legalMoves([int? player]) {
    final p = player ?? turn;
    if (out[p]) return const [];
    final pseudo = <int>[];
    pseudoMoves(p, pseudo);
    if (kingSq[p] < 0) return pseudo; // в анализе короля может не быть
    final res = <int>[];
    for (final m in pseudo) {
      make(m);
      if (!attacked(kingSq[p], attackersOf(p))) res.add(m);
      unmake();
    }
    return res;
  }

  bool hasLegalMove(int p) {
    if (out[p]) return false;
    final pseudo = <int>[];
    pseudoMoves(p, pseudo);
    if (kingSq[p] < 0) return pseudo.isNotEmpty;
    for (final m in pseudo) {
      make(m);
      final ok = !attacked(kingSq[p], attackersOf(p));
      unmake();
      if (ok) return true;
    }
    return false;
  }

  int nextAlive(int p) {
    for (var i = 1; i <= 4; i++) {
      final q = (p + i) % 4;
      if (!out[q]) return q;
    }
    return p;
  }

  int get aliveCount => out.where((o) => !o).length;

  /// Фигуры выбывшего игрока становятся серыми.
  void eliminate(int p) {
    out[p] = true;
    for (var s = 0; s < squares; s++) {
      if (type[s] != empty && owner[s] == p) owner[s] = deadOwner;
    }
    kingSq[p] = -1;
    castle &= ~(3 << (p * 2));
    rehash();
  }

  /// Король игрока p стоит в центре («Царь горы»).
  bool kingOnHill(int p) => variant == Variant4.koth && kingSq[p] >= 0 && centerSquares.contains(kingSq[p]);

  // ---------- код позиции (чтобы поделиться) ----------

  static const codePrefix = 'WC4POS:';
  static const _ownerLetters = 'rbygx';
  static const _typeLetters = '.PNBRQKW';

  /// Позиция одной строкой: «WC4POS:…».
  String toCode() {
    final b = StringBuffer();
    var run = 0;
    for (var s = 0; s < squares; s++) {
      if (!isValidSquare(s)) continue;
      if (type[s] == empty) {
        run++;
        continue;
      }
      if (run > 0) {
        b.write(run);
        run = 0;
      }
      b.write(_ownerLetters[owner[s]]);
      b.write(_typeLetters[type[s]]);
    }
    if (run > 0) b.write(run);
    final j = {
      'm': mode.index,
      'v': variant.index,
      't': turn,
      'o': [for (var p = 0; p < 4; p++) if (out[p]) p],
      'p': points.toList(),
      'c': castle,
      'b': b.toString(),
      if (reserve.any((x) => x > 0))
        'r': [
          for (var p = 0; p < 4; p++) [for (var t = pawn; t <= queen; t++) ...List.filled(reserve[p * 8 + t], _typeLetters[t])].join(),
        ],
    };
    return codePrefix + base64Url.encode(utf8.encode(jsonEncode(j))).replaceAll('=', '');
  }

  /// Разобрать код (можно с текстом вокруг). null — это не код позиции.
  static Pos? fromCode(String text) {
    final i = text.indexOf(codePrefix);
    if (i < 0) return null;
    var raw = text.substring(i + codePrefix.length);
    final end = RegExp(r'[^A-Za-z0-9_\-]').firstMatch(raw)?.start;
    if (end != null) raw = raw.substring(0, end);
    try {
      final j = jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(raw)))) as Map;
      final p = Pos(mode: Mode4.values[(j['m'] as num).toInt()], variant: Variant4.values[(j['v'] as num? ?? 0).toInt()]);
      final board = '${j['b']}';
      var s = 0;
      void skipInvalid() {
        while (s < squares && !isValidSquare(s)) {
          s++;
        }
      }

      var k = 0;
      while (k < board.length) {
        final ch = board[k];
        if (RegExp(r'[0-9]').hasMatch(ch)) {
          var n = 0;
          while (k < board.length && RegExp(r'[0-9]').hasMatch(board[k])) {
            n = n * 10 + int.parse(board[k]);
            k++;
          }
          for (var x = 0; x < n; x++) {
            skipInvalid();
            s++;
          }
          continue;
        }
        if (k + 1 >= board.length) return null;
        final o = _ownerLetters.indexOf(board[k]);
        final t = _typeLetters.indexOf(board[k + 1]);
        if (o < 0 || t <= 0) return null;
        skipInvalid();
        if (s >= squares) return null;
        p.type[s] = t;
        p.owner[s] = o;
        s++;
        k += 2;
      }
      p.turn = (j['t'] as num).toInt().clamp(0, 3);
      for (final o in (j['o'] as List? ?? const [])) {
        p.out[(o as num).toInt()] = true;
      }
      final pts = j['p'] as List? ?? const [];
      for (var x = 0; x < 4 && x < pts.length; x++) {
        p.points[x] = (pts[x] as num).toInt();
      }
      p.castle = (j['c'] as num? ?? 0).toInt();
      final res = j['r'] as List? ?? const [];
      for (var q = 0; q < 4 && q < res.length; q++) {
        for (final ch in '${res[q]}'.split('')) {
          final t = _typeLetters.indexOf(ch);
          if (t >= pawn && t <= queen) p.reserve[q * 8 + t]++;
        }
      }
      p.findKings();
      p.rehash();
      return p;
    } catch (_) {
      return null;
    }
  }

  /// Сумма материала (для оценки), в «пешках × 100».
  static const value = [0, 100, 300, 400, 500, 900, 0, 900];

  String moveName(int m) {
    final from = mFrom(m), to = mTo(m);
    if (from >= placeBase) {
      final letter = const ['', '', 'К', 'С', 'Л', 'Ф', 'Кр', 'Ф'][placeType(m)];
      return '$letter@${squareName(to)}';
    }
    final ty = type[from];
    if (mCastle(m)) return _isShortSide(owner[from], to) ? 'O-O' : 'O-O-O';
    final letter = const ['', '', 'К', 'С', 'Л', 'Ф', 'Кр', 'Ф'][ty];
    final cap = type[to] != empty ? '×' : '–';
    final promo = mPromo(m) == 0 ? '' : '=${const ['', '', 'К', 'С', 'Л', 'Ф', '', 'Ф'][mPromo(m)]}';
    return '$letter${squareName(from)}$cap${squareName(to)}$promo';
  }

  bool _isShortSide(int p, int kingTo) {
    // Короткая сторона — там, где между королём и ладьёй две клетки.
    final k = kingStart[p];
    final step = kingTo > k ? _lineStep[p] : -_lineStep[p];
    final rs = _rookFor(p, k, k + step);
    return (rs - k).abs() == 3 * _lineStep[p];
  }
}

/// Выбывание в записи партии: −1…−4 — сдались, −11…−14 — кончилось время.
int dropCode(int p, {required bool timeout}) => -(p + 1) - (timeout ? 10 : 0);
bool isDrop(int m) => m < 0;
int dropPlayer(int m) => (-m - 1) % 10;
bool dropTimeout(int m) => -m > 10;

/// Повторить запись партии с начала (для разбора и игры по сети).
Game4? replayGame(String startCode, List<int> moves) {
  final start = Pos.fromCode(startCode);
  if (start == null) return null;
  final g = Game4(start);
  for (final m in moves) {
    if (g.over) break;
    if (isDrop(m)) {
      g.drop(dropPlayer(m), timeout: dropTimeout(m));
      continue;
    }
    if (!g.pos.legalMoves().contains(m)) return null;
    g.play(m);
  }
  return g;
}

/// Первая линия «Шахмат 960»: слоны на разных цветах, король между ладьями.
List<int> shuffle960(int seed) {
  final r = Random(seed);
  final b = List<int>.filled(8, empty);
  b[r.nextInt(4) * 2] = bishop;
  b[r.nextInt(4) * 2 + 1] = bishop;
  List<int> free() => [for (var i = 0; i < 8; i++) if (b[i] == empty) i];
  var f = free();
  b[f[r.nextInt(f.length)]] = queen;
  f = free();
  b[f[r.nextInt(f.length)]] = knight;
  f = free();
  b[f[r.nextInt(f.length)]] = knight;
  f = free();
  b[f[0]] = rook;
  b[f[1]] = king;
  b[f[2]] = rook;
  return b;
}

/// Партия: очередь, выбывания, очки за мат, конец игры.
class Game4 {
  Game4(this.pos) : startCode = pos.toCode();
  factory Game4.start(Mode4 mode, {Variant4 variant = Variant4.classic, int? seed}) => Game4(Pos.start(mode, variant: variant, seed: seed));

  /// Начальная позиция (для записи партии и разбора).
  final String startCode;

  final Pos pos;
  final List<int> moves = [];
  final List<Pos> history = [];

  /// События для подписи («Мат синим!»).
  final List<String> log = [];
  bool over = false;

  /// Итог словами.
  String result = '';

  /// Победители (в FFA — у кого больше очков; в «2 на 2» — команда).
  List<int> winners = [];

  Mode4 get mode => pos.mode;
  int get turn => pos.turn;

  /// Сделать ход текущего игрока (ход должен быть из legalMoves()).
  final List<int> _logLen = [];

  void play(int m) {
    history.add(pos.copy());
    _logLen.add(log.length);
    final mover = pos.turn;
    pos.make(m);
    moves.add(m);
    pos.turn = pos.nextAlive(mover);
    _settle(mover);
  }

  /// Отменить последний ход.
  bool undo() {
    if (history.isEmpty) return false;
    final prev = history.removeLast();
    _restore(prev);
    moves.removeLast();
    final keep = _logLen.removeLast();
    if (log.length > keep) log.removeRange(keep, log.length);
    over = false;
    result = '';
    winners = [];
    return true;
  }

  void _restore(Pos p) {
    pos.mode = p.mode;
    pos.type.setAll(0, p.type);
    pos.owner.setAll(0, p.owner);
    pos.turn = p.turn;
    for (var i = 0; i < 4; i++) {
      pos.out[i] = p.out[i];
    }
    pos.points.setAll(0, p.points);
    pos.kingSq.setAll(0, p.kingSq);
    pos.reserve.setAll(0, p.reserve);
    pos.castle = p.castle;
    pos.quiet = p.quiet;
    pos.lastMover = p.lastMover;
    pos.hash = p.hash;
    pos.variant = p.variant;
  }

  /// Тот, кто ходит, не может ходить: мат или пат. Повторяем, пока кто-то может.
  void _settle(int lastMover) {
    if (pos.kingOnHill(lastMover)) {
      log.add('Король ${playerNamesGen[lastMover]} на вершине горы!');
      over = true;
      if (mode == Mode4.teams) {
        _finishTeams(teamOf(lastMover));
      } else {
        winners = [lastMover];
        result = 'Царь горы: побеждают ${playerNames[lastMover].toLowerCase()}';
      }
      return;
    }
    var guard = 0;
    while (!over && guard++ < 8) {
      final p = pos.turn;
      if (pos.hasLegalMove(p)) break;
      if (pos.inCheck(p)) {
        final checkers = pos.checkersOf(p);
        final by = (checkers >> lastMover) & 1 == 1 ? lastMover : [0, 1, 2, 3].firstWhere((q) => (checkers >> q) & 1 == 1, orElse: () => lastMover);
        if (mode == Mode4.teams) {
          log.add('Мат ${playerNamesGen[p]}!');
          _finishTeams(teamOf(by));
          return;
        }
        pos.points[by] += 20;
        log.add('Мат ${playerNamesGen[p]}! +20 ${playerNamesGen[by]}');
      } else {
        if (mode == Mode4.teams) {
          log.add('Пат ${playerNamesGen[p]} — ничья');
          over = true;
          result = 'Ничья: пат';
          winners = [];
          return;
        }
        pos.points[p] += 20;
        log.add('Пат ${playerNamesGen[p]}: +20 и выбывают');
      }
      pos.eliminate(p);
      if (pos.aliveCount <= 1) {
        _finishFfa();
        return;
      }
      pos.turn = pos.nextAlive(p);
    }
    if (pos.quiet >= 200) {
      if (mode == Mode4.teams) {
        over = true;
        result = 'Ничья: 50 кругов без взятий';
      } else {
        _finishFfa(reason: '50 кругов без взятий');
      }
    }
  }

  void _finishTeams(int winTeam) {
    over = true;
    winners = [for (var p = 0; p < 4; p++) if (teamOf(p) == winTeam) p];
    result = winTeam == 0 ? 'Победа: красные и жёлтые' : 'Победа: синие и зелёные';
  }

  /// Конец FFA: побеждает тот, у кого больше очков.
  void _finishFfa({String? reason}) {
    over = true;
    final best = pos.points.reduce((a, b) => a > b ? a : b);
    winners = [for (var p = 0; p < 4; p++) if (pos.points[p] == best) p];
    final names = winners.map((p) => playerNames[p]).join(' и ');
    result = '${reason != null ? '$reason. ' : ''}Больше всех очков: $names ($best)';
  }

  /// Игрок сдался или у него кончилось время.
  void drop(int p, {required bool timeout}) {
    if (over || pos.out[p]) return;
    history.add(pos.copy());
    _logLen.add(log.length);
    moves.add(dropCode(p, timeout: timeout)); // выбывание в записи партии
    log.add(timeout ? 'У ${playerNamesGen[p]} кончилось время' : '${playerNames[p]} сдались');
    if (mode == Mode4.teams) {
      _finishTeams(1 - teamOf(p));
      result = '$result (${timeout ? 'время' : 'сдались'} ${playerNamesGen[p]})';
      return;
    }
    final wasTurn = pos.turn == p;
    pos.eliminate(p);
    if (pos.aliveCount <= 1) {
      _finishFfa();
      return;
    }
    if (wasTurn) {
      pos.turn = pos.nextAlive(p);
      _settle(p);
    }
  }

  /// Закончить FFA досрочно (по очкам).
  void stopByPoints() {
    if (!over && mode == Mode4.ffa) _finishFfa(reason: 'Партия остановлена');
  }

  /// Порядок мест FFA (по очкам).
  List<int> ranking() {
    final order = [0, 1, 2, 3];
    order.sort((a, b) => pos.points[b].compareTo(pos.points[a]));
    return order;
  }
}
