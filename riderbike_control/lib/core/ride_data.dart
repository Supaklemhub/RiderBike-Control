// RiderBike Control — données de la sortie envoyées par RiderBike (extension maison
// de la liaison OpenBikeControl : caractéristique 5242c001-…).
// Licence GPL v3.

import 'dart:convert';

import 'package:flutter/foundation.dart';

/// Trois trames (petit-boutiste) :
/// 0x01 instantané : puissance u16, cadence u8, cardio u8, vitesse ×10 u16, pente ×10 i16,
///      braquet u8 (0 = ERG), plateau u8, pignon u8, cible ERG u16, drapeaux u8
///      (1 pause, 2 sortie en cours, 4 pas de home trainer) ;
/// 0x02 cumuls : temps s u24, distance m u24, puissance moyenne u16, reste du tour m u16,
///      reste du bloc s u16 (0xFFFF = aucun), reste de la séance s u24 (0xFFFFFF = aucun) ;
/// 0x03 libellé UTF-8 ;
/// 0x07 bilan de la sortie terminée (voir [RideSummary]) ;
/// 0x08 identifiant du parcours réel (UTF-8), pour la carte satellite (RiderBike 0.8.21).
class RideData extends ChangeNotifier {
  int power = 0;
  int cadence = 0;
  int heartRate = 0;
  double speedKmh = 0;
  double grade = 0;
  int gear = 0;
  int ring = 0;
  int cog = 0;
  int targetW = 0;
  bool paused = false;
  bool riding = false;
  bool stale = true;
  int elapsedS = 0;
  int distanceM = 0;
  int avgPower = 0;
  int lapLeftM = 0;
  int? blockLeftS;
  int? workoutLeftS;
  String label = '';
  DateTime? updatedAt;

  /// Bilan de la dernière sortie terminée (page « Bravo »), null s'il n'y en a pas.
  RideSummary? summary;
  /// L'utilisateur a fermé la page « Bravo » de ce bilan.
  bool summaryClosed = false;

  bool get showSummary => summary != null && !summaryClosed;

  void closeSummary() {
    summaryClosed = true;
    notifyListeners();
  }

  // Parcours (profil et carte), points régulièrement espacés en distance.
  int courseLength = 0;
  int courseHash = -1;
  double minAlt = 0;
  double maxAlt = 0;
  List<double?> altitudes = const [];
  List<double?> mapX = const [];
  List<double?> mapZ = const [];
  /// Identifiant du parcours réel (`public/parcours/<id>/` de RiderBike), vide sinon.
  String courseId = '';

  /// Toutes les trames du parcours sont arrivées.
  bool get courseReady =>
      altitudes.isNotEmpty && !altitudes.contains(null) && !mapX.contains(null) && !mapZ.contains(null);

  /// Position sur le tour (0–1), d'après la distance restante.
  double get lapFraction =>
      courseLength <= 0 ? 0 : ((courseLength - lapLeftM) / courseLength).clamp(0.0, 1.0);

  /// Données reçues il y a moins de 5 s.
  bool get fresh => updatedAt != null && DateTime.now().difference(updatedAt!) < const Duration(seconds: 5);

  bool get erg => gear == 0;

  /// Applique une trame. Rend false si elle n'est pas reconnue.
  bool apply(List<int> v) {
    if (v.isEmpty) return false;
    int u16(int o) => v[o] | (v[o + 1] << 8);
    int u24(int o) => v[o] | (v[o + 1] << 8) | (v[o + 2] << 16);
    int i16(int o) {
      final x = u16(o);
      return x >= 0x8000 ? x - 0x10000 : x;
    }

    switch (v[0]) {
      case 0x01:
        if (v.length < 15) return false;
        power = u16(1);
        cadence = v[3];
        heartRate = v[4];
        speedKmh = u16(5) / 10;
        grade = i16(7) / 10;
        gear = v[9];
        ring = v[10];
        cog = v[11];
        targetW = u16(12);
        paused = v[14] & 1 != 0;
        riding = v[14] & 2 != 0;
        stale = v[14] & 4 != 0;
      case 0x02:
        if (v.length < 16) return false;
        elapsedS = u24(1);
        distanceM = u24(4);
        avgPower = u16(7);
        lapLeftM = u16(9);
        final b = u16(11);
        blockLeftS = b == 0xffff ? null : b;
        final w = u24(13);
        workoutLeftS = w == 0xffffff ? null : w;
      case 0x03:
        label = utf8.decode(v.sublist(1), allowMalformed: true);
      case 0x04:
        if (v.length < 11) return false;
        final n = v[1];
        final hash = u16(9);
        final len = u24(2);
        if (hash != courseHash || n != altitudes.length || len != courseLength) {
          courseHash = hash;
          courseLength = len;
          courseId = '';
          altitudes = List<double?>.filled(n, null);
          mapX = List<double?>.filled(n, null);
          mapZ = List<double?>.filled(n, null);
        }
        minAlt = i16(5) / 10;
        maxAlt = i16(7) / 10;
      case 0x05:
        if (v.length < 4) return false;
        for (var j = 0; 2 + j * 2 + 1 < v.length; j++) {
          final i = v[1] + j;
          if (i < altitudes.length) altitudes[i] = minAlt + u16(2 + j * 2) / 10;
        }
      case 0x06:
        if (v.length < 6) return false;
        for (var j = 0; 2 + j * 4 + 3 < v.length; j++) {
          final i = v[1] + j;
          if (i < mapX.length) {
            mapX[i] = i16(2 + j * 4).toDouble();
            mapZ[i] = i16(4 + j * 4).toDouble();
          }
        }
      case 0x07:
        if (v.length < 20) return false;
        final tss = u16(15);
        final s = RideSummary(
          durationS: u24(1),
          distanceM: u24(4),
          avgPower: u16(7),
          normalizedPower: u16(9),
          kJ: u16(11),
          ascentM: u16(13),
          tss: tss == 0xffff ? null : tss,
          avgHr: v[17] == 0 ? null : v[17],
          status: v[18] < SendStatus.values.length ? SendStatus.values[v[18]] : SendStatus.question,
          leftS: v[19],
        );
        // Nouvelle sortie : la page « Bravo » s'ouvre de nouveau.
        if (summary == null || summary!.durationS != s.durationS || summary!.distanceM != s.distanceM) summaryClosed = false;
        summary = s;
      case 0x08:
        courseId = utf8.decode(v.sublist(1), allowMalformed: true);
      default:
        return false;
    }
    updatedAt = DateTime.now();
    notifyListeners();
    return true;
  }
}

/// État de l'envoi vers Intervals.icu (même ordre que SEND_STATUS dans RiderBike).
enum SendStatus { question, sending, sent, failed, declined, noKey }

class RideSummary {
  const RideSummary({
    required this.durationS,
    required this.distanceM,
    required this.avgPower,
    required this.normalizedPower,
    required this.kJ,
    required this.ascentM,
    this.tss,
    this.avgHr,
    required this.status,
    required this.leftS,
  });
  final int durationS;
  final int distanceM;
  final int avgPower;
  final int normalizedPower;
  final int kJ;
  final int ascentM;
  final int? tss;
  final int? avgHr;
  final SendStatus status;
  /// Secondes avant l'envoi automatique (Oui par défaut).
  final int leftS;
}

/// 3725 → « 1:02:05 », 125 → « 2:05 ».
String formatClock(int s) {
  final h = s ~/ 3600;
  final m = (s % 3600) ~/ 60;
  final sec = (s % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$sec' : '$m:$sec';
}
