# Helio 2400 on Digilent Arty S7-25 (xc7s25csga324-1)

Minimal SoC around the unmodified `helio2400` CPU (../../cpu.v, clu.v, lsu.v, alu.v).

## Files
| File | Purpose |
|---|---|
| `helio_soc.v` | CPU + 16 KiB BRAM + memory controller (README sec. 6.1 handshake) + UART TX + LEDs |
| `arty_s7_top.v`, `arty_s7.xdc` | board top (12 MHz clock F14, BTN0 G15 reset, UART TX R12, RX V12, LEDs E18 F13 E13 H15) |
| `asm.py` | tiny assembler for the ISA in the main README section 4 |
| `gen_prog.py` -> `prog.s` -> `prog.hex` | self-checking test program (generator, source, BRAM init) |
| `tb.v` | iverilog testbench with a 115200 8N1 UART decoder |
| `build.tcl` | Vivado batch flow -> `helio_arty_s7.bit` |

## Memory map (byte addresses, big-endian words; byte lane = addr[0], byte data travels in the high lane)
| Address | Function |
|---|---|
| `0x000000-0x003FFF` | RAM, boot at 0. Stack region at `0x003800-0x003FFF` |
| `0x800000` | UART_DATA: write sends the low byte (word store) / the byte of a byte store |
| `0x800002` | UART_STATUS: bit 0 = TX busy (poll until 0 before writing) |
| `0x800004` | LEDS: bits 3:0 (read/write) |

`stackconfig = 3'b100` (1024 cells, byte-addressed stride 2), `stackoffset = 0x003800`; `interrupt` tied low.
The controller keeps `memready` high when idle, drives it low the cycle after seeing `mem_req`, and raises it
again 3 clocks later with `data_in` valid (words need even addresses; byte loads at any address).

## Build / run
```
python3 gen_prog.py && python3 asm.py prog.s prog.hex prog.lst     # regenerate program
iverilog -g2012 -o sim tb.v helio_soc.v ../../{cpu,clu,lsu,alu}.v && vvp sim   # simulate (~20 s)
vivado -mode batch -source build.tcl           # run from this directory
```
Load `helio_arty_s7.bit` with Vivado Hardware Manager / openFPGALoader. Open the Arty's USB-UART
(`/dev/ttyUSB1` or the second COM port) at **115200 8N1**.

## Expected UART output
```
Helio 2400 self-test
ADD P
SUB-wrap P
... (49 checks, each "<name> P"; a failure prints "<name> F")
RND16<=FFFF P

HELIO 2400 OK
HELIO 2400 OK      <- repeated about every 0.3 s forever
```
If any check failed the summary line is `HELIO 2400 FAIL`. Press BTN0 (reset) to rerun from the start.

## LEDs
Right after the check list all 4 LEDs are off; then a single lit LED walks LD4..LD7 (bit 0 -> bit 3) one
step about every 0.3 s. A stuck/dark LED pattern means the CPU did not finish the self-test.
(LED0 = E18, LED1 = F13, LED2 = E13, LED3 = H15.)

## Notes
No CPU bugs were found against the README spec by this test set. Not covered: interrupts/IRET, HALT.
