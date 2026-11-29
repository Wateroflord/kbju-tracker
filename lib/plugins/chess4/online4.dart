import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../../arc/arc_service.dart';
import '../../games/games_service.dart' show Friend, GamesError, GamesService;
import '../../kbju_app.dart';
import '../../screens/arc_screen.dart';
import '../common/ui.dart';
import '../shell.dart';
import 'achievements4.dart';
import 'app4.dart' show MovesStrip4, PlayerChips4, askPromo4, clockOptions, showRules4;
import 'board4.dart';
import 'bot.dart';
import 'review4.dart';
import 'rules.dart';
import 'store4.dart';
import 'tourn4.dart';

// ---------------- Сервер ----------------

/// Место за столом: друг (u), бот (bot 0..3) или свободно.
class Seat4 {
  const Seat4({this.u = '', this.name = '', this.bot = -1});
  final String u, name;
  final int bot;
  bool get free => u.isEmpty && bot < 0;
  bool get isBot => bot >= 0;

  factory Seat4.fromJson(Map j) => Seat4(u: '${j['u'] ?? ''}', name: '${j['name'] ?? ''}', bot: (j['bot'] as num?)?.toInt() ?? -1);
}

/// Стол на сервере Winter Chat.
class Table4 {
  Table4(this.j)
      : id = '${j['id']}',
        host = '${j['host'] ?? ''}',
        status = '${j['status'] ?? ''}',
        seq = (j['seq'] as num?)?.toInt() ?? 0,
        result = '${j['result'] ?? ''}',
        seats = [for (final s in (j['seats'] as List? ?? const [])) Seat4.fromJson(s as Map)],
        state = Map<String, dynamic>.from(j['state'] as Map? ?? const {}),
        winners = [for (final w in (j['winners'] as List? ?? const [])) (w as num).toInt()],
        rematch = '${j['rematch'] ?? ''}',
        tournament = '${j['tournament'] ?? ''}',
        round = (j['round'] as num?)?.toInt() ?? 0,
        watching = {for (final w in (j['watching'] as List? ?? const [])) '$w'},
        chat = [
          for (final c in (j['chat'] as List? ?? const []).whereType<Map>())
            (u: '${c['u'] ?? ''}', name: '${c['name'] ?? ''}', text: '${c['text'] ?? ''}', at: (c['at'] as num?)?.toInt() ?? 0),
        ];

  final Map j;
  final String id, host, status, result, rematch, tournament;
  final int round;
  final Set<String> watching;
  final List<({String u, String name, String text, int at})> chat;
  final int seq;
  final List<Seat4> seats;
  final Map<String, dynamic> state;
  final List<int> winners;

  bool get open => status == 'open';
  bool get playing => status == 'playing';
  bool get done => status == 'done';
  String get start => '${state['start'] ?? ''}';
  List<int> get moves => [for (final m in (state['moves'] as List? ?? const [])) (m as num).toInt()];
  int get turn => (state['turn'] as num?)?.toInt() ?? 0;
  Mode4 get mode => (state['mode'] as num?)?.toInt() == 1 ? Mode4.teams : Mode4.ffa;
  Variant4 get variant => Variant4.values[((state['variant'] as num?)?.toInt() ?? 0).clamp(0, Variant4.values.length - 1)];
  List<int>? get clocks {
    final c = state['clocks'];
    if (c is! List || c.length != 4) return null;
    return [for (final x in c) (x as num).toInt()];
  }

  int get turnAt => (state['turnAt'] as num?)?.toInt() ?? 0;
  String get clock => '${state['clock'] ?? ''}';
  int seatOf(String user) => seats.indexWhere((s) => s.u == user);
  int get freeSeats => seats.where((s) => s.free).length;

  String get about {
    final m = mode == Mode4.ffa ? 'FFA' : '2 на 2';
    final v = variant == Variant4.classic ? '' : ' · ${variantNames[variant]}';
    final c = clock.isEmpty ? '' : ' · $clock';
    return '$m$v$c';
  }

  String names(String me) => [for (final s in seats) if (s.u.isNotEmpty && s.u != me) s.name].join(', ');
  String get allNames => [for (final s in seats) if (s.u.isNotEmpty) s.name].join(', ');
}

class TopRow4 {
  const TopRow4(this.user, this.name, this.rating, this.played, this.wins);
  final String user, name;
  final int rating, played, wins;
}

class Online4 {
  Online4._();
  static final I = Online4._();

  ArcService get _arc => ArcService.I;
  bool get connected => _arc.connected;
  String get me => _arc.userId;

  /// Разница часов сервера и телефона (мс).
  int _offset = 0;
  int _bestRtt = 1 << 30;
  int get now => DateTime.now().millisecondsSinceEpoch + _offset;

  Map<String, String> get _h => {'Authorization': _arc.token, 'Content-Type': 'application/json'};
  Uri _u(String path) => Uri.parse('${_arc.server}$path');

  Future<dynamic> _req(String method, String path, [Map<String, dynamic>? body]) async {
    final t0 = DateTime.now().millisecondsSinceEpoch;
    http.Response r;
    try {
      final f = method == 'GET' ? http.get(_u(path), headers: _h) : http.post(_u(path), headers: _h, body: jsonEncode(body ?? const {}));
      r = await f.timeout(const Duration(seconds: 15));
    } on TimeoutException {
      throw const GamesError('Сервер не отвечает — ноутбук с сервером выключен?');
    } on SocketException {
      throw const GamesError('Нет связи с сервером');
    } on http.ClientException {
      throw const GamesError('Нет связи с сервером');
    }
    final t1 = DateTime.now().millisecondsSinceEpoch;
    dynamic j;
    try {
      j = jsonDecode(utf8.decode(r.bodyBytes));
    } catch (_) {}
    if (r.statusCode == 401) throw const GamesError('Вход устарел — войди заново в Winter Arc');
    if (r.statusCode == 404 && (j is! Map || j['message'] == null || '${j['message']}'.contains('found'))) {
      throw const GamesError('На сервере нет шахмат на четверых — обнови сервер Winter Chat через Winter Hub');
    }
    if (r.statusCode >= 300) {
      final m = j is Map ? '${j['message'] ?? ''}' : '';
      throw GamesError(m.isNotEmpty ? m : 'Ошибка сервера (${r.statusCode})');
    }
    if (j is Map && j['now'] is num) {
      final rtt = t1 - t0;
      if (rtt <= _bestRtt + 150) {
        _bestRtt = rtt < _bestRtt ? rtt : _bestRtt;
        _offset = (j['now'] as num).toInt() - (t0 + t1) ~/ 2;
      }
    }
    return j;
  }

  Future<bool> supported() async {
    final j = await _req('GET', '/api/wc/info');
    return j is Map && j['chess4'] is Map;
  }

  Future<List<Table4>> list() async {
    final j = await _req('GET', '/api/wc/chess4/list');
    return [for (final g in (j['items'] as List? ?? const [])) Table4(g as Map)];
  }

  Table4 _game(dynamic j) => Table4((j as Map)['game'] as Map);

  Future<Table4> get(String id) async => _game(await _req('GET', '/api/wc/chess4/game/$id'));

  Future<Table4> create({
    required Mode4 mode,
    required Variant4 variant,
    required int seat,
    required List<int> bots,
    required int clock,
    required List<String> invite,
  }) async {
    final (label, min, inc) = clockOptions[clock];
    final start = Pos.start(mode, variant: variant).toCode();
    return _game(await _req('POST', '/api/wc/chess4/create', {
      'mode': mode.index,
      'variant': variant.index,
      'start': start,
      'seat': seat,
      'bots': bots,
      'minutes': min,
      'inc': inc,
      'clock': min == 0 ? '' : label,
      'invite': invite,
    }));
  }

  Future<Table4> join(String id, int seat) async => _game(await _req('POST', '/api/wc/chess4/join', {'id': id, 'seat': seat}));
  Future<Table4> startGame(String id) async => _game(await _req('POST', '/api/wc/chess4/start', {'id': id}));
  Future<void> leave(String id) async {
    await _req('POST', '/api/wc/chess4/leave', {'id': id});
  }

  /// Отправить ход. Следующего игрока, очки и итог считает приложение по тем же правилам.
  Future<Table4> move(Table4 t, int move) async {
    final g = replayGame(t.start, [...t.moves, move]);
    if (g == null) throw const GamesError('Ход не подходит к позиции — обнови партию');
    return _game(await _req('POST', '/api/wc/chess4/move', {
      'id': t.id,
      'seq': t.seq,
      'move': move,
      'next': g.turn,
      'out': [for (var p = 0; p < 4; p++) if (g.pos.out[p]) p],
      'points': g.pos.points.toList(),
      'over': g.over,
      'result': g.result,
      'winners': g.winners,
    }));
  }

  /// Сообщение или эмодзи за столом.
  Future<Table4> say(String id, String text) async => _game(await _req('POST', '/api/wc/chess4/say', {'id': id, 'text': text}));

  /// Реванш тем же составом (новая начальная позиция — для «960»).
  Future<Table4> rematch(Table4 t) async {
    final start = Pos.start(t.mode, variant: t.variant).toCode();
    return _game(await _req('POST', '/api/wc/chess4/rematch', {'id': t.id, 'start': start}));
  }

  // ---------- турниры ----------

  Future<List<Tourn4>> tourns() async {
    final j = await _req('GET', '/api/wc/chess4/tourns');
    return [for (final t in (j['items'] as List? ?? const [])) Tourn4(t as Map)];
  }

  Tourn4 _tourn(dynamic j) => Tourn4((j as Map)['tourn'] as Map);

  Future<Tourn4> tournCreate({
    required String name,
    required Mode4 mode,
    required Variant4 variant,
    required int clock,
    required int rounds,
    required int bot,
    required List<String> invite,
    String chat = '',
  }) async {
    final (label, min, inc) = clockOptions[clock];
    return _tourn(await _req('POST', '/api/wc/chess4/tourn/create', {
      'name': name,
      'mode': mode.index,
      'variant': variant.index,
      'minutes': min,
      'inc': inc,
      'clock': min == 0 ? '' : label,
      'rounds': rounds,
      'bot': bot,
      'starts': [for (var r = 0; r < rounds; r++) Pos.start(mode, variant: variant).toCode()],
      'invite': invite,
      'chat': chat,
    }));
  }

  Future<Tourn4> tournJoin(String id) async => _tourn(await _req('POST', '/api/wc/chess4/tourn/join', {'id': id}));
  Future<Tourn4> tournStart(String id) async => _tourn(await _req('POST', '/api/wc/chess4/tourn/start', {'id': id}));
  Future<void> tournLeave(String id) async {
    await _req('POST', '/api/wc/chess4/tourn/leave', {'id': id});
  }

  Future<List<TopRow4>> top() async {
    final j = await _req('GET', '/api/wc/chess4/top');
    return [
      for (final r in (j['items'] as List? ?? const []).cast<Map>())
        TopRow4('${r['user']}', '${r['name']}', (r['rating'] as num).toInt(), (r['played'] as num).toInt(), (r['wins'] as num).toInt()),
    ];
  }
}

Future<void> _openArc() async {
  await WinterShell.switchTo('kbju');
  for (var i = 0; i < 40 && kbjuNavKey.currentState == null; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  kbjuNavKey.currentState?.push(MaterialPageRoute(builder: (_) => const ArcScreen()));
}

String _seatLabel(Seat4 s, String me) {
  if (s.u == me) return 'Ты';
  if (s.u.isNotEmpty) return s.name;
  if (s.isBot) return const ['Бот: лёгкий', 'Бот: средний', 'Бот: сильный', 'Бот: мастер'][s.bot.clamp(0, 3)];
  return 'свободно';
}

// ---------------- Лобби ----------------

class Online4Lobby extends StatefulWidget {
  const Online4Lobby({super.key});

  @override
  State<Online4Lobby> createState() => _Online4LobbyState();
}

class _Online4LobbyState extends State<Online4Lobby> {
  final svc = Online4.I;
  List<Table4> tables = [];
  List<TopRow4> top = [];
  bool loading = true, supported = true, busy = false;
  String? error;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    ArcService.I.addListener(_arc);
    _load();
    _poll = Timer.periodic(const Duration(seconds: 5), (_) => _load(quiet: true));
  }

  @override
  void dispose() {
    _poll?.cancel();
    ArcService.I.removeListener(_arc);
    super.dispose();
  }

  void _arc() {
    if (mounted) _load();
  }

  Future<void> _load({bool quiet = false}) async {
    if (!svc.connected) {
      if (mounted) setState(() => loading = false);
      return;
    }
    if (!quiet && mounted) setState(() => loading = true);
    try {
      if (!quiet) supported = await svc.supported();
      if (supported) {
        tables = await svc.list();
        if (!quiet || top.isEmpty) top = await svc.top();
      }
      error = null;
    } catch (e) {
      if (!quiet) error = '$e';
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> _go(Table4 t) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => Online4Game(tableId: t.id, initial: t)));
    _load(quiet: true);
  }

  Future<void> _create() async {
    final t = await Navigator.of(context).push<Table4>(MaterialPageRoute(builder: (_) => const NewTable4Screen()));
    if (t != null && mounted) await _go(t);
  }

  @override
  Widget build(BuildContext context) {
    final me = svc.me;
    final invites = tables.where((t) => t.open && t.seatOf(me) < 0).toList();
    final waiting = tables.where((t) => t.open && t.seatOf(me) >= 0).toList();
    final playing = tables.where((t) => t.playing && t.seatOf(me) >= 0).toList();
    final live = tables.where((t) => t.playing && t.seatOf(me) < 0).toList();
    final done = tables.where((t) => t.done && t.seatOf(me) >= 0).toList();
    return Scaffold(
      appBar: AppBar(title: const Text('На четверых по сети'), actions: [
        IconButton(tooltip: 'Правила', onPressed: () => showRules4(context), icon: const Icon(Icons.help_outline)),
        if (svc.connected) IconButton(tooltip: 'Обновить', onPressed: _load, icon: const Icon(Icons.refresh)),
      ]),
      floatingActionButton: svc.connected && supported
          ? FloatingActionButton.extended(onPressed: busy ? null : _create, icon: const Icon(Icons.add), label: const Text('Новый стол'))
          : null,
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 96), children: [
          const Text(
            'Стол на четверых через сервер Winter Chat. Друзьям придёт приглашение в личку Winter Chat, пустые места можно отдать ботам. '
            'В рейтинг друзей идут партии, где за столом хотя бы двое.',
            style: W.small,
          ),
          const SizedBox(height: 12),
          if (!svc.connected)
            WCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Нужен вход на сервер друзей', style: W.h2),
                const SizedBox(height: 4),
                const Text('Войди в Winter Arc в КБЖУ тем же логином и паролем, что в Winter Chat — и возвращайся сюда.', style: W.small),
                const SizedBox(height: 10),
                FilledButton.icon(onPressed: _openArc, icon: const Icon(Icons.login), label: const Text('Открыть Winter Arc')),
              ]),
            )
          else if (loading && tables.isEmpty)
            const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
          else if (!supported)
            const WCard(child: Text('Сервер Winter Chat пока не умеет шахматы на четверых. Обнови сервер на ноутбуке через Winter Hub — и попробуй снова.', style: W.body))
          else ...[
            if (error != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: WCard(borderColor: W.bad, child: Text(error!, style: W.body))),
            WCard(
              onTap: () async {
                await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const Tourns4Screen()));
                _load(quiet: true);
              },
              padding: const EdgeInsets.all(12),
              child: const Row(children: [
                Text('🏟', style: TextStyle(fontSize: 26)),
                SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Турниры друзей', style: W.h2),
                    Text('Несколько партий подряд, таблица очков и итоги в Winter Chat', style: W.small),
                  ]),
                ),
                Icon(Icons.chevron_right, color: W.muted),
              ]),
            ),
            const SizedBox(height: 4),
            if (invites.isNotEmpty) ...[
              const Section('Тебя зовут'),
              for (final t in invites) _row(t, '${t.names(me)} · ${t.about}', 'Свободных мест: ${t.freeSeats}', highlight: true),
            ],
            if (playing.isNotEmpty) ...[
              const Section('Идут'),
              for (final t in playing)
                _row(t, t.about, t.seats[t.turn].u == me ? 'Твой ход ♟' : 'Ходят ${playerNames[t.turn].toLowerCase()} · ${t.names(me)}'),
            ],
            if (live.isNotEmpty) ...[
              const Section('Смотреть, как играют друзья'),
              for (final t in live) _row(t, '👀 ${t.allNames}', '${t.about}${t.tournament.isNotEmpty ? ' · турнир, раунд ${t.round + 1}' : ''}'),
            ],
            if (waiting.isNotEmpty) ...[
              const Section('Ждут игроков'),
              for (final t in waiting) _row(t, t.about, 'Свободных мест: ${t.freeSeats}${t.host == me ? ' · можно начать с ботами' : ''}'),
            ],
            if (invites.isEmpty && playing.isEmpty && waiting.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Center(child: Text('Столов пока нет — создай свой кнопкой внизу.', style: W.small, textAlign: TextAlign.center)),
              ),
            if (top.isNotEmpty) ...[
              const Section('Рейтинг друзей'),
              WCard(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Column(children: [
                  for (final (i, r) in top.indexed)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(children: [
                        SizedBox(width: 30, child: Text(i < 3 ? const ['🥇', '🥈', '🥉'][i] : '${i + 1}.', style: W.body)),
                        Expanded(
                          child: Text(r.user == me ? '${r.name} (ты)' : r.name, style: W.body.copyWith(fontWeight: r.user == me ? FontWeight.w800 : FontWeight.w600)),
                        ),
                        Text('${r.played} парт. · ${r.wins} поб.  ', style: W.small),
                        Text('${r.rating}', style: W.h2),
                      ]),
                    ),
                ]),
              ),
            ],
            if (done.isNotEmpty) ...[
              const Section('Сыграно'),
              for (final t in done.take(10)) _row(t, t.about, t.result.isEmpty ? 'Закончена' : t.result),
            ],
          ],
        ]),
      ),
    );
  }

  Widget _row(Table4 t, String title, String sub, {bool highlight = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: WCard(
          onTap: () => _go(t),
          borderColor: highlight ? W.accent : null,
          padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
          child: Row(children: [
            SizedBox(
              width: 22,
              height: 22,
              child: GridView.count(
                crossAxisCount: 2,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 2,
                crossAxisSpacing: 2,
                children: [
                  for (var p = 0; p < 4; p++)
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: p < t.seats.length && t.seats[p].free ? W.surface2 : armyColors[p],
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: W.body.copyWith(fontWeight: FontWeight.w700)),
                if (sub.isNotEmpty) Text(sub, style: W.small),
              ]),
            ),
            const Icon(Icons.chevron_right, color: W.muted),
          ]),
        ),
      );
}

// ---------------- Новый стол ----------------

class NewTable4Screen extends StatefulWidget {
  const NewTable4Screen({super.key});

  @override
  State<NewTable4Screen> createState() => _NewTable4ScreenState();
}

class _NewTable4ScreenState extends State<NewTable4Screen> {
  Mode4 mode = Mode4.ffa;
  Variant4 variant = Variant4.classic;
  int clock = 2;
  int mySeat = red;

  /// −1 — место для друга, 0..3 — бот.
  final bots = [-1, -1, -1, -1];
  List<Friend>? friends;
  final invite = <String>{};
  bool busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    _loadFriends();
  }

  Future<void> _loadFriends() async {
    List<Friend> f;
    try {
      f = await GamesService.I.friends();
    } catch (_) {
      f = const [];
    }
    if (mounted) setState(() => friends = f);
  }

  Future<void> _create() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final b = List<int>.of(bots)..[mySeat] = -1;
      final t = await Online4.I.create(mode: mode, variant: variant, seat: mySeat, bots: b, clock: clock, invite: invite.toList());
      if (mounted) Navigator.of(context).pop(t);
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fr = friends;
    final free = [for (var p = 0; p < 4; p++) if (p != mySeat && bots[p] < 0) p].length;
    return Scaffold(
      appBar: AppBar(title: const Text('Новый стол')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        SegmentedButton<Mode4>(
          segments: const [
            ButtonSegment(value: Mode4.ffa, label: Text('Каждый сам за себя')),
            ButtonSegment(value: Mode4.teams, label: Text('2 на 2')),
          ],
          selected: {mode},
          onSelectionChanged: (s) => setState(() {
            mode = s.first;
            if (!variantFits(variant, mode)) variant = Variant4.classic;
          }),
        ),
        const SizedBox(height: 10),
        Wrap(spacing: 8, children: [
          for (final v in Variant4.values)
            if (variantFits(v, mode)) ChoiceChip(label: Text(variantNames[v]!), selected: variant == v, onSelected: (_) => setState(() => variant = v)),
        ]),
        const SizedBox(height: 6),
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
        const Text('Без часов можно ходить когда удобно — хоть раз в день.', style: W.small),
        const SizedBox(height: 12),
        const Text('Места', style: W.h2),
        for (var p = 0; p < 4; p++)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: WCard(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Row(children: [
                Container(width: 14, height: 14, decoration: BoxDecoration(color: armyColors[p], shape: BoxShape.circle)),
                const SizedBox(width: 10),
                Expanded(child: Text('${playerNames[p]}${mode == Mode4.teams ? (teamOf(p) == 0 ? ' · команда 1' : ' · команда 2') : ''}', style: W.body)),
                if (p == mySeat)
                  const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Text('Ты', style: TextStyle(fontWeight: FontWeight.w800)))
                else
                  DropdownButton<int>(
                    value: bots[p],
                    underline: const SizedBox.shrink(),
                    items: const [
                      DropdownMenuItem(value: -1, child: Text('Друг')),
                      DropdownMenuItem(value: 0, child: Text('Бот: лёгкий')),
                      DropdownMenuItem(value: 1, child: Text('Бот: средний')),
                      DropdownMenuItem(value: 2, child: Text('Бот: сильный')),
                      DropdownMenuItem(value: 3, child: Text('Бот: мастер')),
                    ],
                    onChanged: (v) => setState(() => bots[p] = v ?? -1),
                  ),
                if (p != mySeat)
                  IconButton(
                    tooltip: 'Сесть сюда',
                    onPressed: () => setState(() {
                      bots[p] = -1;
                      mySeat = p;
                    }),
                    icon: const Icon(Icons.event_seat_outlined, size: 20),
                  ),
              ]),
            ),
          ),
        const SizedBox(height: 14),
        Text(free == 0 ? 'Мест для друзей нет — партия начнётся сразу.' : 'Кого позвать (приглашение придёт в Winter Chat)', style: W.h2),
        if (free > 0) ...[
          const Text('Никого не отметишь — стол увидят все друзья на сервере.', style: W.small),
          if (fr == null)
            const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()))
          else
            for (final f in fr)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: invite.contains(f.id),
                title: Text(f.name),
                onChanged: (v) => setState(() => v == true ? invite.add(f.id) : invite.remove(f.id)),
              ),
        ],
        if (error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(error!, style: const TextStyle(color: W.bad))),
        const SizedBox(height: 14),
        FilledButton.icon(
          onPressed: busy ? null : _create,
          icon: busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.check),
          label: const Text('Создать стол'),
        ),
      ]),
    );
  }
}

// ---------------- Партия по сети ----------------

const quickEmoji4 = ['👍', '😂', '😱', '🔥', '🤝', '👏', 'гг'];

class Online4Game extends StatefulWidget {
  const Online4Game({super.key, required this.tableId, this.initial});
  final String tableId;
  final Table4? initial;

  @override
  State<Online4Game> createState() => _Online4GameState();
}

class _Online4GameState extends State<Online4Game> with WidgetsBindingObserver {
  final svc = Online4.I;
  Table4? t;
  Game4? game;
  String? error;
  bool sending = false, thinking = false;
  int? selected;
  int? placing;
  Set<int> targets = {};
  List<int> legal = [];
  Timer? _poll, _tick;
  int _botSeq = -1, _flagSeq = -1;
  bool _shownResult = false;
  int _seenChat = 0;
  bool _chatOpen = false;
  final _chatCtl = TextEditingController();

  String get me => svc.me;
  int get mySeat => t?.seatOf(me) ?? -1;
  bool get spectator => mySeat < 0;

  @override
  void initState() {
    super.initState();
    Look4.load();
    WidgetsBinding.instance.addObserver(this);
    if (widget.initial != null) _apply(widget.initial!, first: true);
    _refresh();
    _poll = Timer.periodic(const Duration(milliseconds: 1500), (_) => _refresh());
    _tick = Timer.periodic(const Duration(milliseconds: 250), (_) => _onTick());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _poll?.cancel();
    _tick?.cancel();
    _chatCtl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    if (sending) return;
    try {
      final n = await svc.get(widget.tableId);
      if (!mounted) return;
      error = null;
      _apply(n);
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
  }

  void _apply(Table4 n, {bool first = false}) {
    final old = t;
    final oldGame = game;
    t = n;
    if (old == null || old.seq != n.seq || game == null) {
      game = n.start.isEmpty ? null : replayGame(n.start, n.moves);
      if (game == null && n.start.isNotEmpty) error = 'Не получилось повторить партию — обнови приложение';
      selected = null;
      placing = null;
      targets = {};
      legal = game == null || game!.over || !n.playing ? const [] : game!.pos.legalMoves();
      // Звук нового хода (своего — тоже: он подтверждён сервером).
      final g = game;
      if (!first && old != null && g != null && oldGame != null && n.moves.length == old.moves.length + 1 && g.history.isNotEmpty) {
        final m = n.moves.last;
        if (!isDrop(m)) Sound4.forMove(g.history.last, m);
      }
    }
    if (first) _seenChat = n.chat.length;
    if (mounted) setState(() {});
    if (n.done && !_shownResult) {
      _shownResult = true;
      if (!first || old == null) WidgetsBinding.instance.addPostFrameCallback((_) => _finished());
    }
    _maybeBot();
  }

  /// Оставшееся время у каждого (у того, кто ходит, — с учётом прошедшего).
  List<int>? get _clocks {
    final tt = t;
    final c = tt?.clocks;
    if (tt == null || c == null) return null;
    if (!tt.playing) return c;
    final list = List<int>.of(c);
    list[tt.turn] -= svc.now - tt.turnAt;
    return list;
  }

  /// Порядок людей за столом: кто первым считает ход бота / ставит флаг.
  int get _myRank {
    final tt = t;
    if (tt == null) return 9;
    final humans = [for (var i = 0; i < 4; i++) if (tt.seats[i].u.isNotEmpty) i];
    final r = humans.indexOf(mySeat);
    return r < 0 ? 9 : r;
  }

  void _onTick() {
    final tt = t, g = game;
    if (!mounted || tt == null || g == null || !tt.playing || g.over) return;
    final c = _clocks;
    if (c != null) {
      // Время вышло: первый из людей ставит флаг (остальные — чуть позже, если он молчит).
      if (!spectator && c[tt.turn] < -_myRank * 1500 && _flagSeq != tt.seq && !sending) {
        _flagSeq = tt.seq;
        _send(dropCode(tt.turn, timeout: true));
        return;
      }
      setState(() {});
    }
  }

  Future<void> _maybeBot() async {
    final tt = t, g = game;
    if (tt == null || g == null || !tt.playing || g.over || spectator) return;
    final s = tt.seats[tt.turn];
    if (!s.isBot || _botSeq == tt.seq) return;
    _botSeq = tt.seq;
    final seq = tt.seq;
    final p = tt.turn;
    var lv = botLevels[s.bot.clamp(0, 3)];
    final c = _clocks;
    if (c != null) lv = BotLevel(lv.name, lv.maxDepth, (c[p] ~/ 25).clamp(150, lv.timeMs), lv.randomCp);
    // Первый из людей считает сразу, остальные подстрахуют, если он закрыл приложение.
    final wait = Future<void>.delayed(Duration(milliseconds: 500 + _myRank * 5000));
    setState(() => thinking = true);
    final res = await bestMove(g.pos, p, lv);
    await wait;
    if (!mounted) return;
    setState(() => thinking = false);
    if (t?.seq != seq || res.move == 0) return;
    await _send(res.move);
  }

  Future<void> _send(int move) async {
    final tt = t;
    if (tt == null || sending) return;
    setState(() => sending = true);
    try {
      final n = await svc.move(tt, move);
      if (!mounted) return;
      sending = false;
      _apply(n);
    } catch (e) {
      if (!mounted) return;
      sending = false;
      final msg = '$e';
      if (!msg.contains('изменилась')) toast(context, msg);
      await _refresh();
    } finally {
      if (mounted && sending) setState(() => sending = false);
    }
  }

  bool get _myTurn {
    final tt = t, g = game;
    return tt != null && g != null && tt.playing && !g.over && !sending && g.turn == mySeat;
  }

  Future<void> _tap(int s) async {
    final g = game;
    if (g == null || !_myTurn) return;
    if (placing != null) {
      if (targets.contains(s)) {
        final m = mkPlace(mySeat, placing!, s);
        setState(() {
          placing = null;
          targets = {};
        });
        await _send(m);
        return;
      }
      placing = null;
      targets = {};
    }
    if (selected != null && targets.contains(s)) {
      final options = legal.where((m) => mFrom(m) == selected && mTo(m) == s).toList();
      var m = options.first;
      if (options.length > 1) {
        final promo = await askPromo4(context, mySeat);
        if (promo == null || !mounted) return;
        m = options.firstWhere((x) => mPromo(x) == promo, orElse: () => options.first);
      }
      setState(() {
        selected = null;
        targets = {};
      });
      await _send(m);
      return;
    }
    if (g.pos.type[s] != empty && g.pos.owner[s] == mySeat && selected != s) {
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

  void _pick(int type) {
    if (!_myTurn) return;
    setState(() {
      selected = null;
      if (placing == type) {
        placing = null;
        targets = {};
      } else {
        placing = type;
        targets = {for (final m in legal) if (isPlace(m) && placeType(m) == type && placePlayer(m) == mySeat) mTo(m)};
      }
    });
  }

  Future<void> _resign() async {
    final tt = t;
    if (tt == null || spectator || game == null || game!.pos.out[mySeat]) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Сдаться?'),
        content: Text(tt.mode == Mode4.teams ? 'Команда проиграет.' : 'Твои фигуры станут серыми, очки останутся.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Нет')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Сдаться')),
        ],
      ),
    );
    if (ok == true) await _send(dropCode(mySeat, timeout: false));
  }

  Future<void> _say(String text) async {
    final tx = text.trim();
    if (tx.isEmpty) return;
    try {
      final n = await svc.say(widget.tableId, tx);
      _chatCtl.clear();
      _seenChat = n.chat.length;
      _apply(n);
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  Future<void> _rematch() async {
    final tt = t;
    if (tt == null) return;
    try {
      var n = await svc.rematch(tt);
      // Сесть на своё прежнее место, если оно свободно.
      if (n.seatOf(me) < 0 && mySeat >= 0 && mySeat < n.seats.length && n.seats[mySeat].free) n = await svc.join(n.id, mySeat);
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => Online4Game(tableId: n.id, initial: n)));
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  SavedGame4? _record() {
    final tt = t;
    if (tt == null) return null;
    return SavedGame4(
      id: 'net-${tt.id}',
      date: DateTime.now(),
      mode: tt.mode,
      variant: tt.variant,
      startCode: tt.start,
      moves: tt.moves,
      seats: [for (final s in tt.seats) _seatLabel(s, me)],
      result: tt.result,
      winners: tt.winners,
      points: game?.pos.points.toList() ?? const [0, 0, 0, 0],
      me: mySeat,
      clock: tt.clock,
      online: true,
    );
  }

  Future<void> _finished() async {
    final rec = _record();
    if (rec == null || !mounted) return;
    Sound4.end();
    if (mySeat >= 0) {
      final saved = await Chess4Store.games();
      if (!saved.any((g) => g.id == rec.id)) await Chess4Store.addGame(rec);
      final tt = t!;
      final won = tt.mode == Mode4.teams ? tt.winners.contains(mySeat) : (tt.winners.length == 1 && tt.winners.first == mySeat);
      final humans = tt.seats.where((s) => s.u.isNotEmpty).length;
      if (mounted) await unlockAch(context, [if (humans >= 2) 'online', if (humans >= 2 && won) 'online_win']);
    }
    if (!mounted) return;
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Партия окончена'),
        content: Text(rec.result.isEmpty ? 'Партия закончилась' : rec.result, style: W.body),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(ctx);
              Navigator.of(context).push(MaterialPageRoute(builder: (_) => Review4Screen(game: rec)));
            },
            child: const Text('Разбор'),
          ),
          if (mySeat >= 0 && (t?.tournament ?? '').isEmpty)
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                _rematch();
              },
              child: const Text('Реванш'),
            ),
          FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
        ],
      ),
    );
  }

  Future<void> _seat(int p) async {
    try {
      final n = await svc.join(widget.tableId, p);
      _apply(n);
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  Future<void> _startNow() async {
    try {
      final n = await svc.startGame(widget.tableId);
      _apply(n);
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  Future<void> _leave() async {
    try {
      await svc.leave(widget.tableId);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  Widget _waiting(Table4 tt) {
    final host = tt.host == me;
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text(tt.about, style: W.h2),
      const SizedBox(height: 4),
      const Text('Ждём игроков. Как только все места займут — партия начнётся.', style: W.small),
      const SizedBox(height: 10),
      for (var p = 0; p < 4; p++)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: WCard(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(children: [
              Container(width: 14, height: 14, decoration: BoxDecoration(color: armyColors[p], shape: BoxShape.circle)),
              const SizedBox(width: 10),
              Expanded(child: Text('${playerNames[p]} — ${_seatLabel(tt.seats[p], me)}', style: W.body)),
              if (tt.seats[p].free) FilledButton.tonal(onPressed: () => _seat(p), child: Text(mySeat < 0 ? 'Сесть' : 'Пересесть')),
            ]),
          ),
        ),
      const SizedBox(height: 16),
      if (host)
        FilledButton.icon(
          onPressed: _startNow,
          icon: const Icon(Icons.play_arrow),
          label: Text(tt.freeSeats > 0 ? 'Начать сейчас (свободные места займут боты)' : 'Начать'),
        ),
      if (mySeat >= 0 || host) ...[
        const SizedBox(height: 8),
        OutlinedButton.icon(onPressed: _leave, icon: const Icon(Icons.logout), label: Text(host ? 'Убрать стол' : 'Встать из-за стола')),
      ],
      const SizedBox(height: 16),
      _chatPanel(tt),
    ]);
  }

  Widget _chatPanel(Table4 tt) {
    final last = tt.chat.length > 6 ? tt.chat.sublist(tt.chat.length - 6) : tt.chat;
    return WCard(
      padding: const EdgeInsets.all(10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          const Text('Чат стола', style: W.h2),
          const Spacer(),
          if (tt.watching.isNotEmpty) Text('👀 ${tt.watching.length}', style: W.small),
        ]),
        if (last.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 4), child: Text('Сообщений пока нет', style: W.small)),
        for (final c in last)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Text.rich(TextSpan(children: [
              TextSpan(text: '${c.u == me ? 'Ты' : c.name}: ', style: W.small.copyWith(fontWeight: FontWeight.w800, color: _colorOf(tt, c.u))),
              TextSpan(text: c.text, style: W.body),
            ])),
          ),
        const SizedBox(height: 6),
        Wrap(spacing: 4, runSpacing: 4, children: [
          for (final e in quickEmoji4)
            ActionChip(visualDensity: VisualDensity.compact, label: Text(e), onPressed: () => _say(e)),
        ]),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _chatCtl,
              maxLength: 200,
              decoration: const InputDecoration(hintText: 'Сообщение столу', counterText: '', isDense: true),
              onSubmitted: _say,
            ),
          ),
          IconButton(onPressed: () => _say(_chatCtl.text), icon: const Icon(Icons.send)),
        ]),
      ]),
    );
  }

  Color _colorOf(Table4 tt, String u) {
    final i = tt.seatOf(u);
    return i < 0 ? W.muted : armyColors[i];
  }

  @override
  Widget build(BuildContext context) {
    final tt = t, g = game;
    if (tt == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Стол')),
        body: Center(child: error != null ? Padding(padding: const EdgeInsets.all(24), child: Text(error!, style: W.body)) : const CircularProgressIndicator()),
      );
    }
    if (tt.open || g == null) {
      return Scaffold(appBar: AppBar(title: const Text('Стол на четверых')), body: _waiting(tt));
    }
    final names = [for (final s in tt.seats) _seatLabel(s, me)];
    final moves = tt.moves;
    final hist = g.history;
    final lastM = moves.lastWhere((m) => m >= 0, orElse: () => -1);
    final moverNames = <String>[];
    final movers = <int>[];
    for (var i = 0; i < moves.length && i < hist.length; i++) {
      final m = moves[i];
      movers.add(isDrop(m) ? dropPlayer(m) : hist[i].turn);
      moverNames.add(isDrop(m) ? (dropTimeout(m) ? 'время' : 'сдались') : hist[i].moveName(m));
    }
    final myTurn = _myTurn;
    final status = g.over || tt.done
        ? (tt.result.isNotEmpty ? tt.result : g.result)
        : myTurn
            ? 'Твой ход${g.pos.inCheck(mySeat) ? ' · шах!' : ''}'
            : tt.seats[g.turn].isBot
                ? '${playerNames[g.turn]}: бот думает…'
                : 'Ходит ${names[g.turn]}';
    final unread = tt.chat.length - _seenChat;
    final board = Board4(
      pos: g.pos,
      bottom: mySeat >= 0 ? mySeat : red,
      selected: selected,
      targets: targets,
      lastFrom: lastM < 0 ? null : mFrom(lastM),
      lastTo: lastM < 0 ? null : mTo(lastM),
      danger: myTurn ? g.pos.hanging(mySeat) : const <int>{},
      onTap: _tap,
    );
    final lastChat = tt.chat.isEmpty ? null : tt.chat.last;
    final info = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PlayerChips4(pos: g.pos, names: names, over: g.over || tt.done, clocks: _clocks, thinking: thinking ? g.turn : -1),
        const SizedBox(height: 8),
        Text(status, style: W.h2, textAlign: TextAlign.center),
        Text(
          '${tt.about}${spectator ? ' · ты зритель' : ''}${tt.tournament.isNotEmpty ? ' · турнир, раунд ${tt.round + 1}' : ''}${tt.watching.length > 1 ? ' · смотрят: ${tt.watching.length}' : ''}',
          style: W.small,
          textAlign: TextAlign.center,
        ),
        if (g.log.isNotEmpty) Text(g.log.last, style: W.small.copyWith(color: W.warn), textAlign: TextAlign.center),
        if (error != null) Text(error!, style: W.small.copyWith(color: W.bad), textAlign: TextAlign.center),
        if (sending) const Padding(padding: EdgeInsets.only(top: 4), child: LinearProgressIndicator()),
        if (g.pos.variant == Variant4.crazy) ...[
          const SizedBox(height: 6),
          Wrap(alignment: WrapAlignment.center, spacing: 10, runSpacing: 4, children: [
            for (var p = 0; p < 4; p++)
              Reserve4(pos: g.pos, player: p, selected: p == mySeat ? placing : null, onPick: p == mySeat && myTurn ? _pick : null),
          ]),
        ],
        if (lastChat != null && !_chatOpen)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('💬 ${lastChat.u == me ? 'Ты' : lastChat.name}: ${lastChat.text}', style: W.small, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        const SizedBox(height: 4),
        MovesStrip4(names: moverNames, movers: movers),
        if (_chatOpen) ...[const SizedBox(height: 8), _chatPanel(tt)],
      ],
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(tt.mode == Mode4.ffa ? 'FFA · по сети' : '2 на 2 · по сети'),
        actions: [
          IconButton(
            tooltip: 'Чат стола',
            onPressed: () => setState(() {
              _chatOpen = !_chatOpen;
              _seenChat = tt.chat.length;
            }),
            icon: Badge(isLabelVisible: unread > 0 && !_chatOpen, label: Text('$unread'), child: const Icon(Icons.chat_bubble_outline)),
          ),
          if (tt.done)
            IconButton(
              tooltip: 'Разбор партии',
              icon: const Icon(Icons.manage_search),
              onPressed: () {
                final rec = _record();
                if (rec != null) Navigator.of(context).push(MaterialPageRoute(builder: (_) => Review4Screen(game: rec)));
              },
            ),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'resign') _resign();
              if (v == 'rematch') _rematch();
              if (v == 'rules') showRules4(context);
            },
            itemBuilder: (_) => [
              if (tt.playing && !spectator && !g.pos.out[mySeat]) const PopupMenuItem(value: 'resign', child: Text('Сдаться')),
              if (tt.done && !spectator && tt.tournament.isEmpty) PopupMenuItem(value: 'rematch', child: Text(tt.rematch.isEmpty ? 'Реванш' : 'Сесть за реванш')),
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
              SizedBox(width: 360, child: Padding(padding: const EdgeInsets.all(12), child: SingleChildScrollView(child: info))),
            ]);
          }
          if (_chatOpen) {
            return ListView(padding: const EdgeInsets.all(8), children: [
              AspectRatio(aspectRatio: 1, child: board),
              const SizedBox(height: 8),
              info,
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
