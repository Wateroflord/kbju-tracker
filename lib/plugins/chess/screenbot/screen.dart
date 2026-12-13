import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:chess/chess.dart' as ch;
import 'package:flutter/material.dart';

import '../../common/ui.dart';
import '../board.dart' show sanOf;
import '../engine.dart';
import 'core.dart';
import 'win_screen.dart';

/// Бот для доски на экране (только Windows): выделяешь доску в браузере или в другой программе,
/// бот следит за ходами, считает ответ Stockfish и сам двигает фигуру мышкой.
/// Для игры с ботами на сайтах и в своих играх.
class ScreenBotScreen extends StatefulWidget {
  const ScreenBotScreen({super.key});

  @override
  State<ScreenBotScreen> createState() => _ScreenBotScreenState();
}

enum _Phase { stopped, running, paused }

class _ScreenBotScreenState extends State<ScreenBotScreen> {
  final _store = JsonStore('screenbot.json');

  BoardRect? rect;
  Calib? calib;

  // Настройки.
  int skill = 20;
  int movetime = 800;
  int delayMs = 300;
  bool drag = false;
  bool hintOnly = false;

  // Партия.
  ch.Chess game = ch.Chess();
  final san = <String>[];
  _Phase phase = _Phase.stopped;
  String status = '';
  String? best;
  bool thinking = false;
  Map<String, String>? _last;
  int _unknown = 0;
  String? _pending;
  DateTime _pendingAt = DateTime.now();
  int _retries = 0;
  Timer? _timer;
  bool _f8 = false, _f9 = false;
  List<List<String>>? preview;
  int _countdown = 0;

  bool get myWhite => !(calib?.flipped ?? false);
  bool get myTurn => (game.turn == ch.Color.WHITE) == myWhite;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    final j = await _store.read();
    if (!mounted) return;
    setState(() {
      rect = BoardRect.fromJson(j['rect']);
      calib = Calib.fromJson(j['calib']);
      skill = (j['skill'] as num?)?.toInt() ?? 20;
      movetime = (j['movetime'] as num?)?.toInt() ?? 800;
      delayMs = (j['delay'] as num?)?.toInt() ?? 300;
      drag = j['drag'] == true;
      hintOnly = j['hint'] == true;
    });
  }

  Future<void> _save() => _store.write({
        if (rect != null) 'rect': rect!.toJson(),
        if (calib != null) 'calib': calib!.toJson(),
        'skill': skill,
        'movetime': movetime,
        'delay': delayMs,
        'drag': drag,
        'hint': hintOnly,
      });

  /// Обратный отсчёт: успеть переключиться на окно с доской.
  Future<bool> _countdownRun(String what) async {
    for (var i = 3; i > 0; i--) {
      if (!mounted) return false;
      setState(() {
        _countdown = i;
        status = '$what через $i… Переключись на окно с доской';
      });
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    if (mounted) setState(() => _countdown = 0);
    return mounted;
  }

  // ---------- 1. Выделить доску ----------

  Future<void> _pickRegion() async {
    if (!await _countdownRun('Снимок экрана')) return;
    final (vx, vy, vw, vh) = WinScreen.virtualScreen();
    final shot = WinScreen.capture(vx, vy, vw, vh);
    if (!mounted) return;
    final r = await Navigator.of(context).push<BoardRect>(MaterialPageRoute(builder: (_) => RegionPicker(shot: shot, originX: vx, originY: vy)));
    if (r == null || !mounted) {
      setState(() => status = 'Доска не выделена');
      return;
    }
    setState(() {
      rect = r;
      calib = null;
      status = 'Доска выделена: $r. Теперь поставь начальную позицию и нажми «Запомнить фигуры».';
    });
    await _save();
  }

  Shot _shotOfBoard() => WinScreen.capture(rect!.left, rect!.top, rect!.width, rect!.height);
  BoardRect get _local => BoardRect(0, 0, rect!.width, rect!.height);

  // ---------- 2. Запомнить фигуры ----------

  Future<void> _calibrate() async {
    if (rect == null) return;
    if (!await _countdownRun('Запоминаю фигуры')) return;
    final (c, err) = calibrate(_shotOfBoard(), _local);
    if (!mounted) return;
    if (c == null) {
      setState(() => status = err ?? 'Не получилось');
      return;
    }
    setState(() {
      calib = c;
      _newGame();
      status = 'Запомнил! Ты играешь ${c.flipped ? 'чёрными' : 'белыми'}. Жми «Старт».';
    });
    await _save();
  }

  void _newGame() {
    game = ch.Chess();
    san.clear();
    best = null;
    _pending = null;
    _last = null;
    _unknown = 0;
  }

  // ---------- 3. Игра ----------

  Future<void> _start({bool fresh = true}) async {
    if (rect == null || calib == null) return;
    if (fresh) _newGame();
    if (!await _countdownRun('Старт')) return;
    await Stockfish.instance.start();
    if (!mounted) return;
    setState(() {
      phase = _Phase.running;
      status = myTurn ? 'Мой ход — думаю…' : 'Жду ход соперника…';
    });
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 300), (_) => _tick());
  }

  void _stop([String? why]) {
    _timer?.cancel();
    _timer = null;
    if (!mounted) return;
    setState(() {
      phase = _Phase.stopped;
      thinking = false;
      if (why != null) status = why;
    });
  }

  void _togglePause() {
    if (phase == _Phase.stopped) return;
    setState(() {
      phase = phase == _Phase.running ? _Phase.paused : _Phase.running;
      status = phase == _Phase.paused ? 'Пауза (F8 — продолжить)' : 'Продолжаю';
      _last = null;
      _pending = null;
    });
  }

  void _hotkeys() {
    final f8 = WinScreen.key(0x77), f9 = WinScreen.key(0x78);
    if (f8 && !_f8) _togglePause();
    if (f9 && !_f9) _stop('Остановлено клавишей F9');
    _f8 = f8;
    _f9 = f9;
  }

  void _tick() {
    if (!mounted) return;
    _hotkeys();
    if (phase != _Phase.running || thinking) return;
    final c = calib!;
    final a = analyzeBoard(_shotOfBoard(), _local);
    final seen = observeColors(a, c);
    preview = [for (var r = 0; r < 8; r++) [for (var col = 0; col < 8; col++) pieceOf(a[r][col], c)]];
    // Ждём, пока картинка устоится (анимация хода, перетаскивание).
    if (_last == null || !sameColors(_last!, seen)) {
      _last = seen;
      setState(() {});
      return;
    }
    final m = matchMove(game.fen, seen, pieceAt: (sq) {
      final (r, col) = screenOf(sq, c.flipped);
      return pieceOf(a[r][col], c);
    });
    if (m == null) {
      _unknown++;
      if (_unknown > 10) {
        _stop('Не понимаю, что на доске (может, фигуру тащат или доска сдвинулась). Нажми «Пересинхронизировать» или «Запомнить фигуры» заново.');
      } else {
        setState(() {});
      }
      return;
    }
    _unknown = 0;
    if (m.isNotEmpty) {
      final s = sanOf(game, m) ?? m;
      game.move({'from': m.substring(0, 2), 'to': m.substring(2, 4), if (m.length > 4) 'promotion': m.substring(4, 5)});
      san.add(s);
      _pending = null;
      _retries = 0;
      best = null;
      if (game.game_over) {
        _stop(game.in_checkmate ? 'Мат! Партия окончена.' : 'Партия окончена (ничья).');
        return;
      }
      setState(() => status = myTurn ? 'Мой ход — думаю…' : 'Жду ход соперника…');
    }
    if (!myTurn) return;
    if (_pending != null) {
      // Ход сделан, а на доске его нет — повторяем один раз.
      if (DateTime.now().difference(_pendingAt).inMilliseconds > 3500) {
        if (_retries >= 1) {
          _stop('Ход ${_pending!} не прошёл. Проверь, что окно с доской не закрыто другими окнами, и нажми «Продолжить».');
          return;
        }
        _retries++;
        _play(_pending!);
      }
      return;
    }
    if (hintOnly && best != null) return;
    _think();
  }

  Future<void> _think() async {
    final fen = game.fen;
    setState(() => thinking = true);
    final m = await botMove(fen, BotLevel('экран', 0, skill, movetime, dartDepth: 3));
    if (!mounted) return;
    setState(() => thinking = false);
    if (m == null || game.fen != fen || phase != _Phase.running) return;
    best = sanOf(game, m) ?? m;
    if (hintOnly) {
      setState(() => status = 'Лучший ход: $best — сходи сам');
      return;
    }
    if (delayMs > 0) await Future<void>.delayed(Duration(milliseconds: delayMs));
    if (!mounted || game.fen != fen || phase != _Phase.running) return;
    setState(() => status = 'Хожу: $best');
    _play(m);
  }

  /// Сделать ход мышкой и вернуть курсор на место.
  void _play(String uci) {
    final r = rect!, c = calib!;
    final (fr, fc) = screenOf(uci.substring(0, 2), c.flipped);
    final (tr, tc) = screenOf(uci.substring(2, 4), c.flipped);
    final (x1, y1) = r.center(fr, fc);
    final (x2, y2) = r.center(tr, tc);
    final (ox, oy) = WinScreen.cursor();
    if (drag) {
      WinScreen.moveTo(x1, y1);
      sleep(const Duration(milliseconds: 40));
      WinScreen.down();
      for (var i = 1; i <= 10; i++) {
        WinScreen.moveTo(x1 + (x2 - x1) * i ~/ 10, y1 + (y2 - y1) * i ~/ 10);
        sleep(const Duration(milliseconds: 15));
      }
      WinScreen.up();
    } else {
      WinScreen.moveTo(x1, y1);
      sleep(const Duration(milliseconds: 30));
      WinScreen.down();
      WinScreen.up();
      sleep(const Duration(milliseconds: 90));
      WinScreen.moveTo(x2, y2);
      sleep(const Duration(milliseconds: 30));
      WinScreen.down();
      WinScreen.up();
    }
    if (uci.length > 4) {
      // Превращение: на chess.com и lichess ферзь появляется прямо на клетке превращения.
      sleep(const Duration(milliseconds: 350));
      WinScreen.moveTo(x2, y2);
      WinScreen.down();
      WinScreen.up();
    }
    sleep(const Duration(milliseconds: 30));
    WinScreen.moveTo(ox, oy);
    _pending = uci;
    _pendingAt = DateTime.now();
    _last = null;
  }

  /// Понять позицию заново по силуэтам фигур (если бот запустили не с начала партии).
  Future<void> _resync() async {
    if (rect == null || calib == null) return;
    final mine = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Чей сейчас ход?'),
        content: const Text('Бот посмотрит на доску и поймёт расстановку заново.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Соперника')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Мой')),
        ],
      ),
    );
    if (mine == null) return;
    if (!await _countdownRun('Смотрю на доску')) return;
    final a = analyzeBoard(_shotOfBoard(), _local);
    final fen = fenFromScreen(a, calib!, myTurn: mine);
    if (!fenLooksOk(fen)) {
      setState(() => status = 'Не получилось понять позицию ($fen). Попробуй ещё раз или запомни фигуры заново.');
      return;
    }
    setState(() {
      game = ch.Chess.fromFEN(fen);
      san.clear();
      _pending = null;
      _last = null;
      _unknown = 0;
      status = 'Позиция понята. Продолжаю.';
    });
    await _start(fresh: false);
  }

  // ---------- экран ----------

  Widget _step(int n, String title, String text, Widget action, {bool done = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: WCard(
          borderColor: done ? W.good : null,
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            CircleAvatar(radius: 14, backgroundColor: done ? W.good : W.surface2, child: Text('$n', style: const TextStyle(fontWeight: FontWeight.w800))),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: W.h2),
                Text(text, style: W.small),
              ]),
            ),
            const SizedBox(width: 8),
            action,
          ]),
        ),
      );

  Widget _preview() {
    final p = preview;
    if (p == null) return const SizedBox.shrink();
    return AspectRatio(
      aspectRatio: 1,
      child: GridView.count(
        crossAxisCount: 8,
        physics: const NeverScrollableScrollPhysics(),
        children: [
          for (var r = 0; r < 8; r++)
            for (var c = 0; c < 8; c++)
              Container(
                color: (r + c).isEven ? const Color(0xFFDDE3EA) : const Color(0xFF8CA2AD),
                alignment: Alignment.center,
                child: Text(
                  p[r][c] == '.' ? '' : const {'k': '♚', 'q': '♛', 'r': '♜', 'b': '♝', 'n': '♞', 'p': '♟'}[p[r][c].toLowerCase()]!,
                  style: TextStyle(
                    fontSize: 18,
                    color: p[r][c] == p[r][c].toUpperCase() ? Colors.white : Colors.black,
                    shadows: const [Shadow(blurRadius: 2, color: Colors.black54)],
                  ),
                ),
              ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!WinScreen.supported) {
      return Scaffold(
        appBar: AppBar(title: const Text('Бот для доски на экране')),
        body: const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Работает только в КБЖУ на Windows: бот смотрит на экран компьютера и двигает мышку.', style: W.body, textAlign: TextAlign.center))),
      );
    }
    final running = phase != _Phase.stopped;
    return Scaffold(
      appBar: AppBar(title: const Text('Бот на экране')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text(
          'Выдели доску в браузере или в игре — бот будет следить за ходами, считать ответ Stockfish и сам двигать фигуры мышкой. '
          'Для игры с ботами на сайтах и в своих играх. Окно КБЖУ не должно закрывать доску.',
          style: W.small,
        ),
        const SizedBox(height: 12),
        _step(1, 'Выделить доску', rect == null ? 'Сделаю снимок экрана — обведи на нём доску (ровно 8×8 клеток, без рамки)' : 'Выделено: $rect',
            OutlinedButton(onPressed: running || _countdown > 0 ? null : _pickRegion, child: Text(rect == null ? 'Выделить' : 'Заново')),
            done: rect != null),
        _step(2, 'Запомнить фигуры', calib == null ? 'Поставь на доске начальную позицию (новая партия) и нажми' : 'Готово: ты играешь ${calib!.flipped ? 'чёрными' : 'белыми'}',
            OutlinedButton(onPressed: rect == null || running || _countdown > 0 ? null : _calibrate, child: Text(calib == null ? 'Запомнить' : 'Заново')),
            done: calib != null),
        _step(
          3,
          'Играть',
          'F8 — пауза, F9 — стоп (работают в любом окне)',
          running
              ? FilledButton.tonal(onPressed: _togglePause, child: Text(phase == _Phase.paused ? 'Дальше' : 'Пауза'))
              : FilledButton(onPressed: calib == null || _countdown > 0 ? null : () => _start(), child: const Text('Старт')),
        ),
        if (running)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: OutlinedButton.icon(onPressed: () => _stop('Остановлено'), icon: const Icon(Icons.stop), label: const Text('Стоп')),
          ),
        if (status.isNotEmpty)
          WCard(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              if (thinking || _countdown > 0) const Padding(padding: EdgeInsets.only(right: 10), child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))),
              Expanded(child: Text(status, style: W.body)),
            ]),
          ),
        if (san.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              [for (var i = 0; i < san.length; i += 2) '${i ~/ 2 + 1}. ${san[i]}${i + 1 < san.length ? ' ${san[i + 1]}' : ''}'].join('  '),
              style: W.small,
            ),
          ),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 6, children: [
          OutlinedButton.icon(
            onPressed: calib == null || _countdown > 0 ? null : _resync,
            icon: const Icon(Icons.sync, size: 18),
            label: const Text('Пересинхронизировать'),
          ),
          if (!running && calib != null && san.isNotEmpty)
            OutlinedButton.icon(onPressed: () => _start(fresh: false), icon: const Icon(Icons.play_arrow, size: 18), label: const Text('Продолжить')),
        ]),
        const SizedBox(height: 14),
        const Text('Настройки', style: W.h2),
        Row(children: [
          const SizedBox(width: 120, child: Text('Сила Stockfish', style: W.body)),
          Expanded(
            child: Slider(
              value: skill.toDouble(),
              min: 0,
              max: 20,
              divisions: 20,
              label: '$skill',
              onChanged: (v) => setState(() => skill = v.round()),
              onChangeEnd: (_) => _save(),
            ),
          ),
          SizedBox(width: 40, child: Text('$skill/20', style: W.small)),
        ]),
        Row(children: [
          const SizedBox(width: 120, child: Text('Думать', style: W.body)),
          Expanded(
            child: Slider(
              value: movetime.toDouble(),
              min: 100,
              max: 5000,
              divisions: 49,
              label: '${(movetime / 1000).toStringAsFixed(1)} с',
              onChanged: (v) => setState(() => movetime = v.round()),
              onChangeEnd: (_) => _save(),
            ),
          ),
          SizedBox(width: 40, child: Text('${(movetime / 1000).toStringAsFixed(1)} с', style: W.small)),
        ]),
        Row(children: [
          const SizedBox(width: 120, child: Text('Пауза перед ходом', style: W.body)),
          Expanded(
            child: Slider(
              value: delayMs.toDouble(),
              min: 0,
              max: 5000,
              divisions: 50,
              label: '${(delayMs / 1000).toStringAsFixed(1)} с',
              onChanged: (v) => setState(() => delayMs = v.round()),
              onChangeEnd: (_) => _save(),
            ),
          ),
          SizedBox(width: 40, child: Text('${(delayMs / 1000).toStringAsFixed(1)} с', style: W.small)),
        ]),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Перетаскивать фигуру'),
          subtitle: const Text('Выключено — два клика: по фигуре и по клетке (работает почти везде)', style: W.small),
          value: drag,
          onChanged: (v) {
            setState(() => drag = v);
            _save();
          },
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Только подсказка'),
          subtitle: const Text('Бот пишет лучший ход здесь, а ходишь ты сам', style: W.small),
          value: hintOnly,
          onChanged: (v) {
            setState(() => hintOnly = v);
            _save();
          },
        ),
        if (preview != null) ...[
          const SizedBox(height: 10),
          const Text('Что видит бот', style: W.h2),
          const SizedBox(height: 6),
          Center(child: SizedBox(width: 240, child: _preview())),
        ],
      ]),
    );
  }
}

/// Снимок экрана: обведи доску пальцем/мышкой.
class RegionPicker extends StatefulWidget {
  const RegionPicker({super.key, required this.shot, required this.originX, required this.originY});
  final Shot shot;
  final int originX, originY;

  @override
  State<RegionPicker> createState() => _RegionPickerState();
}

class _RegionPickerState extends State<RegionPicker> {
  ui.Image? image;
  Offset? a, b; // в пикселях снимка

  @override
  void initState() {
    super.initState();
    // У снимка Windows прозрачность = 0 — делаем картинку непрозрачной.
    final px = Uint8List.fromList(widget.shot.bgra);
    for (var i = 3; i < px.length; i += 4) {
      px[i] = 255;
    }
    ui.decodeImageFromPixels(px, widget.shot.width, widget.shot.height, ui.PixelFormat.bgra8888, (img) {
      if (mounted) setState(() => image = img);
    });
  }

  Rect? get _rect => a == null || b == null ? null : Rect.fromPoints(a!, b!);

  @override
  Widget build(BuildContext context) {
    final img = image;
    final r = _rect;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Обведи доску'),
        actions: [
          TextButton(
            onPressed: r == null || r.width < 64 || r.height < 64
                ? null
                : () => Navigator.pop(
                      context,
                      BoardRect(widget.originX + r.left.round(), widget.originY + r.top.round(), r.width.round(), r.height.round()),
                    ),
            child: const Text('Готово'),
          ),
        ],
      ),
      body: img == null
          ? const Center(child: CircularProgressIndicator())
          : Column(children: [
              const Padding(
                padding: EdgeInsets.all(8),
                child: Text('Зажми и протяни от одного угла доски до противоположного. Только клетки, без рамки и букв по краю.', style: W.small),
              ),
              Expanded(
                child: LayoutBuilder(builder: (context, box) {
                  final scale = [box.maxWidth / img.width, box.maxHeight / img.height].reduce((x, y) => x < y ? x : y);
                  final w = img.width * scale, h = img.height * scale;
                  Offset toImg(Offset p) => Offset((p.dx / scale).clamp(0, img.width.toDouble()), (p.dy / scale).clamp(0, img.height.toDouble()));
                  return Center(
                    child: SizedBox(
                      width: w,
                      height: h,
                      child: GestureDetector(
                        onPanStart: (d) => setState(() {
                          a = toImg(d.localPosition);
                          b = a;
                        }),
                        onPanUpdate: (d) => setState(() => b = toImg(d.localPosition)),
                        child: CustomPaint(painter: _PickPainter(img, r, scale)),
                      ),
                    ),
                  );
                }),
              ),
            ]),
    );
  }
}

class _PickPainter extends CustomPainter {
  _PickPainter(this.img, this.rect, this.scale);
  final ui.Image img;
  final Rect? rect;
  final double scale;

  @override
  void paint(Canvas canvas, Size size) {
    paintImage(canvas: canvas, rect: Offset.zero & size, image: img, filterQuality: FilterQuality.medium);
    final r = rect;
    if (r == null) return;
    final s = Rect.fromLTRB(r.left * scale, r.top * scale, r.right * scale, r.bottom * scale);
    canvas.drawRect(s, Paint()..color = const Color(0x332ECC71));
    final line = Paint()
      ..color = const Color(0xFF2ECC71)
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    canvas.drawRect(s, line);
    final thin = Paint()
      ..color = const Color(0xAA2ECC71)
      ..strokeWidth = 1;
    for (var i = 1; i < 8; i++) {
      canvas.drawLine(Offset(s.left + s.width * i / 8, s.top), Offset(s.left + s.width * i / 8, s.bottom), thin);
      canvas.drawLine(Offset(s.left, s.top + s.height * i / 8), Offset(s.right, s.top + s.height * i / 8), thin);
    }
  }

  @override
  bool shouldRepaint(covariant _PickPainter old) => old.rect != rect || old.img != img;
}
