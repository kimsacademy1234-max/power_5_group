#include "ram_hal.h"

/* One index = one 32-bit word (4 bytes). */
int RAM_ReadWord(int index)
{
    volatile int *ram = (volatile int *)RAM_BASE;
    return ram[index];
}

void RAM_WriteWord(int index, int value)
{
    volatile int *ram = (volatile int *)RAM_BASE;
    ram[index] = value;
}
