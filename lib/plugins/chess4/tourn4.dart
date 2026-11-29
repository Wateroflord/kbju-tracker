import 'dart:async';

import 'package:flutter/material.dart';

import '../../games/games_service.dart' show Friend, GamesService;
import '../common/ui.dart';
import 'achievements4.dart';
import 'app4.dart' show clockOptions;
import 'board4.dart';
import 'online4.dart';
import 'rules.dart';
import 'share4.dart';

/// Турнир друзей (с сервера Winter Chat).
class Tourn4 {
  Tourn4(Map j)
      : id = '${j['id']}',
        name = '${j['name'] ?? ''}',
        host = '${j['host'] ?? ''}',
        status = '${j['status'] ?? ''}',
        round = (j['round'] as num?)?.toInt() ?? 0,
        current = '${j['current'] ?? ''}',
        settings = Map<String, dynamic>.from(j['settings'] as Map? ?? const {}),
        table = [
          for (final r in (j['table'] as List? ?? const []).whereType<Map>())
            (user: '${r['user']}', name: '${r['name']}', points: (r['points'] as num?)?.toInt() ?? 0),
        ],
        invited = [for (final r in (j['invited'] as List? ?? const []).whereType<Map>()) '${r['name']}'],
        games = [for (final g in (j['games'] as List? ?? const []).whereType<Map>()) (id: '${g['id']}', round: (g['round'] as num?)?.toInt() ?? 0, done: g['done'] == true)];

  final String id, name, host, status, current;
  final int round;
  final Map<String, dynamic> settings;
  final List<({String user, String name, int points})> table;
  final List<String> invited;
  final List<({String id, int round, bool done})> games;

  bool get open => status == 'open';
  bool get playing => status == 'playing';
  bool get done => status == 'done';
  int get rounds => (settings['rounds'] as num?)?.toInt() ?? 1;
  Mode4 get mode => (settings['mode'] as num?)?.toInt() == 1 ? Mode4.teams : Mode4.ffa;
  bool has(String user) => table.any((r) => r.user == user);

  String get about {
    final v = Variant4.values[((settings['variant'] as num?)?.toInt() ?? 0).clamp(0, Variant4.values.length - 1)];
    final c = '${settings['clock'] ?? ''}';
    return '${mode == Mode4.ffa ? 'FFA' : '2 на 2'}${v == Variant4.classic ? '' : ' · ${variantNames[v]}'}${c.isEmpty ? '' : ' · $c'} · раундов: $rounds';
  }
}

class Tourns4Screen extends StatefulWidget {
  const Tourns4Screen({super.key});

  @override
  State<Tourns4Screen> createState() => _Tourns4ScreenState();
}

class _Tourns4ScreenState extends State<Tourns4Screen> {
  final svc = Online4.I;
  List<Tourn4>? list;
  String? error;
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _load();
    _poll = Timer.periodic(const Duration(seconds: 6), (_) => _load());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final l = await svc.tourns();
      if (!mounted) return;
      setState(() {
        list = l;
        error = null;
      });
      // Чемпион турнира — достижение.
      if (l.any((t) => t.done && t.table.isNotEmpty && t.table.first.user == svc.me && t.table.first.points > 0)) {
        await unlockAch(context, ['tournament']);
      }
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
  }

  Future<void> _open(Tourn4 t) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => Tourn4Screen(id: t.id, initial: t)));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final l = list;
    return Scaffold(
      appBar: AppBar(title: const Text('Турниры друзей')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final t = await Navigator.of(context).push<Tourn4>(MaterialPageRoute(builder: (_) => const NewTourn4Screen()));
          if (t != null && mounted) await _open(t);
        },
        icon: const Icon(Icons.add),
        label: const Text('Новый турнир'),
      ),
      body: l == null
          ? Center(child: error != null ? Padding(padding: const EdgeInsets.all(24), child: Text(error!, style: W.body)) : const CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 96), children: [
                const Text(
                  'Турнир — несколько партий подряд одним составом (до 4 друзей, пустые места — боты). Цвета меняются каждый раунд, '
                  'в «2 на 2» каждый сыграет в паре с каждым. Очки: в FFA за 1-е место 3, за 2-е 2, за 3-е 1; в «2 на 2» победа 2, ничья 1.',
                  style: W.small,
                ),
                const SizedBox(height: 10),
                if (l.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Text('Турниров пока нет — создай первый.', style: W.small, textAlign: TextAlign.center)),
                for (final t in l)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: WCard(
                      onTap: () => _open(t),
                      borderColor: t.open && !t.has(svc.me) ? W.accent : null,
                      padding: const EdgeInsets.all(12),
                      child: Row(children: [
                        Text(t.done ? '🏆' : (t.playing ? '⚔️' : '📨'), style: const TextStyle(fontSize: 24)),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(t.name, style: W.body.copyWith(fontWeight: FontWeight.w800)),
                            Text(
                              t.done
                                  ? 'Окончен · победитель: ${t.table.isEmpty ? '—' : t.table.first.name}'
                                  : t.playing
                                      ? 'Идёт раунд ${t.round + 1} из ${t.rounds} · лидер: ${t.table.isEmpty ? '—' : t.table.first.name}'
                                      : 'Набор участников: ${t.table.map((r) => r.name).join(', ')}',
                              style: W.small,
                            ),
                          ]),
                        ),
                        const Icon(Icons.chevron_right, color: W.muted),
                      ]),
                    ),
                  ),
              ]),
            ),
    );
  }
}

class Tourn4Screen extends StatefulWidget {
  const Tourn4Screen({super.key, required this.id, this.initial});
  final String id;
  final Tourn4? initial;

  @override
  State<Tourn4Screen> createState() => _Tourn4ScreenState();
}

class _Tourn4ScreenState extends State<Tourn4Screen> {
  final svc = Online4.I;
  Tourn4? t;
  Timer? _poll;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    t = widget.initial;
    _load();
    _poll = Timer.periodic(const Duration(seconds: 5), (_) => _load());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final l = await svc.tourns();
      final x = l.where((e) => e.id == widget.id).toList();
      if (mounted && x.isNotEmpty) setState(() => t = x.first);
    } catch (_) {}
  }

  Future<void> _do(Future<Tourn4> Function() f) async {
    setState(() => busy = true);
    try {
      final n = await f();
      if (mounted) setState(() => t = n);
    } catch (e) {
      if (mounted) toast(context, '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _leave() async {
    try {
      await svc.tournLeave(widget.id);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) toast(context, '$e');
    }
  }

  void _openGame(String id) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => Online4Game(tableId: id)));

  @override
  Widget build(BuildContext context) {
    final tt = t;
    if (tt == null) return Scaffold(appBar: AppBar(title: const Text('Турнир')), body: const Center(child: CircularProgressIndicator()));
    final me = svc.me;
    final host = tt.host == me;
    final inIt = tt.has(me);
    return Scaffold(
      appBar: AppBar(title: Text(tt.name)),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text(tt.about, style: W.small),
        const SizedBox(height: 10),
        WCard(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(tt.done ? 'Итоговая таблица' : 'Таблица', style: W.h2),
            const SizedBox(height: 6),
            for (final (i, r) in tt.table.indexed)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  SizedBox(width: 30, child: Text(i < 3 && !tt.open ? const ['🥇', '🥈', '🥉'][i] : '${i + 1}.', style: W.body)),
                  Expanded(child: Text(r.user == me ? '${r.name} (ты)' : r.name, style: W.body.copyWith(fontWeight: r.user == me ? FontWeight.w800 : FontWeight.w500))),
                  Text('${r.points}', style: W.h2),
                ]),
              ),
            if (tt.open && tt.invited.isNotEmpty) Text('Ждём ответа: ${tt.invited.join(', ')}', style: W.small),
          ]),
        ),
        const SizedBox(height: 12),
        if (tt.open) ...[
          if (!inIt) FilledButton.icon(onPressed: busy ? null : () => _do(() => svc.tournJoin(tt.id)), icon: const Icon(Icons.how_to_reg), label: const Text('Участвую')),
          if (host)
            FilledButton.icon(
              onPressed: busy ? null : () => _do(() => svc.tournStart(tt.id)),
              icon: const Icon(Icons.play_arrow),
              label: Text('Начать (${tt.table.length} ${tt.table.length == 1 ? 'участник' : 'участника'}, остальные — боты)'),
            ),
          if (inIt) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(onPressed: _leave, icon: const Icon(Icons.logout), label: Text(host ? 'Отменить турнир' : 'Выйти из турнира')),
          ],
        ],
        if (tt.playing && tt.current.isNotEmpty)
          FilledButton.icon(
            onPressed: () => _openGame(tt.current),
            icon: Icon(inIt ? Icons.sports_esports : Icons.visibility),
            label: Text(inIt ? 'Играть: раунд ${tt.round + 1}' : 'Смотреть раунд ${tt.round + 1}'),
          ),
        if (tt.games.isNotEmpty) ...[
          const SizedBox(height: 14),
          const Text('Раунды', style: W.h2),
          for (final g in tt.games)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(g.done ? Icons.check_circle : Icons.timelapse, color: g.done ? W.good : W.accent),
              title: Text('Раунд ${g.round + 1}'),
              subtitle: Text(g.done ? 'сыгран' : 'идёт', style: W.small),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _openGame(g.id),
            ),
        ],
      ]),
    );
  }
}

class NewTourn4Screen extends StatefulWidget {
  const NewTourn4Screen({super.key});

  @override
  State<NewTourn4Screen> createState() => _NewTourn4ScreenState();
}

class _NewTourn4ScreenState extends State<NewTourn4Screen> {
  final name = TextEditingController(text: 'Кубок друзей');
  Mode4 mode = Mode4.ffa;
  Variant4 variant = Variant4.classic;
  int clock = 0, rounds = 3, bot = 1;
  List<Friend>? friends;
  final invite = <String>{};
  List<ChatTarget4> chats = [];
  String chat = '';
  bool busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    _loadLists();
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> _loadLists() async {
    List<Friend> f;
    try {
      f = await GamesService.I.friends();
    } catch (_) {
      f = const [];
    }
    List<ChatTarget4> c;
    try {
      c = await ChatShare4.chats();
    } catch (_) {
      c = const [];
    }
    if (mounted) {
      setState(() {
        friends = f;
        chats = c.where((x) => x.group).toList();
      });
    }
  }

  Future<void> _create() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final t = await Online4.I.tournCreate(
        name: name.text,
        mode: mode,
        variant: variant,
        clock: clock,
        rounds: rounds,
        bot: bot,
        invite: invite.toList(),
        chat: chat,
      );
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
    return Scaffold(
      appBar: AppBar(title: const Text('Новый турнир')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(controller: name, maxLength: 60, decoration: const InputDecoration(labelText: 'Название')),
        SegmentedButton<Mode4>(
          segments: const [
            ButtonSegment(value: Mode4.ffa, label: Text('Каждый за себя')),
            ButtonSegment(value: Mode4.teams, label: Text('2 на 2')),
          ],
          selected: {mode},
          onSelectionChanged: (s) => setState(() {
            mode = s.first;
            if (!variantFits(variant, mode)) variant = Variant4.classic;
          }),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          for (final v in Variant4.values)
            if (variantFits(v, mode)) ChoiceChip(label: Text(variantNames[v]!), selected: variant == v, onSelected: (_) => setState(() => variant = v)),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          const Expanded(child: Text('Раундов', style: W.body)),
          IconButton(onPressed: rounds > 1 ? () => setState(() => rounds--) : null, icon: const Icon(Icons.remove)),
          Text('$rounds', style: W.h2),
          IconButton(onPressed: rounds < 8 ? () => setState(() => rounds++) : null, icon: const Icon(Icons.add)),
        ]),
        if (mode == Mode4.teams) const Text('В «2 на 2» при 4 участниках за 3 раунда каждый сыграет в паре с каждым.', style: W.small),
        Row(children: [
          const Expanded(child: Text('Часы', style: W.body)),
          DropdownButton<int>(
            value: clock,
            underline: const SizedBox.shrink(),
            items: [for (var i = 0; i < clockOptions.length; i++) DropdownMenuItem(value: i, child: Text(clockOptions[i].$1))],
            onChanged: (v) => setState(() => clock = v ?? 0),
          ),
        ]),
        Row(children: [
          const Expanded(child: Text('Боты на пустых местах', style: W.body)),
          DropdownButton<int>(
            value: bot,
            underline: const SizedBox.shrink(),
            items: const [
              DropdownMenuItem(value: 0, child: Text('Лёгкие')),
              DropdownMenuItem(value: 1, child: Text('Средние')),
              DropdownMenuItem(value: 2, child: Text('Сильные')),
              DropdownMenuItem(value: 3, child: Text('Мастера')),
            ],
            onChanged: (v) => setState(() => bot = v ?? 1),
          ),
        ]),
        const SizedBox(height: 10),
        const Text('Кого позвать (до 3 друзей)', style: W.h2),
        const Text('Никого не отметишь — вступить сможет любой друг.', style: W.small),
        if (fr == null)
          const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()))
        else
          for (final f in fr)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: invite.contains(f.id),
              title: Text(f.name),
              onChanged: (v) => setState(() {
                if (v == true && invite.length < 3) {
                  invite.add(f.id);
                } else {
                  invite.remove(f.id);
                }
              }),
            ),
        if (chats.isNotEmpty) ...[
          const SizedBox(height: 8),
          Row(children: [
            const Expanded(child: Text('Итоги раундов писать в чат', style: W.body)),
            DropdownButton<String>(
              value: chat,
              underline: const SizedBox.shrink(),
              items: [
                const DropdownMenuItem(value: '', child: Text('Никуда')),
                for (final c in chats) DropdownMenuItem(value: c.id, child: Text(c.title, overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => setState(() => chat = v ?? ''),
            ),
          ]),
        ],
        if (error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(error!, style: const TextStyle(color: W.bad))),
        const SizedBox(height: 14),
        FilledButton.icon(
          onPressed: busy ? null : _create,
          icon: busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.emoji_events_outlined),
          label: const Text('Создать турнир'),
        ),
        const SizedBox(height: 6),
        Text('Цвета: ${[for (var p = 0; p < 4; p++) playerNames[p]].join(', ')} — меняются каждый раунд.', style: W.small),
        const SizedBox(height: 2),
        Row(children: [for (var p = 0; p < 4; p++) Padding(padding: const EdgeInsets.only(right: 4), child: CircleAvatar(radius: 6, backgroundColor: armyColors[p]))]),
      ]),
    );
  }
}
