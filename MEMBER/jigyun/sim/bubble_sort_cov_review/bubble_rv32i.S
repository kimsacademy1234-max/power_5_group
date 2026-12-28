// Manual RV32I assembly translation of main.c + ram_hal.c.
// Preprocess CASE_ID with ordinary host GCC; no RISC-V compiler needed.
// All instructions are genuine RV32I (no pseudoinstructions).
#if CASE_ID == 7
#define COUNT 32
#elif CASE_ID >= 1 && CASE_ID <= 6
#define COUNT 16
#else
#error Invalid CASE_ID
#endif

_start:
    lui sp, 0x10000
    addi sp, sp, 256
    addi s0, zero, 0
    addi s1, zero, 0
    addi s2, zero, 0
    addi s3, zero, 0
    addi s4, zero, 0
    jal ra, main
    lui t0, 0x10000
    addi t1, zero, 1
    sw t1, 128(t0)
done:
    jal zero, done

// main: initialize the array, call bubble_sort(COUNT), return 0.
main:
    addi sp, sp, -16
    sw ra, 12(sp)
    sw s0, 8(sp)
    sw s1, 4(sp)
    addi s0, zero, 0      // i
    addi s1, zero, COUNT  // n
init_loop:
    bge s0, s1, init_done
#if CASE_ID == 1
    // value = (5*i+9)%16+1; i is nonnegative.
    slli t0, s0, 2
    add t0, t0, s0
    addi t0, t0, 9
    andi t0, t0, 15
    addi a1, t0, 1
#elif CASE_ID == 2
    // value = i+1
    addi a1, s0, 1
#elif CASE_ID == 3 || CASE_ID == 7
    // value = COUNT-i
    sub a1, s1, s0
#elif CASE_ID == 4
    // value = 4-i%4
    andi t0, s0, 3
    addi a1, zero, 4
    sub a1, a1, t0
#elif CASE_ID == 5
    // value = (5*i+3)%16-8
    slli t0, s0, 2
    add t0, t0, s0
    addi t0, t0, 3
    andi t0, t0, 15
    addi a1, t0, -8
#elif CASE_ID == 6
    // Match C: INT_MAX-i if i<2; INT_MIN+(i-2) if i<4; else 8-i.
    addi t0, zero, 2
    blt s0, t0, signed_high
    addi t0, zero, 4
    blt s0, t0, signed_low
    addi t0, zero, 8
    sub a1, t0, s0
    jal zero, value_ready
signed_high:
    lui a1, 0x80000
    addi a1, a1, -1
    sub a1, a1, s0
    jal zero, value_ready
signed_low:
    lui a1, 0x80000
    add a1, a1, s0
    addi a1, a1, -2
#endif
value_ready:
    addi a0, s0, 0
    jal ra, RAM_WriteWord
    addi s0, s0, 1
    jal zero, init_loop
init_done:
    addi a0, s1, 0
    jal ra, bubble_sort
    addi a0, zero, 0
    lw s1, 4(sp)
    lw s0, 8(sp)
    lw ra, 12(sp)
    addi sp, sp, 16
    jalr zero, 0(ra)

// bubble_sort(n): exactly the same nested loops and signed comparison as C.
// s0=n, s1=i, s2=j, s3=left, s4=n-i-1.
bubble_sort:
    addi sp, sp, -32
    sw ra, 28(sp)
    sw s0, 24(sp)
    sw s1, 20(sp)
    sw s2, 16(sp)
    sw s3, 12(sp)
    sw s4, 8(sp)
    addi s0, a0, 0
    addi s1, zero, 0
outer:
    addi t0, s0, -1
    bge s1, t0, sort_done
    sub s4, t0, s1
    addi s2, zero, 0
inner:
    bge s2, s4, inner_done
    addi a0, s2, 0
    jal ra, RAM_ReadWord
    addi s3, a0, 0
    addi a0, s2, 1
    jal ra, RAM_ReadWord
compare_pair:
    // right >= left means no swap, otherwise left > right.
    bge a0, s3, no_swap
    addi a0, s2, 0
    addi a1, s2, 1
    jal ra, swap
no_swap:
    addi s2, s2, 1
    jal zero, inner
inner_done:
    addi s1, s1, 1
    jal zero, outer
sort_done:
    lw s4, 8(sp)
    lw s3, 12(sp)
    lw s2, 16(sp)
    lw s1, 20(sp)
    lw s0, 24(sp)
    lw ra, 28(sp)
    addi sp, sp, 32
    jalr zero, 0(ra)

// swap(a,b): temp=read(a); write(a,read(b)); write(b,temp).
swap:
    addi sp, sp, -16
    sw ra, 12(sp)
    sw s0, 8(sp)
    sw s1, 4(sp)
    sw s2, 0(sp)
    addi s0, a0, 0
    addi s1, a1, 0
    jal ra, RAM_ReadWord
    addi s2, a0, 0
    addi a0, s1, 0
    jal ra, RAM_ReadWord
    addi a1, a0, 0
    addi a0, s0, 0
    jal ra, RAM_WriteWord
    addi a0, s1, 0
    addi a1, s2, 0
    jal ra, RAM_WriteWord
    lw s2, 0(sp)
    lw s1, 4(sp)
    lw s0, 8(sp)
    lw ra, 12(sp)
    addi sp, sp, 16
    jalr zero, 0(ra)

// HAL: word index -> memory-mapped address, then one LW or SW.
RAM_ReadWord:
    lui t0, 0x10000
    slli t1, a0, 2
    add t0, t0, t1
    lw a0, 0(t0)
    jalr zero, 0(ra)

RAM_WriteWord:
    lui t0, 0x10000
    slli t1, a0, 2
    add t0, t0, t1
    sw a1, 0(t0)
    jalr zero, 0(ra)
