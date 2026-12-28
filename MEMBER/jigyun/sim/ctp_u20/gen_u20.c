/* Two missing CTP immediate bins, one for LUI and one for AUIPC. */
#include <stdint.h>
#include <stdio.h>
#include <inttypes.h>
#include <stdlib.h>

int main(int argc,char **argv) {
    uint32_t rom[128];
    const uint32_t imm=0x7fffe;
    const uint32_t lui=(imm<<12)|(10u<<7)|0x37;
    const uint32_t auipc=(imm<<12)|(11u<<7)|0x17;
    if(argc!=3) {fprintf(stderr,"usage: gen_u20 ROM PLAN\n");return 1;}
    for(int i=0;i<128;i++) rom[i]=0x00000013; // NOP
    rom[0]=0x00000513; // ADDI x10,x0,0
    rom[1]=0x00000593; // ADDI x11,x0,0
    rom[2]=lui;        // PC 0x08: LUI x10,0x7fffe
    rom[4]=auipc;      // PC 0x10: AUIPC x11,0x7fffe
    rom[6]=0x0000006f; // stop loop
    FILE *r=fopen(argv[1],"w");if(!r){perror(argv[1]);return 1;}
    for(int i=0;i<128;i++) fprintf(r,"%08" PRIx32 "\n",rom[i]);
    if(fclose(r)!=0) return 1;
    FILE *p=fopen(argv[2],"w");if(!p){perror(argv[2]);return 1;}
    fputs("2\n",p);
    fprintf(p,"0 33 00000008 %08" PRIx32 " 0 0 10 00000000 00000000 %u 0 10000000 00000000 -1\n",lui,(unsigned)imm);
    fprintf(p,"1 34 00000010 %08" PRIx32 " 0 0 11 00000000 00000000 %u 0 10000000 00000000 -1\n",auipc,(unsigned)imm);
    return fclose(p)!=0;
}
