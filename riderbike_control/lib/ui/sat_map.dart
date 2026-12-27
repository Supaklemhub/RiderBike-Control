// RiderBike Control — carte satellite du parcours réel (photo aérienne IGN) avec les noms des
// villages, comme la carte de RiderBike (src/ui/minimap.ts). Toucher : vue rapprochée ↔ parcours
// entier. Sans identifiant de parcours (boucle inventée, RiderBike plus ancien) ou en cas d'échec
// du téléchargement : carte vectorielle habituelle (MapPainter).
// Licence GPL v3.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/course_geo.dart';
import '../core/nodata.dart';
import '../core/ride_data.dart';
import 'course_views.dart';

/// Demi-côté de la vue rapprochée et de la photo téléchargée (m), taille de la photo (px).
const _view = 1100.0;
const _tile = 2100.0;
const _tilePx = 640;

Future<Uint8List> _get(String url) async {
  final c = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  try {
    final req = await c.getUrl(Uri.parse(url));
    final res = await req.close().timeout(const Duration(seconds: 25));
    if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
    final b = BytesBuilder(copy: false);
    await for (final part in res.timeout(const Duration(seconds: 25))) {
      b.add(part);
    }
    return b.takeBytes();
  } finally {
    c.close(force: true);
  }
}

Future<ui.Image> _image(String url) async {
  final codec = await ui.instantiateImageCodec(await _get(url));
  return (await codec.getNextFrame()).image;
}

/// Photo IGN dont le blanc du large (hors couverture) est repeint couleur mer (0.5.1).
Future<ui.Image> _seaFilled(ui.Image img) async {
  final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
  if (data == null) return img;
  final px = Uint8List.fromList(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
  if (fillNoData(px, img.width, img.height) == 0) return img;
  final done = Completer<ui.Image>();
  ui.decodeImageFromPixels(px, img.width, img.height, ui.PixelFormat.rgba8888, done.complete);
  final out = await done.future;
  img.dispose();
  return out;
}

class SatMap extends StatefulWidget {
  const SatMap(this.ride, {super.key, this.log, this.onTap});
  /// Toucher la carte (paroles) ; l'appui long bascule entre vue rapprochée et parcours entier.
  final VoidCallback? onTap;
  final RideData ride;
  /// Journal de l'appli (chargements, échecs).
  final void Function(String)? log;

  @override
  State<SatMap> createState() => _SatMapState();
}

class _SatMapState extends State<SatMap> {
  CourseGeo? geo;
  String? loading;
  DateTime? failedAt;
  bool local = true;
  ui.Image? tile;
  double tx = 0, tz = 0;
  bool tileBusy = false;
  DateTime? tileFailedAt;
  ui.Image? apercu;
  bool apercuBusy = false;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => local = p.getString('carte') != 'parcours');
    });
  }

  void _toggle() {
    setState(() => local = !local);
    SharedPreferences.getInstance().then((p) => p.setString('carte', local ? 'locale' : 'parcours'));
  }

  bool _retryOk(DateTime? t) => t == null || DateTime.now().difference(t) > const Duration(seconds: 60);

  void _ensure() {
    final id = widget.ride.courseId;
    if (id.isEmpty) return;
    if (geo?.id != id && loading != id && _retryOk(failedAt)) {
      loading = id;
      _get(CourseGeo.jsonUrl(id)).then((b) => CourseGeo.parse(id, _utf8(b))).then((g) {
        if (!mounted) return;
        setState(() {
          geo = g;
          tile = null;
          apercu = null;
          loading = null;
        });
        widget.log?.call('Carte : parcours $id (${g.places.length} lieux)');
      }).catchError((Object e) {
        loading = null;
        failedAt = DateTime.now();
        widget.log?.call('Carte : parcours $id indisponible ($e)');
      });
    }
    final g = geo;
    if (g == null || g.id != id) return;
    if (local) {
      final p = g.at(widget.ride.lapFraction);
      final near = tile != null && (p.x - tx).abs() < _tile - _view - 250 && (p.z - tz).abs() < _tile - _view - 250;
      if (!near && !tileBusy && _retryOk(tileFailedAt)) {
        tileBusy = true;
        final cx = p.x, cz = p.z;
        _image(g.orthoUrl(cx, cz, _tile, _tilePx)).then(_seaFilled).then((img) {
          tileBusy = false;
          if (!mounted || geo?.id != g.id) return;
          setState(() {
            tile = img;
            tx = cx;
            tz = cz;
          });
        }).catchError((Object e) {
          tileBusy = false;
          tileFailedAt = DateTime.now();
          widget.log?.call('Carte : photo IGN indisponible ($e)');
        });
      }
    } else if (apercu == null && !apercuBusy) {
      apercuBusy = true;
      _image(g.apercuUrl).then((img) {
        apercuBusy = false;
        if (mounted && geo?.id == g.id) setState(() => apercu = img);
      }).catchError((Object e) {
        apercuBusy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    _ensure();
    final g = geo;
    final ok = g != null && g.id == widget.ride.courseId;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      onLongPress: ok ? _toggle : null,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: CustomPaint(
          painter: ok ? SatMapPainter(widget.ride, g, local, local ? tile : apercu, tx, tz) : MapPainter(widget.ride),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

String _utf8(Uint8List b) => const Utf8Decoder(allowMalformed: true).convert(b);

class SatMapPainter extends CustomPainter {
  SatMapPainter(this.r, this.g, this.local, this.img, this.tx, this.tz);
  final RideData r;
  final CourseGeo g;
  final bool local;
  final ui.Image? img;
  final double tx, tz;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final s = math.min(w, h);
    final p = g.at(r.lapFraction);
    // Repère : vue rapprochée centrée sur le cycliste, nord en haut ; parcours entier ajusté au tracé.
    double k, cx, cz;
    if (local) {
      k = s / (2 * _view);
      cx = p.x;
      cz = p.z;
    } else {
      var minX = g.xs.reduce(math.min), maxX = g.xs.reduce(math.max);
      var minZ = g.zs.reduce(math.min), maxZ = g.zs.reduce(math.max);
      k = math.min((w - 28) / math.max(1, maxX - minX), (h - 28) / math.max(1, maxZ - minZ));
      cx = (minX + maxX) / 2;
      cz = (minZ + maxZ) / 2;
    }
    double sx(double x) => w / 2 + (x - cx) * k;
    double sy(double z) => h / 2 + (z - cz) * k;

    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF26301F));
    final im = img;
    if (im != null) {
      final dst = local
          ? Rect.fromLTRB(sx(tx - _tile), sy(tz - _tile), sx(tx + _tile), sy(tz + _tile))
          : Rect.fromLTWH(sx(g.x0), sy(g.z0), g.width * k, g.height * k);
      canvas.drawImageRect(im, Rect.fromLTWH(0, 0, im.width.toDouble(), im.height.toDouble()), dst, Paint()..filterQuality = FilterQuality.medium);
      canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0x22000000));
    }

    // Tracé : liseré sombre puis couleur selon la pente (profil reçu de RiderBike).
    final step = local ? 1 : math.max(1, g.xs.length ~/ 900);
    final path = Path()..moveTo(sx(g.xs[0]), sy(g.zs[0]));
    for (var i = step; i < g.xs.length; i += step) {
      path.lineTo(sx(g.xs[i]), sy(g.zs[i]));
    }
    canvas.drawPath(path, Paint()
      ..color = const Color(0xCC000000)
      ..style = PaintingStyle.stroke
      ..strokeWidth = local ? 7 : 6
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round);
    final n = r.altitudes.length;
    final seg = n > 0 ? r.courseLength / n : 0.0;
    final per = math.max(1, g.xs.length ~/ math.max(1, n * 4));
    for (var i = 0; i + per < g.xs.length; i += per) {
      var grade = 0.0;
      if (n > 1 && seg > 0) {
        final a = ((g.cum[i] / g.length) * n).floor().clamp(0, n - 1);
        final b = math.min(n - 1, a + 1);
        grade = ((r.altitudes[b] ?? r.minAlt) - (r.altitudes[a] ?? r.minAlt)) / seg * 100;
      }
      final j = math.min(g.xs.length - 1, i + per);
      canvas.drawLine(Offset(sx(g.xs[i]), sy(g.zs[i])), Offset(sx(g.xs[j]), sy(g.zs[j])), Paint()
        ..color = gradeColor(grade)
        ..strokeWidth = local ? 4 : 3
        ..strokeCap = StrokeCap.round);
    }

    // Noms des villages (sans chevauchement).
    const style = TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700, shadows: [
      Shadow(color: Colors.black, blurRadius: 3),
      Shadow(color: Colors.black, blurRadius: 1),
    ]);
    TextPainter tp(String t) => TextPainter(text: TextSpan(text: t, style: style), textDirection: TextDirection.ltr)..layout();
    final labels = pickLabels(
      g.places,
      maxImp: local ? 5 : 2,
      limit: local ? 7 : 6,
      toScreen: (x, z) => (sx(x), sy(z)),
      widthOf: (t) => tp(t).width,
      w: w,
      h: h,
      avoid: [(sx(p.x), sy(p.z))],
    );
    for (final (pl, x, y) in labels) {
      final t = tp(pl.name);
      canvas.drawCircle(Offset(x, y + t.height / 2 + 2), 2, Paint()..color = Colors.white70);
      t.paint(canvas, Offset(x - t.width / 2, y - t.height / 2));
    }

    // Cycliste : flèche blanche dans le sens de la marche.
    final pos = Offset(sx(p.x), sy(p.z));
    final ang = math.atan2(p.dz, p.dx);
    canvas.save();
    canvas.translate(pos.dx, pos.dy);
    canvas.rotate(ang);
    final arrow = Path()
      ..moveTo(11, 0)
      ..lineTo(-8, -7.5)
      ..lineTo(-4, 0)
      ..lineTo(-8, 7.5)
      ..close();
    canvas.drawPath(arrow, Paint()..color = Colors.black54..style = PaintingStyle.stroke..strokeWidth = 3.5..strokeJoin = StrokeJoin.round);
    canvas.drawPath(arrow, Paint()..color = Colors.white);
    canvas.restore();

    // Nord et mode.
    final nTp = TextPainter(
      text: TextSpan(text: local ? 'N' : 'Parcours', style: style.copyWith(fontSize: 11)),
      textDirection: TextDirection.ltr,
    )..layout();
    nTp.paint(canvas, Offset(w - nTp.width - 8, 6));
  }

  @override
  bool shouldRepaint(covariant SatMapPainter old) => true;
}
