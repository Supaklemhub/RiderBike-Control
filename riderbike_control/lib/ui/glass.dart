// RiderBike Control — thème « verre » : fond dégradé chaud, cartes translucides floutées.
// Licence GPL v3.

import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';

class Glass {
  static const bg = Color(0xFF0B0B0E);
  static const warm1 = Color(0xFF6B2E22); // brique
  static const warm2 = Color(0xFF3A2A33); // prune
  static const accent = Color(0xFFFF8A4C); // orange
  static const accent2 = Color(0xFFFFD2B8); // pêche
  static const text2 = Color(0xB3FFFFFF);
  static const text3 = Color(0x73FFFFFF);
}

/// Fond de l'écran : halo chaud en haut, noir en bas.
class GlassBackground extends StatelessWidget {
  const GlassBackground({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF4A2620), Color(0xFF231A1F), Glass.bg, Glass.bg],
            stops: [0, 0.28, 0.6, 1],
          ),
        ),
        child: child,
      );
}

/// Carte translucide (flou de l'arrière-plan, liseré clair).
class GlassCard extends StatelessWidget {
  const GlassCard({super.key, required this.child, this.padding = const EdgeInsets.all(12), this.radius = 24, this.warm = false});
  final Widget child;
  final EdgeInsets padding;
  final double radius;
  /// Carte principale : dégradé chaud plus marqué.
  final bool warm;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              border: Border.all(color: Colors.white.withValues(alpha: 0.09)),
              gradient: warm
                  ? const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [Color(0xCC7A3A2C), Color(0xB3463240), Color(0x99262A33)],
                    )
                  : LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.white.withValues(alpha: 0.075), Colors.white.withValues(alpha: 0.035)],
                    ),
            ),
            child: child,
          ),
        ),
      );
}

/// Bouton rond translucide (en-tête).
class GlassIconButton extends StatelessWidget {
  const GlassIconButton({super.key, required this.icon, required this.onTap, this.color, this.badge = false, this.tooltip});
  final IconData icon;
  final VoidCallback onTap;
  final Color? color;
  final bool badge;
  final String? tooltip;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip ?? '',
        child: InkResponse(
          onTap: onTap,
          radius: 24,
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: 0.08),
              border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
            ),
            child: Badge(isLabelVisible: badge, smallSize: 8, child: Icon(icon, size: 20, color: color ?? Colors.white)),
          ),
        ),
      );
}

/// Pastille d'état (Click, RiderBike, MyWhoosh).
class GlassChip extends StatelessWidget {
  const GlassChip({super.key, required this.label, required this.dot});
  final String label;
  final Color dot;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(right: 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          color: Colors.white.withValues(alpha: 0.06),
          border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Container(width: 7, height: 7, decoration: BoxDecoration(shape: BoxShape.circle, color: dot)),
          const SizedBox(width: 6),
          Text(label, style: const TextStyle(fontSize: 12.5)),
        ]),
      );
}

/// Anneau de progression (dégradé orange → pêche), à la manière d'un score.
class RingPainter extends CustomPainter {
  RingPainter(this.fraction);
  final double fraction;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = math.min(size.width, size.height) / 2 - 5;
    final rect = Rect.fromCircle(center: c, radius: r);
    canvas.drawCircle(c, r, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..color = Colors.white.withValues(alpha: 0.12));
    canvas.drawCircle(c, r - 9, Paint()..color = Colors.white.withValues(alpha: 0.04));
    final f = fraction.clamp(0.0, 1.0);
    if (f <= 0) return;
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round
      ..shader = const SweepGradient(
        startAngle: -math.pi / 2,
        endAngle: 3 * math.pi / 2,
        colors: [Glass.accent, Glass.accent2, Colors.white],
        transform: GradientRotation(-math.pi / 2),
      ).createShader(rect);
    canvas.drawArc(rect, -math.pi / 2, 2 * math.pi * f, false, p);
  }

  @override
  bool shouldRepaint(RingPainter old) => old.fraction != fraction;
}
