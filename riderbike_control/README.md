# RiderBike Control

Petite appli Android personnelle qui relaie les **Zwift Click v2** (et des boutons + / − à l'écran) vers **MyWhoosh** (MyWhoosh Link) et vers **RiderBike** (protocole OpenBikeControl en Bluetooth).

## Origine et licence

Ce dossier est dérivé de **[BikeControl](https://github.com/OpenBikeControl/bikecontrol)** (anciennement SwiftControl), créé par **Jonas Bark**, distribué sous licence **GNU GPL v3**. RiderBike Control est distribué sous la même licence (voir `LICENSE` à la racine du dépôt).

Code repris (adapté, avec en-tête d'origine dans chaque fichier) :
- protocole des Zwift Click v2 : `lib/bluetooth/devices/zwift/` de BikeControl → `lib/click/` ;
- MyWhoosh Link : `lib/bluetooth/devices/mywhoosh/link.dart` (version GPL d'avant février 2026) → `lib/out/mywhoosh_link.dart` ;
- périphérique OpenBikeControl : inspiré de `obc_ble_emulator.dart` ; protocole [OpenBikeControl](https://github.com/OpenBikeControl/openbikecontrol-protocol) (MIT).

Le module privé `prop` de BikeControl (licence non commerciale) n'est **pas** utilisé.

Usage personnel, non publié sur les stores. Pas d'achat, pas de limite d'appuis, pas de publicité, pas de statistiques.

## Construction

GitHub Actions (`.github/workflows/riderbike-control.yml`) construit l'APK signé à chaque push sur `main` touchant ce dossier, et le publie en Release (`rbc-vX.Y.Z`). La clé de signature est créée une seule fois par `generate-signing-key.yml` et vit uniquement dans les secrets du dépôt.

En local : `flutter test` puis `flutter build apk --release` (signé avec la clé de debug sans les variables `RBC_*`).
