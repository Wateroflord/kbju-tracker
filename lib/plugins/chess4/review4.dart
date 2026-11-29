import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'dart:math' as math;

import '../common/ui.dart';
import 'achievements4.dart';
import 'analysis4.dart';
import 'board4.dart';
import 'bot.dart';
import 'rules.dart';
import 'share4.dart';
import 'store4.dart';

/// Оценка сыгранного хода.
enum Mark4 { best, good, inaccuracy, mistake, blunder }

const markNames = {
  Mark4.best: 'Лучший ход',
  Mark4.good: 'Хороший ход',
  Mark4.inaccuracy: 'Неточность',
  Mark4.mistake: 'Ошибка',
  Mark4.blunder: 'Зевок',
};
const markSigns = {Mark4.best: '!', Mark4.good: '', Mark4.inaccuracy: '?!', Mark4.mistake: '?', Mark4.blunder: '??'};
const markColors = {
  Mark4.best: Color(0xFF2ECC71),
  Mark4.good: Color(0xFF8E8E93),
  Mark4.inaccuracy: Color(0xFFF2C230),
  Mark4.mistake: Color(0xFFFF8A3D),
  Mark4.blunder: Color(0xFFE5484D),
};

/// Насколько сыгранный ход хуже лучшего (в сотых пешки) → оценка.
Mark4 classify(MoveJudgement j, int played) {
  if (j.best.move == played) return Mark4.best;
  const win = mateScore - 1000;
  final b = j.best.score, p = j.playedScore;
  if (b > win && p > win) return Mark4.good; // всё равно выигрывает
  final loss = b - p;
  if (loss >= 300) return Mark4.blunder;
  if (loss >= 120) return Mark4.mistake;
  if (loss >= 50) return Mark4.inaccuracy;
  return Mark4.good;
}

const reviewLevel = BotLevel('Разбор', 8, 600, 0);

/// Шанс на победу по оценке (в сотых пешки) — как на lichess / chess.com.
double winPct(int cp) {
  final c = cp.clamp(-2000, 2000);
  return 50 + 50 * (2 / (1 + math.exp(-0.00368208 * c)) - 1);
}

/// Точность хода (0–100): насколько упал шанс на победу.
double moveAccuracy(MoveJudgement j, int played) {
  if (j.best.move == played) return 100;
  final drop = winPct(j.best.score) - winPct(j.playedScore);
  if (drop <= 0) return 100;
  return (103.1668 * math.exp(-0.04354 * drop) - 3.1669).clamp(0, 100).toDouble();
}

/// Точность игрока по разобранным ходам (null — ходов нет).
double? accuracyOf(Map<int, MoveJudgement> judged, List<int> moves, List<int> movers, int player) {
  final xs = [
    for (final e in judged.entries)
      if (e.key < moves.length && movers[e.key] == player && !isDrop(moves[e.key])) moveAccuracy(e.value, moves[e.key]),
  ];
  if (xs.isEmpty) return null;
  return xs.reduce((a, b) => a + b) / xs.length;
}

/// График оценки: у каждого цвета своя линия (оценка с его точки зрения на его ходах).
class _EvalGraph extends CustomPainter {
  _EvalGraph(this.points, this.total, this.cur);
  final Map<int, List<(int, int)>> points; // игрок → (номер хода, оценка)
  final int total, cur;

  @override
  void paint(Canvas canvas, Size size) {
    final mid = size.height / 2;
    canvas.drawRect(Offset.zero & size, Paint()..color = W.surface2);
    canvas.drawLine(Offset(0, mid), Offset(size.width, mid), Paint()..color = W.border);
    if (total > 0 && cur > 0) {
      final x = size.width * (cur - 0.5) / total;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), Paint()..color = W.muted.withValues(alpha: 0.6));
    }
    for (final e in points.entries) {
      if (e.value.length < 2) continue;
      final path = Path();
      for (final (i, (ply, score)) in e.value.indexed) {
        final x = size.width * (ply + 0.5) / math.max(1, total);
        final y = mid - (score.clamp(-1000, 1000) / 1000) * (mid - 2);
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = armyColors[e.key]
          ..strokeWidth = 2
          ..style = PaintingStyle.stroke,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _EvalGraph old) => true;
}

String _date(DateTime d) => '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

// ---------------- Мои партии ----------------

class Games4Screen extends StatefulWidget {
  const Games4Screen({super.key});

  @override
  State<Games4Screen> createState() => _Games4ScreenState();
}

class _Games4ScreenState extends State<Games4Screen> {
  List<SavedGame4>? games;
  Stats4? stats;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final g = await Chess4Store.games();
    final s = await Chess4Store.stats();
    if (mounted) {
      setState(() {
        games = g;
        stats = s;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = games;
    final st = stats;
    return Scaffold(
      appBar: AppBar(title: const Text('Мои партии')),
      body: list == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              if (st != null && st.played > 0)
                WCard(
                  padding: const EdgeInsets.all(12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Рейтинг против ботов: ${st.rating}', style: W.h2),
                    Text('Побед ${st.wins} · поражений ${st.losses} · ничьих ${st.draws} · лучший ${st.best}', style: W.small),
                    if (st.trend.length > 1) ...[
                      const SizedBox(height: 8),
                      SizedBox(height: 46, child: CustomPaint(painter: _TrendPainter(st.trend), size: Size.infinite)),
                    ],
                  ]),
                ),
              const SizedBox(height: 10),
              if (list.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 40),
                  child: Text('Сыгранные партии появятся здесь — их можно разобрать по ходам.', style: W.small, textAlign: TextAlign.center),
                ),
              for (final g in list)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: WCard(
                    onTap: () async {
                      await Navigator.of(context).push(MaterialPageRoute(builder: (_) => Review4Screen(game: g)));
                      _load();
                    },
                    padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                    child: Row(children: [
                      Container(
                        width: 12,
                        height: 12,
                        decoration: BoxDecoration(color: g.me >= 0 ? armyColors[g.me] : W.muted, shape: BoxShape.circle),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(
                            '${g.mode == Mode4.ffa ? 'FFA' : '2 на 2'}${g.variant != Variant4.classic ? ' · ${variantNames[g.variant]}' : ''}${g.online ? ' · по сети' : ''} — ${g.outcome}',
                            style: W.body.copyWith(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            '${_date(g.date)} · ${g.moves.length} ходов${g.clock.isNotEmpty ? ' · ${g.clock}' : ''}',
                            style: W.small,
                          ),
                        ]),
                      ),
                      IconButton(
                        tooltip: 'Удалить',
                        icon: const Icon(Icons.delete_outline, color: W.muted),
                        onPressed: () async {
                          await Chess4Store.deleteGame(g.id);
                          _load();
                        },
                      ),
                    ]),
                  ),
                ),
            ]),
    );
  }
}

class _TrendPainter extends CustomPainter {
  _TrendPainter(this.values);
  final List<int> values;

  @override
  void paint(Canvas canvas, Size size) {
    final lo = values.reduce((a, b) => a < b ? a : b) - 10;
    final hi = values.reduce((a, b) => a > b ? a : b) + 10;
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = size.width * i / (values.length - 1);
      final y = size.height * (1 - (values[i] - lo) / (hi - lo));
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = W.accent
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_TrendPainter old) => old.values != values;
}

// ---------------- Разбор партии ----------------

class Review4Screen extends StatefulWidget {
  const Review4Screen({super.key, required this.game});
  final SavedGame4 game;

  @override
  State<Review4Screen> createState() => _Review4ScreenState();
}

class _Review4ScreenState extends State<Review4Screen> {
  /// Разборы по id партии — чтобы не считать заново в той же сессии.
  static final _cache = <String, Map<int, MoveJudgement>>{};

  Game4? g;
  List<Pos> positions = [];
  List<int> moves = [];
  List<int> movers = [];
  int cur = 0;
  late Map<int, MoveJudgement> judged;
  bool onlyMine = false;
  bool running = false;
  int _gen = 0;
  double get _detailsHeight => (onlyMine && me >= 0 ? 1 : 4) * 22.0 + (me >= 0 ? 48 : 0) + 150 + (running ? 30 : 0);
  Timer? _auto;
  final _list = ScrollController();

  int get me => widget.game.me;
  int get n => moves.length;

  @override
  void initState() {
    super.initState();
    final game = replayGame(widget.game.startCode, widget.game.moves);
    g = game;
    if (game != null) {
      positions = [...game.history.map((p) => p.copy()), game.pos.copy()];
      moves = List.of(game.moves);
      movers = [for (var i = 0; i < moves.length; i++) isDrop(moves[i]) ? dropPlayer(moves[i]) : positions[i].turn];
    }
    judged = _cache.putIfAbsent(widget.game.id, () => {});
    onlyMine = me >= 0;
    cur = n;
    if (game != null) _run();
  }

  @override
  void dispose() {
    _gen++;
    _auto?.cancel();
    _list.dispose();
    super.dispose();
  }

  List<int> get _plies => [
        for (var i = 0; i < n; i++)
          if (!isDrop(moves[i]) && (!onlyMine || movers[i] == me)) i,
      ];

  Future<void> _run() async {
    final gen = ++_gen;
    final todo = _plies.where((i) => !judged.containsKey(i)).toList();
    if (todo.isEmpty) {
      setState(() => running = false);
      return;
    }
    setState(() => running = true);
    for (final i in todo) {
      final j = await judgeMove(positions[i], movers[i], moves[i], reviewLevel);
      if (!mounted || gen != _gen) return;
      setState(() => judged[i] = j);
    }
    if (mounted && gen == _gen) setState(() => running = false);
    // Достижение «Снайпер»: своя точность 90%+ (хотя бы 10 разобранных ходов).
    if (me >= 0 && mounted) {
      final mine = [for (final e in judged.entries) if (e.key < n && movers[e.key] == me) e.key];
      final acc = accuracyOf(judged, moves, movers, me);
      if (mine.length >= 10 && acc != null && acc >= 90) await unlockAch(context, ['accuracy90']);
    }
  }

  bool _gifBusy = false;

  Future<void> _gif() async {
    if (_gifBusy) return;
    setState(() => _gifBusy = true);
    toast(context, 'Делаю GIF партии…');
    try {
      final path = await gameGif(positions, moves, bottom: me >= 0 ? me : red);
      if (!mounted) return;
      final what = await showModalBottomSheet<String>(
        context: context,
        builder: (c) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Padding(padding: EdgeInsets.all(14), child: Text('GIF готов', style: W.h2)),
            ListTile(leading: const Icon(Icons.chat_outlined), title: const Text('Отправить в Winter Chat'), onTap: () => Navigator.pop(c, 'chat')),
            ListTile(leading: const Icon(Icons.share_outlined), title: const Text('Поделиться…'), onTap: () => Navigator.pop(c, 'share')),
          ]),
        ),
      );
      if (!mounted) return;
      final text = '♟ Партия на четверых: ${widget.game.result}';
      if (what == 'chat') await shareToChat(context, text: text, filePath: path);
      if (what == 'share') await shareSystem(path, text: text);
    } catch (e) {
      if (mounted) toast(context, 'Не получилось сделать GIF: $e');
    } finally {
      if (mounted) setState(() => _gifBusy = false);
    }
  }

  void _go(int to) {
    setState(() => cur = to.clamp(0, n));
    // Держим выбранный ход в списке на виду.
    if (_list.hasClients && cur > 0) {
      final y = (_detailsHeight + (cur - 1) * 40.0 - 80).clamp(0.0, _list.position.maxScrollExtent);
      _list.animateTo(y, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
    }
  }

  void _toggleAuto() {
    if (_auto != null) {
      _auto!.cancel();
      setState(() => _auto = null);
      return;
    }
    if (cur >= n) cur = 0;
    _auto = Timer.periodic(const Duration(milliseconds: 900), (t) {
      if (!mounted || cur >= n) {
        t.cancel();
        if (mounted) setState(() => _auto = null);
        return;
      }
      _go(cur + 1);
    });
    setState(() {});
  }

  /// Следующая ошибка (неточность или хуже) после текущего хода.
  void _nextMistake() {
    for (var i = cur; i < n; i++) {
      final j = judged[i];
      if (j != null && classify(j, moves[i]).index >= Mark4.inaccuracy.index) {
        _go(i + 1);
        return;
      }
    }
    toast(context, running ? 'Дальше ошибок пока не нашлось — разбор ещё идёт' : 'Дальше ошибок нет 👍');
  }

  String _plyName(int i) {
    final m = moves[i];
    if (isDrop(m)) return dropTimeout(m) ? 'время вышло' : 'сдались';
    return positions[i].moveName(m);
  }

  Widget _summary() {
    final counts = List.generate(4, (_) => {for (final k in Mark4.values) k: 0});
    for (final e in judged.entries) {
      if (e.key >= n) continue;
      final c = classify(e.value, moves[e.key]);
      counts[movers[e.key]][c] = counts[movers[e.key]][c]! + 1;
    }
    final who = onlyMine && me >= 0 ? [me] : [0, 1, 2, 3];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final p in who)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [
            Container(width: 10, height: 10, decoration: BoxDecoration(color: armyColors[p], shape: BoxShape.circle)),
            const SizedBox(width: 6),
            SizedBox(width: 84, child: Text(p == me ? '${playerNames[p]} (ты)' : playerNames[p], style: W.small, overflow: TextOverflow.ellipsis)),
            for (final k in [Mark4.best, Mark4.inaccuracy, Mark4.mistake, Mark4.blunder])
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text('${markSigns[k]!.isEmpty ? '✓' : markSigns[k]} ${counts[p][k]}', style: W.small.copyWith(color: markColors[k], fontWeight: FontWeight.w800)),
              ),
            const Spacer(),
            if (accuracyOf(judged, moves, movers, p) case final acc?)
              Text('${acc.round()}%', style: W.body.copyWith(fontWeight: FontWeight.w900, color: acc >= 85 ? W.good : (acc >= 65 ? W.warn : W.bad))),
          ]),
        ),
      const Text('Справа — точность: 100% — все ходы лучшие (как на chess.com).', style: W.small),
      const SizedBox(height: 6),
      SizedBox(
        height: 70,
        child: CustomPaint(
          size: Size.infinite,
          painter: _EvalGraph(
            {
              for (final p in who)
                p: [
                  for (final i in judged.keys.toList()..sort())
                    if (i < n && movers[i] == p) (i, judged[i]!.best.score),
                ],
            },
            n,
            cur,
          ),
        ),
      ),
      const Text('График оценки: выше середины — этой стороне лучше.', style: W.small),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final game = g;
    if (game == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Разбор')),
        body: const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Не получилось восстановить партию.', style: W.body))),
      );
    }
    final pos = positions[cur];
    final last = cur > 0 ? cur - 1 : -1;
    final lastMove = last >= 0 && !isDrop(moves[last]) ? moves[last] : 0;
    final j = last >= 0 ? judged[last] : null;
    final mark = j == null ? null : classify(j, moves[last]);
    final arrows = <Arrow4>[
      if (j != null && mark != Mark4.best && j.best.move != 0) Arrow4(mFrom(j.best.move), mTo(j.best.move), const Color(0xFF2ECC71)),
    ];
    final bottom = me >= 0 ? me : red;
    final board = Board4(
      pos: pos,
      bottom: bottom,
      lastFrom: lastMove == 0 ? null : mFrom(lastMove),
      lastTo: lastMove == 0 ? null : mTo(lastMove),
      arrows: arrows,
      onTap: (_) {},
    );

    String caption;
    if (last < 0) {
      caption = 'Начальная позиция';
    } else {
      final who = playerNames[movers[last]];
      caption = 'Ход ${last + 1} из $n · $who: ${_plyName(last)}';
    }
    final verdict = last < 0 || isDrop(moves[last])
        ? null
        : j == null
            ? ((onlyMine && movers[last] != me) ? null : 'считаю…')
            : mark == Mark4.best
                ? '${markNames[mark]} (${j.best.scoreText})'
                : '${markNames[mark]}. Лучше: ${positions[last].moveName(j.best.move)} (${j.best.scoreText})';

    final controls = Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      IconButton(tooltip: 'В начало', onPressed: cur > 0 ? () => _go(0) : null, icon: const Icon(Icons.first_page)),
      IconButton(tooltip: 'Назад', onPressed: cur > 0 ? () => _go(cur - 1) : null, icon: const Icon(Icons.chevron_left)),
      IconButton(tooltip: _auto == null ? 'Проиграть' : 'Пауза', onPressed: _toggleAuto, icon: Icon(_auto == null ? Icons.play_arrow : Icons.pause)),
      IconButton(tooltip: 'Вперёд', onPressed: cur < n ? () => _go(cur + 1) : null, icon: const Icon(Icons.chevron_right)),
      IconButton(tooltip: 'В конец', onPressed: cur < n ? () => _go(n) : null, icon: const Icon(Icons.last_page)),
      IconButton(tooltip: 'Следующая ошибка', onPressed: _nextMistake, icon: const Icon(Icons.report_outlined)),
    ]);

    final done = _plies.where(judged.containsKey).length;
    final header = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(caption, style: W.h2, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis),
        if (verdict != null)
          Text(verdict, style: W.body.copyWith(color: mark == null ? W.muted : markColors[mark], fontWeight: FontWeight.w700), textAlign: TextAlign.center, maxLines: 2),
        controls,
      ],
    );
    final details = <Widget>[
      if (running)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(children: [
            LinearProgressIndicator(value: _plies.isEmpty ? null : (done / _plies.length).clamp(0.0, 1.0)),
            const SizedBox(height: 2),
            Text('Разбираю ходы: $done из ${_plies.length}', style: W.small),
          ]),
        ),
      _summary(),
      if (me >= 0)
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Разбирать только мои ходы (быстрее)'),
          value: onlyMine,
          onChanged: (v) {
            setState(() => onlyMine = v);
            _run();
          },
        ),
      Text(widget.game.result, style: W.small, textAlign: TextAlign.center),
      const SizedBox(height: 6),
    ];

    Widget moveRow(int i) {
      final jj = judged[i];
      final mk = jj == null || isDrop(moves[i]) ? null : classify(jj, moves[i]);
      final sel = cur == i + 1;
      return InkWell(
        onTap: () => _go(i + 1),
        child: Container(
          height: 40,
          color: sel ? W.accent.withValues(alpha: 0.15) : null,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(children: [
            SizedBox(width: 34, child: Text('${i + 1}.', style: W.small)),
            Container(width: 10, height: 10, decoration: BoxDecoration(color: armyColors[movers[i]], shape: BoxShape.circle)),
            const SizedBox(width: 8),
            Expanded(child: Text(_plyName(i), style: W.body.copyWith(fontWeight: sel ? FontWeight.w800 : FontWeight.w500))),
            if (mk != null && mk != Mark4.good)
              Text(markSigns[mk]!.isEmpty ? markNames[mk]! : '${markSigns[mk]} ${markNames[mk]}', style: W.small.copyWith(color: markColors[mk], fontWeight: FontWeight.w800)),
          ]),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Разбор'),
        actions: [
          IconButton(
            tooltip: 'Открыть в анализе',
            icon: const Icon(Icons.analytics_outlined),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => Chess4Analysis(start: pos.copy(), bottom: bottom))),
          ),
          IconButton(
            tooltip: 'GIF партии',
            icon: _gifBusy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.gif_box_outlined),
            onPressed: _gif,
          ),
          PopupMenuButton<String>(
            onSelected: (v) async {
              if (v == 'copy') {
                await Clipboard.setData(ClipboardData(text: pos.toCode()));
                if (context.mounted) toast(context, 'Код позиции скопирован — вставь в Winter Chat');
              }
              if (v == 'chat' && context.mounted) await shareToChat(context, text: '♟ Позиция из партии\n${pos.toCode()}');
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'chat', child: Text('Отправить позицию в Winter Chat')),
              PopupMenuItem(value: 'copy', child: Text('Скопировать код позиции')),
            ],
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(builder: (context, box) {
          final wide = box.maxWidth > box.maxHeight * 1.15;
          if (wide) {
            return Row(children: [
              Expanded(child: Padding(padding: const EdgeInsets.all(8), child: Center(child: board))),
              SizedBox(
                width: 360,
                child: Column(children: [
                  Padding(padding: const EdgeInsets.fromLTRB(10, 10, 10, 0), child: header),
                  Expanded(
                    child: ListView(controller: _list, padding: const EdgeInsets.symmetric(horizontal: 10), children: [
                      ...details,
                      const Divider(height: 1),
                      for (var i = 0; i < n; i++) moveRow(i),
                    ]),
                  ),
                ]),
              ),
            ]);
          }
          final side = (box.maxHeight * 0.5).clamp(200.0, box.maxWidth);
          return Column(children: [
            SizedBox(height: side, child: Padding(padding: const EdgeInsets.all(4), child: Center(child: board))),
            Padding(padding: const EdgeInsets.symmetric(horizontal: 10), child: header),
            Expanded(
              child: ListView(controller: _list, padding: const EdgeInsets.symmetric(horizontal: 10), children: [
                ...details,
                const Divider(height: 1),
                for (var i = 0; i < n; i++) moveRow(i),
              ]),
            ),
          ]);
        }),
      ),
    );
  }
}
