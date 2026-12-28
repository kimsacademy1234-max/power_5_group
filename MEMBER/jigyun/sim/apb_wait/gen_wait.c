/* Host C generator: one ROM, eight monitored APB instructions.
 * Repeat the same ROM for four independently selected wait lengths. */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <inttypes.h>

static uint32_t rom[128];
static unsigned pos;
static void emit(uint32_t word) { rom[pos++] = word; }

static uint32_t lui(unsigned rd, uint32_t imm20) {
    return (imm20 << 12) | (rd << 7) | 0x37u;
}
static uint32_t itype(unsigned opc, unsigned f3, unsigned rd, unsigned rs1, int imm) {
    return (((uint32_t)imm & 0xfffu) << 20) | (rs1 << 15) | (f3 << 12) | (rd << 7) | opc;
}
static uint32_t store(unsigned f3, unsigned rs2, unsigned rs1, int imm) {
    uint32_t u = (uint32_t)imm & 0xfffu;
    return ((u >> 5) << 25) | (rs2 << 20) | (rs1 << 15) | (f3 << 12) | ((u & 31u) << 7) | 0x23u;
}
static void test(FILE *p, unsigned id, unsigned op, unsigned f3,
                 unsigned rd, int offset, uint32_t before) {
    int writing = op >= 24;
    uint32_t instruction = writing ? store(f3,6,5,offset) : itype(3,f3,rd,5,offset);
    /* Existing CTP manifest: id op PC instr rs1 rs2 rd A B imm off address word probe */
    fprintf(p,"%u %u %08x %08" PRIx32 " 5 %u %u 10000000 %08" PRIx32 " %d 0 %08" PRIx32 " %08" PRIx32 " -1\n",
            id,op,pos*4u,instruction,writing?6u:0u,rd,
            writing?UINT32_C(0x89abcdef):UINT32_C(0),offset,
            UINT32_C(0x10000000)+(uint32_t)offset,before);
    emit(instruction);
}
int main(int argc, char **argv) {
    if(argc!=3) { fprintf(stderr,"usage: gen_wait ROM PLAN\n"); return 1; }
    for(unsigned i=0;i<128;i++) rom[i]=0x00000013u;
    FILE *p=fopen(argv[2],"w");
    if(!p) { perror(argv[2]); return 1; }
    fputs("8\n",p);
    emit(lui(5,0x10000));                   /* x5 = RAM base */
    emit(lui(6,0x89abd));
    emit(itype(0x13,0,6,6,-529));           /* x6 = 0x89abcdef */
    emit(lui(7,0x12345));
    emit(itype(0x13,0,7,7,0x678));          /* x7 = 0x12345678 */
    for(unsigned r=10;r<=14;r++) emit(itype(0x13,0,r,0,0x55));
    emit(store(2,7,5,4));                  /* seed RAM, monitored by APB protocol watcher */
    test(p,0,24,0,0,5,0x12345678);         /* SB -> 0x1234ef78 */
    test(p,1,25,1,0,6,0x1234ef78);         /* SH -> 0xcdefef78 */
    test(p,2,26,2,0,4,0xcdefef78);         /* SW -> 0x89abcdef */
    test(p,3,19,0,10,4,0x89abcdef);        /* LB -> 0xffffffef */
    test(p,4,20,1,11,4,0x89abcdef);        /* LH -> 0xffffcdef */
    test(p,5,21,2,12,4,0x89abcdef);        /* LW -> 0x89abcdef */
    test(p,6,22,4,13,4,0x89abcdef);        /* LBU -> 0x000000ef */
    test(p,7,23,5,14,4,0x89abcdef);        /* LHU -> 0x0000cdef */
    emit(0x0000006fu);                      /* stop: jal x0,0 */
    if(fclose(p)!=0) return 1;
    FILE *r=fopen(argv[1],"w");
    if(!r) { perror(argv[1]); return 1; }
    for(unsigned i=0;i<128;i++) fprintf(r,"%08" PRIx32 "\n",rom[i]);
    return fclose(r)!=0;
}
