import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:riderbike_control/core/nodata.dart';

Uint8List image(int w, int h, List<int> Function(int x, int y) px) {
  final a = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final c = px(x, y);
      a.setAll((y * w + x) * 4, [c[0], c[1], c[2], 255]);
    }
  }
  return a;
}

void main() {
  test('repeint le blanc relié au bord de la couleur de la mer voisine', () {
    const w = 40;
    final a = image(w, w, (x, y) => x < 15 ? [255, 255, 255] : [20, 60, 80]);
    expect(fillNoData(a, w, w), greaterThanOrEqualTo(15 * w));
    expect([a[0], a[1], a[2]], [20, 60, 80]);
  });
  test('laisse un toit blanc isolé', () {
    const w = 40;
    final a = image(w, w, (x, y) => x > 15 && x < 22 && y > 15 && y < 22 ? [255, 255, 255] : [90, 110, 70]);
    expect(fillNoData(a, w, w), 0);
    expect(a[(18 * w + 18) * 4], 255);
  });
}
