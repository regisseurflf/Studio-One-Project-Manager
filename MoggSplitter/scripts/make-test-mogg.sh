#!/usr/bin/env bash
# Génère un .mogg SYNTHÉTIQUE (version 0x0A, en-tête de 64 octets + Ogg Vorbis 8 canaux, 3,5 s,
# une sinusoïde de 220·n Hz sur la n-ième entrée) pour tester sans fichier réel.
# Nécessite ffmpeg (libvorbis) et python3. Usage : scripts/make-test-mogg.sh [sortie.mogg]
set -euo pipefail
out="${1:-Tests/MoggKitTests/Fixtures/test8.mogg}"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
inputs=(); for i in 1 2 3 4 5 6 7 8; do inputs+=(-f lavfi -t 3.5 -i "sine=frequency=$((220*i)):sample_rate=44100"); done
ffmpeg -hide_banner -loglevel error -y "${inputs[@]}" \
  -filter_complex "[0:a][1:a][2:a][3:a][4:a][5:a][6:a][7:a]amerge=inputs=8[a]" -map "[a]" -c:a libvorbis -q:a 5 "$tmp/src.ogg"
python3 -I - "$tmp/src.ogg" "$out" <<'PY'
import struct, sys
ogg = open(sys.argv[1], 'rb').read()
hdr = bytearray(64); hdr[0] = 0x0A; struct.pack_into('<I', hdr, 4, len(hdr))
open(sys.argv[2], 'wb').write(bytes(hdr) + ogg)
PY
echo "écrit : $out"
