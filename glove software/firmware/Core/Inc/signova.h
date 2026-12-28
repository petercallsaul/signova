/* Signova glove firmware - "Black Pill" board, STM32F401CCU6 or STM32F411CEU6
 * Pins (from the roadmap): flex PA1,PA2,PA3,PA6,PB0 (ADC1 IN1,2,3,6,8), battery PB1 (IN9),
 * MPU-6050 on I2C1 PB6 (SCL)/PB7 (SDA) at 0x68 or 0x69, HC-05 on USART1 PA9/PA10 9600 baud,
 * KEY button PA0 (low = pressed), LED PC13 (low = on), TIM2 interrupt at 50 Hz.
 */
#ifndef SIGNOVA_H
#define SIGNOVA_H
#ifdef __cplusplus
extern "C" {
#endif
#include "main.h"

/* ---- modes ---- */
#define MODE_COLLECT 1   /* only streams CSV over USB (also for the Edge Impulse data forwarder) */
#define MODE_INFER   2   /* Edge Impulse model (ei_glue.cpp), words to the phone */
#define MODE_KNN     3   /* 3-NN alone, compiled in (knn_model.h), words to the phone */
#define MODE_NN      4   /* streams CSV AND recognises: network + 3-NN from model.hex, words to the phone */
#ifndef SIGNOVA_MODE
#define SIGNOVA_MODE MODE_NN      /* records without a model too, so it never has to be rebuilt */
#endif

#define SIGNOVA_VERSION 5          /* sent to the PC, which installs its own firmware when this is older */
#define N_FLEX      5
#define N_AXES      11     /* 5 flex + accX accY accZ + gyrX gyrY gyrZ (same order as training!) */
#define SAMPLE_HZ   50

void Signova_Init(void);                 /* call once after MX_..._Init() */
void Signova_Loop(void);                 /* call in while(1) */
void Signova_Tick50Hz(void);             /* call from the TIM2 interrupt callback */
float Signova_BatteryVolts(void);        /* battery voltage from PB1 */

#ifdef __cplusplus
}
#endif
#endif
