.syntax unified
.cpu arm946e-s


.equ COPY_DEST, 0x020DBE10 // 試合コンテキスト構造体の領域を使う

.equ ORIG_FUNC_ADDR, 0x0214ce7c
.equ ORIGINAL_SCRIPT_ID, 97000001
.equ NEW_SCRIPT_ID, 92030900

.section .text.main, "ax", %progbits
.align 2
.arm
.global main
.type main, %function

main:
    stmdb sp!,{r1, r2}
    ldr r1, [sp, 16]
    ldr r2, =ORIGINAL_SCRIPT_ID
    cmp r1, r2
    bne notmatch
    ldr r1, =NEW_SCRIPT_ID
    str r1, [sp, 16]
notmatch:
    ldmia sp!,{r1, r2}
    str r0, [r6, #0x4]
    ldrsb r0,[r6,#0xb]
    ldr r15, =(ORIG_FUNC_ADDR + 60)
