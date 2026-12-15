// RiderBike Control — parcours réel de RiderBike (public/parcours/<id>/parcours.json) pour la
// carte satellite : tracé, repère x, z ↔ longitude, latitude, noms des lieux.
// Licence GPL v3.

import 'dart:convert';
import 'dart:math' as math;

/// Site de RiderBike (GitHub Pages) où sont publiés les parcours.
const riderBikeSite = 'https://supaklemhub.github.io/RiderBike';

/// Lieu habité (BD TOPO, IGN) : nom, position x, z (m), importance 1 (commune) à 8.
class Place {
  const Place(this.name, this.x, this.z, this.importance);
  final String name;
  final double x;
  final double z;
  final int importance;
}

class CourseGeo {
  CourseGeo({
    required this.id,
    required this.xs,
    required this.zs,
    required this.x0,
    required this.z0,
    required this.width,
    required this.height,
    required this.emprise,
    required this.places,
  }) {
    var d = 0.0;
    cum = [0];
    for (var i = 1; i < xs.length; i++) {
      d += math.sqrt(math.pow(xs[i] - xs[i - 1], 2) + math.pow(zs[i] - zs[i - 1], 2));
      cum.add(d);
    }
  }

  final String id;
  final List<double> xs;
  final List<double> zs;
  /// Grille du relief : coin (x0, z0) et taille (m) ; `emprise` = [ouest, sud, est, nord] en degrés.
  final double x0;
  final double z0;
  final double width;
  final double height;
  final List<double> emprise;
  final List<Place> places;
  /// Distance cumulée le long du tracé (m).
  late final List<double> cum;

  double get length => cum.last;

  static CourseGeo parse(String id, String text) {
    final j = jsonDecode(text) as Map<String, dynamic>;
    final route = j['route'] as Map<String, dynamic>;
    final relief = j['relief'] as Map<String, dynamic>;
    List<double> nums(dynamic l) => (l as List).map((v) => (v as num).toDouble()).toList();
    final m = (relief['maille'] as num).toDouble();
    return CourseGeo(
      id: id,
      xs: nums(route['x']),
      zs: nums(route['z']),
      x0: (relief['x0'] as num).toDouble(),
      z0: (relief['z0'] as num).toDouble(),
      width: ((relief['nx'] as num) - 1) * m,
      height: ((relief['nz'] as num) - 1) * m,
      emprise: nums(j['emprise']),
      places: [
        for (final p in (j['lieux'] as List? ?? const []))
          Place(p[0] as String, (p[1] as num).toDouble(), (p[2] as num).toDouble(), (p[3] as num).toInt()),
      ],
    );
  }

  double lon(double x) => emprise[0] + (x - x0) / width * (emprise[2] - emprise[0]);
  double lat(double z) => emprise[3] - (z - z0) / height * (emprise[3] - emprise[1]);

  /// Position (x, z) et cap (rad, 0 = vers +z… voir [heading]) à la fraction f (0–1) du tracé.
  ({double x, double z, double dx, double dz}) at(double f) {
    final d = f.clamp(0.0, 1.0) * length;
    var lo = 0, hi = cum.length - 1;
    while (hi - lo > 1) {
      final mid = (lo + hi) >> 1;
      if (cum[mid] <= d) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    final seg = math.max(1e-6, cum[hi] - cum[lo]);
    final t = ((d - cum[lo]) / seg).clamp(0.0, 1.0);
    // Direction moyennée sur ±30 m.
    final a = math.max(0, lo - 3), b = math.min(xs.length - 1, hi + 3);
    final dx = xs[b] - xs[a], dz = zs[b] - zs[a];
    final n = math.max(1e-6, math.sqrt(dx * dx + dz * dz));
    return (x: xs[lo] + (xs[hi] - xs[lo]) * t, z: zs[lo] + (zs[hi] - zs[lo]) * t, dx: dx / n, dz: dz / n);
  }

  /// Adresse de la photo aérienne IGN (WMS, EPSG:4326) du carré de demi-côté `half` m centré en x, z.
  String orthoUrl(double x, double z, double half, int px) =>
      'https://data.geopf.fr/wms-r?SERVICE=WMS&VERSION=1.3.0&REQUEST=GetMap&LAYERS=ORTHOIMAGERY.ORTHOPHOTOS&STYLES='
      '&CRS=EPSG:4326&BBOX=${lat(z + half)},${lon(x - half)},${lat(z - half)},${lon(x + half)}'
      '&WIDTH=$px&HEIGHT=$px&FORMAT=image/jpeg';

  String get apercuUrl => '$riderBikeSite/parcours/$id/apercu.jpg';
  static String jsonUrl(String id) => '$riderBikeSite/parcours/$id/parcours.json';
}

/// Lieux à afficher : importance ≤ `maxImp`, dans le cadre, sans chevauchement (glouton, les plus
/// importants d'abord), `limit` au plus. `toScreen` rend la position et `widthOf` la largeur du nom.
List<(Place, double, double)> pickLabels(
  List<Place> places, {
  required int maxImp,
  required int limit,
  required (double, double) Function(double x, double z) toScreen,
  required double Function(String) widthOf,
  required double w,
  required double h,
  double lineH = 14,
  List<(double, double)> avoid = const [],
}) {
  final cand = places.where((p) => p.importance <= maxImp).toList()..sort((a, b) => a.importance.compareTo(b.importance));
  final boxes = <(double, double, double, double)>[];
  final out = <(Place, double, double)>[];
  for (final p in cand) {
    if (out.length >= limit) break;
    final (sx, sy) = toScreen(p.x, p.z);
    final tw = widthOf(p.name);
    final l = sx - tw / 2 - 3, r = sx + tw / 2 + 3, t = sy - lineH / 2 - 2, b = sy + lineH / 2 + 2;
    if (l < 2 || r > w - 2 || t < 2 || b > h - 2) continue;
    if (boxes.any((o) => l < o.$3 && r > o.$1 && t < o.$4 && b > o.$2)) continue;
    if (avoid.any((a) => (a.$1 - sx).abs() < tw / 2 + 12 && (a.$2 - sy).abs() < lineH)) continue;
    boxes.add((l, t, r, b));
    out.add((p, sx, sy));
  }
  return out;
}
