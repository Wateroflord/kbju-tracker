import 'dart:isolate';

import 'package:flutter/material.dart';

import '../common/ui.dart';
import 'achievements4.dart';
import 'board4.dart';
import 'bot.dart';
import 'puzzles4_data.dart';
import 'rules.dart';
import 'store4.dart';

export 'puzzles4_data.dart' show Puzzle4, PuzzleKind4, puzzles4;

const puzzleKindNames = {
  PuzzleKind4.mate1: 'Мат в 1 ход',
  PuzzleKind4.mate1Teams: 'Мат в 1 · 2 на 2',
  PuzzleKind4.doubleMate: 'Двойной мат',
  PuzzleKind4.team2: 'Мат в 2 командой',
  PuzzleKind4.winPiece: 'Выиграй фигуру',
  PuzzleKind4.fork: 'Вилка',
  PuzzleKind4.defense: 'Найди защиту',
};

const puzzleKindAbout = {
  PuzzleKind4.mate1: 'Каждый сам за себя. Красные ходят и ставят мат синим.',
  PuzzleKind4.mate1Teams: '2 на 2. Красные ходят и ставят мат синим — победа команды.',
  PuzzleKind4.doubleMate: 'Каждый сам за себя. Один ход — мат сразу синим и жёлтым (+40 очков).',
  PuzzleKind4.team2: '2 на 2. Красные готовят, синие защищаются, жёлтые ставят мат зелёным.',
  PuzzleKind4.winPiece: 'Красные ходят. Забери ценную фигуру так, чтобы твою фигуру потом никто не смог взять. Осторожно: есть ловушки.',
  PuzzleKind4.fork: 'Красные ходят. Найди ход, который нападает сразу на две фигуры (или на короля и фигуру) одного соперника.',
  PuzzleKind4.defense: 'Остались красные и зелёные. Зелёные грозят матом — найди ход, после которого мата нет.',
};

/// Сколько соперников получают мат сразу после хода [m] того, кто ходит
/// (в «2 на 2» — 1, если команда сразу выиграла).
int matesAfter(Pos pos, int m) {
  final g = Game4(pos.copy());
  final mover = g.turn;
  g.play(m);
  if (g.mode == Mode4.teams) return g.over && g.winners.contains(mover) ? 1 : 0;
  return g.log.where((l) => l.startsWith('Мат')).length;
}

/// «Мат в 2 командой»: после хода красных [m1] на любой ответ синих у жёлтых есть мат зелёным.
bool team2Works(Pos pos, int m1) {
  final g = Game4(pos.copy());
  g.play(m1);
  if (g.over) return false;
  if (g.turn != blue) return false;
  final replies = g.pos.legalMoves();
  if (replies.isEmpty) return false;
  for (final b in replies) {
    final h = Game4(g.pos.copy());
    h.play(b);
    if (h.over || h.turn != yellow) return false;
    if (!h.pos.legalMoves().any((y) => matesAfter(h.pos, y) > 0)) return false;
  }
  return true;
}

/// «Выиграй фигуру»: взятие фигуры от 3 очков, после которого взявшую фигуру никто не бьёт.
bool winsPiece(Pos pos, int m) {
  if (isPlace(m) || isDrop(m) || mPromo(m) != 0) return false;
  final to = mTo(m);
  final vt = pos.type[to], vo = pos.owner[to];
  if (vt == empty || vt == king || vo == deadOwner || capturePoints[vt] < 3) return false;
  final p = pos.owner[mFrom(m)];
  final q = pos.copy()..make(m);
  return !q.attacked(to, q.attackersOf(p));
}

/// «Вилка»: тихий ход на безопасную клетку, откуда фигура бьёт две ценные фигуры
/// (или короля и фигуру) одного соперника, и хотя бы одну из них тот не спасёт.
bool forkGood(Pos pos, int m) {
  if (isPlace(m) || isDrop(m) || mPromo(m) != 0 || pos.type[mTo(m)] != empty) return false;
  final p = pos.owner[mFrom(m)];
  final q = pos.copy()..make(m);
  final t = mTo(m);
  if (q.attacked(t, q.attackersOf(p))) return false;
  final mine = q.type[t];
  final by = <int, List<int>>{};
  for (final x in q.attacksFrom(t)) {
    final o = q.owner[x];
    if (q.type[x] == empty || o >= 4 || !q.enemies(p, o) || q.out[o]) continue;
    if (q.type[x] != king && Pos.value[q.type[x]] < 300) continue;
    (by[o] ??= []).add(x);
  }
  for (final e in by.entries) {
    final xs = e.value;
    if (xs.length < 2) continue;
    final nonKing = [for (final x in xs) if (q.type[x] != king) x];
    if (nonKing.isEmpty) continue;
    if (nonKing.every((x) => Pos.value[q.type[x]] > Pos.value[mine] || !q.attacked(x, 1 << e.key))) return true;
  }
  return false;
}

/// «Найди защиту»: после хода красных у следующего (зелёных) нет хода, который ставит мат.
bool defends(Pos pos, int m) {
  final g = Game4(pos.copy());
  g.play(m);
  if (g.over) return false;
  for (final gm in g.pos.legalMoves()) {
    final h = Game4(g.pos.copy());
    h.play(gm);
    if (h.log.any((l) => l.startsWith('Мат'))) return false;
  }
  return true;
}

/// Проверка хода решающего (кроме второго хода «мата в 2»).
bool puzzleMoveOk(Puzzle4 pz, Pos pos, int m) => switch (pz.kind) {
      PuzzleKind4.mate1 || PuzzleKind4.mate1Teams => matesAfter(pos, m) >= 1,
      PuzzleKind4.doubleMate => matesAfter(pos, m) >= 2,
      PuzzleKind4.team2 => m == pz.solution || team2Works(pos, m),
      PuzzleKind4.winPiece => winsPiece(pos, m),
      PuzzleKind4.fork => forkGood(pos, m),
      PuzzleKind4.defense => defends(pos, m),
    };

/// Задача дня — своя на каждый день (у всех одинаковая).
int dailyIndex(DateTime d) {
  final days = DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(2026, 1, 1)).inDays;
  return (days * 37 % puzzles4.length + puzzles4.length) % puzzles4.length;
}

String daysWord(int n) {
  final m10 = n % 10, m100 = n % 100;
  if (m10 == 1 && m100 != 11) return 'день';
  if (m10 >= 2 && m10 <= 4 && (m100 < 12 || m100 > 14)) return 'дня';
  return 'дней';
}

// ---------------- Список задач ----------------

class Puzzles4Screen extends StatefulWidget {
  const Puzzles4Screen({super.key});

  @override
  State<Puzzles4Screen> createState() => _Puzzles4ScreenState();
}

class _Puzzles4ScreenState extends State<Puzzles4Screen> {
  Set<String> solved = {};
  Set<String> daily = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = await Chess4Store.solved();
    final d = await Chess4Store.dailyDays();
    if (mounted) {
      setState(() {
        solved = s;
        daily = d;
      });
    }
  }

  Future<void> _open(int index, {bool isDaily = false}) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => Puzzle4Screen(index: index, daily: isDaily)));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final total = puzzles4.length;
    final done = puzzles4.where((p) => solved.contains(p.id)).length;
    final today = dayKey4(DateTime.now());
    final streak = Chess4Store.streakOf(daily, today);
    final dailyDone = daily.contains(today);
    final di = dailyIndex(DateTime.now());
    return Scaffold(
      appBar: AppBar(title: const Text('Задачи на четверых')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        WCard(
          borderColor: dailyDone ? W.good : W.accent,
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            Text(dailyDone ? '✅' : '📅', style: const TextStyle(fontSize: 28)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Задача дня', style: W.h2),
                Text(
                  '${puzzleKindNames[puzzles4[di].kind]} · серия: $streak ${daysWord(streak)}${dailyDone ? ' · решена' : ' · +5 в Winter Arc'}',
                  style: W.small,
                ),
              ]),
            ),
            FilledButton(onPressed: () => _open(di, isDaily: true), child: Text(dailyDone ? 'Ещё раз' : 'Решать')),
          ]),
        ),
        const SizedBox(height: 10),
        WCard(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Решено $done из $total', style: W.h2),
            const SizedBox(height: 6),
            LinearProgressIndicator(value: total == 0 ? 0 : done / total),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: () {
                final i = puzzles4.indexWhere((p) => !solved.contains(p.id));
                _open(i < 0 ? 0 : i);
              },
              icon: const Icon(Icons.play_arrow),
              label: Text(done == total ? 'Решать заново' : 'Следующая нерешённая'),
            ),
          ]),
        ),
        for (final kind in PuzzleKind4.values) ...[
          const SizedBox(height: 14),
          Text(puzzleKindNames[kind]!, style: W.h2),
          Text(puzzleKindAbout[kind]!, style: W.small),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final (i, p) in puzzles4.indexed)
              if (p.kind == kind)
                InkWell(
                  onTap: () => _open(i),
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    width: 44,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: solved.contains(p.id) ? W.good.withValues(alpha: 0.18) : W.surface,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: solved.contains(p.id) ? W.good : W.border),
                    ),
                    child: solved.contains(p.id) ? const Icon(Icons.check, size: 18, color: W.good) : Text('${puzzles4.where((q) => q.kind == kind).toList().indexOf(p) + 1}', style: W.body),
                  ),
                ),
          ]),
        ],
      ]),
    );
  }
}

// ---------------- Одна задача ----------------

class Puzzle4Screen extends StatefulWidget {
  const Puzzle4Screen({super.key, required this.index, this.daily = false});
  final int index;
  final bool daily;

  @override
  State<Puzzle4Screen> createState() => _Puzzle4ScreenState();
}

class _Puzzle4ScreenState extends State<Puzzle4Screen> {
  late int index;
  late bool daily;
  late Game4 game;
  int? selected;
  Set<int> targets = {};
  List<int> legal = [];
  String message = '';
  Color? messageColor;
  bool solved = false, checking = false, hintShown = false, showSolution = false;
  int? lastFrom, lastTo;
  int _gen = 0;

  /// Мат жёлтых после того ответа синих, который случился на доске.
  int _solution2 = 0;

  Puzzle4 get puzzle => puzzles4[index];

  @override
  void initState() {
    super.initState();
    index = widget.index;
    daily = widget.daily;
    Look4.load();
    _reset();
  }

  @override
  void dispose() {
    _gen++;
    super.dispose();
  }

  void _reset() {
    _gen++;
    game = Game4(Pos.fromCode(puzzle.code)!);
    selected = null;
    targets = {};
    legal = game.pos.legalMoves();
    message = puzzleKindAbout[puzzle.kind]!;
    messageColor = null;
    solved = false;
    checking = false;
    hintShown = false;
    showSolution = false;
    lastFrom = lastTo = null;
    _solution2 = 0;
  }

  void _open(int i) {
    setState(() {
      index = i % puzzles4.length;
      daily = false;
      _reset();
    });
  }

  /// Какой ход сейчас ждём от решающего: первый (красные) или второй (жёлтые).
  bool get _second => puzzle.kind == PuzzleKind4.team2 && game.moves.length == 2;

  int get _expected => _second ? _solution2 : puzzle.solution;

  Future<void> _tap(int s) async {
    if (solved || checking) return;
    final p = game.turn;
    if (p != red && p != yellow) return;
    if (selected != null && targets.contains(s)) {
      final options = legal.where((m) => mFrom(m) == selected && mTo(m) == s).toList();
      var m = options.first;
      if (options.length > 1) m = options.firstWhere((x) => mPromo(x) == queen, orElse: () => options.first);
      await _try(m);
      return;
    }
    if (game.pos.type[s] != empty && game.pos.owner[s] == p && selected != s) {
      setState(() {
        selected = s;
        targets = {for (final m in legal) if (mFrom(m) == s) mTo(m)};
      });
    } else {
      setState(() {
        selected = null;
        targets = {};
      });
    }
  }

  void _show(int m) {
    Sound4.forMove(game.pos, m);
    lastFrom = mFrom(m);
    lastTo = mTo(m);
    game.play(m);
    legal = game.pos.legalMoves();
  }

  Future<void> _try(int m) async {
    final gen = _gen;
    setState(() {
      checking = true;
      selected = null;
      targets = {};
    });
    final pos = game.pos.copy();
    final pz = puzzle;
    bool ok;
    if (_second) {
      ok = matesAfter(pos, m) > 0;
    } else if (pz.kind == PuzzleKind4.team2 || pz.kind == PuzzleKind4.defense) {
      ok = m == pz.solution || await Isolate.run(() => puzzleMoveOk(pz, pos, m));
    } else {
      ok = puzzleMoveOk(pz, pos, m);
    }
    if (!mounted || gen != _gen) return;
    if (!ok) {
      setState(() {
        checking = false;
        message = 'Не то — ${game.pos.moveName(m)} не решает. Попробуй ещё.';
        messageColor = W.bad;
      });
      return;
    }
    _show(m);
    if (pz.kind == PuzzleKind4.team2 && game.moves.length == 1) {
      // Синие защищаются как могут.
      setState(() {
        message = 'Верно! Синие отвечают…';
        messageColor = W.good;
      });
      final r = await bestMove(game.pos, blue, botLevels[1]);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (!mounted || gen != _gen) return;
      final reply = r.move != 0 && legal.contains(r.move) ? r.move : (legal.contains(pz.reply) ? pz.reply : legal.first);
      final name = game.pos.moveName(reply);
      _show(reply);
      _solution2 = legal.firstWhere((y) => matesAfter(game.pos, y) > 0, orElse: () => 0);
      setState(() {
        checking = false;
        message = 'Синие: $name. Теперь жёлтые — мат зелёным!';
        messageColor = W.text;
      });
      return;
    }
    if (pz.kind == PuzzleKind4.defense && !game.over) {
      // Зелёные ищут мат — и не находят.
      setState(() => message = 'Хорошо! Что ответят зелёные?');
      final r = await bestMove(game.pos, game.turn, botLevels[1]);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (!mounted || gen != _gen) return;
      if (r.move != 0 && legal.contains(r.move)) _show(r.move);
    }
    await _solvedNow();
  }

  Future<void> _solvedNow() async {
    final pz = puzzle;
    await Chess4Store.markSolved(pz.id);
    var streak = 0;
    if (daily) streak = await Chess4Store.markDaily(dayKey4(DateTime.now()));
    final solvedAll = await Chess4Store.solved();
    if (!mounted) return;
    Sound4.end();
    setState(() {
      checking = false;
      solved = true;
      message = switch (pz.kind) {
        PuzzleKind4.doubleMate => 'Двойной мат! Задача решена 🎉',
        PuzzleKind4.winPiece => 'Фигура твоя, и забрать её обратно никто не может 🎉',
        PuzzleKind4.fork => 'Вилка! Одну из фигур соперник потеряет 🎉',
        PuzzleKind4.defense => 'Мата нет — ты защитился 🎉',
        _ => 'Мат! Задача решена 🎉',
      };
      if (daily) message += '\nЗадача дня решена: серия $streak ${daysWord(streak)}, +5 в Winter Arc';
      messageColor = W.good;
    });
    final n = puzzles4.where((p) => solvedAll.contains(p.id)).length;
    await unlockAch(context, [
      if (n >= 10) 'puzzles10',
      if (n >= 50) 'puzzles50',
      if (n >= puzzles4.length) 'puzzles_all',
      if (streak >= 7) 'daily7',
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final kindList = [for (final p in puzzles4) if (p.kind == puzzle.kind) p];
    final number = kindList.indexOf(puzzle) + 1;
    final exp = _expected;
    final arrows = <Arrow4>[
      if (showSolution && !solved && exp != 0) Arrow4(mFrom(exp), mTo(exp), const Color(0xFF2ECC71)),
    ];
    final board = Board4(
      pos: game.pos,
      bottom: red,
      selected: hintShown && selected == null && !solved && exp != 0 ? mFrom(exp) : selected,
      targets: targets,
      lastFrom: lastFrom,
      lastTo: lastTo,
      arrows: arrows,
      onTap: _tap,
    );
    final info = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          daily ? 'Задача дня · ${puzzleKindNames[puzzle.kind]}' : '${puzzleKindNames[puzzle.kind]} · №$number из ${kindList.length}',
          style: W.h2,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 4),
        Text(message, style: W.body.copyWith(color: messageColor, fontWeight: messageColor == null ? null : FontWeight.w700), textAlign: TextAlign.center),
        if (checking) const Padding(padding: EdgeInsets.only(top: 6), child: Center(child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)))),
        const SizedBox(height: 8),
        Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 6, children: [
          if (!solved) ...[
            OutlinedButton.icon(
              onPressed: hintShown ? null : () => setState(() => hintShown = true),
              icon: const Icon(Icons.lightbulb_outline, size: 18),
              label: const Text('Подсказка'),
            ),
            OutlinedButton.icon(
              onPressed: () => setState(() {
                showSolution = true;
                message = 'Решение: ${game.pos.moveName(exp)}';
                messageColor = W.warn;
              }),
              icon: const Icon(Icons.visibility_outlined, size: 18),
              label: const Text('Решение'),
            ),
          ],
          OutlinedButton.icon(onPressed: () => setState(_reset), icon: const Icon(Icons.refresh, size: 18), label: const Text('Сначала')),
          FilledButton.icon(onPressed: () => _open(index + 1), icon: const Icon(Icons.navigate_next), label: const Text('Следующая')),
        ]),
        if (hintShown && !solved)
          const Padding(padding: EdgeInsets.only(top: 6), child: Text('Подсказка: фигура, которая ходит, подсвечена.', style: W.small, textAlign: TextAlign.center)),
      ],
    );
    return Scaffold(
      appBar: AppBar(title: Text(daily ? 'Задача дня' : puzzleKindNames[puzzle.kind]!)),
      body: SafeArea(
        child: LayoutBuilder(builder: (context, box) {
          final wide = box.maxWidth > box.maxHeight * 1.15;
          if (wide) {
            return Row(children: [
              Expanded(child: Padding(padding: const EdgeInsets.all(8), child: Center(child: board))),
              SizedBox(width: 340, child: Padding(padding: const EdgeInsets.all(12), child: SingleChildScrollView(child: info))),
            ]);
          }
          return ListView(padding: const EdgeInsets.all(8), children: [
            AspectRatio(aspectRatio: 1, child: board),
            const SizedBox(height: 8),
            info,
          ]);
        }),
      ),
    );
  }
}
