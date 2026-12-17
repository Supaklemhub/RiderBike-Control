// RiderBike Control — guidon : angle du gyroscope envoyé à RiderBike (0.6.0).
// Licence GPL v3.
//
// Bouton analogique OpenBikeControl 0x46 (extension RiderBike) : état 2–255, 128 = droit,
// 1/3 de degré par unité, positif à droite. Même codage que `src/app/steer.ts` de RiderBike.

const int steerButton = 0x46;

/// État du bouton analogique pour un angle (degrés, positif à droite).
int steerState(double deg) => (128 + deg * 3).round().clamp(2, 255);

/// Choix des envois : un nouvel état au plus toutes les 80 ms, et au moins un envoi par seconde
/// (RiderBike rend la main au placement automatique après 5 s sans valeur).
class SteerSender {
  int? _last;
  int _lastAt = -1 << 30;

  /// État à envoyer maintenant, sinon null.
  int? next(double deg, int nowMs) {
    final s = steerState(deg);
    final dt = nowMs - _lastAt;
    if ((s != _last && dt >= 80) || dt >= 1000) {
      _last = s;
      _lastAt = nowMs;
      return s;
    }
    return null;
  }

  void reset() {
    _last = null;
    _lastAt = -1 << 30;
  }
}
