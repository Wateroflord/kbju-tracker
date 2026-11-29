import 'dart:async';

import 'package:flutter/material.dart';

import '../common/ui.dart';
import 'board4.dart';
import 'bot.dart';
import 'rules.dart';

/// Кто сидит за цветом.
enum Seat { me, human, easy, medium, strong }

extension on Seat {
  bool get isBot => index >= Seat.easy.index;
  BotLevel get level => botLevels[index - Seat.easy.index];
  String get label => switch (this) {
        Seat.me => 'Ты',
        Seat.human => 'Человек',
        Seat.easy => 'Бот: лёгкий',
        Seat.medium => 'Бот: средний',
        Seat.strong => 'Бот: сильный',
      };
}


void showRules4(BuildContext context) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (_) => SafeArea(
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.75,
        builder: (_, sc) => ListView(
          controller: sc,
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
          children: const [
            Text('Шахматы на четверых', style: W.h1),
            SizedBox(height: 10),
            Text(
              'Доска 14×14 без углов. Красные снизу, синие слева, жёлтые сверху, зелёные справа. Ходят по часовой стрелке: красные → синие → жёлтые → зелёные. Фигуры ходят как в обычных шахматах, есть рокировка, взятия на проходе нет.',
              style: W.body,
            ),
            SizedBox(height: 14),
            Text('2 на 2', style: W.h2),
            Text(
              'Союзник сидит напротив: красные + жёлтые против синих + зелёных. Фигуры союзника бить нельзя. Мат любому из соперников — победа команды. Пешка превращается на 11-й горизонтали (можно выбрать фигуру). Пат — ничья.',
              style: W.body,
            ),
            SizedBox(height: 14),
            Text('Каждый сам за себя (FFA)', style: W.h2),
            Text(
              'Побеждает тот, у кого больше очков. За взятие: пешка 1, конь 3, слон 5, ладья 5, ферзь 9, ферзь из пешки 1. Мат сопернику +20, пат себе +20. Пешка превращается в ферзя на своей 8-й горизонтали — в центре доски, такой ферзь стоит всего 1 очко. Выбывшие фигуры становятся серыми: их можно бить, но очков они не дают. Шах королю могут давать сразу двое.',
              style: W.body,
            ),
          ],
        ),
      ),
    ),
  );
}

// ---------------- Настройка партии ----------------

class Chess4Setup extends StatefulWidget {
  const Chess4Setup({super.key});

  @override
  State<Chess4Setup> createState() => _Chess4SetupState();
}

class _Chess4SetupState extends State<Chess4Setup> {
  Mode4 mode = Mode4.ffa;
  final seats = [Seat.me, Seat.medium, Seat.medium, Seat.medium];
  bool rotate = true;

  @override
  Widget build(BuildContext context) {
    final humans = seats.where((s) => !s.isBot).length;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Шахматы на четверых'),
        actions: [IconButton(tooltip: 'Правила', icon: const Icon(Icons.help_outline), onPressed: () => showRules4(context))],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const Text('Режим', style: W.h2),
              const SizedBox(height: 8),
              SegmentedButton<Mode4>(
                segments: const [
                  ButtonSegment(value: Mode4.ffa, icon: Icon(Icons.person_outline), label: Text('Каждый сам за себя')),
                  ButtonSegment(value: Mode4.teams, icon: Icon(Icons.groups_outlined), label: Text('2 на 2')),
                ],
                selected: {mode},
                onSelectionChanged: (s) => setState(() => mode = s.first),
              ),
              const SizedBox(height: 6),
              Text(
                mode == Mode4.ffa ? 'Очки за взятия и маты, побеждает тот, у кого больше очков.' : 'Красные + жёлтые против синих + зелёных. Мат любому сопернику — победа.',
                style: W.small,
              ),
              const SizedBox(height: 18),
              const Text('Кто играет', style: W.h2),
              const SizedBox(height: 4),
              for (var p = 0; p < 4; p++)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: WCard(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    child: Row(children: [
                      Container(width: 14, height: 14, decoration: BoxDecoration(color: armyColors[p], shape: BoxShape.circle)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '${playerNames[p]}${mode == Mode4.teams ? (teamOf(p) == 0 ? ' · команда 1' : ' · команда 2') : ''}',
                          style: W.body,
                        ),
                      ),
                      DropdownButton<Seat>(
                        value: seats[p],
                        underline: const SizedBox.shrink(),
                        items: [for (final s in Seat.values) DropdownMenuItem(value: s, child: Text(s.label))],
                        onChanged: (v) => setState(() {
                          if (v == null) return;
                          // «Ты» — только за один цвет.
                          if (v == Seat.me) {
                            for (var i = 0; i < 4; i++) {
                              if (seats[i] == Seat.me) seats[i] = Seat.human;
                            }
                          }
                          seats[p] = v;
                        }),
                      ),
                    ]),
                  ),
                ),
              if (humans > 1)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Поворачивать доску к тому, кто ходит'),
                  subtitle: const Text('Удобно, когда играете вдвоём-вчетвером на одном устройстве', style: W.small),
                  value: rotate,
                  onChanged: (v) => setState(() => rotate = v),
                ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => Chess4Game(mode: mode, seats: List.of(seats), rotate: rotate && humans > 1))),
                icon: const Icon(Icons.play_arrow),
                label: const Text('Играть'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => Chess4Analysis(start: Pos.start(mode)))),
                icon: const Icon(Icons.analytics_outlined),
                label: const Text('Доска для анализа'),
              ),
              const SizedBox(height: 6),
              const Text('В анализе можно двигать любые фигуры и смотреть лучший ход за каждую из сторон.', style: W.small, textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------- Партия ----------------

class Chess4Game extends StatefulWidget {
  const Chess4Game({super.key, required this.mode, required this.seats, this.rotate = false});
  final Mode4 mode;
  final List<Seat> seats;
  final bool rotate;

  @override
  State<Chess4Game> createState() => _Chess4GameState();
}

class _Chess4GameState extends State<Chess4Game> {
  late Game4 game;
  final names = <String>[];
  final movers = <int>[];
  int? selected;
  Set<int> targets = {};
  List<int> legal = [];
  Arrow4? hint;
  String? hintText;
  bool thinking = false;
  bool hinting = false;
  int _gen = 0;

  @override
  void initState() {
    super.initState();
    game = Game4.start(widget.mode);
    legal = game.pos.legalMoves();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.seats[game.turn].isBot) _botMove();
    });
  }

  @override
  void dispose() {
    _gen++;
    super.dispose();
  }

  void _newGame() {
    _gen++;
    game = Game4.start(widget.mode);
    names.clear();
    movers.clear();
    _afterChange();
  }

  bool _isHuman(int p) => !widget.seats[p].isBot;

  int get _bottom {
    final t = game.turn;
    if (widget.rotate && _isHuman(t) && !game.over) return t;
    final me = widget.seats.indexOf(Seat.me);
    if (me >= 0) return me;
    final h = [0, 1, 2, 3].where(_isHuman).toList();
    return h.isEmpty ? red : h.first;
  }

  void _afterChange() {
    selected = null;
    targets = {};
    hint = null;
    hintText = null;
    legal = game.over ? const [] : game.pos.legalMoves();
    if (mounted) setState(() {});
    if (!game.over && widget.seats[game.turn].isBot) _botMove();
  }

  Future<void> _botMove() async {
    final gen = ++_gen;
    setState(() => thinking = true);
    final p = game.turn;
    final started = DateTime.now();
    final res = await bestMove(game.pos, p, widget.seats[p].level);
    final wait = 450 - DateTime.now().difference(started).inMilliseconds;
    if (wait > 0) await Future<void>.delayed(Duration(milliseconds: wait));
    if (!mounted || gen != _gen) return;
    thinking = false;
    if (res.move == 0 || game.over || game.turn != p) {
      setState(() {});
      return;
    }
    _play(res.move);
  }

  void _play(int m) {
    names.add(game.pos.moveName(m));
    movers.add(game.turn);
    game.play(m);
    _afterChange();
    if (game.over) WidgetsBinding.instance.addPostFrameCallback((_) => _showResult());
  }

  Future<void> _tap(int s) async {
    if (game.over || thinking || !_isHuman(game.turn)) return;
    final p = game.turn;
    if (selected != null && targets.contains(s)) {
      final options = legal.where((m) => mFrom(m) == selected && mTo(m) == s).toList();
      var m = options.first;
      if (options.length > 1) {
        final promo = await _askPromo(p);
        if (promo == null) return;
        m = options.firstWhere((x) => mPromo(x) == promo, orElse: () => options.first);
      }
      _play(m);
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

  Future<int?> _askPromo(int p) => showDialog<int>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Во что превратить пешку?'),
          content: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              for (final t in [queen, rook, bishop, knight])
                InkWell(onTap: () => Navigator.pop(ctx, t), child: SizedBox(width: 52, height: 52, child: Piece4(t, p))),
            ],
          ),
        ),
      );

  Future<void> _hint() async {
    if (game.over || !_isHuman(game.turn) || hinting) return;
    final gen = _gen;
    setState(() => hinting = true);
    final p = game.turn;
    final res = await bestMove(game.pos, p, hintLevel);
    if (!mounted) return;
    if (gen != _gen || game.turn != p) {
      setState(() => hinting = false);
      return;
    }
    setState(() {
      hinting = false;
      if (res.move == 0) return;
      hint = Arrow4(mFrom(res.move), mTo(res.move), const Color(0xFF2ECC71));
      hintText = 'Подсказка: ${game.pos.moveName(res.move)} (${res.scoreText})';
    });
  }

  void _undo() {
    if (game.history.isEmpty) return;
    _gen++;
    thinking = false;
    // Откатываем до хода человека.
    do {
      game.undo();
      names.removeLast();
      movers.removeLast();
    } while (game.history.isNotEmpty && !_isHuman(game.turn));
    _afterChange();
  }

  void _showResult() {
    if (!mounted) return;
    final g = game;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(g.mode == Mode4.teams ? (g.winners.isEmpty ? 'Ничья' : 'Партия окончена') : 'Итоги'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(g.result, style: W.body),
            if (g.mode == Mode4.ffa) ...[
              const SizedBox(height: 10),
              for (final (i, p) in g.ranking().indexed)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(children: [
                    Text('${i + 1}. ', style: W.body),
                    Container(width: 12, height: 12, decoration: BoxDecoration(color: armyColors[p], shape: BoxShape.circle)),
                    const SizedBox(width: 6),
                    Expanded(child: Text('${playerNames[p]} — ${widget.seats[p].label}', style: W.body)),
                    Text('${g.pos.points[p]}', style: W.h2),
                  ]),
                ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              _openAnalysis();
            },
            child: const Text('Анализ'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              _newGame();
            },
            child: const Text('Ещё партию'),
          ),
        ],
      ),
    );
  }

  void _openAnalysis() {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => Chess4Analysis(start: game.pos.copy(), bottom: _bottom)));
  }

  String get _status {
    if (game.over) return game.result;
    final p = game.turn;
    final who = widget.seats[p] == Seat.me ? 'Твой ход' : 'Ходят ${playerNames[p].toLowerCase()}';
    final check = game.pos.inCheck(p) ? ' · шах!' : '';
    if (thinking) return '${playerNames[p]}: бот думает…';
    return '$who$check';
  }

  Widget _players() {
    final pos = game.pos;
    Widget chip(int p) {
      final active = !game.over && game.turn == p;
      final out = pos.out[p];
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: active ? armyColors[p].withValues(alpha: 0.18) : W.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: active ? armyColors[p] : W.border, width: active ? 2 : 1),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 10, height: 10, decoration: BoxDecoration(color: out ? armyColors[4] : armyColors[p], shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              widget.seats[p].label,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: out ? W.muted : W.text, fontSize: 12.5, fontWeight: active ? FontWeight.w800 : FontWeight.w500, decoration: out ? TextDecoration.lineThrough : null),
            ),
          ),
          if (game.mode == Mode4.ffa) ...[
            const SizedBox(width: 6),
            Text('${pos.points[p]}', style: TextStyle(color: armyColors[p], fontWeight: FontWeight.w900, fontSize: 13)),
          ],
          if (!out && pos.inCheck(p)) const Padding(padding: EdgeInsets.only(left: 4), child: Text('шах', style: TextStyle(color: W.bad, fontSize: 11, fontWeight: FontWeight.w800))),
        ]),
      );
    }

    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      childAspectRatio: 5.2,
      mainAxisSpacing: 6,
      crossAxisSpacing: 6,
      children: [for (var p = 0; p < 4; p++) chip(p)],
    );
  }

  Widget _movesStrip() {
    if (names.isEmpty) return const SizedBox(height: 22);
    final start = names.length > 12 ? names.length - 12 : 0;
    return SizedBox(
      height: 22,
      child: ListView(
        scrollDirection: Axis.horizontal,
        reverse: true,
        children: [
          for (var i = names.length - 1; i >= start; i--)
            Padding(
              padding: const EdgeInsets.only(left: 10),
              child: Row(children: [
                Container(width: 8, height: 8, decoration: BoxDecoration(color: armyColors[movers[i]], shape: BoxShape.circle)),
                const SizedBox(width: 4),
                Text(names[i], style: const TextStyle(fontSize: 12, color: W.muted)),
              ]),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final lastM = game.moves.isEmpty ? null : game.moves.last;
    final board = Board4(
      pos: game.pos,
      bottom: _bottom,
      selected: selected,
      targets: targets,
      lastFrom: lastM == null ? null : mFrom(lastM),
      lastTo: lastM == null ? null : mTo(lastM),
      arrows: [if (hint != null) hint!],
      onTap: _tap,
    );
    final info = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _players(),
        const SizedBox(height: 8),
        Text(_status, style: W.h2, textAlign: TextAlign.center),
        if (widget.mode == Mode4.teams)
          const Text('Красные + жёлтые против синих + зелёных', style: W.small, textAlign: TextAlign.center),
        if (game.log.isNotEmpty) Text(game.log.last, style: W.small.copyWith(color: W.warn), textAlign: TextAlign.center),
        if (hintText != null) Text(hintText!, style: W.small.copyWith(color: W.good), textAlign: TextAlign.center),
        const SizedBox(height: 4),
        _movesStrip(),
      ],
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.mode == Mode4.ffa ? 'FFA' : '2 на 2'),
        actions: [
          IconButton(
            tooltip: 'Подсказка',
            onPressed: game.over || !_isHuman(game.turn) || thinking ? null : _hint,
            icon: hinting ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.lightbulb_outline),
          ),
          IconButton(tooltip: 'Отменить ход', onPressed: game.history.isEmpty ? null : _undo, icon: const Icon(Icons.undo)),
          IconButton(tooltip: 'Анализ позиции', onPressed: _openAnalysis, icon: const Icon(Icons.analytics_outlined)),
          PopupMenuButton<String>(
            onSelected: (v) {
              switch (v) {
                case 'new':
                  _newGame();
                case 'stop':
                  setState(() => game.stopByPoints());
                  _showResult();
                case 'rules':
                  showRules4(context);
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'new', child: Text('Начать заново')),
              if (widget.mode == Mode4.ffa && !game.over) const PopupMenuItem(value: 'stop', child: Text('Закончить и посчитать очки')),
              const PopupMenuItem(value: 'rules', child: Text('Правила')),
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
              SizedBox(width: 320, child: Padding(padding: const EdgeInsets.all(12), child: SingleChildScrollView(child: info))),
            ]);
          }
          return Column(children: [
            Padding(padding: const EdgeInsets.fromLTRB(10, 8, 10, 4), child: info),
            Expanded(child: Padding(padding: const EdgeInsets.all(6), child: Center(child: board))),
          ]);
        }),
      ),
    );
  }
}

// ---------------- Анализ ----------------

/// Доска для анализа: двигай любые фигуры, смотри лучший ход за каждую сторону.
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
  final best = <int, SearchResult>{};
  Set<int> shown = {0, 1, 2, 3};
  bool busy = false;
  int _gen = 0;
  Timer? _debounce;
  BotLevel depth = const BotLevel('Анализ', 8, 1300, 0);

  @override
  void initState() {
    super.initState();
    pos = widget.start.copy();
    bottom = widget.bottom;
    _refreshOut();
    _analyse();
  }

  @override
  void dispose() {
    _gen++;
    _debounce?.cancel();
    super.dispose();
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
    if (pos.out[pos.turn]) pos.turn = pos.nextAlive(pos.turn);
  }

  void _changed({bool resetCastle = true}) {
    pos.findKings();
    if (resetCastle) pos.resetCastling();
    _refreshOut();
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

  Future<void> _analyse() async {
    final gen = ++_gen;
    setState(() {
      busy = true;
      best.clear();
    });
    final snapshot = pos.copy();
    final players = [for (var p = 0; p < 4; p++) if (!snapshot.out[p]) p];
    final results = await Future.wait([for (final p in players) bestMove(snapshot, p, depth)]);
    if (!mounted || gen != _gen) return;
    setState(() {
      busy = false;
      for (var i = 0; i < players.length; i++) {
        if (results[i].move != 0) best[players[i]] = results[i];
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

  void _playBest(int p) {
    final r = best[p];
    if (r == null) return;
    _save();
    pos.turn = p;
    pos.make(r.move);
    pos.turn = pos.nextAlive(p);
    _changed(resetCastle: false);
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

  @override
  Widget build(BuildContext context) {
    final arrows = <Arrow4>[
      for (final e in best.entries)
        if (shown.contains(e.key)) Arrow4(mFrom(e.value.move), mTo(e.value.move), armyColors[e.key]),
    ];
    final board = Board4(pos: pos, bottom: bottom, selected: selected, targets: targets, arrows: arrows, onTap: _tap, onLongPress: _longPress);
    final panel = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          const Expanded(child: Text('Лучшие ходы', style: W.h2)),
          if (busy) const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
        ]),
        const SizedBox(height: 4),
        for (var p = 0; p < 4; p++)
          if (!pos.out[p])
            InkWell(
              onTap: () => setState(() => shown.contains(p) ? shown.remove(p) : shown.add(p)),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  Icon(shown.contains(p) ? Icons.visibility : Icons.visibility_off, size: 16, color: armyColors[p]),
                  const SizedBox(width: 6),
                  SizedBox(width: 78, child: Text(playerNames[p], style: TextStyle(color: armyColors[p], fontWeight: pos.turn == p ? FontWeight.w900 : FontWeight.w600))),
                  Expanded(
                    child: Text(
                      best[p] == null ? (busy ? 'считаю…' : 'нет ходов') : '${pos.moveName(best[p]!.move)}  ${best[p]!.scoreText}',
                      style: W.body,
                    ),
                  ),
                  if (best[p] != null)
                    IconButton(
                      tooltip: 'Сыграть этот ход',
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.play_arrow, size: 20),
                      onPressed: () => _playBest(p),
                    ),
                ]),
              ),
            ),
        const Text('Оценка — с точки зрения этой стороны, если бы ходила она. Нажми на строку, чтобы скрыть стрелку.', style: W.small),
        const SizedBox(height: 10),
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
            _changed(resetCastle: false);
          },
        ),
        const SizedBox(height: 8),
        Row(children: [
          const Text('Глубина: ', style: W.small),
          Expanded(
            child: SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 700, label: Text('Быстро')),
                ButtonSegment(value: 1300, label: Text('Обычно')),
                ButtonSegment(value: 3500, label: Text('Глубоко')),
              ],
              selected: {depth.timeMs},
              onSelectionChanged: (s) {
                setState(() => depth = BotLevel('Анализ', 10, s.first, 0));
                _analyse();
              },
            ),
          ),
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
              _save();
              if (v == 'start') pos = Pos.start(pos.mode);
              if (v == 'kings') {
                pos = Pos(mode: pos.mode);
                for (var p = 0; p < 4; p++) {
                  pos.type[kingStart[p]] = king;
                  pos.owner[kingStart[p]] = p;
                }
              }
              if (v == 'clear') pos = Pos(mode: pos.mode);
              _changed();
            },
            itemBuilder: (_) => const [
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
              SizedBox(width: 360, child: SingleChildScrollView(padding: const EdgeInsets.all(12), child: panel)),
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
