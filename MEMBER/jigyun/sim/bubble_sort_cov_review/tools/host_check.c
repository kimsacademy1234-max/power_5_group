/* Host-only: execute the same C Application against a mock HAL.
   This does not test or simulate RTL. */
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <limits.h>
#include "../ram_hal.h"

int bubble_main(void);
static int ram[32], n, reads, writes, init_count, errors;
static uint32_t input[32], expected[32];

int RAM_ReadWord(int index)
{
    reads++;
    if (index<0 || index>=n || init_count!=n) {
        errors++;
        return 0;
    }
    return ram[index];
}

void RAM_WriteWord(int index,int value)
{
    writes++;
    if (index<0 || index>=n) {
        errors++;
        return;
    }
    if (init_count<n) {
        if (index!=init_count || (uint32_t)value!=input[init_count])
            errors++;
        init_count++;
    }
    ram[index]=value;
}

int main(int argc,char **argv)
{
    int id, comparisons, swaps;
    unsigned int a,b;
    FILE *f;
    _Static_assert(sizeof(int)==4 && INT_MAX==2147483647,"32-bit int required");
    if (argc!=2 || !(f=fopen(argv[1],"r"))) return 2;
    if (fscanf(f,"%d %d %d %d",&id,&n,&comparisons,&swaps)!=4 ||
        n<1 || n>32) return 2;
    for (int i=0;i<n;i++) {
        if (fscanf(f,"%x %x",&a,&b)!=2) return 2;
        input[i]=a; expected[i]=b;
    }
    fclose(f);
    if (bubble_main()!=0) errors++;
    for (int i=0;i<n;i++) if ((uint32_t)ram[i]!=expected[i]) errors++;
    if (init_count!=n || reads!=2*(comparisons+swaps) || writes!=n+2*swaps)
        errors++;
    printf("HOST_ONLY case=%d N=%d comparisons=%d swaps=%d reads=%d writes=%d errors=%d %s\n",
           id,n,comparisons,swaps,reads,writes,errors,errors?"FAIL":"PASS");
    return errors ? 1 : 0;
}
