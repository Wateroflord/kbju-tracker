import 'package:flutter_test/flutter_test.dart';
import 'package:kbju_tracker/plugins/guitar/pitch.dart';
import 'package:kbju_tracker/plugins/guitar/practice.dart';
import 'package:kbju_tracker/plugins/guitar/rhythm.dart';

void main() {
  group('Гитарный герой', () {
    test('раскладка по грифу: первая позиция', () {
      expect(placeNote(40), (0, 0)); // E2 — открытая 6-я
      expect(placeNote(43), (0, 3)); // G2 — 6-я, 3 лад
      expect(placeNote(57), (3, 2)); // A3 — 3-я, 2 лад
      expect(placeNote(60), (4, 1)); // C4 — 2-я, 1 лад
      expect(placeNote(64), (5, 0)); // E4 — открытая 1-я
      expect(placeNote(69), (5, 5)); // A4 — 1-я, 5 лад
      expect(placeNote(30), isNull);
    });

    test('все песни помещаются на гриф, ноты идут по порядку', () {
      expect(songs.length, greaterThanOrEqualTo(6));
      final ids = <String>{};
      for (final s in songs) {
        expect(ids.add(s.id), isTrue, reason: 'повтор id ${s.id}');
        expect(s.notes, isNotEmpty, reason: s.title);
        for (var i = 0; i < s.notes.length; i++) {
          final n = s.notes[i];
          expect(n.fret, inInclusiveRange(0, 12), reason: s.title);
          expect(n.string, inInclusiveRange(0, 5), reason: s.title);
          expect(tunings.first.midi[n.string] + n.fret, n.midi, reason: '${s.title}: нота $i');
          if (i > 0) expect(n.beat, greaterThan(s.notes[i - 1].beat), reason: s.title);
        }
      }
    });

    test('хроматика идёт по своей струне ладами 1–4', () {
      final s = songById('chrom')!;
      final frets = s.notes.take(4).map((n) => n.fret).toList();
      expect(frets, [1, 2, 3, 4]);
      expect(s.notes.take(4).every((n) => n.string == 0), isTrue);
    });

    test('высота: своя нота и октава засчитываются, соседняя — нет', () {
      expect(pitchMatches(hzOfMidi(57), 57), isTrue);
      expect(pitchMatches(hzOfMidi(69), 57), isTrue); // октава выше
      expect(pitchMatches(hzOfMidi(58), 57), isFalse);
      expect(pitchMatches(hzOfMidi(57) * 1.02, 57), isTrue); // +34 цента
    });

    test('оценка по времени', () {
      expect(judge(0), Hit.perfect);
      expect(judge(-100), Hit.perfect);
      expect(judge(200), Hit.good);
      expect(judge(-400), Hit.miss);
    });

    test('счёт: множитель за серию и сброс на промахе', () {
      final s = RScore();
      for (var i = 0; i < 10; i++) {
        s.add(Hit.perfect);
      }
      expect(s.points, 1000);
      expect(s.multiplier, 2);
      s.add(Hit.perfect);
      expect(s.points, 1200);
      s.add(Hit.miss);
      expect(s.combo, 0);
      expect(s.bestCombo, 11);
      expect(s.accuracy, 92);
      expect(s.stars, 2);
    });

    test('одна долгая нота не засчитывается дважды, повторный удар — да', () {
      final g = OnsetGate();
      final a = hzOfMidi(57);
      g.frame(0.1, a);
      expect(g.fresh(a), isTrue);
      g.consume(a);
      // Звучит дальше, затухает.
      g.frame(0.08, a);
      expect(g.fresh(a), isFalse);
      g.frame(0.06, a);
      expect(g.fresh(a), isFalse);
      // Новый удар по той же струне — громкость скачком выросла.
      g.frame(0.12, a);
      expect(g.fresh(a), isTrue);
      g.consume(a);
      // Другая нота — сразу свежая.
      g.frame(0.1, hzOfMidi(60));
      expect(g.fresh(hzOfMidi(60)), isTrue);
    });
  });

  group('Практика гитары', () {
    test('минуты по дням и серия', () {
      final log = PracticeLog();
      final today = DateTime(2026, 11, 29, 20);
      for (var i = 1; i <= 3; i++) {
        log.add(DateTime(2026, 11, 29 - i, 18), 20 * 60);
      }
      // Сегодня ещё не занимался — серия не сгорает.
      expect(log.streak(today, 15), 3);
      log.add(today, 10 * 60);
      expect(log.streak(today, 15), 3);
      log.add(today, 6 * 60);
      expect(log.streak(today, 15), 4);
      expect(log.bestStreak(15), 4);
      // Пропуск дня рвёт серию.
      expect(log.streak(DateTime(2026, 12, 1, 10), 15), 0);
      expect(log.lastDays(today, 3), [1200, 1200, 960]);
      expect(log.activeDays, 4);
    });

    test('лучшая серия через месяц', () {
      final log = PracticeLog();
      for (final d in [DateTime(2026, 10, 30), DateTime(2026, 10, 31), DateTime(2026, 11, 1), DateTime(2026, 11, 5)]) {
        log.add(d, 3600);
      }
      expect(log.bestStreak(10), 3);
    });

    test('сохранение в JSON', () {
      final log = PracticeLog()..add(DateTime(2026, 1, 2), 125);
      final back = PracticeLog.fromJson(log.toJson());
      expect(back.secondsOn(DateTime(2026, 1, 2)), 125);
      expect(PracticeLog.fromJson('мусор').days, isEmpty);
    });

    test('счётчик: несколько источников, запись при остановке, полночь', () {
      var t = DateTime(2026, 11, 29, 23, 50);
      final log = PracticeLog();
      final c = PracticeClock((d, s) => log.add(d, s), now: () => t);
      c.start('metronome');
      t = t.add(const Duration(minutes: 5));
      c.start('game');
      c.stop('metronome');
      expect(log.totalSeconds, 0); // игра ещё идёт
      t = t.add(const Duration(minutes: 10)); // 00:05 следующего дня
      c.stop('game');
      expect(log.secondsOn(DateTime(2026, 11, 29)), 10 * 60);
      expect(log.secondsOn(DateTime(2026, 11, 30)), 5 * 60);
      expect(c.running, isFalse);
    });

    test('формат времени', () {
      expect(fmtDuration(59), '0 мин');
      expect(fmtDuration(12 * 60), '12 мин');
      expect(fmtDuration(65 * 60), '1 ч 05 мин');
    });
  });
}
