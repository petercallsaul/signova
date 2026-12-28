"""Put the firmware or a model on the glove, with ST's own programmer (it comes with STM32CubeIDE).

    py install.py check                                        is the board connected?
    py install.py firmware ..\\..\\firmware\\signova_firmware.hex
    py install.py model results_nn\\model.hex
    py install.py restore backups\\flash_2026-12-28_101500.bin   put everything back as it was

Connect the board with an ST-Link, or with its own USB cable in boot mode: hold BOOT0, press and
release NRST, then release BOOT0. A glove that already runs this firmware needs no button: it is
restarted in boot mode through the USB cable.

Before anything is written, the whole flash of the board is saved in the backups folder. If that
fails, nothing is written. The firmware and the model are in different parts of the flash, so
changing one does not touch the other.
"""
import argparse
import glob
import os
import re
import shutil
import struct
import subprocess
import sys
import time
import zlib

from signova_knn import ask_version, glove_ports, open_port

FLASH, MODEL = 0x08000000, 0x08020000     # the firmware starts at FLASH, the model at MODEL
FIRMWARE_MAX, MODEL_MAX = MODEL - FLASH, 0x20000
CHIPS = {0x423: ("STM32F401", 0x10000, [0x40000]),             # ST's number of the chip: name, RAM, possible flash sizes
         0x433: ("STM32F401", 0x18000, [0x80000, 0x60000]),
         0x431: ("STM32F411", 0x20000, [0x80000, 0x40000])}
HEADER = struct.Struct("<6I I i 6I 5f 64s")      # the start of a model file, see model_file.h
PLACES = [r"C:\Program Files*\STMicroelectronics\STM32Cube\STM32CubeProgrammer\bin\STM32_Programmer_CLI.exe",
          r"C:\ST\STM32CubeIDE*\STM32CubeIDE\plugins\*cubeprogrammer.win32_*\tools\bin\STM32_Programmer_CLI.exe",
          r"D:\ST\STM32CubeIDE*\STM32CubeIDE\plugins\*cubeprogrammer.win32_*\tools\bin\STM32_Programmer_CLI.exe",
          os.path.expandvars(r"%LOCALAPPDATA%\stm32cube\bundles\programmer\*\bin\STM32_Programmer_CLI.exe")]
CONNECTIONS = [("ST-Link", ["port=SWD"]),
               ("ST-Link, with the reset pin", ["port=SWD", "mode=UR", "reset=HWrst"]),
               ("USB cable, boot mode", ["port=USB1"])]

CONNECT = ("Connect the STM32 to this computer, in one of two ways:\n"
           "  - its USB cable: switch the glove's battery off, hold the BOOT0 button while you plug the cable in, then let go\n"
           "  - an ST-Link: SWDIO, SWCLK, GND and 3V3")
RUNNING = ("The board is connected, but it is running its program. Switch the glove's battery off, unplug the USB cable,\n"
           "hold the BOOT0 button while you plug it in again, then let go.")
RESTARTS = "The glove restarts in boot mode..."


def stop(text):
    print("\n" + text)
    sys.exit(1)


def find_programmer(given=None):
    if given:
        return given
    found = shutil.which("STM32_Programmer_CLI") or shutil.which("STM32_Programmer_CLI.exe")
    if found:
        return found
    for place in PLACES:
        hits = sorted(glob.glob(place))
        if hits:
            return hits[-1]
    stop("STM32_Programmer_CLI was not found. It comes with STM32CubeIDE and with STM32CubeProgrammer.\n"
         "If it is installed somewhere else, add: --programmer \"C:\\path\\to\\STM32_Programmer_CLI.exe\"")


HIDDEN = {"creationflags": subprocess.CREATE_NO_WINDOW} if os.name == "nt" else {}      # no console windows popping up


def windows_usb(product):
    """What Windows says about a connected ST device: 'OK', an error (no driver), or '' when it is not there"""
    if os.name != "nt":
        return ""
    ask = f"Get-PnpDevice -PresentOnly | Where-Object InstanceId -like 'USB\\VID_0483&PID_{product}*' | ForEach-Object Status"
    p = subprocess.run(["powershell", "-NoProfile", "-Command", ask], capture_output=True, text=True, errors="replace", **HIDDEN)
    return (p.stdout.split() or [""])[0]


class Board:
    def __init__(self, programmer, wait=0):
        """Connect. wait: keep trying for this many seconds, and say what to do whenever something changes."""
        self.programmer, self.sent = programmer, []        # sent: when the glove was asked to restart in boot mode
        end, told = time.monotonic() + wait, None
        while True:
            for name, how in CONNECTIONS:
                ok, text = self.run(how)
                if ok:
                    self.name, self.how = name, how
                    info = re.findall(r"^\s*(Device name|Flash size|NVM size|Device ID)\s*:\s*(.+?)\s*$", text, re.M | re.I)
                    print(f"Board found ({name})" + "".join(f", {k.lower()} {v}" for k, v in info), flush=True)
                    self.know_chip(info)
                    return
            advice = self.look_around(text)
            if time.monotonic() > max([end] + [t + 20 for t in self.sent]):
                stop("No board found.\n" + advice)
            if advice != told:
                print(advice, flush=True)
                told = advice
            time.sleep(1)

    def know_chip(self, info):
        number = [v for k, v in info if k.lower() == "device id"]
        chip = CHIPS.get(int(number[0], 16)) if number else ("chip", 0x10000, [0x80000, 0x40000])
        if not chip:
            stop(f"The firmware is made for the STM32F401 and the STM32F411, but this chip is another one (number {number[0]}).\n"
                 "Nothing was written.")
        self.chip, self.ram, self.sizes = chip

    def fits(self, stack):
        """Stop when the firmware was built for a chip with more memory: it would crash at its first step"""
        if stack > 0x20000000 + self.ram:
            stop(f"This firmware was built for {(stack - 0x20000000) // 1024} KB of memory, but the {self.chip} on this board has "
                 f"{self.ram // 1024} KB. Nothing was written.")

    def look_around(self, said):
        """The programmer sees no board. What is connected, and what has to happen next?"""
        if windows_usb("DF11") not in ("", "OK"):
            return self.driver()
        if self.sent and time.monotonic() - self.sent[-1] < 20:
            return RESTARTS
        for port in glove_ports():
            if len(self.sent) < 2 and ask_version(port):       # our firmware can restart itself in boot mode
                with open_port(port) as p:
                    p.write(b"BOOT\n")
                self.sent.append(time.monotonic())
                return RESTARTS
            return RUNNING
        if re.search("No STM32 target|core ID", said):
            return "The ST-Link is connected, but the board does not answer. Check SWDIO, SWCLK, GND and the board's power."
        return CONNECT

    def driver(self):
        folder = os.path.dirname(os.path.dirname(self.programmer))
        found = glob.glob(os.path.join(folder, "**", "STM32Bootloader.bat"), recursive=True)
        return ("The board is in boot mode, but Windows has no driver for it. "
                + (f"Right-click this file, choose 'Run as administrator', then plug the cable in again:\n  {found[0]}" if found
                   else "The driver comes with STM32CubeProgrammer (st.com). An ST-Link works without it."))

    def run(self, how, *args):
        p = subprocess.run([self.programmer, "-c"] + how + list(args), capture_output=True, text=True, errors="replace", **HIDDEN)
        text = re.sub(r"\x1b\[[0-9;]*m", "", p.stdout + p.stderr)
        return p.returncode == 0 and not re.search(r"^\s*Error\b", text, re.M), text

    def backup(self):
        os.makedirs("backups", exist_ok=True)
        name = time.strftime("flash_%Y-%m-%d_%H%M%S")
        path, n, text = os.path.join("backups", name + ".bin"), 1, ""
        while os.path.exists(path):                # never write over an older backup
            n += 1
            path = os.path.join("backups", f"{name}_{n}.bin")
        for size in self.sizes:
            ok, text = self.run(self.how, "-u", hex(FLASH), hex(size), path)
            if ok and os.path.exists(path) and os.path.getsize(path) == size:
                print(f"Backup of the whole flash: {path} ({size // 1024} KB)")
                return
        if os.path.exists(path):
            os.remove(path)
        stop("The backup failed, so nothing was written. The programmer said:\n" + text[-600:])

    def restart(self):
        usb = self.how == ["port=USB1"]
        ok, _ = self.run(self.how, *(["--start", hex(FLASH)] if usb else ["-rst"]))
        print("The glove was restarted." if ok else "Now press NRST once to start the glove.")

    def write(self, *what, restart=True):
        ok, text = self.run(self.how, "-w", *what, "-v")
        if not ok:
            stop("Writing or verifying failed. The board may not start until this works: run the command again,\n"
                 "or restore the backup. The programmer said:\n" + text[-800:])
        print("Written and verified.", flush=True)
        if restart:
            self.restart()


def read_hex(path):
    """Intel HEX -> {address: bytes}; every line has its own checksum"""
    parts, high = [], 0
    with open(path) as f:
        for n, line in enumerate(f, 1):
            line = line.strip()
            if not line:
                continue
            try:
                raw = bytes.fromhex(line[1:])
                good = line[0] == ":" and len(raw) == raw[0] + 5 and sum(raw) & 255 == 0
            except (ValueError, IndexError):
                good = False
            if not good:
                stop(f"{path} is damaged (line {n}). Copy or build it again.")
            offset, kind, data = raw[1] << 8 | raw[2], raw[3], raw[4:-1]
            if kind == 0:
                parts.append((high + offset, data))
            elif kind == 4:
                high = int.from_bytes(data, "big") << 16
            elif kind == 2:
                high = int.from_bytes(data, "big") << 4
            elif kind == 1:
                break
        else:
            stop(f"{path} is cut off: it has no end line. Copy or build it again.")
    if not parts:
        stop(f"{path} is empty.")
    start = min(a for a, _ in parts)
    image = bytearray(b"\xff" * (max(a + len(d) for a, d in parts) - start))
    for a, d in parts:
        image[a - start:a - start + len(d)] = d
    return start, bytes(image)


def check_firmware(path):
    start, data = read_hex(path)
    if start != FLASH or len(data) < 512:
        stop(f"{path} is not firmware: it starts at {start:#x}. Nothing was written.")
    if len(data) > FIRMWARE_MAX:
        stop(f"{path} is {len(data) // 1024} KB and would overwrite the model. Build it with -Os. Nothing was written.")
    stack, reset = struct.unpack("<2I", data[:8])
    if not (0x20000000 < stack <= 0x20020000 and FLASH < reset < FLASH + len(data) and reset & 1):
        stop(f"{path} is not firmware for this glove. Nothing was written.")
    print(f"Firmware: {path}, {len(data) / 1024:.1f} KB")
    return stack


def check_model(path):
    start, data = read_hex(path)
    if start != MODEL or len(data) < HEADER.size or len(data) > MODEL_MAX:
        stop(f"{path} is not a model file from train_nn.py. Nothing was written.")
    magic, size, crc, version, classes, samples, *_, note = HEADER.unpack(data[:HEADER.size])
    if magic != 0x564E4753 or size != len(data) or crc != zlib.crc32(data[12:]) or version != 2:
        stop(f"{path} is damaged, or it was made for another firmware version. Nothing was written.")
    text = [data[i:i + 16] for i in range(HEADER.size, HEADER.size + 16 * classes, 16)]
    note, *names = [t.split(b"\0")[0].decode("ascii", "replace") for t in [note] + text]
    print(f"Model: {path}, {size / 1024:.1f} KB, {samples} samples, note: {note}")
    print(f"It knows: {', '.join(names)}")
    return note


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("what", choices=["check", "firmware", "model", "restore"])
    ap.add_argument("file", nargs="?")
    ap.add_argument("--programmer", help="path of STM32_Programmer_CLI.exe, if it is not found by itself")
    ap.add_argument("--wait", type=float, default=0, help="keep looking for the board for this many seconds")
    args = ap.parse_args()
    if args.what != "check" and not (args.file and os.path.isfile(args.file)):
        stop(f"File not found: {args.file}" if args.file else f"Which file? py install.py {args.what} <file>")
    stack = 0
    if args.what == "firmware":
        stack = check_firmware(args.file)
    elif args.what == "model":
        check_model(args.file)
    elif args.what == "restore" and os.path.getsize(args.file) not in (0x80000, 0x40000):
        stop(f"{args.file} is not a full backup. Nothing was written.")
    programmer = find_programmer(args.programmer)
    print("Programmer:", programmer)
    board = Board(programmer, args.wait)
    if args.what == "check":
        board.restart()
        return
    board.fits(stack)
    board.backup()
    board.write(*([args.file, hex(FLASH)] if args.what == "restore" else [args.file]))


if __name__ == "__main__":
    main()
