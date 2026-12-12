// RiderBike Control — musique en cours (Spotify), lue par le pont Android (MediaBridge.kt).
// Licence GPL v3.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class MediaInfo extends ChangeNotifier {
  static const _ch = MethodChannel('rbc/system');

  bool access = false;
  String package = '';
  String title = '';
  String artist = '';
  bool playing = false;
  int positionMs = 0;
  int durationMs = 0;
  Uint8List? art;
  String _artKey = '';
  Timer? _timer;

  bool get active => title.isNotEmpty;
  bool get isSpotify => package == 'com.spotify.music';

  void start() {
    _timer ??= Timer.periodic(const Duration(seconds: 1), (_) => refresh());
    refresh();
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> refresh() async {
    try {
      access = await _ch.invokeMethod<bool>('mediaAccess') ?? false;
      final m = access ? await _ch.invokeMapMethod<String, dynamic>('mediaState') : null;
      package = m?['package'] as String? ?? '';
      title = m?['title'] as String? ?? '';
      artist = m?['artist'] as String? ?? '';
      playing = m?['playing'] as bool? ?? false;
      positionMs = (m?['position'] as num?)?.toInt() ?? 0;
      durationMs = (m?['duration'] as num?)?.toInt() ?? 0;
      final key = '$package|$title|$artist';
      if (key != _artKey) {
        _artKey = key;
        art = title.isEmpty ? null : await _ch.invokeMethod<Uint8List>('mediaArt');
      }
    } catch (_) {
      access = false;
    }
    notifyListeners();
  }

  Future<void> command(String cmd) async {
    try {
      await _ch.invokeMethod('mediaCmd', {'cmd': cmd});
    } catch (_) {}
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await refresh();
  }

  Future<void> openAccess() => _ch.invokeMethod('openMediaAccess').catchError((Object _) => null);

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}
