/* Signova glove firmware: sensor reading, calibration, data streaming, word sending. */
#include "signova.h"
#include <stdio.h>
#include <string.h>
#include <math.h>
#include "usbd_cdc_if.h"
#define USE_MODEL (SIGNOVA_MODE == MODE_KNN || SIGNOVA_MODE == MODE_NN)
#if USE_MODEL
#include "knn.h"
#endif

extern ADC_HandleTypeDef hadc1;
extern I2C_HandleTypeDef hi2c1;
extern UART_HandleTypeDef huart1;
extern USBD_HandleTypeDef hUsbDeviceFS;   /* defined in usb_device.c */

/* ADC1 scan order set in CubeMX: IN1, IN2, IN3, IN6, IN8 (flex), IN9 (battery).
   The DMA keeps the scans of the last 20 ms. Their mean has no 50 Hz hum from the mains and little noise:
   the finger sensors have a high resistance, so their wires pick up both. */
#define N_ADC       6
#define MAX_SCAN    170                    /* 20 ms at 100 MHz, the fastest clock */
#define SCAN_CYCLES (N_ADC * 492 * 4)      /* CPU cycles of one scan: 480 + 12 per channel, ADC clock = PCLK2 / 4 */
static volatile uint16_t adc_buf[MAX_SCAN * N_ADC];
static uint32_t n_scan = MAX_SCAN;         /* scans in 20 ms at this clock, set in Signova_Init */

/* calibration: works for sensors whose ADC value falls when bent (flex sensors, sensor on top)
   and for those whose value rises (Velostat): only the flat and fist readings matter */
static float flat_raw[N_FLEX] = {3000, 3000, 3000, 3000, 3000};   /* defaults until calibrated */
static float fist_raw[N_FLEX] = {1800, 1800, 1800, 1800, 1800};
static float gyro_off[3] = {0, 0, 0};

static volatile uint8_t tick = 0;
static uint32_t mpu_fail = 0;     /* consecutive failed MPU-6050 reads */
float sv_sample[N_AXES];          /* latest calibrated sample, read by the inference code */

static uint16_t mpu_addr = 0x68 << 1;     /* 0x69 when the sensor's AD0 pin is high */
static char mpu_wires[24] = "";           /* for the PC while the sensor does not answer: "SCL ok,SDA loose" */

/* ---------------- low level ---------------- */
static void led(int on) { HAL_GPIO_WritePin(GPIOC, GPIO_PIN_13, on ? GPIO_PIN_RESET : GPIO_PIN_SET); }
static int  key_pressed(void) { return HAL_GPIO_ReadPin(GPIOA, GPIO_PIN_0) == GPIO_PIN_RESET; }

static float adc_mean(int ch) {
    uint32_t sum = 0;
    for (uint32_t i = 0; i < n_scan; i++) sum += adc_buf[i * N_ADC + ch];
    return (float)sum / n_scan;
}

/* What is on an I2C wire? The sensor's board pulls it up, stronger than the chip can pull it down: "ok".
   A wire without contact follows the chip: "loose". "low": held at 0 V, or the sensor has no power. */
static const char *wire_state(uint16_t pin) {
    GPIO_InitTypeDef io = {0};
    io.Pin = pin; io.Mode = GPIO_MODE_INPUT; io.Pull = GPIO_PULLDOWN;
    HAL_GPIO_Init(GPIOB, &io); HAL_Delay(1);
    if (HAL_GPIO_ReadPin(GPIOB, pin)) return "ok";
    io.Pull = GPIO_PULLUP;
    HAL_GPIO_Init(GPIOB, &io); HAL_Delay(1);
    return HAL_GPIO_ReadPin(GPIOB, pin) ? "loose" : "low";
}
/* The sensor does not answer: look at its wires (PB6 SCL, PB7 SDA), free them and start the I2C unit again.
   A sensor that was interrupted while sending can hold SDA low until it gets more clock pulses. */
static void i2c_restart(void) {
    GPIO_InitTypeDef io = {0};
    HAL_I2C_DeInit(&hi2c1);
    const char *scl = wire_state(GPIO_PIN_6), *sda = wire_state(GPIO_PIN_7);
    snprintf(mpu_wires, sizeof mpu_wires, "SCL %s,SDA %s", scl, sda);
    HAL_GPIO_WritePin(GPIOB, GPIO_PIN_6 | GPIO_PIN_7, GPIO_PIN_SET);
    io.Pin = GPIO_PIN_6 | GPIO_PIN_7; io.Mode = GPIO_MODE_OUTPUT_OD; io.Pull = GPIO_PULLUP;
    HAL_GPIO_Init(GPIOB, &io);
    for (int i = 0; i < 9; i++) {
        HAL_GPIO_WritePin(GPIOB, GPIO_PIN_6, GPIO_PIN_RESET); HAL_Delay(1);
        HAL_GPIO_WritePin(GPIOB, GPIO_PIN_6, GPIO_PIN_SET); HAL_Delay(1);
    }
    HAL_GPIO_WritePin(GPIOB, GPIO_PIN_7, GPIO_PIN_RESET); HAL_Delay(1);   /* a stop signal: SDA rises while SCL is high */
    HAL_GPIO_WritePin(GPIOB, GPIO_PIN_7, GPIO_PIN_SET); HAL_Delay(1);
    HAL_I2C_Init(&hi2c1);
}

static int mpu_write(uint8_t reg, uint8_t val) {
    return HAL_I2C_Mem_Write(&hi2c1, mpu_addr, reg, 1, &val, 1, 10) == HAL_OK;
}
/* Wake up and set the ranges. Returns 1 only if every write was acknowledged. */
static int mpu_config(void) {
    if (HAL_I2C_IsDeviceReady(&hi2c1, mpu_addr ^ 2, 1, 2) == HAL_OK) mpu_addr ^= 2;   /* the other address answers */
    return mpu_write(0x6B, 0x01)      /* PWR_MGMT_1: wake up, clock = X gyro PLL */
        && mpu_write(0x1A, 0x03)      /* CONFIG: digital low-pass ~44 Hz */
        && mpu_write(0x1B, 0x08)      /* GYRO_CONFIG: +-500 deg/s  -> 65.5 LSB per deg/s */
        && mpu_write(0x1C, 0x08);     /* ACCEL_CONFIG: +-4 g       -> 8192 LSB per g */
}
/* Right after power-up the MPU-6050 ignores I2C for a while, so keep trying for at least 0.5 s */
static int mpu_init(void) {
    for (int i = 1; i <= 50; i++) {
        if (mpu_config()) { HAL_Delay(100); return 1; }   /* let the gyro and filter settle */
        if (i % 10) HAL_Delay(10); else i2c_restart();
    }
    return 0;
}
static int mpu_read(float acc_g[3], float gyr_dps[3]) {
    uint8_t b[14];
    if (HAL_I2C_Mem_Read(&hi2c1, mpu_addr, 0x3B, 1, b, 14, 10) != HAL_OK) return 0;
    if (!(b[0] | b[1] | b[2] | b[3] | b[4] | b[5])) return 0;   /* accel all zero: MPU asleep */
    for (int i = 0; i < 3; i++) {
        acc_g[i]   = (int16_t)(b[2*i] << 8 | b[2*i+1]) / 8192.0f;
        gyr_dps[i] = (int16_t)(b[8+2*i] << 8 | b[8+2*i+1]) / 65.5f - gyro_off[i];
    }
    return 1;
}

/* A gyroscope never reads exactly 0. After every second in which the glove did not move, its mean becomes the
   new zero. So the glove also works when the hand moved at power-on, or when the sensor came back later. */
static void gyro_zero(const float g[3]) {
    static float sum[3], lo[3], hi[3];
    static int n = 0;
    for (int i = 0; i < 3; i++) {
        if (n == 0) { sum[i] = 0; lo[i] = hi[i] = g[i]; }
        sum[i] += g[i];
        if (g[i] < lo[i]) lo[i] = g[i];
        if (g[i] > hi[i]) hi[i] = g[i];
    }
    if (++n < SAMPLE_HZ) return;
    n = 0;
    for (int i = 0; i < 3; i++)       /* moved, or more than the largest offset an MPU-6050 has (20 deg/s) */
        if (hi[i] - lo[i] > 5 || fabsf(gyro_off[i] + sum[i] / SAMPLE_HZ) > 25) return;
    for (int i = 0; i < 3; i++) gyro_off[i] += sum[i] / SAMPLE_HZ;
}

static float clamp01(float v) { return v < 0 ? 0 : (v > 1 ? 1 : v); }

/* Read everything once and fill sv_sample[] (flex 0..1, accel in g, gyro in deg/s) */
static void read_sample(void) {
    float a[3], g[3];
    for (int i = 0; i < N_FLEX; i++) {
        float span = flat_raw[i] - fist_raw[i];
        if (fabsf(span) < 50) span = 50;                  /* guard against a bad calibration */
        sv_sample[i] = clamp01((flat_raw[i] - adc_mean(i)) / span);
    }
    if (mpu_read(a, g)) {
        mpu_fail = 0;
        for (int i = 0; i < 3; i++) { sv_sample[5+i] = a[i]; sv_sample[8+i] = g[i]; }
        gyro_zero(g);
    } else if (++mpu_fail % 25 == 0) {                    /* keep trying: it may be a wire that is loose for a moment */
        i2c_restart();
        mpu_config();
    }
}

float Signova_BatteryVolts(void) { return adc_mean(5) * 3.3f / 4095.0f * 2.0f; }

/* Write v with 2 or 3 decimals. printf("%f") prints nothing with CubeIDE's default
   newlib-nano unless the project links with -u _printf_float, so it is not used here. */
static char *put_fixed(char *p, float v, int dec) {
    long scale = (dec == 3) ? 1000 : 100;
    long n = (long)(v * scale + (v < 0 ? -0.5f : 0.5f));
    if (n < 0) { *p++ = '-'; n = -n; }
    return p + sprintf(p, dec == 3 ? "%ld.%03ld" : "%ld.%02ld", n / scale, n % scale);
}

void uart_send(const char *s) {   /* to the HC-05 -> phone */
    HAL_UART_Transmit(&huart1, (uint8_t *)s, strlen(s), 50);
}
/* To the PC (virtual COM port). CDC_Transmit_FS keeps a pointer to the data until the PC
   has read it, so each line is copied into one of two static buffers first. */
static void usb_send(const char *s) {
    static uint8_t buf[2][128];
    static uint8_t k = 0;
    if (hUsbDeviceFS.dev_state != USBD_STATE_CONFIGURED) return;   /* no PC connected yet */
    uint16_t n = (uint16_t)strlen(s);
    if (n > sizeof buf[0]) n = sizeof buf[0];
    memcpy(buf[k], s, n);
    uint32_t t0 = HAL_GetTick();
    uint8_t r;
    while ((r = CDC_Transmit_FS(buf[k], n)) == USBD_BUSY && HAL_GetTick() - t0 < 5) {}
    if (r == USBD_OK) k ^= 1;     /* buf[k] now belongs to the USB driver until it is sent */
}

/* The PC tools stop recording at this line and tell which wire to look at */
static void send_mpu_error(void) {
    char m[64];
    snprintf(m, sizeof m, "ERR,MPU-6050 not responding,%s\r\n", mpu_wires);
    usb_send(m);
}

#if USE_MODEL
/* Every decision goes to the laptop with its numbers; only a sure word goes to the phone. */
static void knn_report(const knn_result_t *r, uint32_t us) {
    char line[96], *p;
    p = line + sprintf(line, "%s,%s,", SIGNOVA_MODE == MODE_NN ? "NN" : "KNN", r->label < 0 ? "unsure" : Knn_Name(r->label));
#if SIGNOVA_MODE == MODE_NN
    p += sprintf(p, "%d%%,d=", r->conf);
#else
    p += sprintf(p, "%d/%d,d=", r->votes, Knn_K());
#endif
    p = put_fixed(p, r->nearest, 3);
    sprintf(p, ",t=%luus\r\n", (unsigned long)us);
    usb_send(line);
    if (r->label >= 0 && !Knn_IsRest(r->label)) {
        /* WORD:<sign>:<confidence %>:<decision time ms>, e.g. WORD:WATER:100:0.214 */
        p = line + sprintf(line, "WORD:%s:%d:", Knn_Name(r->label), r->conf);
        p = put_fixed(p, us / 1000.0f, 3);
        strcpy(p, "\n");
        uart_send(line);
    }
}
#endif

/* ---------------- calibration ---------------- */
static void average_raw(float out[N_FLEX], uint32_t ms) {
    float sum[N_FLEX] = {0}; uint32_t n = 0, t0 = HAL_GetTick();
    while (HAL_GetTick() - t0 < ms) {
        for (int i = 0; i < N_FLEX; i++) sum[i] += adc_mean(i);
        n++; HAL_Delay(10);
    }
    for (int i = 0; i < N_FLEX; i++) out[i] = sum[i] / n;
}

/* Hold KEY, or CALIBRATE from the PC: LED blinks, hand FLAT for 2 s -> LED solid, FIST for 2.4 s -> done.
   The start of each phase is skipped, because the hand is still moving into position. */
static void calibrate_flex(void) {
    for (int i = 0; i < 6; i++) { led(i & 1); HAL_Delay(150); }
    led(0); HAL_Delay(800); average_raw(flat_raw, 1200);
    led(1); HAL_Delay(1200); average_raw(fist_raw, 1200);
    led(0);
    char msg[160];
    snprintf(msg, sizeof msg, "CAL,flat,%d,%d,%d,%d,%d,fist,%d,%d,%d,%d,%d\r\n",
        (int)flat_raw[0], (int)flat_raw[1], (int)flat_raw[2], (int)flat_raw[3], (int)flat_raw[4],
        (int)fist_raw[0], (int)fist_raw[1], (int)fist_raw[2], (int)fist_raw[3], (int)fist_raw[4]);
    usb_send(msg);           /* copy these numbers into the logbook (calibration evidence) */
}
static void calibrate(void) {
    calibrate_flex();
#if USE_MODEL
    Knn_Reset();             /* do not speak the calibration fist */
#endif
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

/* ---------------- which wires have contact? ---------------- */
/* Pull the five finger pins to 3.3 V or 0 V for a moment, let go, and read them two scans (0.3 ms) later */
static void __attribute__((noinline)) pull_fingers(uint32_t pull, int out[N_FLEX]) {
    GPIO_InitTypeDef io = {0};
    io.Mode = GPIO_MODE_INPUT; io.Pull = pull;
    for (int again = 0; again < 2; again++) {
        io.Pin = GPIO_PIN_1 | GPIO_PIN_2 | GPIO_PIN_3 | GPIO_PIN_6; HAL_GPIO_Init(GPIOA, &io);
        io.Pin = GPIO_PIN_0; HAL_GPIO_Init(GPIOB, &io);
        if (again) break;
        HAL_Delay(2);
        io.Mode = GPIO_MODE_ANALOG; io.Pull = GPIO_NOPULL;    /* let go: back to a normal ADC pin */
    }
    uint32_t c0 = DWT->CYCCNT;
    while (DWT->CYCCNT - c0 < 2 * SCAN_CYCLES + 1000) {}
    uint32_t next = n_scan * N_ADC - __HAL_DMA_GET_COUNTER(hadc1.DMA_Handle);      /* the DMA writes here next */
    uint32_t scan = (next / N_ADC + n_scan - 1) % n_scan;                          /* the newest complete scan */
    for (int i = 0; i < N_FLEX; i++) out[i] = adc_buf[scan * N_ADC + i];
}
/* A connected sensor brings its pin back to its own voltage at once, a loose pin keeps what it was charged to.
   "low" or "high": the pin is stuck at 0 V or 3.3 V, so one side of the sensor's divider has no contact. */
static void send_wires(void) {
    int up[N_FLEX], down[N_FLEX];
    char m[96], *p = m + sprintf(m, "WIRES");
    pull_fingers(GPIO_PULLUP, up);
    pull_fingers(GPIO_PULLDOWN, down);
    for (int i = 0; i < N_FLEX; i++)
        p += sprintf(p, ",%s", up[i] - down[i] > 400 ? "loose" : down[i] < 40 ? "low" : up[i] > 4055 ? "high" : "ok");
    sprintf(p, ",%s\r\n", mpu_fail < 3 ? "SCL ok,SDA ok" : mpu_wires);
    usb_send(m);
}

/* ---------------- commands from the PC ---------------- */
#define BOOTLOADER   0x1FFF0000U    /* ST's own USB bootloader, in the chip's system memory */
#define BOOT_REQUEST 0x5349474EU    /* kept in a backup register, which survives a reset */

/* Runs before main(). After a BOOT command it starts ST's bootloader, as the BOOT0 button does.
   When the bootloader has written a new file and starts the glove, its clock settings are still on:
   put everything back to the state after a reset, because HAL expects that. */
__attribute__((constructor)) static void before_main(void) {
    static void (*bootloader)(void);
    __HAL_RCC_PWR_CLK_ENABLE();
    if (RTC->BKP0R == BOOT_REQUEST) {
        PWR->CR |= PWR_CR_DBP;                         /* backup registers can be written */
        while (!(PWR->CR & PWR_CR_DBP)) {}
        RTC->BKP0R = 0;                                /* only once */
        __HAL_RCC_SYSCFG_CLK_ENABLE();
        __HAL_SYSCFG_REMAPMEMORY_SYSTEMFLASH();
        SCB->VTOR = 0;
        bootloader = *(void (**)(void))(BOOTLOADER + 4);
        __set_MSP(*(uint32_t *)BOOTLOADER);
        bootloader();
    }
    if (RCC->CFGR & RCC_CFGR_SWS) {                    /* not on the internal clock: no reset before this */
        SysTick->CTRL = 0;
        RCC->CR |= RCC_CR_HSION;
        while (!(RCC->CR & RCC_CR_HSIRDY)) {}
        RCC->CFGR = 0;
        while (RCC->CFGR & RCC_CFGR_SWS) {}
        RCC->CR &= ~(RCC_CR_PLLON | RCC_CR_CSSON | RCC_CR_HSEON);
        while (RCC->CR & RCC_CR_PLLRDY) {}
        HAL_DeInit();                                  /* resets every peripheral, USB too */
        for (int i = 0; i < 3; i++) NVIC->ICER[i] = NVIC->ICPR[i] = 0xFFFFFFFFU;
        SCB->VTOR = FLASH_BASE;
        __enable_irq();
    }
}

static int word_is(const char *s, uint32_t n, const char *word) {
    return n >= strlen(word) && !memcmp(s, word, strlen(word));
}
/* One word per USB packet: VERSION, WIRES, CALIBRATE (same as holding KEY) or BOOT. It looks at the last packet
   that ST's USB code received, so the generated usbd_cdc_if.c needs no change. */
static void pc_command(void) {
    USBD_CDC_HandleTypeDef *cdc = (USBD_CDC_HandleTypeDef *)hUsbDeviceFS.pClassData;
    if (hUsbDeviceFS.dev_state != USBD_STATE_CONFIGURED || !cdc || !cdc->RxLength) return;
    const char *s = (const char *)cdc->RxBuffer;
    uint32_t n = cdc->RxLength;
    cdc->RxLength = 0;                                 /* read it once */
    if (word_is(s, n, "VERSION")) {
        char m[96];
#if USE_MODEL
        snprintf(m, sizeof m, "SIGNOVA,%d,%s\r\n", SIGNOVA_VERSION, Knn_Note());
#else
        snprintf(m, sizeof m, "SIGNOVA,%d,none\r\n", SIGNOVA_VERSION);
#endif
        usb_send(m);
    } else if (word_is(s, n, "WIRES")) {
        send_wires();
    } else if (word_is(s, n, "CALIBRATE")) {
        calibrate();
    } else if (word_is(s, n, "BOOT")) {                /* the PC wants to install something */
        PWR->CR |= PWR_CR_DBP;
        while (!(PWR->CR & PWR_CR_DBP)) {}
        RTC->BKP0R = BOOT_REQUEST;
        NVIC_SystemReset();
    }
}

/* ---------------- public ---------------- */
#if SIGNOVA_MODE == MODE_INFER
void Infer_Init(void);
void Infer_Push(const float *sample);   /* in ei_glue.cpp */
#endif

void Signova_Init(void) {
    CoreDebug->DEMCR |= CoreDebug_DEMCR_TRCENA_Msk;      /* cycle counter: times the decisions and short waits */
    DWT->CYCCNT = 0;
    DWT->CTRL |= DWT_CTRL_CYCCNTENA_Msk;
    n_scan = HAL_RCC_GetPCLK2Freq() / SCAN_CYCLES / 50;
    if (n_scan > MAX_SCAN) n_scan = MAX_SCAN;
    HAL_ADC_Start_DMA(&hadc1, (uint32_t *)adc_buf, n_scan * N_ADC);   /* continuous scan, circular DMA */
    if (mpu_init()) {
        led(1); calibrate_gyro(); led(0);                  /* LED on 2 s: keep the hand still */
    } else {
        mpu_fail = 3;                                      /* report ERR until it answers */
        for (int i = 0; i < 20; i++) { led(!(i & 1)); HAL_Delay(100); }   /* fast blink: no MPU-6050 */
        led(0);
    }
#if SIGNOVA_MODE == MODE_INFER
    Infer_Init();
    uart_send("READY\n");
#elif USE_MODEL
    if (!Knn_Load())                                    /* no model yet: recording still works */
        for (int i = 0; i < 6; i++) { led(!(i & 1)); HAL_Delay(300); }   /* 3 slow blinks */
    uart_send("READY\n");
#endif
}

void Signova_Tick50Hz(void) { tick = 1; }

void Signova_Loop(void) {
    static uint32_t last_bat = 0;
    static uint8_t key_armed = 1;
    if (!key_pressed()) key_armed = 1;                    /* a new press needs a release first */
    else if (key_armed) {
        HAL_Delay(600);
        if (key_pressed()) {
            key_armed = 0;
            calibrate();
        }
    }
    if (!tick) return;
    tick = 0;
    pc_command();
    read_sample();
#if SIGNOVA_MODE == MODE_COLLECT || SIGNOVA_MODE == MODE_NN
    /* One line per sample at 50 Hz: 11 numbers, read by record_signs.py. The Edge Impulse data
       forwarder needs MODE_COLLECT, which sends nothing else.
       Without the IMU, send ERR lines instead: both tools refuse to record them. */
    if (mpu_fail >= 3) {
        send_mpu_error();
    } else {
        char line[128], *p = line;
        for (int i = 0; i < N_AXES; i++) {
            p = put_fixed(p, sv_sample[i], i < 8 ? 3 : 2);   /* gyro: 2 decimals */
            *p++ = (i < N_AXES - 1) ? ',' : '\r';
        }
        *p++ = '\n'; *p = 0;
        usb_send(line);
    }
#endif
#if USE_MODEL
    if (mpu_fail >= 3) {                              /* no IMU: no pitch, roll or stillness */
        if (SIGNOVA_MODE == MODE_KNN && mpu_fail % SAMPLE_HZ == 0) send_mpu_error();
    } else {
        knn_result_t r;
        uint32_t c0 = DWT->CYCCNT;
        if (Knn_Push(sv_sample, &r)) knn_report(&r, (DWT->CYCCNT - c0) / (SystemCoreClock / 1000000U));
    }
#elif SIGNOVA_MODE == MODE_INFER
    Infer_Push(sv_sample);
#endif
    if (HAL_GetTick() - last_bat > 10000) {          /* battery level to the app every 10 s */
        last_bat = HAL_GetTick();
        char b[24] = "BAT:", *p = put_fixed(b + 4, Signova_BatteryVolts(), 2);
        *p++ = '\n'; *p = 0;
        uart_send(b);
#if SIGNOVA_MODE == MODE_NN
        char m[96];                                  /* tell the PC which model is installed */
        snprintf(m, sizeof m, "MODEL,%s\r\n", Knn_Note());
        usb_send(m);
#endif
    }
}
