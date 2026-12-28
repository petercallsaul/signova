/* Signova: runs the Edge Impulse model on the glove (MODE_INFER only).
 * Window 1500 ms at 50 Hz = 75 samples x 11 axes. A new classification every 250 ms.
 * A word is sent to the phone only when the same sign wins 2 windows in a row with
 * at least 80% confidence, and never twice within 1 s (so one sign = one word).
 */
#include "signova.h"
#if SIGNOVA_MODE == MODE_INFER
#include <string.h>
#include <stdio.h>
#include "edge-impulse-sdk/classifier/ei_run_classifier.h"

extern "C" void uart_send(const char *s);

#define WIN   EI_CLASSIFIER_RAW_SAMPLE_COUNT          /* 75 */
#define AXES  EI_CLASSIFIER_RAW_SAMPLES_PER_FRAME     /* must be 11 */
#define STEP  (SAMPLE_HZ / 4)                         /* classify every 250 ms */
#define MIN_CONF 0.80f
#define COOLDOWN_MS 1000

static float ring[WIN * AXES];
static float window[WIN * AXES];
static int head = 0, filled = 0, since = 0;
static char last_label[32] = "", cand[32] = "";
static int cand_count = 0;
static uint32_t last_sent = 0;

extern "C" void Infer_Init(void) {
    static_assert(AXES == N_AXES, "Model axes must match the firmware's 11 axes");
    memset(ring, 0, sizeof ring);
}

static void classify(void) {
    /* unroll the ring buffer, oldest sample first */
    for (int i = 0; i < WIN; i++)
        memcpy(&window[i * AXES], &ring[((head + i) % WIN) * AXES], AXES * sizeof(float));

    signal_t sig;
    numpy::signal_from_buffer(window, WIN * AXES, &sig);
    ei_impulse_result_t res = {0};
    uint32_t t0 = HAL_GetTick();
    if (run_classifier(&sig, &res, false) != EI_IMPULSE_OK) return;
    uint32_t dt = HAL_GetTick() - t0;

    int best = 0;
    for (int i = 1; i < EI_CLASSIFIER_LABEL_COUNT; i++)
        if (res.classification[i].value > res.classification[best].value) best = i;
    const char *lab = res.classification[best].label;
    float conf = res.classification[best].value;

    if (conf < MIN_CONF || strcmp(lab, "IDLE") == 0) { cand_count = 0; last_label[0] = 0; return; }
    if (strcmp(lab, cand) == 0) cand_count++; else { strncpy(cand, lab, 31); cand_count = 1; }

    if (cand_count >= 2 && strcmp(lab, last_label) != 0 && HAL_GetTick() - last_sent > COOLDOWN_MS) {
        char msg[64];
        /* WORD:<sign>:<confidence %>:<inference ms>  e.g. WORD:WATER:93:41 */
        snprintf(msg, sizeof msg, "WORD:%s:%d:%lu\n", lab, (int)(conf * 100), (unsigned long)dt);
        uart_send(msg);
        strncpy(last_label, lab, 31);
        last_sent = HAL_GetTick();
    }
}

extern "C" void Infer_Push(const float *s) {
    memcpy(&ring[head * AXES], s, AXES * sizeof(float));
    head = (head + 1) % WIN;
    if (filled < WIN) { filled++; return; }
    if (++since >= STEP) { since = 0; classify(); }
}
#endif
