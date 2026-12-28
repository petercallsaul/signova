# Signova — Sign Language Translation Glove (Team 30302)

On-device sign-language recognition glove built on an **STM32F401CCU6 "Black Pill"** (5 flex sensors + MPU-6050 IMU + HC-05 Bluetooth), paired with a Flutter/Android companion app and Python training/testing pipeline.

## Repository Structure

| Path | Description |
| :--- | :--- |
| `START HERE.txt` | Project overview and safety/licensing notes. |
| `Signova documentation.docx` | Full system documentation. |
| `glove software/` | Production software stack (`START_SIGNOVA.bat`, firmware v5, ML scripts, calibration logs, trained model & results, backups, App Inventor guide). |
| `firmware_f401_build/` | Reproducible STM32F401xC C/HAL build config (`build.py`, linker script, CubeMX-equivalent sources). Downloaded GCC toolchain, cloned ST repos, and build outputs are gitignored. |
| `phone app/` | Android companion app (`signova.apk`), screenshots, and Flutter/Kotlin source code (`source/`). Signing key and Adafruit IO key are intentionally excluded. |
| `poster and portfolio/` | Capstone poster, portfolio documents, and poster generation tools/assets. |
| `first version/` | Initial November prototype kept for historical reference. |

## Hardware Pinout (STM32F401CCU6 Black Pill)

- **Flex sensors (5):** `PA1`, `PA2`, `PA3`, `PA6`, `PB0` (`ADC1` IN1, 2, 3, 6, 8) with circular DMA & 20 ms averaging
- **Battery sense:** `PB1` (`ADC1` IN9)
- **MPU-6050 IMU (`I2C1`, 400 kHz):** `PB6` (SCL), `PB7` (SDA)
- **HC-05 Bluetooth (`USART1`, 9600 baud):** `PA9` (TX), `PA10` (RX)
- **KEY button / LED:** `PA0` (pull-up), `PC13` (active low)
- **Clock:** 84 MHz SYSCLK, 48 MHz USB (25 MHz HSE, `PLLM=25, PLLN=336, PLLP=/4, PLLQ=7`), `TIM2` at 50 Hz (`PSC=8399, ARR=199`)
- **Flash layout:** Firmware at `0x08000000`, separate CRC-32-verified model (`model.hex`) at `0x08020000` (Sector 5, 128 KB)

## Measured On-Glove Model Results (`glove software/model/knn/results_nn/results.txt`)

- **Dataset:** 420 samples, 21 classes (20 signs + `REST`), wearers A & B, rounds 1–10 (`2026-12-28`).
- **Model:** MLP (`8 -> 32 -> 16 -> 21`) + 3-NN ensemble (70% network / 30% votes), silent below 50% score or `1.5×` distance limit.
- **Hold-out test (rounds 9–10):** `14/80` = `17.5%` (wrong: `3`, silent: `63`).
- **Known wearers (round-by-round CV):** `72/400` = `18.0%` (wrong: `17`, silent: `311`, `REST` kept silent `18/20`); `46.8%` when always answering (never silent).
- **New wearer (leave-one-wearer-out):** `13/400` = `3.2%` (`12.5%` when always answering).

> Note: Third-party raw dataset CSVs (`public_glove.csv`, `public_glove_7signs.csv`) are gitignored per `glove software/model/starter/README.md` (cite Faisal et al., 2022 — DOI `10.1038/s41598-022-25108-2`).
