# Bring Up Your Own System

This guide goes from a kernel that prints one line to an operating system of your
own whose programs use Cryo's standard library: `println`, `String`, `HashMap`,
and as much of the rest as your kernel can carry.

The system built here is called Tarn. It is small enough to read in one go and
runs in an emulator. You write three things:

```text
kernel/     the kernel, a Cryo program for a machine with no system on it
tarn/       what makes the standard library work on Tarn: a target file and a few Cryo files
hello/      a program for Tarn
```

The reference for target files is [section 23.9](./cryo.md#239-target-files) of
the language reference, and what a program without the standard library can do is
in [section 26.7](./cryo.md#267-freestanding-programs). This guide shows how the
pieces fit together.

**What you need.** Cryo on Windows or Linux, and QEMU, whose `qemu-system-x86_64`
runs the kernel. Cryo brings the linker, so no C compiler is needed. Tarn is for
x86-64; what differs on ARM64 is said at the end.

---

## 1. A kernel that runs

A kernel is a program for a target with no system, `x86_64-unknown-none-elf`. It
has `std::core` and nothing else, and it is linked as your linker script says, so
the target is a file of its own:

```ini
# kernel/kernel.target
[target]
name     = "tarn-kernel"
based_on = "x86_64-unknown-none-elf"

[link]
script = "linker.ld"
```

```ini
# kernel/cryoconfig
[project]
project_name  = "kernel"
target_type   = "executable"
entry_point   = "src/main.cryo"
target_triple = "kernel.target"
```

The linker script puts the kernel at 1 MiB. Programs are linked for 2 MiB and up
unless you say otherwise, so the two do not meet.

```text
/* kernel/linker.ld */
/* The kernel lies at 1 MiB, below the programs it starts. */
ENTRY(start)
PHDRS { memory PT_LOAD; note PT_NOTE; }
SECTIONS
{
    . = 0x100000;
    .note   : { KEEP(*(.rodata.note)) } :memory :note
    .text   : { *(.text .text.*) } :memory
    .rodata : { *(.rodata .rodata.*) }
    .data   : { *(.data .data.*) }
    .bss    : { *(.bss .bss.*) *(COMMON) }
    /DISCARD/ : { *(.eh_frame*) *(.comment) }
}
```

Cryo's linker leaves out what nothing refers to. Nothing refers to the note, which
is for the emulator to read, so `KEEP` holds on to it.

**The first instructions.** QEMU starts a kernel in 32-bit mode, with the
translation of addresses off. Cryo's code is 64-bit, so a little assembly has to
come first. It fills the tables that translate addresses, switches the mode, and
calls `kernel_main`:

```cryo
// kernel/src/boot.cryo
///! From the 32-bit mode that the emulator starts a kernel in to 64-bit Cryo code.

namespace Kernel::boot;

![arch(x86_64, att)]
asm {
    // A note of the owner "Xen", kind 18, tells the emulator where the kernel starts.
    .section .rodata.note
    .long 4, 4, 18
    .long 0x006E6558
    .long start

    .text
    .globl start
    .code32
    start:
        cld
        movl $stack_top, %esp
        movl %ebx, %edi                 // what the emulator tells of the machine

        // The first gigabyte of memory, each address standing for itself, in
        // pages of 2 MiB. 7: there, writable, and open to programs.
        movl $level_3 + 7, level_4
        movl $level_2 + 7, level_3
        movl $0x87, %eax
        xorl %ecx, %ecx
    next_page:
        movl %eax, level_2(, %ecx, 8)
        addl $0x200000, %eax
        incl %ecx
        cmpl $512, %ecx
        jne next_page
        movl $level_4, %eax
        movl %eax, %cr3

        movl $0x620, %eax               // large addresses, and SSE for programs
        movl %eax, %cr4
        movl $0xC0000080, %ecx
        rdmsr
        orl $0x101, %eax                // 64-bit mode, and `syscall`
        wrmsr
        movl $0x80000033, %eax          // turn the translation of addresses on
        movl %eax, %cr0
        lgdt segments_end
        ljmp $8, $start_64

    .code64
    start_64:
        movl $16, %eax
        movl %eax, %ds
        movl %eax, %es
        movl %eax, %ss
        call kernel_main

    .data
    .balign 8
    segments:
        .quad 0
        .quad 0x00AF9A000000FFFF        //  8: the kernel's code
        .quad 0x00CF92000000FFFF        // 16: the kernel's data
        .quad 0x00CFF2000000FFFF        // 24: a program's data
        .quad 0x00AFFA000000FFFF        // 32: a program's code
    segments_end:
        .word segments_end - segments - 1
        .quad segments

    .bss
    .balign 4096
    level_4: .skip 4096
    level_3: .skip 4096
    level_2: .skip 4096
    .skip 65536
    .globl stack_top
    stack_top:

    .text
}
```

**Saying something.** `std::core` formats text and leaves it to you where the text
goes. Here that is the serial port, which QEMU shows in the terminal:

```cryo
// kernel/src/machine.cryo
///! The serial port, and the end of the machine.

namespace Kernel::machine;

import std::core::fmt::arguments::{ Arguments };
import std::core::fmt::error::{ FormatError };
import std::core::fmt::write::{ FormatWrite };

function write_port(port: u16, value: u8) -> void {
    ![arch(x86_64, att)]
    asm { outb ${value:"al"}, ${port:"dx"} }
}

/// The serial port, which the emulator shows in the terminal.
type struct Serial {
    static send(byte: u8) -> void { write_port(0x3F8, byte); }
}

implement trait FormatWrite for struct Serial {
    write_str(mut &this, source: Str) -> Result<(), FormatError> {
        for (byte in source.as_bytes()) { Serial::send(byte); }
        return Result::Ok(());
    }
}

/// Write an f-string to the serial port.
function log(text: Arguments) -> void {
    mut serial: Serial = Serial { };
    const _: Result<(), FormatError> = serial.write(text);
}

/// End the emulator.
function stop() -> never {
    write_port(0xF4, 0);
    loop { }
}
```

Writing to port `0xF4` ends the emulator, if it is started with the device for
that. On a real machine you would halt.

**The kernel itself.** A kernel has no `main`. It starts at the script's `ENTRY`,
and it has to define `__cryo_panic`, which a failed check calls:

```cryo
// kernel/src/main.cryo
namespace Kernel;

import std::core::intrinsics::{ Location };
import Kernel::boot;
import Kernel::machine::{ log, stop };

/// Every panic and every failed check ends here.
![no_mangle]
function __cryo_panic(message: string, at: Location*) -> never {
    log(f"kernel panic at {at.file()}:{at.line()}: {message}\n");
    stop();
}

![no_mangle]
function kernel_main() -> never {
    log(f"Tarn is running\n");
    stop();
}
```

Build it and start it:

```sh
cd kernel
cryo build
qemu-system-x86_64 -cpu max -m 256M -kernel build/kernel \
    -serial stdio -display none -no-reboot -device isa-debug-exit,iobase=0xf4
```

```text
Tarn is running
```

If nothing is printed and QEMU ends at once, the processor met an error before
there was anyone to report it. `-d int` has QEMU write each one down.

**What a kernel's code may not do.** The target's defaults are the safe ones. The
code keeps nothing below the stack pointer, where an interrupt would write over
it, and it uses no vector or floating-point register, which belong to the program
that was interrupted. A kernel in the topmost 2 GiB of the addresses, where most
end up, says so with `code_model = "kernel"` under `[code]`.

## 2. Running a program

A kernel does four things for a program: it puts it into memory, gives it a stack,
starts it, and answers when it asks for something.

**Calls.** You choose what a program can ask for, the numbers, and the registers.
Tarn has three calls. The number goes in `rax`, what belongs to it in `rdi` and
`rsi`, and the answer comes back in `rax`. That is enough for a good part of the
standard library:

```cryo
// kernel/src/calls.cryo
///! What a program asks the kernel for, with the processor's `syscall`.

namespace Kernel::calls;

import Kernel::machine::{ Serial, log, stop };

const END_PROGRAM: u64 = 0;     // code
const WRITE:       u64 = 1;     // bytes, length
const TAKE_MEMORY: u64 = 2;     // length

/// What a call gives where it cannot do what it is asked.
const REFUSED: i64 = -1;

// Programs get the memory between their stack and the end of what the machine has.
const PAGE:       u64 = 4096;
const MEMORY_END: u64 = 0xC000000;
mut next_memory:  u64 = 0x4000000;

/// Called by `call_entry` with what the program left in its registers.
![no_mangle]
function system_call(number: u64, first: u64, second: u64) -> i64 {
    return match (number) {
        END_PROGRAM => { end_program(first as i32) }
        WRITE       => { write(first as u8*, second) }
        TAKE_MEMORY => { take_memory(first) }
        _           => { REFUSED }
    };
}

function end_program(code: i32) -> i64 {
    log(f"the program ended with {code}\n");
    stop();
}

function write(bytes: u8*, length: u64) -> i64 {
    for (i in 0..length) { Serial::send(bytes[i]); }
    return length as i64;
}

/// Memory that nobody has used yet, which is zero. Nothing is ever taken back.
function take_memory(length: u64) -> i64 {
    if (length > MEMORY_END - next_memory) { return REFUSED; }
    const start: u64 = next_memory;
    next_memory += (length + PAGE - 1) / PAGE * PAGE;
    return start as i64;
}

![arch(x86_64, att)]
asm {
    // The processor has put the program's next instruction into rcx and its
    // flags into r11, and changed nothing else: the stack is still the program's.
    .text
    .globl call_entry
    call_entry:
        movq %rsp, program_stack
        movq $stack_top, %rsp
        pushq program_stack
        pushq %rcx
        pushq %r11
        pushq %rdi
        pushq %rsi
        pushq %rdx
        pushq %r8
        pushq %r9
        pushq %r10
        subq $8, %rsp
        movq %rsi, %rdx
        movq %rdi, %rsi
        movq %rax, %rdi
        call system_call
        addq $8, %rsp
        popq %r10
        popq %r9
        popq %r8
        popq %rdx
        popq %rsi
        popq %rdi
        popq %r11
        popq %rcx
        popq %rsp
        sysretq

    .bss
    program_stack: .skip 8
    .text
}

private extern "C" {
    const call_entry: u8;
}

private function set_register(number: u32, value: u64) -> void {
    ![arch(x86_64, att)]
    ![clobber(rax, rdx, flags)]
    asm {
        movl ${number:"ecx"}, %ecx
        movq ${value}, %rax
        movq %rax, %rdx
        shrq $32, %rdx
        wrmsr
    }
}

/// Have the processor take `syscall` to `call_entry`.
function accept_calls() -> void {
    set_register(0xC0000081, 0x0010_0008_0000_0000);    // the segments of the kernel and of programs
    set_register(0xC0000082, &call_entry as u64);
    set_register(0xC0000084, 0x700);                     // no interrupt and no single step on the way in
}
```

**The program's file.** Cryo makes ELF files for a system of your own. Of such a
file the kernel needs the address the program starts at, and the list of its
segments, the parts that go into memory. Each says where it has to lie:

```cryo
// kernel/src/program.cryo
///! A program, which is an ELF file: where it goes in memory, and its start.

namespace Kernel::program;

/// The start of an ELF file of 64 bits.
![repr(C)]
type struct FileHeader {
    magic:         u32;
    kind:          [u8; 12];
    type_of_file:  u16;
    processor:     u16;
    version:       u32;
    entry:         u64;
    segments_at:   u64;
    sections_at:   u64;
    flags:         u32;
    header_size:   u16;
    segment_size:  u16;
    segment_count: u16;
}

/// A part of the file that goes into memory.
![repr(C)]
type struct Segment {
    kind:          u32;
    flags:         u32;
    offset:        u64;
    address:       u64;
    load_address:  u64;
    file_size:     u64;
    memory_size:   u64;
    alignment:     u64;
}

const ELF_MAGIC: u32 = 0x464C457F;
const LOADED:    u32 = 1;
const STACK_TOP: u64 = 0x4000000;

/// Put the program in `file` where it was linked for, and give the address it
/// starts at.
function load(file: u64) -> u64 {
    const header: FileHeader* = file as FileHeader*;
    assert(header.magic == ELF_MAGIC, "this is no program");
    for (i in 0..(header.segment_count as u64)) {
        const segment: Segment* = (file + header.segments_at + i * sizeof(Segment)) as Segment*;
        if (segment.kind != LOADED) { continue; }
        const from: u8* = (file + segment.offset) as u8*;
        const to: mut u8* = segment.address as mut u8*;
        for (at in 0..segment.memory_size) { to[at] = if (at < segment.file_size) { from[at] } else { 0 }; }
    }
    return header.entry;
}

/// Leave the kernel for the program at `entry`, with an empty stack.
function start(entry: u64) -> never {
    const stack: u64 = STACK_TOP;
    ![arch(x86_64, att)]
    asm {
        movq ${entry:"rcx"}, %rcx
        movq $2, %r11
        movq ${stack:"rdx"}, %rsp
        sysretq
    }
    loop { }
}
```

A segment may be larger in memory than in the file. The rest has to be zero: that
is where a program's globals without a first value are, and a kernel that leaves
old bytes there gets programs that fail in odd ways.

**Starting it.** QEMU loads the file named by `-initrd` and tells the kernel where
it is, through the address that `boot.cryo` passes on:

```cryo
// kernel/src/main.cryo
namespace Kernel;

import std::core::intrinsics::{ Location };
import Kernel::boot;
import Kernel::calls::{ accept_calls };
import Kernel::machine::{ log, stop };
import Kernel::program;

![no_mangle]
function __cryo_panic(message: string, at: Location*) -> never {
    log(f"kernel panic at {at.file()}:{at.line()}: {message}\n");
    stop();
}

/// What the emulator tells of the machine, as far as this kernel asks.
![repr(C)]
type struct Machine {
    magic:      u32;
    version:    u32;
    flags:      u32;
    file_count: u32;
    /// Where the files are that the emulator was given: an address and a length for each.
    files:      u64*;
}

![no_mangle]
function kernel_main(machine: Machine*) -> never {
    log(f"Tarn is running\n");
    assert(machine.file_count > 0, "no program was given");
    accept_calls();
    program::start(program::load(machine.files[0]));
}
```

That is all the kernel needs for this guide. Once there is a program to start, it
is given to QEMU with `-initrd`.

## 3. A target of your own

Programs for Tarn are built for a target that names the system and the folder of
its parts:

```ini
# tarn/tarn.target
[target]
name     = "x86_64-tarn"
based_on = "x86_64-unknown-linux-gnu"
os       = "tarn"

[platform]
source = "platform"
```

`based_on` says how values are passed in calls and what kind of file a program is.
It does not make Tarn a Linux: no gate of Linux holds, and there is no C library.

The folder has two halves. The **runtime** is what every Cryo program has in it:
the start, panics, checked arithmetic. It is built apart from the standard
library, so its files are in a folder of their own, `platform/runtime`, and it
asks for four things. The **library** asks for what it needs in parts, one file
for each, and two of them it cannot do without. So six files are the least a
system has, and here two more hold the calls.

**The runtime's files.** First the call itself. The processor overwrites `rcx` and
`r11`, and the kernel may write to memory, which the compiler has to know:

```cryo
// tarn/platform/runtime/system_calls.cryo
///! The kernel's calls that the runtime makes.

namespace CryoRt::platform::system::system_calls;

type struct SystemCall {
    const END_PROGRAM: u64 = 0;
    const WRITE:       u64 = 1;
    const TAKE_MEMORY: u64 = 2;

    /// Ask the kernel: what it gives, or -1 where it refuses.
    static make(number: u64, first: u64, second: u64) -> i64 {
        mut given: i64 = 0;
        ![arch(x86_64, intel)]
        ![clobber(rcx, r11, memory)]
        asm {
            mov rax, ${number:"rax"}
            mov rdi, ${first:"rdi"}
            mov rsi, ${second:"rsi"}
            syscall
            mov ${=given:"rax"}, rax
        }
        return given;
    }
}
```

Where a program starts. The kernel gives it a stack and nothing more, so this is
where the registers are made ready for `__cryo_start`, which takes a count and a
list of arguments and calls `main`:

```cryo
// tarn/platform/runtime/start.cryo
///! Where the kernel starts a program, with nothing but a stack.

namespace CryoRt::platform::system::start;

![naked] ![no_mangle]
function _start() {
    ![arch(x86_64, att)]
    asm {
        xorq %rbp, %rbp         // a backtrace ends here
        xorq %rdi, %rdi         // no arguments
        xorq %rsi, %rsi
        andq $-16, %rsp
        call __cryo_start
    }
}
```

```cryo
// tarn/platform/runtime/arguments.cryo
namespace CryoRt::platform::system::arguments;

import CryoRt::platform::contracts::{ ArgumentList, PlatformArguments };

type struct Arguments { }

implement trait PlatformArguments for struct Arguments {
    /// The kernel has none to give yet.
    static all(_count: i64, _values: mut i8**) -> ArgumentList { return ArgumentList::none(); }
}
```

When your kernel has arguments to give, put them where `_start` finds them and
return them here. `std::env::args` then has them.

```cryo
// tarn/platform/runtime/pages.cryo
namespace CryoRt::platform::system::pages;

import CryoRt::platform::contracts::{ PlatformPages };
import CryoRt::platform::system::system_calls::{ SystemCall };

type struct Pages { }

implement trait PlatformPages for struct Pages {
    static take(size: u64) -> mut u8* {
        const pages: i64 = SystemCall::make(SystemCall::TAKE_MEMORY, size, 0);
        return if (pages < 0) { null } else { pages as mut u8* };
    }

    /// The kernel takes nothing back.
    static give_back(_pages: mut u8*, _size: u64) -> void { }
}
```

```cryo
// tarn/platform/runtime/process.cryo
namespace CryoRt::platform::system::process;

import CryoRt::platform::contracts::{ PlatformProcess };
import CryoRt::platform::system::system_calls::{ SystemCall };

type struct Process { }

implement trait PlatformProcess for struct Process {
    static write_error(bytes: u8*, length: u64) -> i64 { return SystemCall::make(SystemCall::WRITE, bytes as u64, length); }

    static end(code: i32) -> never {
        loop { SystemCall::make(SystemCall::END_PROGRAM, code as u64, 0); }
    }

    /// A program has one thread.
    static thread_id() -> u64 { return 1; }

    static wait_forever() -> never { loop { } }
}
```

What each function has to do is written in `runtime/platform/contracts.cryo`.
`cryo version --verbose` says where the folders `runtime` and `stdlib` are.

**The library's two.** They call the kernel in the same way, so the library has
its own copy of the call:

```cryo
// tarn/platform/system_calls.cryo
///! The kernel's calls that the library makes.

namespace std::platform::system::system_calls;

internal type struct SystemCall {
internal:
    const WRITE:       u64 = 1;
    const TAKE_MEMORY: u64 = 2;

    /// Ask the kernel: what it gives, or -1 where it refuses.
    static make(number: u64, first: u64, second: u64) -> i64 {
        mut given: i64 = 0;
        ![arch(x86_64, intel)]
        ![clobber(rcx, r11, memory)]
        asm {
            mov rax, ${number:"rax"}
            mov rdi, ${first:"rdi"}
            mov rsi, ${second:"rsi"}
            syscall
            mov ${=given:"rax"}, rax
        }
        return given;
    }
}
```

```cryo
// tarn/platform/memory.cryo
namespace std::platform::system::memory;

import std::platform::memory::{ PlatformMemory };
import std::platform::system::system_calls::{ SystemCall };

internal type struct Memory { }

implement trait PlatformMemory for struct Memory {
    static map_memory(size: u64) -> mut u8* {
        const pages: i64 = SystemCall::make(SystemCall::TAKE_MEMORY, size, 0);
        return if (pages < 0) { null } else { pages as mut u8* };
    }

    /// The kernel knows no alignment but a page's: take more, and skip to the
    /// first address that fits.
    static map_aligned_memory(size: u64, alignment: u64) -> mut u8* {
        const start: u64 = Memory::map_memory(size + alignment) as u64;
        return if (start == 0) { null } else { ((start + alignment - 1) & ~(alignment - 1)) as mut u8* };
    }

    /// The kernel takes nothing back.
    static unmap_memory(_pointer: mut u8*, _size: u64) -> void { }
}
```

```cryo
// tarn/platform/base.cryo
namespace std::platform::system::base;

import std::io::error::{ IoErrorKind };
import std::platform::base::{ PlatformBase };

internal type struct Base { }

implement trait PlatformBase for struct Base {
    /// The kernel has no error codes yet: it does what it is asked, or not.
    static error_kind(_code: i32) -> IoErrorKind { return IoErrorKind::Other; }
}
```

Everything a program allocates comes from `map_memory`. The library asks for large
pieces and divides them itself, so a call each time is no loss. The memory has to
be zero, and has to start at a page.

**The first program.** It cannot print yet, but it can use whatever asks for
memory alone: text, arrays, boxes, sorting. What comes out is its exit code.

```ini
# hello/cryoconfig
[project]
project_name  = "hello"
target_type   = "executable"
entry_point   = "src/main.cryo"
target_triple = "../tarn/tarn.target"
```

```cryo
// hello/src/main.cryo
namespace Hello;

function main() -> i32 {
    mut words: [String] = [];
    for (word in Str::new("a system of my own").split(" ")) { words.push(String::from_str(word)); }
    words.sort();
    return words.length() as i32;
}
```

```sh
cd hello
cryo build
cd ..
qemu-system-x86_64 -cpu max -m 256M -kernel kernel/build/kernel -initrd hello/build/hello \
    -serial stdio -display none -no-reboot -device isa-debug-exit,iobase=0xf4
```

```text
Tarn is running
the program ended with 5
```

If a check fails in the program, the runtime's report already works, since
`process.cryo` can write:

```text
panicked at src/main.cryo:6:12 in Hello::main: Array: index out of range
the program ended with 101
```

## 4. One part after another

From here on the compiler tells you what is missing. A program that uses what Tarn
has no part for is refused, and the error names the file to write:

```text
error[E0512]: `std::collections::hashmap` needs the part `random` of the system `tarn`, which lacks it
 --> src/main.cryo:3:8
   |
 3 | import std::collections::hashmap::{ HashMap };
   |        ^~~~~~~~~~~~~~~~~~~~~~~~~~~ `tarn` has no `random`
 help: write the part in /home/you/tarn/platform/random.cryo, as `stdlib/platform/random.cryo`
       says what it has to do, or leave out what needs it
```

So each step is the same: open the file of that name in `stdlib/platform`, read
what its trait asks for, and write a type that does it. A function with a body
there may be left out. Here are two parts.

`console` is what `println` needs:

```cryo
// tarn/platform/console.cryo
namespace std::platform::system::console;

import std::core::result::{ Result };
import std::core::slice::{ Slice };
import std::io::error::{ IoError };
import std::platform::console::{ PlatformConsole };
import std::platform::system::system_calls::{ SystemCall };

internal type struct Console { }

implement trait PlatformConsole for struct Console {
    /// The kernel reads no keyboard yet, so the input has ended.
    static read(_buffer: mut &Slice<u8>) -> Result<i64, IoError> { return Result::Ok(0); }

    /// Output and errors go to the same place.
    static write(_descriptor: i32, bytes: &Slice<u8>) -> Result<i64, IoError> {
        return Result::Ok(SystemCall::make(SystemCall::WRITE, bytes.as_pointer() as u64, bytes.length() as u64));
    }

    static is_terminal(_descriptor: i32) -> boolean { return true; }
}
```

`random` is what a `HashMap` needs, so that nobody can choose keys that all land
in one place. Not every part has to ask the kernel:

```cryo
// tarn/platform/random.cryo
namespace std::platform::system::random;

import std::core::slice::{ Slice };
import std::platform::random::{ PlatformRandom };

internal type struct SystemRandom { }

implement trait PlatformRandom for struct SystemRandom {
    /// The processor has an instruction for it, so the kernel is not asked. It
    /// gives 8 bytes, and may fail, which it says in the carry flag.
    static fill(buffer: mut &Slice<u8>) -> i64 {
        mut bytes: u64 = 0;
        mut is_given: u8 = 0;
        ![arch(x86_64, att)]
        ![clobber(flags)]
        asm {
            rdrand ${=bytes}
            setc ${=is_given}
        }
        if (is_given == 0) { return -1; }
        const count: i64 = if (buffer.length() < 8) { buffer.length() } else { 8 };
        for (i in 0..count) { buffer[i] = ((bytes >> (i * 8)) & 0xFF) as u8; }
        return count;
    }
}
```

```cryo
// hello/src/main.cryo
namespace Hello;

import std::collections::hashmap::{ HashMap };
import std::fmt::{ println };
import std::target;

function main() -> i32 {
    mut ages: HashMap<String, i32> = HashMap::new();
    ages.insert("Ada", 36);
    ages.insert("Alan", 41);
    println(f"Hello from {target::OS_NAME}, where Ada is {ages.get("Ada").unwrap_or(0)}");
    return 0;
}
```

```text
Tarn is running
Hello from tarn, where Ada is 36
the program ended with 0
```

`cryo target show tarn/tarn.target` says which parts there are and which are
missing.

### What each part asks of the kernel

| Part | What the kernel has to have | What programs then have |
| --- | --- | --- |
| `console` | reading and writing a stream | `println`, `std::io::stdio` |
| `clock` | a clock that never goes back, the time of day, sleeping | `std::time` |
| `random` | bytes nobody can foresee | `HashMap`, `std::random` |
| `environment` | a place for variables, a current directory | the rest of `std::env` |
| `files` | open files by number, directories, and what is known of each file | `std::fs` |
| `math` | nothing: the functions are computed in the program | sines, powers and the like in `std::math` |
| `locks` | sleeping until a word in memory changes, and waking who sleeps on it | locks that more than one thread can use |
| `threads` | a second thread in the same memory, and a pointer of its own for each | `std::thread` |
| `readiness` | waiting for many open files at once | `async` programs |
| `signals` | telling a program that it should end | `std::process::Signals` |
| `processes` | starting a program, waiting for it, pipes | `std::process` |
| `network` | sockets, and the addresses of a name | `std::net` |
| `certificates` | a list of whom the system trusts | HTTPS |
| `libraries` | loading code into a running program | `std::ffi::library` |

Some parts need others: [section 23.9](./cryo.md#239-target-files) lists them.
`console`, `clock`, `random` and `files` are a good order to begin with, since
each is a few calls and most programs need them. `math` needs no kernel at all and
can come whenever a program wants it.

Cryo's own tests have a system with every part, in
[`tests/fixtures/pebble`](../tests/fixtures/pebble). Its kernel has Linux's calls,
and no C library comes into it. A part of it is a good start for yours: the locks,
the threads and the math are mostly or wholly independent of the kernel.

### Parts that are easy to get wrong

**Files.** A failure is an `IoError`, and `IoErrorKind` is how a program tells
"not found" from "not allowed". Give your calls error codes before you write this
part, and have `error_kind` in `base.cryo` turn each into its kind. A read or a
write may move fewer bytes than it was asked to; the library then asks again. 0
bytes read means the end of the file, so never return it when there is only
nothing yet.

**Locks.** A lock that is all zeros has to be one that nobody holds: the library's
globals start that way, and nothing makes them ready. A lock may not allocate,
since the heap and the standard streams use locks themselves. All of them can be
built on one pair of calls, "sleep while this word has this value" and "wake those
who sleep on this word". The kernel must compare and fall asleep in one step, or a
wake between the two is lost and the thread sleeps for ever.

**Threads.** Each thread has its own `![thread_local]` globals, and on x86-64
finds them through the base of `fs`. `std::platform::thread_storage` makes the
room and says what the base has to be. The program's first thread gets it in
`start_program` of `base.cryo`, every other one when it is started. Three things
go wrong here:

- The kernel has to save the base of `fs` and the vector registers of a thread
  when it changes to another.
- A new thread can run, and end, before the call that started it returns. If the
  kernel tells the parent anything through memory, such as the thread's number, it
  has to do so before the thread can run. Otherwise it writes over what the
  thread's end left in the same place, and `join` waits for ever.
- A thread that ends cannot give back the stack it stands on and then go on.
  `join` gives it back, or, for a detached thread, a few instructions that use no
  stack.

One thread that works says little. Start a few thousand, one after another and
then many at once, and watch the memory: a leak or a race that one thread never
shows is there within seconds.

## 5. From here to a real system

Tarn leaves out what a kernel for more than one program needs. None of it changes
the files in `tarn/platform` but for the calls they make:

- **Errors of the processor.** Without a table for interrupts, a program's wrong
  pointer restarts the machine. This is the first thing to add, as it makes every
  later mistake visible.
- **Memory of its own for each program.** Here every program can read and write
  the kernel. Each program needs its own tables of addresses, with the kernel's
  pages closed to it, and the kernel has to check every address that a program
  gives it.
- **Memory that comes back.** `unmap_memory` does nothing here. A program that
  runs for long needs it.
- **More than one thread.** A timer that interrupts, and a stack in the kernel for
  each thread. `call_entry` has one stack for all.

**Programs for Linux as a first step.** If your kernel answers Linux's own calls,
with their numbers and structures, a program built for `x86_64-unknown-linux-musl`
runs on it with no folder of parts: it is one file that brings its C library.
Linux puts such a program at another address on each run. A kernel that loads a
program only where it was linked for needs a target file that says so:

```ini
# linux.target
[target]
name     = "tarn-linux"
based_on = "x86_64-unknown-linux-musl"

[code]
fixed_address = true
```

That is much more work in the kernel, and less outside it. The two go together
well: the same calls can serve a target of your own later, whose programs are
smaller.

**Starting on a real machine.** A PC's firmware (UEFI) starts a program from the
disk, and that program loads the kernel. It is a Windows file in form, so its
target is based on that one:

```ini
# loader.target
[target]
name     = "tarn-loader"
based_on = "x86_64-pc-windows-gnu"

[link]
entry     = "efi_main"
subsystem = "efi_application"
```

Its cryoconfig has `no_std = true`, `no_runtime = true` and `panic = "abort"`
under `[compiler]`. The result is a `.efi` file, which the firmware looks for as
`EFI/BOOT/BOOTX64.EFI`.

**ARM64.** A kernel is built for `aarch64-unknown-none-elf`, and [section
23.9](./cryo.md#239-target-files) shows its first instructions. Programs for a
system of your own are based on `aarch64-unknown-linux-gnu`. What you write
differs in the assembly: the call (`svc #0`), the start, and the thread's pointer,
which is in `tpidr_el0`. Cryo's tests have no such system yet.

**Testing.** `cryo test` cannot run a program of another system, so test a part
with a program that uses it, in the emulator, and compare what it prints. Code of
yours that does not depend on the system can be a library of its own, tested with
`cryo test` on the machine you work on.

**A new release of Cryo.** The traits in `stdlib/platform` follow what the library
needs, so a new release can ask for something more. The compiler then names each
function that is missing.
