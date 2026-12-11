# SYSINFO

A system report for the OpenAC-1 that uses only what the 6502 itself can detect, so it runs the
same on an original Apple-1. Output is 40 columns, uppercase, plain text.

## Running it

`LOAD SYSINFO.BIN` from the SD card. The file ends with `0280R`, so it starts by itself; to run it
again, type `280R` at the monitor. It prints the report, waits for a key, prints the memory map
and returns to the monitor. It loads at $0280-$0978 and uses $0979-$0ABD for its variables and
page table. It uses $E0-$F5 in zero page, but saves those bytes at the start and restores them at
the end, so BASIC's and Krusader's zero-page state survives it (Krusader keeps its symbol table
pointers and mini-monitor registers there).

## What it reports

- **CPU**: NMOS 6502, 65C02, 65C02 with the Rockwell/WDC bit instructions (RMB/SMB), or
  65816/65802.
  - In decimal mode, $99 + $01 sets Z on CMOS parts and clears it on the NMOS 6502, which sets Z
    from the binary result.
  - On a CMOS part, `$EB` (XBA on the 65816, a one-byte NOP on the 65C02) separates the 65816.
  - On a 65C02, `$87 $EA` sets bit 0 of $EA where SMB0 exists and is two NOPs where it doesn't.
  - WDC and Rockwell 65C02s are not told apart: the instructions that differ (STP, WAI) stop the
    CPU.
  - A second, independent check: `JMP ($00FF)`. The NMOS 6502 takes the target's high byte from
    $0000 instead of $0100 (the page bug the 65C02 fixed). The test puts a 5-byte stub at $0040
    and at $0140, each returning its own answer, and restores all the bytes it used. The report
    shows `JMP ($XXFF) PAGE BUG: YES` (NMOS) or `NO`.
- **RAM, ROM and mirrors**, in K and as address ranges, and a memory map with one character per
  256-byte page:
  - **RAM**: the test byte holds both its complement and its original value.
  - **Mirror**: RAM where writing the test byte changes the same byte of a lower RAM page.
  - **ROM**: not writable, and not empty.
  - **None**: not writable, and every byte reads as the page's own high address byte. That is what
    the 6502 usually reads from an undriven bus: the last byte on the bus, here the pointer's high
    byte.
  - **I/O**: never probed.
    - $C000-$C0FF: on the cassette interface (ACI), any access there toggles the tape output.
    - $D000-$DFFF: reading the PIA's keyboard data clears the key-ready flag.
- **PIA control registers**: $D011 (keyboard) and $D013 (display), which can be read without side
  effects. The Woz monitor writes $A7 to both, but bits 7 and 6 are read-only interrupt flags, so
  they normally read back as $27. Bit 7 reads as 1 only while a flag is set: a key waiting
  (keyboard), or a display acknowledgment not yet cleared by a read of $D012.
- **ROM contents**: CRC-16/CCITT-FALSE of four regions, matched against known contents. Anything
  else shows as UNKNOWN with its CRC.
  - $C100-$C1FF: the cassette interface ROM, from the RC6502 project's `wozaci.list`. Empty shows as
    NO CASSETTE INTERFACE.
  - $E000-$EFFF, $F000-$FEFF and $FF00-$FFFF: Integer BASIC, Krusader 1.2 and the Woz monitor, from
    `hardware/WozMonAndBASIC.bin`. Empty shows as EMPTY.
  - These regions are checked whether they hold ROM or RAM, so BASIC loaded into RAM at $E000, as
    on an original Apple-1, is identified too.
- **Vectors**: NMI, RESET and IRQ/BRK from $FFFA-$FFFF, each with what is at its target: the name of
  an identified region, or the page's class (RAM, ROM, I/O...), noting the zero and stack pages.

The memory probe tests one byte per page (an offset chosen at build time to lie outside the probe
code and its zero-page variables), restores it immediately, and runs with interrupts off. Memory
outside the program keeps its contents.

## Building

With cc65's `ca65` and `ld65` (output files are not kept in the repository):

```
ca65 -o sysinfo.o sysinfo.s
ld65 -C sysinfo.cfg -o sysinfo.bin sysinfo.o
python bin2woz.py sysinfo.bin 0280 ../../SDcard/SYSINFO.BIN run
```

`bin2woz.py` writes Woz monitor text (`0280: ...`, then `: ...` lines of 8 bytes) with LF line
endings, like the other `.BIN` files on the SD card. `run` adds the final `0280R`.
