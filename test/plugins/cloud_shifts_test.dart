import 'package:flutter_test/flutter_test.dart';
import 'package:kbju_tracker/cloud_backup.dart';
import 'package:kbju_tracker/plugins/shifts/models.dart';

void main() {
  group('Копия на сервер', () {
    test('упаковка и распаковка', () {
      final text = CloudBackup.bundle('{"a":1}', {'expiry/data.json': '[1]', 'guitar/guitar.json': '{}'});
      final back = CloudBackup.unbundle(text)!;
      expect(back.$1, '{"a":1}');
      expect(back.$2['expiry/data.json'], '[1]');
      expect(back.$2.length, 2);
    });

    test('чужие файлы и пути наружу не пускаем', () {
      expect(CloudBackup.unbundle('мусор'), isNull);
      expect(CloudBackup.unbundle('{"app":"other","kbju":"{}"}'), isNull);
      final t = CloudBackup.bundle('{}', {'../evil.json': 'x', '/etc/passwd': 'x', 'C:/x.json': 'x', 'ok/a.json': 'y'});
      expect(CloudBackup.unbundle(t)!.$2.keys, ['ok/a.json']);
    });
  });

  group('Смены в календарь', () {
    final now = DateTime(2026, 12, 1, 6);
    const past = Shift(id: 'p', day: '2026-11-20', start: 8 * 60, end: 16 * 60);
    const next = Shift(id: 'n1', day: '2026-12-02', start: 8 * 60, end: 16 * 60, note: 'касса; утро');
    const night = Shift(id: 'n2', day: '2026-12-03', start: 22 * 60, end: 6 * 60);

    test('.ics: только будущие, местное время, ночная смена до утра', () {
      final ics = shiftsIcs([past, next, night], from: now, remindMin: 60);
      expect('BEGIN:VEVENT'.allMatches(ics).length, 2);
      expect(ics, contains('DTSTART:20261202T080000'));
      expect(ics, contains('DTEND:20261202T160000'));
      expect(ics, contains('DTEND:20261204T060000'));
      expect(ics, contains(r'SUMMARY:Смена · касса\; утро'));
      expect(ics, contains('TRIGGER:-PT60M'));
      expect(ics, contains('UID:n1@winter-shifts'));
      expect(ics.startsWith('BEGIN:VCALENDAR\r\n'), isTrue);
      expect(ics.trimRight().endsWith('END:VCALENDAR'), isTrue);
    });

    test('без напоминания и ссылка в Google Календарь', () {
      expect(shiftsIcs([next], from: now), isNot(contains('VALARM')));
      final u = googleCalendarLink(next);
      expect(u.host, 'calendar.google.com');
      expect(u.queryParameters['dates'], '20261202T080000/20261202T160000');
      expect(u.queryParameters['text'], 'Смена · касса; утро');
    });
  });
}
