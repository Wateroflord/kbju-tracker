import 'dart:isolate';
import 'dart:math';

import 'rules.dart';

/// Бот для шахмат на четверых.
///
/// «2 на 2»: обычный перебор с отсечениями — моя команда против чужой
/// (ходы чередуются: наши, их, наши, их).
/// FFA: «параноидальный» перебор — бот считает, что все трое играют против него.
/// Глубина считается в полуходах одного игрока: 4 — это полный круг.

class BotLevel {
  const BotLevel(this.name, this.maxDepth, this.timeMs, this.randomCp);
  final String name;
  final int maxDepth;
  final int timeMs;

  /// Насколько бот может «ошибиться» ради разнообразия (в сотых пешки).
  final int randomCp;
}

const botLevels = [
  BotLevel('Лёгкий', 2, 350, 150),
  BotLevel('Средний', 4, 1000, 20),
  BotLevel('Сильный', 8, 2600, 0),
];

/// Для подсказок и анализа.
const hintLevel = BotLevel('Подсказка', 8, 1800, 0);

class SearchResult {
  const SearchResult(this.move, this.score, this.depth, this.nodes);
  final int move; // 0 — ходов нет
  final int score; // с точки зрения того, за кого считали, в сотых пешки
  final int depth;
  final int nodes;

  bool get isMate => score.abs() > mateScore - 1000;

  /// Оценка словами: «+1.4», «мат через 2 круга».
  String get scoreText {
    if (move == 0) return '';
    if (score > mateScore - 1000) return 'ставит мат';
    if (score < -(mateScore - 1000)) return 'получает мат';
    if (score.abs() < 5) return '0.0';
    final v = score / 100;
    return '${v >= 0 ? '+' : ''}${v.toStringAsFixed(1)}';
  }
}

const mateScore = 100000;
const _inf = 1 << 30;

class Engine4 {
  Engine4(this.pos, this.me, this.level, {int? seed}) : _rng = Random(seed);

  final Pos pos;
  final int me;
  final BotLevel level;
  final Random _rng;
  final Stopwatch _sw = Stopwatch();
  int nodes = 0;
  bool _stop = false;
  int _rootBest = 0;

  bool _isMax(int p) => pos.mode == Mode4.teams ? teamOf(p) == teamOf(me) : p == me;

  /// Найти лучший ход игрока me (pos.turn должен быть me).
  SearchResult run() {
    _sw.start();
    pos.turn = me;
    final root = _legal(me);
    if (root.isEmpty) return const SearchResult(0, 0, 0, 0);
    if (root.length == 1) return SearchResult(root.first, _eval(), 0, 1);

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
        for (final m in _ordered(root, me, first: best)) {
          pos.make(m);
          pos.turn = pos.nextAlive(me);
          final v = _search(d - 1, -_inf, _inf, 1);
          pos.unmake();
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
        score = _search(d, -_inf, _inf, 0);
        move = _rootBest;
      }
      if (_stop && d > 1) break;
      best = move;
      bestScore = score;
      reached = d;
      if (score.abs() > mateScore - 1000) break; // нашли мат
      if (_sw.elapsedMilliseconds > level.timeMs * 0.45) break; // следующая глубина не успеет
    }
    return SearchResult(best, bestScore, reached, nodes);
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

  int _moveScore(int m) {
    final victim = pos.type[mTo(m)];
    final attacker = pos.type[mFrom(m)];
    var s = 0;
    if (victim != empty) s += 10 * Pos.value[victim] - Pos.value[attacker] ~/ 10 + 1000;
    if (mPromo(m) != 0) s += 800 + Pos.value[mPromo(m)] ~/ 10;
    return s;
  }

  List<int> _ordered(List<int> moves, int p, {int first = 0}) {
    final scored = [for (final m in moves) (m, m == first ? 1 << 20 : _moveScore(m))];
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

    final pseudo = <int>[];
    pos.pseudoMoves(p, pseudo);
    final maxNode = _isMax(p);
    var best = maxNode ? -_inf : _inf;
    var any = false;
    final noKing = pos.kingSq[p] < 0;
    for (final m in _ordered(pseudo, p, first: ply == 0 ? _rootBest : 0)) {
      pos.make(m);
      if (!noKing && pos.attacked(pos.kingSq[p], pos.attackersOf(p))) {
        pos.unmake();
        continue;
      }
      any = true;
      pos.turn = pos.nextAlive(p);
      final v = _search(depth - 1, alpha, beta, ply + 1);
      pos.unmake();
      if (_stop) return 0;
      if (maxNode) {
        if (v > best) {
          best = v;
          if (ply == 0) _rootBest = m;
        }
        if (v > alpha) alpha = v;
      } else {
        if (v < best) best = v;
        if (v < beta) beta = v;
      }
      if (alpha >= beta) break;
    }
    if (!any) return _terminal(p, ply);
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
    for (final m in _ordered(caps, p)) {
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
          // Король прячется у себя: за выход вперёд — штраф.
          v -= max(0, rankFor(o, s) - 1) * 12;
      }
      side[o] += v;
    }
    if (pos.mode == Mode4.ffa) {
      for (var p = 0; p < 4; p++) {
        side[p] += pos.points[p] * 35;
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
    var others = 0, n = 0;
    for (var p = 0; p < 4; p++) {
      if (p == me || pos.out[p]) continue;
      others += side[p];
      n++;
    }
    return side[me] - (n == 0 ? 0 : others ~/ n);
  }
}

/// Найти лучший ход игрока [player] в отдельном потоке (чтобы экран не зависал).
Future<SearchResult> bestMove(Pos pos, int player, BotLevel level) {
  final copy = pos.copy()..turn = player;
  return Isolate.run(() => Engine4(copy, player, level).run());
}

/// То же без отдельного потока (для тестов).
SearchResult bestMoveSync(Pos pos, int player, BotLevel level, {int? seed}) {
  final copy = pos.copy()..turn = player;
  return Engine4(copy, player, level, seed: seed).run();
}
