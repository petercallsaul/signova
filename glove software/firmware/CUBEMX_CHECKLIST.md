# CubeMX settings for Signova (Black Pill with STM32F401CCU6 or STM32F411CEU6)

You need this page only to build the firmware yourself. `signova_firmware.hex` in this folder is ready to install.

**First: is the project made for the chip on the board?** The glove's board has an **STM32F401** (read from the board on
27 December 2026; `py install.py check` in `model/knn` shows it). If the `.ioc` names an STM32F411, make a new project for
STM32F401CCUx with the settings below. A program built for the F411 puts its stack beyond the F401's 64 KB of RAM and crashes at once.
The settings below run on both chips.

Open the `.ioc` and check each line. If a value is different, change it, then
**Project > Generate Code** (your USER CODE blocks are kept).
`reference_main.c` in this folder shows what the generated `main.c` should look like with these settings.

## 1. Clock Configuration tab (the one most likely to be wrong)
USB needs exactly 48 MHz from the same PLL as the CPU. 84 MHz is the top speed of the STM32F401 and gives
exactly 48 MHz for USB, so **use 84 MHz**. With another USB clock the computer says "USB device not recognized".

| Item | Value |
|---|---|
| RCC > High Speed Clock (HSE) | Crystal/Ceramic Resonator, input 25 MHz |
| PLL Source Mux | HSE |
| /M, xN, /P, /Q | 25, 336, /4, 7 |
| System Clock Mux | PLLCLK |
| HCLK | **84 MHz** (type 84 in the HCLK box, press Enter) |
| AHB / APB1 / APB2 prescaler | /1, /2, /1 (APB1 timer clocks = 84 MHz) |
| 48MHz clocks | 48 MHz, not shown in red |

## 2. Timers > TIM2
| Item | Value |
|---|---|
| Clock Source | Internal Clock |
| Prescaler | **8399** (84 MHz / 8400 = 10 kHz). 9999 would give 42 Hz at 84 MHz |
| Counter Mode / Counter Period | Up / 199 (10 kHz / 200 = **50 Hz**) |
| NVIC Settings | TIM2 global interrupt **Enabled** |

## 3. Analog > ADC1
| Item | Value |
|---|---|
| Channels | IN1, IN2, IN3, IN6, IN8, IN9 ticked (pins PA1, PA2, PA3, PA6, PB0, PB1) |
| Clock Prescaler | PCLK2 divided by 4 (21 MHz) |
| Resolution / Data Alignment | 12 bits / Right |
| Scan Conversion Mode | Enabled |
| Continuous Conversion Mode | Enabled |
| DMA Continuous Requests | Enabled |
| Number Of Conversion | 6 |
| External Trigger | Regular Conversion launched by software |
| Ranks 1-6 | Channel 1, 2, 3, 6, 8, 9 in that order, **480 Cycles** each |
| DMA Settings | ADC1 on DMA2 Stream 0, Peripheral To Memory, Mode **Circular**, increment Memory only, Data Width **Half Word / Half Word** |

Half Word matters: `adc_buf` holds `uint16_t` numbers. With Word the DMA would write past its end.
Its length (20 ms: 142 scans of 6 channels at 84 MHz) is set in `signova.c` from the clock, there is nothing to enter for it here.

## 4. Connectivity
| Peripheral | Value |
|---|---|
| I2C1 | I2C, Fast Mode, 400000 Hz, duty cycle Tlow/Thigh = 2. Pins **PB6 = I2C1_SCL, PB7 = I2C1_SDA** (not PB8/PB9) |
| USART1 | Asynchronous, 9600, 8 bits, no parity, 1 stop. Pins **PA9 = TX, PA10 = RX** (not PB6/PB7) |
| USB_OTG_FS | Device_Only, **Activate_VBUS unticked** (the Black Pill has no VBUS sense and PA9 is USART1 TX), Activate_SOF unticked |
| Middleware > USB_DEVICE | Class For FS IP = Communication Device Class (Virtual Port Com) |

## 5. System Core
| Item | Value |
|---|---|
| GPIO PA0 | GPIO_Input, **Pull-up** (KEY to GND, low = pressed) |
| GPIO PC13 | GPIO_Output, push-pull, output level **High** (LED off at reset), speed Low |
| SYS > Debug | Serial Wire (so the ST-Link can still flash it) |
| SYS > Timebase Source | SysTick. It must not be TIM2 |
| NVIC | DMA2 stream0 and USB On The Go FS interrupts enabled (CubeMX turns them on) |

## 6. Project Manager
| Item | Value |
|---|---|
| Advanced Settings > Generated Function Calls | `MX_DMA_Init` listed **above** `MX_ADC1_Init` (if not, the ADC DMA never runs) |
| Code Generator | "Keep User Code when re-generating" ticked |
