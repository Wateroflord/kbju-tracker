import 'dart:math';

import 'package:flutter/material.dart';

import '../chess/board.dart' show BoardColors, PieceImage;
import 'rules.dart';

/// Цвета армий (и серый для выбывших).
const armyColors = [Color(0xFFE5484D), Color(0xFF3E7BFA), Color(0xFFF2C230), Color(0xFF30A46C), Color(0xFF8E8E93)];
const armyEmoji = ['🔴', '🔵', '🟡', '🟢'];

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

/// Фигура нужного цвета (белые фигуры cburnett, перекрашенные).
class Piece4 extends StatelessWidget {
  const Piece4(this.type, this.owner, {super.key});
  final int type, owner;

  @override
  Widget build(BuildContext context) {
    final img = ColorFiltered(
      colorFilter: ColorFilter.mode(armyColors[owner], BlendMode.modulate),
      child: PieceImage('w', _letters[type]),
    );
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

class Board4 extends StatelessWidget {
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
  Widget build(BuildContext context) {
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

      final pieces = <Widget>[];
      for (var s = 0; s < squares; s++) {
        final t = pos.type[s];
        if (t == empty) continue;
        final (dr, dc) = toScreen(s, bottom);
        pieces.add(Positioned(
          left: dc * cell,
          top: (13 - dr) * cell,
          width: cell,
          height: cell,
          child: Padding(padding: EdgeInsets.all(cell * 0.04), child: Piece4(t, pos.owner[s])),
        ));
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
            if (s != null) onTap(s);
          },
          onLongPressStart: onLongPress == null
              ? null
              : (d) {
                  final s = hit(d.localPosition);
                  if (s != null) onLongPress!(s);
                },
          child: Stack(children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _SquaresPainter(
                  bottom: bottom,
                  selected: selected,
                  targets: targets,
                  lastFrom: lastFrom,
                  lastTo: lastTo,
                  checked: checked,
                  danger: danger,
                  occupied: {for (final s in targets) if (pos.type[s] != empty) s},
                ),
              ),
            ),
            ...pieces,
            Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _ArrowsPainter(arrows, bottom)))),
          ]),
        ),
        ),
      );
    });
  }
}

class _SquaresPainter extends CustomPainter {
  _SquaresPainter({required this.bottom, this.selected, required this.targets, this.lastFrom, this.lastTo, required this.checked, required this.occupied, this.danger = const {}});
  final int bottom;
  final int? selected, lastFrom, lastTo;
  final Set<int> targets, checked, occupied, danger;

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / boardN;
    final light = Paint()..color = BoardColors.light;
    final dark = Paint()..color = BoardColors.dark;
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
          Paint()
            ..shader = RadialGradient(colors: [BoardColors.check, BoardColors.check.withValues(alpha: 0)]).createShader(rect),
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
      final p1 = _center(a.from, cell), p2 = _center(a.to, cell);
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
