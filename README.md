# Helio 2400
### ![Per italiano, selezione qua](README-IT.md)
## Architecture and instruction set reference

The Helio 2400 is a single-core minimal complex instruction set  general-purpose computer processor with sixteen general-purpose 32 bit registers, a dedicated multiplier and divider, a 24-bit address bus and a 16-bit data bus. Opcodes are one nibble long, with opcode 0 acting as a prefix for a set of 16 subcodes, allowing the processor to have a total of 31 instructions. The majority of instructions are implemented as a single 16-bit word, with the first 5 opcodes (excluding the subcode prefix) being the only two-word instructions, allowing for simple and rapid instruction decoding. Internally, all instructions are treated as if they are 32 bits long, for decoding simplicity, being stored in a register in the CLU. The processor delegates memory selection, storage, and peripheral access to an external memory controller.

## 1. Architectural overview

| Property | Specification |
|---|---|
| Internal integer width | 32 bits, unsigned native arithmetic |
| General-purpose registers | 16 × 32 bits (R0–R15), all writable |
| External data width | 16 bits; separate input and output signals |
| External address width | 24 bits; 16,777,216 distinct address values |
| Instruction set | 31 instructions; 15 main codes, 16 subcodes |
| Instruction length | 16 or 32 bits |
| Instruction register | 32 bits |
| Program counter | 24 bits |
| Internal data buses | Three 32-bit buses (A, B & C) |
| Execution | Sequential multi-cycle instruction execution |
| Arithmetic | Add, subtract, multiply, divide, remainder; bitwise logic and logical shifts |
| Branching | Absolute and comparative immediate and relational jumps |
| Memory access | 8-or-16-bit transfers; paired 16-bit stack transfers |
| Stack | Hardware-managed, descending, configurable 1K–8K cells; switch-configurable support for x16 or x8 cells |
| Interrupts | One active-high maskable IRQ input; on interrupt, saves PC and jumps to configurable, program-modifiable register-specified memory address. |
| Random numbers | 32-bit continuously advancing xorshift PRNG |
| Boot entry | Address `0x000000` |

The address interface can represent a 16 MiB byte-addressed space when the external controller assigns one byte per address. The CPU itself does not implement a memory map, RAM, ROM, cache, MMU, GPU, peripheral controller or memory technology-specific timing. The nominal clock target, physical timing limits and implementation resource consumption are not established by these four RTL files.

## 2. Programmer-visible state

| State | Width | Behavior |
|---|---:|---|
| R0–R15 | 32| General-purpose registers |
| PC | 24 | Address of the next instruction fetch; advances by two per fetched word. 
| IT | 25 | Memory address for interrupt handling in bits 23:0. Set bit 24 high to disable interrupts, or low to enable. |
| Instruction register | 32 | Holds fetched instruction words for decoding; not directly accessible. |
| PRNG state | 32 | Internal xorshift state; sampled using RND. |

PC is exposed to software through `MOVPC`, which returns the already-advanced sequential PC, zero-extended to 32 bits. Addresses taken from registers use only the low 24 bits. PC arithmetic and address generation wrap at 24 bits. No carry, overflow, sign, or zero flag is retained for subsequent instructions.

## 3. Instruction representation

The first fetched word is stored in instruction bits 31:16. Only primary opcodes `1` through `5` fetch a second word into bits 15:0. For all other opcodes the low half is not refreshed and is not used by their implemented semantics.

```text
First word                         Second word (when required)
 15   12 11    8 7     4 3     0    15                        0
+-------+-------+-------+-------+  +---------------------------+
|   O   |   A   |   B   |   C   |  |             L             |
+-------+-------+-------+-------+  +---------------------------+
 IR31:28 IR27:24 IR23:20 IR19:16     IR15:0
```

- `O`: primary opcode. When zero, `A` is a subopcode.
- `A`, `B`, `C`: four-bit fields, usually register indices; their meaning depends on the instruction.
- `I24 = {B,C,L}`: 24-bit immediate or absolute target, with B the most significant nibble.
- `F = IR[16]`: low bit of C, used as the transfer-width flag by LOAD and STORE.
- `N = IR[23:16]`: eight-bit RND length field.

A register field is encoded directly as its number: R0 = 0, R15 = F. In the tables below hexadecimal digits are literal nibbles, lowercase letters are fields, and `x` denotes an ignored field (encode as zero for a canonical representation). `iiiiii` is six hexadecimal digits representing I24. A space between groups marks a second instruction word. This is logical word encoding; the external controller must deliver the first word before the second.

## 4. Complete instruction set

Notation: `r[a]` is register A; `u24(v)` truncates to 24 bits; `M8` and `M16` are controller-mediated byte and word transfers; `PCseq` is the PC after the complete instruction has been fetched. Arithmetic results are truncated to 32 bits. Register operands in the syntax column are illustrative and follow the actual operand order in the encoding.

### 4.1 Primary opcodes (O = 1–F)

| Encoding | Words | Instruction | Operation |
|---|---:|---|---|
| `1aii iiii` | 2 | LOADI Ra, I24 | r[a] = zero-extended I24. |
| `2xii iiii` | 2 | JMP I24 | PC = I24. |
| `3aii iiii` | 2 | JZ Ra, I24 | If r[a] == 0, PC = I24. |
| `4aii iiii` | 2 | JNZ Ra, I24 | If r[a] != 0, PC = I24. |
| `5xii iiii` | 2 | CALL I24 | Push PC as a 32-bit value; if accepted, PC = I24. |
| `6xxx` | 1 | RET | Pop return value; if accepted, PC = its low 24 bits. |
| `7abx` | 1 | SHL Ra, Rb | r[a] = logical left shift of r[a] by r[b][5:0]. |
| `8abx` | 1 | SHR Ra, Rb | r[a] = logical right shift of r[a] by r[b][5:0]. |
| `9abc` | 1 | JLT Ra, Rb, Rc | If unsigned r[a] < r[b], PC = u24(r[c]). |
| `Aabc` | 1 | JGT Ra, Rb, Rc | If unsigned r[a] > r[b], PC = u24(r[c]). |
| `Bann` | 1 | RND Ra, N | r[a] = sampled pseudorandom value masked to the requested width. |
| `Cabc` | 1 | LOAD Ra, Rb [, F] | r[a] = zero-extended M8 or M16 at u24(r[b]). |
| `Dabc` | 1 | STORE Ra, Rb [, F] | M8 or M16 at u24(r[a]) = low 8 or 16 bits of r[b]. |
| `Eabc` | 1 | WCHR Ra, Rb, Rc | M16 at u24(r[a]) = {r[b][7:0], r[c][7:0]}. |
| `Fabc` | 1 | RCHR Ra, Rb, Rc | Read M16 at u24(r[a]); put high byte in r[b], low byte in r[c], each zero-extended. |

For LOAD and STORE, encode C as `0` for an 8-bit transfer or `1` for a 16-bit transfer. Its upper three bits are ignored. These are two modes of each primary opcode, not additional primary instructions. The internal LSU names the full-word modes `LSU_LOAD2` and `LSU_STOR2`.

Personally, I think it would be fine to either encode them as LOAD2 / STORE2 in the assembly instruction set or to just give them an optional third operand from the programmer's perspective, but that is an option I leave up to the assembler implementation.

For WCHR/RCHR, the source identifies the high byte as palette/attribute data and the low byte as character data. They are general packed-byte transfers electrically. RCHR writes the high-byte destination first, then the low-byte destination on the following clock. If both destination fields name the same register, the low byte is the final value. All LSU request inputs are captured before either writeback, so a destination can also name the address register.

### 4.2 Extended opcode group (O = 0)

All sixteen entries are one word. In this group B generally identifies the destination or first operand, C the second operand.

| Encoding | Instruction | Operation |
|---|---|---|
| `00xx` | NOP | No architectural operation. |
| `01xx` | HALT | Stop instruction fetching until reset. |
| `02bx` | PUSH Rb | Push all 32 bits of r[b]. |
| `03bx` | POP Rb | Pop 32 bits into r[b]. |
| `04bc` | ADD Rb, Rc | r[b] = r[b] + r[c]. |
| `05bc` | MUL Rb, Rc | r[b] = low 32 bits of r[b] × r[c]. |
| `06bc` | SUB Rb, Rc | r[b] = r[b] − r[c]. |
| `07bc` | DIV Rb, Rc | r[b] = unsigned quotient of r[b] / r[c]. |
| `08bc` | MOD Rb, Rc | r[b] = unsigned remainder of r[b] / r[c]. |
| `09bc` | AND Rb, Rc | r[b] = r[b] AND r[c]. |
| `0Abc` | OR Rb, Rc | r[b] = r[b] OR r[c]. |
| `0Bbc` | XOR Rb, Rc | r[b] = r[b] XOR r[c]. |
| `0Cbx` | NOT Rb | r[b] = bitwise complement of r[b]. |
| `0Dbc` | MOV Rb, Rc | r[b] = r[c]. |
| `0Ebx` | MOVPC Rb | r[b] = zero-extended PCseq. |
| `0Fbx` | IRET mode | PC = RPC, clear RPC, and/or update IT according to B (section 8). |

### 4.3 Encoding examples

| Operation | Fetched 16-bit word(s) |
|---|---|
| NOP | `0000` |
| HALT | `0100` |
| LOADI R2, 0x123456 | `1212 3456` |
| ADD R2, R3 | `0423` |
| MOV R4, R2 | `0D42` |
| LOAD R2, R3 (byte) | `C230` |
| LOAD R2, R3 (word) | `C231` |
| STORE R3, R2 (word) | `D321` |
| JLT R2, R3, R4 | `9234` |
| CALL 0x001234 | `5000 1234` |
| RET | `6000` |
| WCHR R3, R2, R4 | `E324` |
| RCHR R3, R2, R4 | `F324` |
| RND R5, 8 | `B508` |
| IRET mode 0 | `0F00` |

## 5. Integer arithmetic and randomness

All native integer arithmetic and ordered comparisons are unsigned. ADD and SUB wrap modulo 2^32; MUL returns only the low 32 bits of the product. Signed values may be represented and manipulated by software, but I honestly just didn't know how to implement them myself, so I did not implement any native instruction-level arithmetic that deals with them. Thus, signed arithmetic must be emulated in software.

The shift amount is the low six bits of the second operand (0–63). Counts of 32–63 produce zero, and higher bits of the register are ignored (e.g. 64 acts as a shift by zero). SHR always fills with zeros. Divide by zero returns sentinal values depending on the method used to reach it DIV produces `0xFFFFFFFF`, MOD produces `0x00000000`. I thought these might be useful to a programmer who was aware of them as a way to fill a register or empty it with a single instruction without bloating the ISA.

### Arithmetic hardware

| Unit | Implementation | Completion |
|---|---|---|
| ALU | Combinational 32-bit operations | Register write at the execution-state clock edge |
| Comparator | A == 0, unsigned A < B, unsigned A > B | Combinational branch decision |
| Multiplier | Two-bit-at-a-time radix-4 shift/add, 32-bit accumulator | 16 iteration clocks after start; done-driven writeback |
| Divider | Unsigned shift/compare/subtract, 65-bit working register | 32 iteration clocks after start; done-driven writeback |
| Divider, zero divisor | Fixed sentinel outputs | Done asserted on start acceptance |
| RNG | Xorshift32 with output mask | Sample on execution edge, writeback in WAIT |

These iteration counts do not include instruction fetching, CLU dispatch or the final writeback edge.

The RNG is seeded to `0xDEADBEEF` on reset. Each non-reset clock advances its internal state, whether RND is executing or not:

```text
x = state
x = x XOR (x << 13)
x = x XOR (x >> 17)
x = x XOR (x << 5)
state = x                       # if prior state was zero, reseed instead
```

RND samples the pre-update state. When the high bit of N is set, the requested width is 32; otherwise the lower seven bits give the width. Widths of at least 32 return all bits, width zero returns zero, and widths 1–31 return that many low bits. Due to this implementation, the random number generator can really only be called a "pseudorandum number generator." Its results are deterministic given a known uptime and the clock cycle on which they are executed. 

## 6. Memory interface and transfers

The CPU is the module `helio2400` in the file `cpu.v`. It has the following external logical ports (not a package pinout).

| Signal | Direction | Width | Purpose |
|---|---|---:|---|
| clock | Input | 1 | Rising-edge CPU clock |
| reset | Input | 1 | Active-high reset |
| interrupt | Input | 1 | Active-high maskable IRQ |
| memready | Input | 1 | Controller ready/completion handshake |
| data_in | Input | 16 | Data returned by memory controller |
| stackconfig | Input | 3 | Stack size and address stride configuration |
| stackoffset | Input | 24 | Base address for stack cells |
| addr_out | Output | 24 | Requested address |
| data_out | Output | 16 | Data for writes |
| mem_req | Output | 1 | Memory transaction request |
| mem_write | Output | 1 | Write qualifier during request phase |
| writeword | Output | 1 | Full-word qualifier (0 byte, 1 word) |

There are 90 logical signal bits total (not including power, ground, or physical I/O implementation). The external controller arbitrates and translates requests into actual memory/peripheral accesses. There is no distinction between instruction and data address buses at the CPU boundary.

### 6.1 Transaction handshake

1. The LSU accepts a CLU operation and latches address, data, and relevant destination fields.
2. The LSU asserts `mem_req`; `mem_write`, `writeword`, `addr_out`, and `data_out` describe the transaction. The controller must capture the request and its qualifiers.
3. The controller drives `memready` low to acknowledge/busy the request. The LSU must sample this low on a rising clock edge. After that, `mem_req` and `mem_write` deassert; the controller must not depend on `mem_write` remaining asserted.
4. The controller completes the transfer, supplies valid `data_in` for a read, and drives `memready` high. The LSU samples completion on a subsequent rising edge, only after seeing the low phase.
5. The LSU performs any necessary writeback or starts the second stack transfer, then signals completion to the CLU.

The intended idle `memready` level is high. A controller that leaves ready high continuously will stall the CPU, because the LSU explicitly requires a low-to-high handshake. There is no timeout, bus-error signal or retry mechanism in the RTL. Inputs must meet the clock-domain timing requirements; the CPU contains no explicit synchronizer for `memready` or `interrupt`.

### 6.2 Data representation at the interface

| Transfer | writeword | Read/write data |
|---|---:|---|
| Byte LOAD | 0 | Read `data_in[15:8]`, zero-extend |
| Byte STORE | 0 | Drive `{register[7:0], 8'h00}` |
| Word LOAD | 1 | Read all 16 bits, zero-extend |
| Word STORE | 1 | Drive register bits 15:0 |
| Instruction fetch | 1 | Read all 16 bits |
| WCHR/RCHR | 1 | High-byte attribute, low-byte character |
| Stack transfer | 1 | One 16-bit half per transaction |

A single byte always travels in the high byte lane, even for an odd address; the external controller must handle lane selection or byte-address translation. These port conventions and instruction word ordering are explicit. The RTL does not independently establish the external controller's physical byte ordering within a 16-bit word, alignment policy, or memory map. Ordinary loads/stores have no alignment check and no automatic address increment. General 32-bit memory values require software-managed multiple transfers; PUSH/POP provide dedicated paired transfers for the stack.

## 7. Hardware stack and subroutines

The stack is designed as external memory that the CPU accesses through the LSU, though the specific implementation of this may have the stack on the same chip as the CPU itself. The SP is a 13-bit cell index, not a byte pointer. The stack grows downwards and points to the next free cell. Cell zero is unusable; with the current odd initial SP and two-cell entries, it's possible that cell one may also be unusable at maximum depth, but I'm genuinely unsure at this time. Each PUSH, POP, CALL or RET transfers two 16-bit-words of data.

### 7.1 Configuration

| stackconfig[1:0] | Initial SP / topstack | Nominal cells | Nominal bytes | Maximum 32-bit entries |
|---|---:|---:|---:|---:|
| 00 | 1023 | 1024 | 2048 | 511 |
| 01 | 2047 | 2048 | 4096 | 1023 |
| 10 | 4095 | 4096 | 8192 | 2047 |
| 11 | 8191 | 8192 | 16384 | 4095 |

`stackconfig[2]` selects the address stride: zero = one address unit per 16-bit cell (word-addressed stack region); one = two address units per cell (byte-addressed stack region).

```text
address(cell) = (stackoffset + cell × stride) mod 2^24
```

The stack top and initial SP are set on the first rising clock edge using the power-up initializer `first_boot = 0`. Subsequent resets do not reinitialize SP or the top. Hold reset while applying the initial clock and stable configuration; a physical implementation must realize the power-up initialization assumption. Keep all stack configuration inputs stable while the stack is in use; changing the size after first initialization does not update the saved top, and stride/base inputs are not fully latched as a single configuration.

### 7.2 Push and pop order

For value `0x12345678` and initial SP = S:

```text
Higher cell index
  S      0x1234     first write (high half)
  S-1    0x5678     second write (low half)
  S-2    free       SP after successful PUSH
Lower cell index
```

PUSH writes the high half at SP and low half at SP−1; after the second transfer completes, SP decreases by two. POP reads the low half at SP+1 and high half at SP+2, reconstructs the 32-bit value, increases SP by two at second completion, then writes the destination register.

CALL uses the same push mechanism but saves `{8'h00, PCseq}`. The PC changes to the immediate target only after the stack pair completes successfully. RET uses the same pop mechanism but sends the low 24 bits of the restored value to PC instead of a general-purpose register. Subroutine calls can nest up to available stack capacity; there is no automatic preservation of general-purpose registers or defined calling convention in these files.

### 7.3 Bounds and reset behavior

- A push or call is accepted only if SP >= 2; a pop or return only if SP + 2 <= topstack. Both halves are checked before any memory request is made.
- Rejected operations complete without a memory transfer, SP change or destination register write. Rejected CALL and RET leave PC at the sequential next instruction. No architectural error flag or exception is raised.
- SP changes only at completion of the second transaction. Reset before this point leaves SP at the previous committed boundary. This is not a guarantee of atomic external memory writes: a completed first half can remain in memory, and a reset after SP commit but before POP writeback can lose the popped register value.
- Bounds are checked in cell-index space, not against the board's actual mapped region. The board must provide adequate storage and prevent address wrap or unwanted region overlap.

## 8. Interrupts, boot, and halt

The processor has one interrupt vector and one dedicated return PC. `IT[24]` is an active-high mask (1 = disabled, 0 = enabled). `IT[23:0]` is the absolute handler address. Reset masks interrupts, clears the vector and RPC, and sets PC to zero.

An asserted IRQ is considered at completion of the first-word fetch of a new instruction, before decoding. If unmasked and not halted, the CLU discards the fetched word, saves its address in RPC, masks IRQ, redirects PC to the vector and begins fetching the handler. No instruction is interrupted halfway through execution or a second-word fetch. The external fetch itself has already taken place, and may occur again on return. IRQ is level-sensitive, not queued or edge-latched: a short pulse not present at the acceptance boundary may be missed. A still-asserted IRQ can retrigger once unmasked. The single RPC is not a nesting stack; To prevent interrupt collisions, `IT[24]` is set high when an interrupt is accepted, to disable further interrupts until an IRET instruction is recieved or bit 24 is set low manually, but there is no further guard against RPC corruption than this.

### 8.1 IRET modes



| B | Canonical word | IT update |
|---|---|---|
| 0 | `0F00` | Return and enable interrupts |
| 1 | `0F10` | Disable interrupts |
| 2 | `0F20` | Enable interrupts |
| 3 | `0F30` | Set interrupt jump address as PC + 2 |
| 4 | `0F40` | Set interrupt jump address as above and enable interrupts |
| 5–F | `0F50`–`0FF0` | Enable interrupts (default behavior) |

The CPU saves only PC and masks IRQ automatically; software must preserve any registers its handler modifies. IRQ does not release HALT. Reset clears HALT, PC, RPC, IT, instruction register, general-purpose registers, RNG and arithmetic/LSU transient state. SP and its configured top are retained after first initialization. The CPU does not clear external memory on reset.

## 9. Internal organization

The CLU is the central instruction sequencer. Rather than implementing arithmetic or memory protocols directly, it selects register operands, routes a result onto Bus C, controls writeback, and dispatches small operation codes or start signals to dedicated functional units.

![dataflow diagram](docs/Dataflow-diagram.png)

The drawing is a functional view: only the selected source drives the multiplexer output, not a wired electrical bus. A and B are register-file outputs; the third register read port enters the mux rather than independently driving a fourth internal architectural data bus. Bus C doubles as the third operand path and the sole register writeback path. A writeback cycle therefore cannot independently carry a different third read operand on C. The CLU sequences operations to avoid this conflict; for memory operations the LSU captures operands before later writebacks.

### 9.1 Bus C multiplexer

| Select | Source |
|---:|---|
| 0 | Register-file read port C |
| 1 | Internal Data Bus A |
| 2 | ALU result |
| 3 | LSU internal data output |
| 4 | Multiplier result |
| 5 | Divider quotient |
| 6 | Divider remainder |
| 7 | RNG result |
| 8 | Zero-extended 24-bit immediate |
| 9 | Zero-extended 24-bit PC |

The register file exposes three asynchronous reads and one rising-edge write. The write-address field is a separate control signal; Bus C carries write **data**, not the write register index. Reset clears every general-purpose register asynchronously.

### 9.2 CLU instruction cycle

| State | Role | Transition |
|---|---|---|
| FETCH1 | Request first 16-bit instruction word through LSU. On completion, either accept IRQ or latch upper IR and advance PC. | DECODE, or stay in FETCH1 for IRQ redirect/HALT |
| DECODE | Inspect primary opcode to determine instruction length. | FETCH2 for 1–5; otherwise EXECUTE |
| FETCH2 | Request second word, latch lower IR and advance PC. | EXECUTE after LSU completion |
| EXECUTE | Route register operands; complete simple operations or launch a functional unit. | FETCH1 for simple instructions; WAIT for LSU, multiplier, divider or RNG |
| WAIT | Hold instruction context, perform completion-driven writes and apply successful stack control transfers. | FETCH1 when required unit finishes; RND completes after one WAIT cycle |

Only one instruction is in execution at a time. Memory latency directly affects instruction fetch and data operations. The CLU starts MUL and DIV once in EXECUTE, then waits for the corresponding done signal. The LSU can issue separate writeback cycles before completion (notably RCHR). There is no single fixed instruction timing independent of the memory controller.

### 9.3 LSU operations and states

| Internal LSU code | Operation |
|---:|---|
| 0 | NOP |
| 1 | LOAD (byte) |
| 2 | STORE (byte) |
| 3 | LOAD2 (word) |
| 4 | STOR2 (word) |
| 5 | PUSH |
| 6 | POP |
| 7 | CALL |
| 8 | RET |
| 9 | WCHR |
| 10 | RCHR |
| 11 | FETCH |

The LSU follows IDLE → MEMWAIT → optional NEXT (second transfer) → optional WB1/WB2 → DONE → IDLE. Rejected stack operations go directly to DONE. During IDLE it captures request operands and checks stack capacity. MEMWAIT implements the external handshake; NEXT adjusts the latched address by the stack stride. WB1 and WB2 present valid destination and data pairs to the CLU. DONE returns instruction-fetch data or RET's reconstructed address as appropriate and asserts `lsu_done`.

### 9.4 ALU internal operation codes

| Code | Operation |
|---:|---|
| 0 | ADD |
| 1 | SUB |
| 2 | AND |
| 3 | OR |
| 4 | XOR |
| 5 | NOT |
| 6 | SHL |
| 7 | SHR |

The multiplier and divider have dedicated start/done signaling rather than additional ALU operation codes. Both consume A and B directly. The divider produces quotient and remainder together; the CLU chooses which output reaches Bus C.

## 10. Source organization and implementation boundary

| Supplied file | Modules / responsibility |
|---|---|
| `cpu.v` | `helio2400`: top-level integration and external ports |
| `clu.v` | `mux`, `comparator`, `register_file`, `rngen`, `clu`: datapath selection, registers, RNG, instruction decoding and control |
| `lsu.v` | `lsu`: external memory protocol, stack, packed-character transfers and writeback |
| `alu.v` | `helio_alu`, `multiplier`, `divider`: integer execution |

## 
Ultimately, the Helio 2400 was a learning project. I did what I did, I didn't understand all of it, I still don't know how real CPU designers would feel about the way I approached things, nor do I understand how they would have done things differently, or how any real-world pre-extant processors really, fundamentally, work, or how they approached and solved the problems I encountered here. I really did very little research on any of that. I wanted to learn for myself. I wanted to teach myself. I wanted to encounter the problems and figure out how to solve them myself. I hope to take what I learned from this and use it to develop a more mature architecture someday, but for now, I've gotta take a step away from this. My brain hurts, and I still have a GPU to design, after all.
