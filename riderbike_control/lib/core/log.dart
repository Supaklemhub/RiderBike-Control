// RiderBike Control — journal en mémoire, affiché à l'écran et copiable.
// Licence GPL v3.

import 'package:flutter/foundation.dart';

class AppLog extends ChangeNotifier {
  static const _max = 800;
  final List<String> lines = [];

  void add(String message) {
    final t = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final ms = t.millisecond.toString().padLeft(3, '0');
    lines.add('${two(t.hour)}:${two(t.minute)}:${two(t.second)}.$ms  $message');
    if (lines.length > _max) lines.removeRange(0, lines.length - _max);
    if (kDebugMode) debugPrint(message);
    notifyListeners();
  }

  String get text => lines.join('\n');
}
