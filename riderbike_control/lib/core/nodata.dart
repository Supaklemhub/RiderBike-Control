// RiderBike Control — photo aérienne IGN : au large, le service WMS renvoie du blanc opaque (pas de
// transparence). On repeint ces zones de la couleur de la mer voisine.
// Même calcul que `fillNoData` dans RiderBike (`src/app/nodata.ts`, testé).

import 'dart:typed_data';

/// Remplit les zones presque blanches reliées au bord de l'image (hors couverture IGN) de la couleur
/// médiane des pixels qui les bordent (à 8 px, au-delà du halo JPEG), puis efface ce halo (2 px).
/// Une tache blanche isolée (toit, nuage) ou trop petite (< 1 % de l'image) est laissée telle quelle.
/// Rend le nombre de pixels repeints. `rgba` : 4 octets par pixel, ligne par ligne.
int fillNoData(Uint8List rgba, int w, int h, {int threshold = 246}) {
  final n = w * h;
  final mask = Uint8List(n);
  bool white(int i) => rgba[i * 4] >= threshold && rgba[i * 4 + 1] >= threshold && rgba[i * 4 + 2] >= threshold;
  final stack = <int>[];
  void seed(int i) {
    if (mask[i] == 0 && white(i)) {
      mask[i] = 1;
      stack.add(i);
    }
  }

  for (var x = 0; x < w; x++) {
    seed(x);
    seed((h - 1) * w + x);
  }
  for (var y = 0; y < h; y++) {
    seed(y * w);
    seed(y * w + w - 1);
  }
  while (stack.isNotEmpty) {
    final i = stack.removeLast();
    final x = i % w;
    if (x > 0) seed(i - 1);
    if (x < w - 1) seed(i + 1);
    if (i >= w) seed(i - w);
    if (i < n - w) seed(i + w);
  }
  var filled = 0;
  for (var i = 0; i < n; i++) {
    filled += mask[i];
  }
  if (filled < n * 0.01) return 0;
  // Couleur : médiane des pixels à 8 px du bord de la zone, hors zone et pas clairs.
  final rs = <int>[], gs = <int>[], bs = <int>[];
  const d = 8;
  const dirs = [
    [d, 0],
    [-d, 0],
    [0, d],
    [0, -d],
  ];
  for (var i = 0; i < n; i += 3) {
    if (mask[i] == 0) continue;
    final x = i % w, y = i ~/ w;
    for (final v in dirs) {
      final xx = x + v[0], yy = y + v[1];
      if (xx < 0 || yy < 0 || xx >= w || yy >= h) continue;
      final j = yy * w + xx;
      if (mask[j] == 1 || rgba[j * 4] + rgba[j * 4 + 1] + rgba[j * 4 + 2] > 540) continue;
      rs.add(rgba[j * 4]);
      gs.add(rgba[j * 4 + 1]);
      bs.add(rgba[j * 4 + 2]);
    }
  }
  int med(List<int> v) => (v..sort())[v.length >> 1];
  final col = rs.isEmpty ? const [30, 58, 70] : [med(rs), med(gs), med(bs)];
  // Halo JPEG : pixels clairs à moins de 2 px de la zone.
  final halo = <int>[];
  for (var i = 0; i < n; i++) {
    if (mask[i] == 1) continue;
    final o = i * 4;
    final lo = rgba[o] < rgba[o + 1] ? (rgba[o] < rgba[o + 2] ? rgba[o] : rgba[o + 2]) : (rgba[o + 1] < rgba[o + 2] ? rgba[o + 1] : rgba[o + 2]);
    if (lo < 170) continue;
    final x = i % w, y = i ~/ w;
    var near = false;
    for (var k = 1; k <= 2 && !near; k++) {
      for (final v in [
        [k, 0],
        [-k, 0],
        [0, k],
        [0, -k],
      ]) {
        final xx = x + v[0], yy = y + v[1];
        if (xx >= 0 && yy >= 0 && xx < w && yy < h && mask[yy * w + xx] == 1) near = true;
      }
    }
    if (near) halo.add(i);
  }
  for (final i in halo) {
    mask[i] = 1;
  }
  for (var i = 0; i < n; i++) {
    if (mask[i] == 0) continue;
    rgba[i * 4] = col[0];
    rgba[i * 4 + 1] = col[1];
    rgba[i * 4 + 2] = col[2];
  }
  return filled + halo.length;
}
