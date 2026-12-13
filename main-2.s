.syntax unified
.cpu arm946e-s

.equ ADDR_DEST, 0x02289F84
.equ BASE_ADDR, 0x0228ec8c
.equ BASE, BASE_ADDR + 3 * 0x20 + 32 + 36 + 4 + 4
.equ COPY_DEST, 0x020DBE10 // 試合コンテキスト構造体の領域を使う
.equ ORIGINAL_RETURN_ADDRESS, 0x02088b8c
.equ ORIGINAL_STACK_POINTER, 0x0228fc70

.equ ORIGINAL_R0_VALUE, 0x00000001
.equ ORIGINAL_R1_VALUE, 0x020dc194
.equ ORIGINAL_R2_VALUE, 0x00000000
.equ ORIGINAL_R3_VALUE, 0x00000000
.equ ORIGINAL_R4_VALUE, 0x02289f84
.equ ORIGINAL_R5_VALUE, 0x0228a004
.equ ORIGINAL_R6_VALUE, 0x0228a6e0
.equ ORIGINAL_R7_VALUE, 0x00000000
.equ ORIGINAL_R8_VALUE, 0x020c8d58
.equ ORIGINAL_R9_VALUE, 0x00000000
.equ ORIGINAL_R10_VALUE, 0x00000000
.equ ORIGINAL_R11_VALUE, 0x00000000
.equ ORIGINAL_R12_VALUE, 0x020dc194
.equ ORIGINAL_R13_VALUE, 0x0228fc70
.equ ORIGINAL_R14_VALUE, 0x02064228

.equ ORIG_FUNC_ADDR, 0x0214ce7c // event_func_switch_script
.equ ORIG_FUNC_ADDR_SET_VISIBLE, 0x02148c98 // event_func_character_set_visible

.equ ORIGINAL_SCRIPT_ID, 97000001
.equ NEW_SCRIPT_ID, 92030900
.equ MEMCPY, 0x020074f8


.section .text.main, "ax", %progbits
.align 2
.arm
.global main
.type main, %function

main:
    ldr r0, =(BASE + binary_to_copy)
    ldr r1, =COPY_DEST // dest
    ldr r2, =256
    ldr r4, =MEMCPY
    blx r4

    ldr r1, =(ORIG_FUNC_ADDR + 52)
    ldr r2, =0xe51ff004
    str r2, [r1]
    ldr r2, =COPY_DEST
    str r2, [r1, 4]

    ldr r1, =(ORIG_FUNC_ADDR_SET_VISIBLE + 76)
    ldr r2, =0xe51ff004
    str r2, [r1]
    ldr r2, =(COPY_DEST + 14 * 4)
    str r2, [r1, 4]



    // 書き込み3領域を flush してからゲーム復帰
    ldr r0, =COPY_DEST
    ldr r1, =(COPY_DEST + 256)
    bl  cache_sync_range
    ldr r0, =(ORIG_FUNC_ADDR + 52)
    ldr r1, =(ORIG_FUNC_ADDR + 52 + 8)
    bl  cache_sync_range
    ldr r0, =(ORIG_FUNC_ADDR_SET_VISIBLE + 76)
    ldr r1, =(ORIG_FUNC_ADDR_SET_VISIBLE + 76 + 8)
    bl  cache_sync_range

    ldr r1, =ORIGINAL_STACK_POINTER
    mov r13, r1
    ldr r1, =0x020c8d58
    str r1, [r13]
    mov r1, 0
    str r1, [r13,4]
    ldr r1, =ORIGINAL_R1_VALUE
    ldr r2, =ORIGINAL_R2_VALUE
    ldr r3, =ORIGINAL_R3_VALUE
    ldr r4, =ORIGINAL_R4_VALUE
    ldr r5, =ORIGINAL_R5_VALUE
    ldr r6, =ORIGINAL_R6_VALUE
    ldr r7, =ORIGINAL_R7_VALUE
    ldr r8, =ORIGINAL_R8_VALUE
    ldr r9, =ORIGINAL_R9_VALUE
    ldr r10, =ORIGINAL_R10_VALUE
    ldr r11, =ORIGINAL_R11_VALUE
    ldr r12, =ORIGINAL_R12_VALUE
    ldr r14, =ORIGINAL_R14_VALUE
    ldr r15, =ORIGINAL_RETURN_ADDRESS

cache_sync_range:
    bic r0, r0, #0x1f
1:  mcr p15, 0, r0, c7, c14, 1   // D-cache clean & invalidate (MVA)
    mcr p15, 0, r0, c7, c5, 1    // I-cache invalidate (MVA)
    add r0, r0, #0x20
    cmp r0, r1
    blo 1b
    mov r3, #0
    mcr p15, 0, r3, c7, c10, 4   // drain write buffer
    bx  lr

binary_to_copy:
    push	{r1, r2}
    ldr	r1, [sp, #16]
    ldr	r2, [pc, #28]
    cmp	r1, r2
    bne	binary_to_copy_1
    ldr	r1, [pc, #20]
    str	r1, [sp, #16]
binary_to_copy_1:
    pop	{r1, r2}
    str	r0, [r6, #4]
    ldrsb	r0, [r6, #11]
    ldr	pc, [pc, #4]
.word ORIGINAL_SCRIPT_ID
.word NEW_SCRIPT_ID
.word (ORIG_FUNC_ADDR + 60)

binary_to_copy_2:
    push {r1}
    mov	r1, #1
    str	r1, [sp, #12]
    pop	{r1}
    str	r0, [r5, #4]
    ldr	r0, [sp, #4]
    ldr	pc, [pc, #-4]
.word (ORIG_FUNC_ADDR_SET_VISIBLE + 84)
