import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:riderbike_control/click/zwift_protocol.dart';
import 'package:riderbike_control/core/hub.dart';
import 'package:riderbike_control/out/mywhoosh_link.dart';
import 'package:riderbike_control/out/obc_peripheral.dart';

List<int> varint(int v) {
  final out = <int>[];
  while (v >= 0x80) {
    out.add((v & 0x7f) | 0x80);
    v >>= 7;
  }
  out.add(v);
  return out;
}

void main() {
  test('aucun bouton appuyé : tous les bits à 1', () {
    final frame = Uint8List.fromList([35, 0x08, ...varint(0xFFFFF)]);
    final msg = decodeClickFrame(frame) as ButtonsMessage;
    expect(msg.pressed, isEmpty);
  });

  test('bouton + du Click droit appuyé', () {
    final frame = Uint8List.fromList([35, 0x08, ...varint(0xFFFFF & ~ClickButton.plus.mask)]);
    final msg = decodeClickFrame(frame) as ButtonsMessage;
    expect(msg.pressed, {ClickButton.plus});
  });

  test('B et A appuyés ensemble, avec un champ analogique en plus', () {
    final map = 0xFFFFF & ~ClickButton.b.mask & ~ClickButton.a.mask;
    final frame = Uint8List.fromList([35, 0x08, ...varint(map), 0x1a, 0x04, 0x08, 0x00, 0x10, 0x00]);
    final msg = decodeClickFrame(frame) as ButtonsMessage;
    expect(msg.pressed, {ClickButton.a, ClickButton.b});
  });

  test('batterie', () {
    final msg = decodeClickFrame(Uint8List.fromList([25, 0x10, 87])) as BatteryMessage;
    expect(msg.percent, 87);
  });

  test('manette verrouillée et poignée de main', () {
    expect(decodeClickFrame(Uint8List.fromList([0xff, 0x05, 0x00, 0xea, 0x05, 0x01])), isA<StoppedMessage>());
    expect(decodeClickFrame(Uint8List.fromList([...ZwiftIds.startCommand, 1, 2, 3])), isA<HandshakeMessage>());
  });

  test('trame tronquée sans plantage', () {
    expect(decodeClickFrame(Uint8List.fromList([35, 0x08, 0xff])), isNull);
  });

  test('commandes MyWhoosh', () {
    expect(MyWhooshLink.commandFor(RbAction.shiftUp, down: true), {
      'MessageType': 'Controls',
      'InGameControls': {'GearShifting': '1'},
    });
    expect(MyWhooshLink.commandFor(RbAction.shiftDown, down: false), isNull);
    expect(MyWhooshLink.commandFor(RbAction.steerLeft, down: false), {
      'MessageType': 'Controls',
      'InGameControls': {'Steering': '0'},
    });
  });

  test('trames OpenBikeControl', () {
    expect(obcButtonFrame(RbAction.shiftUp, down: true), [0x01, 0x01, 0x01]);
    expect(obcButtonFrame(RbAction.shiftDown, down: false), [0x01, 0x02, 0x00]);
    final info = [0x04, 0x01, 0x05, ...'zwift'.codeUnits, 0x06, ...'1.52.0'.codeUnits, 0x00];
    expect(decodeObcAppInfo(info), 'zwift 1.52.0');
  });
}
