// RiderBike Control — décodage du protocole des Zwift Click v2.
//
// Adapté de BikeControl (https://github.com/OpenBikeControl/bikecontrol),
// fichiers lib/bluetooth/devices/zwift/constants.dart, zwift_device.dart et
// zwift_ride.dart — Copyright (C) Jonas Bark, licence GPL v3.
// Les messages protobuf sont décodés à la main (champs utiles uniquement),
// sans reprendre les fichiers générés.
//
// Ce fichier est distribué sous licence GPL v3, comme le projet d'origine.

import 'dart:typed_data';

class ZwiftIds {
  static const manufacturerId = 0x094A; // Zwift, Inc.
  static const serviceRide = '0000fc82-0000-1000-8000-00805f9b34fb';
  static const serviceLegacy = '00000001-19ca-4651-86e5-fa29dcdd09d1';
  static const charAsync = '00000002-19ca-4651-86e5-fa29dcdd09d1';
  static const charSyncRx = '00000003-19ca-4651-86e5-fa29dcdd09d1';
  static const charSyncTx = '00000004-19ca-4651-86e5-fa29dcdd09d1';

  /// Premier octet des données constructeur annoncées.
  static const typeClickV2Right = 0x0A;
  static const typeClickV2Left = 0x0B;

  static const rideOn = [0x52, 0x69, 0x64, 0x65, 0x4f, 0x6e]; // "RideOn"
  static const startClickV2 = [0x02, 0x03];
  static List<int> get startCommand => [...rideOn, ...startClickV2];

  /// Trames envoyées par une manette gauche verrouillée par Zwift.
  static const stoppedV1 = [0xff, 0x05, 0x00, 0xea, 0x05];
  static const stoppedV2 = [0xff, 0x05, 0x00, 0xfa, 0x05];

  // Codes d'opération (premier octet des messages).
  static const opReset = 24;
  static const opBattery = 25;
  static const opControllerNotification = 35;
  static const opRideOn = 82;
}

/// Boutons physiques des Click v2.
enum ClickButton {
  left(0x00001, 'Gauche ◀'),
  up(0x00002, 'Gauche ▲'),
  right(0x00004, 'Gauche ▶'),
  down(0x00008, 'Gauche ▼'),
  a(0x00010, 'A'),
  b(0x00020, 'B'),
  y(0x00040, 'Y'),
  z(0x00080, 'Z'),
  minus(0x00100, '−'),
  shiftDownLeft(0x00200, 'Vitesse − (gauche)'),
  plus(0x01000, '+'),
  shiftDownRight(0x02000, 'Vitesse − (droite)'),
  powerUpLeft(0x00400, 'Bonus gauche'),
  powerUpRight(0x04000, 'Bonus droite'),
  onOffLeft(0x00800, 'Marche gauche'),
  onOffRight(0x08000, 'Marche droite');

  const ClickButton(this.mask, this.label);
  final int mask;
  final String label;
}

/// Résultat du décodage d'une trame reçue d'une manette.
sealed class ClickMessage {}

class ButtonsMessage extends ClickMessage {
  ButtonsMessage(this.pressed);
  final Set<ClickButton> pressed;
}

class BatteryMessage extends ClickMessage {
  BatteryMessage(this.percent);
  final int percent;
}

/// La manette (côté gauche) signale qu'elle n'envoie plus rien tant que Zwift
/// ne l'a pas déverrouillée.
class StoppedMessage extends ClickMessage {}

class HandshakeMessage extends ClickMessage {}

class OtherMessage extends ClickMessage {
  OtherMessage(this.opcode);
  final int opcode;
}

bool _startsWith(List<int> bytes, List<int> prefix) {
  if (bytes.length < prefix.length) return false;
  for (var i = 0; i < prefix.length; i++) {
    if (bytes[i] != prefix[i]) return false;
  }
  return true;
}

ClickMessage? decodeClickFrame(Uint8List bytes) {
  if (bytes.isEmpty) return null;
  if (_startsWith(bytes, ZwiftIds.rideOn)) return HandshakeMessage();
  if (_startsWith(bytes, ZwiftIds.stoppedV1) || _startsWith(bytes, ZwiftIds.stoppedV2)) {
    return StoppedMessage();
  }
  final opcode = bytes[0];
  final body = bytes.sublist(1);
  switch (opcode) {
    case ZwiftIds.opControllerNotification:
      final fields = parseProto(body);
      final map = fields.varint(1);
      if (map == null) return null;
      final pressed = <ClickButton>{};
      for (final b in ClickButton.values) {
        // Bit à 0 = bouton appuyé (PlayButtonStatus.ON = 0).
        if (map & b.mask == 0) pressed.add(b);
      }
      return ButtonsMessage(pressed);
    case ZwiftIds.opBattery:
      final level = parseProto(body).varint(2);
      return level == null ? null : BatteryMessage(level);
    default:
      return OtherMessage(opcode);
  }
}

/// Décodeur protobuf minimal : champs varint et longueur délimitée.
class ProtoFields {
  final Map<int, List<Object>> values = {};

  int? varint(int field) {
    final v = values[field];
    if (v == null) return null;
    for (final x in v) {
      if (x is int) return x;
    }
    return null;
  }
}

ProtoFields parseProto(List<int> data) {
  final out = ProtoFields();
  var i = 0;
  int readVarint() {
    var result = 0;
    var shift = 0;
    while (i < data.length) {
      final byte = data[i++];
      result |= (byte & 0x7f) << shift;
      if (byte & 0x80 == 0) return result;
      shift += 7;
      if (shift > 63) break;
    }
    throw const FormatException('varint tronqué');
  }

  try {
    while (i < data.length) {
      final key = readVarint();
      final field = key >> 3;
      final wire = key & 7;
      switch (wire) {
        case 0:
          out.values.putIfAbsent(field, () => []).add(readVarint());
        case 2:
          final len = readVarint();
          if (i + len > data.length) return out;
          out.values.putIfAbsent(field, () => []).add(data.sublist(i, i + len));
          i += len;
        case 1:
          i += 8;
        case 5:
          i += 4;
        default:
          return out;
      }
    }
  } on FormatException {
    // trame incomplète : on garde ce qui a été lu
  }
  return out;
}

String hex(List<int> bytes) => bytes.map((e) => e.toRadixString(16).padLeft(2, '0')).join(' ');
