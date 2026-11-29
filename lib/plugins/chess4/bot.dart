import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'rules.dart';

/// Бот для шахмат на четверых.
///
/// «2 на 2»: перебор с отсечениями — моя команда против чужой
/// (ходы чередуются: наши, их, наши, их).
/// FFA: «параноидальный» перебор — бот считает, что все трое играют против него,
/// но в оценке сильнее всего следит за лидером (кого выгоднее всего ослабить).
/// Ускорения: таблица уже посчитанных позиций, «ходы-убийцы», история удачных ходов.
/// Глубина — в ходах одного игрока: 4 — это полный круг.

class BotLevel {
  const BotLevel(this.name, this.maxDepth, this.timeMs, this.randomCp, {this.rating = 1200});
  final String name;
  final int maxDepth;
  final int timeMs;

  /// Насколько бот может «ошибиться» ради разнообразия (в сотых пешки).
  final int randomCp;

  /// Примерный рейтинг (для статистики).
  final int rating;
}

const botLevels = [
  BotLevel('Лёгкий', 2, 350, 150, rating: 800),
  BotLevel('Средний', 4, 1000, 20, rating: 1200),
  BotLevel('Сильный', 8, 2600, 0, rating: 1600),
  BotLevel('Мастер', 12, 5500, 0, rating: 2000),
];

/// Для подсказок и анализа.
const hintLevel = BotLevel('Подсказка', 10, 1800, 0);

class SearchResult {
  const SearchResult(this.move, this.score, this.depth, this.nodes);
  final int move; // 0 — ходов нет
  final int score; // с точки зрения того, за кого считали, в сотых пешки
  final int depth;
  final int nodes;

  bool get isMate => score.abs() > mateScore - 1000;

  /// Оценка словами: «+1.4», «выигрывает».
  String get scoreText {
    if (move == 0) return '';
    if (score > mateScore - 1000) return 'выигрывает';
    if (score < -(mateScore - 1000)) return 'проигрывает';
    if (score.abs() < 5) return '0.0';
    final v = score / 100;
    return '${v >= 0 ? '+' : ''}${v.toStringAsFixed(1)}';
  }
}

const mateScore = 100000;
const _inf = 1 << 30;
const _ttBits = 18;
const _ttSize = 1 << _ttBits;
const _exact = 0, _lower = 1, _upper = 2;

class Engine4 {
  Engine4(this.pos, this.me, this.level, {int? seed, this.exclude = const {}, this.only}) : _rng = Random(seed);

  final Pos pos;
  final int me;
  final BotLevel level;

  /// Не рассматривать эти ходы в корне (для 2-го и 3-го лучшего хода).
  final Set<int> exclude;

  /// Рассматривать в корне только этот ход (оценка сыгранного хода в разборе).
  final int? only;

  final Random _rng;
  final Stopwatch _sw = Stopwatch();
  int nodes = 0;
  bool _stop = false;
  int _rootBest = 0;

  final _ttKey = List<int>.filled(_ttSize, 0);
  final _ttData = List<int>.filled(_ttSize, 0);
  final _killers = List<int>.filled(128, 0);
  final _history = Int32List(squares * squares);

  bool _isMax(int p) => pos.mode == Mode4.teams ? teamOf(p) == teamOf(me) : p == me;

  /// Найти лучший ход игрока me.
  SearchResult run() {
    _sw.start();
    pos.turn = me;
    // В корне — все ходы (и любые выставления Crazyhouse), глубже — только выставления у королей.
    pos.placeNear = false;
    var root = _legal(me).where((m) => !exclude.contains(m)).toList();
    pos.placeNear = true;
    final only = this.only;
    if (only != null) root = root.where((m) => m == only).toList();
    if (root.isEmpty) return const SearchResult(0, 0, 0, 0);

    var best = root.first;
    var bestScore = -_inf;
    var reached = 0;
    for (var d = 1; d <= level.maxDepth; d++) {
      _rootBest = best;
      int score;
      int move;
      if (level.randomCp > 0) {
        // Слабый бот: честно оцениваем каждый ход и берём случайный из почти лучших.
        final scored = <(int, int)>[];
        for (final m in _ordered(root, 0, first: best)) {
          final v = _rootMove(m, d);
          if (_stop) break;
          scored.add((m, v));
        }
        if (_stop && scored.isEmpty) break;
        scored.sort((a, b) => b.$2.compareTo(a.$2));
        final top = scored.first.$2;
        final near = scored.where((e) => e.$2 >= top - level.randomCp).toList();
        final pick = near[_rng.nextInt(near.length)];
        move = pick.$1;
        score = pick.$2;
      } else {
        score = _searchRoot(root, d);
        move = _rootBest;
      }
      if (_stop && d > 1) break;
      best = move;
      bestScore = score;
      reached = d;
      if (score.abs() > mateScore - 1000) break; // нашли мат / победу
      if (root.length == 1 && only == null && d >= 3) break; // единственный ход — хватит оценки
      if (_sw.elapsedMilliseconds > level.timeMs * 0.45) break; // следующая глубина не успеет
    }
    return SearchResult(best, bestScore, reached, nodes);
  }

  int _rootMove(int m, int d) {
    pos.make(m);
    final win = _winningMove(me, m);
    if (win != null) {
      pos.unmake();
      return win;
    }
    pos.turn = pos.nextAlive(me);
    final v = _search(d - 1, -_inf, _inf, 1);
    pos.unmake();
    return v;
  }

  int _searchRoot(List<int> root, int depth) {
    var alpha = -_inf;
    const beta = _inf;
    var best = -_inf;
    for (final m in _ordered(root, 0, first: _rootBest)) {
      pos.make(m);
      var v = _winningMove(me, m);
      if (v == null) {
        pos.turn = pos.nextAlive(me);
        v = _search(depth - 1, alpha, beta, 1);
      }
      pos.unmake();
      if (_stop) return best;
      if (v > best) {
        best = v;
        _rootBest = m;
      }
      if (v > alpha) alpha = v;
    }
    return best;
  }

  /// «Царь горы»: ход королём в центр сразу решает партию (позиция уже после хода).
  int? _winningMove(int p, int m) {
    if (pos.variant != Variant4.koth) return null;
    final to = mTo(m);
    if (pos.type[to] != king || !centerSquares.contains(to)) return null;
    return _isMax(p) ? mateScore - 1 : -mateScore + 1;
  }

  List<int> _legal(int p) {
    final pseudo = <int>[];
    pos.pseudoMoves(p, pseudo);
    if (pos.kingSq[p] < 0) return pseudo;
    final res = <int>[];
    for (final m in pseudo) {
      pos.make(m);
      if (!pos.attacked(pos.kingSq[p], pos.attackersOf(p))) res.add(m);
      pos.unmake();
    }
    return res;
  }

  /// Индекс в таблице истории (выставления Crazyhouse — по клетке).
  static int _hIdx(int m) => isPlace(m) ? mTo(m) * squares + mTo(m) : mFrom(m) * squares + mTo(m);

  int _moveScore(int m, int ply, int ttMove) {
    if (m == ttMove) return 1 << 28;
    final victim = pos.type[mTo(m)];
    if (isPlace(m)) {
      if (ply < 64 && (_killers[ply * 2] == m || _killers[ply * 2 + 1] == m)) return 1 << 22;
      return min(_history[_hIdx(m)] + 1000, (1 << 21) - 1);
    }
    final attacker = pos.type[mFrom(m)];
    if (victim != empty || mPromo(m) != 0) {
      var s = 1 << 24;
      if (victim != empty) s += 10 * Pos.value[victim] - Pos.value[attacker] ~/ 10;
      if (mPromo(m) != 0) s += 800 + Pos.value[mPromo(m)] ~/ 10;
      return s;
    }
    if (ply < 64 && (_killers[ply * 2] == m || _killers[ply * 2 + 1] == m)) return 1 << 22;
    if (pos.variant == Variant4.koth && attacker == king) {
      // Король идёт к центру — смотрим раньше.
      final to = mTo(m);
      return (1 << 21) - ((2 * rowOf(to) - 13).abs() + (2 * colOf(to) - 13).abs());
    }
    return min(_history[_hIdx(m)], (1 << 21) - 1);
  }

  List<int> _ordered(List<int> moves, int ply, {int first = 0}) {
    final scored = [for (final m in moves) (m, _moveScore(m, ply, first))];
    scored.sort((a, b) => b.$2.compareTo(a.$2));
    return [for (final e in scored) e.$1];
  }

  bool _timeUp() {
    if ((nodes & 1023) == 0 && _sw.elapsedMilliseconds > level.timeMs) _stop = true;
    return _stop;
  }

  int _search(int depth, int alpha, int beta, int ply) {
    nodes++;
    if (_timeUp()) return 0;
    final p = pos.turn;
    if (depth <= 0) return _quiesce(alpha, beta, ply, 0);

    // Таблица уже посчитанных позиций.
    final key = pos.hash ^ zobrist.turn[p];
    final idx = key & (_ttSize - 1);
    var ttMove = 0;
    if (_ttKey[idx] == key) {
      final d = _ttData[idx];
      ttMove = d & 0x1FFFFF;
      final ttDepth = (d >> 21) & 0xFF;
      final flag = (d >> 29) & 3;
      final score = ((d >> 31) & 0x3FFFFF) - (1 << 21);
      if (ttDepth >= depth) {
        if (flag == _exact) return score;
        if (flag == _lower && score >= beta) return score;
        if (flag == _upper && score <= alpha) return score;
      }
    }

    final alphaOrig = alpha, betaOrig = beta;
    final pseudo = <int>[];
    pos.pseudoMoves(p, pseudo);
    final maxNode = _isMax(p);
    var best = maxNode ? -_inf : _inf;
    var bestMove = 0;
    var any = false;
    final noKing = pos.kingSq[p] < 0;
    for (final m in _ordered(pseudo, ply, first: ttMove)) {
      pos.make(m);
      if (!noKing && pos.attacked(pos.kingSq[p], pos.attackersOf(p))) {
        pos.unmake();
        continue;
      }
      any = true;
      var v = _winningMove(p, m);
      if (v == null) {
        pos.turn = pos.nextAlive(p);
        v = _search(depth - 1, alpha, beta, ply + 1);
      } else {
        v = v > 0 ? v - ply : v + ply;
      }
      pos.unmake();
      if (_stop) return 0;
      if (maxNode ? v > best : v < best) {
        best = v;
        bestMove = m;
      }
      if (maxNode) {
        if (v > alpha) alpha = v;
      } else {
        if (v < beta) beta = v;
      }
      if (alpha >= beta) {
        // Отсечение: тихий ход запоминаем как «убийцу».
        if (pos.type[mTo(m)] == empty && ply < 64) {
          if (_killers[ply * 2] != m) {
            _killers[ply * 2 + 1] = _killers[ply * 2];
            _killers[ply * 2] = m;
          }
          final h = _hIdx(m);
          _history[h] = min(_history[h] + depth * depth, 1 << 20);
        }
        break;
      }
    }
    if (!any) return _terminal(p, ply);

    final flag = best <= alphaOrig ? _upper : (best >= betaOrig ? _lower : _exact);
    final clamped = best.clamp(-(1 << 21) + 1, (1 << 21) - 1);
    _ttKey[idx] = key;
    _ttData[idx] = (bestMove & 0x1FFFFF) | (min(depth, 255) << 21) | (flag << 29) | ((clamped + (1 << 21)) << 31);
    return best;
  }

  int _quiesce(int alpha, int beta, int ply, int qd) {
    nodes++;
    if (_timeUp()) return 0;
    final stand = _eval();
    if (qd >= 3) return stand;
    final p = pos.turn;
    final maxNode = _isMax(p);
    if (maxNode) {
      if (stand >= beta) return stand;
      if (stand > alpha) alpha = stand;
    } else {
      if (stand <= alpha) return stand;
      if (stand < beta) beta = stand;
    }
    final caps = <int>[];
    pos.pseudoMoves(p, caps, capturesOnly: true);
    var best = stand;
    final noKing = pos.kingSq[p] < 0;
    for (final m in _ordered(caps, ply)) {
      pos.make(m);
      if (!noKing && pos.attacked(pos.kingSq[p], pos.attackersOf(p))) {
        pos.unmake();
        continue;
      }
      pos.turn = pos.nextAlive(p);
      final v = _quiesce(alpha, beta, ply + 1, qd + 1);
      pos.unmake();
      if (_stop) return 0;
      if (maxNode) {
        if (v > best) best = v;
        if (v > alpha) alpha = v;
      } else {
        if (v < best) best = v;
        if (v < beta) beta = v;
      }
      if (alpha >= beta) break;
    }
    return best;
  }

  /// У игрока p нет ходов.
  int _terminal(int p, int ply) {
    final check = pos.inCheck(p);
    if (pos.mode == Mode4.teams) {
      if (!check) return 0; // пат — ничья
      return _isMax(p) ? -mateScore + ply : mateScore - ply;
    }
    if (p == me) return check ? -mateScore + ply : _eval() - 300;
    // Сопернику мат или пат — нам это скорее выгодно (минус противник).
    return _eval() + (check ? 700 : 150);
  }

  /// Оценка позиции с точки зрения me.
  int _eval() {
    final side = List<int>.filled(4, 0);
    final promo = pos.promoRank;
    final koth = pos.variant == Variant4.koth;
    for (var s = 0; s < squares; s++) {
      final t = pos.type[s];
      if (t == empty) continue;
      final o = pos.owner[s];
      if (o >= 4) continue;
      var v = Pos.value[t];
      final r = rowOf(s), c = colOf(s);
      final center = 13 - ((2 * r - 13).abs() + (2 * c - 13).abs()) ~/ 2;
      switch (t) {
        case pawn:
          final rank = rankFor(o, s);
          v += rank * 6 + (rank >= promo - 2 ? 40 : 0);
        case knight:
          v += center * 3;
        case bishop:
        case queen:
        case queen1:
          v += center;
        case king:
          if (koth) {
            // В «Царе горы» король стремится в центр.
            v += center * center * 4;
          } else {
            // Король прячется у себя: за выход вперёд — штраф.
            v -= max(0, rankFor(o, s) - 1) * 12;
          }
      }
      side[o] += v;
    }
    if (pos.mode == Mode4.ffa) {
      for (var p = 0; p < 4; p++) {
        side[p] += pos.points[p] * 35;
      }
    }
    if (pos.variant == Variant4.crazy) {
      // Фигура в запасе почти так же ценна, как на доске (её можно выставить куда угодно).
      for (var p = 0; p < 4; p++) {
        for (var t = pawn; t <= queen; t++) {
          side[p] += pos.reserve[p * 8 + t] * Pos.value[t] * 4 ~/ 5;
        }
      }
    }
    if (pos.mode == Mode4.teams) {
      final mine = teamOf(me);
      var s = 0;
      for (var p = 0; p < 4; p++) {
        s += teamOf(p) == mine ? side[p] : -side[p];
      }
      return s;
    }
    if (pos.out[me]) return -mateScore ~/ 2;
    var sum = 0, n = 0, top = -_inf;
    for (var p = 0; p < 4; p++) {
      if (p == me || pos.out[p]) continue;
      sum += side[p];
      n++;
      if (side[p] > top) top = side[p];
    }
    if (n == 0) return side[me];
    // Половина — против среднего соперника, половина — против лидера.
    return side[me] - (sum ~/ n + top) ~/ 2;
  }
}

/// Найти лучший ход игрока [player] в отдельном потоке (чтобы экран не зависал).
Future<SearchResult> bestMove(Pos pos, int player, BotLevel level) {
  final copy = pos.copy()..turn = player;
  return Isolate.run(() => Engine4(copy, player, level).run());
}

/// Несколько лучших ходов (для анализа): каждый следующий — без уже найденных.
Future<List<SearchResult>> bestMoves(Pos pos, int player, BotLevel level, {int count = 3}) {
  final copy = pos.copy()..turn = player;
  return Isolate.run(() => bestMovesSync(copy, player, level, count: count));
}

List<SearchResult> bestMovesSync(Pos pos, int player, BotLevel level, {int count = 3}) {
  final res = <SearchResult>[];
  final ex = <int>{};
  for (var i = 0; i < count; i++) {
    final share = i == 0 ? 0.5 : 0.25;
    final lv = BotLevel(level.name, level.maxDepth, max(150, (level.timeMs * share).round()), 0);
    final r = Engine4(pos.copy()..turn = player, player, lv, exclude: ex).run();
    if (r.move == 0) break;
    res.add(r);
    ex.add(r.move);
  }
  return res;
}

/// Разбор хода: лучший ход и оценка сыгранного (с точки зрения того, кто ходил).
typedef MoveJudgement = ({SearchResult best, int playedScore});

Future<MoveJudgement> judgeMove(Pos pos, int player, int played, BotLevel level) {
  final copy = pos.copy()..turn = player;
  return Isolate.run(() => judgeMoveSync(copy, player, played, level));
}

MoveJudgement judgeMoveSync(Pos pos, int player, int played, BotLevel level) {
  final best = Engine4(pos.copy()..turn = player, player, level).run();
  if (best.move == played) return (best: best, playedScore: best.score);
  // Сыгранный ход считаем на ту же глубину, что и лучший, — чтобы сравнение было честным.
  final same = BotLevel(level.name, max(1, best.depth), level.timeMs * 2, 0);
  final mine = Engine4(pos.copy()..turn = player, player, same, only: played).run();
  return (best: best, playedScore: mine.move == 0 ? best.score : mine.score);
}

/// То же без отдельного потока (для тестов).
SearchResult bestMoveSync(Pos pos, int player, BotLevel level, {int? seed}) {
  final copy = pos.copy()..turn = player;
  return Engine4(copy, player, level, seed: seed).run();
}
