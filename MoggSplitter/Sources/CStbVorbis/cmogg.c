#define STB_VORBIS_HEADER_ONLY
#include "stb_vorbis.c"   // déclarations seulement ; l'implémentation est dans stb_vorbis.c
#undef STB_VORBIS_HEADER_ONLY

#include "cmogg.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

struct mogg_decoder {
    stb_vorbis *v;
    int channels;
    uint32_t sample_rate;
    uint64_t total_frames;
    int failed;
    int complete;
};

// Cherche la dernière page Ogg dans la fin du fichier et teste son drapeau EOS (0x04).
static int tail_has_eos(FILE *f, off_t size, uint64_t offset) {
    enum { TAIL = 65536 };
    off_t start = size - TAIL;
    if (start < (off_t)offset) start = (off_t)offset;
    size_t len = (size_t)(size - start);
    unsigned char *b = (unsigned char *)malloc(len);
    if (!b) return 1;   // en cas de doute, ne pas alarmer
    int result = 0;
    if (fseeko(f, start, SEEK_SET) == 0 && fread(b, 1, len, f) == len) {
        for (size_t i = len >= 27 ? len - 27 + 1 : 0; i-- > 0; ) {
            if (b[i] == 'O' && b[i+1] == 'g' && b[i+2] == 'g' && b[i+3] == 'S' && b[i+4] == 0) {
                result = (b[i+5] & 0x04) != 0;
                break;
            }
        }
    }
    free(b);
    return result;
}

mogg_decoder *mogg_open(const char *path, uint64_t offset, int *error) {
    int dummy;
    if (!error) error = &dummy;
    *error = MOGG_OK;

    FILE *f = fopen(path, "rb");
    if (!f) { *error = MOGG_ERR_OPEN; return NULL; }

    if (fseeko(f, 0, SEEK_END) != 0) { fclose(f); *error = MOGG_ERR_OPEN; return NULL; }
    off_t size = ftello(f);
    if (size < 0 || (uint64_t)size <= offset) { fclose(f); *error = MOGG_ERR_NOT_OGG; return NULL; }
    int complete = tail_has_eos(f, size, offset);
    if (fseeko(f, (off_t)offset, SEEK_SET) != 0) { fclose(f); *error = MOGG_ERR_OPEN; return NULL; }

    int err = 0;
    // stb_vorbis prend possession de f (fermé par stb_vorbis_close) et lit à partir de la position courante.
    stb_vorbis *v = stb_vorbis_open_file_section(f, 1, &err, NULL, (unsigned int)((uint64_t)size - offset));
    if (!v) {
        switch (err) {
            case VORBIS_file_open_failure: *error = MOGG_ERR_OPEN; break;
            case VORBIS_missing_capture_pattern: *error = MOGG_ERR_NOT_OGG; break;
            case VORBIS_too_many_channels: *error = MOGG_ERR_CHANNELS; break;
            default: *error = MOGG_ERR_INVALID; break;
        }
        return NULL;   // stb_vorbis a déjà fermé f (close_on_free)
    }

    mogg_decoder *d = (mogg_decoder *)calloc(1, sizeof *d);
    if (!d) { stb_vorbis_close(v); *error = MOGG_ERR_INVALID; return NULL; }
    stb_vorbis_info info = stb_vorbis_get_info(v);
    d->v = v;
    d->channels = info.channels;
    d->sample_rate = info.sample_rate;
    d->total_frames = stb_vorbis_stream_length_in_samples(v);
    d->complete = complete;
    return d;
}

int      mogg_channels(const mogg_decoder *d)     { return d->channels; }
uint32_t mogg_sample_rate(const mogg_decoder *d)  { return d->sample_rate; }
uint64_t mogg_total_frames(const mogg_decoder *d) { return d->total_frames; }
int      mogg_failed(const mogg_decoder *d)       { return d->failed; }
int      mogg_stream_complete(const mogg_decoder *d) { return d->complete; }

int mogg_read(mogg_decoder *d, float *buf, int max_frames) {
    int n = stb_vorbis_get_samples_float_interleaved(d->v, d->channels, buf, max_frames * d->channels);
    if (n == 0) {
        int e = stb_vorbis_get_error(d->v);
        d->failed = (e != VORBIS__no_error && e != VORBIS_need_more_data);
        // VORBIS_need_more_data n'arrive qu'en mode push ; fin de fichier normale = pas d'erreur
    }
    return n;
}

void mogg_close(mogg_decoder *d) {
    if (!d) return;
    stb_vorbis_close(d->v);
    free(d);
}
