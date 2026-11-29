import 'dart:math';

import '../common/ui.dart';
import 'rules.dart';

/// Сыгранная партия (для разбора).
class SavedGame4 {
  SavedGame4({
    required this.id,
    required this.date,
    required this.mode,
    required this.variant,
    required this.startCode,
    required this.moves,
    required this.seats,
    required this.result,
    required this.winners,
    required this.points,
    this.me = -1,
    this.clock = '',
    this.online = false,
  });

  final String id;
  final DateTime date;
  final Mode4 mode;
  final Variant4 variant;
  final String startCode;
  final List<int> moves;

  /// Кто играл за каждый цвет («Ты», «Бот: средний», имя друга).
  final List<String> seats;
  final String result;
  final List<int> winners;
  final List<int> points;

  /// За какой цвет играл я (−1 — не участвовал / все люди на одном устройстве).
  final int me;
  final String clock;
  final bool online;

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date.toIso8601String(),
        'mode': mode.index,
        'variant': variant.index,
        'start': startCode,
        'moves': moves,
        'seats': seats,
        'result': result,
        'winners': winners,
        'points': points,
        'me': me,
        'clock': clock,
        'online': online,
      };

  static SavedGame4? fromJson(Map j) {
    try {
      return SavedGame4(
        id: '${j['id']}',
        date: DateTime.tryParse('${j['date']}') ?? DateTime.now(),
        mode: Mode4.values[(j['mode'] as num).toInt()],
        variant: Variant4.values[(j['variant'] as num? ?? 0).toInt()],
        startCode: '${j['start']}',
        moves: [for (final m in j['moves'] as List) (m as num).toInt()],
        seats: [for (final s in j['seats'] as List) '$s'],
        result: '${j['result'] ?? ''}',
        winners: [for (final w in (j['winners'] as List? ?? const [])) (w as num).toInt()],
        points: [for (final p in (j['points'] as List? ?? const [0, 0, 0, 0])) (p as num).toInt()],
        me: (j['me'] as num? ?? -1).toInt(),
        clock: '${j['clock'] ?? ''}',
        online: j['online'] == true,
      );
    } catch (_) {
      return null;
    }
  }

  /// Итог для меня: «победа», «поражение», «ничья» или место в FFA.
  String get outcome {
    if (me < 0) return result;
    if (mode == Mode4.teams) {
      if (winners.isEmpty) return 'Ничья';
      return winners.contains(me) ? 'Победа' : 'Поражение';
    }
    final place = 1 + points.where((p) => p > points[me]).length;
    return place == 1 ? 'Победа (${points[me]} очк.)' : '$place-е место (${points[me]} очк.)';
  }
}

/// Статистика и рейтинг против ботов.
class Stats4 {
  Stats4({this.rating = 1200, this.played = 0, this.wins = 0, this.losses = 0, this.draws = 0, this.best = 1200, List<int>? trend}) : trend = trend ?? [];
  int rating;
  int played;
  int wins;
  int losses;
  int draws;
  int best;

  /// Рейтинг после каждой партии (последние 30).
  final List<int> trend;

  Map<String, dynamic> toJson() => {'rating': rating, 'played': played, 'wins': wins, 'losses': losses, 'draws': draws, 'best': best, 'trend': trend};

  static Stats4 fromJson(Map? j) {
    if (j == null) return Stats4();
    int g(String k, int d) => (j[k] as num?)?.toInt() ?? d;
    return Stats4(
      rating: g('rating', 1200),
      played: g('played', 0),
      wins: g('wins', 0),
      losses: g('losses', 0),
      draws: g('draws', 0),
      best: g('best', 1200),
      trend: [for (final t in (j['trend'] as List? ?? const [])) (t as num).toInt()],
    );
  }
}

String dayKey4(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Ожидаемый результат по Эло.
double expected(int me, int other) => 1 / (1 + pow(10, (other - me) / 400));

/// Новый рейтинг после партии против ботов.
/// [ratings] — рейтинги всех четверых (мой — на месте [me]).
int newRating(Mode4 mode, int me, List<int> ratings, List<int> winners, List<int> points) {
  final r = ratings[me];
  var delta = 0.0;
  if (mode == Mode4.teams) {
    final myTeam = teamOf(me);
    final mine = [for (var p = 0; p < 4; p++) if (teamOf(p) == myTeam) ratings[p]];
    final theirs = [for (var p = 0; p < 4; p++) if (teamOf(p) != myTeam) ratings[p]];
    final avgMine = mine.reduce((a, b) => a + b) ~/ mine.length;
    final avgTheirs = theirs.reduce((a, b) => a + b) ~/ theirs.length;
    final s = winners.isEmpty ? 0.5 : (winners.contains(me) ? 1.0 : 0.0);
    delta = 32 * (s - expected(avgMine, avgTheirs));
  } else {
    for (var q = 0; q < 4; q++) {
      if (q == me) continue;
      final s = points[me] > points[q] ? 1.0 : (points[me] == points[q] ? 0.5 : 0.0);
      delta += 16 * (s - expected(r, ratings[q]));
    }
  }
  return max(100, r + delta.round());
}

class Chess4Store {
  static final _s = JsonStore('chess4.json');
  static Map<String, dynamic>? _cache;

  static Future<Map<String, dynamic>> _load() async => _cache ??= await _s.read();

  static Future<void> _save() async {
    if (_cache != null) await _s.write(_cache!);
  }

  static Future<List<SavedGame4>> games() async {
    final j = await _load();
    return [
      for (final g in (j['games'] as List? ?? const []))
        if (g is Map)
          if (SavedGame4.fromJson(g) case final s?) s,
    ];
  }

  static Future<void> addGame(SavedGame4 g) async {
    final j = await _load();
    final list = [g.toJson(), ...(j['games'] as List? ?? const [])];
    j['games'] = list.take(60).toList();
    await _save();
  }

  static Future<void> deleteGame(String id) async {
    final j = await _load();
    j['games'] = [for (final g in (j['games'] as List? ?? const [])) if (g is Map && g['id'] != id) g];
    await _save();
  }

  static Future<Stats4> stats() async => Stats4.fromJson((await _load())['stats'] as Map?);

  static Future<Stats4> record({required Mode4 mode, required int me, required List<int> ratings, required List<int> winners, required List<int> points}) async {
    final j = await _load();
    final st = Stats4.fromJson(j['stats'] as Map?);
    final rs = List<int>.of(ratings)..[me] = st.rating;
    st.rating = newRating(mode, me, rs, winners, points);
    st.played++;
    final won = mode == Mode4.teams ? winners.contains(me) : winners.contains(me) && winners.length == 1;
    final draw = mode == Mode4.teams ? winners.isEmpty : winners.contains(me) && winners.length > 1;
    if (won) {
      st.wins++;
    } else if (draw) {
      st.draws++;
    } else {
      st.losses++;
    }
    st.best = max(st.best, st.rating);
    st.trend.add(st.rating);
    if (st.trend.length > 30) st.trend.removeAt(0);
    j['stats'] = st.toJson();
    await _save();
    return st;
  }

  // ---------- задача дня ----------

  /// Дни (ГГГГ-ММ-ДД), когда решена задача дня, — для бонуса в Winter Arc (читается синхронно).
  static Set<String> dailyDaysCache = {};

  /// Задачу дня решили — отправить очки Winter Arc (подключает реестр плагинов).
  static void Function()? onDaily;

  static Future<void> warmUp() async {
    final j = await _load();
    dailyDaysCache = {for (final d in (j['daily'] as List? ?? const [])) '$d'};
  }

  static Future<Set<String>> dailyDays() async {
    await warmUp();
    return dailyDaysCache;
  }

  /// Отметить задачу дня решённой. Возвращает серию дней подряд.
  static Future<int> markDaily(String day) async {
    final j = await _load();
    final set = {for (final d in (j['daily'] as List? ?? const [])) '$d', day};
    final list = set.toList()..sort();
    j['daily'] = list.length > 400 ? list.sublist(list.length - 400) : list;
    await _save();
    dailyDaysCache = set;
    onDaily?.call();
    return streakOf(set, day);
  }

  /// Серия: сколько дней подряд (до [today] включительно или до вчера) решена задача дня.
  static int streakOf(Set<String> days, String today) {
    var d = DateTime.parse(today);
    if (!days.contains(dayKey4(d))) d = d.subtract(const Duration(days: 1));
    var n = 0;
    while (days.contains(dayKey4(d))) {
      n++;
      d = d.subtract(const Duration(days: 1));
    }
    return n;
  }

  // ---------- достижения и уроки ----------

  static Future<Set<String>> achievements() async => {for (final x in ((await _load())['ach'] as List? ?? const [])) '$x'};

  /// Открыть достижения. Возвращает новые (которых ещё не было).
  static Future<List<String>> unlock(Iterable<String> ids) async {
    final j = await _load();
    final have = {for (final x in (j['ach'] as List? ?? const [])) '$x'};
    final fresh = [for (final id in ids) if (!have.contains(id)) id];
    if (fresh.isEmpty) return const [];
    j['ach'] = [...have, ...fresh];
    await _save();
    return fresh;
  }

  static Future<Set<String>> lessonsDone() async => {for (final x in ((await _load())['lessons'] as List? ?? const [])) '$x'};

  static Future<void> markLesson(String id) async {
    final j = await _load();
    j['lessons'] = {for (final x in (j['lessons'] as List? ?? const [])) '$x', id}.toList();
    await _save();
  }

  /// Побед подряд против ботов (для достижения).
  static Future<int> winStreak({required bool won}) async {
    final j = await _load();
    final n = won ? ((j['winStreak'] as num?)?.toInt() ?? 0) + 1 : 0;
    j['winStreak'] = n;
    await _save();
    return n;
  }

  // ---------- задачи ----------

  static Future<Set<String>> solved() async => {for (final x in ((await _load())['solved'] as List? ?? const [])) '$x'};

  static Future<void> markSolved(String id) async {
    final j = await _load();
    final s = {for (final x in (j['solved'] as List? ?? const [])) '$x', id};
    j['solved'] = s.toList();
    await _save();
  }
}
