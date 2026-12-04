# MoggSplitter

App macOS native (SwiftUI) qui sépare les pistes d'un fichier `.mogg` **non chiffré (version 0x0A)** en WAV.

## Format pris en charge

| Octets | Contenu |
|---|---|
| 0 | version : `0x0A` (non chiffré). `0x0B`–`0x11` → erreur « fichier chiffré » ; autre → « version non prise en charge » |
| 4–7 | offset (UInt32 little-endian) du flux Ogg Vorbis multicanal ; tout ce qui précède est ignoré |

L'app vérifie la signature `OggS` à l'offset, décode le flux avec **stb_vorbis** (domaine public, intégré, aucune dépendance à installer) et écrit :

```
<dossier de sortie>/<nom du .mogg>/piste_01.wav, piste_02.wav, …
```

- **Mono** : un WAV par canal. **Paires stéréo** : `piste_01.wav` = canaux 1+2, `piste_02.wav` = canaux 3+4… (un dernier canal impair reste mono).
- 16 ou 24 bits PCM, fréquence d'échantillonnage du flux conservée.
- **Ordre des canaux** : ordre brut du flux Vorbis, sans réordonnancement façon WAV (c'est ce qui correspond aux index de pistes d'un .mogg). Un lecteur comme ffmpeg, lui, réordonne les flux 3+ canaux : ne comparez pas piste à piste avec lui sans en tenir compte.
- Après écriture, chaque WAV est relu et comparé au décodage (canaux, fréquence, profondeur, nombre d'échantillons) ; l'app affiche le nombre de fichiers, de canaux et la durée.
- Erreurs gérées : fichier chiffré, version inconnue, offset invalide, `OggS` absent, flux corrompu, écriture impossible, annulation (fichiers partiels supprimés). Un flux dont la dernière page Ogg est absente (fichier tronqué) est décodé jusqu'où possible et signalé par un avertissement ⚠︎.

## Utilisation (macOS 13+, Xcode ou Command Line Tools)

```bash
cd MoggSplitter
swift run MoggSplitter                       # lance l'app
scripts/make-app.sh                          # produit build/MoggSplitter.app (signature ad hoc)
swift run mogg-cli piste.mogg -o ~/Desktop --bits 24 [--stereo]   # même moteur, en ligne de commande
swift test                                   # tests unitaires + bout en bout
```

## Structure

- `Sources/CStbVorbis` : stb_vorbis v1.25 + fine couche C (`cmogg.h`) : ouverture à un offset, lecture float entrelacée, détection de troncature.
- `Sources/MoggKit` : en-tête .mogg, décodeur, écrivain/lecteur WAV, découpage (`MoggSplitter.split`).
- `Sources/MoggCLI` : `mogg-cli`. `Sources/MoggSplitterApp` : interface SwiftUI.
- `Prototype/mogg2wav.c` : prototype CLI en C ayant servi à valider le décodage (compilable sous Linux/macOS, voir l'en-tête du fichier).
- `Tests/MoggKitTests/Fixtures/test8.mogg` : fichier **synthétique** (8 canaux, 3,5 s, sinusoïde distincte par canal), régénérable avec `scripts/make-test-mogg.sh`.

## Limites

- Seuls les .mogg non chiffrés sont gérés ; pas de déchiffrement.
- 16 canaux maximum (limite de stb_vorbis) ; pas de dither en 16 bits (arrondi simple).
- stb_vorbis ne gère pas les flux Vorbis à « floor 0 » (très rares ; ceux produits par libvorbis n'en utilisent pas).
