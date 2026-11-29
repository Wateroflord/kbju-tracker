import 'pitch.dart';

/// Ритм-игра «Гитарный герой»: чистая логика (песни, раскладка по грифу, оценка попаданий).
/// Звук и рисование — в rhythm_screen.dart.

/// Нота песни. [beat] — когда (в долях от начала), [len] — длительность в долях.
class RNote {
  final double beat, len;
  final int midi;

  /// Струна: 0 — 6-я (толстая) … 5 — 1-я (тонкая), как в [Tuning.midi].
  final int string;
  final int fret;
  const RNote(this.beat, this.len, this.midi, this.string, this.fret);
}

class Song {
  final String id, title, subtitle;
  final int bpm;

  /// 1 — легко, 2 — средне, 3 — сложно.
  final int level;
  final List<RNote> notes;
  const Song(this.id, this.title, this.subtitle, this.bpm, this.level, this.notes);

  double get lengthBeats => notes.isEmpty ? 0 : notes.last.beat + notes.last.len;
}

const _std = [40, 45, 50, 55, 59, 64];

/// Где сыграть ноту в стандартном строе: самый низкий лад (первая позиция), при равенстве — более толстая струна.
/// Возвращает null, если нота вне грифа (ниже E2 или выше 1-й струны на [maxFret]).
(int string, int fret)? placeNote(int midi, {int maxFret = 12}) {
  (int, int)? best;
  for (var s = 0; s < _std.length; s++) {
    final f = midi - _std[s];
    if (f < 0 || f > maxFret) continue;
    // Первая позиция: лады 0–4 удобнее всего; среди них — та, где лад меньше.
    if (best == null || f < best.$2) best = (s, f);
  }
  return best;
}

/// Мелодия из пар (midi, длительность в долях) → ноты с раскладкой по грифу.
List<RNote> melody(List<(int, double)> seq) {
  final out = <RNote>[];
  var t = 0.0;
  for (final (midi, len) in seq) {
    if (midi > 0) {
      final p = placeNote(midi)!;
      out.add(RNote(t, len, midi, p.$1, p.$2));
    }
    t += len;
  }
  return out;
}

// Ноты MIDI для удобства записи песен.
const _e2 = 40, _g2 = 43, _a2 = 45, _b2 = 47, _c3 = 48, _d3 = 50, _e3 = 52, _f3 = 53, _g3 = 55, _a3 = 57;
const _b3 = 59, _c4 = 60, _d4 = 62, _e4 = 64, _f4 = 65, _g4 = 67, _a4 = 69;

/// Песни и упражнения: только народные/классические мелодии (общественное достояние) и свои упражнения.
final List<Song> songs = [
  Song('open', 'Открытые струны', 'Разминка: каждая струна без зажатия, с 6-й до 1-й', 70, 1, melody([
    for (var r = 0; r < 2; r++) ...[for (final m in _std) (m, 1.0)],
    for (final m in _std.reversed) (m, 1.0),
    (_e2, 2.0),
  ])),
  Song('cscale', 'Гамма до мажор', 'До-ре-ми-фа-соль-ля-си-до вверх и вниз', 80, 1, melody([
    for (final m in [_c3, _d3, _e3, _f3, _g3, _a3, _b3, _c4]) (m, 1.0),
    for (final m in [_b3, _a3, _g3, _f3, _e3, _d3]) (m, 1.0),
    (_c3, 2.0),
  ])),
  Song('twinkle', 'Звёздочка', 'Twinkle Twinkle Little Star — самая простая мелодия', 90, 1, melody([
    for (final line in [
      [_c4, _c4, _g4, _g4, _a4, _a4, _g4],
      [_f4, _f4, _e4, _e4, _d4, _d4, _c4],
      [_g4, _g4, _f4, _f4, _e4, _e4, _d4],
      [_g4, _g4, _f4, _f4, _e4, _e4, _d4],
      [_c4, _c4, _g4, _g4, _a4, _a4, _g4],
      [_f4, _f4, _e4, _e4, _d4, _d4, _c4],
    ]) ...[for (var i = 0; i < line.length; i++) (line[i], i == line.length - 1 ? 2.0 : 1.0)],
  ])),
  Song('ode', 'Ода к радости', 'Бетховен, 9-я симфония', 100, 1, melody([
    (_e4, 1), (_e4, 1), (_f4, 1), (_g4, 1), (_g4, 1), (_f4, 1), (_e4, 1), (_d4, 1),
    (_c4, 1), (_c4, 1), (_d4, 1), (_e4, 1), (_e4, 1.5), (_d4, 0.5), (_d4, 2),
    (_e4, 1), (_e4, 1), (_f4, 1), (_g4, 1), (_g4, 1), (_f4, 1), (_e4, 1), (_d4, 1),
    (_c4, 1), (_c4, 1), (_d4, 1), (_e4, 1), (_d4, 1.5), (_c4, 0.5), (_c4, 2),
    (_d4, 1), (_d4, 1), (_e4, 1), (_c4, 1), (_d4, 1), (_e4, 0.5), (_f4, 0.5), (_e4, 1), (_c4, 1),
    (_d4, 1), (_e4, 0.5), (_f4, 0.5), (_e4, 1), (_d4, 1), (_c4, 1), (_d4, 1), (_g3, 2),
    (_e4, 1), (_e4, 1), (_f4, 1), (_g4, 1), (_g4, 1), (_f4, 1), (_e4, 1), (_d4, 1),
    (_c4, 1), (_c4, 1), (_d4, 1), (_e4, 1), (_d4, 1.5), (_c4, 0.5), (_c4, 2),
  ])),
  Song('jingle', 'Jingle Bells', 'Зимняя классика (припев)', 110, 2, melody([
    (_e4, 1), (_e4, 1), (_e4, 2), (_e4, 1), (_e4, 1), (_e4, 2),
    (_e4, 1), (_g4, 1), (_c4, 1.5), (_d4, 0.5), (_e4, 4),
    (_f4, 1), (_f4, 1), (_f4, 1.5), (_f4, 0.5), (_f4, 1), (_e4, 1), (_e4, 1), (_e4, 0.5), (_e4, 0.5),
    (_e4, 1), (_d4, 1), (_d4, 1), (_e4, 1), (_d4, 2), (_g4, 2),
    (_e4, 1), (_e4, 1), (_e4, 2), (_e4, 1), (_e4, 1), (_e4, 2),
    (_e4, 1), (_g4, 1), (_c4, 1.5), (_d4, 0.5), (_e4, 4),
    (_f4, 1), (_f4, 1), (_f4, 1.5), (_f4, 0.5), (_f4, 1), (_e4, 1), (_e4, 1), (_e4, 0.5), (_e4, 0.5),
    (_g4, 1), (_g4, 1), (_f4, 1), (_d4, 1), (_c4, 4),
  ])),
  Song('pent', 'Пентатоника ми минор', 'Главная гамма рока и блюза, 1-я позиция', 90, 2, melody([
    for (final m in [_e2, _g2, _a2, _b2, _d3, _e3, _g3, _a3, _b3, _d4, _e4, _g4]) (m, 1.0),
    for (final m in [_e4, _d4, _b3, _a3, _g3, _e3, _d3, _b2, _a2, _g2]) (m, 1.0),
    (_e2, 2.0),
  ])),
  Song('korob', 'Коробейники', 'Русская народная (её знают по «Тетрису»)', 120, 3, melody([
    (_e4, 1), (_b3, 0.5), (_c4, 0.5), (_d4, 1), (_c4, 0.5), (_b3, 0.5),
    (_a3, 1), (_a3, 0.5), (_c4, 0.5), (_e4, 1), (_d4, 0.5), (_c4, 0.5),
    (_b3, 1.5), (_c4, 0.5), (_d4, 1), (_e4, 1), (_c4, 1), (_a3, 1), (_a3, 2),
    (0, 0.5), (_d4, 1), (_f4, 0.5), (_a4, 1), (_g4, 0.5), (_f4, 0.5),
    (_e4, 1.5), (_c4, 0.5), (_e4, 1), (_d4, 0.5), (_c4, 0.5),
    (_b3, 1), (_b3, 0.5), (_c4, 0.5), (_d4, 1), (_e4, 1), (_c4, 1), (_a3, 1), (_a3, 2),
  ])),
  Song('chrom', 'Хроматика 1-2-3-4', 'Упражнение для пальцев: лады 1–4 на каждой струне', 70, 3, melody([
    for (final open in _std) ...[for (var f = 1; f <= 4; f++) (open + f, 1.0)],
    (_e2, 2.0),
  ]).map((n) => n.midi == _e2 ? n : _onString(n)).toList()),
];

/// Для хроматики ноты должны идти по своей струне (а не перескакивать на соседнюю открытую).
RNote _onString(RNote n) {
  for (var s = _std.length - 1; s >= 0; s--) {
    final f = n.midi - _std[s];
    if (f >= 1 && f <= 4) return RNote(n.beat, n.len, n.midi, s, f);
  }
  return n;
}

Song? songById(String id) {
  for (final s in songs) {
    if (s.id == id) return s;
  }
  return null;
}

/// Подходит ли услышанная частота к ноте. Октаву вверх/вниз прощаем: микрофон телефона
/// часто слышит обертон громче основного тона.
bool pitchMatches(double hz, int midi, {double tolCents = 60}) {
  final m = midiOf(hz);
  for (final o in const [0, 12, -12]) {
    if (((m - (midi + o)) * 100).abs() <= tolCents) return true;
  }
  return false;
}

enum Hit { perfect, good, miss }

/// Оценка по ошибке во времени (мс, со знаком).
Hit judge(double errorMs, {double perfectMs = 110, double goodMs = 240}) {
  final e = errorMs.abs();
  if (e <= perfectMs) return Hit.perfect;
  if (e <= goodMs) return Hit.good;
  return Hit.miss;
}

/// «Свежесть» звука: одну и ту же долгую ноту нельзя засчитать дважды. Новая нота — это
/// удар по струне (громкость резко выросла), смена высоты или пауза между нотами.
class OnsetGate {
  double _prevRms = 0;
  double? _armedOff; // midi последней засчитанной ноты (дробное), пока не «перезаряжено»
  bool _onset = false;

  /// Скармливаем каждый кадр анализа. [hz] — null, если высоты нет.
  void frame(double rms, double? hz) {
    _onset = rms > 0.012 && rms > _prevRms * 1.45;
    _prevRms = rms;
    final off = _armedOff;
    if (off == null) return;
    if (_onset || hz == null || (midiOf(hz) - off).abs() > 0.6) _armedOff = null;
  }

  /// Можно ли засчитать звук [hz] как новую ноту.
  bool fresh(double hz) {
    final off = _armedOff;
    return off == null || _onset || (midiOf(hz) - off).abs() > 0.6;
  }

  /// Нота засчитана — до следующего удара её не повторяем.
  void consume(double hz) {
    _armedOff = midiOf(hz);
    _onset = false;
  }
}

/// Счёт партии.
class RScore {
  int perfect = 0, good = 0, miss = 0, combo = 0, bestCombo = 0, points = 0;

  int get total => perfect + good + miss;

  /// Множитель за серию: ×1, ×2 с 10, ×3 с 20, ×4 с 30 нот подряд.
  int get multiplier => 1 + (combo ~/ 10).clamp(0, 3);

  /// Точность 0–100: идеально = 1, хорошо = 0,6.
  int get accuracy => total == 0 ? 0 : ((perfect + good * 0.6) * 100 / total).round();

  /// Звёзды 0–3.
  int get stars => accuracy >= 95 ? 3 : (accuracy >= 80 ? 2 : (accuracy >= 60 ? 1 : 0));

  void add(Hit h) {
    switch (h) {
      case Hit.perfect:
        perfect++;
      case Hit.good:
        good++;
      case Hit.miss:
        miss++;
    }
    if (h == Hit.miss) {
      combo = 0;
    } else {
      points += (h == Hit.perfect ? 100 : 50) * multiplier;
      combo++;
      if (combo > bestCombo) bestCombo = combo;
    }
  }
}

/// Номер струны, как говорят гитаристы (1 — тонкая).
int stringNumber(int s) => 6 - s;
