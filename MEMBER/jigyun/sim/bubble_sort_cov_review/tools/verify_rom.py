#!/usr/bin/env python3
"""Independent RV32I instruction-level check of the delivered ROMs. NOT RTL."""
from pathlib import Path
import json

ROOT=Path(__file__).resolve().parents[1]
BASE=0x10000000
TOP=BASE+0x100
STACK=BASE+0x90
DONE=BASE+0x80
MASK=0xffffffff
def sign(x,bits):
    return x-(1<<bits) if x&(1<<(bits-1)) else x
def check_case(case):
    d=ROOT/'build'/f'case{case}'
    words=[int(x,16) for x in (d/'rv32i_instr.rom').read_text().split()]
    sym=json.loads((d/'symbols.json').read_text())
    labels=sym['labels']; code_words=sym['code_words']
    assert len(words)==128 and 0<code_words<=128
    assert all(x==0x13 for x in words[code_words:])
    for k,v in labels.items(): assert 0<=v<4*code_words and v%4==0
    lines=(ROOT/'plans'/f'case{case}.txt').read_text().splitlines()
    pid,n,cmp_ref,swap_ref=map(int,lines[0].split())
    inp,expected=zip(*[[int(x,16) for x in line.split()] for line in lines[1:]])
    assert pid==case and len(inp)==len(expected)==n
    # Verify the independent reference itself in signed order.
    assert tuple(sorted(inp,key=lambda x:sign(x,32)))==expected
    assert cmp_ref==n*(n-1)//2
    assert swap_ref==sum(sign(x,32)>sign(y,32) for i,x in enumerate(inp) for y in inp[i+1:])
    x=[None]*32;x[0]=0
    mem={}; pc=0; steps=0
    reads=writes=stack_reads=stack_writes=comp=swaps=init=0
    min_sp=TOP; sp_active=False; complete=False
    def get(i):
        assert x[i] is not None, f'Uninitialized x{i} at PC {pc:x}'
        return x[i]
    def put(i,val):
        if i: x[i]=val&MASK
    while steps<200000:
        assert pc%4==0 and 0<=pc<4*code_words, f'Invalid PC {pc:x}'
        if pc==labels['compare_pair']: comp+=1
        if pc==labels['swap']: swaps+=1
        if pc==labels['done']:
            assert complete and get(2)==TOP
            assert words[pc//4]==0x6f
            break
        w=words[pc//4]; steps+=1
        op=w&0x7f; rd=(w>>7)&31; f3=(w>>12)&7
        a=(w>>15)&31; b=(w>>20)&31; f7=(w>>25)&127
        nxt=pc+4
        if op==0x37:
            put(rd,w&0xfffff000)
        elif op==0x13:
            if f3==0: put(rd,get(a)+sign(w>>20,12))
            elif f3==7: put(rd,get(a)&sign(w>>20,12))
            elif f3==1 and f7==0: put(rd,get(a)<<b)
            else: raise AssertionError(f'Invalid I ALU {w:08x}')
        elif op==0x33 and f3==0 and f7 in (0,0x20):
            put(rd,get(a)+get(b) if f7==0 else get(a)-get(b))
        elif op in (0x03,0x23) and f3==2:
            ofs=sign(w>>20,12) if op==0x03 else sign(((w>>25)<<5)|((w>>7)&31),12)
            addr=(get(a)+ofs)&MASK
            assert addr%4==0
            is_array=BASE<=addr<BASE+4*n
            is_stack=STACK<=addr<TOP
            assert is_array or is_stack or addr==DONE, f'Invalid memory address {addr:08x}'
            assert sp_active
            if op==0x03:
                assert addr in mem and addr!=DONE
                if is_array:
                    assert init==n
                    reads+=1
                else: stack_reads+=1
                put(rd,mem[addr])
            else:
                val=get(b)
                if is_array:
                    if init<n:
                        assert addr==BASE+4*init and val==inp[init]
                        init+=1
                    writes+=1
                elif is_stack: stack_writes+=1
                else:
                    assert val==1 and not complete and get(2)==TOP
                    complete=True
                mem[addr]=val
        elif op==0x63 and f3 in (4,5):
            ofs=sign(((w>>31)<<12)|(((w>>7)&1)<<11)|(((w>>25)&0x3f)<<5)|(((w>>8)&0xf)<<1),13)
            less=sign(get(a),32)<sign(get(b),32)
            if (less if f3==4 else not less): nxt=pc+ofs
        elif op==0x6f:
            ofs=sign(((w>>31)<<20)|(((w>>12)&0xff)<<12)|(((w>>20)&1)<<11)|(((w>>21)&0x3ff)<<1),21)
            put(rd,nxt); nxt=pc+ofs
        elif op==0x67 and f3==0:
            dest=(get(a)+sign(w>>20,12))&~1
            put(rd,nxt); nxt=dest
        else:
            raise AssertionError(f'Unsupported instruction {w:08x} at {pc:08x}')
        if x[2]==TOP: sp_active=True
        if sp_active:
            assert STACK<=get(2)<=TOP and get(2)%16==0
            min_sp=min(min_sp,get(2))
        pc=nxt
    else: raise AssertionError('Instruction model timeout')
    assert init==n and complete and mem[DONE]==1
    assert tuple(mem[BASE+4*i] for i in range(n))==expected
    assert (comp,swaps,reads,writes)==(cmp_ref,swap_ref,2*(cmp_ref+swap_ref),n+2*swap_ref)
    assert stack_reads>0 and stack_writes>0 and TOP-min_sp<=112
    assert all(get(i)==0 for i in (8,9,18,19,20))
    result=dict(case=case,n=n,code_bytes=4*code_words,instructions=steps,
                comparisons=comp,swaps=swaps,array_reads=reads,array_writes=writes,
                stack_reads=stack_reads,stack_writes=stack_writes,peak_stack_bytes=TOP-min_sp,
                final_words=n,result='MODEL_ONLY_PASS')
    print('MODEL_ONLY '+' '.join(f'{k}={v}' for k,v in result.items()))
    return result

if __name__=='__main__':
    out=[check_case(i) for i in range(1,8)]
    print('Instruction model: 7/7 PASS; actual RTL/VCS remains unexecuted.')
