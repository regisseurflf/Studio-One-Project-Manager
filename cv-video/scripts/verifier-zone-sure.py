#!/usr/bin/env python3
"""Vérifie qu'aucun pixel non-fond ne sort de la zone sûre (y = 250 → 1500).

Usage : python3 scripts/verifier-zone-sure.py renders/cv.mp4 0.5 2 13 ...
Extrait chaque instant avec ffmpeg, puis mesure la boîte englobante du contenu.
"""
import subprocess, sys, tempfile, os
from PIL import Image

FOND = (22, 22, 24)  # #161618
Y_MIN, Y_MAX = 250, 1500

def boite(path):
    im = Image.open(path).convert("RGB")
    w, h = im.size
    px = im.load()
    ys, xs = [], []
    for y in range(h):
        for x in range(0, w, 2):
            p = px[x, y]
            if abs(p[0]-FOND[0]) + abs(p[1]-FOND[1]) + abs(p[2]-FOND[2]) > 24:
                ys.append(y); xs.append(x)
    return (min(xs), min(ys), max(xs), max(ys)) if ys else None

video, temps = sys.argv[1], sys.argv[2:]
outdir = tempfile.mkdtemp(prefix="zone-sure-")
ok = True
for t in temps:
    png = os.path.join(outdir, f"t{float(t):07.2f}.png")
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-ss", t, "-i", video, "-frames:v", "1", png], check=True)
    b = boite(png)
    dedans = b is None or (b[1] >= Y_MIN and b[3] <= Y_MAX)
    ok &= dedans
    print(f"{'✓' if dedans else '✗'} t={float(t):7.2f}s  contenu : {b if b else 'vide'}  -> {png}")
print("Zone sûre respectée" if ok else "DÉPASSEMENT de la zone sûre")
sys.exit(0 if ok else 1)
