import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../common/ui.dart';
import 'app.dart' show GuitarStore, ChangesTrainer;
import 'practice.dart';
import 'rhythm.dart';

/// Общий учёт практики плагина: лог по дням + счётчик активного времени.
class Practice {
  static PracticeLog log = PracticeLog();
  static final changes = ValueNotifier<int>(0);
  static Timer? _autosave;

  static final PracticeClock clock = PracticeClock((day, sec) {
    log.add(day, sec);
    GuitarStore.set('practice', log.toJson());
    changes.value++;
  });

  static int get goal => GuitarStore.get('goalMin', 15);

  static void load() => log = PracticeLog.fromJson(GuitarStore.data['practice']);

  /// Источник занятия заработал (секундомер, метроном, тренажёр, игра).
  static void start(String source) {
    clock.start(source);
    // Раз в 30 секунд пишем время в файл — не потеряем, если приложение закроют.
    _autosave ??= Timer.periodic(const Duration(seconds: 30), (_) => clock.flush());
    changes.value++;
  }

  static void stop(String source) {
    clock.stop(source);
    if (!clock.running) {
      _autosave?.cancel();
      _autosave = null;
    }
    changes.value++;
  }

  /// Сегодня, включая идущее сейчас занятие.
  static int todaySeconds() => log.secondsOn(DateTime.now()) + clock.pendingSeconds;
}

class PracticeScreen extends StatefulWidget {
  final bool active;
  const PracticeScreen({super.key, required this.active});

  @override
  State<PracticeScreen> createState() => _PracticeScreenState();
}

class _PracticeScreenState extends State<PracticeScreen> {
  Timer? _ui;

  @override
  void initState() {
    super.initState();
    Practice.changes.addListener(_refresh);
    _ui = Timer.periodic(const Duration(seconds: 1), (_) {
      if (widget.active && Practice.clock.running && mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    Practice.changes.removeListener(_refresh);
    _ui?.cancel();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _toggleManual() {
    HapticFeedback.mediumImpact();
    if (Practice.clock.isOn('manual')) {
      Practice.stop('manual');
      final goal = Practice.goal;
      if (Practice.log.goalMet(DateTime.now(), goal)) toast(context, 'Цель на сегодня выполнена! 🔥');
    } else {
      Practice.start('manual');
    }
  }

  Future<void> _setGoal(int m) async {
    await GuitarStore.set('goalMin', m);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final goal = Practice.goal;
    final today = Practice.todaySeconds();
    final log = Practice.log;
    final streak = log.streak(now, goal) + (!log.goalMet(now, goal) && today >= goal * 60 ? 1 : 0);
    final manual = Practice.clock.isOn('manual');
    final last = log.lastDays(now, 14);
    if (last.isNotEmpty) last[last.length - 1] = today;
    final maxSec = last.fold<int>(goal * 60, (a, b) => b > a ? b : a);
    final progress = (today / (goal * 60)).clamp(0.0, 1.0);
    final done = today >= goal * 60;

    return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 24), children: [
      const Text('Практика', style: W.h1),
      const SizedBox(height: 4),
      const Text('Время метронома, тренажёра и игры считается само. Играешь без них — включи секундомер.', style: W.small),
      const SizedBox(height: 18),
      Center(
        child: SizedBox(
          width: 180,
          height: 180,
          child: Stack(alignment: Alignment.center, children: [
            SizedBox.expand(
              child: CircularProgressIndicator(
                value: progress,
                strokeWidth: 14,
                backgroundColor: W.surface2,
                color: done ? W.good : W.accent,
                strokeCap: StrokeCap.round,
              ),
            ),
            Column(mainAxisSize: MainAxisSize.min, children: [
              Text('${today ~/ 60}', style: const TextStyle(fontSize: 52, fontWeight: FontWeight.w900, color: W.text, height: 1)),
              Text('из $goal мин', style: W.small),
              if (Practice.clock.running) ...[
                const SizedBox(height: 4),
                Text(_clockText(Practice.clock.pendingSeconds), style: W.small.copyWith(color: W.good)),
              ],
            ]),
          ]),
        ),
      ),
      const SizedBox(height: 12),
      Center(
        child: Text(
          streak > 0 ? '🔥 Серия: $streak ${_days(streak)} подряд' : 'Выполни цель сегодня — начнётся серия 🔥',
          style: W.h2.copyWith(color: streak > 0 ? W.warn : W.muted),
        ),
      ),
      const SizedBox(height: 16),
      SizedBox(
        height: 56,
        child: FilledButton.icon(
          onPressed: _toggleManual,
          style: manual ? FilledButton.styleFrom(backgroundColor: W.bad) : null,
          icon: Icon(manual ? Icons.stop : Icons.play_arrow),
          label: Text(manual ? 'Закончить занятие' : 'Начать занятие', style: const TextStyle(fontSize: 17)),
        ),
      ),
      const Section('Цель в день'),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final m in const [5, 10, 15, 20, 30, 45, 60]) Chip2('$m мин', selected: goal == m, onTap: () => _setGoal(m)),
      ]),
      const Section('Последние 2 недели'),
      WCard(
        child: SizedBox(
          height: 130,
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            for (var i = 0; i < last.length; i++)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                    if (last[i] > 0) Text('${last[i] ~/ 60}', style: const TextStyle(fontSize: 9.5, color: W.muted)),
                    const SizedBox(height: 2),
                    Container(
                      height: last[i] == 0 ? 3 : 4 + 86 * last[i] / maxSec,
                      decoration: BoxDecoration(
                        color: last[i] >= goal * 60 ? W.good : (last[i] > 0 ? W.accent : W.surface2),
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _weekday(DateTime(now.year, now.month, now.day - (last.length - 1 - i))),
                      style: TextStyle(fontSize: 10, color: i == last.length - 1 ? W.text : W.muted),
                    ),
                  ]),
                ),
              ),
          ]),
        ),
      ),
      const SizedBox(height: 6),
      const Text('Зелёный — цель выполнена. Цифра над столбиком — минуты.', style: W.small),
      const Section('Статистика'),
      Row(children: [
        _Stat('Всего', fmtDuration(log.totalSeconds + Practice.clock.pendingSeconds)),
        _Stat('Дней с гитарой', '${log.activeDays}'),
        _Stat('Лучшая серия', '${log.bestStreak(goal)} ${_days(log.bestStreak(goal))}'),
      ]),
      const Section('Упражнения'),
      WCard(
        onTap: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => Scaffold(appBar: AppBar(title: const Text('Тренажёр')), body: const SafeArea(child: ChangesTrainer())),
        )),
        child: const Row(children: [
          Icon(Icons.swap_horiz, size: 30),
          SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Смена аккордов за минуту', style: W.h2),
              Text('Главное упражнение для начинающих — бей свой рекорд', style: W.small),
            ]),
          ),
          Icon(Icons.chevron_right),
        ]),
      ),
      const SizedBox(height: 8),
      _bestSongs(),
    ]);
  }

  Widget _bestSongs() {
    final rows = <Widget>[];
    for (final s in songs) {
      final r = GuitarStore.data['rg_time_${s.id}'];
      if (r is Map && (r['p'] as num? ?? 0) > 0) {
        rows.add(Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            Expanded(child: Text(s.title, style: W.body)),
            Text('${'★' * ((r['s'] as num?)?.toInt() ?? 0)}  ${r['p']} очк.', style: W.body.copyWith(color: W.warn)),
          ]),
        ));
      }
    }
    if (rows.isEmpty) return const SizedBox.shrink();
    return WCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Рекорды в игре', style: W.h2),
        const SizedBox(height: 6),
        ...rows,
      ]),
    );
  }
}

class _Stat extends StatelessWidget {
  final String label, value;
  const _Stat(this.label, this.value);

  @override
  Widget build(BuildContext context) => Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: WCard(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
            child: Column(children: [
              Text(value, style: W.h2, textAlign: TextAlign.center),
              const SizedBox(height: 2),
              Text(label, style: W.small, textAlign: TextAlign.center),
            ]),
          ),
        ),
      );
}

String _clockText(int s) => '${(s ~/ 60).toString().padLeft(2, '0')}:${(s % 60).toString().padLeft(2, '0')}';

String _days(int n) {
  final m10 = n % 10, m100 = n % 100;
  if (m10 == 1 && m100 != 11) return 'день';
  if (m10 >= 2 && m10 <= 4 && (m100 < 12 || m100 > 14)) return 'дня';
  return 'дней';
}

String _weekday(DateTime d) => const ['пн', 'вт', 'ср', 'чт', 'пт', 'сб', 'вс'][d.weekday - 1];
