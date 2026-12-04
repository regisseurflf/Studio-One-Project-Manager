// Fine couche C au-dessus de stb_vorbis (domaine public) : ouvre un flux Ogg Vorbis
// à un offset donné d'un fichier et le décode en float entrelacé.
#ifndef CMOGG_H
#define CMOGG_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct mogg_decoder mogg_decoder;

#define MOGG_OK           0
#define MOGG_ERR_OPEN    1   // fichier illisible
#define MOGG_ERR_NOT_OGG 2   // pas de signature "OggS" à l'offset
#define MOGG_ERR_INVALID 3   // flux Ogg/Vorbis corrompu ou non supporté
#define MOGG_ERR_CHANNELS 4  // trop de canaux pour le décodeur

// Ouvre le flux commençant à `offset`. Retourne NULL et renseigne *error en cas d'échec.
mogg_decoder *mogg_open(const char *path, uint64_t offset, int *error);

int      mogg_channels(const mogg_decoder *d);
uint32_t mogg_sample_rate(const mogg_decoder *d);
// Nombre total de frames (échantillons par canal) selon le flux Ogg ; 0 si inconnu.
uint64_t mogg_total_frames(const mogg_decoder *d);

// Non nul si la dernière page Ogg du fichier porte le drapeau de fin de flux (EOS).
// Zéro = fichier probablement tronqué : le décodage donnera un résultat partiel sans erreur.
int mogg_stream_complete(const mogg_decoder *d);

// Décode jusqu'à max_frames frames dans buf (entrelacé, mogg_channels() floats par frame).
// Retourne le nombre de frames décodées ; 0 = fin du flux ou erreur (voir mogg_failed).
int mogg_read(mogg_decoder *d, float *buf, int max_frames);
// Non nul si la dernière lecture a échoué avant la fin normale du flux.
int mogg_failed(const mogg_decoder *d);

void mogg_close(mogg_decoder *d);

#ifdef __cplusplus
}
#endif
#endif
