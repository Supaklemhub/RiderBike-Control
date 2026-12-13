// RiderBike Control — aiguillage des appuis vers les sorties.
// Licence GPL v3 (projet dérivé de BikeControl, voir README).

import 'package:flutter/foundation.dart';

import 'log.dart';

/// Actions comprises par RiderBike Control. Le code est l'identifiant de
/// bouton du protocole OpenBikeControl.
enum RbAction {
  shiftUp('Vitesse +', 0x01),
  shiftDown('Vitesse −', 0x02),
  up('Haut', 0x10),
  down('Bas', 0x11),
  left('Gauche', 0x12),
  right('Droite', 0x13),
  select('Valider', 0x14),
  back('Retour', 0x15),
  menu('Menu', 0x16),
  steerLeft('Tourner à gauche', 0x18),
  steerRight('Tourner à droite', 0x19),
  intensityUp('Intensité +', 0x30),
  intensityDown('Intensité −', 0x31),
  pause('Pause', 0x33),
  uturn('Demi-tour', 0x37),
  // Extension RiderBike (hors protocole), boutons de l'écran seulement.
  endRide('Terminer la sortie', 0x40, mappable: false),
  saveYes('Enregistrer : oui', 0x41, mappable: false),
  saveNo('Enregistrer : non', 0x42, mappable: false),
  // Extension RiderBike pour les boutons libres du Click (il faut RiderBike 0.5.16).
  // Appui long : RiderBike propose ; appui suivant : il valide.
  endHold('Terminer la sortie (appui long)', 0x43),
  coffee('Pause café (appui long)', 0x44),
  camera('Caméra suivante', 0x45);

  const RbAction(this.label, this.obcId, {this.mappable = true});
  final String label;
  final int obcId;
  /// Proposée dans le choix des actions des boutons du Click.
  final bool mappable;
}

/// Une destination des appuis (MyWhoosh Link, OpenBikeControl…).
abstract class Output {
  String get name;
  bool get isClientConnected;
  Future<void> send(RbAction action, {required bool down});
}

class Hub extends ChangeNotifier {
  Hub(this.log);

  final AppLog log;
  final List<Output> outputs = [];
  String lastPress = '—';
  int pressCount = 0;

  void changed() => notifyListeners();

  /// Un appui (down = true) ou un relâchement (down = false).
  Future<void> press(RbAction action, {required bool down, required String source}) async {
    if (down) {
      pressCount++;
      final t = DateTime.now();
      final hh = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';
      lastPress = '${action.label}  ($source, $hh)';
      notifyListeners();
    }
    final sentTo = <String>[];
    for (final o in outputs) {
      if (!o.isClientConnected) continue;
      try {
        await o.send(action, down: down);
        sentTo.add(o.name);
      } catch (e) {
        log.add('Erreur ${o.name} : $e');
      }
    }
    if (down) {
      log.add('Appui ${action.label} ($source) → ${sentTo.isEmpty ? 'aucune appli connectée' : sentTo.join(', ')}');
    }
  }

  /// Appui bref, pour les boutons à l'écran.
  Future<void> tap(RbAction action, {String source = 'écran'}) async {
    await press(action, down: true, source: source);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    await press(action, down: false, source: source);
  }
}
