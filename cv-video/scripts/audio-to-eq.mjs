#!/usr/bin/env node
/*
 * Relie l'égaliseur à la vraie voix off.
 *
 * Analyse le fichier audio (via ffmpeg) et calcule, pour chaque image de la vidéo
 * (30 i/s), l'énergie de 34 bandes de fréquence (90 Hz → 9 kHz, échelle logarithmique),
 * avec la balistique d'un VU-mètre (montée rapide, retombée ~0,11 s).
 * Résultat : assets/eq-data.js, lu automatiquement par la composition.
 *
 * Usage :  node scripts/audio-to-eq.mjs assets/audio/voix.wav
 * Puis :   node scripts/sync.mjs
 * Retour au mouvement simulé : supprimer assets/eq-data.js puis relancer sync.mjs.
 */
import fs from "node:fs";
import path from "node:path";
import vm from "node:vm";
import { spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const src = process.argv[2];
if (!src) {
  console.error("Usage : node scripts/audio-to-eq.mjs <fichier audio>");
  process.exit(1);
}
const ctx = { window: {} };
vm.runInNewContext(fs.readFileSync(path.join(root, "timings.js"), "utf8"), ctx);
const cfg = ctx.window.CV_CONFIG;

const FPS = 30;
const SR = 22050;
const NFFT = 2048;
const BANDS = 34;
const F_MIN = 90;
const F_MAX = 9000;
const RANGE_DB = 45; // dynamique affichée
const RELEASE = 0.11; // s

// 1. Décodage en mono flottant 32 bits
const ff = spawnSync(
  "ffmpeg",
  ["-v", "error", "-i", path.resolve(src), "-ac", "1", "-ar", String(SR), "-f", "f32le", "-"],
  { maxBuffer: 1 << 30 },
);
if (ff.status !== 0) {
  console.error("✗ ffmpeg : " + ff.stderr.toString());
  process.exit(1);
}
const buf = ff.stdout;
const pcm = new Float32Array(buf.buffer, buf.byteOffset, Math.floor(buf.length / 4));
const nFrames = Math.ceil((pcm.length / SR) * FPS);

// 2. FFT radix-2
function fft(re, im) {
  const n = re.length;
  for (let i = 1, j = 0; i < n; i++) {
    let bit = n >> 1;
    for (; j & bit; bit >>= 1) j ^= bit;
    j ^= bit;
    if (i < j) {
      [re[i], re[j]] = [re[j], re[i]];
      [im[i], im[j]] = [im[j], im[i]];
    }
  }
  for (let len = 2; len <= n; len <<= 1) {
    const a = (-2 * Math.PI) / len;
    const wr = Math.cos(a),
      wi = Math.sin(a);
    for (let i = 0; i < n; i += len) {
      let cr = 1,
        ci = 0;
      for (let k = 0; k < len / 2; k++) {
        const ur = re[i + k],
          ui = im[i + k];
        const vr = re[i + k + len / 2] * cr - im[i + k + len / 2] * ci;
        const vi = re[i + k + len / 2] * ci + im[i + k + len / 2] * cr;
        re[i + k] = ur + vr;
        im[i + k] = ui + vi;
        re[i + k + len / 2] = ur - vr;
        im[i + k + len / 2] = ui - vi;
        const t = cr * wr - ci * wi;
        ci = cr * wi + ci * wr;
        cr = t;
      }
    }
  }
}

// Limites des bandes (log)
const edges = [];
for (let b = 0; b <= BANDS; b++) edges.push(F_MIN * Math.pow(F_MAX / F_MIN, b / BANDS));
const binOf = (f) => Math.max(1, Math.min(NFFT / 2 - 1, Math.round((f * NFFT) / SR)));
const hann = new Float32Array(NFFT).map((_, i) => 0.5 - 0.5 * Math.cos((2 * Math.PI * i) / (NFFT - 1)));

// 3. Énergie par bande, en dB
const db = new Float32Array(nFrames * BANDS);
const re = new Float32Array(NFFT),
  im = new Float32Array(NFFT);
for (let f = 0; f < nFrames; f++) {
  const c = Math.round((f / FPS) * SR);
  for (let i = 0; i < NFFT; i++) {
    const s = c - NFFT / 2 + i;
    re[i] = (s >= 0 && s < pcm.length ? pcm[s] : 0) * hann[i];
    im[i] = 0;
  }
  fft(re, im);
  for (let b = 0; b < BANDS; b++) {
    const lo = binOf(edges[b]),
      hi = Math.max(lo + 1, binOf(edges[b + 1]));
    let p = 0;
    for (let k = lo; k < hi; k++) p += re[k] * re[k] + im[k] * im[k];
    p /= hi - lo;
    // Compense la pente naturelle de la voix (+3 dB/octave) pour équilibrer l'affichage
    const oct = Math.log2(edges[b] / F_MIN);
    db[f * BANDS + b] = 10 * Math.log10(p + 1e-12) + 3 * oct;
  }
}

// 4. Normalisation : 0 dB = 99,5e centile de l'ensemble
const sorted = Float32Array.from(db).sort();
const ref = sorted[Math.floor(sorted.length * 0.995)];
const lvl = new Float32Array(db.length);
for (let i = 0; i < db.length; i++) lvl[i] = Math.min(1, Math.max(0, (db[i] - (ref - RANGE_DB)) / RANGE_DB)) ** 1.6;

// 5. Balistique (montée immédiate, retombée exponentielle)
const rel = Math.exp(-1 / (FPS * RELEASE));
const out = new Uint8Array(lvl.length);
const prev = new Float32Array(BANDS);
for (let f = 0; f < nFrames; f++)
  for (let b = 0; b < BANDS; b++) {
    const v = Math.max(lvl[f * BANDS + b], prev[b] * rel);
    prev[b] = v;
    out[f * BANDS + b] = Math.round(v * 255);
  }

const js =
  `/* Généré par scripts/audio-to-eq.mjs à partir de ${path.basename(src)} — ne pas modifier à la main. */\n` +
  `window.CV_EQ_DATA = ${JSON.stringify({
    source: path.basename(src),
    fps: FPS,
    bandes: BANDS,
    decalage: (cfg.audio && cfg.audio.decalage) || 0,
    valeurs: Buffer.from(out).toString("base64"),
  })};\n`;
fs.writeFileSync(path.join(root, "assets/eq-data.js"), js);
console.log(`✓ assets/eq-data.js : ${nFrames} images, ${(pcm.length / SR).toFixed(2)} s d'audio`);
console.log("  Lancer ensuite : node scripts/sync.mjs");
