.syntax unified
.cpu arm946e-s

.equ SAVE_SLOT_SIZE, 0x5540
.equ ARM7_COPY_DEST, 0x02380000
.equ ARM9_CARDi_RequestStreamCommand, 0x0200dfb0
.equ ARM9_decpress_blz, 0x02000970
.equ ARM9_COPY_DEST, 0x020DBE10 // 試合コンテキスト構造体の領域を使う
.equ ARM7_ENTRY_POINT, 0x02380000
.equ ADDR_DEST, 0x02289F84
.equ ARM9_START, 0x02000000
.equ WRAMCNT, 0x04000247
.equ BASE_ADDR, 0x0228ec8c


.section .text.main, "ax", %progbits
.align 2
.arm
.global main
.type main, %function
main:
    // Disable IRQ and FIQ.
    mrs     r0, cpsr
    orr     r0, r0, #0xc0
    msr     cpsr_c, r0

    mov     r0, #0x04000000      // ARM9 I/O base
    mov     r1, #0

    // Stop all ARM9 DMA channels.
    str     r1, [r0, #0x0b8]     // DMA0CNTs
    str     r1, [r0, #0x0c4]     // DMA1CNT
    str     r1, [r0, #0x0d0]     // DMA2CNT
    str     r1, [r0, #0x0dc]     // DMA3CNT

    // Power on both LCDs and both 2D engines. Preserve LCD swap.
    add     r2, r0, #0x300
    ldrh    r3, [r2, #4]         // POWCNT1 = 0x04000304
    orr     r3, r3, #3           // LCD | Engine A
    orr     r3, r3, #0x200       // Engine B
    strh    r3, [r2, #4]

    // Disable blending and master-brightness effects.
    strh    r1, [r0, #0x050]     // BLDCNT main
    strh    r1, [r0, #0x06c]     // MASTER_BRIGHT main
    add     r2, r0, #0x1000
    strh    r1, [r2, #0x050]     // BLDCNT sub
    strh    r1, [r2, #0x06c]     // MASTER_BRIGHT sub

    // Set both backdrop colors to RGB555(31, 0, 0).
    mov     r2, #0x05000000
    mov     r3, #0x1f
    strh    r3, [r2]             // Main BG palette[0]
    add     r2, r2, #0x400
    strh    r3, [r2]             // Sub BG palette[0]

    // Normal graphics display with every BG and OBJ layer disabled.
    mov     r3, #0x10000
    str     r3, [r0]             // DISPCNT main
    add     r2, r0, #0x1000
    str     r3, [r2]             // DISPCNT sub

    // Drain the ARM9 write buffer before stopping.
    mcr     p15, 0, r1, c7, c10, 4
    

    // ARM7の機械語をセーブデータから読み込み
    sub sp, 0x14
    ldr r0, =(0x40 + 2 * SAVE_SLOT_SIZE + 0x80) // src
    ldr r1, =ARM7_COPY_DEST // dest
    ldr r2, =(ARM7_COPY_LEN - ARM7_DIFF) // len
    mov r3, #0 // callback
    str r3, [sp, #0] // callback_arg
    mov r5, #0
    str r5, [sp, #4] // is_async
    mov r5, #6
    str r5, [sp, #0x08] // req_type
    mov r5, #1
    str r5, [sp, #0x0c] // req_retry
    mov r5, #0
    str r5, [sp, #0x10] // req_mode
    ldr r5, =ARM9_CARDi_RequestStreamCommand
    blx r5
    add sp, 0x14

    mov r0, #0x800000
busywait0:
    subs r0, 1
    bcs busywait0

    ldr r0, =(ARM7_COPY_DEST + ARM7_COPY_LEN - ARM7_DIFF)
    bl decompress_blz
    
    // ARM9の機械語をセーブデータから読み込み
    sub sp, 0x14
    ldr r0, =(0x40 + 1 * SAVE_SLOT_SIZE + 0x80) // src
    ldr r1, =ARM9_COPY_DEST // dest
    ldr r2, =(ARM9_COPY_LEN - ARM9_DIFF) // len
    mov r3, #0 // callback
    str r3, [sp, #0] // callback_arg
    mov r5, #0
    str r5, [sp, #4] // is_async
    mov r5, #6
    str r5, [sp, #0x08] // req_type
    mov r5, #1
    str r5, [sp, #0x0c] // req_retry
    mov r5, #0
    str r5, [sp, #0x10] // req_mode
    ldr r5, =ARM9_CARDi_RequestStreamCommand
    blx r5
    add sp, 0x14

    mov r0, #0x800000
busywait1:
    subs r0, 1
    bcs busywait1

    ldr r0, =(ARM9_COPY_DEST + ARM9_COPY_LEN - ARM9_DIFF)
    bl decompress_blz



    // 青背景へ
    mov     r2, #0x05000000
    mov     r3, #0x1f
    lsl r3, r3, #10
    strh    r3, [r2]
    add     r2, r2, #0x400
    strh    r3, [r2]
    mov     r1, #0
    mcr     p15, 0, r1, c7, c10, 4

    // CRC32 チェック
    ldr r1, =ARM7_COPY_DEST
    ldr r2, =ARM7_COPY_LEN
    ldr r0, =0x02088cd4
    blx r0
    ldr r1, =ARM7_CRC
    cmp r0, r1
    bne fail
    ldr r1, =ARM9_COPY_DEST
    ldr r2, =ARM9_COPY_LEN
    ldr r0, =0x02088cd4
    blx r0
    ldr r1, =ARM9_CRC
    cmp r0, r1
    bne fail

    // ARM7をShared WRAM以外の領域での実行で忙しくするため、セーブデータの読み込みリクエストを発行する
    sub sp, 0x14
    mov r0, #0x40 // src
    ldr r1, =ADDR_DEST // dest
    ldr r2, =SAVE_SLOT_SIZE // len
    mov r3, #0 // callback
    str r3, [sp, #0] // callback_arg
    mov r5, #1
    str r5, [sp, #4] // is_async
    mov r5, #6
    str r5, [sp, #0x08] // req_type
    mov r5, #1
    str r5, [sp, #0x0c] // req_retry
    mov r5, #0
    str r5, [sp, #0x10] // req_mode
    ldr r5, =ARM9_CARDi_RequestStreamCommand
    blx r5
    add sp, 0x14

    //緑背景へ
    mov     r2, #0x05000000
    mov     r3, #0x1f
    lsl r3, r3, #5
    strh    r3, [r2]
    add     r2, r2, #0x400
    strh    r3, [r2]
    mov r1, #0
    mcr     p15, 0, r1, c7, c10, 4

    mov r0, #0x8000
busywait2:
    subs r0, 1
    bcs busywait2

    ldr r1, =WRAMCNT
    mov r0, 0
    strb r0, [r1]
    mov r1, #0
    mcr     p15, 0, r1, c7, c10, 4

    
    ldr r0, =0x02000031
    mcr p15, 0, r0, c6, c1, 0

    ldr r0, =0x037F8000
    ldr r1, foolish_addr
    ldr r3, =(32 * 1024) / (4 * 16)
    bl repeat_block16x4

    ldr     r0, =0x037F8000
    ldr     r1, =0x03800000
    1:
        mcr     p15, 0, r0, c7, c10, 1 // clean D-cache line by MVA
        mcr     p15, 0, r0, c7, c6, 1 // invalidate D-cache line by MVA
        add     r0, r0, #32
        cmp     r0, r1
        blo     1b

    mov     r0, #0
    mcr     p15, 0, r0, c7, c10, 4

    ldr     r0, =0x0200002D
    mcr     p15, 0, r0, c6, c1, 0

    // 共有WRAMをARM7に返す
    ldr     r1, =WRAMCNT
    mov     r0, 3
    strb    r0, [r1]
    mov     r1, #0
    mcr     p15, 0, r1, c7, c10, 4




    // 黄色
    mov     r3, #0x1f
    mov     r4, #0x1f
    lsl r3, r3, 5
    orr r3, r4
    mov     r2, #0x05000000
    strh    r3, [r2]
    add     r2, r2, #0x400
    strh    r3, [r2]
    mov r1, #0
    mcr     p15, 0, r1, c7, c10, 4

    ldr r0, =ARM9_START
    ldr r1, =ARM9_COPY_DEST
    ldr r2, =ARM9_COPY_LEN
arm9_copy:
    ldr     r3, [r1], #4
    str     r3, [r0], #4
    subs    r2, r2, #4
    bne     arm9_copy


    @ ---- arm9_copy後: D-Cache Clean+Invalidate All ----
    ldr     r0, =ARM9_START
    ldr     r1, =(ARM9_START + ARM9_COPY_LEN)

    1:
        mcr     p15, 0, r0, c7, c10, 1 // clean D-cache line by MVA
        mcr     p15, 0, r0, c7, c6, 1 // invalidate D-cache line by MVA
        add     r0, r0, #32
        cmp     r0, r1
        blo     1b

    mov     r0, #0
    mcr     p15, 0, r0, c7, c10, 4   @ Drain Write Buffer
    mcr     p15, 0, r0, c7, c5, 0    @ Invalidate entire I-Cache
    mcr     p15, 0, r0, c7, c5, 4    @ Flush Prefetch Buffer

    // オレンジ
    mov     r3, #16
    mov     r4, #31
    lsl r3, r3, 5
    orr r3, r4
    mov     r2, #0x05000000
    strh    r3, [r2]
    add     r2, r2, #0x400
    strh    r3, [r2]
    mov r1, #0
    mcr     p15, 0, r1, c7, c10, 4


    ldr r0, =ARM9_START
    bx r0


fail:
    // 茶色
    mov     r3, #0
    mov     r4, #9
    lsl r3, r3, 5
    orr r3, r4
    mov     r2, #0x05000000
    strh    r3, [r2]
    add     r2, r2, #0x400
    strh    r3, [r2]
    mov r1, #0
    mcr     p15, 0, r1, c7, c10, 4
0:
    b 0b

@ r0 = dest
@ r1 = src
@ r2 = block_len   (無視。16固定)
@ r3 = num_block   (4の倍数)
@
@ block = 16 words = 64 bytes
@
@ destroys: r0-r12, lr
@ num_block = 0 にも対応
@ src と dest は重ならないことを仮定

repeat_block16x4:
    cmp     r3, #0
    bxeq    lr

    mov     r12, lr             @ return addressを退避
    mov     lr, r3              @ 2nd pass用のnum_block

    add     r2, r0, #32         @ 各blockの後半8 wordsの開始位置

    @ --------------------------------
    @ 前半8 words
    @ --------------------------------
    ldmia   r1, {r4-r11}

1:
    stmia   r0, {r4-r11}        @ block 0, words 0..7
    add     r0, r0, #64

    stmia   r0, {r4-r11}        @ block 1
    add     r0, r0, #64

    stmia   r0, {r4-r11}        @ block 2
    add     r0, r0, #64

    stmia   r0, {r4-r11}        @ block 3
    add     r0, r0, #64

    subs    r3, r3, #4
    bne     1b

    @ --------------------------------
    @ 後半8 words
    @ --------------------------------
    add     r1, r1, #32
    ldmia   r1, {r4-r11}

2:
    stmia   r2, {r4-r11}        @ block 0, words 8..15
    add     r2, r2, #64

    stmia   r2, {r4-r11}        @ block 1
    add     r2, r2, #64

    stmia   r2, {r4-r11}        @ block 2
    add     r2, r2, #64

    stmia   r2, {r4-r11}        @ block 3
    add     r2, r2, #64

    subs    lr, lr, #4
    bne     2b

    bx      r12

foolish_addr: .word (BASE_ADDR + 3 * 0x20 + 32 + 36 + 4 + (foolish - main))
foolish:
    ldr r0, addr0
    ldr r0, addr0
    ldr r0, addr0
    ldr r0, addr0
    ldr r0, addr0
    ldr r0, addr0
    ldr r0, addr0
    ldr r0, addr0

    ldr r0, addr0
    ldr r0, addr0
    ldr r0, addr0
    ldr r0, addr0
    ldr r0, addr0
    ldr r0, addr0
    bx r0
addr0: .word ARM7_ENTRY_POINT

decompress_blz:
    cmp        r0,#0x0
    beq        LAB_02000a18
    stmdb      sp!,{r4,r5,r6,r7}
    ldmdb      r0,{r1,r2}
    add        r2,r0,r2
    sub        r3,r0,r1, lsr #0x18
    bic        r1,r1,#0xff000000
    sub        r1,r0,r1
    mov        r4,r2
LAB_02000994: 
    cmp        r3,r1
    ble        LAB_020009f4
    ldrb       r5,[r3,#-0x1]!
    mov        r6,#0x8
LAB_020009a4:
    subs       r6,r6,#0x1
    blt        LAB_02000994
    tst        r5,#0x80
    bne        LAB_020009c0
    ldrb       r0,[r3,#-0x1]!
    strb       r0,[r2,#-0x1]!
    b          LAB_020009e8
LAB_020009c0:
    ldrb       r12,[r3,#-0x1]!
    ldrb       r7,[r3,#-0x1]!
    orr        r7,r7,r12, lsl #0x8
    bic        r7,r7,#0xf000
    add        r7,r7,#0x2
    add        r12,r12,#0x20
LAB_020009d8:
    ldrb       r0,[r2,r7]
    strb       r0,[r2,#-0x1]!
    subs       r12,r12,#0x10
    bge        LAB_020009d8
LAB_020009e8:
    cmp        r3,r1
    mov        r5,r5, lsl #0x1
    bgt        LAB_020009a4
LAB_020009f4:
    mov        r0,#0x0
    bic        r3,r1,#0x1f
LAB_020009fc:
    //mcr        p15,0x0,r0,cr7,cr10,0x4
    //mcr        p15,0x0,r3,cr7,cr5,0x1
    //mcr        p15,0x0,r3,cr7,cr14,0x1
    add        r3,r3,#0x20
    cmp        r3,r4
    blt        LAB_020009fc
    ldmia      sp!,{r4,r5,r6,r7}
LAB_02000a18:
    bx         lr
