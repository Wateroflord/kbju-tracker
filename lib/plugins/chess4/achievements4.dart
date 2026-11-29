import 'package:flutter/material.dart';

import '../common/ui.dart';
import 'board4.dart';
import 'store4.dart';

/// Достижения в шахматах на четверых.
class Ach4 {
  const Ach4(this.id, this.icon, this.title, this.about);
  final String id, icon, title, about;
}

const achievements4 = [
  Ach4('first_win', '🏆', 'Первая победа', 'Выиграй партию против ботов'),
  Ach4('wins10', '🔥', 'Десять побед', '10 побед против ботов'),
  Ach4('streak3', '⚡', 'Серия', '3 победы подряд против ботов'),
  Ach4('master', '👑', 'Победа над мастером', 'Выиграй, когда за столом есть бот «Мастер»'),
  Ach4('double', '💥', 'Двойной мат', 'Поставь мат двоим одним ходом в партии'),
  Ach4('team', '🤝', 'Командный игрок', 'Выиграй в «2 на 2»'),
  Ach4('koth', '⛰', 'Царь горы', 'Выиграй в «Царе горы»'),
  Ach4('c960', '🎲', 'Хаос 960', 'Выиграй в «Шахматах 960»'),
  Ach4('crazy', '🌀', 'Безумный дом', 'Выиграй в Crazyhouse'),
  Ach4('blitz', '⏱', 'Блиц', 'Выиграй партию с часами 1 мин + 10 с'),
  Ach4('online', '🌐', 'По сети', 'Сыграй партию с друзьями по сети'),
  Ach4('online_win', '🥇', 'Лучший за столом', 'Выиграй партию с друзьями по сети'),
  Ach4('tournament', '🏟', 'Чемпион', 'Выиграй турнир друзей'),
  Ach4('puzzles10', '🧩', 'Решатель', 'Реши 10 задач'),
  Ach4('puzzles50', '🧠', 'Мастер задач', 'Реши 50 задач'),
  Ach4('puzzles_all', '💎', 'Все задачи', 'Реши все задачи'),
  Ach4('daily7', '📅', 'Неделя задач', 'Решай задачу дня 7 дней подряд'),
  Ach4('accuracy90', '🎯', 'Снайпер', 'Точность 90% и выше в партии (смотри разбор)'),
  Ach4('lessons', '📚', 'Ученик', 'Пройди все уроки'),
];

Ach4? achById(String id) {
  for (final a in achievements4) {
    if (a.id == id) return a;
  }
  return null;
}

/// Открыть достижения и показать новые всплывающей плашкой.
Future<void> unlockAch(BuildContext context, Iterable<String> ids) async {
  final fresh = await Chess4Store.unlock(ids);
  if (fresh.isEmpty || !context.mounted) return;
  Sound4.end();
  for (final id in fresh) {
    final a = achById(id);
    if (a == null || !context.mounted) continue;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      duration: const Duration(seconds: 3),
      content: Row(children: [
        Text(a.icon, style: const TextStyle(fontSize: 26)),
        const SizedBox(width: 10),
        Expanded(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Новое достижение!', style: W.small),
            Text(a.title, style: W.h2),
          ]),
        ),
      ]),
    ));
  }
}

class Achievements4Screen extends StatefulWidget {
  const Achievements4Screen({super.key});

  @override
  State<Achievements4Screen> createState() => _Achievements4ScreenState();
}

class _Achievements4ScreenState extends State<Achievements4Screen> {
  Set<String>? got;

  @override
  void initState() {
    super.initState();
    Chess4Store.achievements().then((g) {
      if (mounted) setState(() => got = g);
    });
  }

  @override
  Widget build(BuildContext context) {
    final g = got;
    return Scaffold(
      appBar: AppBar(title: const Text('Достижения')),
      body: g == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              Text('Открыто ${achievements4.where((a) => g.contains(a.id)).length} из ${achievements4.length}', style: W.h2),
              const SizedBox(height: 10),
              for (final a in achievements4)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: WCard(
                    borderColor: g.contains(a.id) ? W.good : null,
                    padding: const EdgeInsets.all(12),
                    child: Row(children: [
                      Opacity(opacity: g.contains(a.id) ? 1 : 0.3, child: Text(a.icon, style: const TextStyle(fontSize: 30))),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(a.title, style: W.body.copyWith(fontWeight: FontWeight.w800, color: g.contains(a.id) ? W.text : W.muted)),
                          Text(a.about, style: W.small),
                        ]),
                      ),
                      if (g.contains(a.id)) const Icon(Icons.check_circle, color: W.good),
                    ]),
                  ),
                ),
            ]),
    );
  }
}
