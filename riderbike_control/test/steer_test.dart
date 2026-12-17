import 'package:flutter_test/flutter_test.dart';
import 'package:riderbike_control/core/steer.dart';

void main() {
  test('codage de l’angle (même que RiderBike)', () {
    expect(steerState(0), 128);
    expect(steerState(15), 173);
    expect(steerState(-20), 68);
    expect(steerState(90), 255);
    expect(steerState(-90), 2);
  });

  test('rythme des envois', () {
    final s = SteerSender();
    expect(s.next(0, 0), 128);
    expect(s.next(0, 50), isNull); // inchangé
    expect(s.next(5, 60), isNull); // trop tôt
    expect(s.next(5, 90), 143);
    expect(s.next(5, 500), isNull);
    expect(s.next(5, 1090), 143); // au moins une fois par seconde
  });
}
