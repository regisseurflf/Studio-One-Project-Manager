#!/usr/bin/env node
/*
 * Recopie timings.js dans index.html :
 *   - durée totale de la vidéo (racine + 4 calques marqués data-cv-duree)
 *   - piste audio de la voix off (si audio.fichier est renseigné)
 *   - données de l'égaliseur (assets/eq-data.js, si le fichier existe)
 *
 * Usage :  node scripts/sync.mjs
 */
import fs from "node:fs";
import path from "node:path";
import vm from "node:vm";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const cfg = lireConfig(path.join(root, "timings.js"));
const htmlPath = path.join(root, "index.html");
let html = fs.readFileSync(htmlPath, "utf8");

verifier(cfg);
const D = cfg.dureeTotale;

// 1. Durées
html = html.replace(/(<div\s+id="root"[\s\S]*?data-duration=")[^"]*(")/, `$1${D}$2`);
html = html.replace(/(<div[^>]*?data-duration=")[^"]*("[^>]*data-cv-duree)/g, `$1${D}$2`);

// 2. Piste audio
let audioTag = "";
if (cfg.audio && cfg.audio.fichier) {
  const f = cfg.audio.fichier;
  if (!fs.existsSync(path.join(root, f))) erreur(`fichier audio introuvable : ${f}`);
  if (!f.startsWith("assets/")) erreur(`l'audio doit être dans assets/ (ex. assets/audio/voix.wav)`);
  audioTag = `\n      <audio id="voix" src="${f}" data-start="${cfg.audio.decalage || 0}" data-track-index="4" data-volume="1"></audio>\n      `;
}
html = html.replace(/(<!-- AUDIO:DEBUT[^>]*-->)[\s\S]*?(<!-- AUDIO:FIN -->)/, `$1${audioTag || "\n      "}$2`);

// 3. Données de l'égaliseur
const eqData = fs.existsSync(path.join(root, "assets/eq-data.js"));
const eqTag = eqData ? `\n    <script src="assets/eq-data.js"></script>\n    ` : "\n    ";
html = html.replace(/(<!-- EQ-DATA:DEBUT[^>]*-->)[\s\S]*?(<!-- EQ-DATA:FIN -->)/, `$1${eqTag}$2`);

fs.writeFileSync(htmlPath, html);
console.log(`✓ index.html synchronisé : durée ${D} s`);
console.log(`  voix off : ${audioTag ? cfg.audio.fichier : "aucune"}`);
console.log(`  égaliseur : ${eqData ? "relié à l'audio (assets/eq-data.js)" : "mouvement simulé"}`);
for (const c of cfg.chapitres) console.log(`  ${c.numero} ${c.titre.padEnd(16)} ${c.debut} → ${c.fin} s`);

function lireConfig(p) {
  const ctx = { window: {} };
  vm.runInNewContext(fs.readFileSync(p, "utf8"), ctx, { filename: p });
  return ctx.window.CV_CONFIG;
}
function verifier(c) {
  const ch = c.chapitres;
  if (!Array.isArray(ch) || ch.length !== 5) erreur("il faut exactement 5 chapitres");
  ch.forEach((x, i) => {
    if (!(x.fin > x.debut)) erreur(`chapitre ${x.numero} : fin ≤ début`);
    if (i > 0 && x.debut < ch[i - 1].fin) erreur(`chapitre ${x.numero} commence avant la fin du ${ch[i - 1].numero}`);
  });
  if (c.dureeTotale < ch[4].fin) erreur("dureeTotale est plus courte que la fin du dernier chapitre");
}
function erreur(m) {
  console.error(`✗ ${m}`);
  process.exit(1);
}
