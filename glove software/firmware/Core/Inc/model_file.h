/* The trained model is a separate file in flash (model.hex, written by train_nn.py), so it can be
 * replaced without building the firmware again. Little-endian, everything 4-byte aligned:
 *   header | names (16 chars each) | weights and biases of each layer | samples (8 floats each) | labels (1 byte each)
 */
#ifndef MODEL_FILE_H
#define MODEL_FILE_H
#include <stdint.h>

#ifndef MODEL_ADDR
#define MODEL_ADDR        0x08020000u   /* flash sector 5: far above the firmware, erased on its own */
#endif
#define MODEL_MAX_BYTES   0x20000u      /* one 128 KB sector */
#define MODEL_MAGIC       0x564E4753u   /* "SGNV" */
#define MODEL_VERSION     2u
#define MODEL_NAME_LEN    16
#define MODEL_MAX_CLASSES 40
#define MODEL_MAX_WIDTH   64
#define MODEL_MAX_LAYERS  5

typedef struct {
    uint32_t magic, bytes, crc, version;     /* crc: CRC-32 of everything after this field */
    uint32_t classes, samples, layers;       /* layers = number of weight tables */
    int32_t  rest;                           /* class that is never spoken, -1 if none */
    uint32_t size[MODEL_MAX_LAYERS + 1];     /* 8 inputs, hidden layers, classes */
    float gyro_still, finger_still;          /* when the hand counts as still */
    float limit;                             /* nearest sample farther than this: unsure */
    float min_score;                         /* best score lower than this: unsure */
    float knn_share;                         /* score = (1 - share) x network + share x 3-NN votes */
    char note[64];                           /* where and when it was trained */
} model_file_t;

#endif
