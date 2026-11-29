import 'package:flutter/material.dart';

import '../common/ui.dart';
import 'achievements4.dart';
import 'board4.dart';
import 'puzzles4.dart';
import 'rules.dart';
import 'store4.dart';

/// Клетка по имени: «e2» → столбец e, горизонталь 2.
int squareByName(String name) => sqOf(int.parse(name.substring(1)) - 1, 'abcdefghijklmn'.indexOf(name[0]));

/// Позиция для урока: «rKh1 bKa4 rQg5» — хозяин (r b y g x), фигура (K Q R B N P), клетка.
Pos lessonPos(String spec, {Mode4 mode = Mode4.ffa, Variant4 variant = Variant4.classic, int turn = red, List<int> out = const []}) {
  final p = Pos(mode: mode, variant: variant);
  for (final tok in spec.split(' ').where((t) => t.isNotEmpty)) {
    final o = 'rbygx'.indexOf(tok[0]);
    final t = '.PNBRQK'.indexOf(tok[1]);
    final s = squareByName(tok.substring(2));
    p.type[s] = t;
    p.owner[s] = o;
  }
  for (final o in out) {
    p.out[o] = true;
  }
  p.castle = 0;
  p.turn = turn;
  p.findKings();
  p.rehash();
  return p;
}

String moveText(int m) => '${squareName(mFrom(m))}-${squareName(mTo(m))}';

class LessonStep4 {
  const LessonStep4(this.text, this.pos, {this.move, this.puzzle, this.arrows = const [], this.after});
  final String text;
  final Pos Function() pos;

  /// Ход, который нужно сделать («e2-e4»). Нет хода и задачи — просто «Дальше».
  final String? move;

  /// Или задача: подойдёт любой верный ход.
  final Puzzle4? puzzle;
  final List<(String, String, Color)> arrows;

  /// Что сказать после верного хода.
  final String? after;

  bool get interactive => move != null || puzzle != null;
}

class Lesson4 {
  const Lesson4(this.id, this.icon, this.title, this.steps);
  final String id, icon, title;
  final List<LessonStep4> steps;
}

Puzzle4 _first(PuzzleKind4 k) => puzzles4.firstWhere((p) => p.kind == k);
Pos _fromPuzzle(PuzzleKind4 k) => Pos.fromCode(_first(k).code)!;

const _green = Color(0xFF2ECC71);
const _kings = 'rKh1 bKa7 yKg14 gKn8';

final lessons4 = <Lesson4>[
  Lesson4('board', '♟', 'Доска и ходы', [
    LessonStep4(
      'Доска — крест 14×14: 160 клеток, углы вырезаны. Четыре армии: красные снизу, синие слева, жёлтые сверху, зелёные справа. '
      'Фигуры ходят как в обычных шахматах, взятия на проходе нет.',
      () => Pos.start(Mode4.ffa),
    ),
    LessonStep4(
      'Ходят по часовой стрелке: красные → синие → жёлтые → зелёные. Пешки идут «от себя» к центру. Сходи красной пешкой e2–e4.',
      () => Pos.start(Mode4.ffa),
      move: 'e2-e4',
      after: 'Отлично! Пешка с начальной клетки может пойти на одну или на две.',
    ),
  ]),
  Lesson4('points', '💰', 'Очки: каждый сам за себя', [
    LessonStep4(
      'В FFA побеждает тот, у кого больше очков. Взятие: пешка 1, конь 3, слон 5, ладья 5, ферзь 9. Мат +20. '
      'Ферзь из пешки стоит всего 1 очко — пешка превращается уже в центре доски.',
      () => lessonPos('$_kings rQe5 bQe10'),
    ),
    LessonStep4(
      'Ферзь синих стоит без защиты. Забери его — это +9 очков.',
      () => lessonPos('$_kings rQe5 bQe10'),
      move: 'e5-e10',
      after: '+9! Бесплатные фигуры — главный источник очков.',
    ),
  ]),
  Lesson4('mate', '👑', 'Мат и выбывание', [
    LessonStep4(
      'Мат проверяется, когда приходит очередь игрока. Кто получил мат — выбывает: его фигуры становятся серыми. '
      'Серые фигуры не ходят и не бьют, их можно забирать (но очков они не дают). Поставь мат синим: ладья f9–f4.',
      () => lessonPos('rKh1 yKg14 gKn8 bKa4 rQg5 rRf9'),
      move: 'f9-f4',
      arrows: [('f9', 'f4', _green)],
      after: 'Мат! Синие выбыли, у красных +20.',
    ),
    LessonStep4(
      'Синий король на краю: ферзь закрыл 5-ю горизонталь, ладья дала шах по 4-й. Ловить короля у края доски проще всего.',
      () => lessonPos('rKh1 yKg14 gKn8 bKa4 rQg5 rRf4'),
    ),
  ]),
  Lesson4('double', '💥', 'Двойной мат', [
    const LessonStep4(
      'Самый сильный удар в FFA — мат двоим сразу: +40 очков и два соперника выбывают. '
      'После мата синим ход переходит к жёлтым — и если им тоже некуда деться, мат и им.',
      _doublePos,
    ),
    LessonStep4('Найди ход, после которого мат и синим, и жёлтым.', _doublePos, puzzle: _first(PuzzleKind4.doubleMate), after: 'Двойной мат!'),
  ]),
  Lesson4('leader', '🎯', 'Кого атаковать', [
    LessonStep4(
      'В FFA не воюй со всеми сразу. Нападай на того, кто слабее защищён или кто лидирует по очкам: '
      'остальные тоже будут его бить. А против тебя самого объединятся, если ты вырвешься вперёд — береги короля.',
      () => Pos.start(Mode4.ffa),
    ),
    LessonStep4(
      'Хорошее начало: открыть слона и ферзя, не лезть в центр раньше времени, рокироваться. '
      'Соседи (синие и зелёные) атакуют тебя чаще всего — жёлтые далеко.',
      () => Pos.start(Mode4.ffa),
      arrows: [('j2', 'j3', _green), ('e2', 'e3', _green)],
    ),
  ]),
  Lesson4('teams', '🤝', '2 на 2', [
    LessonStep4(
      'В «2 на 2» союзник сидит напротив: красные + жёлтые против синих + зелёных. Фигуры союзника бить нельзя. '
      'Мат любому из соперников — победа всей команды.',
      () => Pos.start(Mode4.teams),
    ),
    LessonStep4('Поставь мат синим — и команда победит.', () => _fromPuzzle(PuzzleKind4.mate1Teams), puzzle: _first(PuzzleKind4.mate1Teams), after: 'Победа команды!'),
  ]),
  Lesson4('fork', '🍴', 'Вилка', [
    LessonStep4(
      'Вилка — ход, который нападает сразу на две фигуры одного соперника. Он может спасти только одну. '
      'Особенно сильна вилка с шахом: королю обязательно надо уйти.',
      () => _fromPuzzle(PuzzleKind4.fork),
    ),
    LessonStep4('Найди вилку.', () => _fromPuzzle(PuzzleKind4.fork), puzzle: _first(PuzzleKind4.fork), after: 'Вилка! Одна фигура будет твоей.'),
  ]),
  Lesson4('variants', '⛰', 'Царь горы, 960, Crazyhouse', [
    LessonStep4(
      '«Царь горы»: кто первым поставит короля на одну из 4 центральных клеток — сразу побеждает. Поставь красного короля в центр.',
      () => lessonPos('rKg6 bKa7 yKg14 gKn8', variant: Variant4.koth),
      move: 'g6-g7',
      after: 'Король на вершине — победа!',
    ),
    LessonStep4(
      '«Шахматы 960»: первая линия перемешана (у всех одинаково), рокировки нет — дебюты наизусть не помогут.\n\n'
      'Crazyhouse (только 2 на 2): взятые фигуры уходят союзнику в запас. Вместо хода можно выставить фигуру из запаса на любую пустую клетку — '
      'нажми фигуру в запасе, потом клетку.',
      () => Pos.start(Mode4.ffa, variant: Variant4.c960, seed: 42),
    ),
  ]),
];

Pos _doublePos() => _fromPuzzle(PuzzleKind4.doubleMate);

// ---------------- Экраны ----------------

class Lessons4Screen extends StatefulWidget {
  const Lessons4Screen({super.key});

  @override
  State<Lessons4Screen> createState() => _Lessons4ScreenState();
}

class _Lessons4ScreenState extends State<Lessons4Screen> {
  Set<String> done = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final d = await Chess4Store.lessonsDone();
    if (mounted) setState(() => done = d);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Уроки')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Text('Пройдено ${lessons4.where((l) => done.contains(l.id)).length} из ${lessons4.length}', style: W.h2),
          const SizedBox(height: 4),
          const Text('Коротко о правилах и главных приёмах шахмат на четверых.', style: W.small),
          const SizedBox(height: 10),
          for (final (i, l) in lessons4.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: WCard(
                borderColor: done.contains(l.id) ? W.good : null,
                onTap: () async {
                  await Navigator.of(context).push(MaterialPageRoute(builder: (_) => Lesson4Screen(index: i)));
                  _load();
                },
                padding: const EdgeInsets.all(12),
                child: Row(children: [
                  Text(l.icon, style: const TextStyle(fontSize: 26)),
                  const SizedBox(width: 12),
                  Expanded(child: Text('${i + 1}. ${l.title}', style: W.body.copyWith(fontWeight: FontWeight.w700))),
                  Icon(done.contains(l.id) ? Icons.check_circle : Icons.chevron_right, color: done.contains(l.id) ? W.good : W.muted),
                ]),
              ),
            ),
        ]),
      );
}

class Lesson4Screen extends StatefulWidget {
  const Lesson4Screen({super.key, required this.index});
  final int index;

  @override
  State<Lesson4Screen> createState() => _Lesson4ScreenState();
}

class _Lesson4ScreenState extends State<Lesson4Screen> {
  late int lesson = widget.index;
  int step = 0;
  late Pos pos;
  int? selected, lastFrom, lastTo;
  Set<int> targets = {};
  bool passed = false;
  String? note;
  Color? noteColor;

  Lesson4 get l => lessons4[lesson];
  LessonStep4 get st => l.steps[step];

  @override
  void initState() {
    super.initState();
    Look4.load();
    _load();
  }

  void _load() {
    pos = st.pos();
    selected = lastFrom = lastTo = null;
    targets = {};
    passed = !st.interactive;
    note = null;
    noteColor = null;
  }

  Future<void> _next() async {
    if (step + 1 < l.steps.length) {
      setState(() {
        step++;
        _load();
      });
      return;
    }
    await Chess4Store.markLesson(l.id);
    final done = await Chess4Store.lessonsDone();
    if (!mounted) return;
    await unlockAch(context, [if (lessons4.every((x) => done.contains(x.id))) 'lessons']);
    if (!mounted) return;
    if (lesson + 1 < lessons4.length) {
      setState(() {
        lesson++;
        step = 0;
        _load();
      });
    } else {
      Navigator.of(context).pop();
    }
  }

  void _tap(int s) {
    if (!st.interactive || passed) return;
    final legal = pos.legalMoves();
    if (selected != null && targets.contains(s)) {
      final m = legal.firstWhere((x) => mFrom(x) == selected && mTo(x) == s && (mPromo(x) == 0 || mPromo(x) == queen || mPromo(x) == queen1));
      final ok = st.puzzle != null ? puzzleMoveOk(st.puzzle!, pos, m) : moveText(m) == st.move;
      if (!ok) {
        setState(() {
          selected = null;
          targets = {};
          note = 'Не тот ход — попробуй ещё.';
          noteColor = W.bad;
        });
        return;
      }
      Sound4.forMove(pos, m);
      final g = Game4(pos.copy());
      g.play(m);
      setState(() {
        pos = g.pos;
        lastFrom = mFrom(m);
        lastTo = mTo(m);
        selected = null;
        targets = {};
        passed = true;
        note = st.after ?? 'Верно!';
        noteColor = W.good;
      });
      return;
    }
    if (pos.type[s] != empty && pos.owner[s] == pos.turn && selected != s) {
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

  @override
  Widget build(BuildContext context) {
    final board = Board4(
      pos: pos,
      onTap: _tap,
      selected: selected,
      targets: targets,
      lastFrom: lastFrom,
      lastTo: lastTo,
      arrows: [for (final (a, b, c) in st.arrows) Arrow4(squareByName(a), squareByName(b), c)],
    );
    final info = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('${l.icon} ${l.title} · ${step + 1}/${l.steps.length}', style: W.h2),
      const SizedBox(height: 6),
      Text(st.text, style: W.body),
      if (note != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(note!, style: W.body.copyWith(color: noteColor, fontWeight: FontWeight.w700))),
      const SizedBox(height: 10),
      FilledButton.icon(
        onPressed: passed ? _next : null,
        icon: const Icon(Icons.navigate_next),
        label: Text(step + 1 < l.steps.length ? 'Дальше' : (lesson + 1 < lessons4.length ? 'Следующий урок' : 'Готово')),
      ),
      if (!passed) const Padding(padding: EdgeInsets.only(top: 6), child: Text('Сделай ход на доске, чтобы продолжить.', style: W.small, textAlign: TextAlign.center)),
    ]);
    return Scaffold(
      appBar: AppBar(title: const Text('Урок')),
      body: SafeArea(
        child: LayoutBuilder(builder: (context, box) {
          final wide = box.maxWidth > box.maxHeight * 1.15;
          if (wide) {
            return Row(children: [
              Expanded(child: Padding(padding: const EdgeInsets.all(8), child: Center(child: board))),
              SizedBox(width: 360, child: SingleChildScrollView(padding: const EdgeInsets.all(12), child: info)),
            ]);
          }
          return ListView(padding: const EdgeInsets.all(8), children: [
            AspectRatio(aspectRatio: 1, child: board),
            const SizedBox(height: 8),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: info),
          ]);
        }),
      ),
    );
  }
}
