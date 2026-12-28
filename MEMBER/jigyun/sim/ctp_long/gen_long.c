/* One ROM per CTP gap. Two monitored instructions: IUT + target marker.
 * Host generator only: it never claims a DUT PASS.
 */
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <inttypes.h>
#include <sys/stat.h>
#include <errno.h>

#define WORDS 4096
#define BASE 0x100
#define LOOP 0x0000006fu
static uint32_t rom[WORDS];
static FILE *index_file;
static int case_id;
enum { ADDI = 10, BEQ = 27, BNE, BLT, BGE, BLTU, BGEU, JAL = 35 };
static const char *branch_name[] = {"BEQ","BNE","BLT","BGE","BLTU","BGEU"};
static const int branch_f3[] = {0,1,4,5,6,7};

static uint32_t addi(int rd, int rs1, int imm) {
    return (((uint32_t)imm & 0xfff) << 20) | ((uint32_t)rs1 << 15) |
           ((uint32_t)rd << 7) | 0x13;
}
static uint32_t jal(int rd, int off) {
    uint32_t u = (uint32_t)off & 0x1fffff;
    return ((u>>20)<<31) | (((u>>1)&0x3ff)<<21) |
           (((u>>11)&1)<<20) | (((u>>12)&0xff)<<12) | ((uint32_t)rd<<7) | 0x6f;
}
static uint32_t branch(int f3, int off) {
    uint32_t u = (uint32_t)off & 0x1fff;
    return ((u>>12)<<31) | (((u>>5)&0x3f)<<25) | (6u<<20) | (5u<<15) |
           ((uint32_t)f3<<12) | (((u>>1)&0xf)<<8) | (((u>>11)&1)<<7) | 0x63;
}
static void fail(const char *msg) { perror(msg); exit(1); }
static FILE *out(const char *path) {
    FILE *f=fopen(path,"w"); if(!f) fail(path); return f;
}
static void close_file(FILE *f) { if(fclose(f)!=0) fail("fclose"); }
static void row(FILE *f,int id,int op,int pc,uint32_t instr,int r1,int r2,int rd,
                uint32_t a,uint32_t b,int imm,int off) {
    fprintf(f,"%d %d %08x %08" PRIx32 " %d %d %d %08" PRIx32 " %08" PRIx32
              " %d %d 10000000 00000000 -1\n",
            id,op,(unsigned)pc,instr,r1,r2,rd,a,b,imm,off);
}
static void generate(const char *dir,int op,const char *name,int off,int a,int b) {
    char path[1024], batch[64];
    int src=BASE+(off<0?-off:0), dst=src+off;
    int hi=(src+2048)/4096, lo=src-hi*4096;
    int marker=0x200+case_id, id=case_id*2;
    int rd=op==JAL?10:0;
    uint32_t instr=op==JAL?jal(rd,off):branch(branch_f3[op-BEQ],off);
    uint32_t mark=addi(21,0,marker);
    for(int i=0;i<WORDS;i++) rom[i]=LOOP;
    // Configure initial registers. Bootstrap via JALR, not the transfer under test.
    rom[0]=addi(5,0,a); rom[1]=addi(6,0,b);
    rom[2]=addi(21,0,0); rom[3]=addi(10,0,0x55);
    rom[4]=((uint32_t)hi<<12)|(7u<<7)|0x37; // lui x7,hi
    rom[5]=addi(7,7,lo);
    rom[6]=(7u<<15)|0x67; // jalr x0,0(x7)
    rom[src/4]=instr;
    rom[dst/4]=mark;
    // Source+4 and target+4 retain a self-loop fence; wrong path cannot
    // accidentally execute this target marker via sequential fall-through.
    snprintf(batch,sizeof(batch),"%02d_%s_%c%d",case_id,name,off<0?'M':'P',abs(off));
    snprintf(path,sizeof(path),"%s/%s.rom",dir,batch);
    FILE *f=out(path);
    for(int i=0;i<WORDS;i++) fprintf(f,"%08" PRIx32 "\n",rom[i]);
    close_file(f);
    snprintf(path,sizeof(path),"%s/%s.txt",dir,batch);
    f=out(path);fprintf(f,"2\n");
    row(f,id,op,src,instr,op==JAL?0:5,op==JAL?0:6,rd,(uint32_t)a,(uint32_t)b,0,off);
    row(f,id+1,ADDI,dst,mark,0,0,21,0,0,marker,0);
    close_file(f);
    fprintf(index_file,"%s %s %d %d %08x %08x %08" PRIx32 " %08" PRIx32 " %d\n",
            batch,name,id,off,(unsigned)src,(unsigned)dst,instr,mark,marker);
    case_id++;
}
int main(int argc,char **argv) {
    const int joff[]={-8192,-4096,-2048,-1024,-512,512,1024,2048,4096,8192};
    const int boff[]={2048,4092,-4096};
    const int av[]={7,7,-1,1,1,-1}, bv[]={7,-7,1,-1,-1,1};
    char path[1024];
    if(argc!=2) {fprintf(stderr,"usage: gen_long OUTPUT_DIR\n");return 1;}
    if(mkdir(argv[1],0755)!=0 && errno!=EEXIST) fail("mkdir");
    snprintf(path,sizeof(path),"%s/index.txt",argv[1]);index_file=out(path);
    for(int k=0;k<10;k++) generate(argv[1],JAL,"JAL",joff[k],0,0);
    for(int n=0;n<6;n++) for(int k=0;k<3;k++)
        generate(argv[1],BEQ+n,branch_name[n],boff[k],av[n],bv[n]);
    close_file(index_file);
    printf("Generated %d transfer cases, %d monitored instructions, 16 KiB ROM per case.\n",case_id,case_id*2);
    return case_id==28?0:1;
}
