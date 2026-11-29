import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../chess/board.dart' show BoardColors;
import '../common/ui.dart';
import '../common/wav.dart';
import 'rules.dart';

/// Цвета армий (и серый для выбывших).
const armyColors = [Color(0xFFE5484D), Color(0xFF3E7BFA), Color(0xFFF2C230), Color(0xFF30A46C), Color(0xFF8E8E93)];
const armyEmoji = ['🔴', '🔵', '🟡', '🟢'];

// ---------------- Вид доски: темы, фигуры, звук, анимация ----------------

class BoardTheme4 {
  const BoardTheme4(this.name, this.light, this.dark);
  final String name;
  final Color light, dark;
}

const boardThemes4 = [
  BoardTheme4('Лёд', BoardColors.light, BoardColors.dark),
  BoardTheme4('Дерево', Color(0xFFF0D9B5), Color(0xFFB58863)),
  BoardTheme4('Зелень', Color(0xFFEEEED2), Color(0xFF769656)),
  BoardTheme4('Мрамор', Color(0xFFDEE3E6), Color(0xFF8CA2AD)),
  BoardTheme4('Ночь', Color(0xFF4A5A78), Color(0xFF2B3750)),
  BoardTheme4('Сакура', Color(0xFFF6E1E6), Color(0xFFD38FA0)),
];

const pieceStyles4 = ['Классика', 'Значки', 'Тёмные'];

/// Настройки вида (хранятся в chess4.json, загружаются при открытии раздела).
class Look4 {
  static int board = 0;
  static int pieces = 0;
  static bool sound = true;
  static bool anim = true;
  static bool _loaded = false;
  static final _store = JsonStore('chess4_look.json');

  /// Меняется — доски перерисовываются.
  static final changes = ValueNotifier<int>(0);

  static BoardTheme4 get theme => boardThemes4[board.clamp(0, boardThemes4.length - 1)];

  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    final j = await _store.read();
    board = (j['board'] as num?)?.toInt() ?? 0;
    pieces = (j['pieces'] as num?)?.toInt() ?? 0;
    sound = j['sound'] != false;
    anim = j['anim'] != false;
    changes.value++;
  }

  static Future<void> save() async {
    changes.value++;
    await _store.write({'board': board, 'pieces': pieces, 'sound': sound, 'anim': anim});
  }
}

/// Звуки ходов (генерируются в коде, без файлов).
class Sound4 {
  static final _players = <String, AudioPlayer>{};
  static final _paths = <String, String>{};

  static Uint8List _knock(double hz, int ms, {double noise = 0.6, double vol = 0.7, int hits = 1}) {
    const rate = 22050;
    final n = rate * ms ~/ 1000;
    final pcm = Int16List(n);
    final rnd = Random(7);
    final gap = n ~/ (hits + 1);
    for (var h = 0; h < hits; h++) {
      final start = h * gap;
      for (var k = 0; start + k < n; k++) {
        final env = exp(-k / (rate * 0.012));
        final v = (sin(2 * pi * hz * k / rate) * (1 - noise) + (rnd.nextDouble() * 2 - 1) * noise) * env * vol;
        final i = start + k;
        pcm[i] = (pcm[i] + v * 32767).round().clamp(-32768, 32767);
      }
    }
    return pcmToWav(pcm, rate);
  }

  static Future<String> _path(String name) async {
    final have = _paths[name];
    if (have != null) return have;
    final path = await tempSound('winter_chess4_$name.wav', () {
      return switch (name) {
        'move' => _knock(520, 110),
        'capture' => _knock(300, 170, noise: 0.75, vol: 0.85, hits: 2),
        'check' => chimeWav([988, 1319], noteMs: 110),
        'place' => _knock(700, 90, noise: 0.4),
        _ => chimeWav([784, 988, 1175]),
      };
    });
    return _paths[name] = path;
  }

  static Future<void> play(String name) async {
    if (!Look4.sound) return;
    try {
      final path = await _path(name);
      final p = _players.putIfAbsent(name, () => AudioPlayer()..setPlayerMode(PlayerMode.lowLatency));
      await p.stop();
      await p.play(DeviceFileSource(path), volume: 0.8);
    } catch (_) {}
  }

  /// Звук хода [m] в позиции [before] (до хода): взятие, шах, обычный.
  static void forMove(Pos before, int m) {
    if (isDrop(m)) return;
    final capture = !isPlace(m) && before.type[mTo(m)] != empty;
    final after = before.copy();
    after.make(m);
    var check = false;
    for (var p = 0; p < 4; p++) {
      if (!after.out[p] && after.inCheck(p)) check = true;
    }
    play(check ? 'check' : (capture ? 'capture' : (isPlace(m) ? 'place' : 'move')));
  }

  static void end() => play('end');
}

/// Стрелка хода на доске.
class Arrow4 {
  const Arrow4(this.from, this.to, this.color);
  final int from, to;
  final Color color;
}

/// Перевод клетки доски в клетку экрана (снизу — игрок [bottom]).
(int, int) toScreen(int s, int bottom) {
  final r = rowOf(s), c = colOf(s);
  return switch (bottom) {
    1 => (c, 13 - r),
    2 => (13 - r, 13 - c),
    3 => (13 - c, r),
    _ => (r, c),
  };
}

int fromScreen(int dr, int dc, int bottom) => switch (bottom) {
      1 => sqOf(13 - dc, dr),
      2 => sqOf(13 - dr, 13 - dc),
      3 => sqOf(dc, 13 - dr),
      _ => sqOf(dr, dc),
    };

const _letters = ['', 'P', 'N', 'B', 'R', 'Q', 'K', 'Q'];

/// Фигура нужного цвета. Стиль — из настроек вида.
class Piece4 extends StatelessWidget {
  const Piece4(this.type, this.owner, {super.key, this.style});
  final int type, owner;
  final int? style;

  @override
  Widget build(BuildContext context) {
    final st = style ?? Look4.pieces;
    final color = armyColors[owner.clamp(0, 4)];
    Widget img;
    switch (st) {
      case 1:
        // Цветной кружок с белой фигурой.
        img = Container(
          decoration: BoxDecoration(color: color, shape: BoxShape.circle, border: Border.all(color: Colors.black26, width: 1)),
          padding: const EdgeInsets.all(3),
          child: SvgPicture.asset(
            'assets/plugins/chess/pieces/b${_letters[type]}.svg',
            fit: BoxFit.contain,
            colorFilter: const ColorFilter.mode(Colors.white, BlendMode.srcIn),
          ),
        );
      case 2:
        img = ColorFiltered(
          colorFilter: ColorFilter.mode(color, BlendMode.modulate),
          child: SvgPicture.asset('assets/plugins/chess/pieces/b${_letters[type]}.svg', fit: BoxFit.contain),
        );
      default:
        img = ColorFiltered(
          colorFilter: ColorFilter.mode(color, BlendMode.modulate),
          child: SvgPicture.asset('assets/plugins/chess/pieces/w${_letters[type]}.svg', fit: BoxFit.contain),
        );
    }
    if (type != queen1) return img;
    // «Однобалльный» ферзь — с маленькой единичкой.
    return Stack(children: [
      Positioned.fill(child: img),
      const Positioned(
        right: 0,
        bottom: 0,
        child: Text('1', style: TextStyle(fontSize: 9, fontWeight: FontWeight.w900, color: Colors.white, shadows: [Shadow(blurRadius: 2)])),
      ),
    ]);
  }
}

class Board4 extends StatefulWidget {
  const Board4({
    super.key,
    required this.pos,
    required this.onTap,
    this.bottom = red,
    this.selected,
    this.targets = const {},
    this.lastFrom,
    this.lastTo,
    this.arrows = const [],
    this.onLongPress,
    this.danger = const {},
  });

  final Pos pos;
  final int bottom;
  final int? selected;
  final Set<int> targets;
  final int? lastFrom, lastTo;
  final List<Arrow4> arrows;

  /// Фигуры под ударом (красная рамка).
  final Set<int> danger;
  final void Function(int square) onTap;
  final void Function(int square)? onLongPress;

  @override
  State<Board4> createState() => _Board4State();
}

class _Board4State extends State<Board4> with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(vsync: this, duration: const Duration(milliseconds: 190), value: 1);

  @override
  void initState() {
    super.initState();
    Look4.changes.addListener(_look);
  }

  void _look() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(Board4 old) {
    super.didUpdateWidget(old);
    final moved = widget.lastTo != null && (widget.lastTo != old.lastTo || widget.lastFrom != old.lastFrom);
    if (moved && Look4.anim) _anim.forward(from: 0);
  }

  @override
  void dispose() {
    Look4.changes.removeListener(_look);
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final pos = w.pos;
    final bottom = w.bottom;
    return LayoutBuilder(builder: (context, box) {
      final size = min(box.maxWidth, box.maxHeight.isFinite ? box.maxHeight : box.maxWidth);
      final cell = size / boardN;
      final checked = <int>{
        for (var p = 0; p < 4; p++)
          if (!pos.out[p] && pos.kingSq[p] >= 0 && pos.inCheck(p)) pos.kingSq[p],
      };
      int? hit(Offset o) {
        final dc = (o.dx / cell).floor(), drTop = (o.dy / cell).floor();
        final dr = 13 - drTop;
        if (dr < 0 || dr > 13 || dc < 0 || dc > 13) return null;
        final s = fromScreen(dr, dc, bottom);
        return isValidSquare(s) ? s : null;
      }

      Offset at(int s) {
        final (dr, dc) = toScreen(s, bottom);
        return Offset(dc * cell, (13 - dr) * cell);
      }

      final from = w.lastFrom, to = w.lastTo;
      final slide = from != null && to != null && isValidSquare(from) && isValidSquare(to);
      final pieces = <Widget>[];
      Widget? moving;
      for (var s = 0; s < squares; s++) {
        final t = pos.type[s];
        if (t == empty) continue;
        final piece = Padding(padding: EdgeInsets.all(cell * 0.04), child: Piece4(t, pos.owner[s]));
        if (s == to) {
          moving = AnimatedBuilder(
            animation: _anim,
            builder: (_, child) {
              final k = Curves.easeOutCubic.transform(_anim.value);
              final o = slide ? Offset.lerp(at(from), at(s), k)! : at(s);
              final scale = slide ? 1.0 : 0.6 + 0.4 * k;
              return Positioned(
                left: o.dx,
                top: o.dy,
                width: cell,
                height: cell,
                child: Transform.scale(scale: scale, child: child),
              );
            },
            child: piece,
          );
          continue;
        }
        final o = at(s);
        pieces.add(Positioned(left: o.dx, top: o.dy, width: cell, height: cell, child: piece));
      }
      return Semantics(
        container: true,
        label: 'Доска на четверых',
        child: SizedBox(
          width: size,
          height: size,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) {
              final s = hit(d.localPosition);
              if (s != null) w.onTap(s);
            },
            onLongPressStart: w.onLongPress == null
                ? null
                : (d) {
                    final s = hit(d.localPosition);
                    if (s != null) w.onLongPress!(s);
                  },
            child: Stack(children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _SquaresPainter(
                    theme: Look4.theme,
                    bottom: bottom,
                    selected: w.selected,
                    targets: w.targets,
                    lastFrom: w.lastFrom,
                    lastTo: w.lastTo,
                    checked: checked,
                    danger: w.danger,
                    occupied: {for (final s in w.targets) if (pos.type[s] != empty) s},
                  ),
                ),
              ),
              ...pieces,
              if (moving != null) moving,
              Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _ArrowsPainter(w.arrows, bottom)))),
            ]),
          ),
        ),
      );
    });
  }
}

/// Запас фигур Crazyhouse у игрока: нажми фигуру, потом клетку.
class Reserve4 extends StatelessWidget {
  const Reserve4({super.key, required this.pos, required this.player, this.selected, this.onPick, this.label});
  final Pos pos;
  final int player;
  final int? selected;
  final void Function(int type)? onPick;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final items = [for (var t = queen; t >= pawn; t--) if (pos.inReserve(player, t) > 0) t];
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Container(width: 10, height: 10, decoration: BoxDecoration(color: armyColors[player], shape: BoxShape.circle)),
      const SizedBox(width: 6),
      if (label != null) Text(label!, style: W.small),
      if (items.isEmpty) const Text('запас пуст', style: W.small),
      for (final t in items)
        Padding(
          padding: const EdgeInsets.only(left: 4),
          child: InkWell(
            onTap: onPick == null ? null : () => onPick!(t),
            borderRadius: BorderRadius.circular(8),
            child: Container(
              width: 38,
              height: 38,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(
                color: selected == t ? W.accent.withValues(alpha: 0.3) : W.surface2,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: selected == t ? W.accent : W.border),
              ),
              child: Stack(children: [
                Positioned.fill(child: Piece4(t, player)),
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: Text('${pos.inReserve(player, t)}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900, color: Colors.white, shadows: [Shadow(blurRadius: 2)])),
                ),
              ]),
            ),
          ),
        ),
    ]);
  }
}

class _SquaresPainter extends CustomPainter {
  _SquaresPainter({
    required this.theme,
    required this.bottom,
    this.selected,
    required this.targets,
    this.lastFrom,
    this.lastTo,
    required this.checked,
    required this.occupied,
    this.danger = const {},
  });
  final BoardTheme4 theme;
  final int bottom;
  final int? selected, lastFrom, lastTo;
  final Set<int> targets, checked, occupied, danger;

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / boardN;
    final light = Paint()..color = theme.light;
    final dark = Paint()..color = theme.dark;
    for (var s = 0; s < squares; s++) {
      if (!isValidSquare(s)) continue;
      final (dr, dc) = toScreen(s, bottom);
      final rect = Rect.fromLTWH(dc * cell, (13 - dr) * cell, cell, cell);
      canvas.drawRect(rect, (rowOf(s) + colOf(s)) % 2 == 0 ? dark : light);
      if (s == lastFrom || s == lastTo) canvas.drawRect(rect, Paint()..color = BoardColors.lastMove);
      if (s == selected) canvas.drawRect(rect, Paint()..color = BoardColors.selected);
      if (checked.contains(s)) {
        canvas.drawRect(
          rect,
          Paint()..shader = RadialGradient(colors: [BoardColors.check, BoardColors.check.withValues(alpha: 0)]).createShader(rect),
        );
      }
      if (danger.contains(s)) {
        canvas.drawRect(
          rect.deflate(cell * 0.04),
          Paint()
            ..color = const Color(0xCCFF3B30)
            ..style = PaintingStyle.stroke
            ..strokeWidth = cell * 0.07,
        );
      }
      if (targets.contains(s)) {
        final c = rect.center;
        if (occupied.contains(s)) {
          canvas.drawCircle(
            c,
            cell * 0.44,
            Paint()
              ..color = const Color(0x88203040)
              ..style = PaintingStyle.stroke
              ..strokeWidth = cell * 0.08,
          );
        } else {
          canvas.drawCircle(c, cell * 0.15, Paint()..color = const Color(0x66203040));
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SquaresPainter old) => true;
}

class _ArrowsPainter extends CustomPainter {
  _ArrowsPainter(this.arrows, this.bottom);
  final List<Arrow4> arrows;
  final int bottom;

  Offset _center(int s, double cell) {
    final (dr, dc) = toScreen(s, bottom);
    return Offset((dc + 0.5) * cell, (13 - dr + 0.5) * cell);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / boardN;
    for (final a in arrows) {
      if (!isValidSquare(a.to)) continue;
      final p2 = _center(a.to, cell);
      if (!isValidSquare(a.from)) {
        // Выставление фигуры (Crazyhouse) — кольцо на клетке.
        canvas.drawCircle(
          p2,
          cell * 0.42,
          Paint()
            ..color = a.color.withValues(alpha: 0.9)
            ..style = PaintingStyle.stroke
            ..strokeWidth = cell * 0.14,
        );
        continue;
      }
      final p1 = _center(a.from, cell);
      final d = p2 - p1;
      final len = d.distance;
      if (len < 1) continue;
      final u = d / len;
      final head = cell * 0.55;
      final end = p2 - u * head * 0.6;
      final paint = Paint()
        ..color = a.color.withValues(alpha: 0.85)
        ..strokeWidth = cell * 0.2
        ..strokeCap = StrokeCap.round;
      canvas.drawLine(p1, end, paint);
      final n = Offset(-u.dy, u.dx);
      final path = Path()
        ..moveTo(p2.dx, p2.dy)
        ..lineTo((p2 - u * head + n * head * 0.55).dx, (p2 - u * head + n * head * 0.55).dy)
        ..lineTo((p2 - u * head - n * head * 0.55).dx, (p2 - u * head - n * head * 0.55).dy)
        ..close();
      canvas.drawPath(path, Paint()..color = a.color.withValues(alpha: 0.9));
    }
  }

  @override
  bool shouldRepaint(covariant _ArrowsPainter old) => true;
}

/// Экран «Вид доски»: тема, фигуры, звук, анимация.
class Look4Screen extends StatefulWidget {
  const Look4Screen({super.key});

  @override
  State<Look4Screen> createState() => _Look4ScreenState();
}

class _Look4ScreenState extends State<Look4Screen> {
  final preview = Pos.start(Mode4.ffa);

  @override
  void initState() {
    super.initState();
    Look4.load().then((_) {
      if (mounted) setState(() {});
    });
  }

  void _set(VoidCallback f) {
    setState(f);
    unawaited(Look4.save());
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Вид доски')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          SizedBox(height: 260, child: Center(child: Board4(pos: preview, onTap: (_) {}))),
          const SizedBox(height: 14),
          const Text('Доска', style: W.h2),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final (i, t) in boardThemes4.indexed)
              ChoiceChip(
                avatar: Container(
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(gradient: LinearGradient(colors: [t.light, t.light, t.dark, t.dark], stops: const [0, .5, .5, 1])),
                ),
                label: Text(t.name),
                selected: Look4.board == i,
                onSelected: (_) => _set(() => Look4.board = i),
              ),
          ]),
          const SizedBox(height: 14),
          const Text('Фигуры', style: W.h2),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final (i, n) in pieceStyles4.indexed)
              ChoiceChip(
                avatar: SizedBox(width: 22, height: 22, child: Piece4(knight, 1, style: i)),
                label: Text(n),
                selected: Look4.pieces == i,
                onSelected: (_) => _set(() => Look4.pieces = i),
              ),
          ]),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Звуки ходов'),
            value: Look4.sound,
            onChanged: (v) {
              _set(() => Look4.sound = v);
              if (v) Sound4.play('move');
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Плавные ходы'),
            value: Look4.anim,
            onChanged: (v) => _set(() => Look4.anim = v),
          ),
        ]),
      );
}
