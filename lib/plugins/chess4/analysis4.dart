import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../common/ui.dart';
import 'board4.dart';
import 'bot.dart';
import 'rules.dart';
import 'share4.dart';

/// Полоска оценки: середина — равенство, заполнено цветом стороны — насколько ей лучше.
class EvalBar4 extends StatelessWidget {
  const EvalBar4({super.key, required this.score, required this.color});
  final int? score;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final s = score;
    final f = s == null ? 0.5 : (s.abs() > mateScore - 1000 ? (s > 0 ? 1.0 : 0.0) : (0.5 + s.clamp(-1200, 1200) / 2400));
    return ClipRRect(
      borderRadius: BorderRadius.circular(3),
      child: SizedBox(
        height: 6,
        child: Stack(children: [
          Positioned.fill(child: Container(color: W.surface2)),
          FractionallySizedBox(alignment: Alignment.centerLeft, widthFactor: f, child: Container(color: color)),
          Align(alignment: Alignment.center, child: Container(width: 1.5, color: W.muted)),
        ]),
      ),
    );
  }
}

/// Доска для анализа: двигай любые фигуры, смотри 3 лучших хода за каждую сторону.
class Chess4Analysis extends StatefulWidget {
  const Chess4Analysis({super.key, required this.start, this.bottom = red});
  final Pos start;
  final int bottom;

  @override
  State<Chess4Analysis> createState() => _Chess4AnalysisState();
}

class _Chess4AnalysisState extends State<Chess4Analysis> {
  late Pos pos;
  late int bottom;
  final _undo = <Pos>[];
  bool free = true; // свободно двигать (без правил)
  int? selected;
  Set<int> targets = {};

  /// Фигура для добавления: (тип, хозяин). (0, 0) — ластик.
  (int, int)? brush;
  final best = <int, List<SearchResult>>{};
  Set<int> shown = {0, 1, 2, 3};
  bool busy = false;
  bool showDanger = true;
  int _gen = 0;
  Timer? _debounce;
  BotLevel depth = const BotLevel('Анализ', 10, 1600, 0);

  /// Позиция из буфера обмена (если там лежит код).
  Pos? _clip;

  @override
  void initState() {
    super.initState();
    Look4.load();
    pos = widget.start.copy();
    bottom = widget.bottom;
    _refreshOut();
    pos.rehash();
    _analyse();
    _checkClipboard();
  }

  @override
  void dispose() {
    _gen++;
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _checkClipboard() async {
    try {
      final d = await Clipboard.getData(Clipboard.kTextPlain);
      final p = Pos.fromCode(d?.text ?? '');
      if (p != null && mounted && p.toCode() != pos.toCode()) setState(() => _clip = p);
    } catch (_) {}
  }

  bool _hasPieces(int p) {
    for (var s = 0; s < squares; s++) {
      if (pos.type[s] != empty && pos.owner[s] == p) return true;
    }
    return false;
  }

  void _refreshOut() {
    for (var p = 0; p < 4; p++) {
      pos.out[p] = !_hasPieces(p);
    }
    if (pos.out[pos.turn] && pos.aliveCount > 0) pos.turn = pos.nextAlive(pos.turn);
  }

  void _changed({bool resetCastle = true}) {
    pos.findKings();
    if (resetCastle) pos.resetCastling();
    _refreshOut();
    pos.rehash();
    selected = null;
    targets = {};
    setState(() {});
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), _analyse);
  }

  void _save() {
    _undo.add(pos.copy());
    if (_undo.length > 200) _undo.removeAt(0);
  }

  void _load(Pos p) {
    _save();
    pos = p.copy();
    _clip = null;
    _changed(resetCastle: false);
  }

  Future<void> _analyse() async {
    final gen = ++_gen;
    setState(() {
      busy = true;
      best.clear();
    });
    final snapshot = pos.copy();
    final players = [for (var p = 0; p < 4; p++) if (!snapshot.out[p] && snapshot.kingSq[p] >= 0) p];
    final results = await Future.wait([for (final p in players) bestMoves(snapshot, p, depth)]);
    if (!mounted || gen != _gen) return;
    setState(() {
      busy = false;
      for (var i = 0; i < players.length; i++) {
        if (results[i].isNotEmpty) best[players[i]] = results[i];
      }
    });
  }

  void _tap(int s) {
    if (brush != null) {
      _save();
      final (t, o) = brush!;
      if (t == empty || (pos.type[s] == t && pos.owner[s] == o)) {
        pos.type[s] = empty;
        pos.owner[s] = 0;
      } else {
        if (t == king) {
          // Король у цвета один — переносим.
          for (var x = 0; x < squares; x++) {
            if (pos.type[x] == king && pos.owner[x] == o) {
              pos.type[x] = empty;
              pos.owner[x] = 0;
            }
          }
        }
        pos.type[s] = t;
        pos.owner[s] = o;
      }
      _changed();
      return;
    }
    if (free) {
      if (selected == null) {
        if (pos.type[s] != empty) setState(() => selected = s);
        return;
      }
      if (selected == s) {
        setState(() => selected = null);
        return;
      }
      _save();
      final from = selected!;
      final t = pos.type[from];
      final o = pos.owner[from];
      pos.type[s] = t;
      pos.owner[s] = o;
      pos.type[from] = empty;
      pos.owner[from] = 0;
      _changed();
      return;
    }
    // По правилам: ход того, чья очередь.
    final legal = pos.legalMoves();
    if (selected != null && targets.contains(s)) {
      final m = legal.firstWhere((x) => mFrom(x) == selected && mTo(x) == s && (mPromo(x) == 0 || mPromo(x) == queen || mPromo(x) == queen1));
      _save();
      final mover = pos.turn;
      pos.make(m);
      pos.turn = pos.nextAlive(mover);
      _changed(resetCastle: false);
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

  void _longPress(int s) {
    if (pos.type[s] == empty) return;
    _save();
    pos.type[s] = empty;
    pos.owner[s] = 0;
    _changed();
  }

  void _playMove(int p, int move) {
    _save();
    pos.turn = p;
    pos.make(move);
    pos.turn = pos.nextAlive(p);
    _changed(resetCastle: false);
  }

  Future<void> _share() async {
    await Clipboard.setData(ClipboardData(text: pos.toCode()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
      content: Text('Код позиции скопирован. Вставь его в Winter Chat — друзья увидят карточку и смогут открыть позицию.'),
      duration: Duration(seconds: 4),
    ));
  }

  Future<void> _paste() async {
    String? text;
    try {
      text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    } catch (_) {}
    final p = Pos.fromCode(text ?? '');
    if (!mounted) return;
    if (p == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('В буфере нет кода позиции (он начинается с WC4POS:)')));
      return;
    }
    _load(p);
  }

  Widget _palette() {
    Widget cell(int t, int o) {
      final on = brush != null && brush!.$1 == t && brush!.$2 == o;
      return InkWell(
        onTap: () => setState(() => brush = on ? null : (t, o)),
        child: Container(
          width: 34,
          height: 34,
          margin: const EdgeInsets.all(1.5),
          decoration: BoxDecoration(color: on ? W.accent.withValues(alpha: 0.3) : W.surface2, borderRadius: BorderRadius.circular(6), border: Border.all(color: on ? W.accent : W.border)),
          child: t == empty ? const Icon(Icons.auto_fix_normal, size: 18, color: W.muted) : Padding(padding: const EdgeInsets.all(2), child: Piece4(t, o)),
        ),
      );
    }

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Column(children: [
        for (final o in [0, 1, 2, 3, deadOwner])
          Row(children: [
            for (final t in [king, queen, rook, bishop, knight, pawn]) cell(t, o),
            if (o == 0) cell(empty, 0),
          ]),
      ]),
    );
  }

  Widget _side(int p) {
    final lines = best[p] ?? const <SearchResult>[];
    final top = lines.isEmpty ? null : lines.first;
    final on = shown.contains(p);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          InkWell(
            onTap: () => setState(() => on ? shown.remove(p) : shown.add(p)),
            child: Padding(
              padding: const EdgeInsets.all(2),
              child: Icon(on ? Icons.visibility : Icons.visibility_off, size: 17, color: armyColors[p]),
            ),
          ),
          const SizedBox(width: 6),
          SizedBox(
            width: 78,
            child: Text(playerNames[p], style: TextStyle(color: armyColors[p], fontWeight: pos.turn == p ? FontWeight.w900 : FontWeight.w600)),
          ),
          Expanded(
            child: Text(
              top == null ? (busy ? 'считаю…' : 'нет ходов') : '${pos.moveName(top.move)}  ${top.scoreText}',
              style: W.body.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          if (top != null)
            IconButton(
              tooltip: 'Сыграть этот ход',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.play_arrow, size: 20),
              onPressed: () => _playMove(p, top.move),
            ),
        ]),
        EvalBar4(score: top?.score, color: armyColors[p]),
        if (lines.length > 1)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Wrap(spacing: 6, runSpacing: 4, children: [
              for (final (i, r) in lines.indexed.skip(1))
                ActionChip(
                  visualDensity: VisualDensity.compact,
                  label: Text('${i + 1}) ${pos.moveName(r.move)} ${r.scoreText}', style: W.small),
                  onPressed: () => _playMove(p, r.move),
                ),
            ]),
          ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final arrows = <Arrow4>[];
    for (final e in best.entries) {
      if (!shown.contains(e.key)) continue;
      // Если смотришь одну сторону — видно все 3 хода (бледнее — хуже).
      final n = shown.length == 1 ? e.value.length : 1;
      for (var i = 0; i < n; i++) {
        final r = e.value[i];
        arrows.add(Arrow4(mFrom(r.move), mTo(r.move), armyColors[e.key].withValues(alpha: 1.0 - i * 0.3)));
      }
    }
    final danger = <int>{};
    if (showDanger) {
      for (var p = 0; p < 4; p++) {
        danger.addAll(pos.hanging(p));
      }
    }
    final board = Board4(pos: pos, bottom: bottom, selected: selected, targets: targets, arrows: arrows, danger: danger, onTap: _tap, onLongPress: _longPress);
    final clip = _clip;
    final panel = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (clip != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: WCard(
              padding: const EdgeInsets.all(10),
              child: Row(children: [
                Icon(Icons.content_paste, color: W.accent, size: 20),
                const SizedBox(width: 8),
                const Expanded(child: Text('В буфере есть позиция. Открыть её?', style: W.body)),
                TextButton(onPressed: () => _load(clip), child: const Text('Открыть')),
                IconButton(visualDensity: VisualDensity.compact, onPressed: () => setState(() => _clip = null), icon: const Icon(Icons.close, size: 18)),
              ]),
            ),
          ),
        Row(children: [
          const Expanded(child: Text('Лучшие ходы', style: W.h2)),
          if (busy) const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
        ]),
        const SizedBox(height: 2),
        for (var p = 0; p < 4; p++)
          if (!pos.out[p]) _side(p),
        if (pos.variant == Variant4.crazy)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Wrap(spacing: 10, runSpacing: 4, children: [for (var p = 0; p < 4; p++) Reserve4(pos: pos, player: p)]),
          ),
        const Text(
          'По 3 лучших хода за каждую сторону. Оценка — с точки зрения этой стороны, если бы ходила она. Глаз — скрыть стрелки; оставь одну сторону, чтобы увидеть все её 3 хода.',
          style: W.small,
        ),
        SwitchListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          title: const Text('Фигуры под ударом (красная рамка)'),
          value: showDanger,
          onChanged: (v) => setState(() => showDanger = v),
        ),
        Wrap(spacing: 6, runSpacing: 6, children: [
          ChoiceChip(
            label: const Text('Двигать как угодно'),
            selected: free && brush == null,
            onSelected: (_) => setState(() {
              free = true;
              brush = null;
              selected = null;
              targets = {};
            }),
          ),
          ChoiceChip(
            label: Text('По правилам · ход ${playerNamesGen[pos.turn]}'),
            selected: !free && brush == null,
            onSelected: (_) => setState(() {
              free = false;
              brush = null;
              selected = null;
              targets = {};
            }),
          ),
        ]),
        const SizedBox(height: 8),
        const Text('Чья очередь', style: W.small),
        Wrap(spacing: 6, children: [
          for (var p = 0; p < 4; p++)
            if (!pos.out[p])
              ChoiceChip(
                avatar: CircleAvatar(backgroundColor: armyColors[p], radius: 6),
                label: Text(playerNames[p]),
                selected: pos.turn == p,
                onSelected: (_) => setState(() {
                  pos.turn = p;
                  selected = null;
                  targets = {};
                }),
              ),
        ]),
        const SizedBox(height: 8),
        SegmentedButton<Mode4>(
          segments: const [
            ButtonSegment(value: Mode4.ffa, label: Text('Каждый за себя')),
            ButtonSegment(value: Mode4.teams, label: Text('2 на 2')),
          ],
          selected: {pos.mode},
          onSelectionChanged: (s) {
            pos.mode = s.first;
            if (!variantFits(pos.variant, pos.mode)) pos.variant = Variant4.classic;
            _changed(resetCastle: false);
          },
        ),
        const SizedBox(height: 6),
        Wrap(spacing: 6, children: [
          for (final v in Variant4.values.where((v) => variantFits(v, pos.mode)))
            ChoiceChip(
              label: Text(variantNames[v]!),
              selected: pos.variant == v,
              onSelected: (_) {
                pos.variant = v;
                _changed();
              },
            ),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          const Text('Глубина: ', style: W.small),
          Expanded(
            child: SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 800, label: Text('Быстро')),
                ButtonSegment(value: 1600, label: Text('Обычно')),
                ButtonSegment(value: 4000, label: Text('Глубоко')),
              ],
              selected: {depth.timeMs},
              onSelectionChanged: (s) {
                setState(() => depth = BotLevel('Анализ', 12, s.first, 0));
                _analyse();
              },
            ),
          ),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: OutlinedButton.icon(onPressed: _share, icon: const Icon(Icons.share_outlined, size: 18), label: const Text('Код позиции'))),
          const SizedBox(width: 8),
          Expanded(child: OutlinedButton.icon(onPressed: _paste, icon: const Icon(Icons.content_paste, size: 18), label: const Text('Вставить код'))),
        ]),
        const SizedBox(height: 10),
        const Text('Поставить фигуру (нажми ещё раз, чтобы убрать). Зажми фигуру на доске — удалить.', style: W.small),
        const SizedBox(height: 4),
        _palette(),
      ],
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text('Анализ'),
        actions: [
          IconButton(
            tooltip: 'Отменить',
            onPressed: _undo.isEmpty
                ? null
                : () {
                    pos = _undo.removeLast();
                    _changed(resetCastle: false);
                  },
            icon: const Icon(Icons.undo),
          ),
          IconButton(tooltip: 'Повернуть доску', onPressed: () => setState(() => bottom = (bottom + 1) % 4), icon: const Icon(Icons.rotate_90_degrees_ccw)),
          PopupMenuButton<String>(
            onSelected: (v) {
              switch (v) {
                case 'share':
                  _share();
                  return;
                case 'chat':
                  shareToChat(context, text: '♟ Позиция для разбора\n${pos.toCode()}');
                  return;
                case 'paste':
                  _paste();
                  return;
              }
              _save();
              if (v == 'start') pos = Pos.start(pos.mode, variant: pos.variant);
              if (v == 'kings') {
                pos = Pos(mode: pos.mode, variant: pos.variant);
                for (var p = 0; p < 4; p++) {
                  pos.type[kingStart[p]] = king;
                  pos.owner[kingStart[p]] = p;
                }
              }
              if (v == 'clear') pos = Pos(mode: pos.mode, variant: pos.variant);
              _changed();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'chat', child: Text('Отправить в Winter Chat')),
              PopupMenuItem(value: 'share', child: Text('Скопировать код позиции')),
              PopupMenuItem(value: 'paste', child: Text('Вставить код позиции')),
              PopupMenuItem(value: 'start', child: Text('Начальная расстановка')),
              PopupMenuItem(value: 'kings', child: Text('Только короли')),
              PopupMenuItem(value: 'clear', child: Text('Пустая доска')),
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
              SizedBox(width: 380, child: SingleChildScrollView(padding: const EdgeInsets.all(12), child: panel)),
            ]);
          }
          return ListView(padding: const EdgeInsets.all(8), children: [
            AspectRatio(aspectRatio: 1, child: board),
            const SizedBox(height: 8),
            panel,
          ]);
        }),
      ),
    );
  }
}
