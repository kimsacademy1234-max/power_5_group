#ifndef RAM_HAL_H
#define RAM_HAL_H

#define RAM_BASE 0x10000000u
int RAM_ReadWord(int index);
void RAM_WriteWord(int index, int value);

#endif
