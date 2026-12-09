#!/usr/bin/env python3
"""Tiny assembler for the Helio 2400 ISA (README section 4).
usage: asm.py prog.s prog.hex [prog.lst]
Syntax: label:  MNEMONIC op, op ; comment   | .org N | .word N | .byte N,... | .string "txt" | .asciz "txt"
Registers r0..r15; numbers 123 / 0x7B / 'c'; labels usable as immediates.
Memory is big-endian: word at even address, high byte first. hex output = 8192 x 16-bit words."""
import sys, re
SUB = dict(NOP=0, HALT=1, PUSH=2, POP=3, ADD=4, MUL=5, SUB=6, DIV=7, MOD=8, AND=9, OR=10,
           XOR=11, NOT=12, MOV=13, MOVPC=14, IRET=15)
SUBFMT = dict(NOP='', HALT='', PUSH='b', POP='b', ADD='bc', MUL='bc', SUB='bc', DIV='bc', MOD='bc',
              AND='bc', OR='bc', XOR='bc', NOT='b', MOV='bc', MOVPC='b', IRET='n')

def reg(t):
    m = re.fullmatch(r'[rR](\d+)', t.strip())
    if not m or int(m.group(1)) > 15: raise ValueError('bad register ' + t)
    return int(m.group(1))

def split_ops(s):
    out, cur, q = [], '', False
    for ch in s:
        if ch == "'": q = not q
        if ch == ',' and not q: out.append(cur.strip()); cur = ''
        else: cur += ch
    if cur.strip(): out.append(cur.strip())
    return out

def strip_comment(l):
    q = None; o = ''
    for ch in l:
        if q:
            o += ch
            if ch == q: q = None
        elif ch in '"\'': q = ch; o += ch
        elif ch == ';': break
        else: o += ch
    return o.strip()

def assemble(src):
    lines = [strip_comment(l) for l in src.splitlines()]
    lab = {}; items = []  # (addr, kind, payload, srcline)
    pc = 0
    for ln, l in enumerate(lines, 1):
        while True:
            m = re.match(r'^([A-Za-z_]\w*):\s*(.*)$', l)
            if not m: break
            lab[m.group(1)] = pc; l = m.group(2)
        if not l: continue
        mn, _, rest = l.partition(' ')
        mn = mn.upper(); rest = rest.strip()
        if mn == '.ORG': pc = int(rest, 0); continue
        if mn == '.WORD': ops = split_ops(rest); items.append((pc, 'w', ops, ln)); pc += 2 * len(ops); continue
        if mn == '.BYTE': ops = split_ops(rest); items.append((pc, 'b', ops, ln)); pc += len(ops); continue
        if mn in ('.STRING', '.ASCIZ'):
            s = eval(rest); data = list(s.encode()) + [0]
            items.append((pc, 'B', data, ln)); pc += len(data)
            if mn == '.STRING': pass
            continue
        if mn == '.ALIGN':
            pc = (pc + 1) & ~1; continue
        ops = split_ops(rest)
        n = 2 if mn in ('LOADI', 'JMP', 'JZ', 'JNZ', 'CALL') else 1
        items.append((pc, 'i', (mn, ops), ln)); pc += 2 * n
    def val(t):
        t = t.strip()
        if re.fullmatch(r"'.'", t): return ord(t[1])
        if t in lab: return lab[t]
        m = re.fullmatch(r'(\w+)\s*([+-])\s*(\w+)', t)
        if m: a = val(m.group(1)); b = val(m.group(3)); return a + b if m.group(2) == '+' else a - b
        return int(t, 0)
    mem = bytearray(16384); lst = []
    def put(a, b): mem[a] = b & 0xFF
    for a, k, p, ln in items:
        if k == 'b':
            for i, o in enumerate(p): put(a + i, val(o))
        elif k == 'B':
            for i, o in enumerate(p): put(a + i, o)
        elif k == 'w':
            for i, o in enumerate(p): v = val(o); put(a + 2*i, v >> 8); put(a + 2*i + 1, v)
        else:
            mn, ops = p
            try:
                w = enc(mn, ops, val)
            except Exception as e:
                raise SystemExit('line %d: %s: %s' % (ln, mn, e))
            for i, x in enumerate(w): put(a + 2*i, x >> 8); put(a + 2*i + 1, x)
            lst.append('%06X  %-14s %s %s' % (a, ' '.join('%04X' % x for x in w), mn, ', '.join(ops)))
    return mem, lab, lst

def enc(mn, ops, val):
    I = lambda v: [(v >> 12) & 0xFFF, v & 0xFFFF]
    if mn in SUB:
        f = SUBFMT[mn]; b = c = 0
        if f == 'b': b = reg(ops[0])
        elif f == 'bc': b = reg(ops[0]); c = reg(ops[1])
        elif f == 'n': b = val(ops[0]) if ops else 0
        return [(SUB[mn] << 8) | (b << 4) | c]
    if mn == 'LOADI': v = val(ops[1]) & 0xFFFFFF; return [0x1000 | (reg(ops[0]) << 8) | (v >> 16), v & 0xFFFF]
    if mn in ('JMP', 'CALL'):
        v = val(ops[0]) & 0xFFFFFF; return [((2 if mn == 'JMP' else 5) << 12) | (v >> 16), v & 0xFFFF]
    if mn in ('JZ', 'JNZ'):
        v = val(ops[1]) & 0xFFFFFF; return [((3 if mn == 'JZ' else 4) << 12) | (reg(ops[0]) << 8) | (v >> 16), v & 0xFFFF]
    if mn == 'RET': return [0x6000]
    if mn in ('SHL', 'SHR'): return [((7 if mn == 'SHL' else 8) << 12) | (reg(ops[0]) << 8) | (reg(ops[1]) << 4)]
    if mn in ('JLT', 'JGT'):
        return [((9 if mn == 'JLT' else 10) << 12) | (reg(ops[0]) << 8) | (reg(ops[1]) << 4) | reg(ops[2])]
    if mn == 'RND': return [0xB000 | (reg(ops[0]) << 8) | (val(ops[1]) & 0xFF)]
    if mn in ('LOAD', 'STORE'):
        fl = val(ops[2]) & 1 if len(ops) > 2 else 0
        return [((12 if mn == 'LOAD' else 13) << 12) | (reg(ops[0]) << 8) | (reg(ops[1]) << 4) | fl]
    if mn in ('LOAD2', 'STORE2'):
        return [((12 if mn == 'LOAD2' else 13) << 12) | (reg(ops[0]) << 8) | (reg(ops[1]) << 4) | 1]
    if mn in ('WCHR', 'RCHR'):
        return [((14 if mn == 'WCHR' else 15) << 12) | (reg(ops[0]) << 8) | (reg(ops[1]) << 4) | reg(ops[2])]
    raise ValueError('unknown mnemonic')

if __name__ == '__main__':
    mem, lab, lst = assemble(open(sys.argv[1]).read())
    with open(sys.argv[2], 'w') as f:
        for i in range(0, 16384, 2): f.write('%02x%02x\n' % (mem[i], mem[i+1]))
    if len(sys.argv) > 3: open(sys.argv[3], 'w').write('\n'.join(lst) + '\n\n' + '\n'.join('%s = %06X' % kv for kv in sorted(lab.items(), key=lambda x: x[1])) + '\n')
    print('assembled; %d labels, end of code/data region ok' % len(lab))
