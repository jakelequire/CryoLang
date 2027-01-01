/* Code, then data, where QEMU's `virt` board has its memory, and a stack. */
ENTRY(start)
SECTIONS
{
    . = 0x40080000;
    .text : { *(.text .text.*) }
    .rodata : { *(.rodata .rodata.*) }
    .data : { *(.data .data.*) }
    .bss : { *(.bss .bss.*) *(COMMON) }
    . = ALIGN(16);
    . += 0x10000;
    stack_top = .;
    /DISCARD/ : { *(.eh_frame*) *(.comment) *(.note .note.*) }
}
