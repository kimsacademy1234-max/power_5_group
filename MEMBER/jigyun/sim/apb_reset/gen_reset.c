/* Generate a separate 512B ROM for an interrupted SW or LW.
 * Seed and register initialization repeat naturally after reset. */
#include <stdio.h>
#include <stdint.h>
#include <inttypes.h>
#include <string.h>
static uint32_t lui(unsigned rd,unsigned imm) { return (imm<<12)|(rd<<7)|0x37u; }
static uint32_t addi(unsigned rd,unsigned rs,int imm) {
    return (((uint32_t)imm&0xfffu)<<20)|(rs<<15)|(rd<<7)|0x13u;
}
static uint32_t sw(unsigned rs2,unsigned rs1,unsigned imm) {
    return ((imm>>5)<<25)|(rs2<<20)|(rs1<<15)|(2u<<12)|((imm&31u)<<7)|0x23u;
}
static uint32_t lw(unsigned rd,unsigned rs1,unsigned imm) {
    return (imm<<20)|(rs1<<15)|(2u<<12)|(rd<<7)|3u;
}
int main(int argc,char **argv) {
    if(argc!=3 || (strcmp(argv[1],"SW") && strcmp(argv[1],"LW"))) return 1;
    uint32_t rom[128];
    for(int i=0;i<128;i++) rom[i]=0x13;
    rom[0]=lui(5,0x10000); rom[1]=lui(6,0x89abd); rom[2]=addi(6,6,-529);
    rom[3]=lui(7,0x12345); rom[4]=addi(7,7,0x678); rom[5]=addi(10,0,0x55);
    rom[6]=sw(7,5,4); /* PC 0x18: seed = 0x12345678 */
    rom[7]=strcmp(argv[1],"SW")==0?sw(6,5,4):lw(10,5,4); /* PC 0x1c */
    rom[8]=0x6f; /* stop at PC 0x20 */
    FILE *f=fopen(argv[2],"w"); if(!f) return 1;
    for(int i=0;i<128;i++) fprintf(f,"%08" PRIx32 "\n",rom[i]);
    return fclose(f)!=0;
}
