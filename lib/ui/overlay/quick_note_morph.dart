import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../app_surface.dart';

class QuickNoteReturnAreaPainter extends CustomPainter {
  final Animation<double> progress;
  final ColorScheme colors;
  static const _radius = 16.0;
  final _fill = Paint();
  final _stroke = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1;
  Size? _size;
  Path? _dashes;

  QuickNoteReturnAreaPainter({required this.progress, required this.colors})
    : super(repaint: progress);

  @override
  void paint(Canvas canvas, Size size) {
    final opacity = const Interval(0, 0.7).transform(progress.value);
    if (opacity == 0) return;
    if (_size != size) {
      _size = size;
      _dashes = DashedBorderPainter.outline(size, _radius);
    }
    _fill.color = colors.surface.withValues(alpha: 0.52 * opacity);
    _stroke.color = colors.onSurface.withValues(alpha: 0.70 * opacity);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Offset.zero & size,
        const Radius.circular(_radius),
      ),
      _fill,
    );
    canvas.drawPath(_dashes!, _stroke);
  }

  @override
  bool shouldRepaint(covariant QuickNoteReturnAreaPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.colors != colors;
}

/// Paints the short transition above the return area. The actual panel and
/// follow-finger square keep handling their own layout and input.
class QuickNoteMorphPainter extends CustomPainter {
  final Animation<double> progress;
  final ValueListenable<Offset> position;
  final Rect bounds;
  final Color surface;
  final bool returning;

  QuickNoteMorphPainter({
    required this.progress,
    required this.position,
    required this.bounds,
    required this.surface,
    required this.returning,
  }) : super(repaint: Listenable.merge([progress, position]));

  final Paint _fill = Paint();
  final Path _connection = Path();
  final Paint _ink = Paint()
    ..strokeWidth = 2
    ..strokeCap = StrokeCap.round;

  @override
  void paint(Canvas canvas, Size size) {
    const halfBox = 26.0;
    final t = progress.value;
    final insetX = math.min(halfBox, size.width / 2);
    final insetY = math.min(halfBox, size.height / 2);
    final center = Offset(
      position.value.dx.clamp(insetX, size.width - insetX),
      position.value.dy.clamp(insetY, size.height - insetY),
    );
    final box = Rect.fromCircle(center: center, radius: halfBox);
    final lead = Curves.easeOutCubic.transform(t);
    final trail = Curves.easeInOutCubic.transform(t);
    // The edge facing the finger moves first, stretching the shape before the
    // far edge catches up. The same outline plays backwards on return.
    final towardLeft = center.dx < bounds.center.dx;
    final towardTop = center.dy < bounds.center.dy;
    final leading = Rect.lerp(bounds, box, lead)!;
    final trailing = Rect.lerp(bounds, box, trail)!;
    final outline = Rect.fromLTRB(
      towardLeft ? leading.left : trailing.left,
      towardTop ? leading.top : trailing.top,
      towardLeft ? trailing.right : leading.right,
      towardTop ? trailing.bottom : leading.bottom,
    );
    final roundness = 16 + 14 * math.sin(math.pi * t);
    final alpha = returning ? (t * 3).clamp(0.0, 1.0) : 1 - lead;
    final color = Color.lerp(surface, Colors.white, trail)!;
    final delta = center - outline.center;
    final distance = delta.distance;
    if (distance > 1 && t > 0 && t < 1 && !outline.deflate(18).contains(center)) {
      // A tapered connection keeps the silhouette attached to the square as
      // the wider end peels away from the panel.
      final normal = Offset(-delta.dy, delta.dx) / distance;
      final base = normal * math.min(outline.shortestSide * 0.36, 44);
      final tip = normal * 14;
      final shoulder = outline.center + delta * 0.58;
      final start = outline.center - base;
      final end = outline.center + base;
      final near = center - tip;
      final far = center + tip;
      _connection
        ..reset()
        ..moveTo(start.dx, start.dy)
        ..cubicTo(
          shoulder.dx - base.dx,
          shoulder.dy - base.dy,
          shoulder.dx - tip.dx,
          shoulder.dy - tip.dy,
          near.dx,
          near.dy,
        )
        ..lineTo(far.dx, far.dy)
        ..cubicTo(
          shoulder.dx + tip.dx,
          shoulder.dy + tip.dy,
          shoulder.dx + base.dx,
          shoulder.dy + base.dy,
          end.dx,
          end.dy,
        )
        ..close();
      _fill.color = color.withValues(alpha: alpha * 0.72);
      canvas.drawPath(_connection, _fill);
    }
    _fill.color = color.withValues(alpha: alpha);
    canvas.drawRRect(
      RRect.fromRectAndRadius(outline, Radius.circular(roundness)),
      _fill,
    );
    if (returning && t > 0.6) {
      final plus = outline.center;
      const arm = Offset(8, 0);
      const stem = Offset(0, 8);
      _ink.color = Colors.black.withValues(alpha: 0.54 * (t - 0.6) / 0.4);
      canvas.drawLine(plus - arm, plus + arm, _ink);
      canvas.drawLine(plus - stem, plus + stem, _ink);
    }
  }

  @override
  bool shouldRepaint(covariant QuickNoteMorphPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.position != position ||
      oldDelegate.bounds != bounds ||
      oldDelegate.surface != surface ||
      oldDelegate.returning != returning;
}
