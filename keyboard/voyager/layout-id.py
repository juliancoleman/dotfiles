"""Ask the Voyager which layout it runs.

ZSA's firmware answers on its raw-HID interface with the text it was built with: "YlKva/QzXnDn" for the
Oryx layout and revision it came with, "dotfiles/voyager" for this repository's firmware.
"""
import glob
import os
import select
import sys

RAW_HID = bytes([0x06, 0x60, 0xFF, 0x09, 0x61])  # usage page 0xFF60, usage 0x61
ZSA = "00003297"
GET_FIRMWARE_VERSION = 0x00
END = b"\xfe"

for path in sorted(glob.glob("/sys/class/hidraw/hidraw*")):
    try:
        uevent = open(f"{path}/device/uevent").read()
        descriptor = open(f"{path}/device/report_descriptor", "rb").read()
    except OSError:
        continue
    if ZSA not in uevent or not descriptor.startswith(RAW_HID):
        continue
    device = os.open("/dev/" + os.path.basename(path), os.O_RDWR)
    try:
        os.write(device, bytes([0x00, GET_FIRMWARE_VERSION]) + bytes(31))  # report number, then 32 bytes
        ready, _, _ = select.select([device], [], [], 2.0)
        answer = os.read(device, 64) if ready else b""
    finally:
        os.close(device)
    if answer[:1] == bytes([GET_FIRMWARE_VERSION]):
        print(answer[1:].split(END)[0].rstrip(b"\x00").decode("ascii", "replace"))
        sys.exit(0)
sys.exit("no ZSA keyboard answered")
