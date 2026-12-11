; SYSINFO: a system report for the OpenAC-1 and the Apple-1.
;
; Reports the CPU type, a RAM/ROM map and what the ROM holds, using only what the 6502 itself can
; detect, so it runs the same on an original Apple-1. Output is 40 columns, uppercase, CR only.
;
;
; Memory probing saves, tests and restores one byte per page with interrupts off. Two I/O areas are
; never probed: $D000-$DFFF (reading the PIA's keyboard data clears the key-ready flag; only the
; two control registers are read) and $C000-$C0FF (any access there toggles the cassette
; interface's tape output).
;
; Build: see README.md. Runs at $0280 (280R); returns to the monitor. The zero-page bytes it uses
; ($E0-$F5) are saved at the start and restored at the end.

        .setcpu "6502"          ; must run on an NMOS 6502: CMOS opcodes are written as .byte

ECHO    = $FFEF                 ; Woz monitor: print A (preserves A, X, Y)
GETLINE = $FF1F                 ; Woz monitor: new line, then read a command line
KBD     = $D010                 ; PIA keyboard data (reading clears the key-ready flag)
KBDCR   = $D011                 ; PIA keyboard control: bit 7 set when a key is waiting
DSPCR   = $D013                 ; PIA display control

CR      = $0D
SIZECOL = 9                     ; column of the value after a label
RANGECOL = 15                   ; column of an address range after a size

; Page classes, shown as-is in the memory map.
C_RAM   = 'R'
C_MIRROR = 'M'
C_ROM   = 'O'
C_NONE  = '-'
C_IO    = 'I'

; Zero page, $E0-$F5.
ptr     = $E0                   ; 2: pointer to the page under test (low byte stays 0)
ptr2    = $E2                   ; 2: pointer to a lower page, for the mirror check
page    = $E4                   ; page under test
saved   = $E5                   ; byte saved during a probe
after   = $E6                   ; byte read back during a probe
crc     = $E7                   ; 2: CRC-16 (lo, hi)
cnt     = $E9                   ; pages left in a CRC run
bitop   = $EA                   ; target of the SMB0 test: must be $EA, the NOP opcode
strp    = $EB                   ; 2: string pointer
col     = $ED                   ; output column
runcls  = $EE                   ; class being counted or listed
num     = $EF                   ; prdec work byte
printed = $F0                   ; prdec: a digit has been printed
padcol  = $F1                   ; pad_to target
region  = $F2                   ; offset into the region table
more    = $F3                   ; print_ranges: a range has been printed
vpage   = $F4                   ; describe: high byte of the address
vlo     = $F5                   ; describe: low byte of the address
ZP_FIRST = $E0
ZP_LAST  = $F5

JT      = $40                   ; JMP ($00FF) test: landing spots at $0040 and $0140

.assert bitop = $EA, error, "bitop must be at $EA (the NOP opcode)"

; ---------------------------------------------------------------------------------------------

        .segment "CODE"

start:  cld
        ; Save the zero-page bytes this program uses, so BASIC's and Krusader's survive it.
        ldx #ZP_LAST-ZP_FIRST
@zsave: lda ZP_FIRST,x
        sta zsave,x
        dex
        bpl @zsave
        lda #0
        sta col
        jsr print
        .byte CR, "SYSTEM REPORT", CR, "-------------", CR, 0

        php
        sei
        jsr cpu_detect
        sta cputype
        jsr jmp_bug_test
        sta jmpbug
        jsr probe_memory
        plp

        ; CPU
        jsr print
        .byte "CPU", 0
        jsr pad_label
        lda cputype
        asl
        tax
        lda cpu_names,x
        sta strp
        lda cpu_names+1,x
        sta strp+1
        jsr puts
        jsr newline
        lda #SIZECOL
        jsr pad_to
        jsr print
        .byte "JMP ($XXFF) PAGE BUG: ", 0
        lda jmpbug
        beq @nobug
        jsr print
        .byte "YES", CR, 0
        jmp @ram
@nobug: jsr print
        .byte "NO", CR, 0

        ; RAM, ROM, mirrors, I/O
@ram:
        jsr print
        .byte "RAM", 0
        lda #C_RAM
        jsr class_line
        jsr print
        .byte "ROM", 0
        lda #C_ROM
        jsr class_line
        lda #C_MIRROR
        sta runcls
        jsr count_class
        beq @nomirror
        jsr print
        .byte "MIRRORS", 0
        lda #C_MIRROR
        jsr class_line
@nomirror:
        jsr print
        .byte "I/O      $C000-$C0FF $D000-$DFFF", CR, 0

        ; PIA control registers: reading them has no side effects (bits 7-6 are interrupt flags)
        jsr print
        .byte "PIA      KBD CR $", 0
        lda KBDCR
        jsr prbyte
        jsr print
        .byte "  DSP CR $", 0
        lda DSPCR
        jsr prbyte
        jsr newline
        jsr newline

        ; What the ROM areas hold
        lda #0
        sta region
@region:
        jsr region_line
        lda region
        clc
        adc #REGION_SIZE
        sta region
        cmp #REGION_END
        bne @region

        ; Vectors and where they point, if anything is at $FF00
        lda classtab+$FF
        cmp #C_NONE
        beq @novec
        jsr newline
        jsr print
        .byte "NMI", 0
        jsr pad_label
        lda $FFFB
        ldx $FFFA
        jsr describe
        jsr print
        .byte "RESET", 0
        jsr pad_label
        lda $FFFD
        ldx $FFFC
        jsr describe
        jsr print
        .byte "IRQ/BRK", 0
        jsr pad_label
        lda $FFFF
        ldx $FFFE
        jsr describe
@novec:
        jsr print
        .byte CR, "PRESS A KEY FOR THE MEMORY MAP", 0
        jsr waitkey
        jsr newline

        ; Memory map: one row per 4K, one character per page
        jsr print
        .byte CR, "MEMORY MAP  (1 CHARACTER = 256 BYTES)", CR, CR
        .byte "      0123456789ABCDEF", CR, 0
        ldx #0
@row:   lda #'$'
        jsr putc
        txa
        jsr prbyte
        jsr print
        .byte "00 ", 0
@cell:  lda classtab,x
        jsr putc
        inx
        txa
        and #$0F
        bne @cell
        jsr newline
        txa
        bne @row
        jsr print
        .byte CR, "R=RAM M=MIRROR O=ROM -=NONE", CR
        .byte "I=I/O, NOT PROBED", CR, 0
        ldx #ZP_LAST-ZP_FIRST
@zrest: lda zsave,x
        sta ZP_FIRST,x
        dex
        bpl @zrest
        jmp GETLINE

; ---------------------------------------------------------------------------------------------
; CPU detection. Returns A: 0 = NMOS 6502, 1 = 65C02, 2 = 65C02 with RMB/SMB, 3 = 65816/65802.

cpu_detect:
        ; In decimal mode $99 + $01 = $00. The NMOS 6502 sets Z from the binary result ($9A), the
        ; CMOS parts from the decimal one.
        sed
        clc
        lda #$99
        adc #$01
        cld
        beq @cmos
        lda #0
        rts
@cmos:
        ; $EB is XBA on the 65816 (swap A and B) and a one-byte NOP on the 65C02.
        lda #1
        .byte $EB
        lda #2
        .byte $EB
        cmp #1
        bne @c02
        lda #3
        rts
@c02:
        ; $87 $EA is SMB0 $EA on Rockwell and WDC parts. On a 65C02 without the bit instructions
        ; $87 is a one-byte NOP, and $EA after it is NOP too. (Never run on a 65816: $87 is STA [dp].)
        lda #0
        sta bitop
        .byte $87, bitop
        lda bitop
        and #1
        clc
        adc #1
        rts

; ---------------------------------------------------------------------------------------------
; JMP ($00FF) test. Returns A = 1 if the NMOS page bug is present, 0 if not.
; The NMOS 6502 takes the high byte of the target from $0000 instead of $0100: with $00FF = JT,
; $0000 = $00 and $0100 = $01 it lands at $00JT, the 65C02 at $01JT. Each spot gets a copy of
; jt_stub returning its own answer. Everything is saved and restored; interrupts are off.

jmp_bug_test:
        ldx #JT_STUB_LEN-1
@save:  lda JT,x
        sta jsave,x
        lda $0100+JT,x
        sta jsave+JT_STUB_LEN,x
        lda jt_stub,x
        sta JT,x
        sta $0100+JT,x
        dex
        bpl @save
        lda #1
        sta JT+1                ; LDA #1 at $00JT
        lda #0
        sta $0100+JT+1          ; LDA #0 at $01JT
        lda $00
        sta jsave+2*JT_STUB_LEN
        lda $FF
        sta jsave+2*JT_STUB_LEN+1
        lda $0100
        sta jsave+2*JT_STUB_LEN+2
        lda #JT
        sta $FF
        lda #$00
        sta $00
        lda #$01
        sta $0100
        .byte $6C, $FF, $00     ; JMP ($00FF): ca65 refuses it because of this very bug
jt_back:
        sta after
        lda jsave+2*JT_STUB_LEN
        sta $00
        lda jsave+2*JT_STUB_LEN+1
        sta $FF
        lda jsave+2*JT_STUB_LEN+2
        sta $0100
        ldx #JT_STUB_LEN-1
@rest:  lda jsave,x
        sta JT,x
        lda jsave+JT_STUB_LEN,x
        sta $0100+JT,x
        dex
        bpl @rest
        lda after
        rts

jt_stub:
        lda #0
        jmp jt_back
JT_STUB_LEN = * - jt_stub

.assert JT + JT_STUB_LEN <= ZP_FIRST, error, "JMP test spot overlaps the zero-page variables"

; ---------------------------------------------------------------------------------------------
; Memory probe: fills classtab with one class per page.

probe_memory:
        lda #0
        sta ptr
        sta ptr2
        sta page
@page:  lda page
        sta ptr+1
        cmp #$C0                ; cassette interface I/O
        beq @io
        cmp #$D0
        bcc @test
        cmp #$E0
        bcs @test
@io:    lda #C_IO
        bne @store
@test:  jsr test_write
        bne @readonly
        jsr find_mirror         ; A = C_RAM or C_MIRROR
        jmp @store
@readonly:
        ; An undriven bus usually returns the last byte on it: for LDA (ptr),Y that is ptr+1, the
        ; page number. A page that reads as its own number throughout is taken as empty.
        ldy #0
@empty: lda (ptr),y
        cmp page
        bne @rom
        iny
        bne @empty
        lda #C_NONE
        bne @store
@rom:   lda #C_ROM
@store: ldx page
        sta classtab,x
        inc page
        bne @page
        rts

; The only code that writes to the page under test. Between each write and its restore nothing
; else runs, so the test byte (offset PROBE_OFS in every page) must not be inside this code or the
; zero-page variables. Interrupts are off.
probe_code:

; Z set if the byte at (ptr),PROBE_OFS holds both its complement and its own value.
test_write:
        ldy #PROBE_OFS
        lda (ptr),y
        sta saved
        eor #$FF
        sta (ptr),y
        lda (ptr),y
        sta after
        lda saved
        sta (ptr),y             ; restore
        cmp (ptr),y
        bne @done
        lda saved
        eor #$FF
        cmp after
@done:  rts

; A = C_MIRROR if writing the page under test changes the same byte of a lower RAM page,
; otherwise C_RAM.
find_mirror:
        ldy #PROBE_OFS
        ldx #0
@lower: cpx page
        beq @ram
        lda classtab,x
        cmp #C_RAM
        bne @next
        stx ptr2+1
        lda (ptr2),y
        cmp (ptr),y
        bne @next               ; different bytes: not the same memory
        lda (ptr),y
        sta saved
        eor #$FF
        sta (ptr),y
        lda (ptr2),y
        sta after
        lda saved
        sta (ptr),y             ; restore
        eor #$FF
        cmp after
        beq @mirror
@next:  inx
        bne @lower
@ram:   lda #C_RAM
        rts
@mirror:
        lda #C_MIRROR
        rts

probe_end:

PROBE_OFS = <(probe_code + $80)
.assert probe_end - probe_code < $80, error, "probe code too long for PROBE_OFS"
.assert PROBE_OFS < ZP_FIRST || PROBE_OFS > ZP_LAST, error, "PROBE_OFS hits a zero-page variable"

; ---------------------------------------------------------------------------------------------
; Report helpers

; Count pages of class runcls; returns the count in A, Z set if none.
count_class:
        ldx #0
        ldy #0
@l:     lda classtab,x
        cmp runcls
        bne @n
        iny
@n:     inx
        bne @l
        tya
        rts

; After a label: size of class A in K, then each range of it. Ends the line.
class_line:
        sta runcls
        jsr pad_label
        jsr count_class
        bne @some
        jsr print
        .byte "NONE", 0
        jmp newline
@some:  pha
        lsr
        lsr
        jsr prdec
        pla
        and #3
        beq @k
        cmp #2
        beq @half
        bcs @3q
        jsr print
        .byte ".25", 0
        jmp @k
@half:  jsr print
        .byte ".5", 0
        jmp @k
@3q:    jsr print
        .byte ".75", 0
@k:     lda #'K'
        jsr putc
        jsr print_ranges
        jmp newline

; Each run of class runcls as $XX00-$YYFF, one per line at RANGECOL.
print_ranges:
        lda #0
        sta more
        ldx #0
@scan:  lda classtab,x
        cmp runcls
        beq @start
        inx
        bne @scan
        rts
@start: lda more
        beq @first
        jsr newline
@first: lda #RANGECOL
        jsr pad_to
        lda #'$'
        jsr putc
        txa
        jsr prbyte
        jsr print
        .byte "00-$", 0
        lda #1
        sta more
@run:   inx
        beq @last
        lda classtab,x
        cmp runcls
        beq @run
@last:  dex
        txa
        jsr prbyte
        jsr print
        .byte "FF", 0
        inx
        bne @scan
        rts

; One line for the ROM region at offset region in the region table.
region_line:
        ldx region
        lda #'$'
        jsr putc
        lda regions,x
        jsr prbyte
        jsr print
        .byte "00", 0
        jsr pad_label
        ldx region
        lda #0
        sta regmatch,x
        ldy regions,x
        lda classtab,y
        cmp #C_NONE
        bne @check
        lda regions+6,x         ; text for an empty region
        sta strp
        lda regions+7,x
        sta strp+1
        jsr puts
        jmp newline
@check: jsr region_crc
        ldx region
        lda crc
        cmp regions+2,x
        bne @unknown
        lda crc+1
        cmp regions+3,x
        bne @unknown
        lda #1
        sta regmatch,x
        lda regions+4,x
        sta strp
        lda regions+5,x
        sta strp+1
        jsr puts
        jmp newline
@unknown:
        jsr print
        .byte "UNKNOWN, CRC $", 0
        lda crc+1
        ldx crc
        jsr prword
        jmp newline

; CRC-16/CCITT-FALSE (poly $1021, start $FFFF) of the region at offset region.
region_crc:
        ldx region
        lda regions,x
        sta ptr+1
        lda regions+1,x
        sta cnt
        lda #0
        sta ptr
        lda #$FF
        sta crc
        sta crc+1
        ldy #0
@byte:  lda (ptr),y
        eor crc+1
        sta crc+1
        ldx #8
@bit:   asl crc
        rol crc+1
        bcc @nox
        lda crc+1
        eor #$10
        sta crc+1
        lda crc
        eor #$21
        sta crc
@nox:   dex
        bne @bit
        iny
        bne @byte
        inc ptr+1
        dec cnt
        bne @byte
        rts

; Print the address in A (high) and X (low), then what is there: the name of an identified ROM
; region, otherwise the page's class. Ends the line.
describe:
        sta vpage
        stx vlo
        lda #'$'
        jsr putc
        lda vpage
        ldx vlo
        jsr prword
        lda #' '
        jsr putc
        ldx #0
@reg:   lda regmatch,x
        beq @nextreg
        lda vpage
        cmp regions,x
        bcc @nextreg
        sec
        sbc regions,x
        cmp regions+1,x
        bcs @nextreg
        lda regions+4,x         ; inside an identified region
        sta strp
        lda regions+5,x
        sta strp+1
        jsr puts
        jmp newline
@nextreg:
        txa
        clc
        adc #REGION_SIZE
        tax
        cpx #REGION_END
        bne @reg
        ldx vpage
        lda classtab,x
        ldx #0
@cls:   cmp class_chars,x
        beq @found
        inx
        cpx #CLASS_COUNT-1
        bne @cls
@found: txa
        asl
        tax
        lda class_names,x
        sta strp
        lda class_names+1,x
        sta strp+1
        jsr puts
        lda vpage
        bne @notzp
        jsr print
        .byte ", ZERO PAGE", 0
@notzp: cmp #1
        bne @done
        jsr print
        .byte ", STACK PAGE", 0
@done:  jmp newline

; ---------------------------------------------------------------------------------------------
; Output

; Print A, tracking the column.
putc:   jsr ECHO
        pha
        cmp #CR
        bne @n
        lda #0
        sta col
        pla
        rts
@n:     inc col
        pla
        rts

newline:
        lda #CR
        jmp putc

; Pad with spaces to column A.
pad_to: sta padcol
@l:     lda col
        cmp padcol
        bcs @d
        lda #' '
        jsr putc
        jmp @l
@d:     rts

pad_label:
        lda #SIZECOL
        jmp pad_to

; Print the zero-terminated string at strp; leaves strp at the terminator.
puts:   ldy #0
@l:     lda (strp),y
        beq @d
        jsr putc
        iny
        bne @l
@d:     tya
        clc
        adc strp
        sta strp
        bcc @x
        inc strp+1
@x:     rts

; Print the zero-terminated string that follows the JSR, then continue after it.
print:  pla
        clc
        adc #1
        sta strp
        pla
        adc #0
        sta strp+1
        jsr puts
        lda strp+1
        pha
        lda strp
        pha
        rts

; Print A as two hex digits.
prbyte: pha
        lsr
        lsr
        lsr
        lsr
        jsr prnib
        pla
prnib:  and #$0F
        ora #'0'
        cmp #'9'+1
        bcc @p
        adc #6                  ; carry is set: adds 7
@p:     jmp putc

; Print A (high) and X (low) as four hex digits.
prword: jsr prbyte
        txa
        jmp prbyte

; Print A in decimal, without leading zeros.
prdec:  sta num
        lda #0
        sta printed
        ldx #2
@digit: ldy #0
@sub:   lda num
        cmp dectab,x
        bcc @out
        sbc dectab,x
        sta num
        iny
        bne @sub
@out:   tya
        bne @print
        cpx #0
        beq @print
        lda printed
        beq @skip
@print: tya
        ora #'0'
        jsr putc
        sta printed
@skip:  dex
        bpl @digit
        rts

waitkey:
        lda KBDCR
        bpl waitkey
        lda KBD
        rts

; ---------------------------------------------------------------------------------------------

        .segment "RODATA"

dectab: .byte 1, 10, 100

cpu_names:
        .word n_nmos, n_c02, n_c02bit, n_816
n_nmos:   .byte "6502 (NMOS)", 0
n_c02:    .byte "65C02", 0
n_c02bit: .byte "65C02 WITH RMB/SMB", 0
n_816:    .byte "65816/65802", 0

; Regions of the top 8K: first page, pages, expected CRC, name. The CRCs are CRC-16/CCITT-FALSE of
; the same ranges of hardware/WozMonAndBASIC.bin.
; $C100 is the cassette interface (ACI) ROM: CRC of the 256 bytes in the RC6502 project's
; wozaci.list.
regions:
        .byte $C1, $01
        .word $921D, n_aci, n_noaci
        .byte $E0, $10
        .word $A5D6, n_basic, n_empty
        .byte $F0, $0F
        .word $7CCD, n_krusader, n_empty
        .byte $FF, $01
        .word $53E0, n_woz, n_empty
REGION_SIZE = 8
REGION_END = * - regions

n_aci:      .byte "CASSETTE INTERFACE", 0
n_noaci:    .byte "NO CASSETTE INTERFACE", 0
n_empty:    .byte "EMPTY", 0
n_basic:    .byte "INTEGER BASIC", 0
n_krusader: .byte "KRUSADER 1.2", 0
n_woz:      .byte "WOZ MONITOR", 0

; Page classes in describe; the last entry is the fallback.
class_chars:
        .byte C_RAM, C_MIRROR, C_ROM, C_NONE, C_IO, 0
CLASS_COUNT = * - class_chars
class_names:
        .word c_ram, c_mirror, c_rom, c_none, c_io, c_unknown
c_ram:      .byte "RAM", 0
c_mirror:   .byte "RAM MIRROR", 0
c_rom:      .byte "ROM", 0
c_none:     .byte "NOTHING", 0
c_io:       .byte "I/O", 0
c_unknown:  .byte "?", 0

; ---------------------------------------------------------------------------------------------

        .segment "BSS"

cputype:  .res 1
jmpbug:   .res 1
zsave:    .res ZP_LAST-ZP_FIRST+1
jsave:    .res 2*JT_STUB_LEN+3
regmatch: .res REGION_END
classtab: .res 256
