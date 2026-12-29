# pc_en / ir_en / alu_src 비교용 시험 프로그램 (v1, v2, v3 공통)
def r(f7,rs2,rs1,f3,rd,op):return f7<<25|rs2<<20|rs1<<15|f3<<12|rd<<7|op
def i(imm,rs1,f3,rd,op):return (imm&0xfff)<<20|rs1<<15|f3<<12|rd<<7|op
def s(imm,rs2,rs1,f3):return ((imm>>5)&0x7f)<<25|rs2<<20|rs1<<15|f3<<12|(imm&31)<<7|0x23
def b(imm,rs2,rs1,f3):return ((imm>>12)&1)<<31|((imm>>5)&63)<<25|rs2<<20|rs1<<15|f3<<12|((imm>>1)&15)<<8|((imm>>11)&1)<<7|0x63
def j(imm,rd):return ((imm>>20)&1)<<31|((imm>>1)&0x3ff)<<21|((imm>>11)&1)<<20|((imm>>12)&0xff)<<12|rd<<7|0x6f
P=[(0x10000<<12|5<<7|0x37,'lui   x5, 0x10000'),
 (i(0x55,0,0,6,0x13),'addi  x6, x0, 0x55'),
 (r(0x20,5,6,0,8,0x33),'sub   x8, x6, x5'),
 (s(4,8,5,2),'sw    x8, 4(x5)'),
 (r(0,6,6,0,7,0x33),'add   x7, x6, x6'),
 (s(0,7,5,2),'sw    x7, 0(x5)'),
 (i(0,5,2,10,0x03),'lw    x10, 0(x5)'),
 (b(8,7,10,0),'beq   x10, x7, +8   (taken)'),
 (i(1,0,0,11,0x13),'addi  x11, x0, 1    (skip)'),
 (b(8,7,10,1),'bne   x10, x7, +8   (not taken)'),
 (1<<12|12<<7|0x17,'auipc x12, 1'),
 (j(8,1),'jal   x1, +8'),
 (i(2,0,0,11,0x13),'addi  x11, x0, 2    (skip)'),
 (i(0x3c,0,0,13,0x67),'jalr  x13, 0x3c(x0)'),
 (i(3,0,0,11,0x13),'addi  x11, x0, 3    (skip)'),
 (j(0,0),'jal   x0, 0         (end)')]
w=[x for x,_ in P]+[0x13]*(1024-len(P))
open('rv32i_instr.rom','w').write('\n'.join('%08x'%x for x in w)+'\n')
open('program.lst','w').write('\n'.join('%02x  %08x  %s'%(k*4,x,t) for k,(x,t) in enumerate(P))+'\n')
