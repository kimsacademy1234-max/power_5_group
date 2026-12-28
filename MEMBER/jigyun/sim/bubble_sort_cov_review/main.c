#include "ram_hal.h"

/* One application, seven input scenarios selected at build time. */
#ifndef CASE_ID
#define CASE_ID 1
#endif

#if CASE_ID < 1 || CASE_ID > 7
#error Invalid CASE_ID
#elif CASE_ID == 7
#define COUNT 32
#else
#define COUNT 16
#endif

/* Same adjacent-element exchange structure as the earlier 5-word ROM. */
void swap(int a, int b)
{
    int temp = RAM_ReadWord(a);
    RAM_WriteWord(a, RAM_ReadWord(b));
    RAM_WriteWord(b, temp);
}

void bubble_sort(int n)
{
    int i, j;
    int left, right;

    for (i = 0; i < n - 1; i++) {
        for (j = 0; j < n - i - 1; j++) {
            left  = RAM_ReadWord(j);
            right = RAM_ReadWord(j + 1);
            if (left > right)
                swap(j, j + 1);
        }
    }
}

int main(void)
{
    int i, value;

    for (i = 0; i < COUNT; i++) {
#if CASE_ID == 1
        value = (5 * i + 9) % 16 + 1;     /* unsorted 1..16 */
#elif CASE_ID == 2
        value = i + 1;                    /* ascending */
#elif CASE_ID == 3 || CASE_ID == 7
        value = COUNT - i;                /* descending */
#elif CASE_ID == 4
        value = 4 - i % 4;                /* duplicates */
#elif CASE_ID == 5
        value = (5 * i + 3) % 16 - 8;      /* signed values */
#elif CASE_ID == 6
        if (i < 2)
            value = 2147483647 - i;       /* INT_MAX, INT_MAX-1 */
        else if (i < 4)
            value = (-2147483647 - 1) + (i - 2);
        else
            value = 8 - i;
#endif
        RAM_WriteWord(i, value);
    }

    bubble_sort(COUNT);
    return 0;
}
