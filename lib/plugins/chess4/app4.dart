import 'dart:async';

import 'package:flutter/material.dart';

import '../common/ui.dart';
import 'achievements4.dart';
import 'analysis4.dart';
import 'board4.dart';
import 'bot.dart';
import 'lessons4.dart';
import 'online4.dart';
import 'puzzles4.dart';
import 'review4.dart';
import 'rules.dart';
import 'store4.dart';

export 'analysis4.dart' show Chess4Analysis;

/// Кто сидит за цветом.
enum Seat { me, human, easy, medium, strong, master }

extension SeatX on Seat {
  bool get isBot => index >= Seat.easy.index;
  BotLevel get level => botLevels[index - Seat.easy.index];
  String get label => switch (this) {
        Seat.me => 'Ты',
        Seat.human => 'Человек',
        Seat.easy => 'Бот: лёгкий',
        Seat.medium => 'Бот: средний',
        Seat.strong => 'Бот: сильный',
        Seat.master => 'Бот: мастер',
      };
}

/// Контроль времени: (название, минут, прибавка секунд).
const clockOptions = [
  ('Без часов', 0, 0),
  ('1 мин + 10 с', 1, 10),
  ('3 мин + 5 с', 3, 5),
  ('5 мин + 5 с', 5, 5),
  ('10 мин + 10 с', 10, 10),
];

String clockText(int ms) {
  if (ms <= 0) return '0:00';
  final s = (ms / 1000).ceil();
  if (ms < 20000) return '0:${(ms ~/ 1000).toString().padLeft(2, '0')}.${(ms % 1000) ~/ 100}';
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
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
              'Побеждает тот, у кого больше очков. За взятие: пешка 1, конь 3, слон 5, ладья 5, ферзь 9, ферзь из пешки 1. Мат сопернику +20, пат себе +20. Пешка превращается в ферзя на своей 8-й горизонтали — в центре доски, такой ферзь стоит всего 1 очко. Выбывшие (мат, пат, сдались, кончилось время) становятся серыми: их фигуры можно бить, но очков они не дают.',
              style: W.body,
            ),
            SizedBox(height: 14),
            Text('Царь горы', style: W.h2),
            Text('Кто первым поставит своего короля на одну из 4 центральных клеток — сразу побеждает (в «2 на 2» — вся команда).', style: W.body),
            SizedBox(height: 14),
            Text('Шахматы 960', style: W.h2),
            Text('Фигуры первой линии перемешаны (у всех одинаково, слоны на разных цветах, король между ладьями). Рокировки нет.', style: W.body),
            SizedBox(height: 14),
            Text('Crazyhouse (2 на 2)', style: W.h2),
            Text('Взятые фигуры уходят в запас союзнику. Вместо обычного хода можно выставить фигуру из своего запаса на любую пустую клетку: нажми фигуру в запасе, потом клетку. Пешку нельзя ставить на свою первую линию и туда, где она превращается.', style: W.body),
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
  Variant4 variant = Variant4.classic;
  int clock = 0;
  final seats = [Seat.me, Seat.medium, Seat.medium, Seat.medium];
  bool rotate = true;
  Stats4? stats;

  Set<String> daily = {};

  @override
  void initState() {
    super.initState();
    Look4.load();
    _loadStats();
  }

  Future<void> _loadStats() async {
    final s = await Chess4Store.stats();
    final d = await Chess4Store.dailyDays();
    if (mounted) {
      setState(() {
        stats = s;
        daily = d;
      });
    }
  }

  Future<void> _go(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    _loadStats();
  }

  @override
  Widget build(BuildContext context) {
    final humans = seats.where((s) => !s.isBot).length;
    final st = stats;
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
              WCard(
                padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Icon(Icons.emoji_events_outlined, color: W.accent),
                    const SizedBox(width: 8),
                    Expanded(child: Text(st == null ? 'Рейтинг…' : 'Рейтинг против ботов: ${st.rating}', style: W.h2)),
                  ]),
                  if (st != null && st.played > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text('Партий ${st.played} · побед ${st.wins} · ничьих ${st.draws} · лучший ${st.best}', style: W.small),
                    ),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 6, children: [
                    OutlinedButton.icon(onPressed: () => _go(const Games4Screen()), icon: const Icon(Icons.history), label: const Text('Мои партии')),
                    OutlinedButton.icon(onPressed: () => _go(const Puzzles4Screen()), icon: const Icon(Icons.extension_outlined), label: const Text('Задачи')),
                    OutlinedButton.icon(onPressed: () => _go(const Online4Lobby()), icon: const Icon(Icons.public), label: const Text('По сети')),
                    OutlinedButton.icon(onPressed: () => _go(const Lessons4Screen()), icon: const Icon(Icons.school_outlined), label: const Text('Уроки')),
                    OutlinedButton.icon(onPressed: () => _go(const Achievements4Screen()), icon: const Icon(Icons.military_tech_outlined), label: const Text('Достижения')),
                    OutlinedButton.icon(onPressed: () => _go(const Look4Screen()), icon: const Icon(Icons.palette_outlined), label: const Text('Вид доски')),
                  ]),
                ]),
              ),
              const SizedBox(height: 8),
              _DailyTile(
                done: daily.contains(dayKey4(DateTime.now())),
                streak: Chess4Store.streakOf(daily, dayKey4(DateTime.now())),
                onTap: () => _go(Puzzle4Screen(index: dailyIndex(DateTime.now()), daily: true)),
              ),
              const SizedBox(height: 16),
              const Text('Режим', style: W.h2),
              const SizedBox(height: 8),
              SegmentedButton<Mode4>(
                segments: const [
                  ButtonSegment(value: Mode4.ffa, icon: Icon(Icons.person_outline), label: Text('Каждый сам за себя')),
                  ButtonSegment(value: Mode4.teams, icon: Icon(Icons.groups_outlined), label: Text('2 на 2')),
                ],
                selected: {mode},
                onSelectionChanged: (s) => setState(() {
                  mode = s.first;
                  if (!variantFits(variant, mode)) variant = Variant4.classic;
                }),
              ),
              const SizedBox(height: 6),
              Text(
                mode == Mode4.ffa ? 'Очки за взятия и маты, побеждает тот, у кого больше очков.' : 'Красные + жёлтые против синих + зелёных. Мат любому сопернику — победа.',
                style: W.small,
              ),
              const SizedBox(height: 14),
              const Text('Разновидность', style: W.h2),
              const SizedBox(height: 8),
              Wrap(spacing: 8, children: [
                for (final v in Variant4.values)
                  if (variantFits(v, mode)) ChoiceChip(label: Text(variantNames[v]!), selected: variant == v, onSelected: (_) => setState(() => variant = v)),
              ]),
              if (variant != Variant4.classic)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    switch (variant) {
                      Variant4.koth => 'Король в центре доски — сразу победа.',
                      Variant4.crazy => 'Взятые фигуры уходят союзнику — их можно выставить на доску.',
                      _ => 'Первая линия перемешана, рокировки нет.',
                    },
                    style: W.small,
                  ),
                ),
              if (mode == Mode4.ffa) const Padding(padding: EdgeInsets.only(top: 4), child: Text('Crazyhouse — в режиме «2 на 2».', style: W.small)),
              const SizedBox(height: 14),
              Row(children: [
                const Text('Часы', style: W.h2),
                const Spacer(),
                DropdownButton<int>(
                  value: clock,
                  underline: const SizedBox.shrink(),
                  items: [for (var i = 0; i < clockOptions.length; i++) DropdownMenuItem(value: i, child: Text(clockOptions[i].$1))],
                  onChanged: (v) => setState(() => clock = v ?? 0),
                ),
              ]),
              const SizedBox(height: 10),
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
                        child: Text('${playerNames[p]}${mode == Mode4.teams ? (teamOf(p) == 0 ? ' · команда 1' : ' · команда 2') : ''}', style: W.body),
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
                onPressed: () => _go(Chess4Game(mode: mode, variant: variant, seats: List.of(seats), rotate: rotate && humans > 1, clock: clock)),
                icon: const Icon(Icons.play_arrow),
                label: const Text('Играть'),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => _go(Chess4Analysis(start: Pos.start(mode, variant: variant))),
                icon: const Icon(Icons.analytics_outlined),
                label: const Text('Доска для анализа'),
              ),
              const SizedBox(height: 6),
              const Text('В анализе можно двигать любые фигуры и смотреть лучшие ходы за каждую из сторон.', style: W.small, textAlign: TextAlign.center),
              const SizedBox(height: 4),
              Text(
                seats.where((s) => s == Seat.me).length == 1 && humans == 1 ? 'Партия идёт в рейтинг против ботов.' : 'В рейтинг идут партии, где ты — единственный человек.',
                style: W.small,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DailyTile extends StatelessWidget {
  const _DailyTile({required this.done, required this.streak, required this.onTap});
  final bool done;
  final int streak;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(color: W.surface2, borderRadius: BorderRadius.circular(10), border: Border.all(color: done ? W.good : W.accent)),
          child: Row(children: [
            Text(done ? '✅' : '📅', style: const TextStyle(fontSize: 20)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                done ? 'Задача дня решена · серия $streak ${daysWord(streak)}' : 'Задача дня · +5 в Winter Arc · серия $streak ${daysWord(streak)}',
                style: W.body,
              ),
            ),
            const Icon(Icons.chevron_right, color: W.muted),
          ]),
        ),
      );
}

// ---------------- Общие виджеты партии ----------------

/// Четыре плашки игроков: имя, очки, часы, шах, выбыл.
class PlayerChips4 extends StatelessWidget {
  const PlayerChips4({super.key, required this.pos, required this.names, required this.over, this.clocks, this.thinking = -1});
  final Pos pos;
  final List<String> names;
  final bool over;
  final List<int>? clocks;
  final int thinking;

  @override
  Widget build(BuildContext context) {
    Widget chip(int p) {
      final active = !over && pos.turn == p;
      final out = pos.out[p];
      final ms = clocks?[p];
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          color: active ? armyColors[p].withValues(alpha: 0.18) : W.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: active ? armyColors[p] : W.border, width: active ? 2 : 1),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 10, height: 10, decoration: BoxDecoration(color: out ? armyColors[4] : armyColors[p], shape: BoxShape.circle)),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              thinking == p ? '${names[p]} · думает…' : names[p],
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
              style: TextStyle(
                color: out ? W.muted : W.text,
                fontSize: 12.5,
                fontWeight: active ? FontWeight.w800 : FontWeight.w500,
                decoration: out ? TextDecoration.lineThrough : null,
              ),
            ),
          ),
          if (!out && pos.inCheck(p)) const Padding(padding: EdgeInsets.only(left: 3), child: Text('шах', style: TextStyle(color: W.bad, fontSize: 11, fontWeight: FontWeight.w800))),
          if (pos.mode == Mode4.ffa) ...[
            const SizedBox(width: 5),
            Text('${pos.points[p]}', style: TextStyle(color: armyColors[p], fontWeight: FontWeight.w900, fontSize: 13)),
          ],
          if (ms != null && !out) ...[
            const SizedBox(width: 6),
            Text(
              clockText(ms),
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5, color: ms < 10000 ? W.bad : (active ? W.text : W.muted)),
            ),
          ],
        ]),
      );
    }

    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      childAspectRatio: 5.0,
      mainAxisSpacing: 6,
      crossAxisSpacing: 6,
      children: [for (var p = 0; p < 4; p++) chip(p)],
    );
  }
}

/// Последние ходы цветными точками.
class MovesStrip4 extends StatelessWidget {
  const MovesStrip4({super.key, required this.names, required this.movers});
  final List<String> names;
  final List<int> movers;

  @override
  Widget build(BuildContext context) {
    if (names.isEmpty) return const SizedBox(height: 22);
    final start = names.length > 14 ? names.length - 14 : 0;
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
}

/// Выбор фигуры при превращении («2 на 2»).
Future<int?> askPromo4(BuildContext context, int p) => showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Во что превратить пешку?'),
        content: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            for (final t in [queen, rook, bishop, knight]) InkWell(onTap: () => Navigator.pop(ctx, t), child: SizedBox(width: 52, height: 52, child: Piece4(t, p))),
          ],
        ),
      ),
    );

// ---------------- Партия ----------------

class Chess4Game extends StatefulWidget {
  const Chess4Game({super.key, required this.mode, required this.seats, this.variant = Variant4.classic, this.rotate = false, this.clock = 0});
  final Mode4 mode;
  final Variant4 variant;
  final List<Seat> seats;
  final bool rotate;
  final int clock;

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
  bool showDanger = true;
  bool _saved = false;
  int? _ratingBefore, _ratingAfter;
  int _gen = 0;

  /// Crazyhouse: выбранная фигура из запаса (её ставят на клетку).
  int? placing;

  /// Я поставил двойной мат в этой партии (для достижения).
  bool _doubleMate = false;

  // Часы.
  List<int>? clocks;
  int _incMs = 0;
  DateTime _turnStart = DateTime.now();
  Timer? _ticker;

  bool get timed => widget.clock > 0;
  int get _me => widget.seats.indexOf(Seat.me);
  bool get _rated => _me >= 0 && widget.seats.where((s) => !s.isBot).length == 1;

  @override
  void initState() {
    super.initState();
    _start();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.seats[game.turn].isBot) _botMove();
    });
  }

  @override
  void dispose() {
    _gen++;
    _ticker?.cancel();
    super.dispose();
  }

  void _start() {
    game = Game4.start(widget.mode, variant: widget.variant);
    names.clear();
    movers.clear();
    _saved = false;
    _ratingBefore = _ratingAfter = null;
    legal = game.pos.legalMoves();
    _ticker?.cancel();
    if (timed) {
      final (_, min, inc) = clockOptions[widget.clock];
      clocks = List.filled(4, min * 60000);
      _incMs = inc * 1000;
      _turnStart = DateTime.now();
      _ticker = Timer.periodic(const Duration(milliseconds: 200), (_) => _tick());
    }
  }

  void _newGame() {
    _gen++;
    thinking = false;
    _start();
    _afterChange();
  }

  /// Часы на экране (у того, кто ходит, — с учётом прошедшего времени).
  List<int>? get _shownClocks {
    final c = clocks;
    if (c == null) return null;
    if (game.over) return c;
    final list = List<int>.of(c);
    list[game.turn] -= DateTime.now().difference(_turnStart).inMilliseconds;
    return list;
  }

  void _tick() {
    if (!mounted || game.over || clocks == null) return;
    final left = _shownClocks![game.turn];
    if (left <= 0) {
      final p = game.turn;
      _gen++;
      thinking = false;
      clocks![p] = 0;
      game.drop(p, timeout: true);
      names.add('время');
      movers.add(p);
      _turnStart = DateTime.now();
      _afterChange();
      if (game.over) WidgetsBinding.instance.addPostFrameCallback((_) => _finish());
      return;
    }
    setState(() {});
  }

  bool _isHuman(int p) => !widget.seats[p].isBot;

  int get _bottom {
    final t = game.turn;
    if (widget.rotate && _isHuman(t) && !game.over) return t;
    if (_me >= 0) return _me;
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

  BotLevel _levelFor(int p) {
    final lv = widget.seats[p].level;
    final c = _shownClocks;
    if (c == null) return lv;
    // Под цейтнотом бот думает быстрее.
    final budget = (c[p] ~/ 25).clamp(150, lv.timeMs);
    return BotLevel(lv.name, lv.maxDepth, budget, lv.randomCp);
  }

  Future<void> _botMove() async {
    final gen = ++_gen;
    setState(() => thinking = true);
    final p = game.turn;
    final started = DateTime.now();
    final res = await bestMove(game.pos, p, _levelFor(p));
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
    final mover = game.turn;
    if (clocks != null) {
      clocks![mover] = _shownClocks![mover] + _incMs;
      _turnStart = DateTime.now();
    }
    names.add(game.pos.moveName(m));
    movers.add(mover);
    Sound4.forMove(game.pos, m);
    final logBefore = game.log.length;
    game.play(m);
    if (mover == _me && game.log.skip(logBefore).where((l) => l.startsWith('Мат')).length >= 2) _doubleMate = true;
    placing = null;
    _afterChange();
    if (game.over) WidgetsBinding.instance.addPostFrameCallback((_) => _finish());
  }

  /// Crazyhouse: выбрать фигуру из запаса.
  void _pick(int t) {
    if (game.over || thinking || !_isHuman(game.turn)) return;
    final p = game.turn;
    setState(() {
      selected = null;
      if (placing == t) {
        placing = null;
        targets = {};
      } else {
        placing = t;
        targets = {for (final m in legal) if (isPlace(m) && placeType(m) == t && placePlayer(m) == p) mTo(m)};
      }
    });
  }

  Future<void> _tap(int s) async {
    if (game.over || thinking || !_isHuman(game.turn)) return;
    final p = game.turn;
    if (placing != null) {
      if (targets.contains(s)) {
        _play(mkPlace(p, placing!, s));
        return;
      }
      placing = null;
      targets = {};
    }
    if (selected != null && targets.contains(s)) {
      final options = legal.where((m) => mFrom(m) == selected && mTo(m) == s).toList();
      var m = options.first;
      if (options.length > 1) {
        final promo = await askPromo4(context, p);
        if (promo == null || !mounted || game.turn != p) return;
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
    if (game.history.isEmpty || timed) return;
    _gen++;
    thinking = false;
    do {
      game.undo();
      names.removeLast();
      movers.removeLast();
    } while (game.history.isNotEmpty && !_isHuman(game.turn));
    _saved = false;
    _afterChange();
  }

  Future<void> _resign() async {
    final p = _me >= 0 && !game.pos.out[_me] ? _me : game.turn;
    if (!_isHuman(p)) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Сдаться за ${playerNamesGen[p]}?'),
        content: Text(game.mode == Mode4.teams ? 'Команда проиграет.' : 'Фигуры станут серыми, очки останутся.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Нет')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Сдаться')),
        ],
      ),
    );
    if (ok != true || !mounted || game.over) return;
    _gen++;
    thinking = false;
    game.drop(p, timeout: false);
    names.add('сдались');
    movers.add(p);
    _turnStart = DateTime.now();
    _afterChange();
    if (game.over) WidgetsBinding.instance.addPostFrameCallback((_) => _finish());
  }

  SavedGame4 _record(String id) => SavedGame4(
        id: id,
        date: DateTime.now(),
        mode: game.mode,
        variant: game.pos.variant,
        startCode: game.startCode,
        moves: List.of(game.moves),
        seats: [for (final s in widget.seats) s.label],
        result: game.result,
        winners: List.of(game.winners),
        points: game.pos.points.toList(),
        me: _me,
        clock: timed ? clockOptions[widget.clock].$1 : '',
      );

  /// Конец партии: сохранить, посчитать рейтинг, показать итог.
  Future<void> _finish() async {
    if (!_saved) {
      _saved = true;
      _ticker?.cancel();
      await Chess4Store.addGame(_record('${DateTime.now().millisecondsSinceEpoch}'));
      if (_rated) {
        final before = (await Chess4Store.stats()).rating;
        final st = await Chess4Store.record(
          mode: game.mode,
          me: _me,
          ratings: [for (final s in widget.seats) s.isBot ? s.level.rating : 0],
          winners: game.winners,
          points: game.pos.points.toList(),
        );
        _ratingBefore = before;
        _ratingAfter = st.rating;
      }
      if (mounted) Sound4.end();
      await _achievements();
    }
    if (mounted) _showResult();
  }

  Future<void> _achievements() async {
    if (_me < 0 || !mounted) return;
    final won = game.mode == Mode4.teams ? game.winners.contains(_me) : (game.winners.length == 1 && game.winners.first == _me);
    final ids = <String>[if (_doubleMate) 'double'];
    if (_rated) {
      final streak = await Chess4Store.winStreak(won: won);
      final st = await Chess4Store.stats();
      if (won) ids.add('first_win');
      if (st.wins >= 10) ids.add('wins10');
      if (streak >= 3) ids.add('streak3');
    }
    if (won) {
      if (widget.seats.contains(Seat.master)) ids.add('master');
      if (game.mode == Mode4.teams) ids.add('team');
      switch (widget.variant) {
        case Variant4.koth:
          ids.add('koth');
        case Variant4.c960:
          ids.add('c960');
        case Variant4.crazy:
          ids.add('crazy');
        case Variant4.classic:
          break;
      }
      if (widget.clock == 1) ids.add('blitz');
    }
    if (mounted) await unlockAch(context, ids);
  }

  void _showResult() {
    final g = game;
    final delta = _ratingAfter == null ? null : _ratingAfter! - _ratingBefore!;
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
            if (delta != null) ...[
              const SizedBox(height: 10),
              Text('Рейтинг: $_ratingAfter (${delta >= 0 ? '+' : ''}$delta)', style: W.h2.copyWith(color: delta >= 0 ? W.good : W.bad)),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              _openReview();
            },
            child: const Text('Разбор'),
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

  void _openReview() {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => Review4Screen(game: _record('now'))));
  }

  void _openAnalysis() {
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => Chess4Analysis(start: game.pos.copy(), bottom: _bottom)));
  }

  String get _status {
    if (game.over) return game.result;
    final p = game.turn;
    if (thinking) return '${playerNames[p]}: бот думает…';
    final who = widget.seats[p] == Seat.me ? 'Твой ход' : 'Ходят ${playerNames[p].toLowerCase()}';
    return '$who${game.pos.inCheck(p) ? ' · шах!' : ''}';
  }

  @override
  Widget build(BuildContext context) {
    final lastM = game.moves.lastWhere((m) => m > 0, orElse: () => 0);
    final dangerFor = !game.over && _isHuman(game.turn) && showDanger ? game.pos.hanging(game.turn) : const <int>{};
    final board = Board4(
      pos: game.pos,
      bottom: _bottom,
      selected: selected,
      targets: targets,
      lastFrom: lastM == 0 ? null : mFrom(lastM),
      lastTo: lastM == 0 ? null : mTo(lastM),
      arrows: [if (hint != null) hint!],
      danger: dangerFor,
      onTap: _tap,
    );
    final info = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PlayerChips4(pos: game.pos, names: [for (final s in widget.seats) s.label], over: game.over, clocks: _shownClocks, thinking: thinking ? game.turn : -1),
        const SizedBox(height: 8),
        Text(_status, style: W.h2, textAlign: TextAlign.center),
        if (widget.mode == Mode4.teams) const Text('Красные + жёлтые против синих + зелёных', style: W.small, textAlign: TextAlign.center),
        if (widget.variant != Variant4.classic) Text(variantNames[widget.variant]!, style: W.small, textAlign: TextAlign.center),
        if (game.log.isNotEmpty) Text(game.log.last, style: W.small.copyWith(color: W.warn), textAlign: TextAlign.center),
        if (hintText != null) Text(hintText!, style: W.small.copyWith(color: W.good), textAlign: TextAlign.center),
        if (game.pos.variant == Variant4.crazy) ...[
          const SizedBox(height: 6),
          Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 4, children: [
            for (var p = 0; p < 4; p++)
              Reserve4(
                pos: game.pos,
                player: p,
                selected: p == game.turn ? placing : null,
                onPick: !game.over && p == game.turn && _isHuman(p) && !thinking ? _pick : null,
              ),
          ]),
        ],
        const SizedBox(height: 4),
        MovesStrip4(names: names, movers: movers),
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
          if (!timed) IconButton(tooltip: 'Отменить ход', onPressed: game.history.isEmpty ? null : _undo, icon: const Icon(Icons.undo)),
          IconButton(tooltip: 'Анализ позиции', onPressed: _openAnalysis, icon: const Icon(Icons.analytics_outlined)),
          PopupMenuButton<String>(
            onSelected: (v) {
              switch (v) {
                case 'new':
                  _newGame();
                case 'resign':
                  _resign();
                case 'stop':
                  setState(() => game.stopByPoints());
                  _finish();
                case 'danger':
                  setState(() => showDanger = !showDanger);
                case 'review':
                  _openReview();
                case 'rules':
                  showRules4(context);
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'new', child: Text('Начать заново')),
              if (!game.over) const PopupMenuItem(value: 'resign', child: Text('Сдаться')),
              if (widget.mode == Mode4.ffa && !game.over) const PopupMenuItem(value: 'stop', child: Text('Закончить и посчитать очки')),
              CheckedPopupMenuItem(value: 'danger', checked: showDanger, child: const Text('Показывать фигуры под ударом')),
              const PopupMenuItem(value: 'review', child: Text('Разбор партии')),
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
              SizedBox(width: 340, child: Padding(padding: const EdgeInsets.all(12), child: SingleChildScrollView(child: info))),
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
