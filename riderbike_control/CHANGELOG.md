# Journal des versions — RiderBike Control

## 0.7.0 — 2026-12-27
- **Paroles** : toucher la carte affiche les paroles du titre en cours, un autre toucher ramène la carte. La ligne chantée est mise en avant quand les paroles sont minutées.
- Toucher la pochette ou le titre de la musique ouvre aussi les paroles (sans parcours, ou carte absente).
- La vue « parcours entier » de la carte passe à l'**appui long**.
- Paroles fournies par LRCLIB (base communautaire) : seuls le titre et l'artiste lui sont envoyés ; tous les titres n'y sont pas. Internet nécessaire.
- La barre de progression de la musique suit la position réelle.

## 0.6.2 — 2026-12-22
- Icône refaite : fond noir sur toute la pastille et cycliste agrandi (Android ne la mettait plus dans un petit carré sur fond clair).
- Ouverture : le logo animé de RiderBike (le cycliste pédale, les roues tournent) sur fond noir, puis fondu vers l'appli. Plus d'écran blanc au démarrage.

## 0.6.1 — 2026-12-22
- Nouvelle icône d'application : le logo RiderBike (cycliste aux roues orange sur fond noir), la même que celle de RiderBike, à la place de l'icône Flutter par défaut.

## 0.6.0 — 2026-12-17
- **Guidon** (Réglages › Guidon) : avec le téléphone fixé au guidon, le gyroscope mesure l'angle du guidon et l'envoie à RiderBike. Tourner le guidon déplace le cycliste sur la route (il faut RiderBike 0.8.59).
- L'angle s'affiche dans la bande du haut ; un toucher sur « Guidon » le recentre. Il revient aussi de lui-même vers 0 en une trentaine de secondes, contre la dérive du gyroscope.
- Désactivé par défaut.

## 0.5.1 — 2026-12-17
- **Carte satellite** : au large, là où l'IGN n'a pas de photo, la zone n'est plus blanche. Elle est repeinte de la couleur de la mer voisine.
- **Paysage** : avec un parcours, la musique passe sous les chiffres, ce qui supprime le vide qu'il y avait sous eux. La carte prend toute la hauteur de la colonne du milieu.

## 0.5.0 — 2026-12-15
- **Carte satellite** du parcours, comme dans RiderBike (il faut RiderBike 0.8.21) : photo aérienne IGN autour de toi (environ 2 km de côté, nord en haut), tracé coloré selon la pente, flèche dans le sens de la marche et noms des villages et lieux-dits.
- **Toucher la carte** : bascule entre la vue rapprochée et le parcours entier. Le choix est gardé.
- **Téléchargement** : la photo et les noms viennent d'Internet (site de RiderBike et IGN). Sans réseau, ou sur la boucle inventée, la carte habituelle reste affichée.

## 0.4.3 — 2026-12-13
- Trois nouvelles actions pour les boutons libres du Click (Réglages › boutons), il faut RiderBike 0.5.16 :
  - **Terminer la sortie (appui long)** : RiderBike demande « Terminer la sortie ? », un nouvel appui valide.
  - **Pause café (appui long)** : RiderBike propose une pause de 3 min (une par heure entamée), un nouvel appui la lance ; pendant la pause, un appui reprend plus tôt. Le chrono continue, la position reste figée, la reprise est automatique au bout du compte à rebours.
  - **Caméra suivante** : change de vue à chaque appui.

## 0.4.2 — 2026-12-13
- Bouton **Arrêter** en haut pendant une sortie : après confirmation, RiderBike termine et enregistre la sortie (il faut RiderBike 0.5.10).
- Page **Bravo** à la fin de la sortie : durée, distance, puissance moyenne et normalisée, dénivelé, dépense, charge, FC moyenne, puis « Enregistrer la sortie sur Intervals.icu ? » : **Oui** par défaut (envoi automatique à la fin du décompte), ou Non. On peut répondre sur le téléphone ou sur l'iPad.

## 0.4.1 — 2026-12-13
- Mode paysage : liaisons et boutons du haut sur une seule ligne, puis trois colonnes : les chiffres (réduits pour tenir en entier), le dénivelé avec la carte et la musique, et les gros boutons + / − en hauteur à droite (gauche, demi-tour, droite dessous). Le portrait ne change pas.

## 0.4.0 — 2026-12-12
- Nouveau thème « verre » : fond dégradé chaud, cartes translucides floutées, anneau d'avancement du tour avec la puissance au centre, boutons ronds en haut.
- Tout tient sur un écran : chiffres regroupés, profil et carte plus compacts, boutons − / + moins hauts.
- **Musique** : encart avec le titre en cours (Spotify ou autre lecteur), pochette, ⏮ ⏯ ⏭ et bouton pour ouvrir Spotify. Il faut autoriser une fois l'« accès aux notifications » (bouton Autoriser) : Android donne alors la musique en cours, sans compte ni clé.

## 0.3.0 — 2026-12-12
- Écran principal consacré à la sortie : chiffres, **profil du dénivelé** (coloré selon la pente, position et altitude) et **carte** du parcours avec la position, boutons − / +, état des liaisons sur une ligne.
- Réglages à part (icône ⚙ en haut) : Zwift Click et réglage des boutons, applis pilotées, batterie, journal.
- Le parcours est envoyé par RiderBike 0.3.10 (à la connexion, puis toutes les minutes).

## 0.2.0 — 2026-12-12
- Écran de la sortie, comme un compagnon : RiderBike (0.3.8 et plus) envoie chaque seconde puissance, cible ERG, moyenne, cadence, cardio, vitesse, rapport (numéro et braquet), pente, temps, distance, reste du tour ou de la séance, temps restant du bloc et nom du bloc.
- L'écran du téléphone reste allumé tant que les données arrivent.

## 0.1.2 — 2026-12-12
- Le téléphone garde son nom Bluetooth : l'appli ne le renomme plus en « RiderBike Control » (le nom restait si l'appli était fermée de force, par exemple dans la voiture). RiderBike la trouve par son service OpenBikeControl.
- Au lancement, si le téléphone s'appelle encore « RiderBike Control », son nom d'origine est rétabli (nom mémorisé, sinon le modèle, ex. « Pixel 8 Pro »).
- Bouton **Quitter** (en haut) : arrête les manettes, MyWhoosh, l'annonce Bluetooth, le service et sa notification, puis ferme l'appli.
- Fermer l'appli depuis les applis récentes arrête aussi le service.

## 0.1.1 — 2026-12-12
- Boutons du Click réglables (« Réglage des boutons ») : par exemple Y = vitesse −. Réglage conservé.
- Journal MyWhoosh allégé : une ligne par type de message (le détail reste visible avec « Trames détaillées »).

## 0.1.0 — 2026-12-12
- Première version : une appli Android minimale dérivée de BikeControl (GPL v3), sans achats, comptes ni statistiques.
- Gros boutons **+ / −** à l'écran (vitesse virtuelle), et boutons gauche / droite / demi-tour.
- Zwift Click v2 **côté droit** : connexion sans déverrouillage, + = vitesse +, B = vitesse −, batterie affichée, reconnexion automatique.
- Côté gauche en option (expérimental) : redémarré automatiquement quand Zwift le verrouille.
- Sortie **MyWhoosh Link** (Wi-Fi, port 21587) : changement de vitesse virtuel, direction, demi-tour.
- Sortie **OpenBikeControl Bluetooth** (« RiderBike Control ») pour RiderBike et les applis compatibles.
- Service Android de premier plan (notification), demande d'exemption d'optimisation de batterie.
- Journal à l'écran, copiable, avec trames détaillées en option.
