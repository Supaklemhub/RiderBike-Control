// RiderBike Control — sortie OpenBikeControl en Bluetooth.
//
// Le téléphone se comporte en périphérique BLE OpenBikeControl : RiderBike
// (ou toute appli compatible) s'y connecte et reçoit les appuis.
// Protocole : https://github.com/OpenBikeControl/openbikecontrol-protocol (MIT).
// Inspiré de BikeControl, lib/bluetooth/devices/openbikecontrol/obc_ble_emulator.dart
// — Copyright (C) Jonas Bark, GPL v3.

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:universal_ble/universal_ble.dart';

import '../click/zwift_protocol.dart' show hex;
import '../core/hub.dart';
import '../core/log.dart';
import '../core/ride_data.dart';

class ObcIds {
  static const service = 'd273f680-d548-419d-b9d1-fa0472345229';
  static const buttonState = 'd273f681-d548-419d-b9d1-fa0472345229';
  static const haptic = 'd273f682-d548-419d-b9d1-fa0472345229';
  static const appInfo = 'd273f683-d548-419d-b9d1-fa0472345229';
  /// Extension RiderBike (hors protocole) : données de la sortie, écrites par RiderBike.
  static const telemetry = '5242c001-7a2e-4c51-9e0b-52696465724b';
}

/// Trame « état des boutons » : [0x01, id, état].
Uint8List obcButtonFrame(RbAction action, {required bool down}) =>
    Uint8List.fromList([0x01, action.obcId, down ? 0x01 : 0x00]);

/// Décode le message « informations de l'appli » (0x04) : identifiant et version.
String? decodeObcAppInfo(List<int> v) {
  try {
    if (v.length < 4 || v[0] != 0x04) return null;
    var i = 2;
    final idLen = v[i++];
    final id = utf8.decode(v.sublist(i, i + idLen));
    i += idLen;
    final verLen = v[i++];
    final ver = utf8.decode(v.sublist(i, i + verLen));
    return '$id $ver';
  } catch (_) {
    return null;
  }
}

class ObcPeripheral implements Output {
  ObcPeripheral(this.log, this.onChange, this.ride);

  /// Ancien nom d'annonce (0.1.0–0.1.1) : il renommait le Bluetooth du téléphone, et le nom
  /// restait si l'appli était tuée. RiderBike trouve l'appli par son service, pas par son nom.
  static const legacyName = 'RiderBike Control';

  /// Nom annoncé : le nom actuel du téléphone (ainsi le Bluetooth n'est jamais renommé).
  static String? localName;
  final AppLog log;
  final void Function() onChange;
  final RideData ride;

  bool isRunning = false;
  final Set<String> _subscribers = {};
  String? appName;
  final List<StreamSubscription<Object>> _subs = [];

  @override
  String get name => 'OpenBikeControl';

  @override
  bool get isClientConnected => _subscribers.isNotEmpty;

  Future<void> start() async {
    if (isRunning) return;
    try {
      final state = await UniversalBlePeripheral.getAvailabilityState();
      if (state != PeripheralReadinessState.ready) {
        log.add('OpenBikeControl : Bluetooth périphérique indisponible ($state)');
        return;
      }
      UniversalBlePeripheral.setWriteRequestHandlers(_onWrite);
      _subs.add(UniversalBlePeripheral.characteristicSubscriptionStream.listen((e) {
        if (e.characteristicId.toLowerCase() != ObcIds.buttonState) return;
        if (e.isSubscribed) {
          _subscribers.add(e.deviceId);
          log.add('OpenBikeControl : appli abonnée (${e.name ?? e.deviceId})');
        } else {
          _subscribers.remove(e.deviceId);
          log.add('OpenBikeControl : appli désabonnée (${e.deviceId})');
        }
        onChange();
      }));
      _subs.add(UniversalBlePeripheral.connectionStateStream.listen((e) {
        log.add('OpenBikeControl : ${e.connected ? 'connexion' : 'déconnexion'} de ${e.deviceId}');
        if (!e.connected) {
          _subscribers.remove(e.deviceId);
          if (_subscribers.isEmpty) appName = null;
          onChange();
        }
      }));
      await UniversalBlePeripheral.clearServices();
      await UniversalBlePeripheral.addService(
        BlePeripheralService(
          uuid: ObcIds.service,
          characteristics: [
            BlePeripheralCharacteristic(
              uuid: ObcIds.buttonState,
              properties: [CharacteristicProperty.read, CharacteristicProperty.notify],
              permissions: [PeripheralAttributePermission.readable],
            ),
            BlePeripheralCharacteristic(
              uuid: ObcIds.haptic,
              properties: [CharacteristicProperty.writeWithoutResponse, CharacteristicProperty.write],
              permissions: [PeripheralAttributePermission.writeable],
            ),
            BlePeripheralCharacteristic(
              uuid: ObcIds.appInfo,
              properties: [CharacteristicProperty.writeWithoutResponse, CharacteristicProperty.write],
              permissions: [PeripheralAttributePermission.readable, PeripheralAttributePermission.writeable],
            ),
            BlePeripheralCharacteristic(
              uuid: ObcIds.telemetry,
              properties: [CharacteristicProperty.writeWithoutResponse, CharacteristicProperty.write],
              permissions: [PeripheralAttributePermission.writeable],
            ),
          ],
        ),
      );
      await _advertise();
      isRunning = true;
      log.add('OpenBikeControl : annonce Bluetooth active${localName != null ? ' (« $localName »)' : ''}');
    } catch (e) {
      log.add('OpenBikeControl : échec du démarrage ($e)');
    }
    onChange();
  }

  Future<void> _advertise() => UniversalBlePeripheral.startAdvertising(
        services: [ObcIds.service],
        localName: localName,
        platformConfig: PeripheralPlatformConfig(
          android: PeripheralAndroidOptions(addServicesInScanResponse: true),
        ),
      );

  PeripheralWriteRequestResult? _onWrite(String deviceId, String characteristicId, int offset, Uint8List? value) {
    final v = value ?? Uint8List(0);
    final c = characteristicId.toLowerCase();
    if (c == ObcIds.telemetry) {
      ride.apply(v);
    } else if (c == ObcIds.appInfo) {
      appName = decodeObcAppInfo(v) ?? appName;
      log.add('OpenBikeControl : appli ${appName ?? '?'} [${hex(v)}]');
      onChange();
    } else if (c == ObcIds.haptic) {
      log.add('OpenBikeControl : vibration demandée [${hex(v)}]');
    }
    return null;
  }

  Future<void> stop() async {
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    try {
      await UniversalBlePeripheral.stopAdvertising();
      await UniversalBlePeripheral.clearServices();
    } catch (_) {}
    _subscribers.clear();
    appName = null;
    isRunning = false;
    log.add('OpenBikeControl arrêté');
    onChange();
  }

  /// Guidon (0.6.0) : bouton analogique 0x46, état 2–255 (voir `core/steer.dart`).
  Future<void> sendSteer(int state) async {
    if (!isClientConnected) return;
    await UniversalBlePeripheral.updateCharacteristicValue(
      characteristicId: ObcIds.buttonState,
      value: Uint8List.fromList([0x01, 0x46, state]),
    );
  }

  @override
  Future<void> send(RbAction action, {required bool down}) async {
    await UniversalBlePeripheral.updateCharacteristicValue(
      characteristicId: ObcIds.buttonState,
      value: obcButtonFrame(action, down: down),
    );
  }
}
