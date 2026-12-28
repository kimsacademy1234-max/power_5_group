// Host C test generator: RV32I IUT cases + 128-word ROM batches.
// No DUT result is generated here. SV Scoreboard independently predicts results.
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <errno.h>

enum {ADD,SUB,SLL,SLT,SLTU,XOR,SRL,SRA,OR,AND,
      ADDI,SLTI,SLTIU,XORI,ORI,ANDI,SLLI,SRLI,SRAI,
      LB,LH,LW,LBU,LHU,SB,SH,SW,BEQ,BNE,BLT,BGE,BLTU,BGEU,LUI,AUIPC,JAL,JALR,NOP};
enum {R,I,IL,S,B,U,J,JR,N};
typedef struct {const char *name; int group, f3, f7, opcode, size;} Op;
static const Op ops[]={
 {"ADD",R,0,0,0x33,0},{"SUB",R,0,32,0x33,0},{"SLL",R,1,0,0x33,0},{"SLT",R,2,0,0x33,0},{"SLTU",R,3,0,0x33,0},
 {"XOR",R,4,0,0x33,0},{"SRL",R,5,0,0x33,0},{"SRA",R,5,32,0x33,0},{"OR",R,6,0,0x33,0},{"AND",R,7,0,0x33,0},
 {"ADDI",I,0,0,0x13,0},{"SLTI",I,2,0,0x13,0},{"SLTIU",I,3,0,0x13,0},{"XORI",I,4,0,0x13,0},{"ORI",I,6,0,0x13,0},{"ANDI",I,7,0,0x13,0},
 {"SLLI",I,1,0,0x13,0},{"SRLI",I,5,0,0x13,0},{"SRAI",I,5,32,0x13,0},
 {"LB",IL,0,0,3,1},{"LH",IL,1,0,3,2},{"LW",IL,2,0,3,4},{"LBU",IL,4,0,3,1},{"LHU",IL,5,0,3,2},
 {"SB",S,0,0,0x23,1},{"SH",S,1,0,0x23,2},{"SW",S,2,0,0x23,4},
 {"BEQ",B,0,0,0x63,0},{"BNE",B,1,0,0x63,0},{"BLT",B,4,0,0x63,0},{"BGE",B,5,0,0x63,0},{"BLTU",B,6,0,0x63,0},{"BGEU",B,7,0,0x63,0},
 {"LUI",U,0,0,0x37,0},{"AUIPC",U,0,0,0x17,0},{"JAL",J,0,0,0x6f,0},{"JALR",JR,0,0,0x67,0},{"NOP",N,0,0,0x13,0}
};
static const char *groups[]={"R","I","IL","S","B","U","J","J","N"};
static const uint32_t edges[]={0,1,2,0x80000000u,0x80000001u,0x7fffffffu,0x7ffffffeu,0xffffffffu,0xfffffffeu,0xaaaaaaaau,0x55555555u,0x40000002u};
static const int imm12[]={0,1,2,3,4,8,16,32,64,128,256,512,1023,1024,2047,-2048,-2047,-2,-1,1795};
static const int sh_edges[]={0,1,19,30,31};
// Table 17 describes a 20-bit variant of Table 11 (27 bins); use one representative per analogous bin.
static const int imm20[]={0,1,2,3,4,8,16,32,64,128,256,512,1024,2048,4096,8192,16384,32768,65536,131072,262143,262144,524287,-524288,-524287,-2,-1};
// The 27-bin U20 definition is checked by audit; a randomp representative is recorded separately.
typedef struct {int id,op,r1,r2,rd,imm,off,odd; uint32_t a,b,addr,word; int pc,probe; uint32_t instr;} Case;
static uint32_t rom[200], saved[200]; // temporary safety margin, emitted ROM is exactly 128 words
static Case cases[128];
static int pos,n,seq,batch,op_now;
static FILE *indexf,*allf,*blocked;
static const char *out;
static void die(const char *s){fprintf(stderr,"%s\n",s);exit(1);}
static void mkdir_ok(const char *s){if(mkdir(s,0777)&&errno!=EEXIST)die("mkdir failed");}
static uint32_t enc_i(int opc,int f,int d,int a,int i){return ((uint32_t)i&0xfff)<<20 | (uint32_t)a<<15 | (uint32_t)f<<12 | (uint32_t)d<<7 | opc;}
static uint32_t enc_r(int f7,int f3,int d,int a,int b){return (uint32_t)f7<<25|(uint32_t)b<<20|(uint32_t)a<<15|(uint32_t)f3<<12|(uint32_t)d<<7|0x33;}
static uint32_t enc_u(int opc,int d,uint32_t imm){return (imm&0xfffff)<<12|(uint32_t)d<<7|opc;}
static uint32_t enc_s(int f,int a,int b,int off){uint32_t u=(uint32_t)off&0xfff;return (u>>5)<<25|(uint32_t)b<<20|(uint32_t)a<<15|(uint32_t)f<<12|(u&31)<<7|0x23;}
static uint32_t enc_b(int f,int a,int b,int off){uint32_t u=(uint32_t)off&0x1fff;return ((u>>12)&1)<<31|((u>>5)&63)<<25|(uint32_t)b<<20|(uint32_t)a<<15|(uint32_t)f<<12|((u>>1)&15)<<8|((u>>11)&1)<<7|0x63;}
static uint32_t enc_j(int d,int off){uint32_t u=(uint32_t)off&0x1fffff;return ((u>>20)&1)<<31|((u>>1)&1023)<<21|((u>>11)&1)<<20|((u>>12)&255)<<12|(uint32_t)d<<7|0x6f;}
static void emit(uint32_t w){if(pos>=200)die("temporary ROM overflow");rom[pos++]=w;}
static void pad_to(int p){while(pos<p)emit(0x13);}
static void li(int r,uint32_t a){if(r){emit(enc_u(0x37,r,(a+0x800u)>>12));emit(enc_i(0x13,0,r,r,a&0xfff));}else if(a)die("x0 operand nonzero");}
static int scratch(Case c,int other){for(int r=31;r>0;r--)if(r!=c.r1&&r!=c.r2&&r!=c.rd&&r!=other)return r;die("no scratch");return 0;}
static int branch_taken(Case c){switch(c.op){case BEQ:return c.a==c.b;case BNE:return c.a!=c.b;case BLT:return (int32_t)c.a<(int32_t)c.b;case BGE:return (int32_t)c.a>=(int32_t)c.b;case BLTU:return c.a<c.b;case BGEU:return c.a>=c.b;}return 0;}
static int has_dest(int g){return g!=S&&g!=B;}
static void operands(Case c,int g){
 if(g==R||g==B||g==I||g==IL||g==S||g==JR)li(c.r1,c.a);
 if(g==R||g==B||g==S){if(c.r2!=c.r1)li(c.r2,c.b);else if(c.a!=c.b)die("inconsistent alias");}
}
static uint32_t encoding(Case c){Op o=ops[c.op];switch(o.group){
 case R:return enc_r(o.f7,o.f3,c.rd,c.r1,c.r2);
 case I:return enc_i(o.opcode,o.f3,c.rd,c.r1,c.imm|(o.f7<<5));
 case IL:case JR:return enc_i(o.opcode,o.f3,c.rd,c.r1,c.imm);
 case S:return enc_s(o.f3,c.r1,c.r2,c.imm);
 case B:return enc_b(o.f3,c.r1,c.r2,c.off);
 case U:return enc_u(o.opcode,c.rd,c.imm);
 case J:return enc_j(c.rd,c.off);
 default:return 0x13;}}
static void build(Case *c){
 Op o=ops[c->op];int g=o.group, landing=-1, entry=-1, end;
 c->probe=-1;
 // Initialize RAM through real SW, never force DUT internals.
 if(g==IL||g==S){
  int s1=scratch(*c,0),s2=scratch(*c,s1);
  li(s1,c->addr&~3u);li(s2,c->word);emit(enc_s(2,s1,s2,0));
  c->a=c->addr-(uint32_t)c->imm;
 }
 if(has_dest(g)&&c->rd&&c->rd!=c->r1&&c->rd!=c->r2)li(c->rd,0x13579bdf);
 // JALR base must be computed from actual PC and target. li emits exactly two words.
 if(g==JR){
  int predicted=pos+2+(c->off<0?1+(-c->off/4):0);
  c->a=(uint32_t)(4*predicted+c->off-c->imm+c->odd);
 }
 operands(*c,g);
 // Backward landing: skip it during setup; taken branch returns to landing
 // and executes a JAL to the continuation. For large NOT-TAKEN B offsets
 // no landing is required, and those are explicitly not long-taken tests.
 int local_ctl=(g==B||g==J||g==JR)&&c->off>=-256&&c->off<=256;
 if(local_ctl&&c->off<0){
  entry=pos;emit(0x13);landing=pos;emit(0x13);
  pad_to(landing-c->off/4);rom[entry]=enc_j(0,4*(pos-entry));
 }
 c->pc=4*pos;c->instr=encoding(*c);emit(c->instr);
 if(local_ctl&&c->off>0)pad_to(c->pc/4+c->off/4);
 end=pos;
 if(landing>=0)rom[landing]=enc_j(0,4*(end-landing));
 // An actual read of x0 after the IUT (not a hardwired TB value).
 if(has_dest(g)&&c->rd==0){c->probe=4*pos;emit(enc_i(0x13,0,31,0,0));}
}
static void row(FILE *f,Case c){fprintf(f,"%d %d %08x %08x %d %d %d %08x %08x %d %d %08x %08x %d\n",c.id,c.op,c.pc,c.instr,c.r1,c.r2,c.rd,c.a,c.b,c.imm,c.off,c.addr,c.word,c.probe);}
static void flush(void){
 if(!n)return;
 char dir[512],p[600];snprintf(dir,sizeof dir,"%s/%s_%04d",out,ops[op_now].name,batch++);mkdir_ok(dir);
 snprintf(p,sizeof p,"%s/rom.hex",dir);FILE *f=fopen(p,"w");if(!f)die("rom open");
 for(int i=0;i<128;i++)fprintf(f,"%08x\n",i<pos?rom[i]:i==pos?enc_j(0,0):0x13u);
 fclose(f);
 snprintf(p,sizeof p,"%s/cases.txt",dir);f=fopen(p,"w");if(!f)die("plan open");fprintf(f,"%d\n",n);
 for(int i=0;i<n;i++){row(f,cases[i]);row(allf,cases[i]);}fclose(f);
 fprintf(indexf,"%s %s %s %d %d\n",groups[ops[op_now].group],ops[op_now].name,strrchr(dir,'/')+1,n,pos+1);
 pos=0;n=0;
}
static void add(Case c){
 if(c.op!=op_now){flush();op_now=c.op;batch=0;}
 c.id=seq++;int old=pos;memcpy(saved,rom,sizeof rom);
 Case t=c;build(&t);
 if(pos>=128){pos=old;memcpy(rom,saved,sizeof rom);flush();t=c;build(&t);if(pos>=128)die("case does not fit ROM");}
 cases[n++]=t;
}
static Case basic(int op,int r1,int r2,int rd,uint32_t a,uint32_t b,int imm,int off){
 Case c={0};c.op=op;c.r1=r1;c.r2=r2;c.rd=rd;c.a=a;c.b=b;c.imm=imm;c.off=off;c.addr=0x10000024;c.word=0x89abcdef;c.probe=-1;
 return c;
}
static void memory_case(int op,int r1,int r2,int rd,int imm,int addr,uint32_t val,uint32_t b){
 Case c=basic(op,r1,r2,rd,0,b,imm,0);c.addr=0x10000000u+addr;
 int sz=ops[op].size,shift=(addr&3)*8;uint32_t mask=sz==4?0xffffffffu:(1u<<(sz*8))-1u;
 c.word=ops[op].group==IL?(0xa5c37e19u&~(mask<<shift))|((val&mask)<<shift):0xa5c37e19u;
 add(c);
}
static void non_taken(int op,uint32_t *a,uint32_t *b){
 *a=0;*b=0; if(op==BEQ||op==BGE||op==BGEU)*b=1;
}
int main(int argc,char **argv){
 out=argc>1?argv[1]:"ctp_batches";mkdir_ok(out);char p[512];
 snprintf(p,sizeof p,"%s/index.txt",out);indexf=fopen(p,"w");
 snprintf(p,sizeof p,"%s/all_cases.txt",out);allf=fopen(p,"w");
 snprintf(p,sizeof p,"%s/constraints.txt",out);blocked=fopen(p,"w");
 if(!indexf||!allf||!blocked)die("output open");
 op_now=-1;
 for(int op=ADD;op<=AND;op++){
  for(int a=0;a<12;a++)for(int b=0;b<12;b++)add(basic(op,5,6,10,edges[a],edges[b],0,0));
  for(int r=0;r<32;r++){
   uint32_t v=r?0x80000001u:0;
   add(basic(op,r,(r+1)%32,(r+2)%32,v,(r+1)%32?2:0,0,0));
   add(basic(op,r,r,10,v,v,0,0)); // rs1=rs2 all registers
   add(basic(op,r, r==6?5:6,r,v,1,0,0)); // rd=rs1
   add(basic(op,r==5?6:5,r,r,1,v,0,0)); // rd=rs2
   add(basic(op,r,r,r,v,v,0,0)); // all alias
  }
 }
 for(int op=ADDI;op<=SRAI;op++){
  for(int a=0;a<12;a++)for(int b=0;b<(op>=SLLI?5:20);b++)
   add(basic(op,5,0,10,edges[a],0,op>=SLLI?sh_edges[b]:imm12[b],0));
  for(int r=0;r<32;r++){
   add(basic(op,r,0,(r+1)%32,r?0x80000001u:0,0,1,0));
   add(basic(op,r,0,r,r?0x80000001u:0,0,1,0));
   if(op>=SLLI)add(basic(op,5,0,10,0x80000001u,0,r,0));
  }
 }
 for(int op=LB;op<=SW;op++){
  int sz=ops[op].size,load=ops[op].group==IL;uint32_t mask=sz==4?0xffffffffu:(1u<<(sz*8))-1u;
  uint32_t patterns[]={0,1,mask>>1,(mask>>1)+1,mask};
  for(int a=0;a<8;a+=sz)for(int b=0;b<(load?5:12);b++)
   memory_case(op,5,load?0:6,load?10:0,4,32+a,load?patterns[b]:0,load?0:edges[b]);
  for(int i=0;i<20;i++)memory_case(op,5,load?0:6,load?10:0,imm12[i],32,patterns[i%5],0x89abcdef);
  for(int r=0;r<32;r++){
   int base=r==0?5:r;
   if(load){
    memory_case(op,base,0,r,4,32,patterns[r%5],0);
    if(r)memory_case(op,r,0,r,-4,32,patterns[r%5],0);
   }else{
    if(base==r){ // choose different source; same register alias is not a CTP S requirement
     memory_case(op,base,base==6?7:6,0,4,32,0,0x89abcdef);
    }
    memory_case(op,r==5?6:5,r,0,4,32,0,r?edges[r%12]:0);
   }
  }
  memory_case(op,5,load?0:6,load?10:0,0,0,mask,0x89abcdef);
  memory_case(op,5,load?0:6,load?10:0,-4,256-sz,mask,0x89abcdef);
 }
 for(int op=BEQ;op<=BGEU;op++){
  for(int a=0;a<12;a++)for(int b=0;b<12;b++)for(int dir=0;dir<2;dir++)
   add(basic(op,5,6,0,edges[a],edges[b],0,dir?8:-8));
  for(int r=0;r<32;r++){
   uint32_t v=r?1:0;
   add(basic(op,r,(r+1)%32,0,v,(r+1)%32?2:0,0,8));
   add(basic(op,r,r,0,v,v,0,-8));
  }
  int offsets[]={4,8,16,2048,4092,-4,-8,-4096};
  for(int k=0;k<8;k++){
   uint32_t a,b;non_taken(op,&a,&b);Case c=basic(op,5,6,0,a,b,0,offsets[k]);
   if(branch_taken(c))die("invalid false branch");
   add(c);
   if(offsets[k]>256||offsets[k]<-256)fprintf(blocked,"%s LONG_TAKEN %d ROM_512B\n",ops[op].name,offsets[k]);
   else { // taken at each local edge, including offset +4
    if(op==BEQ||op==BGE||op==BGEU)b=a;else {a=0;b=1;}
    c=basic(op,5,6,0,a,b,0,offsets[k]);if(!branch_taken(c))die("invalid true branch");add(c);
   }
  }
 }
 for(int op=LUI;op<=AUIPC;op++){
  for(int i=0;i<27;i++)add(basic(op,0,0,10,0,0,imm20[i],0));
  add(basic(op,0,0,10,0,0,0x703,0)); // representative random immediate; see audit
  for(int r=0;r<32;r++)add(basic(op,0,0,r,0,0,0x12345,0));
 }
 for(int r=0;r<32;r++)add(basic(JAL,0,0,r,0,0,0,8));
 for(int k=2;k<=13;k++)for(int dir=0;dir<2;dir++){
  int off=(1<<k)*(dir?1:-1);
  if(k<=8)add(basic(JAL,0,0,10,0,0,0,off));
  else fprintf(blocked,"JAL cp_imm_edges_jal %d ROM_512B\n",off);
 }
 for(int r=0;r<32;r++){
  add(basic(JALR,r?r:5,0,r,0,0,0,8));
  if(r)add(basic(JALR,r,0,r,0,0,-1,-8));
 }
 for(int i=0;i<20;i++)for(int d=0;d<2;d++)for(int odd=0;odd<2;odd++){
  Case c=basic(JALR,5,0,10,0,0,imm12[i],d?8:-8);c.odd=odd;add(c);
 }
 add(basic(NOP,0,0,0,0,0,0,0));
 flush();fclose(blocked);fclose(allf);fclose(indexf);
 printf("Generated %d IUT cases (includes NOP), 128-word ROM per batch. No RTL simulation performed.\n",seq);
 return 0;
}
