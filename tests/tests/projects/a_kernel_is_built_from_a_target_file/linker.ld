/* Code, then data, at the top of the address space. */
ENTRY(kernel_entry)
SECTIONS
{
    . = 0xFFFFFFFF80000000;
    .text : { *(.text .text.*) }
    .rodata : { *(.rodata .rodata.*) }
    .data : { *(.data .data.*) }
    .bss : { *(.bss .bss.*) *(COMMON) }
    /DISCARD/ : { *(.eh_frame*) *(.comment) *(.note .note.*) }
}
