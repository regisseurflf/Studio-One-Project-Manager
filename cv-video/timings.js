/*
 * ============================================================
 *  CV VIDÉO — ADRIEN BUREAU : FICHIER DE TIMINGS (seul fichier à modifier)
 * ============================================================
 *
 *  Toutes les valeurs sont en secondes depuis le début de la vidéo.
 *
 *  Après l'enregistrement de la voix off :
 *    1. Remplacer « debut » / « fin » de chaque chapitre par les vrais timings
 *       (début = premier mot du chapitre, fin = dernier mot).
 *    2. Mettre « dureeTotale » = durée de l'audio + 2 à 3 s d'écran final.
 *    3. Renseigner « audio.fichier » (ex. "assets/audio/voix.wav").
 *    4. Lancer :  node scripts/sync.mjs
 *       (recopie la durée et la piste audio dans index.html)
 *    5. Facultatif, pour relier l'égaliseur à la voix :
 *       node scripts/audio-to-eq.mjs assets/audio/voix.wav
 *       (génère assets/eq-data.js ; supprimer ce fichier = retour au mouvement simulé)
 *
 *  Rien d'autre à toucher : la composition (index.html) lit ces valeurs.
 */
window.CV_CONFIG = {
  // Durée totale de la vidéo (parole jusqu'à 137 s + 3 s d'écran final).
  dureeTotale: 140,

  // Chapitres : le chapitre devient actif (orange) à « debut » et le reste
  // jusqu'au « debut » du chapitre suivant. L'égaliseur s'anime de « debut »
  // à « fin », puis retombe presque à plat jusqu'au chapitre suivant.
  chapitres: [
    { numero: "01", titre: "PRÉSENTATION", debut: 0, fin: 26 },
    { numero: "02", titre: "RÉGIE GÉNÉRALE", debut: 27, fin: 62 },
    { numero: "03", titre: "LE SON", debut: 63, fin: 88 },
    { numero: "04", titre: "POLYVALENCE", debut: 89, fin: 112 },
    { numero: "05", titre: "CONTACT", debut: 113, fin: 137 },
  ],

  // Intro (0–2 s) : moments d'apparition de chaque bloc.
  intro: {
    nom: 0.0, // glissement du nom
    metier: 0.45, // métier, ligne 1 (ligne 2 : +0,15 s)
    egaliseur: 0.9, // les barres montent
    chapitres: 1.1, // la liste apparaît (une ligne toutes les 0,08 s)
  },

  // Changement de chapitre : durée du passage en orange / retour en blanc.
  transitionChapitre: 0.3,

  // Égaliseur (en pixels).
  egaliseur: {
    hauteurMax: 420, // hauteur maximale d'une barre
    hauteurRepos: 10, // « presque à plat » entre deux chapitres
    montee: 0.25, // durée de remise en mouvement au début d'un chapitre
    retombee: 0.45, // durée de retombée après la fin d'un chapitre
    graine: 7, // change le tirage du mouvement simulé (n'importe quel entier)
  },

  // Voix off : laisser fichier à null tant qu'elle n'est pas enregistrée.
  audio: {
    fichier: null, // ex. "assets/audio/voix.wav"
    decalage: 0, // début de la voix dans la vidéo (secondes)
  },
};
