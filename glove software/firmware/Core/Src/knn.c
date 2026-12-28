/* Signova model on the glove. Same rules as model/knn/signova_knn.py and train_nn.py.
 * One sample = median over 0.5 s of 5 fingers, pitch and roll, taken when the hand is still.
 * It is compared as 8 numbers: 5 fingers from -1 (open) to 1 (bent), and the hand's direction.
 *   MODE_KNN: 3-NN only. The examples are compiled in (knn_model.h, from train_test_knn.py).
 *   MODE_NN:  small neural network + 3-NN together. The model is a file in flash (model.hex,
 *             from train_nn.py), see model_file.h. */
#include "signova.h"
#if SIGNOVA_MODE == MODE_KNN || SIGNOVA_MODE == MODE_NN
#include <math.h>
#include <string.h>
#include "knn.h"

#define RAD2DEG 57.29577951f

#if SIGNOVA_MODE == MODE_KNN
#include "knn_model.h"
#define MAX_CLASSES KNN_CLASSES
#define SAMPLE(i)   (KNN_X[i])
#define LABEL(i)    (KNN_Y[i])
#else
#include "model_file.h"
static const model_file_t *M = 0;            /* 0 until a valid model has been found */
static const char *names;
static const float *weights, *samples;
static const uint8_t *labels;
#define KNN_K            3
#define KNN_WINDOW       25                  /* readings in 0.5 s */
#define KNN_INPUTS       8
#define KNN_GYRO_STILL   (M->gyro_still)
#define KNN_FINGER_STILL (M->finger_still)
#define KNN_REJECT       (M->limit)
#define KNN_REST         (M->rest)
#define KNN_CLASSES      ((int)M->classes)
#define KNN_N            ((int)M->samples)
#define MAX_CLASSES      MODEL_MAX_CLASSES
#define SAMPLE(i)        (samples + KNN_INPUTS * (i))
#define LABEL(i)         (labels[i])
#endif

#define FEATURES 7
static float win[KNN_WINDOW][FEATURES];      /* last 0.5 s: 5 fingers, pitch, roll */
static float spin[KNN_WINDOW];               /* rotation speed of each reading, deg/s */
static int head = 0, count = 0;
static int armed = 0;                        /* 0: wait for movement first, so nothing is said at power-on */

static float median(float *v, int n) {       /* insertion sort, then the middle value */
    for (int i = 1; i < n; i++) {
        float t = v[i];
        int j = i - 1;
        while (j >= 0 && v[j] > t) { v[j + 1] = v[j]; j--; }
        v[j + 1] = t;
    }
    return v[n / 2];
}

static int still(void) {                     /* slow rotation and no finger moving, for 0.5 s */
    for (int i = 0; i < KNN_WINDOW; i++)
        if (spin[i] >= KNN_GYRO_STILL) return 0;
    for (int f = 0; f < 5; f++) {
        float lo = win[0][f], hi = win[0][f];
        for (int i = 1; i < KNN_WINDOW; i++) {
            if (win[i][f] < lo) lo = win[i][f];
            if (win[i][f] > hi) hi = win[i][f];
        }
        if (hi - lo > KNN_FINGER_STILL) return 0;
    }
    return 1;
}

/* The 7 numbers of a sample -> the 8 inputs of the network and the 3-NN. Pitch and roll are not
   compared directly: with the fingers straight up, roll is only noise. */
static void inputs(const float *x, float *z) {
    float pitch = x[5] / RAD2DEG, roll = x[6] / RAD2DEG;
    for (int i = 0; i < 5; i++) z[i] = 2.0f * x[i] - 1.0f;
    z[5] = -sinf(pitch);                     /* which way is up: fingertips, */
    z[6] = cosf(pitch) * sinf(roll);         /* thumb, */
    z[7] = cosf(pitch) * cosf(roll);         /* back of the hand */
}

/* Half the straight-line distance: a finger from open to bent counts 1, a 90 degree turn 0.7 */
static float dist(const float *a, const float *b) {
    float s = 0.0f;
    for (int i = 0; i < KNN_INPUTS; i++) { float d = a[i] - b[i]; s += d * d; }
    return 0.5f * sqrtf(s);
}

/* 3-NN: distance to every stored example, keep the 3 nearest, count their votes.
   Returns the winning sign; a tie goes to the nearest of the tied signs. */
static int three_nn(const float *z, int votes[MAX_CLASSES], float *nearest) {
    int idx[KNN_K];
    float best[KNN_K];
    for (int j = 0; j < KNN_K; j++) { idx[j] = 0; best[j] = 3.0e38f; }
    for (int i = 0; i < KNN_N; i++) {
        float d = dist(z, SAMPLE(i));
        if (d >= best[KNN_K - 1]) continue;
        int j = KNN_K - 1;                   /* keep the list sorted, nearest first */
        while (j > 0 && d < best[j - 1]) { best[j] = best[j - 1]; idx[j] = idx[j - 1]; j--; }
        best[j] = d;
        idx[j] = i;
    }
    int top = 0;
    for (int c = 0; c < KNN_CLASSES; c++) votes[c] = 0;
    for (int j = 0; j < KNN_K; j++)
        if (++votes[LABEL(idx[j])] > top) top = votes[LABEL(idx[j])];
    *nearest = best[0];
    for (int j = 0; j < KNN_K; j++)
        if (votes[LABEL(idx[j])] == top) return LABEL(idx[j]);
    return LABEL(idx[0]);
}

#if SIGNOVA_MODE == MODE_KNN
int Knn_Load(void) { return 1; }             /* compiled in, always there */
const char *Knn_Name(int label) { return (label >= 0 && label < KNN_CLASSES) ? KNN_NAMES[label] : "?"; }
const char *Knn_Note(void) { return "compiled in"; }

static void classify(const float *z, knn_result_t *r) {
    int votes[MAX_CLASSES];
    int sign = three_nn(z, votes, &r->nearest);
    r->votes = votes[sign];
    r->conf = 100 * r->votes / KNN_K;
    r->label = r->nearest > KNN_REJECT ? -1 : sign;   /* far from every example: unsure */
}

#else
static uint32_t crc32(const uint8_t *p, uint32_t n) {     /* same CRC-32 as Python's zlib */
    uint32_t c = 0xFFFFFFFFu;
    while (n--) {
        c ^= *p++;
        for (int k = 0; k < 8; k++) c = (c >> 1) ^ (0xEDB88320u & (0u - (c & 1u)));
    }
    return ~c;
}

/* Find the model in flash and check it completely before using it. */
int Knn_Load(void) {
    const uint8_t *base = (const uint8_t *)MODEL_ADDR;
    const model_file_t *m = (const model_file_t *)base;
    M = 0;
    Knn_Reset();
    if (m->magic != MODEL_MAGIC || m->version != MODEL_VERSION) return 0;
    if (m->bytes < sizeof *m || m->bytes > MODEL_MAX_BYTES) return 0;
    if (crc32(base + 12, m->bytes - 12) != m->crc) return 0;
    if (m->classes < 2 || m->classes > MODEL_MAX_CLASSES) return 0;
    if (m->samples < KNN_K || m->samples > MODEL_MAX_BYTES / (4 * KNN_INPUTS)) return 0;
    if (m->layers < 1 || m->layers > MODEL_MAX_LAYERS || m->size[0] != KNN_INPUTS || m->size[m->layers] != m->classes) return 0;
    uint32_t n_weights = 0;
    for (uint32_t l = 0; l < m->layers; l++) {
        if (m->size[l] > MODEL_MAX_WIDTH) return 0;
        n_weights += (m->size[l] + 1) * m->size[l + 1];
    }
    uint32_t labels_at = sizeof *m + MODEL_NAME_LEN * m->classes + 4 * n_weights + 4 * KNN_INPUTS * m->samples;
    if (labels_at + m->samples > m->bytes) return 0;
    names = (const char *)(base + sizeof *m);
    weights = (const float *)(base + sizeof *m + MODEL_NAME_LEN * m->classes);
    samples = weights + n_weights;
    labels = base + labels_at;
    for (uint32_t i = 0; i < m->samples; i++) if (labels[i] >= m->classes) return 0;
    for (uint32_t c = 0; c < m->classes; c++) if (names[MODEL_NAME_LEN * c + MODEL_NAME_LEN - 1]) return 0;
    if (m->note[sizeof m->note - 1]) return 0;           /* every text must end with a zero */
    M = m;
    return 1;
}

const char *Knn_Name(int label) { return (M && label >= 0 && label < KNN_CLASSES) ? names + MODEL_NAME_LEN * label : "?"; }
const char *Knn_Note(void) { return M ? M->note : "none"; }

/* Neural network: each layer is weights x inputs + bias, with ReLU between layers and softmax
   at the end, so p[] holds one confidence per sign and they add up to 1. */
static void network(const float *z, float *p) {
    static float a[MODEL_MAX_WIDTH], b[MODEL_MAX_WIDTH];
    memcpy(a, z, KNN_INPUTS * sizeof a[0]);
    const float *w = weights;
    for (uint32_t l = 0; l < M->layers; l++) {
        uint32_t in = M->size[l], out = M->size[l + 1];
        const float *bias = w + in * out;
        for (uint32_t o = 0; o < out; o++) {
            float s = bias[o];
            for (uint32_t i = 0; i < in; i++) s += *w++ * a[i];
            b[o] = (l + 1 < M->layers && s < 0.0f) ? 0.0f : s;        /* ReLU, not on the last layer */
        }
        memcpy(a, b, out * sizeof a[0]);
        w = bias + out;
    }
    float top = a[0], sum = 0.0f;
    for (int c = 1; c < KNN_CLASSES; c++) if (a[c] > top) top = a[c];
    for (int c = 0; c < KNN_CLASSES; c++) { p[c] = expf(a[c] - top); sum += p[c]; }
    for (int c = 0; c < KNN_CLASSES; c++) p[c] /= sum;
}

/* The network and the 3-NN vote together; the sign with the best score wins. The glove stays
   silent when the score is low or when no stored example is near this hand shape. */
static void classify(const float *z, knn_result_t *r) {
    int votes[MAX_CLASSES], sign = 0;
    float p[MAX_CLASSES];
    three_nn(z, votes, &r->nearest);
    network(z, p);
    for (int c = 0; c < KNN_CLASSES; c++) {
        p[c] = (1.0f - M->knn_share) * p[c] + M->knn_share * votes[c] / KNN_K;
        if (p[c] > p[sign]) sign = c;
    }
    r->votes = votes[sign];
    r->conf = (int)(100.0f * p[sign] + 0.5f);
    r->label = (p[sign] < M->min_score || r->nearest > KNN_REJECT) ? -1 : sign;
}
#endif

/* Forget the last readings and wait for movement before the next decision */
void Knn_Reset(void) { head = count = armed = 0; }

int Knn_Push(const float *s, knn_result_t *r) {
#if SIGNOVA_MODE == MODE_NN
    if (!M) return 0;                        /* no model in flash yet */
#endif
    float *w = win[head];
    for (int f = 0; f < 5; f++) w[f] = s[f];
    w[5] = atan2f(-s[5], sqrtf(s[6] * s[6] + s[7] * s[7])) * RAD2DEG;  /* pitch */
    w[6] = atan2f(s[6], s[7]) * RAD2DEG;                               /* roll */
    spin[head] = sqrtf(s[8] * s[8] + s[9] * s[9] + s[10] * s[10]);
    head = (head + 1) % KNN_WINDOW;
    if (count < KNN_WINDOW && ++count < KNN_WINDOW) return 0;          /* still filling the window */
    if (!still()) { armed = 1; return 0; }
    if (!armed) return 0;                    /* one decision per hold: wait for movement first */
    armed = 0;
    float x[FEATURES], z[KNN_INPUTS], col[KNN_WINDOW];
    for (int f = 0; f < FEATURES; f++) {
        for (int i = 0; i < KNN_WINDOW; i++) col[i] = win[i][f];
        x[f] = median(col, KNN_WINDOW);
    }
    inputs(x, z);
    classify(z, r);
    return 1;
}

int Knn_IsRest(int label) {
#if SIGNOVA_MODE == MODE_NN
    if (!M) return 0;
#endif
    return label >= 0 && label == KNN_REST;
}
int Knn_K(void) { return KNN_K; }
#endif
