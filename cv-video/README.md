# CV vidéo — Adrien Bureau (9:16)

Composition [HyperFrames](https://hyperframes.heygen.com) : 1080 × 1920, 30 i/s, 140 s.
Le design reproduit l'image de référence au pixel près (écart mesuré ≤ 1 px).

## Fichiers

| Fichier | Rôle |
| --- | --- |
| `timings.js` | **Seul fichier à modifier** : durée totale, début/fin des 5 chapitres, intro, égaliseur, audio |
| `index.html` | La composition (nom, métier, égaliseur, chapitres, animations) |
| `assets/egaliseur.js` | Hauteur des 34 barres : mouvement de parole simulé, ou données audio réelles |
| `assets/fonts/` | Big Shoulders Bold, Outfit Bold (fichiers locaux) |
| `assets/lib/gsap.min.js` | GSAP 3.15 (local, aucun accès réseau au rendu) |
| `scripts/sync.mjs` | Recopie `timings.js` dans `index.html` (durée, piste audio, données de l'égaliseur) |
| `scripts/audio-to-eq.mjs` | Analyse la voix off → `assets/eq-data.js` (34 bandes par image) |
| `scripts/verifier-zone-sure.py` | Contrôle qu'aucun pixel ne sort de y = 250 → 1500 |

## Après l'enregistrement de la voix off

1. Copier l'audio dans `assets/audio/voix.wav`.
2. Dans `timings.js` : remplacer les `debut` / `fin` de chaque chapitre, ajuster
   `dureeTotale` (durée de l'audio + 2 à 3 s) et mettre `audio.fichier: "assets/audio/voix.wav"`.
   Astuce : `npx hyperframes transcribe assets/audio/voix.wav` donne l'horodatage de chaque mot.
3. Relier l'égaliseur à la voix :
   ```bash
   node scripts/audio-to-eq.mjs assets/audio/voix.wav
   ```
4. Synchroniser puis rendre :
   ```bash
   node scripts/sync.mjs
   npx hyperframes render --quality delivery -o renders/cv-video-adrien-bureau.mp4
   python3 scripts/verifier-zone-sure.py renders/cv-video-adrien-bureau.mp4 0.5 2 13 45 75 100 125 139
   ```

Pour revenir au mouvement simulé : supprimer `assets/eq-data.js`, puis `node scripts/sync.mjs`.

## Comportement

- **Intro (0–2 s)** : le nom glisse vers le haut, le filet orange se déroule, puis le métier
  (deux lignes), l'égaliseur monte, la liste des chapitres apparaît ligne par ligne.
- **Chapitre actif** : passe en orange au `debut` de son chapitre (0,3 s), l'ancien repasse
  en blanc (titre) et gris (numéro). Il reste actif jusqu'au début du suivant ; le 05 reste
  orange sur l'écran final.
- **Égaliseur** : animé de `debut` à `fin` de chaque chapitre, retombe presque à plat (10 px)
  pendant les pauses et sur l'écran final. La 14e barre est orange et bouge comme les autres.
