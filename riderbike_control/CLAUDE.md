# RiderBike Control — notes pour Claude

Appli Android minimale (Flutter) dans le sous-dossier `riderbike_control/` du fork de BikeControl. Le reste du fork n'est pas modifié, pour pouvoir fusionner le projet d'origine sans conflit.

## Décisions
- Ne pas modifier les fichiers du projet d'origine hors de ce dossier (sauf `README.md` racine : bandeau de crédit, et `.github/workflows/` : nos deux workflows).
- Code public uniquement. Le module `prop` (privé, licence non commerciale) n'est pas utilisé : MyWhoosh Link et le redémarrage du Click gauche sont réécrits à partir des versions GPL d'avant février 2026.
- Click v2 : côté droit par défaut (jamais verrouillé par Zwift). Côté gauche en option, redémarré (opcode RESET 0x18) quand il envoie `ff 05 00 ea/fa 05`.
- Boutons : réglables dans l’appli (préférences `map_<bouton>`). Défauts : + → vitesse +, B → vitesse −, − (gauche) → vitesse −, A/Y/Z → valider/menu/retour, croix gauche → direction / haut / bas.
- MyWhoosh Link : MyWhoosh envoie chaque seconde des messages JSON préfixés (Authentication, RequestConnectedDevices). BikeControl n’y répond pas ; nous non plus. Journal : une ligne par type.
- Sorties : MyWhoosh Link (TCP 21587, JSON par ligne) et OpenBikeControl BLE (service d273f680-…, nom « RiderBike Control », UUID dans la réponse de scan).
- Paquet Android `fr.supaklem.riderbikecontrol` (s'installe à côté de BikeControl).
- Interface en français. Version dans `pubspec.yaml` ET `lib/version.dart` (le workflow vérifie qu'elles correspondent), entrée dans `CHANGELOG.md`.
- Signature : secrets `RBC_KEYSTORE_B64`, `RBC_KEYSTORE_PASSWORD`, `RBC_KEY_ALIAS`, `RBC_KEY_PASSWORD`, créés par `generate-signing-key.yml`. Jamais dans le dépôt.
- Les workflows hérités (build, metadata, patch, web) ne se déclenchent pas sur nos fichiers (web.yml ne surveille que lib/**, etc.).

## Non vérifié sur le matériel
- Tenue de connexion du Click droit sur 30 min, écran éteint.
- Découverte du téléphone par MyWhoosh sur l'iPad (même Wi-Fi).
- Redémarrage du côté gauche.
