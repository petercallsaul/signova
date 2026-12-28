/* Signova model on the glove: 3-NN (MODE_KNN), or neural network + 3-NN (MODE_NN). */
#ifndef KNN_H
#define KNN_H
#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    int label;      /* index of the sign, or -1 when unsure */
    int conf;       /* confidence in %: 3-NN votes alone, or network and votes together */
    int votes;      /* how many of the 3 nearest examples voted for this sign */
    float nearest;  /* distance to the nearest stored example */
} knn_result_t;

int Knn_Load(void);              /* find and check the model; 0 when there is none */
void Knn_Reset(void);            /* after a calibration: wait for a new movement */
/* Feed one 50 Hz reading (the 11 values of sv_sample). Returns 1 when the hand has just
   become still after moving and a decision was made, otherwise 0. */
int Knn_Push(const float *s, knn_result_t *r);
const char *Knn_Name(int label);
const char *Knn_Note(void);      /* which model this is */
int Knn_IsRest(int label);
int Knn_K(void);

#ifdef __cplusplus
}
#endif
#endif
