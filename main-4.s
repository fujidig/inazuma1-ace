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
    ldr r15, =COPY_DEST
    