# RiderBike Control — notes pour Claude

Appli Android minimale (Flutter) dans le sous-dossier `riderbike_control/` du fork de BikeControl. Le reste du fork n'est pas modifié, pour pouvoir fusionner le projet d'origine sans conflit.

## Décisions
- Ne pas modifier les fichiers du projet d'origine hors de ce dossier (sauf `README.md` racine : bandeau de crédit, et `.github/workflows/` : nos deux workflows).
- Code public uniquement. Le module `prop` (privé, licence non commerciale) n'est pas utilisé : MyWhoosh Link et le redémarrage du Click gauche sont réécrits à partir des versions GPL d'avant février 2026.
- Click v2 : côté droit par défaut (jamais verrouillé par Zwift). Côté gauche en option, redémarré (opcode RESET 0x18) quand il envoie `ff 05 00 ea/fa 05`.
- Boutons : réglables dans l’appli (préférences `map_<bouton>`). Défauts : + → vitesse +, B → vitesse −, − (gauche) → vitesse −, A/Y/Z → valider/menu/retour, croix gauche → direction / haut / bas.
- MyWhoosh Link : MyWhoosh envoie chaque seconde des messages JSON préfixés (Authentication, RequestConnectedDevices). BikeControl n’y répond pas ; nous non plus. Journal : une ligne par type.
- Sorties : MyWhoosh Link (TCP 21587, JSON par ligne) et OpenBikeControl BLE (service d273f680-…, UUID dans la réponse de scan).
- Nom Bluetooth : ne jamais renommer l'adaptateur du téléphone (universal_ble le fait si `localName` diffère du nom actuel, et le nom reste si l'appli est tuée). On annonce avec le nom actuel du téléphone ; au lancement, si le nom vaut encore « RiderBike Control » (0.1.0–0.1.1), on rétablit le nom mémorisé (`bt_name`) ou `Build.MODEL`. Bouton Quitter : arrêt complet (`quit` → stopService + finishAndRemoveTask).
- Écran de la sortie (0.2.0) : RiderBike écrit dans une caractéristique maison `5242c001-7a2e-4c51-9e0b-52696465724b` ajoutée au service OpenBikeControl (hors protocole) trois trames ≤ 20 octets (0x01 instantané, 0x02 cumuls, 0x03 libellé), décodées par `lib/core/ride_data.dart` (testé). Même format que `telemetryFrames` dans `RiderBike/src/ble/obc.ts`. Écran gardé allumé (`keepScreenOn`) tant que les données arrivent.
- 0.3.0 : écran principal = sortie (`_rideCard`, `ProfilePainter`, `MapPainter` dans `lib/ui/course_views.dart`) ; Réglages et journal sur une page à part (`_openSettings`, rafraîchie par `_tick`). Parcours : trames 0x04 (en-tête, empreinte), 0x05 (altitudes), 0x06 (carte), voir `courseFrames` dans RiderBike.
- 0.4.0 : thème verre (`lib/ui/glass.dart` : `GlassBackground`, `GlassCard`, `RingPainter`), écran sans défilement ; musique via `MediaBridge.kt` (service `MediaListener` = accès aux notifications, `MediaSessionManager.getActiveSessions`, Spotify en priorité) et `lib/core/media.dart` (sondage 1 s, pochette quand le titre change). Pas de SDK Spotify (il faudrait une clé client).
- 0.4.1 : paysage (`_isLandscape`, `_landscape` : `_rideCard` dans un `FittedBox`, colonne profil/carte/musique, colonne `_shiftButton` + / −).
- 0.4.2 : fin de sortie. Actions `endRide` 0x40, `saveYes` 0x41, `saveNo` 0x42 (hors protocole, `mappable: false` : pas dans le choix des boutons du Click), envoyées par l'écran (`_stopButton` + confirmation, `_congrats`). Trame 0x07 (bilan, 20 octets : durée u24, distance u24, P moy u16, NP u16, kJ u16, D+ u16, TSS u16, FC u8, état u8 = `SendStatus`, secondes avant envoi auto u8) → `RideData.summary`, `showSummary`/`closeSummary` ; même format que `summaryFrame` dans RiderBike.
- 0.4.3 : actions `endHold` 0x43, `coffee` 0x44, `camera` 0x45 (extension RiderBike, proposées pour les boutons du Click). L'appui long se détecte dans RiderBike (appui et relâchement relayés) : RBC ne fait que transmettre.
- 0.5.0 : carte satellite (`lib/ui/sat_map.dart` : `SatMap`, `SatMapPainter` ; `lib/core/course_geo.dart` testé : `CourseGeo.parse` de `parcours.json`, repère x, z ↔ lon/lat par la grille du relief et `emprise`, `at(fraction)`, `orthoUrl` WMS IGN, `pickLabels`). Trame 0x08 = identifiant du parcours réel (`RideData.courseId`, envoyée par RiderBike 0.8.21 avec les trames du parcours) → téléchargement de `https://supaklemhub.github.io/RiderBike/parcours/<id>/parcours.json` (dart:io `HttpClient`, pas de dépendance ajoutée), photo IGN ±2 100 m (640 px) redemandée près du bord, `apercu.jpg` pour le parcours entier ; préférence `carte` (locale | parcours). Position = `lapFraction` le long du tracé (reste du tour en u16 : faux au-delà de 65 km).
- Paquet Android `fr.supaklem.riderbikecontrol` (s'installe à côté de BikeControl).
- Interface en français. Version dans `pubspec.yaml` ET `lib/version.dart` (le workflow vérifie qu'elles correspondent), entrée dans `CHANGELOG.md`.
- Signature : secrets `RBC_KEYSTORE_B64`, `RBC_KEYSTORE_PASSWORD`, `RBC_KEY_ALIAS`, `RBC_KEY_PASSWORD`, créés par `generate-signing-key.yml`. Jamais dans le dépôt.
- Les workflows hérités (build, metadata, patch, web) ne se déclenchent pas sur nos fichiers (web.yml ne surveille que lib/**, etc.).

- 0.5.1 : `lib/core/nodata.dart` (`fillNoData`, testé, même calcul que `src/app/nodata.ts` de RiderBike 0.8.27) : zones presque blanches reliées au bord de la photo IGN (hors couverture, le WMS renvoie du blanc opaque même en PNG) repeintes de la médiane de la mer voisine, halo JPEG compris ; `_seaFilled` dans `sat_map.dart` (rawRgba → `decodeImageFromPixels`). Paysage avec parcours : `_mediaCard` (132 px) sous `_rideCard`, `_mapCard` sur toute la colonne du milieu.
- 0.6.0 : guidon. `SteerSensor.kt` (TYPE_GYROSCOPE · TYPE_GRAVITY = rotation autour de la verticale, indépendante de la fixation ; intégrée en degrés, positif à droite, retour vers 0 en 30 s ; méthodes `steerStart`/`steerStop`/`steerRecenter`/`steerAngle` du canal `rbc/system`). `lib/core/steer.dart` (testé) : bouton analogique OpenBikeControl 0x46, état = 128 + 3 × angle (2–255), `SteerSender` (nouvel état au plus toutes les 80 ms, au moins un envoi par seconde). `ObcPeripheral.sendSteer`. Préférence `steer` (faux par défaut), `_steerCard` dans Réglages, puce « Guidon » (toucher = recentrer). Même codage que `src/app/steer.ts` de RiderBike 0.8.59.
- 0.6.1 : icône Android = `public/icone-512.png` de RiderBike (symbole sur #0b0b0e) réduite aux 5 tailles `mipmap-*/ic_launcher.png` (pas d'icône adaptative).

## Non vérifié sur le matériel
- Encart musique (0.4.0) : accès aux notifications, commandes Spotify ; tenue de l'écran sur le Pixel 8 Pro.
- Tenue de connexion du Click droit sur 30 min, écran éteint.
- Découverte du téléphone par MyWhoosh sur l'iPad (même Wi-Fi).
- Redémarrage du côté gauche.
- Guidon (0.6.0) : sens (droite = positif), dérive et ressenti, téléphone sur le guidon du home trainer.
