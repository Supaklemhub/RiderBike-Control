import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:riderbike_control/core/course_geo.dart';
import 'package:riderbike_control/core/ride_data.dart';

void main() {
  const json = '{"id":"essai","route":{"pas":10,"x":[0,100,100],"z":[0,0,100],"y":[1,2,3]},'
      '"relief":{"x0":-1000,"z0":-1000,"maille":25,"nx":81,"nz":81,"base":0},'
      '"emprise":[-1.0,44.0,0.0,45.0],"lieux":[["Bourg",50,10,1],["Hameau",60,20,7]]}';

  test('lit parcours.json, repère et position le long du tracé', () {
    final g = CourseGeo.parse('essai', json);
    expect(g.length, 200);
    expect(g.places.length, 2);
    expect(g.lon(-1000), -1.0);
    expect(g.lon(1000), 0.0);
    expect(g.lat(-1000), 45.0);
    expect(g.lat(1000), 44.0);
    final p = g.at(0.75);
    expect(p.x, closeTo(100, 1e-9));
    expect(p.z, closeTo(50, 1e-9));
    expect(g.orthoUrl(0, 0, 500, 640), contains('BBOX=44.25,-0.75,44.75,-0.25'));
  });

  test('noms sans chevauchement, les plus importants d\'abord', () {
    final g = CourseGeo.parse('essai', json);
    final l = pickLabels(g.places, maxImp: 8, limit: 5, toScreen: (x, z) => (100, 100), widthOf: (_) => 40, w: 300, h: 300);
    expect(l.map((e) => e.$1.name), ['Bourg']);
    expect(pickLabels(g.places, maxImp: 5, limit: 5, toScreen: (x, z) => (x * 2, z * 2 + 50), widthOf: (_) => 40, w: 300, h: 300).length, 1);
  });

  test('trame 0x08 : identifiant du parcours', () {
    final r = RideData();
    expect(r.apply([0x08, ...'graves'.codeUnits]), isTrue);
    expect(r.courseId, 'graves');
  });

  test('vrai parcours de RiderBike (si présent à côté)', () {
    final f = File('../../RiderBike/public/parcours/graves/parcours.json');
    if (!f.existsSync()) return;
    final g = CourseGeo.parse('graves', f.readAsStringSync());
    expect(g.length, closeTo(23967, 300));
    expect(g.places.any((p) => p.name == 'La Brède'), isTrue);
  });
}
