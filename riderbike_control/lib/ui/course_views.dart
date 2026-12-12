// RiderBike Control — profil d'altitude et carte du parcours reçus de RiderBike.
// Licence GPL v3.

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/ride_data.dart';

/// Couleur d'une pente (mêmes paliers que RiderBike).
Color gradeColor(double g) => g < -1
    ? const Color(0xFF8EC9F0)
    : g < 2
        ? const Color(0xFF9FDCB0)
        : g < 4.5
            ? const Color(0xFFF3D37A)
            : g < 7
                ? const Color(0xFFF6A58A)
                : const Color(0xFFE48AA6);

/// Profil d'altitude coloré selon la pente, avec la position du cycliste.
class ProfilePainter extends CustomPainter {
  ProfilePainter(this.r);
  final RideData r;

  @override
  void paint(Canvas canvas, Size size) {
    final alt = r.altitudes.map((a) => a ?? r.minAlt).toList();
    final n = alt.length;
    if (n < 2) return;
    final span = math.max(1.0, r.maxAlt - r.minAlt);
    final top = 18.0;
    double yOf(double a) => size.height - 4 - ((a - r.minAlt) / span) * (size.height - top - 6);
    final seg = r.courseLength / n;
    final w = size.width / n;
    for (var i = 0; i < n; i++) {
      final a = alt[i];
      final b = alt[(i + 1) % n];
      final grade = seg > 0 ? (b - a) / seg * 100 : 0.0;
      final path = Path()
        ..moveTo(i * w, size.height)
        ..lineTo(i * w, yOf(a))
        ..lineTo((i + 1) * w + 0.7, yOf(b))
        ..lineTo((i + 1) * w + 0.7, size.height)
        ..close();
      canvas.drawPath(path, Paint()..color = gradeColor(grade).withValues(alpha: 0.85));
    }
    // Position.
    final f = r.lapFraction;
    final x = f * size.width;
    final fi = f * n;
    final i0 = fi.floor() % n;
    final a = alt[i0] + (alt[(i0 + 1) % n] - alt[i0]) * (fi - fi.floor());
    canvas.drawLine(Offset(x, 0), Offset(x, size.height), Paint()
      ..color = Colors.white
      ..strokeWidth = 2);
    canvas.drawCircle(Offset(x, yOf(a)), 7, Paint()..color = Colors.white);
    canvas.drawCircle(Offset(x, yOf(a)), 7, Paint()
      ..color = Colors.black
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2);
    final tp = TextPainter(
      text: TextSpan(
        text: '${a.round()} m  ·  ${r.minAlt.round()}–${r.maxAlt.round()} m',
        style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, const Offset(4, 0));
  }

  @override
  bool shouldRepaint(covariant ProfilePainter old) => true;
}

/// Carte du parcours (vue de dessus), tracé coloré selon la pente et position du cycliste.
class MapPainter extends CustomPainter {
  MapPainter(this.r);
  final RideData r;

  @override
  void paint(Canvas canvas, Size size) {
    final n = r.mapX.length;
    if (n < 2) return;
    final xs = r.mapX.map((v) => v ?? 0).toList();
    final zs = r.mapZ.map((v) => v ?? 0).toList();
    final alt = r.altitudes.map((a) => a ?? r.minAlt).toList();
    var minX = xs.reduce(math.min), maxX = xs.reduce(math.max);
    var minZ = zs.reduce(math.min), maxZ = zs.reduce(math.max);
    final pad = 14.0;
    final s = math.min((size.width - 2 * pad) / math.max(1, maxX - minX), (size.height - 2 * pad) / math.max(1, maxZ - minZ));
    final ox = (size.width - (maxX - minX) * s) / 2;
    final oz = (size.height - (maxZ - minZ) * s) / 2;
    Offset p(double x, double z) => Offset(ox + (x - minX) * s, oz + (z - minZ) * s);
    final seg = r.courseLength / n;
    final under = Paint()
      ..color = Colors.black54
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < n; i++) {
      final j = (i + 1) % n;
      canvas.drawLine(p(xs[i], zs[i]), p(xs[j], zs[j]), under);
    }
    for (var i = 0; i < n; i++) {
      final j = (i + 1) % n;
      final grade = seg > 0 ? (alt[j] - alt[i]) / seg * 100 : 0.0;
      canvas.drawLine(
        p(xs[i], zs[i]),
        p(xs[j], zs[j]),
        Paint()
          ..color = gradeColor(grade)
          ..strokeWidth = 4
          ..strokeCap = StrokeCap.round,
      );
    }
    // Départ / arrivée.
    canvas.drawCircle(p(xs[0], zs[0]), 5, Paint()..color = Colors.white70);
    // Position.
    final fi = r.lapFraction * n;
    final i0 = fi.floor() % n;
    final i1 = (i0 + 1) % n;
    final t = fi - fi.floor();
    final pos = p(xs[i0] + (xs[i1] - xs[i0]) * t, zs[i0] + (zs[i1] - zs[i0]) * t);
    canvas.drawCircle(pos, 9, Paint()..color = const Color(0xFF7FC4F2));
    canvas.drawCircle(pos, 9, Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3);
  }

  @override
  bool shouldRepaint(covariant MapPainter old) => true;
}
