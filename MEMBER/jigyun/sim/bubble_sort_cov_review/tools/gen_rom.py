#!/usr/bin/env python3
"""Encode the hand-translated RV32I assembly; uses host CPP, not cross GCC."""
from pathlib import Path
import json
import re
import subprocess
import sys

base = Path(__file__).resolve().parents[1]
reg = {name:i for i,name in enumerate(
    'zero ra sp gp tp t0 t1 t2 s0 s1 a0 a1 a2 a3 a4 a5 a6 a7 s2 s3 s4 s5 s6 s7 s8 s9 s10 s11 t3 t4 t5 t6'.split())}
def r(name):
    return reg[name]
def imm(v,bits):
    if not -(1 << (bits-1)) <= v < (1 << (bits-1)):
        raise ValueError(f'{v} does not fit a signed {bits}-bit immediate')
    return v & ((1 << bits)-1)
def num(s):
    return int(s,0)
def encode(line, pc, labels):
    a=re.split(r'[\s,()]+',line.strip()); a=[x for x in a if x]
    op=a[0]
    if op=='lui':
        val=num(a[2]); assert 0<=val<2**20
        return val<<12 | r(a[1])<<7 | 0x37
    if op in ('addi','andi','slli'):
        f3={'addi':0,'andi':7,'slli':1}[op]
        v=num(a[3])
        if op=='slli':
            assert 0<=v<32
        else:
            v=imm(v,12)
        return v<<20 | r(a[2])<<15 | f3<<12 | r(a[1])<<7 | 0x13
    if op in ('add','sub'):
        f7=0x20 if op=='sub' else 0
        return f7<<25 | r(a[3])<<20 | r(a[2])<<15 | r(a[1])<<7 | 0x33
    if op in ('lw','jalr'):
        f3=2 if op=='lw' else 0
        opcode=0x03 if op=='lw' else 0x67
        return imm(num(a[2]),12)<<20 | r(a[3])<<15 | f3<<12 | r(a[1])<<7 | opcode
    if op=='sw':
        v=imm(num(a[2]),12)
        return (v>>5)<<25 | r(a[1])<<20 | r(a[3])<<15 | 2<<12 | (v&31)<<7 | 0x23
    if op in ('blt','bge'):
        v=labels[a[3]]-pc; assert v%2==0
        v=imm(v,13)
        f3=4 if op=='blt' else 5
        return ((v>>12)&1)<<31 | ((v>>5)&63)<<25 | r(a[2])<<20 | r(a[1])<<15 | f3<<12 | ((v>>1)&15)<<8 | ((v>>11)&1)<<7 | 0x63
    if op=='jal':
        v=labels[a[2]]-pc; assert v%2==0
        v=imm(v,21)
        return ((v>>20)&1)<<31 | ((v>>1)&1023)<<21 | ((v>>11)&1)<<20 | ((v>>12)&255)<<12 | r(a[1])<<7 | 0x6f
    raise ValueError(f'Unsupported instruction: {line}')

for case in range(1,8):
    folder=base/'build'/f'case{case}'; folder.mkdir(parents=True,exist_ok=True)
    source=subprocess.check_output(['gcc','-E','-P','-x','assembler-with-cpp',f'-DCASE_ID={case}',str(base/'bubble_rv32i.S')],text=True)
    lines=[]; labels={}
    for line in source.splitlines():
        line=line.split('//')[0].strip()
        if not line: continue
        if line.endswith(':'):
            assert line[:-1] not in labels
            labels[line[:-1]]=4*len(lines)
        else: lines.append(line)
    words=[encode(line,4*i,labels) for i,line in enumerate(lines)]
    if len(words)>128: raise SystemExit(f'Case {case} ROM too large: {len(words)*4}')
    reverse={}
    for label,pc in labels.items(): reverse.setdefault(pc,[]).append(label)
    with (folder/'bubble.lst').open('w') as f:
        for i,(word,line) in enumerate(zip(words,lines)):
            for label in reverse.get(4*i,[]): f.write(f'{label}:\n')
            f.write(f'  {4*i:08x}  {word:08x}  {line}\n')
    (folder/'symbols.json').write_text(json.dumps({'labels':labels,'code_words':len(words)},indent=2)+'\n')
    (folder/'bubble_case.S').write_text(source)
    (folder/'rv32i_instr.rom').write_text(''.join(f'{word:08x}\n' for word in words+[0x13]*(128-len(words))))
    print(f'DIRECT_ENCODED case={case} code={4*len(words)}/512 bytes; padded ROM=128 words')
