// Prototype CLI : valide la chaîne .mogg -> Ogg -> décodage -> WAV mono/stéréo avant l'UI.
// Build (Linux/macOS), depuis ce dossier :
//   cc -O2 -I../Sources/CStbVorbis/include -o mogg2wav mogg2wav.c ../Sources/CStbVorbis/cmogg.c ../Sources/CStbVorbis/stb_vorbis.c -lm
#include "cmogg.h"
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void put32(unsigned char *p, uint32_t v) { p[0]=v; p[1]=v>>8; p[2]=v>>16; p[3]=v>>24; }
static void put16(unsigned char *p, uint16_t v) { p[0]=v; p[1]=v>>8; }

static void wav_header(unsigned char h[44], int ch, uint32_t rate, int bits, uint32_t data_bytes) {
    memcpy(h, "RIFF", 4); put32(h+4, 36 + data_bytes); memcpy(h+8, "WAVEfmt ", 8);
    put32(h+16, 16); put16(h+20, 1); put16(h+22, ch); put32(h+24, rate);
    put32(h+28, rate * ch * bits / 8); put16(h+32, ch * bits / 8); put16(h+34, bits);
    memcpy(h+36, "data", 4); put32(h+40, data_bytes);
}

int main(int argc, char **argv) {
    if (argc < 3) { fprintf(stderr, "usage: %s in.mogg outdir [--bits 16|24] [--stereo]\n", argv[0]); return 2; }
    int bits = 24, stereo = 0;
    for (int i = 3; i < argc; i++) {
        if (!strcmp(argv[i], "--bits") && i+1 < argc) bits = atoi(argv[++i]);
        else if (!strcmp(argv[i], "--stereo")) stereo = 1;
    }
    if (bits != 16 && bits != 24) { fprintf(stderr, "bits doit valoir 16 ou 24\n"); return 2; }

    FILE *f = fopen(argv[1], "rb");
    if (!f) { perror("ouverture"); return 1; }
    unsigned char hd[8];
    if (fread(hd, 1, 8, f) != 8) { fprintf(stderr, "fichier trop court\n"); return 1; }
    fclose(f);
    if (hd[0] != 0x0A) {
        fprintf(stderr, hd[0] >= 0x0B && hd[0] <= 0x11 ? "fichier chiffre (version 0x%02X)\n" : "version 0x%02X non supportee\n", hd[0]);
        return 1;
    }
    uint32_t offset = hd[4] | hd[5]<<8 | hd[6]<<16 | (uint32_t)hd[7]<<24;
    printf("version 0x0A, offset Ogg = %u\n", offset);

    int err; mogg_decoder *d = mogg_open(argv[1], offset, &err);
    if (!d) { fprintf(stderr, "Ogg invalide (code %d)\n", err); return 1; }
    int ch = mogg_channels(d); uint32_t rate = mogg_sample_rate(d); uint64_t total = mogg_total_frames(d);
    printf("%d canaux, %u Hz, %llu frames (%.3f s)\n", ch, rate, (unsigned long long)total, (double)total / rate);

    int nout = stereo ? (ch + 1) / 2 : ch;
    int *ochan = calloc(nout, sizeof(int)); FILE **out = calloc(nout, sizeof(FILE*));
    for (int i = 0; i < nout; i++) {
        ochan[i] = stereo ? (i*2+1 < ch ? 2 : 1) : 1;
        char path[1024]; snprintf(path, sizeof path, "%s/piste_%02d.wav", argv[2], i+1);
        out[i] = fopen(path, "wb");
        if (!out[i]) { perror(path); return 1; }
        unsigned char h[44]; wav_header(h, ochan[i], rate, bits, 0); fwrite(h, 1, 44, out[i]);
    }

    enum { CHUNK = 4096 };
    float *buf = malloc(sizeof(float) * CHUNK * ch);
    uint64_t frames = 0; int n;
    while ((n = mogg_read(d, buf, CHUNK)) > 0) {
        for (int o = 0; o < nout; o++) for (int k = 0; k < n; k++) for (int c = 0; c < ochan[o]; c++) {
            float x = buf[k*ch + (stereo ? o*2 : o) + c];
            if (x > 1.f) x = 1.f;
            if (x < -1.f) x = -1.f;
            if (bits == 16) { int v = (int)lrintf(x * 32768.f); if (v > 32767) v = 32767; unsigned char b[2]; put16(b, (uint16_t)(int16_t)v); fwrite(b, 1, 2, out[o]); }
            else { int v = (int)lrintf(x * 8388608.f); if (v > 8388607) v = 8388607; unsigned char b[3] = { v, v>>8, v>>16 }; fwrite(b, 1, 3, out[o]); }
        }
        frames += n;
    }
    if (mogg_failed(d)) { fprintf(stderr, "ERREUR de decodage apres %llu frames\n", (unsigned long long)frames); return 1; }
    for (int i = 0; i < nout; i++) {
        uint32_t bytes = (uint32_t)(frames * ochan[i] * bits / 8);
        unsigned char h[44]; wav_header(h, ochan[i], rate, bits, bytes);
        rewind(out[i]); fwrite(h, 1, 44, out[i]); fclose(out[i]);
    }
    if (!mogg_stream_complete(d)) fprintf(stderr, "AVERTISSEMENT : flux Ogg tronque (pas de page de fin) - resultat partiel\n");
    printf("%llu frames decodees -> %d fichiers\n", (unsigned long long)frames, nout);
    mogg_close(d); return 0;
}
