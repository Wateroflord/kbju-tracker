import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';

import '../../platform.dart';
import '../common/ui.dart';
import 'app.dart' show GuitarStore;
import 'pitch.dart';
import 'practice_screen.dart' show Practice;
import 'rhythm.dart';

/// Цвета струн (как в Rocksmith-подобных играх): индекс 0 — 6-я струна.
const _stringColors = [
  Color(0xFFB57BFF), // 6 — фиолетовая
  Color(0xFF5EE6A8), // 5 — зелёная
  Color(0xFFFF9D4D), // 4 — оранжевая
  Color(0xFF6FA8FF), // 3 — синяя
  Color(0xFFFFE066), // 2 — жёлтая
  Color(0xFFFF6B8A), // 1 — красная
];

// ───────────────────────────── Меню игры ─────────────────────────────

class RhythmMenu extends StatefulWidget {
  const RhythmMenu({super.key});

  @override
  State<RhythmMenu> createState() => _RhythmMenuState();
}

class _RhythmMenuState extends State<RhythmMenu> {
  bool get wait => GuitarStore.data['rg_wait'] != false;
  int get speed => GuitarStore.get('rg_speed', 100);

  Future<void> _play(Song s) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => RhythmGame(song: s, wait: wait, speed: speed / 100)));
    if (mounted) setState(() {});
  }

  void _latency() {
    var v = GuitarStore.get('rg_latency', 150).toDouble();
    showModalBottomSheet(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('Задержка микрофона', style: W.h2),
              const SizedBox(height: 6),
              const Text(
                'Телефон слышит звук чуть позже, чем ты ударил по струне. Если в режиме «На время» '
                'часто пишет «рано» или «поздно» при ровной игре — подвинь ползунок.',
                style: W.small,
              ),
              Slider(
                value: v,
                min: 0,
                max: 400,
                divisions: 40,
                label: '${v.round()} мс',
                onChanged: (x) {
                  set(() => v = x);
                  GuitarStore.set('rg_latency', x.round());
                },
              ),
              Center(child: Text('${v.round()} мс', style: W.body)),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 24), children: [
        Row(children: [
          const Expanded(child: Text('Гитарный герой', style: W.h1)),
          IconButton(onPressed: _latency, icon: const Icon(Icons.settings_voice), tooltip: 'Задержка микрофона'),
        ]),
        const SizedBox(height: 4),
        const Text(
          'Играй на настоящей гитаре — приложение слушает через микрофон. Ноты едут справа налево по струнам, '
          'цифра — лад (0 — открытая струна). Сыграй, когда нота дойдёт до линии.',
          style: W.small,
        ),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          Chip2('🐢 Ждать меня', selected: wait, onTap: () => setState(() {
                GuitarStore.set('rg_wait', true);
              })),
          Chip2('⏱ На время', selected: !wait, onTap: () => setState(() {
                GuitarStore.set('rg_wait', false);
              })),
        ]),
        const SizedBox(height: 6),
        Text(
          wait
              ? 'Песня останавливается и ждёт, пока не сыграешь правильную ноту. Для разучивания.'
              : 'Ноты не ждут: очки за точность и серию, как в Guitar Hero.',
          style: W.small,
        ),
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final sp in const [50, 75, 100])
            Chip2('Скорость $sp%', selected: speed == sp, onTap: () => setState(() {
                      GuitarStore.set('rg_speed', sp);
                    })),
        ]),
        const Section('Песни и упражнения'),
        for (final s in songs) _songCard(s),
        const SizedBox(height: 8),
        const WCard(
          child: Text(
            'Совет: настрой гитару тюнером перед игрой, положи телефон рядом с гитарой и играй в тишине. '
            'Одна нота за раз — аккорды игра пока не слышит.',
            style: W.small,
          ),
        ),
      ]);

  Widget _songCard(Song s) {
    final r = GuitarStore.data['rg_time_${s.id}'];
    final w = GuitarStore.data['rg_wait_${s.id}'];
    final stars = r is Map ? (r['s'] as num?)?.toInt() ?? 0 : 0;
    final pts = r is Map ? (r['p'] as num?)?.toInt() ?? 0 : 0;
    final learned = w is Map;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: WCard(
        onTap: () => _play(s),
        child: Row(children: [
          Column(children: [
            for (var i = 3; i >= 1; i--)
              Container(
                width: 8,
                height: 8,
                margin: const EdgeInsets.all(1.5),
                decoration: BoxDecoration(shape: BoxShape.circle, color: s.level >= i ? W.accent : W.surface2),
              ),
          ]),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(s.title, style: W.h2),
              Text(s.subtitle, style: W.small),
              const SizedBox(height: 2),
              Text(
                [
                  '${s.notes.length} нот · ${s.bpm} уд/мин',
                  if (learned) 'разучено ✓',
                  if (pts > 0) 'рекорд $pts',
                ].join(' · '),
                style: W.small.copyWith(color: W.muted),
              ),
            ]),
          ),
          if (stars > 0) Text('★' * stars, style: const TextStyle(color: W.warn, fontSize: 18)),
          const Icon(Icons.play_arrow),
        ]),
      ),
    );
  }
}

// ───────────────────────────── Сама игра ─────────────────────────────

class RhythmGame extends StatefulWidget {
  final Song song;
  final bool wait;
  final double speed;
  const RhythmGame({super.key, required this.song, required this.wait, required this.speed});

  @override
  State<RhythmGame> createState() => _RhythmGameState();
}

class _RhythmGameState extends State<RhythmGame> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const _rate = 44100;
  static const _leadIn = 3.0; // секунд до первой ноты
  static const _goodMs = 240.0;

  late final Ticker _ticker;
  Duration _lastTick = Duration.zero;

  AudioRecorder? _rec;
  StreamSubscription<Uint8List>? _sub;
  final _buf = Float64List(2048); // 22050 Гц после прореживания
  int _filled = 0, _sinceLast = 0;
  final _gate = OnsetGate();

  /// Позиция песни в секундах (отрицательная — отсчёт перед началом).
  double pos = -_leadIn;
  bool running = false, finished = false, paused = false, needMic = false;
  String? error;

  late final List<Hit?> results = List.filled(widget.song.notes.length, null);
  late final List<int> tries = List.filled(widget.song.notes.length, 0); // ошибки в режиме «ждать»
  int next = 0; // для режима «ждать»: какую ноту ждём
  final score = RScore();
  String? flash; // «Идеально!» / «Мимо»
  Color flashColor = W.good;
  DateTime _flashAt = DateTime(2000);
  double? heardHz;
  DateTime _heardAt = DateTime(2000);

  double get _latency => GuitarStore.get('rg_latency', 150) / 1000;
  double get _secPerBeat => 60 / (widget.song.bpm * widget.speed);
  double noteTime(RNote n) => n.beat * _secPerBeat;
  double get _endTime => widget.song.lengthBeats * _secPerBeat + 1.2;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ticker = createTicker(_onTick);
    _startMic();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker.dispose();
    _stopMic();
    Practice.stop('game');
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && running && !finished) _pause();
  }

  Future<void> _startMic() async {
    try {
      if (isAndroid && !await Permission.microphone.isGranted) {
        final st = await Permission.microphone.request();
        if (!st.isGranted) {
          setState(() {
            needMic = true;
            error = st.isPermanentlyDenied
                ? 'Доступ к микрофону запрещён. Включи его: Настройки → Приложения → КБЖУ Трекер → Разрешения → Микрофон.'
                : 'Игре нужен микрофон, чтобы слышать гитару. Звук никуда не отправляется.';
          });
          return;
        }
      }
      final rec = _rec ??= AudioRecorder();
      if (!await rec.hasPermission()) {
        setState(() {
          needMic = true;
          error = 'Игре нужен микрофон, чтобы слышать гитару.';
        });
        return;
      }
      final stream = await rec.startStream(const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: _rate,
        numChannels: 1,
        echoCancel: false,
        noiseSuppress: false,
        autoGain: false,
      ));
      _sub = stream.listen(_onData, onError: (Object e) => setState(() => error = 'Микрофон: $e'));
      setState(() {
        needMic = false;
        error = null;
      });
      _begin();
    } catch (e) {
      setState(() => error = 'Не удалось включить микрофон: $e');
    }
  }

  Future<void> _stopMic() async {
    await _sub?.cancel();
    _sub = null;
    try {
      await _rec?.stop();
      await _rec?.dispose();
    } catch (_) {}
    _rec = null;
  }

  void _begin() {
    running = true;
    _lastTick = Duration.zero;
    if (!_ticker.isActive) _ticker.start();
    Practice.start('game');
  }

  void _pause() {
    if (paused) return;
    _ticker.stop();
    Practice.stop('game');
    setState(() => paused = true);
  }

  void _resume() {
    setState(() => paused = false);
    _lastTick = Duration.zero;
    _ticker.start();
    Practice.start('game');
  }

  void _restart() {
    setState(() {
      pos = -_leadIn;
      next = 0;
      for (var i = 0; i < results.length; i++) {
        results[i] = null;
        tries[i] = 0;
      }
      score
        ..perfect = 0
        ..good = 0
        ..miss = 0
        ..combo = 0
        ..bestCombo = 0
        ..points = 0;
      finished = false;
      paused = false;
      flash = null;
    });
    _lastTick = Duration.zero;
    if (!_ticker.isActive) _ticker.start();
    Practice.start('game');
  }

  void _onTick(Duration elapsed) {
    final dt = _lastTick == Duration.zero ? 0.0 : (elapsed - _lastTick).inMicroseconds / 1e6;
    _lastTick = elapsed;
    if (paused || finished) return;
    var p = pos + math.min(dt, 0.1);
    final notes = widget.song.notes;
    if (widget.wait) {
      // Доезжаем до ждущей ноты и стоим.
      if (next < notes.length) p = math.min(p, noteTime(notes[next]));
    } else {
      // Опоздали дальше окна — промах.
      final late = p - _latency - _goodMs / 1000;
      for (var i = 0; i < notes.length; i++) {
        if (results[i] != null) continue;
        if (noteTime(notes[i]) < late) {
          results[i] = Hit.miss;
          score.add(Hit.miss);
          _showFlash('Мимо', W.bad);
        } else {
          break;
        }
      }
    }
    pos = p;
    final allDone = widget.wait ? next >= notes.length : !results.contains(null);
    if (allDone && pos >= (notes.isEmpty ? 0 : noteTime(notes.last)) + 0.3) {
      if (pos >= _endTime || widget.wait) _finish();
    }
    setState(() {});
  }

  void _onData(Uint8List bytes) {
    final s = pcm16ToFloat(bytes);
    for (var i = 0; i + 1 < s.length; i += 2) {
      final v = (s[i] + s[i + 1]) / 2;
      if (_filled < _buf.length) {
        _buf[_filled++] = v;
      } else {
        _buf.setRange(0, _buf.length - 1, _buf, 1);
        _buf[_buf.length - 1] = v;
      }
      _sinceLast++;
    }
    if (_filled < _buf.length || _sinceLast < 1024) return;
    _sinceLast = 0;
    // Громкость последнего отрезка — для поиска удара по струне.
    var e = 0.0;
    for (var i = _buf.length - 1024; i < _buf.length; i++) {
      e += _buf[i] * _buf[i];
    }
    final rms = math.sqrt(e / 1024);
    final hz = detectPitch(_buf, _rate ~/ 2, minHz: 75, maxHz: 1000);
    _gate.frame(rms, hz);
    if (hz != null) {
      heardHz = hz;
      _heardAt = DateTime.now();
    }
    if (hz == null || !running || paused || finished || pos < -0.5) return;
    if (!_gate.fresh(hz)) return;
    _tryHit(hz);
  }

  void _tryHit(double hz) {
    final notes = widget.song.notes;
    if (widget.wait) {
      if (next >= notes.length) return;
      final n = notes[next];
      // Ждём, только когда нота почти доехала до линии.
      if (noteTime(n) - pos > 0.6) return;
      if (pitchMatches(hz, n.midi)) {
        _gate.consume(hz);
        final h = tries[next] == 0 ? Hit.perfect : Hit.good;
        results[next] = h;
        score.add(h);
        next++;
        _showFlash(h == Hit.perfect ? 'Чисто!' : 'Есть', W.good);
        HapticFeedback.selectionClick();
      } else {
        _gate.consume(hz);
        tries[next]++;
        _showFlash('Не та нота — нужна ${noteName(n.midi)}', W.warn);
      }
      return;
    }
    // Режим «на время»: ближайшая несыгранная нота той же высоты в окне.
    final t = pos - _latency;
    int? best;
    var bestErr = double.infinity;
    for (var i = 0; i < notes.length; i++) {
      if (results[i] != null) continue;
      final err = (t - noteTime(notes[i])) * 1000;
      if (err < -_goodMs) break;
      if (err.abs() <= _goodMs && err.abs() < bestErr.abs() && pitchMatches(hz, notes[i].midi)) {
        best = i;
        bestErr = err;
      }
    }
    if (best == null) return;
    _gate.consume(hz);
    final h = judge(bestErr);
    results[best] = h;
    score.add(h);
    if (h == Hit.perfect) {
      _showFlash(score.combo >= 10 ? 'Идеально! ×${score.multiplier}' : 'Идеально!', W.good);
    } else {
      _showFlash(bestErr < 0 ? 'Рано' : 'Поздно', W.warn);
    }
  }

  void _showFlash(String text, Color c) {
    flash = text;
    flashColor = c;
    _flashAt = DateTime.now();
  }

  Future<void> _finish() async {
    if (finished) return;
    finished = true;
    _ticker.stop();
    Practice.stop('game');
    HapticFeedback.heavyImpact();
    final id = widget.song.id;
    if (widget.wait) {
      final old = GuitarStore.data['rg_wait_$id'];
      final oldAcc = old is Map ? (old['a'] as num?)?.toInt() ?? 0 : 0;
      if (score.accuracy >= oldAcc) await GuitarStore.set('rg_wait_$id', {'a': score.accuracy, 't': DateTime.now().millisecondsSinceEpoch});
    } else {
      final old = GuitarStore.data['rg_time_$id'];
      final oldP = old is Map ? (old['p'] as num?)?.toInt() ?? 0 : 0;
      if (score.points > oldP) {
        await GuitarStore.set('rg_time_$id', {'p': score.points, 's': score.stars, 'a': score.accuracy, 'c': score.bestCombo});
        _record = oldP > 0;
      }
    }
    if (mounted) setState(() {});
  }

  bool _record = false;

  @override
  Widget build(BuildContext context) {
    final notes = widget.song.notes;
    final showFlash = flash != null && DateTime.now().difference(_flashAt).inMilliseconds < 700;
    final heard = heardHz != null && DateTime.now().difference(_heardAt).inMilliseconds < 400 ? heardHz : null;
    RNote? upcoming;
    if (widget.wait) {
      if (next < notes.length) upcoming = notes[next];
    } else {
      final i = results.indexOf(null);
      if (i >= 0) upcoming = notes[i];
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.song.title),
        actions: [
          if (running && !finished)
            IconButton(onPressed: paused ? _resume : _pause, icon: Icon(paused ? Icons.play_arrow : Icons.pause)),
          IconButton(onPressed: _restart, icon: const Icon(Icons.replay), tooltip: 'Заново'),
        ],
      ),
      body: SafeArea(
        child: error != null
            ? Padding(
                padding: const EdgeInsets.all(16),
                child: WCard(
                  borderColor: W.bad,
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(error!, style: W.body),
                    const SizedBox(height: 8),
                    Wrap(spacing: 8, children: [
                      if (needMic) FilledButton(onPressed: _startMic, child: const Text('Разрешить микрофон')),
                      if (isAndroid) OutlinedButton(onPressed: openAppSettings, child: const Text('Настройки')),
                    ]),
                  ]),
                ),
              )
            : finished
                ? _results()
                : Column(children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: Row(children: [
                        Text(widget.wait ? 'Нот: ${score.total}/${notes.length}' : '${score.points}', style: W.h1),
                        const Spacer(),
                        if (!widget.wait && score.combo > 1) Text('серия ${score.combo} · ×${score.multiplier}', style: W.h2.copyWith(color: W.warn)),
                      ]),
                    ),
                    const SizedBox(height: 6),
                    Expanded(
                      child: Stack(children: [
                        Positioned.fill(
                          child: CustomPaint(painter: _Highway(notes, results, pos, _secPerBeat, widget.wait ? next : -1)),
                        ),
                        if (pos < 0)
                          Center(
                            child: Text('${(-pos).ceil()}', style: const TextStyle(fontSize: 90, fontWeight: FontWeight.w900, color: W.text)),
                          ),
                        if (showFlash)
                          Align(
                            alignment: const Alignment(0, -0.85),
                            child: Text(flash!, style: W.h1.copyWith(color: flashColor)),
                          ),
                        if (paused)
                          const Center(child: Text('Пауза', style: TextStyle(fontSize: 48, fontWeight: FontWeight.w900, color: W.text))),
                      ]),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                      child: Row(children: [
                        Expanded(
                          child: upcoming == null
                              ? const SizedBox.shrink()
                              : Text(
                                  '${stringNumber(upcoming.string)}-я струна · ${upcoming.fret == 0 ? 'открытая' : '${upcoming.fret} лад'} · ${noteName(upcoming.midi)}',
                                  style: W.h2.copyWith(color: _stringColors[upcoming.string]),
                                ),
                        ),
                        Icon(Icons.mic, size: 18, color: heard != null ? W.good : W.muted),
                        const SizedBox(width: 4),
                        SizedBox(
                          width: 44,
                          child: Text(heard == null ? '—' : noteName(midiOf(heard).round()), style: W.body),
                        ),
                      ]),
                    ),
                  ]),
      ),
    );
  }

  Widget _results() {
    final s = score;
    return ListView(padding: const EdgeInsets.all(20), children: [
      const SizedBox(height: 10),
      Center(
        child: Text(
          widget.wait ? 'Разучено!' : (s.stars == 3 ? 'Идеально!' : (s.stars >= 1 ? 'Пройдено!' : 'Попробуй ещё')),
          style: W.h1,
        ),
      ),
      const SizedBox(height: 10),
      Center(child: Text('★' * s.stars + '☆' * (3 - s.stars), style: const TextStyle(fontSize: 44, color: W.warn))),
      const SizedBox(height: 10),
      if (!widget.wait) Center(child: Text('${s.points} очков${_record ? ' — новый рекорд!' : ''}', style: W.h2)),
      Center(child: Text('Точность ${s.accuracy}%', style: W.body)),
      const SizedBox(height: 16),
      WCard(
        child: Column(children: [
          _row(widget.wait ? 'С первого раза' : 'Идеально', '${s.perfect}', W.good),
          _row(widget.wait ? 'Не с первого раза' : 'Хорошо', '${s.good}', W.warn),
          if (!widget.wait) _row('Мимо', '${s.miss}', W.bad),
          if (!widget.wait) _row('Лучшая серия', '${s.bestCombo}', W.text),
          if (widget.wait) _row('Ошибок', '${tries.fold<int>(0, (a, b) => a + b)}', W.bad),
        ]),
      ),
      const SizedBox(height: 16),
      if (widget.wait && s.accuracy >= 90)
        const Padding(
          padding: EdgeInsets.only(bottom: 12),
          child: Text('Мелодия выучена — попробуй режим «На время» в меню игры.', style: W.small, textAlign: TextAlign.center),
        ),
      SizedBox(
        height: 52,
        child: FilledButton.icon(onPressed: _restart, icon: const Icon(Icons.replay), label: const Text('Ещё раз')),
      ),
      const SizedBox(height: 8),
      SizedBox(
        height: 48,
        child: OutlinedButton(onPressed: () => Navigator.pop(context), child: const Text('К песням')),
      ),
    ]);
  }

  Widget _row(String a, String b, Color c) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [Expanded(child: Text(a, style: W.body)), Text(b, style: W.h2.copyWith(color: c))]),
      );
}

/// Дорожка: 6 струн (сверху 1-я, как в табулатуре), ноты едут к линии слева.
class _Highway extends CustomPainter {
  final List<RNote> notes;
  final List<Hit?> results;
  final double pos, secPerBeat;
  final int waiting;
  _Highway(this.notes, this.results, this.pos, this.secPerBeat, this.waiting);

  static const _hitX = 64.0, _pxPerSec = 170.0;

  @override
  void paint(Canvas canvas, Size size) {
    final top = 24.0, bottom = size.height - 24;
    final gap = (bottom - top) / 5;
    double yOf(int s) => top + (5 - s) * gap; // 1-я струна сверху

    // Струны.
    for (var s = 0; s < 6; s++) {
      final p = Paint()
        ..color = _stringColors[s].withValues(alpha: 0.45)
        ..strokeWidth = 1 + (5 - s) * 0.35;
      canvas.drawLine(Offset(0, yOf(s)), Offset(size.width, yOf(s)), p);
      final tp = TextPainter(
        text: TextSpan(text: '${stringNumber(s)}', style: TextStyle(color: _stringColors[s], fontSize: 11, fontWeight: FontWeight.w700)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(6, yOf(s) - tp.height / 2));
    }
    // Линия удара.
    canvas.drawRect(
      Rect.fromLTRB(_hitX - 3, top - 16, _hitX + 3, bottom + 16),
      Paint()..color = W.text.withValues(alpha: 0.85),
    );

    for (var i = 0; i < notes.length; i++) {
      final n = notes[i];
      final t = n.beat * secPerBeat;
      final x = _hitX + (t - pos) * _pxPerSec;
      final tail = n.len * secPerBeat * _pxPerSec;
      if (x + tail < -20) continue;
      if (x > size.width + 30) break;
      final y = yOf(n.string);
      final r = results[i];
      final base = _stringColors[n.string];
      final color = switch (r) {
        Hit.perfect => W.good,
        Hit.good => W.warn,
        Hit.miss => W.bad.withValues(alpha: 0.5),
        null => base,
      };
      if (r != null && r != Hit.miss && x < _hitX - 40) continue; // сыгранные исчезают за линией
      // Хвост длительности.
      if (tail > 30 && r == null) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(x, y - 4, tail - 8, 8), const Radius.circular(4)),
          Paint()..color = base.withValues(alpha: 0.28),
        );
      }
      final big = i == waiting;
      final rad = big ? 18.0 : 15.0;
      canvas.drawCircle(Offset(x, y), rad, Paint()..color = color);
      if (big) {
        canvas.drawCircle(
          Offset(x, y),
          rad + 5,
          Paint()
            ..color = W.text
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        );
      }
      final tp = TextPainter(
        text: TextSpan(text: '${n.fret}', style: const TextStyle(color: Color(0xFF0A1020), fontSize: 15, fontWeight: FontWeight.w900)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(x - tp.width / 2, y - tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(_Highway old) => true;
}
