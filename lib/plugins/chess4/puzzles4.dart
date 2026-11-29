import 'dart:isolate';

import 'package:flutter/material.dart';

import '../common/ui.dart';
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
};

const puzzleKindAbout = {
  PuzzleKind4.mate1: 'Каждый сам за себя. Красные ходят и ставят мат синим.',
  PuzzleKind4.mate1Teams: '2 на 2. Красные ходят и ставят мат синим — победа команды.',
  PuzzleKind4.doubleMate: 'Каждый сам за себя. Один ход — мат сразу синим и жёлтым (+40 очков).',
  PuzzleKind4.team2: '2 на 2. Красные готовят, синие защищаются, жёлтые ставят мат зелёным.',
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

// ---------------- Список задач ----------------

class Puzzles4Screen extends StatefulWidget {
  const Puzzles4Screen({super.key});

  @override
  State<Puzzles4Screen> createState() => _Puzzles4ScreenState();
}

class _Puzzles4ScreenState extends State<Puzzles4Screen> {
  Set<String> solved = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final s = await Chess4Store.solved();
    if (mounted) setState(() => solved = s);
  }

  Future<void> _open(int index) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => Puzzle4Screen(index: index)));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final total = puzzles4.length;
    final done = puzzles4.where((p) => solved.contains(p.id)).length;
    return Scaffold(
      appBar: AppBar(title: const Text('Задачи на четверых')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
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
  const Puzzle4Screen({super.key, required this.index});
  final int index;

  @override
  State<Puzzle4Screen> createState() => _Puzzle4ScreenState();
}

class _Puzzle4ScreenState extends State<Puzzle4Screen> {
  late int index;
  late Game4 game;
  int? selected;
  Set<int> targets = {};
  List<int> legal = [];
  String message = '';
  Color? messageColor;
  bool solved = false, checking = false, hintShown = false, showSolution = false;
  int? lastFrom, lastTo;
  int _gen = 0;

  Puzzle4 get puzzle => puzzles4[index];

  @override
  void initState() {
    super.initState();
    index = widget.index;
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
  }

  void _open(int i) {
    setState(() {
      index = i % puzzles4.length;
      _reset();
    });
  }

  /// Какой ход сейчас ждём от решающего: первый (красные) или второй (жёлтые).
  bool get _second => puzzle.kind == PuzzleKind4.team2 && game.moves.length == 2;

  int get _expected => _second ? _solution2 : puzzle.solution;

  /// Мат жёлтых после того ответа синих, который случился на доске.
  int _solution2 = 0;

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

  Future<void> _try(int m) async {
    final gen = _gen;
    setState(() {
      checking = true;
      selected = null;
      targets = {};
    });
    final pos = game.pos.copy();
    bool ok;
    if (puzzle.kind == PuzzleKind4.team2 && !_second) {
      ok = m == puzzle.solution || await Isolate.run(() => team2Works(pos, m));
    } else {
      final need = puzzle.kind == PuzzleKind4.doubleMate ? 2 : 1;
      ok = matesAfter(pos, m) >= need;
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
    lastFrom = mFrom(m);
    lastTo = mTo(m);
    game.play(m);
    legal = game.pos.legalMoves();
    if (puzzle.kind == PuzzleKind4.team2 && game.moves.length == 1) {
      // Синие защищаются как могут.
      setState(() {
        message = 'Верно! Синие отвечают…';
        messageColor = W.good;
      });
      final r = await bestMove(game.pos, blue, botLevels[1]);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (!mounted || gen != _gen) return;
      final reply = r.move != 0 && legal.contains(r.move) ? r.move : (legal.contains(puzzle.reply) ? puzzle.reply : legal.first);
      final name = game.pos.moveName(reply);
      lastFrom = mFrom(reply);
      lastTo = mTo(reply);
      game.play(reply);
      legal = game.pos.legalMoves();
      _solution2 = legal.firstWhere((y) => matesAfter(game.pos, y) > 0, orElse: () => 0);
      setState(() {
        checking = false;
        message = 'Синие: $name. Теперь жёлтые — мат зелёным!';
        messageColor = W.text;
      });
      return;
    }
    await Chess4Store.markSolved(puzzle.id);
    if (!mounted) return;
    setState(() {
      checking = false;
      solved = true;
      message = '${puzzle.kind == PuzzleKind4.doubleMate ? 'Двойной мат' : 'Мат'}! Задача решена 🎉';
      messageColor = W.good;
    });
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
        Text('${puzzleKindNames[puzzle.kind]} · №$number из ${kindList.length}', style: W.h2, textAlign: TextAlign.center),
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
      appBar: AppBar(title: Text(puzzleKindNames[puzzle.kind]!)),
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
