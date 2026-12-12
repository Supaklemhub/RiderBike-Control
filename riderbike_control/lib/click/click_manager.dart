// RiderBike Control — connexion des Zwift Click v2 et reconnexion automatique.
//
// Séquence de connexion reprise de BikeControl (zwift_device.dart,
// zwift_clickv2_right_side.dart, zwift_ride.dart) — Copyright (C) Jonas Bark,
// licence GPL v3. Le redémarrage du côté gauche reprend le principe du code
// GPL d'octobre 2025 (envoi de la commande RESET quand la manette signale
// qu'elle est verrouillée).

import 'dart:async';
import 'dart:typed_data';

import 'package:universal_ble/universal_ble.dart';

import '../core/hub.dart';
import '../core/log.dart';
import 'zwift_protocol.dart';

enum LinkState { off, searching, connecting, connected, lost }

extension LinkStateLabel on LinkState {
  String get label => switch (this) {
        LinkState.off => 'désactivé',
        LinkState.searching => 'recherche…',
        LinkState.connecting => 'connexion…',
        LinkState.connected => 'connecté',
        LinkState.lost => 'perdu, reconnexion…',
      };
}

class ClickSide {
  ClickSide(this.isRight);
  final bool isRight;
  String get name => isRight ? 'Click droit' : 'Click gauche';

  String? deviceId;
  String? serviceId;
  LinkState state = LinkState.off;
  int? battery;
  int reconnects = 0;
  int resets = 0;
  DateTime? connectedSince;
  Set<ClickButton> pressed = {};
  bool busy = false;
}

/// Correspondance par défaut bouton physique → action (modifiable dans l'appli).
const Map<ClickButton, RbAction?> defaultMapping = {
  ClickButton.plus: RbAction.shiftUp,
  ClickButton.b: RbAction.shiftDown,
  ClickButton.a: RbAction.select,
  ClickButton.y: RbAction.menu,
  ClickButton.z: RbAction.back,
  ClickButton.minus: RbAction.shiftDown,
  ClickButton.left: RbAction.steerLeft,
  ClickButton.right: RbAction.steerRight,
  ClickButton.up: RbAction.up,
  ClickButton.down: RbAction.down,
};

/// Boutons réglables, côté droit puis côté gauche.
const rightButtons = [ClickButton.plus, ClickButton.b, ClickButton.a, ClickButton.y, ClickButton.z];
const leftButtons = [ClickButton.minus, ClickButton.up, ClickButton.down, ClickButton.left, ClickButton.right];

class ClickManager {
  ClickManager(this.hub, this.log, this.onChange);

  final Hub hub;
  final AppLog log;
  final void Function() onChange;

  final right = ClickSide(true);
  final left = ClickSide(false);

  bool running = false;
  bool leftEnabled = false;
  final Map<ClickButton, RbAction?> mapping = Map.of(defaultMapping);

  RbAction? actionFor(ClickButton b) => mapping[b];
  bool verbose = false;
  bool _scanning = false;
  Timer? _watchdog;

  List<ClickSide> get _wanted => [right, if (leftEnabled) left];

  ClickSide? _byId(String id) {
    final l = id.toLowerCase();
    if (right.deviceId?.toLowerCase() == l) return right;
    if (left.deviceId?.toLowerCase() == l) return left;
    return null;
  }

  Future<void> start() async {
    if (running) return;
    running = true;
    UniversalBle.onScanResult = _onScan;
    UniversalBle.onConnectionChange = _onConnection;
    UniversalBle.onValueChange = _onValue;
    for (final s in _wanted) {
      if (s.state == LinkState.off) s.state = LinkState.searching;
    }
    onChange();
    await _ensureScan();
    // Filet de sécurité : toutes les 10 s, relance la recherche si une
    // manette voulue n'est pas connectée.
    _watchdog = Timer.periodic(const Duration(seconds: 10), (_) => _ensureScan());
  }

  Future<void> stop() async {
    running = false;
    _watchdog?.cancel();
    await _stopScan();
    for (final s in [right, left]) {
      final id = s.deviceId;
      s.state = LinkState.off;
      s.pressed = {};
      if (id != null) {
        try {
          await UniversalBle.disconnect(id);
        } catch (_) {}
      }
    }
    log.add('Manettes : arrêt');
    onChange();
  }

  Future<void> setLeftEnabled(bool value) async {
    leftEnabled = value;
    if (!value) {
      final id = left.deviceId;
      left.state = LinkState.off;
      left.pressed = {};
      if (id != null) {
        try {
          await UniversalBle.disconnect(id);
        } catch (_) {}
      }
    } else if (running) {
      left.state = LinkState.searching;
      await _ensureScan();
    }
    onChange();
  }

  Future<void> _ensureScan() async {
    if (!running) return;
    final missing = _wanted.where((s) => s.state != LinkState.connected && !s.busy).toList();
    if (missing.isEmpty) {
      await _stopScan();
      return;
    }
    if (_scanning) return;
    try {
      await UniversalBle.startScan(
        scanFilter: ScanFilter(
          withManufacturerData: [ManufacturerDataFilter(companyIdentifier: ZwiftIds.manufacturerId)],
        ),
      );
      _scanning = true;
      if (verbose) log.add('Recherche des Click…');
    } catch (e) {
      log.add('Recherche impossible : $e');
    }
  }

  Future<void> _stopScan() async {
    if (!_scanning) return;
    _scanning = false;
    try {
      await UniversalBle.stopScan();
    } catch (_) {}
  }

  void _onScan(BleDevice d) {
    if (!running) return;
    ManufacturerData? md;
    for (final m in d.manufacturerDataList) {
      if (m.companyId == ZwiftIds.manufacturerId) md = m;
    }
    if (md == null || md.payload.isEmpty) return;
    final type = md.payload[0];
    final side = switch (type) {
      ZwiftIds.typeClickV2Right => right,
      ZwiftIds.typeClickV2Left => leftEnabled ? left : null,
      _ => null,
    };
    if (side == null || side.busy || side.state == LinkState.connected) return;
    if (side.deviceId != d.deviceId) {
      log.add('${side.name} trouvé (${d.name ?? d.deviceId}, signal ${d.rssi ?? '?'} dBm)');
    }
    side.deviceId = d.deviceId;
    unawaited(_connect(side));
  }

  Future<void> _connect(ClickSide side) async {
    final id = side.deviceId;
    if (id == null || side.busy || !running) return;
    side.busy = true;
    side.state = LinkState.connecting;
    onChange();
    try {
      await _stopScan();
      await UniversalBle.connect(id, timeout: const Duration(seconds: 15));
      final services = await UniversalBle.discoverServices(id);
      BleService? service;
      for (final s in services) {
        final u = s.uuid.toLowerCase();
        if (u == ZwiftIds.serviceRide || u == ZwiftIds.serviceLegacy) service ??= s;
      }
      if (service == null) {
        throw StateError('service Zwift absent (manette verrouillée ou firmware non pris en charge)');
      }
      side.serviceId = service.uuid;
      await UniversalBle.subscribeNotifications(id, service.uuid, ZwiftIds.charAsync);
      await UniversalBle.subscribeIndications(id, service.uuid, ZwiftIds.charSyncTx);
      await _write(side, ZwiftIds.startCommand);
      side.state = LinkState.connected;
      side.connectedSince = DateTime.now();
      side.pressed = {};
      log.add('${side.name} connecté');
      try {
        await UniversalBle.requestConnectionPriority(id, BleConnectionPriority.highPerformance);
      } catch (_) {}
    } catch (e) {
      log.add('${side.name} : échec de connexion ($e)');
      side.state = LinkState.lost;
      try {
        await UniversalBle.disconnect(id);
      } catch (_) {}
    } finally {
      side.busy = false;
      onChange();
      await _ensureScan();
    }
  }

  Future<void> _write(ClickSide side, List<int> bytes) async {
    final id = side.deviceId, service = side.serviceId;
    if (id == null || service == null) return;
    await UniversalBle.write(id, service, ZwiftIds.charSyncRx, Uint8List.fromList(bytes), withoutResponse: true);
  }

  void _onConnection(BleConnectionChange c) {
    final side = _byId(c.deviceId);
    if (side == null || c.isConnected) return;
    if (side.state == LinkState.off) return;
    final since = side.connectedSince;
    final held = since == null ? '' : ' après ${_duration(DateTime.now().difference(since))}';
    if (side.state == LinkState.connected) {
      side.reconnects++;
      log.add('${side.name} déconnecté$held${c.error != null ? ' (${c.error})' : ''}');
    }
    _releaseAll(side);
    side.state = LinkState.lost;
    side.connectedSince = null;
    onChange();
    // Reconnexion directe, puis recherche si elle échoue.
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (running && side.state == LinkState.lost && !side.busy) _connect(side);
    });
  }

  void _onValue(BleCharacteristicValue v) {
    final side = _byId(v.deviceId);
    if (side == null) return;
    final bytes = v.value;
    if (verbose) log.add('${side.name} ← ${hex(bytes)}');
    final msg = decodeClickFrame(bytes);
    switch (msg) {
      case ButtonsMessage(:final pressed):
        _handleButtons(side, pressed);
      case BatteryMessage(:final percent):
        if (side.battery != percent) {
          side.battery = percent;
          onChange();
        }
      case StoppedMessage():
        if (!side.isRight && leftEnabled) {
          side.resets++;
          log.add('Click gauche verrouillé par Zwift : redémarrage n° ${side.resets}');
          unawaited(_write(side, [ZwiftIds.opReset]).catchError((Object _) {}));
        } else {
          log.add('${side.name} : manette verrouillée par Zwift');
        }
      case HandshakeMessage():
        if (verbose) log.add('${side.name} : poignée de main OK');
      case OtherMessage() || null:
        break;
    }
  }

  void _handleButtons(ClickSide side, Set<ClickButton> now) {
    final before = side.pressed;
    side.pressed = now;
    for (final b in now.difference(before)) {
      final a = actionFor(b);
      if (verbose || a == null) log.add('${side.name} : bouton ${b.label}${a == null ? ' (sans action)' : ''}');
      if (a != null) hub.press(a, down: true, source: '${side.name} ${b.label}');
    }
    for (final b in before.difference(now)) {
      final a = actionFor(b);
      if (a != null) hub.press(a, down: false, source: '${side.name} ${b.label}');
    }
  }

  void _releaseAll(ClickSide side) {
    for (final b in side.pressed) {
      final a = actionFor(b);
      if (a != null) hub.press(a, down: false, source: side.name);
    }
    side.pressed = {};
  }

  static String _duration(Duration d) {
    final m = d.inMinutes, s = d.inSeconds % 60;
    return m > 0 ? '$m min ${s.toString().padLeft(2, '0')} s' : '$s s';
  }
}
