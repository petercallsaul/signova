"""Compile Signova v4 natively for STM32F401xC Black Pill (84 MHz, 48 MHz USB, 64 KB SRAM).
Produces: D:\\abdo stem\\glove software\\firmware\\signova_firmware_f401.hex
"""
import concurrent.futures
import glob
import os
import pathlib
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent
PROJ = ROOT / "project"
LIBS = ROOT / "libs"
SIGNOVA = ROOT.parent / "glove software" / "firmware" / "Core"
BUILD = ROOT / "out"
OUT_HEX = ROOT.parent / "glove software" / "firmware" / "signova_firmware_f401.hex"

def find_gcc_dir():
    for base in [
        ROOT / "toolchain",
        pathlib.Path(os.environ["LOCALAPPDATA"]) / "stm32cube" / "bundles" / "gnu-tools-for-stm32",
    ]:
        if base.exists():
            hits = sorted(base.rglob("arm-none-eabi-gcc.exe"))
            if hits:
                return hits[-1].parent
    sys.exit("arm-none-eabi-gcc.exe not found in toolchain/ or stm32cube bundles")

GCC_DIR = find_gcc_dir()
CC = str(GCC_DIR / "arm-none-eabi-gcc.exe")
OBJCOPY = str(GCC_DIR / "arm-none-eabi-objcopy.exe")
SIZE = str(GCC_DIR / "arm-none-eabi-size.exe")

INCLUDES = [
    PROJ / "Core" / "Inc",
    SIGNOVA / "Inc",
    PROJ / "USB_DEVICE" / "App",
    PROJ / "USB_DEVICE" / "Target",
    LIBS / "cmsis_core" / "Include",
    LIBS / "cmsis_device_f4" / "Include",
    LIBS / "stm32f4xx_hal_driver" / "Inc",
    LIBS / "stm32_mw_usb_device" / "Core" / "Inc",
    LIBS / "stm32_mw_usb_device" / "Class" / "CDC" / "Inc",
]

HAL_SRCS = [
    "stm32f4xx_hal.c",
    "stm32f4xx_hal_adc.c",
    "stm32f4xx_hal_adc_ex.c",
    "stm32f4xx_hal_cortex.c",
    "stm32f4xx_hal_dma.c",
    "stm32f4xx_hal_dma_ex.c",
    "stm32f4xx_hal_exti.c",
    "stm32f4xx_hal_flash.c",
    "stm32f4xx_hal_flash_ex.c",
    "stm32f4xx_hal_gpio.c",
    "stm32f4xx_hal_i2c.c",
    "stm32f4xx_hal_i2c_ex.c",
    "stm32f4xx_hal_pcd.c",
    "stm32f4xx_hal_pcd_ex.c",
    "stm32f4xx_hal_pwr.c",
    "stm32f4xx_hal_pwr_ex.c",
    "stm32f4xx_hal_rcc.c",
    "stm32f4xx_hal_rcc_ex.c",
    "stm32f4xx_hal_tim.c",
    "stm32f4xx_hal_tim_ex.c",
    "stm32f4xx_hal_uart.c",
    "stm32f4xx_ll_usb.c",
]

USB_SRCS = [
    LIBS / "stm32_mw_usb_device" / "Core" / "Src" / "usbd_core.c",
    LIBS / "stm32_mw_usb_device" / "Core" / "Src" / "usbd_ctlreq.c",
    LIBS / "stm32_mw_usb_device" / "Core" / "Src" / "usbd_ioreq.c",
    LIBS / "stm32_mw_usb_device" / "Class" / "CDC" / "Src" / "usbd_cdc.c",
]

STARTUP = LIBS / "cmsis_device_f4" / "Source" / "Templates" / "gcc" / "startup_stm32f401xc.s"
SYSTEM_C = LIBS / "cmsis_device_f4" / "Source" / "Templates" / "system_stm32f4xx.c"

SOURCES = (
    sorted((PROJ / "Core" / "Src").glob("*.c"))
    + sorted((PROJ / "USB_DEVICE" / "App").glob("*.c"))
    + sorted((PROJ / "USB_DEVICE" / "Target").glob("*.c"))
    + sorted(SIGNOVA.glob("Src/*.c"))
    + [SYSTEM_C, STARTUP]
    + [LIBS / "stm32f4xx_hal_driver" / "Src" / f for f in HAL_SRCS]
    + USB_SRCS
)

CFLAGS = [
    "-mcpu=cortex-m4",
    "-mthumb",
    "-mfpu=fpv4-sp-d16",
    "-mfloat-abi=hard",
    "-O2",
    "-g0",
    "-ffunction-sections",
    "-fdata-sections",
    "-Wall",
    "-DUSE_HAL_DRIVER",
    "-DSTM32F401xC",
    "-DSIGNOVA_MODE=4",
    *[f"-I{inc}" for inc in INCLUDES],
]

LDFLAGS = [
    "-mcpu=cortex-m4",
    "-mthumb",
    "-mfpu=fpv4-sp-d16",
    "-mfloat-abi=hard",
    "-specs=nano.specs",
    f"-T{PROJ / 'STM32F401CCUX_FLASH.ld'}",
    "-Wl,--gc-sections",
    f"-Wl,-Map={BUILD / 'signova_f401.map'}",
    "-lm",
    "-lc",
    "-lnosys",
]

def compile_one(src: pathlib.Path):
    rel = src.name
    obj = BUILD / f"{src.stem}.o"
    if src.suffix == ".s":
        cmd = [CC, "-mcpu=cortex-m4", "-mthumb", "-mfpu=fpv4-sp-d16", "-mfloat-abi=hard",
               "-c", "-x", "assembler-with-cpp", str(src), "-o", str(obj)]
    else:
        cmd = [CC, *CFLAGS, "-std=gnu11", "-c", str(src), "-o", str(obj)]
    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode != 0:
        raise RuntimeError(f"FAILED {src}:\n{res.stderr}")
    return obj, res.stderr

def main():
    BUILD.mkdir(parents=True, exist_ok=True)
    missing = [str(s) for s in SOURCES if not s.exists()]
    if missing:
        sys.exit("Missing sources:\n  " + "\n  ".join(missing))
    print(f"Using GCC: {GCC_DIR}")
    print(f"Compiling {len(SOURCES)} files for STM32F401xC...")
    objs = []
    with concurrent.futures.ThreadPoolExecutor() as ex:
        for obj, warn in ex.map(compile_one, SOURCES):
            objs.append(str(obj))
            if warn.strip() and "signova" in warn.lower():
                print(warn.strip())
    elf = BUILD / "signova_f401.elf"
    res = subprocess.run([CC, *objs, *LDFLAGS, "-o", str(elf)], capture_output=True, text=True)
    if res.returncode != 0:
        sys.exit(f"LINK FAILED:\n{res.stderr}")
    subprocess.check_call([OBJCOPY, "-O", "ihex", str(elf), str(OUT_HEX)])
    size_out = subprocess.check_output([SIZE, str(elf)], text=True)
    print(size_out)
    print(f"WROTE: {OUT_HEX} ({OUT_HEX.stat().st_size} bytes)")

if __name__ == "__main__":
    main()
