"""Convert a binary into Woz monitor text, as the Nano's LOAD types it.

Usage: python bin2woz.py input.bin origin output.BIN [run]

origin is hex (e.g. 0280). The first line is "0280: ..." and the following lines ": ...", 8 bytes
each. With run, a final "0280R" line starts the program once it is loaded. Lines end in LF, like
the other files on the SD card.
"""
import sys


def main():
    if len(sys.argv) not in (4, 5) or (len(sys.argv) == 5 and sys.argv[4] != "run"):
        sys.exit(__doc__)
    data = open(sys.argv[1], "rb").read()
    origin = int(sys.argv[2], 16)
    if not data:
        sys.exit("empty input")
    if origin + len(data) > 0x10000:
        sys.exit("program runs past $FFFF")
    lines = []
    for i in range(0, len(data), 8):
        prefix = "%04X:" % origin if i == 0 else ":"
        lines.append(prefix + "".join(" %02X" % b for b in data[i:i + 8]))
    if len(sys.argv) == 5:
        lines.append("%04XR" % origin)
    with open(sys.argv[3], "w", newline="\n") as f:
        f.write("\n".join(lines) + "\n")


if __name__ == "__main__":
    main()
