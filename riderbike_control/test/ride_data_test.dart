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

  test('parcours (0x04, 0x05, 0x06) et position sur le tour', () {
    final r = RideData();
    // 2 points, 1000 m, altitudes 80–120 m, empreinte 0x1234.
    r.apply([0x04, 2, 0xE8, 0x03, 0x00, 0x20, 0x03, 0xB0, 0x04, 0x34, 0x12]);
    expect(r.courseReady, isFalse);
    r.apply([0x05, 0, 0, 0, 0x90, 0x01]); // 0 et 400 dm au-dessus du minimum
    r.apply([0x06, 0, 0x0A, 0x00, 0xF6, 0xFF, 0x14, 0x00, 0x00, 0x00]); // (10, −10), (20, 0)
    expect(r.courseReady, isTrue);
    expect(r.altitudes, [80.0, 120.0]);
    expect(r.mapX, [10.0, 20.0]);
    expect(r.mapZ, [-10.0, 0.0]);
    r.apply([0x02, 0, 0, 0, 0, 0, 0, 0, 0, 0xFA, 0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF]); // reste 250 m
    expect(r.lapFraction, closeTo(0.75, 1e-9));
    // Même parcours renvoyé : les points déjà reçus sont gardés.
    r.apply([0x04, 2, 0xE8, 0x03, 0x00, 0x20, 0x03, 0xB0, 0x04, 0x34, 0x12]);
    expect(r.courseReady, isTrue);
  });

  test('bilan de fin de sortie (0x07)', () {
    final r = RideData();
    // 3725 s, 30 450 m, 182 W, NP 195 W, 678 kJ, 412 m, 64 TSS, 141 bpm, question, 12 s.
    expect(r.apply([0x07, 0x8D, 0x0E, 0x00, 0xF2, 0x76, 0x00, 182, 0, 195, 0, 0xA6, 0x02, 0x9C, 0x01, 64, 0, 141, 0, 12]), isTrue);
    final s = r.summary!;
    expect(s.durationS, 3725);
    expect(s.distanceM, 30450);
    expect(s.avgPower, 182);
    expect(s.normalizedPower, 195);
    expect(s.kJ, 678);
    expect(s.ascentM, 412);
    expect(s.tss, 64);
    expect(s.avgHr, 141);
    expect(s.status, SendStatus.question);
    expect(s.leftS, 12);
    expect(r.showSummary, isTrue);
    r.closeSummary();
    expect(r.showSummary, isFalse);
    // Même sortie, nouvel état : reste fermée.
    r.apply([0x07, 0x8D, 0x0E, 0x00, 0xF2, 0x76, 0x00, 182, 0, 195, 0, 0xA6, 0x02, 0x9C, 0x01, 0xFF, 0xFF, 0, 2, 0]);
    expect(r.showSummary, isFalse);
    expect(r.summary!.tss, isNull);
    expect(r.summary!.avgHr, isNull);
    expect(r.summary!.status, SendStatus.sent);
  });
}
