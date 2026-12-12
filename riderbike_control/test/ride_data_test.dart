import 'package:flutter_test/flutter_test.dart';
import 'package:riderbike_control/core/ride_data.dart';

void main() {
  test('trame instantanée (0x01)', () {
    final r = RideData();
    // 231 W, 88 tr/min, 142 bpm, 32,5 km/h, -2,3 %, braquet 17 (50×19), pas de cible, sortie en cours.
    expect(r.apply([0x01, 231, 0, 88, 142, 0x45, 0x01, 0xE9, 0xFF, 17, 50, 19, 0, 0, 2]), isTrue);
    expect(r.power, 231);
    expect(r.cadence, 88);
    expect(r.heartRate, 142);
    expect(r.speedKmh, 32.5);
    expect(r.grade, -2.3);
    expect([r.gear, r.ring, r.cog], [17, 50, 19]);
    expect(r.riding, isTrue);
    expect(r.paused, isFalse);
    expect(r.fresh, isTrue);
  });

  test('cumuls (0x02) et libellé (0x03)', () {
    final r = RideData();
    // 3726 s, 28 400 m, moyenne 205 W, 5321 m, bloc 90 s, séance sans fin connue.
    r.apply([0x02, 0x8E, 0x0E, 0x00, 0xF0, 0x6E, 0x00, 205, 0, 0xC9, 0x14, 90, 0, 0xFF, 0xFF, 0xFF]);
    expect(r.elapsedS, 3726);
    expect(r.distanceM, 28400);
    expect(r.avgPower, 205);
    expect(r.lapLeftM, 5321);
    expect(r.blockLeftS, 90);
    expect(r.workoutLeftS, isNull);
    r.apply([0x03, ...'Récup'.codeUnits.map((c) => c)]);
    expect(r.label.isNotEmpty, isTrue);
    expect(formatClock(3725), '1:02:05');
    expect(formatClock(125), '2:05');
  });

  test('trame inconnue ou trop courte ignorée', () {
    final r = RideData();
    expect(r.apply([0x01, 1, 2]), isFalse);
    expect(r.apply([0x09]), isFalse);
    expect(r.fresh, isFalse);
  });
}
