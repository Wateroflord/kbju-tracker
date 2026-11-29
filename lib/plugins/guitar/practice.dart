/// Трекер практики гитары: сколько секунд занимался в каждый день, цель и серия дней.
/// Чистая логика, без Flutter — проверяется тестами.

String dayKey(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

class PracticeLog {
  /// 'ГГГГ-ММ-ДД' → секунды.
  final Map<String, int> days;
  PracticeLog([Map<String, int>? days]) : days = days ?? {};

  factory PracticeLog.fromJson(Object? j) {
    final m = <String, int>{};
    if (j is Map) {
      j.forEach((k, v) {
        if (v is num && v > 0) m[k.toString()] = v.toInt();
      });
    }
    return PracticeLog(m);
  }

  Map<String, int> toJson() => Map.of(days);

  int secondsOn(DateTime d) => days[dayKey(d)] ?? 0;

  void add(DateTime d, int seconds) {
    if (seconds <= 0) return;
    final k = dayKey(d);
    // Не больше суток в день — на случай сбитых часов.
    days[k] = ((days[k] ?? 0) + seconds).clamp(0, 86400);
  }

  int get totalSeconds => days.values.fold(0, (a, b) => a + b);

  /// Дней, когда занимался хоть сколько-то.
  int get activeDays => days.values.where((s) => s > 0).length;

  bool goalMet(DateTime d, int goalMinutes) => secondsOn(d) >= goalMinutes * 60;

  /// Серия: сколько дней подряд выполнена цель. Если сегодня ещё не выполнена,
  /// серия не сгорает до конца дня — считаем со вчера.
  int streak(DateTime today, int goalMinutes) {
    var d = _day(today);
    if (!goalMet(d, goalMinutes)) d = d.subtract(const Duration(days: 1));
    var n = 0;
    while (goalMet(d, goalMinutes)) {
      n++;
      d = DateTime(d.year, d.month, d.day - 1);
    }
    return n;
  }

  /// Самая длинная серия за всё время.
  int bestStreak(int goalMinutes) {
    final met = days.keys.where((k) => days[k]! >= goalMinutes * 60).map(DateTime.parse).toList()..sort();
    var best = 0, cur = 0;
    DateTime? prev;
    for (final d in met) {
      // 23–25 часов — соседние дни (с учётом перевода часов).
      final gap = prev == null ? 0 : _day(d).difference(_day(prev)).inHours;
      cur = (gap >= 23 && gap <= 25) ? cur + 1 : 1;
      if (cur > best) best = cur;
      prev = d;
    }
    return best;
  }

  /// Секунды за последние [n] дней, от старого к сегодняшнему.
  List<int> lastDays(DateTime today, int n) => [
        for (var i = n - 1; i >= 0; i--) secondsOn(DateTime(today.year, today.month, today.day - i)),
      ];
}

/// «12 мин», «1 ч 05 мин».
String fmtDuration(int seconds) {
  final m = seconds ~/ 60;
  if (m < 60) return '$m мин';
  return '${m ~/ 60} ч ${(m % 60).toString().padLeft(2, '0')} мин';
}

/// Счётчик активного времени: занятие идёт, пока работает хоть один источник
/// (секундомер, метроном, тренажёр, игра). Время пишется в лог при остановке.
class PracticeClock {
  final void Function(DateTime startedDay, int seconds) onFlush;
  final DateTime Function() now;
  PracticeClock(this.onFlush, {DateTime Function()? now}) : now = now ?? DateTime.now;

  final Set<String> _active = {};
  DateTime? _since;

  bool get running => _active.isNotEmpty;
  bool isOn(String source) => _active.contains(source);

  void start(String source) {
    if (_active.isEmpty) _since = now();
    _active.add(source);
  }

  void stop(String source) {
    if (!_active.remove(source)) return;
    if (_active.isEmpty) flush();
  }

  /// Записать накопленное (не останавливая). Безопасно вызывать по таймеру.
  void flush() {
    final s = _since;
    if (s == null) return;
    final t = now();
    final sec = t.difference(s).inSeconds;
    // Перевалили за полночь — делим время между днями.
    if (dayKey(s) != dayKey(t)) {
      final midnight = DateTime(t.year, t.month, t.day);
      onFlush(s, midnight.difference(s).inSeconds);
      onFlush(t, t.difference(midnight).inSeconds);
    } else if (sec > 0) {
      onFlush(s, sec);
    }
    _since = _active.isEmpty ? null : t;
  }

  /// Секунды текущего (ещё не записанного) отрезка.
  int get pendingSeconds {
    final s = _since;
    return s == null ? 0 : now().difference(s).inSeconds;
  }
}
