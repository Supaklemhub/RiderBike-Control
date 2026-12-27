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
import 'core/steer.dart';
import 'out/mywhoosh_link.dart';
import 'out/obc_peripheral.dart';
import 'core/lyrics.dart';
import 'core/media.dart';
import 'ui/course_views.dart';
import 'ui/sat_map.dart';
import 'ui/splash.dart';
import 'ui/glass.dart';
import 'ui/lyrics_view.dart';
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
      home: const SplashGate(child: HomePage()),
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
  final media = MediaInfo();
  late final lyrics = LyricsFinder(log: log.add);
  /// Paroles affichées à la place de la carte (un toucher bascule).
  bool _lyricsOn = false;
  late final obc = ObcPeripheral(log, _refresh, ride);
  Timer? _rideTimer;
  /// Prévient la page Réglages quand l'état change.
  final _tick = ValueNotifier<int>(0);
  bool _keepOn = false;

  SharedPreferences? _prefs;
  bool _whooshOn = true;
  bool _obcOn = true;
  // Guidon (0.6.0) : gyroscope du téléphone fixé au guidon → angle envoyé à RiderBike.
  bool _steerOn = false;
  double _steerDeg = 0;
  Timer? _steerTimer;
  final _steerSender = SteerSender();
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
    media.addListener(_refresh);
    media.start();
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
    media.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkBattery();
      _loadIp();
      media.start();
    } else if (state == AppLifecycleState.paused) {
      media.stop();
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
    _steerOn = _prefs!.getBool('steer') ?? false;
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
    if (_steerOn) await _startSteer();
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
      if (_steerOn) await _stopSteer();
      await obc.stop();
    } catch (_) {}
    await _system.invokeMethod('quit').catchError((Object _) => null);
  }

  /// Guidon : lecture de l'angle toutes les 50 ms, envoi à RiderBike quand il change.
  Future<void> _startSteer() async {
    final ok = await _system.invokeMethod<bool>('steerStart').catchError((Object _) => false) ?? false;
    if (!ok) {
      log.add('Guidon : pas de gyroscope utilisable sur ce téléphone');
      setState(() => _steerOn = false);
      await _setPref('steer', false);
      return;
    }
    log.add('Guidon : gyroscope actif');
    _steerSender.reset();
    _steerTimer?.cancel();
    _steerTimer = Timer.periodic(const Duration(milliseconds: 50), (_) async {
      final a = await _system.invokeMethod<double>('steerAngle').catchError((Object _) => null);
      if (a == null) return;
      final shown = _steerDeg.round();
      _steerDeg = a;
      if (obc.isClientConnected) {
        final st = _steerSender.next(a, DateTime.now().millisecondsSinceEpoch);
        if (st != null) await obc.sendSteer(st).catchError((Object _) {});
      }
      if (a.round() != shown && mounted) {
        setState(() {});
        _tick.value++;
      }
    });
  }

  Future<void> _stopSteer() async {
    _steerTimer?.cancel();
    _steerTimer = null;
    // Guidon remis droit chez RiderBike avant de couper.
    if (obc.isClientConnected) await obc.sendSteer(steerState(0)).catchError((Object _) {});
    await _system.invokeMethod('steerStop').catchError((Object _) => null);
    log.add('Guidon : gyroscope arrêté');
  }

  Future<void> _recenterSteer() async {
    await _system.invokeMethod('steerRecenter').catchError((Object _) => null);
    _steerDeg = 0;
    log.add('Guidon recentré');
    if (mounted) setState(() {});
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
      backgroundColor: Glass.bg,
      body: GlassBackground(
        child: !_ready
            ? const Center(child: CircularProgressIndicator())
            : SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
                  child: ride.showSummary ? _congrats() : _isLandscape(context) ? _landscape() : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _header(),
                      const SizedBox(height: 8),
                      _statusStrip(),
                      const SizedBox(height: 8),
                      // Partie centrale : défile seulement si l'écran est trop petit.
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, box) => SingleChildScrollView(
                            child: ConstrainedBox(
                              constraints: BoxConstraints(minHeight: box.maxHeight),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                _rideCard(),
                                const SizedBox(height: 8),
                                if (ride.fresh && ride.courseReady) ...[
                                  _profileCard(),
                                  const SizedBox(height: 8),
                                ],
                                SizedBox(
                                  height: _lyricsOn ? 320 : 150,
                                  child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                    if (ride.fresh && ride.courseReady) ...[
                                      Expanded(child: _mapCard()),
                                      if (!_lyricsOn) const SizedBox(width: 8),
                                    ],
                                    if (!_lyricsOn) Expanded(child: _mediaCard())
                                    else if (!(ride.fresh && ride.courseReady)) Expanded(child: _lyricsCard()),
                                  ]),
                                ),
                              ]),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      _shiftPad(),
                    ],
                  ),
                ),
              ),
      ),
    );
  }

  Widget _header() => Row(children: [
        const Expanded(
          child: Text('RiderBike Control', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600)),
        ),
        ..._headerActions(),
      ]);

  List<Widget> _headerActions() => [
        if (ride.fresh && ride.riding && !ride.showSummary) ...[_stopButton(), const SizedBox(width: 8)],
        Text('v$appVersion', style: const TextStyle(color: Glass.text3, fontSize: 12)),
        const SizedBox(width: 8),
        GlassIconButton(icon: Icons.tune, tooltip: 'Réglages et journal', badge: !_batteryOk, onTap: _openSettings),
        const SizedBox(width: 8),
        GlassIconButton(icon: Icons.power_settings_new, tooltip: 'Quitter', color: const Color(0xFFFF8A80), onTap: _quit),
      ];

  bool _isLandscape(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return size.width > size.height;
  }

  /// Paysage : liaisons et boutons du haut sur une ligne, puis trois colonnes :
  /// chiffres (réduits pour tenir), dénivelé + carte + musique, et boutons − / + en hauteur.
  Widget _landscape() {
    final course = ride.fresh && ride.courseReady;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [Expanded(child: _statusStrip()), const SizedBox(width: 8), ..._headerActions()]),
      const SizedBox(height: 6),
      Expanded(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // 0.5.1 : avec un parcours, la musique passe sous les chiffres (plus de vide sous la carte des
          // chiffres) et la carte satellite prend toute la hauteur de la colonne du milieu.
          Expanded(
            flex: 5,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) => FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.topCenter,
                    child: SizedBox(width: box.maxWidth, child: _rideCard()),
                  ),
                ),
              ),
              if (course) ...[const SizedBox(height: 8), SizedBox(height: 132, child: _mediaCard())],
            ]),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 4,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (course) ...[_profileCard(), const SizedBox(height: 8)],
              Expanded(child: course ? _mapCard() : _lyricsOn ? _lyricsCard() : _mediaCard()),
            ]),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 150,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(child: _shiftButton('+', RbAction.shiftUp, const [Color(0xFFE0703F), Color(0xFF9C3B2A)])),
              const SizedBox(height: 8),
              Expanded(child: _shiftButton('−', RbAction.shiftDown, const [Color(0xFF34445E), Color(0xFF232B3A)])),
              const SizedBox(height: 6),
              Row(children: [
                _smallButton('◀', RbAction.steerLeft),
                _smallButton('⟲', RbAction.uturn),
                _smallButton('▶', RbAction.steerRight),
              ]),
            ]),
          ),
        ]),
      ),
    ]);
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
                _steerCard(),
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

  Widget _statusStrip() {
    Color dot(bool ok, {bool off = false}) => off ? Colors.white24 : ok ? const Color(0xFF9FDCB0) : const Color(0xFFF3D37A);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(children: [
        GlassChip(label: 'Click', dot: dot(clicks.right.state == LinkState.connected)),
        GlassChip(label: 'RiderBike', dot: dot(obc.isClientConnected, off: !_obcOn)),
        GlassChip(label: 'MyWhoosh', dot: dot(whoosh.isClientConnected, off: !_whooshOn)),
        // Guidon : toucher = recentrer.
        if (_steerOn)
          GestureDetector(
            onTap: _recenterSteer,
            child: GlassChip(label: 'Guidon ${_steerDeg.round()}° · recentrer', dot: dot(obc.isClientConnected)),
          ),
        if (hub.lastPress != '—') Text('  ${hub.lastPress}', style: const TextStyle(color: Glass.text3, fontSize: 12)),
      ]),
    );
  }

  Widget _graphCard(String title, double height, CustomPainter painter) => GlassCard(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Glass.text3, fontSize: 11.5)),
          const SizedBox(height: 4),
          SizedBox(height: height, width: double.infinity, child: CustomPaint(painter: painter)),
        ]),
      );

  Widget _profileCard() => _graphCard(
        'Dénivelé · ${(ride.courseLength / 1000).toStringAsFixed(1)} km · reste ${(ride.lapLeftM / 1000).toStringAsFixed(2)} km',
        78,
        ProfilePainter(ride),
      );

  // La carte reste en vie sous les paroles : pas de nouveau téléchargement au retour.
  Widget _mapCard() => Stack(fit: StackFit.expand, children: [
        Offstage(offstage: _lyricsOn, child: GlassCard(padding: const EdgeInsets.all(6), child: SatMap(ride, log: log.add, onTap: _toggleLyrics))),
        if (_lyricsOn) _lyricsCard(),
      ]);

  void _toggleLyrics() {
    HapticFeedback.selectionClick();
    setState(() => _lyricsOn = !_lyricsOn);
  }

  Widget _lyricsCard() => GlassCard(padding: const EdgeInsets.fromLTRB(10, 8, 10, 6), child: LyricsView(media, lyrics, onClose: _toggleLyrics));

  /// Musique en cours (Spotify ou autre lecteur) : titre, pochette, commandes.
  Widget _mediaCard() {
    final m = media;
    Widget btn(IconData i, String cmd, {double size = 26}) => IconButton(
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
          onPressed: () {
            HapticFeedback.selectionClick();
            m.command(cmd);
          },
          icon: Icon(i, size: size),
        );
    if (!m.access) {
      return GlassCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
          const Row(children: [Icon(Icons.music_note, size: 18, color: Glass.accent), SizedBox(width: 6), Text('Musique', style: TextStyle(fontWeight: FontWeight.w600))]),
          const SizedBox(height: 6),
          const Text('Spotify ici : autorisez l’accès aux notifications.', style: TextStyle(color: Glass.text2, fontSize: 12)),
          const Spacer(),
          FilledButton.tonal(onPressed: m.openAccess, child: const Text('Autoriser')),
        ]),
      );
    }
    if (!m.active) {
      return GlassCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Row(children: [Icon(Icons.music_note, size: 18, color: Glass.accent), SizedBox(width: 6), Text('Musique', style: TextStyle(fontWeight: FontWeight.w600))]),
          const SizedBox(height: 6),
          const Text('Rien en lecture.', style: TextStyle(color: Glass.text2, fontSize: 12)),
          const Spacer(),
          Row(children: [
            FilledButton.tonal(onPressed: () => m.command('open'), child: const Text('Spotify')),
            const Spacer(),
            btn(Icons.play_arrow_rounded, 'play'),
          ]),
        ]),
      );
    }
    final progress = m.durationMs > 0 ? (m.positionMs / m.durationMs).clamp(0.0, 1.0) : 0.0;
    return GlassCard(
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        GestureDetector(behavior: HitTestBehavior.opaque, onTap: _toggleLyrics, child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              width: 52,
              height: 52,
              child: m.art != null
                  ? Image.memory(m.art!, fit: BoxFit.cover, gaplessPlayback: true)
                  : Container(color: Colors.white10, child: const Icon(Icons.music_note, color: Glass.accent)),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(m.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.15)),
              Text(m.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: Glass.text2)),
            ]),
          ),
        ])),
        const Spacer(),
        ClipRRect(
          borderRadius: BorderRadius.circular(2),
          child: LinearProgressIndicator(value: progress, minHeight: 3, backgroundColor: Colors.white12, color: Glass.accent2),
        ),
        Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
          btn(Icons.skip_previous_rounded, 'previous'),
          btn(m.playing ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded, m.playing ? 'pause' : 'play', size: 34),
          btn(Icons.skip_next_rounded, 'next'),
        ]),
      ]),
    );
  }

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

  Widget _bigButton(String label, RbAction action, List<Color> colors) => Expanded(
        child: SizedBox(height: 70, child: _shiftButton(label, action, colors)),
      );

  Widget _shiftButton(String label, RbAction action, List<Color> colors) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: colors),
          border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(22),
            onTap: () {
              HapticFeedback.mediumImpact();
              hub.tap(action);
            },
            child: Center(child: Text(label, style: const TextStyle(fontSize: 38, fontWeight: FontWeight.w600, color: Colors.white))),
          ),
        ),
      );

  Widget _smallButton(String label, RbAction action) => Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3),
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              visualDensity: VisualDensity.compact,
              foregroundColor: Glass.accent2,
              side: BorderSide(color: Colors.white.withValues(alpha: 0.14)),
              padding: const EdgeInsets.symmetric(vertical: 6),
              minimumSize: const Size(0, 34),
            ),
            onPressed: () {
              HapticFeedback.selectionClick();
              hub.tap(action);
            },
            child: Text(label, style: const TextStyle(fontSize: 13)),
          ),
        ),
      );

  Widget _shiftPad() => Column(
        children: [
          Row(
            children: [
              _bigButton('−', RbAction.shiftDown, const [Color(0xFF34445E), Color(0xFF232B3A)]),
              const SizedBox(width: 10),
              _bigButton('+', RbAction.shiftUp, const [Color(0xFFE0703F), Color(0xFF9C3B2A)]),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              _smallButton('◀ Gauche', RbAction.steerLeft),
              _smallButton('Demi-tour', RbAction.uturn),
              _smallButton('Droite ▶', RbAction.steerRight),
            ],
          ),
        ],
      );

  // ---------------------------------------------------------------- fin de sortie

  /// « Arrêter » : terminer la sortie sur RiderBike (après confirmation).
  Widget _stopButton() => Material(
        color: const Color(0xFFE5484D).withValues(alpha: 0.85),
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: _confirmStop,
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.stop_rounded, size: 20, color: Colors.white),
              SizedBox(width: 4),
              Text('Arrêter', style: TextStyle(fontWeight: FontWeight.w700, color: Colors.white)),
            ]),
          ),
        ),
      );

  Future<void> _confirmStop() async {
    HapticFeedback.mediumImpact();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1C1A1F),
        title: const Text('Terminer la sortie ?'),
        content: Text('La sortie (${formatClock(ride.elapsedS)}, ${(ride.distanceM / 1000).toStringAsFixed(1)} km) sera enregistrée sur RiderBike.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Continuer à rouler')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE5484D)),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Terminer'),
          ),
        ],
      ),
    );
    if (ok == true) {
      log.add('Fin de sortie demandée');
      await hub.tap(RbAction.endRide);
    }
  }

  /// Page « Bravo » : bilan de la sortie et envoi vers Intervals.icu (Oui par défaut).
  Widget _congrats() {
    final s = ride.summary!;
    Widget tile(String label, String value, String unit) => Expanded(
          child: Container(
            margin: const EdgeInsets.all(4),
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
            ),
            child: Column(children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text.rich(TextSpan(children: [
                  TextSpan(text: value, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
                  if (unit.isNotEmpty) TextSpan(text: ' $unit', style: const TextStyle(fontSize: 12, color: Glass.text3)),
                ])),
              ),
              const SizedBox(height: 2),
              Text(label, style: const TextStyle(fontSize: 11.5, color: Glass.text3)),
            ]),
          ),
        );
    final asking = s.status == SendStatus.question || s.status == SendStatus.failed;
    final message = switch (s.status) {
      SendStatus.question => '',
      SendStatus.sending => 'Envoi vers Intervals.icu…',
      SendStatus.sent => '✓ Enregistrée sur Intervals.icu',
      SendStatus.failed => 'Envoi impossible : réessayer ?',
      SendStatus.declined => 'Non enregistrée sur Intervals.icu (possible plus tard depuis Mes sorties sur RiderBike).',
      SendStatus.noKey => 'Clé Intervals.icu absente dans RiderBike : sortie gardée sur l’iPad.',
    };
    final landscape = _isLandscape(context);
    final tiles = [
      tile('Durée', formatClock(s.durationS), ''),
      tile('Distance', (s.distanceM / 1000).toStringAsFixed(1), 'km'),
      tile('Puissance moy.', '${s.avgPower}', 'W'),
      tile('Puissance norm.', '${s.normalizedPower}', 'W'),
      tile('Dénivelé', '${s.ascentM}', 'm'),
      tile('Dépense', '${s.kJ}', 'kJ'),
      tile('Charge', s.tss?.toString() ?? '—', 'TSS'),
      tile('FC moyenne', s.avgHr?.toString() ?? '—', 'bpm'),
    ];
    final per = landscape ? 4 : 2;
    return SingleChildScrollView(
      child: GlassCard(
        warm: true,
        padding: const EdgeInsets.fromLTRB(14, 18, 14, 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Center(child: Text('🏆', style: TextStyle(fontSize: 40))),
          const SizedBox(height: 4),
          Center(
            child: ShaderMask(
              shaderCallback: (r) => const LinearGradient(colors: [Color(0xFFFFA477), Color(0xFFF3D37A)]).createShader(r),
              child: const Text('Bravo !', style: TextStyle(fontSize: 34, fontWeight: FontWeight.w800, color: Colors.white)),
            ),
          ),
          if (ride.label.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(ride.label, textAlign: TextAlign.center, style: const TextStyle(color: Glass.text2)),
            ),
          const SizedBox(height: 10),
          for (var i = 0; i < tiles.length; i += per) Row(children: tiles.sublist(i, i + per)),
          const SizedBox(height: 14),
          if (asking) ...[
            const Text('Enregistrer la sortie sur Intervals.icu ?', textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            Row(children: [
              Expanded(
                flex: 3,
                child: SizedBox(
                  height: 58,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFF08A5D),
                      foregroundColor: const Color(0xFF1A1110),
                      shape: const StadiumBorder(),
                      side: BorderSide(color: const Color(0xFFFFA477).withValues(alpha: 0.6), width: 3),
                    ),
                    onPressed: () {
                      HapticFeedback.mediumImpact();
                      hub.tap(RbAction.saveYes);
                    },
                    child: Text(
                      s.status == SendStatus.failed ? 'Réessayer' : 'Oui, enregistrer (${s.leftS} s)',
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: SizedBox(
                  height: 58,
                  child: OutlinedButton(
                    style: OutlinedButton.styleFrom(shape: const StadiumBorder(), foregroundColor: Colors.white),
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      hub.tap(RbAction.saveNo);
                    },
                    child: const Text('Non', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  ),
                ),
              ),
            ]),
          ],
          if (message.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(message, textAlign: TextAlign.center, style: TextStyle(color: s.status == SendStatus.failed ? const Color(0xFFF3D37A) : Glass.text2, fontSize: 15)),
          ],
          const SizedBox(height: 14),
          Center(
            child: TextButton(
              onPressed: ride.closeSummary,
              child: const Text('Fermer', style: TextStyle(fontSize: 16)),
            ),
          ),
        ]),
      ),
    );
  }

  // ---------------------------------------------------------------- données de la sortie

  Widget _metric(String label, String value, {String unit = '', Color? color}) => Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text.rich(TextSpan(children: [
                TextSpan(text: value, style: TextStyle(fontSize: 21, fontWeight: FontWeight.w600, color: color)),
                if (unit.isNotEmpty) TextSpan(text: ' $unit', style: const TextStyle(fontSize: 11, color: Glass.text3)),
              ])),
            ),
            Text(label, style: const TextStyle(color: Glass.text3, fontSize: 11)),
          ]),
        ),
      );

  Widget _rideCard() {
    if (!ride.fresh) {
      return GlassCard(
        warm: true,
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Sortie', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Text(
            obc.isClientConnected
                ? 'En attente des données de RiderBike (version 0.3.9 ou plus).'
                : 'Ouvrez RiderBike sur l’iPad, onglet Capteurs › Télécommande › Connecter (ou « Reconnecter tout »).',
            style: const TextStyle(color: Glass.text2),
          ),
        ]),
      );
    }
    final r = ride;
    final status = r.paused
        ? 'En pause'
        : r.stale
            ? 'En attente du home trainer'
            : r.label;
    final remaining = r.workoutLeftS != null
        ? _metric('reste séance', formatClock(r.workoutLeftS!))
        : _metric('reste du tour', (r.lapLeftM / 1000).toStringAsFixed(2), unit: 'km');
    final ring = r.courseReady ? r.lapFraction : 0.0;
    return GlassCard(
      warm: true,
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          // Anneau : avancement du tour, puissance au centre.
          SizedBox(
            width: 128,
            height: 128,
            child: CustomPaint(
              painter: RingPainter(ring),
              child: Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text.rich(TextSpan(children: [
                    TextSpan(text: '${r.power}', style: const TextStyle(fontSize: 40, height: 1, fontWeight: FontWeight.w700)),
                    const TextSpan(text: ' W', style: TextStyle(fontSize: 15, color: Glass.text2)),
                  ])),
                  const SizedBox(height: 2),
                  Text(r.erg ? 'cible ${r.targetW} W' : 'moy. ${r.avgPower} W', style: const TextStyle(fontSize: 11.5, color: Glass.text2)),
                ]),
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(status, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: Glass.text2)),
              if (r.blockLeftS != null)
                Text('bloc ${formatClock(r.blockLeftS!)}', style: const TextStyle(fontSize: 13, color: Color(0xFFF3D37A))),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text.rich(TextSpan(children: [
                  TextSpan(text: r.speedKmh.toStringAsFixed(1), style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w600, height: 1.1)),
                  const TextSpan(text: ' km/h', style: TextStyle(fontSize: 14, color: Glass.text2)),
                ])),
              ),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text.rich(TextSpan(children: [
                  TextSpan(text: formatClock(r.elapsedS), style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w600, height: 1.1)),
                  const TextSpan(text: '  temps', style: TextStyle(fontSize: 14, color: Glass.text2)),
                ])),
              ),
            ]),
          ),
        ]),
        const SizedBox(height: 6),
        Row(children: [
          _metric('cadence', '${r.cadence}', unit: 'tr/min'),
          _metric('cardio', r.heartRate > 0 ? '${r.heartRate}' : '—', unit: 'bpm', color: const Color(0xFFF2A3B3)),
          _metric('pente', '${r.grade >= 0 ? '+' : ''}${r.grade.toStringAsFixed(1)}', unit: '%', color: gradeColor(r.grade)),
        ]),
        Row(children: [
          _metric('rapport', r.erg ? 'ERG' : '${r.gear}', unit: r.erg ? '' : '${r.ring}×${r.cog}'),
          _metric('distance', (r.distanceM / 1000).toStringAsFixed(2), unit: 'km'),
          remaining,
        ]),
      ]),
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
                        for (final a in RbAction.values.where((a) => a.mappable)) DropdownMenuItem<RbAction?>(value: a, child: Text(a.label)),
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

  Widget _steerCard() => _card('Guidon (gyroscope)', [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Diriger avec le guidon'),
          subtitle: Text(_steerOn
              ? 'Angle : ${_steerDeg.round()}° · ${obc.isClientConnected ? 'envoyé à RiderBike' : 'RiderBike non connecté'}'
              : 'Téléphone fixé au guidon : tourner le guidon déplace le cycliste sur la route dans RiderBike.'),
          value: _steerOn,
          onChanged: (v) async {
            setState(() => _steerOn = v);
            await _setPref('steer', v);
            v ? await _startSteer() : await _stopSteer();
          },
        ),
        if (_steerOn)
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: _recenterSteer,
              icon: const Icon(Icons.center_focus_strong),
              label: const Text('Recentrer (guidon droit)'),
            ),
          ),
        const Text(
          'Recentrez guidon droit au départ. Le gyroscope dérive lentement : l’angle revient de lui-même vers 0 en une trentaine de secondes.',
          style: TextStyle(color: Colors.white54, fontSize: 12),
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
