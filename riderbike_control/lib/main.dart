// RiderBike Control — écran de la sortie, page Réglages.
//
// Application dérivée de BikeControl (https://github.com/OpenBikeControl/bikecontrol),
// Copyright (C) Jonas Bark. Distribuée sous licence GPL v3 (voir LICENSE à la
// racine du dépôt).

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'click/click_manager.dart';
import 'click/zwift_protocol.dart' show ClickButton;
import 'core/hub.dart';
import 'core/log.dart';
import 'core/ride_data.dart';
import 'out/mywhoosh_link.dart';
import 'out/obc_peripheral.dart';
import 'ui/course_views.dart';
import 'version.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const RbcApp());
}

class RbcApp extends StatelessWidget {
  const RbcApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'RiderBike Control',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFFF6A1A), brightness: Brightness.dark),
        scaffoldBackgroundColor: const Color(0xFF0E0F12),
        useMaterial3: true,
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  static const _system = MethodChannel('rbc/system');

  final log = AppLog();
  late final hub = Hub(log);
  late final clicks = ClickManager(hub, log, _refresh);
  late final whoosh = MyWhooshLink(log, _refresh);
  final ride = RideData();
  late final obc = ObcPeripheral(log, _refresh, ride);
  Timer? _rideTimer;
  /// Prévient la page Réglages quand l'état change.
  final _tick = ValueNotifier<int>(0);
  bool _keepOn = false;

  SharedPreferences? _prefs;
  bool _whooshOn = true;
  bool _obcOn = true;
  bool _batteryOk = true;
  bool _ready = false;
  String _phoneIp = '…';
  String _lastNotif = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    hub.outputs.addAll([whoosh, obc]);
    hub.addListener(_refresh);
    log.addListener(_refresh);
    ride.addListener(_onRide);
    log.add('RiderBike Control $appVersion');
    _init();
  }

  /// Données de RiderBike : écran rafraîchi, gardé allumé tant qu'elles arrivent.
  void _onRide() {
    if (!mounted) return;
    setState(() {});
    _setKeepOn(true);
    _rideTimer ??= Timer.periodic(const Duration(seconds: 2), (_) {
      if (!ride.fresh) {
        _setKeepOn(false);
        _rideTimer?.cancel();
        _rideTimer = null;
        if (mounted) setState(() {});
      }
    });
  }

  void _setKeepOn(bool on) {
    if (on == _keepOn) return;
    _keepOn = on;
    _system.invokeMethod('keepScreenOn', {'on': on}).catchError((Object _) => null);
  }

  @override
  void dispose() {
    _rideTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkBattery();
      _loadIp();
    }
  }

  void _refresh() {
    if (!mounted) return;
    setState(() {});
    _tick.value++;
    _updateNotification();
  }

  Future<void> _init() async {
    _prefs = await SharedPreferences.getInstance();
    _whooshOn = _prefs!.getBool('whoosh') ?? true;
    _obcOn = _prefs!.getBool('obc') ?? true;
    clicks.leftEnabled = _prefs!.getBool('left') ?? false;
    clicks.verbose = _prefs!.getBool('verbose') ?? false;
    whoosh.verbose = clicks.verbose;
    for (final b in [...rightButtons, ...leftButtons]) {
      final saved = _prefs!.getString('map_${b.name}');
      if (saved == null) continue;
      clicks.mapping[b] = saved == 'none' ? null : RbAction.values.where((a) => a.name == saved).firstOrNull;
    }

    final statuses = await [
      Permission.bluetoothScan,
      Permission.bluetoothConnect,
      Permission.bluetoothAdvertise,
      Permission.locationWhenInUse,
      Permission.notification,
    ].request();
    final refused = statuses.entries
        .where((e) => e.key != Permission.notification && e.key != Permission.locationWhenInUse)
        .where((e) => !e.value.isGranted)
        .map((e) => e.key.toString().split('.').last)
        .toList();
    if (refused.isNotEmpty) log.add('Permissions refusées : ${refused.join(', ')}');

    try {
      await _system.invokeMethod('startService', {'text': 'Démarrage…'});
    } catch (e) {
      log.add('Service de premier plan impossible : $e');
    }
    await _checkBattery();
    await _loadIp();

    await _fixBluetoothName();
    await clicks.start();
    if (_whooshOn) await whoosh.start();
    if (_obcOn) await obc.start();
    setState(() => _ready = true);
  }

  /// Remet le vrai nom Bluetooth du téléphone si une ancienne version l'a laissé à
  /// « RiderBike Control », et le mémorise pour la suite.
  Future<void> _fixBluetoothName() async {
    try {
      var name = await _system.invokeMethod<String>('btName');
      if (name == ObcPeripheral.legacyName) {
        final target = _prefs!.getString('bt_name') ?? await _system.invokeMethod<String>('model') ?? 'Android';
        final ok = await _system.invokeMethod<bool>('setBtName', {'name': target}) ?? false;
        log.add(ok ? 'Nom Bluetooth du téléphone rétabli : « $target »' : 'Impossible de rétablir le nom Bluetooth (Paramètres › Appareils connectés)');
        if (ok) name = target;
      } else if (name != null && name.isNotEmpty) {
        await _prefs!.setString('bt_name', name);
      }
      ObcPeripheral.localName = name == ObcPeripheral.legacyName ? null : name;
    } catch (e) {
      log.add('Nom Bluetooth illisible : $e');
    }
  }

  /// Quitter : coupe les manettes, MyWhoosh, l'annonce Bluetooth, le service, puis ferme.
  Future<void> _quit() async {
    log.add('Arrêt complet…');
    try {
      await clicks.stop();
      await whoosh.stop();
      await obc.stop();
    } catch (_) {}
    await _system.invokeMethod('quit').catchError((Object _) => null);
  }

  Future<void> _checkBattery() async {
    try {
      final ok = await _system.invokeMethod<bool>('isIgnoringBattery') ?? true;
      if (mounted) setState(() => _batteryOk = ok);
    } catch (_) {}
  }

  Future<void> _loadIp() async {
    final ips = <String>[];
    try {
      for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
        for (final a in i.addresses) {
          if (!a.isLoopback) ips.add(a.address);
        }
      }
    } catch (_) {}
    if (mounted) setState(() => _phoneIp = ips.isEmpty ? 'pas de Wi-Fi' : ips.join(', '));
  }

  void _updateNotification() {
    final parts = <String>[
      'Droit ${clicks.right.state.label}',
      if (clicks.leftEnabled) 'Gauche ${clicks.left.state.label}',
      if (whoosh.isClientConnected) 'MyWhoosh OK',
      if (obc.isClientConnected) 'RiderBike OK',
    ];
    final text = parts.join(' · ');
    if (text == _lastNotif) return;
    _lastNotif = text;
    _system.invokeMethod('updateService', {'text': text}).catchError((Object _) => null);
  }

  Future<void> _setPref(String key, bool value) async => _prefs?.setBool(key, value);

  // ---------------------------------------------------------------- écran

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('RiderBike Control'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: Center(child: Text('v$appVersion', style: const TextStyle(color: Colors.white54))),
          ),
          IconButton(
            tooltip: 'Réglages et journal',
            icon: Badge(isLabelVisible: !_batteryOk, child: const Icon(Icons.settings)),
            onPressed: _openSettings,
          ),
          IconButton(
            tooltip: 'Quitter',
            onPressed: _quit,
            icon: const Icon(Icons.power_settings_new, color: Colors.redAccent),
          ),
        ],
      ),
      body: !_ready
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              child: ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  _statusStrip(),
                  const SizedBox(height: 8),
                  _rideCard(),
                  if (ride.fresh && ride.courseReady) ...[
                    _profileCard(),
                    _mapCard(),
                  ],
                  _shiftPad(),
                  const SizedBox(height: 8),
                  if (hub.lastPress != '—')
                    Text('Dernier bouton : ${hub.lastPress}',
                        textAlign: TextAlign.center, style: const TextStyle(color: Colors.white54, fontSize: 13)),
                ],
              ),
            ),
    );
  }

  /// Réglages, applis pilotées et journal : page à part.
  void _openSettings() {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => ValueListenableBuilder<int>(
        valueListenable: _tick,
        builder: (context, _, _) => Scaffold(
          appBar: AppBar(title: const Text('Réglages')),
          body: SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(12),
              children: [
                if (!_batteryOk) _batteryCard(),
                _lastPressCard(),
                _clicksCard(),
                _appsCard(),
                _logCard(),
                const SizedBox(height: 8),
                const Text(
                  'Dérivé de BikeControl (Jonas Bark), licence GPL v3. Usage personnel.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white38, fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      ),
    ));
  }

  /// État des liaisons en une ligne (le détail est dans Réglages).
  Widget _statusStrip() {
    Widget chip(String label, bool ok, {bool off = false}) => Container(
          margin: const EdgeInsets.only(right: 6),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(color: const Color(0xFF1A1C21), borderRadius: BorderRadius.circular(20)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(Icons.circle, size: 10, color: off ? Colors.white24 : ok ? Colors.greenAccent : Colors.amberAccent),
            const SizedBox(width: 6),
            Text(label, style: const TextStyle(fontSize: 13)),
          ]),
        );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(children: [
        chip('Click', clicks.right.state == LinkState.connected),
        chip('RiderBike', obc.isClientConnected, off: !_obcOn),
        chip('MyWhoosh', whoosh.isClientConnected, off: !_whooshOn),
      ]),
    );
  }

  Widget _graphCard(String title, double height, CustomPainter painter) => Card(
        color: const Color(0xFF1A1C21),
        margin: const EdgeInsets.only(bottom: 10),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(color: Colors.white54, fontSize: 12)),
            const SizedBox(height: 6),
            SizedBox(height: height, width: double.infinity, child: CustomPaint(painter: painter)),
          ]),
        ),
      );

  Widget _profileCard() => _graphCard(
        'Dénivelé · tour de ${(ride.courseLength / 1000).toStringAsFixed(1)} km · reste ${(ride.lapLeftM / 1000).toStringAsFixed(2)} km',
        130,
        ProfilePainter(ride),
      );

  Widget _mapCard() => _graphCard('Carte', 220, MapPainter(ride));

  Widget _card(String title, List<Widget> children) => Card(
        color: const Color(0xFF1A1C21),
        margin: const EdgeInsets.only(bottom: 10),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              ...children,
            ],
          ),
        ),
      );

  Widget _batteryCard() => Card(
        color: const Color(0xFF4A2A10),
        margin: const EdgeInsets.only(bottom: 10),
        child: ListTile(
          leading: const Icon(Icons.battery_alert, color: Colors.orangeAccent),
          title: const Text('Optimisation de batterie active'),
          subtitle: const Text('Android peut couper les manettes écran éteint. Autorisez RiderBike Control à fonctionner sans restriction.'),
          trailing: FilledButton(
            onPressed: () => _system.invokeMethod('requestIgnoreBattery'),
            child: const Text('Autoriser'),
          ),
        ),
      );

  Widget _bigButton(String label, RbAction action, Color color) => Expanded(
        child: SizedBox(
          height: 120,
          child: FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: color,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            ),
            onPressed: () {
              HapticFeedback.mediumImpact();
              hub.tap(action);
            },
            child: Text(label, style: const TextStyle(fontSize: 56, fontWeight: FontWeight.w700, color: Colors.white)),
          ),
        ),
      );

  Widget _smallButton(String label, RbAction action) => Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: OutlinedButton(
            onPressed: () {
              HapticFeedback.selectionClick();
              hub.tap(action);
            },
            child: Text(label),
          ),
        ),
      );

  Widget _shiftPad() => Column(
        children: [
          Row(
            children: [
              _bigButton('−', RbAction.shiftDown, const Color(0xFF2B4C7E)),
              const SizedBox(width: 12),
              _bigButton('+', RbAction.shiftUp, const Color(0xFFD2551B)),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _smallButton('◀ Gauche', RbAction.steerLeft),
              _smallButton('Demi-tour', RbAction.uturn),
              _smallButton('Droite ▶', RbAction.steerRight),
            ],
          ),
        ],
      );

  // ---------------------------------------------------------------- données de la sortie

  Widget _metric(String label, String value, {String unit = '', Color? color}) => Expanded(
        child: Container(
          margin: const EdgeInsets.all(3),
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
          decoration: BoxDecoration(color: const Color(0xFF22252C), borderRadius: BorderRadius.circular(12)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(color: Colors.white54, fontSize: 12)),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text.rich(TextSpan(children: [
                TextSpan(text: value, style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: color)),
                if (unit.isNotEmpty) TextSpan(text: ' $unit', style: const TextStyle(fontSize: 13, color: Colors.white54)),
              ])),
            ),
          ]),
        ),
      );

  Widget _rideCard() {
    if (!ride.fresh) {
      return _card('Sortie', [
        Text(
          obc.isClientConnected
              ? 'En attente des données de RiderBike (version 0.3.9 ou plus).'
              : 'Ouvrez RiderBike sur l’iPad, onglet Capteurs › Télécommande › Connecter (ou « Reconnecter tout »).',
          style: const TextStyle(color: Colors.white54),
        ),
      ]);
    }
    final r = ride;
    final status = r.paused
        ? 'En pause'
        : r.stale
            ? 'En attente du home trainer'
            : r.label;
    final remaining = r.workoutLeftS != null
        ? _metric('Reste séance', formatClock(r.workoutLeftS!))
        : _metric('Reste du tour', (r.lapLeftM / 1000).toStringAsFixed(2), unit: 'km');
    return Card(
      color: const Color(0xFF1A1C21),
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text(status, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
            if (r.blockLeftS != null)
              Text('bloc ${formatClock(r.blockLeftS!)}', style: const TextStyle(fontSize: 15, color: Color(0xFFF3D37A))),
          ]),
          const SizedBox(height: 6),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text('${r.power}', style: const TextStyle(fontSize: 64, height: 1, fontWeight: FontWeight.w800)),
            const Padding(padding: EdgeInsets.only(left: 6, bottom: 8), child: Text('W', style: TextStyle(fontSize: 20, color: Colors.white54))),
            const Spacer(),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              if (r.erg) Text('cible ${r.targetW} W', style: const TextStyle(fontSize: 18, color: Color(0xFF7FC4F2))),
              Text('moy. ${r.avgPower} W', style: const TextStyle(fontSize: 15, color: Colors.white54)),
            ]),
          ]),
          const SizedBox(height: 6),
          Row(children: [
            _metric('Cadence', '${r.cadence}', unit: 'tr/min'),
            _metric('Cardio', r.heartRate > 0 ? '${r.heartRate}' : '—', unit: 'bpm', color: const Color(0xFFF2A3B3)),
            _metric('Vitesse', r.speedKmh.toStringAsFixed(1), unit: 'km/h'),
          ]),
          Row(children: [
            _metric('Rapport', r.erg ? 'ERG' : '${r.gear}', unit: r.erg ? '' : '${r.ring}×${r.cog}'),
            _metric('Pente', '${r.grade >= 0 ? '+' : ''}${r.grade.toStringAsFixed(1)}', unit: '%', color: gradeColor(r.grade)),
            _metric('Temps', formatClock(r.elapsedS)),
          ]),
          Row(children: [
            _metric('Distance', (r.distanceM / 1000).toStringAsFixed(2), unit: 'km'),
            remaining,
          ]),
        ]),
      ),
    );
  }

  Widget _lastPressCard() => _card('Dernier bouton', [
        Text(hub.lastPress, style: const TextStyle(fontSize: 18)),
        Text('${hub.pressCount} appuis depuis le lancement', style: const TextStyle(color: Colors.white54)),
      ]);

  Widget _status(LinkState s) {
    final color = switch (s) {
      LinkState.connected => Colors.greenAccent,
      LinkState.connecting || LinkState.searching => Colors.amberAccent,
      LinkState.lost => Colors.redAccent,
      LinkState.off => Colors.white38,
    };
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(Icons.circle, size: 12, color: color),
      const SizedBox(width: 6),
      Text(s.label),
    ]);
  }

  Widget _sideRow(ClickSide side) {
    final details = <String>[
      if (side.battery != null) 'batterie ${side.battery} %',
      if (side.reconnects > 0) '${side.reconnects} reconnexion(s)',
      if (side.resets > 0) '${side.resets} redémarrage(s)',
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(side.name, style: const TextStyle(fontSize: 15)),
              if (details.isNotEmpty) Text(details.join(' · '), style: const TextStyle(color: Colors.white54, fontSize: 13)),
            ]),
          ),
          _status(side.state),
        ],
      ),
    );
  }

  Widget _clicksCard() => _card('Zwift Click v2', [
        _sideRow(clicks.right),
        Text(_mappingSummary(rightButtons), style: const TextStyle(color: Colors.white54, fontSize: 13)),
        _mappingEditor(),
        const Divider(height: 20),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Utiliser aussi le côté gauche'),
          subtitle: const Text('Expérimental : Zwift le verrouille, il est redémarré automatiquement (coupure brève).'),
          value: clicks.leftEnabled,
          onChanged: (v) async {
            await clicks.setLeftEnabled(v);
            await _setPref('left', v);
          },
        ),
        if (clicks.leftEnabled) _sideRow(clicks.left),
      ]);

  String _mappingSummary(List<ClickButton> buttons) => buttons
      .map((b) => '${b.label} : ${clicks.mapping[b]?.label ?? '—'}')
      .join('   ·   ');

  Widget _mappingEditor() => Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          tilePadding: EdgeInsets.zero,
          title: const Text('Réglage des boutons'),
          children: [
            for (final b in [...rightButtons, if (clicks.leftEnabled) ...leftButtons])
              Row(
                children: [
                  SizedBox(
                    width: 130,
                    child: Text('${rightButtons.contains(b) ? 'Droit' : 'Gauche'}  ${b.label}'),
                  ),
                  Expanded(
                    child: DropdownButton<RbAction?>(
                      isExpanded: true,
                      value: clicks.mapping[b],
                      items: [
                        const DropdownMenuItem<RbAction?>(value: null, child: Text('Aucune action')),
                        for (final a in RbAction.values) DropdownMenuItem<RbAction?>(value: a, child: Text(a.label)),
                      ],
                      onChanged: (a) {
                        setState(() => clicks.mapping[b] = a);
                        _prefs?.setString('map_${b.name}', a?.name ?? 'none');
                      },
                    ),
                  ),
                ],
              ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () {
                  setState(() {
                    clicks.mapping
                      ..clear()
                      ..addAll(defaultMapping);
                  });
                  for (final b in [...rightButtons, ...leftButtons]) {
                    _prefs?.remove('map_${b.name}');
                  }
                },
                child: const Text('Valeurs par défaut'),
              ),
            ),
          ],
        ),
      );

  Widget _appsCard() => _card('Applis pilotées', [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('MyWhoosh (MyWhoosh Link)'),
          subtitle: Text(!whoosh.isRunning
              ? 'Arrêté'
              : whoosh.isClientConnected
                  ? 'Connecté à MyWhoosh (${whoosh.clientAddress})'
                  : 'En attente de MyWhoosh · téléphone $_phoneIp, port ${MyWhooshLink.port}'),
          value: _whooshOn,
          onChanged: (v) async {
            setState(() => _whooshOn = v);
            await _setPref('whoosh', v);
            v ? await whoosh.start() : await whoosh.stop();
          },
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('RiderBike (OpenBikeControl Bluetooth)'),
          subtitle: Text(!obc.isRunning
              ? 'Arrêté'
              : obc.isClientConnected
                  ? 'Connecté${obc.appName != null ? ' à ${obc.appName}' : ''}'
                  : 'Visible en Bluetooth${ObcPeripheral.localName != null ? ' sous « ${ObcPeripheral.localName} »' : ''} (service OpenBikeControl)'),
          value: _obcOn,
          onChanged: (v) async {
            setState(() => _obcOn = v);
            await _setPref('obc', v);
            v ? await obc.start() : await obc.stop();
          },
        ),
      ]);

  Widget _logCard() {
    final lines = log.lines.reversed.take(150).toList();
    return _card('Journal', [
      Row(children: [
        Expanded(
          child: SwitchListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: const Text('Trames détaillées'),
            value: clicks.verbose,
            onChanged: (v) async {
              setState(() {
                clicks.verbose = v;
                whoosh.verbose = v;
              });
              await _setPref('verbose', v);
            },
          ),
        ),
        IconButton(
          tooltip: 'Copier le journal',
          icon: const Icon(Icons.copy),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: log.text));
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Journal copié')));
            }
          },
        ),
        IconButton(
          tooltip: 'Effacer',
          icon: const Icon(Icons.delete_outline),
          onPressed: () => setState(log.lines.clear),
        ),
      ]),
      Container(
        height: 260,
        width: double.infinity,
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(color: Colors.black, borderRadius: BorderRadius.circular(8)),
        child: ListView.builder(
          itemCount: lines.length,
          itemBuilder: (_, i) => Text(
            lines[i],
            style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5, color: Colors.white70),
          ),
        ),
      ),
    ]);
  }
}
