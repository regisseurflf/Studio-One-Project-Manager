/*
 * Égaliseur — hauteur des 34 barres en fonction du temps t (secondes).
 *
 * Deux sources possibles :
 *  1. Audio réel : si assets/eq-data.js existe (généré par scripts/audio-to-eq.mjs),
 *     les barres suivent l'énergie de la voix, image par image.
 *  2. Simulation (par défaut) : un flux de syllabes tiré au sort (graine fixe, donc
 *     identique à chaque rendu), avec formants de voyelle, sifflantes, déclinaison
 *     des phrases, respirations, et une balistique de VU-mètre (montée rapide,
 *     retombée lente). Actif uniquement entre « debut » et « fin » de chaque chapitre.
 *
 * Tout est une fonction pure de t : aucune dépendance à l'image précédente.
 */
(function () {
  const N = 34;

  function mulberry32(seed) {
    let a = seed >>> 0;
    return function () {
      a = (a + 0x6d2b79f5) >>> 0;
      let t = a;
      t = Math.imul(t ^ (t >>> 15), t | 1);
      t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
      return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
    };
  }
  const smooth = (e0, e1, x) => {
    const u = Math.min(1, Math.max(0, (x - e0) / (e1 - e0)));
    return u * u * (3 - 2 * u);
  };
  const gauss = (x, mu, sig) => Math.exp(-0.5 * ((x - mu) / sig) ** 2);

  // Bruit de valeur lissé (déterministe) : une table par barre.
  function makeNoise(rand) {
    const L = 4096;
    const tables = [];
    for (let i = 0; i < N; i++) {
      const tab = new Float32Array(L);
      for (let k = 0; k < L; k++) tab[k] = rand();
      tables.push(tab);
    }
    return function (i, x) {
      const tab = tables[i];
      const k = Math.floor(x);
      const f = x - k;
      const a = tab[((k % L) + L) % L];
      const b = tab[(((k + 1) % L) + L) % L];
      const s = f * f * (3 - 2 * f);
      return a + (b - a) * s;
    };
  }

  // Génère les syllabes d'un chapitre parlé entre s et f.
  function genSyllabes(s, f, rand) {
    const syl = [];
    let t = s + 0.04;
    while (t < f - 0.12) {
      // Une phrase : 1,8 à 4,5 s, déclinaison d'intensité du début à la fin.
      const phraseLen = 1.8 + rand() * 2.7;
      const pStart = t;
      const pEnd = Math.min(f - 0.1, t + phraseLen);
      const pAmp = 0.82 + rand() * 0.18;
      while (t < pEnd) {
        // Un mot : 1 à 3 syllabes.
        const nSyl = 1 + Math.floor(rand() * rand() * 3.6);
        for (let k = 0; k < nSyl && t < pEnd; k++) {
          const d = 0.13 + rand() * 0.15;
          const prog = (t - pStart) / Math.max(0.5, pEnd - pStart);
          const decl = 1 - 0.38 * prog;
          const stress = k === 0 ? 1 : 0.8;
          syl.push({
            t0: t,
            d,
            a: pAmp * decl * stress * (0.6 + rand() * 0.4),
            f1: 2 + rand() * 5.5, // premier formant (graves)
            f2: 9 + rand() * 13, // deuxième formant (médiums)
            f2g: 0.45 + rand() * 0.4,
            fric: rand() < 0.28 ? 0.45 + rand() * 0.45 : 0, // sifflante en attaque
            fc: 24 + rand() * 8,
          });
          t += d;
        }
        if (rand() < 0.35) t += 0.03 + rand() * 0.06; // petite coupure entre mots
      }
      t = pEnd + 0.18 + rand() * 0.3; // respiration entre phrases
    }
    return syl;
  }

  // Enveloppe d'une syllabe (x = 0 au début, 1 à la fin) : attaque nette, décroissance.
  function pulse(x) {
    if (x < -0.12 || x > 1.4) return 0;
    if (x < 0.18) return smooth(-0.12, 0.18, x);
    return Math.pow(1 - smooth(0.18, 1.4, x), 1.4);
  }
  function fricPulse(x) {
    if (x < -0.12 || x > 0.38) return 0;
    return x < 0.06 ? smooth(-0.12, 0.06, x) : 1 - smooth(0.06, 0.38, x);
  }

  function build(cfg) {
    const E = cfg.egaliseur;
    const rand = mulberry32(E.graine * 2654435761);
    const noise = makeNoise(rand);
    const ch = cfg.chapitres;
    const speakStart = Math.max(ch[0].debut, cfg.intro.egaliseur + 0.25);

    const segments = ch.map((c, i) => {
      const s = i === 0 ? speakStart : c.debut;
      return { s, f: c.fin, syl: genSyllabes(s, c.fin, rand) };
    });
    const all = segments.flatMap((g) => g.syl);

    // Profil de base (léger « tilt » : la voix a plus d'énergie dans les graves).
    const tilt = [];
    for (let i = 0; i < N; i++) tilt.push(0.18 * Math.exp(-i / 9) + 0.04);

    function gate(t) {
      let g = 0;
      for (const seg of segments) {
        const v = smooth(seg.s - 0.02, seg.s + E.montee, t) * (1 - smooth(seg.f - 0.1, seg.f + E.retombee, t));
        if (v > g) g = v;
      }
      return g;
    }

    // Recherche binaire de la première syllabe pouvant contribuer à t.
    function firstIdx(t) {
      let lo = 0,
        hi = all.length;
      while (lo < hi) {
        const m = (lo + hi) >> 1;
        if (all[m].t0 + all[m].d * 1.4 < t) lo = m + 1;
        else hi = m;
      }
      return lo;
    }

    function raw(t, out) {
      for (let i = 0; i < N; i++) out[i] = 0;
      const g = gate(t);
      if (g <= 0.001) return 0;
      for (let k = firstIdx(t); k < all.length; k++) {
        const s = all[k];
        if (s.t0 - s.d * 0.12 > t) break;
        const x = (t - s.t0) / s.d;
        const p = pulse(x) * s.a;
        const fp = s.fric ? fricPulse(x) * s.fric * s.a : 0;
        if (p <= 0 && fp <= 0) continue;
        for (let i = 0; i < N; i++) {
          const vowel = gauss(i, s.f1, 2.4) + s.f2g * gauss(i, s.f2, 3.2) + tilt[i] * 2.2;
          const sib = fp ? gauss(i, s.fc, 4.5) * 0.9 : 0;
          out[i] += p * vowel + fp * sib;
        }
      }
      for (let i = 0; i < N; i++) {
        // Scintillement propre à chaque barre (~13 Hz).
        const j = 0.72 + 0.56 * noise(i, t * 13 + i * 37.1);
        out[i] *= g * j;
      }
      return g;
    }

    const tmp = new Float32Array(N);
    const acc = new Float32Array(N);
    const REL = 0.11; // constante de retombée (s)
    const STEPS = 6,
      DT = 1 / 60;

    function niveaux(t) {
      // Balistique : max des valeurs récentes, atténuées exponentiellement.
      for (let i = 0; i < N; i++) acc[i] = 0;
      let g = 0;
      for (let j = 0; j < STEPS; j++) {
        const gj = raw(t - j * DT, tmp);
        if (j === 0) g = gj;
        const w = Math.exp(-(j * DT) / REL);
        for (let i = 0; i < N; i++) if (tmp[i] * w > acc[i]) acc[i] = tmp[i] * w;
      }
      // Compression douce : les crêtes approchent 1 sans saturer.
      for (let i = 0; i < N; i++) acc[i] = 1 - Math.exp(-2.0 * acc[i]);
      return acc;
    }

    // Données audio réelles (facultatives).
    const data = window.CV_EQ_DATA || null;
    let bytes = null;
    if (data) {
      const bin = atob(data.valeurs);
      bytes = new Uint8Array(bin.length);
      for (let k = 0; k < bin.length; k++) bytes[k] = bin.charCodeAt(k);
    }
    function niveauxAudio(t) {
      const tt = t - (data.decalage || 0);
      const nf = bytes.length / N;
      const fi = tt * data.fps;
      const k = Math.floor(fi);
      const f = fi - k;
      for (let i = 0; i < N; i++) {
        const a = k >= 0 && k < nf ? bytes[k * N + i] / 255 : 0;
        const b = k + 1 >= 0 && k + 1 < nf ? bytes[(k + 1) * N + i] / 255 : 0;
        acc[i] = a + (b - a) * f;
      }
      return acc;
    }

    const out = new Array(N);
    return {
      source: data ? "audio" : "simulation",
      // Hauteurs en pixels (entiers) à l'instant t.
      hauteurs(t) {
        const appear = smooth(cfg.intro.egaliseur, cfg.intro.egaliseur + 0.35, t);
        const lv = data ? niveauxAudio(t) : niveaux(t);
        for (let i = 0; i < N; i++) {
          // Repos « presque à plat » avec un très léger frémissement.
          const rest = E.hauteurRepos + 2 * noise(i, t * 4 + 900);
          const h = rest + (E.hauteurMax - rest) * lv[i];
          out[i] = Math.round(Math.min(E.hauteurMax, h) * appear);
        }
        return out;
      },
    };
  }

  window.CVEgaliseur = { build, N };
})();
