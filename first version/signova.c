/* Signova glove firmware: sensor reading, calibration, data streaming, word sending. */
#include "signova.h"
#include <stdio.h>
#include <string.h>
#include <math.h>
#include "usbd_cdc_if.h"

extern ADC_HandleTypeDef hadc1;
extern I2C_HandleTypeDef hi2c1;
extern UART_HandleTypeDef huart1;

/* ADC1 scan order set in CubeMX: IN1, IN2, IN3, IN6, IN8 (flex), IN9 (battery) */
static volatile uint16_t adc_buf[6];

/* calibration: flex sensor resistance rises when bent, so the ADC value FALLS when bent */
static float flat_raw[N_FLEX] = {3000, 3000, 3000, 3000, 3000};   /* defaults until calibrated */
static float fist_raw[N_FLEX] = {1800, 1800, 1800, 1800, 1800};
static float gyro_off[3] = {0, 0, 0};

static volatile uint8_t tick = 0;
float sv_sample[N_AXES];          /* latest calibrated sample, read by the inference code */

#define MPU_ADDR (0x68 << 1)

/* ---------------- low level ---------------- */
static void led(int on) { HAL_GPIO_WritePin(GPIOC, GPIO_PIN_13, on ? GPIO_PIN_RESET : GPIO_PIN_SET); }
static int  key_pressed(void) { return HAL_GPIO_ReadPin(GPIOA, GPIO_PIN_0) == GPIO_PIN_RESET; }

static void mpu_write(uint8_t reg, uint8_t val) {
    HAL_I2C_Mem_Write(&hi2c1, MPU_ADDR, reg, 1, &val, 1, 10);
}
static void mpu_init(void) {
    mpu_write(0x6B, 0x00);   /* PWR_MGMT_1: wake up */
    HAL_Delay(50);
    mpu_write(0x1A, 0x03);   /* CONFIG: digital low-pass ~44 Hz */
    mpu_write(0x1B, 0x08);   /* GYRO_CONFIG: +-500 deg/s  -> 65.5 LSB per deg/s */
    mpu_write(0x1C, 0x08);   /* ACCEL_CONFIG: +-4 g       -> 8192 LSB per g */
}
static int mpu_read(float acc_g[3], float gyr_dps[3]) {
    uint8_t b[14];
    if (HAL_I2C_Mem_Read(&hi2c1, MPU_ADDR, 0x3B, 1, b, 14, 10) != HAL_OK) return 0;
    for (int i = 0; i < 3; i++) {
        acc_g[i]   = (int16_t)(b[2*i] << 8 | b[2*i+1]) / 8192.0f;
        gyr_dps[i] = (int16_t)(b[8+2*i] << 8 | b[8+2*i+1]) / 65.5f - gyro_off[i];
    }
    return 1;
}

static float clamp01(float v) { return v < 0 ? 0 : (v > 1 ? 1 : v); }

/* Read everything once and fill sv_sample[] (flex 0..1, accel in g, gyro in deg/s) */
static void read_sample(void) {
    float a[3], g[3];
    for (int i = 0; i < N_FLEX; i++) {
        float span = flat_raw[i] - fist_raw[i];
        if (fabsf(span) < 50) span = 50;                  /* guard against a bad calibration */
        sv_sample[i] = clamp01((flat_raw[i] - adc_buf[i]) / span);
    }
    if (mpu_read(a, g)) {
        for (int i = 0; i < 3; i++) { sv_sample[5+i] = a[i]; sv_sample[8+i] = g[i]; }
    }
}

float Signova_BatteryVolts(void) { return adc_buf[5] * 3.3f / 4095.0f * 2.0f; }

void uart_send(const char *s) {   /* to the HC-05 -> phone */
    HAL_UART_Transmit(&huart1, (uint8_t *)s, strlen(s), 50);
}
static void usb_send(const char *s) {   /* to the PC (virtual COM port) */
    uint32_t t0 = HAL_GetTick();
    while (CDC_Transmit_FS((uint8_t *)s, strlen(s)) == USBD_BUSY && HAL_GetTick() - t0 < 5) {}
}

/* ---------------- calibration ---------------- */
static void average_raw(float out[N_FLEX], uint32_t ms) {
    float sum[N_FLEX] = {0}; uint32_t n = 0, t0 = HAL_GetTick();
    while (HAL_GetTick() - t0 < ms) {
        for (int i = 0; i < N_FLEX; i++) sum[i] += adc_buf[i];
        n++; HAL_Delay(10);
    }
    for (int i = 0; i < N_FLEX; i++) out[i] = sum[i] / n;
}

/* Hold KEY: LED blinks -> hand FLAT for 2 s -> LED solid -> FIST for 2 s -> done */
static void calibrate_flex(void) {
    for (int i = 0; i < 6; i++) { led(i & 1); HAL_Delay(150); }
    led(0); average_raw(flat_raw, 2000);
    led(1); average_raw(fist_raw, 2000);
    led(0);
    char msg[160];
    snprintf(msg, sizeof msg, "CAL,flat,%d,%d,%d,%d,%d,fist,%d,%d,%d,%d,%d\r\n",
        (int)flat_raw[0], (int)flat_raw[1], (int)flat_raw[2], (int)flat_raw[3], (int)flat_raw[4],
        (int)fist_raw[0], (int)fist_raw[1], (int)fist_raw[2], (int)fist_raw[3], (int)fist_raw[4]);
    usb_send(msg);           /* copy these numbers into the logbook (calibration evidence) */
}

/* Hold the hand still for 2 s at power-on so the gyroscope offset can be measured */
static void calibrate_gyro(void) {
    float a[3], g[3], s[3] = {0}; int n = 0;
    gyro_off[0] = gyro_off[1] = gyro_off[2] = 0;
    uint32_t t0 = HAL_GetTick();
    while (HAL_GetTick() - t0 < 2000) {
        if (mpu_read(a, g)) { for (int i = 0; i < 3; i++) s[i] += g[i]; n++; }
        HAL_Delay(10);
    }
    if (n) for (int i = 0; i < 3; i++) gyro_off[i] = s[i] / n;
}

/* ---------------- public ---------------- */
#if SIGNOVA_MODE == MODE_INFER
void Infer_Init(void);
void Infer_Push(const float *sample);   /* in ei_glue.cpp */
#endif

void Signova_Init(void) {
    HAL_ADC_Start_DMA(&hadc1, (uint32_t *)adc_buf, 6);   /* continuous scan, circular DMA */
    mpu_init();
    led(1); calibrate_gyro(); led(0);
#if SIGNOVA_MODE == MODE_INFER
    Infer_Init();
    uart_send("READY\n");
#endif
}

void Signova_Tick50Hz(void) { tick = 1; }

void Signova_Loop(void) {
    static uint32_t last_bat = 0;
    if (key_pressed()) { HAL_Delay(600); if (key_pressed()) calibrate_flex(); }
    if (!tick) return;
    tick = 0;
    read_sample();
#if SIGNOVA_MODE == MODE_COLLECT
    /* One line per sample at 50 Hz: the Edge Impulse data forwarder detects 11 axes */
    char line[160];
    snprintf(line, sizeof line, "%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.3f,%.2f,%.2f,%.2f\r\n",
        sv_sample[0], sv_sample[1], sv_sample[2], sv_sample[3], sv_sample[4],
        sv_sample[5], sv_sample[6], sv_sample[7], sv_sample[8], sv_sample[9], sv_sample[10]);
    usb_send(line);
#else
    Infer_Push(sv_sample);
#endif
    if (HAL_GetTick() - last_bat > 10000) {          /* battery level to the app every 10 s */
        last_bat = HAL_GetTick();
        char b[24]; snprintf(b, sizeof b, "BAT:%.2f\n", Signova_BatteryVolts());
        uart_send(b);
    }
}
