# The Cryo Language Reference

> **Version:** 1.1.0 \
> **Last revised:** December 2026

Cryo is a statically-typed, compiled systems language. It targets native machine code through LLVM 20, has a self-hosted compiler, and ships a standard library written entirely in itself. Three principles shape the language:

1. **Explicit.** A value converts implicitly only where it cannot change; every other cast is written with `as`. Type inference stays local, and a binding is immutable unless it says `mut`.

2. **One toolchain.** A single `cryo` binary builds, runs, tests, formats and checks a project and fetches its dependencies. The package manager and the test runner ship with the compiler.

3. **Ownership without annotations.** Every value has one owner, and moves and destructors are checked at compile time: no garbage collector, no lifetime annotations. Borrow checking is designed and arrives in 1.x; [section 15.5](#155-memory-safety) lists what 1.0 checks.

The rest of this document is organised by feature area. An example with a `main` is a complete program that builds and runs as written; a shorter one shows only the declarations or statements its rule is about. A rule the compiler does not enforce yet says so where it is stated.

---

## Table of Contents

- [1. Lexical Structure](#1-lexical-structure)
- [2. Type System](#2-type-system)
- [3. Variables and Constants](#3-variables-and-constants)
- [4. Functions](#4-functions)
- [5. Operators](#5-operators)
- [6. Control Flow](#6-control-flow)
- [7. Pattern Matching](#7-pattern-matching)
- [8. Structs](#8-structs)
- [9. Enums](#9-enums)
- [10. Traits](#10-traits)
- [11. Generics](#11-generics)
- [12. Implement Blocks](#12-implement-blocks)
- [13. Modules and Imports](#13-modules-and-imports)
- [14. Pointers and Memory](#14-pointers-and-memory)
- [15. Ownership, Copy, and Drop](#15-ownership-copy-and-drop)
- [16. Directives and Attributes](#16-directives-and-attributes)
- [17. Foreign Function Interface](#17-foreign-function-interface)
- [18. Asynchronous Programming](#18-asynchronous-programming)
- [19. The Standard Library](#19-the-standard-library)
- [20. Testing](#20-testing)
- [21. Reserved Syntax](#21-reserved-syntax)
- [22. Grammar Summary](#22-grammar-summary)
- [23. Project Configuration (cryoconfig)](#23-project-configuration-cryoconfig)
- [24. Command-Line Interface](#24-command-line-interface)
- [25. Stability](#25-stability)
- [26. The Runtime](#26-the-runtime)

---

## 1. Lexical Structure

This section describes the building blocks the lexer recognises before any syntactic or semantic meaning is assigned.

A source file is UTF-8. A UTF-8 byte order mark (`EF BB BF`) at the very start of a file marks the encoding and is no part of the text: it is skipped, and columns on line 1 count from the character after it. Anywhere else outside a literal or comment, the same bytes are an unexpected character.

### 1.1 Identifiers

An identifier begins with a letter (`a`-`z`, `A`-`Z`) or underscore, followed by any sequence of letters, digits, and underscores.

```
identifier = letter { letter | digit | "_" }
```

The compiler does not enforce naming, but the standard library and ecosystem use the following conventions, which the bundled TextMate grammar and LSP also assume:

- `snake_case` for variables, functions, methods.
- `PascalCase` for types (struct, union, enum, trait, alias).
- `SCREAMING_SNAKE_CASE` for compile-time constants.

### 1.2 Keywords

Keywords are reserved identifiers. They cannot be used as variable, free-function, or type names — but they **can name a member**: a field or a method, declared and used.

```cryo
![repr(C)]
type struct VkDescriptorPoolSize {
    type:  u32;          // the C header's own field name
    count: u32;
}

function main() -> i32 {
    mut p: VkDescriptorPoolSize = VkDescriptorPoolSize { type: 1, count: 4 };
    p.type = 2;
    return 0;
}
```

A member position is never a declaration or an operator, so the keyword is unambiguous there: what follows the name says which member it is — `(` or `<` a method, `:` a field — and after `.` or `::` a token can only be a member name. This exists because a bound C struct's field names are not Cryo's to choose; a binding generator cannot rename `type` without breaking the ABI it exists to preserve.

The exceptions are the keywords a member position reads *first*: `public`, `internal` and `private` open a visibility label, `static` and `async` are member modifiers, and `protected`, `virtual` and `override` are read there to be refused (`E0117`). A field with one of those eight names cannot be declared, and a C struct carrying one still needs a `![repr(C)]` shadow struct.

A **binding** is the other way round. A statement that begins with a keyword opening a declaration is parsed as that declaration, so a local named by one could never be assigned or called through: `module = q;` is not an assignment. The 21 keywords that open a declaration - `function`, `macro`, `const`, `mut`, `type`, `struct`, `class`, `enum`, `trait`, `import`, `module`, `extern`, `implement`, `public`, `internal`, `private`, `protected`, `namespace`, `intrinsic`, `static`, `async` - therefore cannot name a variable, a parameter, a pattern binding or a destructured local (`E0100`): a keyword is never an identifier. The same holds for the 23 keywords a statement or an expression begins with - `if`, `while`, `do`, `loop`, `for`, `match`, `return`, `break`, `continue`, `unsafe`, `asm`, `true`, `false`, `null`, `this`, `new`, `sizeof`, `alignof`, `typeof`, `delete`, `await`, `yield`, `move` - since every bare use of such a name reads as the keyword: `delete()` is the delete operator and `match;` the head of a match. A **free function** is named bare too, so neither group names one; a method, reached only after `.` or `::`, may take any of them (`Router.delete`). `this` stays a parameter name: it is the by-value receiver. A scalar type's name - `i8` through `i128`, `u8` through `u128`, `isize`, `usize`, `f32`, `f64`, `char`, `boolean` - names no variable, parameter, pattern binding or destructured local either (`E0100`): such a value would stand in front of the type wherever the type is written bare, so `i8::MIN` would look its path up in the value, and a type's name always means the type. The 4 words reserved for future use - `auto`, `unsigned`, `tuple`, `optional` - name nothing either (`E0100`): a program that named something by one would change meaning when the form it is kept for arrives. `volatile` opens a type, which may stand where an argument does, and names nothing either (`E0100`). Keywords that open nothing and are kept for nothing (`default`, `string`) remain legal names, and so do the alias keywords (`int`, `float`, ...), which also name modules; a destructuring shorthand over a field named by one of these keywords needs a rename: `const { type: t }: S = s;`.

```cryo
const module: i32 = 42;                  // error[E0100]: expected a variable name, found `module`, which is a reserved word
function delete() -> i32 { return 0; }   // error[E0100]: expected a function name, found `delete`, which is a reserved word
mut i8: i16 = 3;                         // error[E0100]: expected a variable name, found `i8`, which names a primitive type
```

A method may take any of these names, since it is named after `.` or `::`:

```cryo
type struct Router {
    routes: i32;

    delete(mut &this, path: string) -> void { this.routes = this.routes - 1; }
}

function main() -> i32 {
    mut router: Router = Router { routes: 1 };
    router.delete("/items");   // a method: named after `.`
    return router.routes;
}
```

| Control flow | Declarations    |             | Modifiers   | Operator keywords | Special values | Reserved for future use |
| ------------ | --------------- | ----------- | ----------- | ----------------- | -------------- | ----------------------- |
| `if`         | `function`      | `from`      | `const`     | `new`             | `true`         | `yield`                 |
| `else`       | `class`         | `as`        | `mut`       | `delete`          | `false`        | `auto`                  |
| `match`      | `struct`        | `implement` | `static`    | `sizeof`          | `null`         | `unsigned`              |
| `while`      | `enum`          | `intrinsic` | `public`    | `alignof`         | `this`         | `tuple`                 |
| `for`        | `trait`         | `where`     | `internal`  | `typeof`          | `This`         | `optional`              |
|              | `macro`         |             | `private`   |                   |                |                         |
| `loop`       | `type`          | `extern`    | `protected` | `in`              |                |                         |
| `do`         | `namespace`     | `with`      | `virtual`   | `as`              |                |                         |
| `break`      | `module`        |             | `override`  | `await`           |                |                         |
| `continue`   | `import`        |             | `inline`    |                   |                |                         |
| `return`     | `export`        |             | `unsafe`    |                   |                |                         |
| `asm`        | `static_assert` |             | `move`      |                   |                |                         |
|              | `union`         |             | `async`     |                   |                |                         |
|              | `default`       |             | `volatile`  |                   |                |                         |

`class`, `protected`, `virtual` (outside a trait object's type), `override` and `default` open
no form of the language: they are reserved, so a declaration or member written with one is
refused where it is written (`E0117`) rather than misread.

`with` lists the traits a struct or enum derives (see [section 10.8](#108-derived-implementations-with-)).

`move` marks a closure that takes ownership of what it captures; a closure written without it borrows each captured value that is not `Copy` (see [section 2.5](#25-function-types) and [section 15.3](#153-move-checking)).

`async` marks a function, method, or trait method whose body is compiled into a state machine and whose call returns a future; `await` suspends the enclosing `async` body until a future completes (see [section 18](#18-asynchronous-programming)).

Reserved-for-future-use keywords are recognised by the lexer and open no form: none names a variable, a parameter, a pattern binding, a destructured local or a free function (`E0100`), and `yield`, which the parser reads as an expression, is refused (`E0209`). See [section 21](#21-reserved-syntax).

### 1.3 Comments

Cryo recognises four comment styles. Documentation comments are semantically meaningful: they attach to the declaration that follows them and surface in LSP hovers and generated documentation.

```cryo
// Line comment.

/* Block comment.
   Spans multiple lines. */

/// Outer documentation comment (line form). Attaches to the next declaration.
/// Multiple consecutive /// lines are joined.

/** Outer documentation comment (block form). Attaches to the next declaration. */

///! Inner documentation comment. Attaches to the enclosing module/namespace.
```

### 1.4 Literals

#### Numeric Literals

Integer literals support four bases. Underscores are visual separators that the compiler ignores. A type suffix pins the literal to a width; without one, the type is inferred from context (defaulting to `i32` for integers and `f64` for floats).

```cryo
const DECIMAL: i32     = 42;           // decimal
const SEPARATED: i32   = 1_000_000;    // separators: identical to 1000000
const HEX: i32         = 0xFF;         // hex
const BINARY: i32      = 0b1010;       // binary
const OCTAL: i32       = 0o755;        // octal
const WIDE: u64        = 42u64;        // typed: unsigned 64-bit
const NARROW: i8       = 42i8;         // typed: signed 8-bit
const RATIO: f64       = 3.14;         // float (defaults to f64)
const SINGLE: f32      = 3.14f32;      // explicit 32-bit float
const SCIENTIFIC: f64  = 1.0e10;       // scientific notation
const SMALL: f64       = 2.5e-3f64;    // scientific with explicit type
```

**Type suffixes:** `u8` `u16` `u32` `u64` `u128` `i8` `i16` `i32` `i64` `i128` `usize` `isize` `f32` `f64`

A literal stored where an integer of a written type is - a constant's or a variable's initializer, an assignment's value, a call's argument, a returned value - takes that type, and must hold its value there.  So must an expression made only of literals: its value is what the arithmetic gives, computed exactly at compile time, so an intermediate value the type does not hold changes nothing (`(200 + 100) / 2` stored in a `u8` is 150, and `300 - 100` is 200), and a type that does not hold the value is refused (`E0010`) rather than wrapped.  A literal with a type suffix keeps that type inside such an expression, so the expression has it too: `1u64 << 40` passed to a generic parameter binds it to `u64`, and beside a `u8`, `(7u16 + 1u16)` is a `u16` operand.  A value is held up to the type's unsigned maximum (a bit pattern) and, for a signed type, down to its minimum. `usize` and `isize` are 32 bits on a 32-bit target, so they hold a literal only where it is the same value on every target: a `usize` up to `u32`'s maximum, an `isize` in `i32`'s range, with no bit pattern past it. A wider value is written in a 64-bit type and converted with `as`.

```cryo
const a: u8 = 100 + 100;   // 200: held
const b: u8 = 200 + 100;   // error[E0010]: 300 does not fit `u8`, and would silently truncate
const c: i8 = 0 - 128;     // -128: held
```

A literal an integer is compared with, or combined with by an operator, takes the integer's type the same way, so `x != 127` and `x != -128` with `x: i8` are both comparisons of two `i8`s. An operand made only of literals beside one that is not - outside a shift - and a compound assignment's value made only of literals are their exact value, computed first, and take the other operand's type only where that type holds the value: with `x: i8`, `x + (200 / 2)` adds 100. Where the type does not hold it, the value keeps its default type and the operation widens the other operand to it, as an implicit conversion does: with `w: u8`, `w + (1 << 20)` is the `i32` 1048577, and `w + (200 + 100)` is an `i32` sum, which a `u8` place does not take (`E0200`). A negated literal is held the same way by a signed operand: beside an `i8`, `-129` keeps its default type rather than wrapping to 127, so `x + -129` is an `i32` sum. A negated literal takes the type of a signed operand only: beside an unsigned one, `-1` keeps its default type rather than becoming a huge unsigned value. So does any negative value made by arithmetic on literals (`0 - 1`, `-(1 + 2)`). With `b: u8`, `b += -1` is refused (`E0200`): the `u8` holds no negative value, and the help writes `b -= 1`. With `x: u32`, `x + -1` is refused (`E0229`), since neither `u32` nor `i32` holds every value of the other, and the help writes `x - 1`; with `w: u8`, `w + -1` is the `i32` sum, which a `u8` place does not take. A complement of a literal beside an unsigned operand is that operand's bit pattern, not a negative number, wherever the operation is written, an interpolated value or a generic argument included: with `x: u32`, `x & ~0xFF` clears the low eight bits of `x`. An argument is held to its parameter the same way, including a parameter whose type the call's expected type decides: `const h: Holder<i16> = Holder::make(-3);` passes `-3` as an `i16`, while `-129` for an `i8` or `-3` for a `u16` is refused (`E0214`). An argument made only of literals passes its exact value and is held by its parameter as that value's literal would be: `take_i8(-(100 + 28))` passes -128, and `take_u8(200 + 100)` is refused (`E0214`).

A shift's amount does not type the value shifted: a literal shifted by an amount not made only of literals takes the integer type expected of the result, where one is - an initializer's, an assignment's, an argument's or a return's - so `const p: u64 = 1 << (u64::BITS - 1);` shifts at 64 bits, not at the `u32` amount's 32.  A shift's result is always the shifted value's type, and the amount's type never changes it: `b << n` with `b: u8` and `n: u64` is a `u8`.  Where no integer type is expected, a shifted literal takes the amount's type, and must be held by it as a literal stored at that type is: with `u: u8` and `n: i8`, `300 << u` and `-129 << n` are refused (`E0010`) rather than shifted as 44 and 127.

An integer becomes a `char` only through `as char`, whatever its width, a literal included: an integer stored where a `char` is - an initializer, an assignment, an array element, a returned value - is refused (`E0200`), and an integer argument to a `char` parameter is refused (`E0214`), so `65` passed for a character is never silently `'A'`. A character is written in quotes, `'A'` or `'\0'`. A `char` holds a Unicode scalar value, U+0000 to U+D7FF or U+E000 to U+10FFFF, so `as char` of a constant outside them - past U+10FFFF (`0x110000 as char`), a surrogate code point (`0xD800 as char`), or below zero - is refused where it is written (`E0010`), a named constant and a constant expression included; an operand known only when the program runs is converted as it is. A `char` widens into an integer that holds every code point (`u32`, `i64`), implicitly, and narrows only through `as`.

No integer type holds a value past `u128::MAX`, so an integer literal writing one is refused wherever it stands (`E0010`) rather than wrapped. A literal is a float only when it has a fraction or an exponent: `0xE` and `5usize` are integers. A float literal where only an integer stands - an enum discriminant (E0065), a directive argument, a fixed array's size - is refused rather than read as its integer part.

The standard library reads a literal's digits the same way: `u128::parse_literal(text, radix)` and `u64::parse_literal(text, radix)` take digits of `radix` with `_` separators anywhere among them, and answer `None` for a value past the type's maximum, a byte that is neither a digit nor `_`, or no digit at all. Neither reads a sign, a radix prefix or a suffix; `u64::parse_radix` is the same without the separators.

> **Trap.** Integer literals exceeding `i64::MAX` (e.g. `0xFFFF_FFFF_FFFF_FFFF`) wrap to negative when used inline against a `u64` operand. Hoist the literal into a `const u64 NAME = ...` binding to compare correctly.

#### String and Character Literals

Strings are enclosed in double quotes; characters in single quotes. Both share the same set of escape sequences.

```cryo
const GREETING: string = "Hello, world!";
const TWO_LINES: string = "line one\nline two";
const LETTER: char = 'A';
const NEWLINE: char = '\n';
const HEX_LETTER: char = '\x41';    // hex byte: equivalent to 'A'
```

**Escape sequences:**

| escape | value |
|---|---|
| `\n` `\t` `\r` | newline (10), tab (9), carriage return (13) |
| `\a` `\b` `\f` `\v` | bell (7), backspace (8), form feed (12), vertical tab (11) |
| `\\` `\'` `\"` | the backslash or quote itself |
| `\xHH` | the byte one or two hex digits spell |
| `\OOO` | the byte one to three octal digits spell |
| `\u{H...}` | the Unicode scalar value one or more hex digits spell, up to `10FFFF` |

An octal escape is one to three digits `0`-`7`, read as C reads them: the escape ends after three digits or at the first character that is not one, so `\0` is NUL, `"\033[1m"` is ESC and then `[1m`, `\177` is 127, and `"\0123"` is `\012` (newline) and then `3`. `\8` and `\9`, and an octal value above `\377`, are refused (`E0013`).

In a string, `\u{...}` is the code point's UTF-8 bytes, so `"\u{e9}"` is the two bytes `C3 A9`; in a character it is the code point itself, so `'\u{42}'` is `'B'`. A `char` is 32 bits wide, so it holds every code point up to `10FFFF`: `'\u{1F600}'` is the code point U+1F600. A surrogate, `\u{D800}` to `\u{DFFF}`, is no scalar value - no character holds one and UTF-8 has no encoding of one - so it is refused in a string and in a character (`E0006`); a code point above `FFFF` is written whole, never as a pair of surrogates. A malformed `\u` (no braces, no digit, or past `10FFFF`), a `\x` with no hex digit, and an escape this table does not name (`\q`) are kept as written in a string; in a character, an escape the table does not name is the character after the backslash.

A string literal keeps every byte it spells, a NUL among them: the constant the compiler emits for `"a\0b"` is `a`, NUL, `b` and the terminating NUL. A `string` is read up to its first NUL by what measures it, so `"a\0b".length()` is 1 while the bytes after the NUL are still there to be read through a pointer.

A string literal is a `string`, the C string, wherever no other type is asked of it: `const s = "hello";` declares a `string`. Where a `Str` is asked for - a `Str` binding, parameter or field - it is a `Str` ([section 16.1.1](#1611-implicit-converters)). The methods of `Str` are called on either: `"a,b".contains(",")`, `s.trim()` ([section 16.1.1](#1611-implicit-converters)).

A raw string, `r"..."`, has no escapes: every byte between its quotes is what it spells, a backslash too. It suits a Windows path, a regular expression and a text that shows escapes:

```cryo
const HOME: string = r"C:\Users\new";      // the same text as "C:\\Users\\new"
const NUMBER: string = r"\d+\.\d*";
const DRIVE: string = r"C:\";              // a backslash keeps no string open
```

The first `"` after the opening one closes it. A raw string that holds quotes is written between marks, `r#"..."#`, and only a `"` with a `#` after it closes that. Any number of marks may be written, as many on each side, so there is a form for every text:

```cryo
const JSON: string = r#"{"name": "cryo", "path": "C:\\Users"}"#;
const FORM: string = r##"a raw string is r#"..."#"##;
```

A raw string is a string literal in every other way: it may run over several lines, and it stands where one does - a pattern, a format string, the argument of an attribute, a hole of an f-string. The `r`, the marks and the quote are written against each other, as the `f` of an f-string and its quote are.

#### f-strings (string interpolation)

An f-string, prefixed with `f`, builds an owned `String` by interpolating
expressions written inside `{...}`:

```cryo
import std::collections::string::{ String };

function main() -> i32 {
    const x: i32 = 42;
    const opt: Option<i32> = Option::Some(7);
    const s: String = f"x = {x}, opt = {opt:?}";   // "x = 42, opt = Some(7)"
    return 0;
}
```

- `{expr}` formats `expr` through the `Display` trait; `{expr:?}` formats it
  through `Debug`, and `{expr:#?}` through `Debug` in its pretty form - a
  member per line, indented by depth, as `Formatter::pretty` writes it. Any
  type implementing the relevant trait works, including `Option`, `Result`,
  and `Array<T>`.
- The embedded expression is a full expression: `f"{a + b}"`, `f"{p.x}"`,
  `f"{m.get(k)}"`. Because a hole holds source rather than literal text,
  quoting nests inside it - a string or char literal written in a hole is its
  own literal, and its quotes and braces are not f-string syntax:

  ```cryo
  import std::collections::string::{ String };

  function panel(shown: boolean) -> String {
      return f"panel {if (shown) { "shown" } else { "hidden" }}";
  }
  ```

  Only a `"` outside every `{...}` closes the f-string.
- The text outside the holes takes the escapes a string literal takes.
  `\u{H...}` is one escape there too, so its braces open no hole:
  `f"\u{41}{n}"` is `A` followed by `n`.
- A hole may carry a **format spec** after a colon:

  ```
  {expr:[[fill]align][+][#][0][width][.precision][type]}
  ```

  - `align` is `<` (left), `>` (right), or `^` (centre); the default is
    left. `fill` is any single character placed before the alignment
    (`{n:*>6}` → `****42`).
  - `width` is a minimum field width counted in Unicode scalars; shorter
    values are padded with `fill` (space by default).
  - A leading `0` zero-pads numbers, keeping the sign and any radix prefix
    leftmost (`{−5:06}` → `-00005`, `{255:#06x}` → `0x00ff`).
  - `.precision` truncates a Display value to that many scalars
    (`{"hello":.3}` → `hel`) and sets the fractional digits of a float
    (`{pi:.2}` → `3.14`), as many whatever the value is: `{1.0e-9:.2}` →
    `0.00`, `{0.0:.1}` → `0.0`, `{1.0e20:.1}` → `100000000000000000000.0`.
    The digits are those of the exact value, rounded at the last, a half away
    from zero (`{2.5:.0}` → `3`, `{0.1:.20}` → `0.10000000000000000555`).
  - `type` selects an integer radix: `x`/`X` (hex), `o` (octal), `b`
    (binary); `#` adds the `0x`/`0o`/`0b` prefix. A radix formats the
    value's own-width two's-complement bits, so `{(-5i32):x}` → `fffffffb`.
  - `type` `e` writes a number in scientific form, with `.precision` digits
    after the mantissa's point and six without one: `{1234.5:.2e}` →
    `1.23e+3`, `{0.00012:.1e}` → `1.2e-4`. An integer is written as the
    `f64` nearest it.
  - `+` writes the sign of a decimal number that is not negative too
    (`{42:+}` → `+42`, `{0.5:+.1}` → `+0.5`), kept leftmost by a `0` flag
    as `-` is. A radix has no sign to write, and NaN none either.
  - The spec separator is the first top-level `:`. A hole that mixes a
    ternary with a spec must parenthesise the ternary
    (`f"{(c ? a : b):>4}"`); a bare `a ? b : c` (spaces around `:`) is not
    mistaken for a spec.
  - What follows the expression is a spec, `?` or `#?`, or nothing: anything
    else is refused (`{x:>20?}`, E0101), not left out.
  - A value that is no number and no text is asked for its `Display` text
    twice where a width is given: once to count it, since what goes before it
    depends on its length, and once to write it. Nothing is allocated for it.
- `{{` and `}}` produce literal `{` and `}`. Standard escape sequences in the
  literal text are processed as in a normal string.
- The result is a heap-backed `String` the caller owns (and drops). The
  parser desugars the whole f-string to calls of the builders in
  `std::fmt::interpolation`, the language items `format_new`,
  `format_append_literal`, `format_append_display`, `format_append_debug`
  and `format_append_spec` ([section 16.1](#161-recognised-attributes)).
  The calls name the builders themselves, so nothing is imported for them,
  and a function of the writing module spelled the same is neither called
  nor in the way.
- An f-string written directly as an argument whose parameter has the type
  `fmt::Arguments` is not built into a `String`. It becomes the f-string's
  pieces - its literal text, and a borrow of each hole's value - and the
  callee writes them where it writes, each hole formatted straight into the
  destination when it is written:

  ```cryo
  import std::collections::string::{ String };
  import std::fmt::display::{ Display, Formatter };
  import std::fmt::error::{ FormatError };

  function label(name: string, code: i32) -> Result<String, FormatError> {
      mut out: String = String::new();
      out.write(f"{name}: {code:04x}")?;   // FormatWrite.write, every sink has it
      return Result::Ok(out);
  }

  type struct Elapsed { secs: i64; millis: i64; }

  implement trait Display for Elapsed {
      fmt(&this, f: mut &Formatter) -> Result<(), FormatError> {
          f.write(f"{this.secs}.{this.millis:03}s")?;    // Formatter.write, inside a Display
          return Result::Ok(());
      }
  }
  ```

  Only that position changes an f-string. Bound to a variable, returned,
  stored in a field, or passed for a parameter of any other type - a
  generic `T` included - it is a `String`, so a borrow of a hole never
  outlives the call it is passed to. A number in a hole with a spec is
  rendered on the stack; a spec on another type's `Display` text formats
  that text into a `String` first. The lowering replaces each builder by
  the one that records its piece (`format_pieces_new`,
  `format_pieces_literal`, `format_pieces_display`, `format_pieces_debug`,
  `format_pieces_spec`) and borrows the chain into the `fmt::Arguments`
  that `format_arguments_new` makes; `fmt::Arguments` is the language item
  `format_arguments`.

For raw, untyped formatted output (C `printf` semantics, `%d`/`%s`
specifiers, not type-checked), use `printf` from `std::fmt`. It is an
ordinary variadic function, not an intrinsic, and it is **not** in the
prelude: write `import std::fmt;` and call `fmt::printf(...)`, or
`import std::fmt::{ printf };` to call it bare. For typed,
`Display`-formatted output, build a `String` (usually with an f-string) and
pass it to `print` / `println` from `std::fmt`; both take a *single*
already-formatted argument (`println(f"{x}")`), not a printf-style format
string with trailing values.

#### Boolean and Null Literals

```cryo
const YES: boolean = true;
const NO: boolean = false;
const NOWHERE: i32* = null;   // null pointer; valid in any pointer context
```

Booleans are strict. Nothing converts to `boolean`, implicitly or with `as`: no integer, `char`, float, pointer, enum, `Option` or `Result` has a truth value. Every place that wants a truth value requires exactly `boolean`: an `if`, `while`, `do`/`while` or `for` condition, a match guard, an `if` expression, the operands of `&&`, `||` and `!`, and any value assigned, passed or returned as a `boolean`. A test is written as the comparison it means:

```cryo
type enum Color with [Eq] { Red; Green; }

function count(n: i32, p: i32*, c: Color) -> i32 {
    mut tests: i32 = 0;
    if (n != 0) { tests = tests + 1; }            // not `if (n)`; `n as boolean` is refused too
    while (p != null) { return tests; }           // not `while (p)`
    if (c == Color::Red) { tests = tests + 1; }   // not `if (c)`, for any enum
    return tests;
}
```

The other direction stays: `boolean as` an integer type is `1` for `true` and `0` for `false`.

---

## 2. Type System

Every value in Cryo has a known type at compile time. A binding's type is either written explicitly or inferred from its initialiser (local inference only - see [section 3](#3-variables-and-constants)). A number converts implicitly only to a type that holds every value of its own ([section 2.9](#29-casting-with-as)), and a value converts implicitly through an `![implicit]` converter only where its declared type is written - an argument, a typed binding, a returned or assigned value, a struct field, or an array literal's element ([section 16.1.1](#1611-implicit-converters)); any other conversion is written with `as`.

### 2.1 Primitive Types

| Type                          | Description                                                                                                                                      | Size                     |
| ----------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------ | ------------------------ |
| `void`                        | No value; what a function that produces none returns (below).                                                                                    | 0                        |
| `boolean`                     | `true` / `false`. Not interchangeable with integers.                                                                                             | 1 byte                   |
| `char`                        | 32-bit unsigned Unicode scalar value, `'\0'` to `'\u{10FFFF}'`.                                                                                  | 4 bytes                  |
| `string`                      | NUL-terminated text (`u8*`). FFI-shaped.                                                                                                         | pointer                  |
| `int`                         | Default signed integer; alias for `i32`.                                                                                                         | 4 bytes                  |
| `i8` `i16` `i32` `i64` `i128` | Signed integers of fixed width.                                                                                                                  | 1 / 2 / 4 / 8 / 16 bytes |
| `uint`                        | Default unsigned integer; alias for `u32`.                                                                                                       | 4 bytes                  |
| `u8` `u16` `u32` `u64` `u128` | Unsigned integers of fixed width.                                                                                                                | 1 / 2 / 4 / 8 / 16 bytes |
| `float`                       | Alias for `f32` (single-precision IEEE 754). Distinct from `double`. Bare float literals still default to `f64`.                                 | 4 bytes                  |
| `f32` `f64`                   | IEEE 754 floats.                                                                                                                                 | 4 / 8 bytes              |
| `double`                      | Alias for `f64`.                                                                                                                                 | 8 bytes                  |
| `usize` `isize`               | Pointer-width unsigned / signed integers - distinct types whose width tracks the target's pointer size (the natural type for sizes and indices). | 8 bytes on 64-bit        |
| `never`                       | The type of an expression that does not return. Only valid as a return type, and written by functions that always panic, trap, or diverge.       | 0                        |
| `()`                          | The unit type. A value of this type carries no information.                                                                                      | 0                        |

No value has type `void`, so nothing that holds one is declared with it: a variable, a parameter, a field, a variant's payload, an array's or a tuple's element written `void`, or with an alias of it, is refused (`E0104`). It is written as a return type, as what an untyped pointer points at (`void*`) and as a type argument (`Result<void, Error>`). The type whose one value carries nothing is `()`.

In performance-sensitive or cross-platform code, prefer the explicit-width forms (`i32`, `u64`, `f64`) so the layout is unambiguous. The shorthand aliases exist for ergonomics.

A `char` answers what it is in any language: `is_alpha`, `is_alphanumeric`, `is_uppercase`, `is_lowercase` and `is_whitespace` are true of `é`, `Ж` and `語` as they are of `a`, by what the Unicode Character Database, version 17, says of each. The same questions of ASCII alone are `is_ascii_alpha`, `is_ascii_alphanumeric`, `is_ascii_uppercase`, `is_ascii_lowercase` and `is_ascii_whitespace`, which is what a parser of a file format asks. `is_digit` (`0`-`9`) and `is_hex_digit` are of ASCII, and so are the case folds `to_ascii_lowercase` and `to_ascii_uppercase`, which leave every other `char` as it is.

The other case of a letter may be more than one `char`, so a text is what has it: `to_uppercase` and `to_lowercase` give a new `String`.

```cryo
import std::fmt;

function main() -> i32 {
    fmt::println(f"{'é'.is_alpha()} {'é'.is_ascii_alpha()}");   // true false
    fmt::println(f"{"straße".to_uppercase()}");                // STRASSE
    fmt::println(f"{"ΟΔΟΣ".to_lowercase()}");                  // οδος
    return 0;
}
```

A `u8` is a byte and no letter of a language: its methods of these names answer for ASCII, and one of 0x80 or above answers false to each and folds to itself.

`string` is a NUL-terminated raw byte pointer matching the C ABI. Inside the standard library, length-typed UTF-8 is modelled by [`Str`](#19-the-standard-library) (borrowed) and [`String`](#19-the-standard-library) (owned). At the FFI boundary, `Str::new` reads a `string` from C, and `String::with_null` makes a NUL-terminated copy whose `as_c_string` hands it to C. A program asks its questions of a `string`'s text with the methods of `Str`, called straight on it: `text.contains("::")` is `Str::new(text).contains("::")`. `Str`'s text methods (`contains`, `starts_with`, `ends_with`, `find`, `find_last`, `split`, `split_nonempty`, `split_once`, `split_once_from_end`, `strip_prefix`, `strip_suffix`, `replace`, `equals_case_insensitive`, `common_prefix_length`) take the text they search for as a `Str` by value, so a literal argument is converted where it is passed and a `String` is read as its view (section 16.1.1). What such a call gives is what `Str`'s method gives, so `text.trim()` is a `Str`, and `Str`'s `find`, `find_last`, `find_byte` and `find_last_byte` answer an `Option`. The text methods a `string` has of its own, which come first, are `length` and `eq`, the door for a NUL-terminated string from C, which may be removed after 1.0 (a number is read with `Str.parse::<T>()`, a path taken apart with `Path`); `a + b` on two `string`s is a fresh concatenation, through the method that claims the language item `string_append` (the standard library's internal `append` on `string`), bound where the `+` is written and never by its name: a program's own `append` is not it, and one on `string` taking the same parameters is refused as a second definition of the standard library's (`E0308`, [section 12.1](#121-inherent-implementation)). A `string`, a `Str` and a `String` compare with `==` and `!=` against each other, by their bytes and in either order (`view == "abc"`, `"abc" == owned`; [section 10.6](#106-operator-overloading)).

### 2.2 Pointer Types

A pointer holds a memory address. Pointer types are written by suffixing the pointee with `*`, mirroring the C convention.

```cryo
import std::core::intrinsics::{ malloc, free };

function main() -> i32 {
    const x: int = 7;
    const p:  int*  = &x;          // pointer to int
    const pp: int** = &p;          // pointer to pointer
    const bytes: mut u8* = malloc(64);
    const v:  void* = bytes;       // type-erased
    free(bytes);
    return 0;
}
```

**A pointer is read-only unless it is written `mut`.** A `T*` points at a `T` that is only read through it; `mut T*` points at a `T` that is written through it, a distinct type with the same representation. `const T*` is the same type as `T*`, accepted for code that names the read-only form, and nothing writes `const` for style. A mark (`mut` or `const`) marks the pointee of the first `*` after it, so in a run of pointers it reaches only the innermost: `mut u8**` is a read-only pointer to writable pointers to `u8`. A writable level above another pointer groups that pointer in parentheses: `mut (u8*)*` points at writable pointers to read-only bytes, and `mut (mut u8*)*` - C's `char**` - at writable pointers to writable bytes; `const (u8*)*` groups the same way and is `u8**`. The parentheses group exactly one pointer type and are themselves pointed at; `mut (u8)*` and `const (u8)*` are refused (E0104), since a pointer to anything else is written without them (a borrow and a function type excepted, below), and `mut (u8*)` with no `*` after it is refused (E0100), since a mark says what a pointer points at and Cryo has no marked pointer value. A borrow is grouped the same way, because `&` takes every suffix to its right: `mut (&Foo)*` is a writable pointer to a `&Foo` and `(&Foo)*` a read-only one, while `&Foo*` is a borrow of a `Foo*`. A function type is grouped for the same reason, since a `*` after it belongs to its return type: `mut ((i32) -> void)*` is a writable pointer to a function pointer, C's `void (**)(int)`, while `(i32) -> void*` returns a `void*`. A mark is written in front of an array type as in front of a named one: `mut [u8]*` writes the array it points at, and `[i64]*` only reads it. Types are printed the same way in diagnostics - a read-only pointer bare, a writable one with `mut`, a pointer to a borrow with the borrow grouped (`(&Foo)*`) - and bindings generated from a C header write each level the header marks `const` read-only and every other level `mut` (`char**` is `mut (mut i8*)*`). The standard library's own C bindings mark `mut` every pointer the C function writes through - the buffer `read` and `fgets` fill, the record `stat` fills, the lock `pthread_mutex_lock` takes, every out-parameter - and leave read-only what C only reads, so a read-only pointer is refused where C would write through it.

A pointer converts to another pointer type without a cast only when the pointee is the same type (`mut T*` to `T*`, never back), or when either side is `void*`. A read-only level is made only at the outermost pointer: `mut (mut u8*)*` converts to `(mut u8*)*`, but not to `mut (u8*)*`, since through a `mut (u8*)*` a read-only pointer could be stored where the `mut (mut u8*)*` reads back a writable one. Below the outermost level every mark stays as written, in both directions, and only `as` converts across it. A pointer to any other type is written with `as`, including a pointee that converts to the wanted one: an `i32` converts to an `i64`, but an `i32*` addresses four bytes, so it is not an `i64*` (nor is an `i32**` an `i64**` or a `void**`). A value is never a pointer: a pointer parameter is passed an address, written `&x` for a value `x` of the pointee type itself, and a value written alone is refused - at a plain call, as an enum constructor's payload (`Option::Some(&x)` where an `Option<T*>` is expected), as a borrowed receiver's `this` (which reads as the value it refers to, so it is passed as `&this`) and as a match binding into a borrowed value. Nor is a pointer ever the value it points at: a parameter of the pointee's type is passed `*p`, which reads the value out and is judged as any read through a pointer is (a `Copy` pointee is copied, an owning one is refused as a move out of a pointer, `E0453`), and a pointer written alone is refused - at a call of every kind, as an enum constructor's payload and in a generic body whatever `T` becomes. The rule is the same wherever a value meets a declared type: an initializer, an assignment, a `return`, a struct field, and an argument of every kind of call - a method, a free or static function, a function reached by its path and a generic one (`E0214` at an argument, `E0200` elsewhere). It holds the same where a pointee is a type parameter: a generic body is checked once, against its own parameters, so a `T*` does not fill a `mut T*` field, variable or parameter there either. A borrow converts to a pointer to its referent: a `mut &T` to a `mut T*` or a `T*`, a `&T` to a `T*` only ([section 2.3](#23-references)).

Raw pointers are unchecked: the compiler does not know what a `T*` points at, whether that is still alive, or who else writes it. So making one is safe - `&x` where a `T*` is wanted, copying it, comparing it, `null` - and every operation that reads or writes through one, or makes one from an integer, is an unsafe operation, allowed only inside `unsafe` ([section 6.11](#611-unsafe-blocks)). For a pointer that is statically guaranteed non-null, see `core::pointer::NonNull<T>`. For owned heap allocations, prefer `Box<T>`. See [section 14](#14-pointers-and-memory).

### 2.3 References

References use `&`. They appear principally as method receivers (`&this` for shared access, `mut &this` for exclusive, mutating access) and as function parameter types.

```cryo
function read(value: &int) -> int { return *value; }        // shared reference to int
function bump(value: mut &int) -> void { *value += 1; }     // exclusive reference to int
function peek(value: const &int) -> int { return *value; }  // the same type as &int
```

`const &T` is `&T` and `const &this` is `&this`, written with the keyword that marks a read-only pointer.

The receiver shape on a method is part of its signature: a `&this` method may not modify the receiver; a `mut &this` method may. Callers see this distinction without reading the body.

**Read-only places.** A place reached through a read-only borrow - a `&T`, a `virtual &Trait`, or `this` in a `&this` method - or through a read-only pointer `T*` is not written: assigning it, giving it a compound assignment (`+=` and the rest), stepping it with `++` or `--` and calling a `mut &this` method on it are each refused (`E0250`). The last indirection on the way to a place decides, so `r.x = 1` with `r: &(mut Foo*)` writes through the writable pointer, and `r.scale(2)` with `r: &virtual mut &Shape` through the writable object, while `p.x = 1` with `p: Foo*` is refused. A `*` strips one level, so the place `*p` is decided by the outermost indirection of `p` alone: `*p = q` with `p: &(mut Foo*)` writes the borrowed pointer and is refused, and with `p: mut (&Foo)*` writes the borrow the pointer points at. Indexing a pointer is the same, since `p[i]` is `*(p + i)`: `p[0] = q` with `p: mut (u8*)*` writes the writable outer level, and with `p: (mut u8*)*` is refused. `*this` is as writable as the receiver, so a `&this` method does not replace the value it is called on. A `mut &this` method is not called on a `const` binding either. A binding a `match` makes follows the value it matched: a match on a writable value, a `mut &T`, a `mut T*` or `&x` of a writable `x` binds writable names, and a match on a `&T`, a `T*` or a `const` binding read-only ones; a `mut` written before the name does not change that. What a write to a binding reaches - the matched value or a copy of its own - is said in [section 7.2](#72-enum-destructuring).

**Write access is not made from read access.** `&x` takes its mutability from what is wanted of it and from `x`: where a value that writes is wanted - a `mut &T`, a `virtual mut &Trait`, or a `mut T*`, as a parameter, a declared type, a `return` or an assigned place - `&x` is a writable borrow, and is refused (`E0251`) when `x` is a read-only place (held by a `const` binding, or reached through a `&T`, a `virtual &Trait`, a `T*` or a `&this` receiver). So is a place given without the `&` to a `mut &T` parameter: `bump(x)` borrows `x` for writing. With nothing such wanted, `&x` is exactly as writable as `x`. So a writable borrow is written `&x` too, and `&mut x` is refused at the `mut` (`E0101`). A `&T` value converts to a `T*` and never to a `mut T*` or a `mut &T`: passing one where those are wanted is refused (`E0251`), and `as` is the one way to a writable pointer from it. `mut &T` converts to `&T`, and to `mut T*` and `T*`. `&a[i]` and `&*b` borrowed for writing go through `index_mutable` and `deref_mutable` ([section 10.6](#106-operator-overloading)).

**A reference is a view.** A reference names a value some other binding owns, so it may be kept only where the compiler can see it end before that owner does: a local, a parameter, a return value, or a field of another view. A *view type* is a reference (`&T`, `mut &T`, `&Slice<T>`), a closure that borrows ([section 2.5](#25-function-types)), an aggregate holding one, or a type that implements the marker trait `View` - which a type built on raw pointers whose values point into storage they do not own, such as `Str` and the collections' iterators, does by an empty implementation (`implement trait View for struct Str { }`, [section 15.5](#155-memory-safety)). A view is not kept by a type that is not one, a global, a `Box`, `Rc` or `Arc`, a `move` closure or another thread's body. A function that returns a view borrows from every reference argument it is given and from `this` when the receiver is `&this` or `mut &this`, so its result keeps all of them borrowed for as long as it is used; a view rooted in the function's own locals, by-value parameters or by-value receiver is never returned (`E0455`). How long a borrow lasts, and what it forbids, is [section 15.5](#155-memory-safety).

Reading the value a reference refers to is explicit in arithmetic and comparison: `*x == 7`, `*x % 2`. Writing `x == 7` or `x % 2` with `x: &int` is an error, never a comparison of the reference itself ([section 5.2](#52-comparison)). So is passing a reference where its referent's type is declared: `take(x)` for `function take(n: int)` is refused (`E0214`) at every kind of call - a function, a static or instance method, an enum variant's payload, and in a generic body whatever its type parameters become - with the fix `take(*x)`. A pointer is passed the same way: a `int*` where an `int` is declared, as `iterate_references()` yields one for each element, is refused at the same calls with the fix `take(*p)`. The fix is offered for a `Copy` target only: reading an owning value out through a reference or pointer makes a second owner of what its storage still releases (`E0453`), so such a value is cloned, or the parameter takes a reference. Member access reads through the reference: `h.tag` with `h: &Heap`.

**A slice is only borrowed.** A slice is held as `&Slice<T>`, which reads its elements, or `mut &Slice<T>`, which writes them; those are its only types. The slice item written as a value - a binding's, a field's, a parameter's or a return's type, a type argument (`Option<Slice<u8>>`), a pointer's pointee (`Slice<u8>*`) - is refused where it is written (`E0252`), and so is `*r` of a slice reference, which would read the slice out as a value. The standard library makes one with `Slice::from_raw(ptr, length)`, which gives a `&Slice<T>`, and `Slice::from_raw_mutable`, which gives a `mut &Slice<T>`, and a container hands its elements out as one ([below](#23-references)).

**A slice reference is two words.** A reference to the slice item, `&Slice<T>` or `mut &Slice<T>`, holds the slice's own two words - the address of its first element and its length - rather than the address of a slice, so no slice needs storage of its own to be referred to. It is 16 bytes (`sizeof(&Slice<i32>) == 16`), is passed and returned as a 16-byte aggregate is ([the ABI](abi.md)), and is stored that way in a field. Its elements are reached through the address it holds, so writing them through a `mut &Slice<T>` writes the storage the slice views. A `&this` or `mut &this` method of the slice is such a reference's method: its receiver is the two words, and `this` in its body addresses the copy of them it received. Holding no slice's address, a slice reference converts to no pointer and no pointer to it (`E0200`, `E0214` at an argument), `as` makes no pointer of it (`E0208`), and a slice becomes no trait object, which holds its value's address (`E0315`).

**A slice's elements are as writable as the slice is held.** The slice item declares its element pointer read-only, and reading it through a writable place gives a writable pointer: in the slice's own methods, `this`'s element pointer is a `mut T*` in a `mut &this` method and a `T*` in a `&this` one, and the same holds for a `mut &Slice<T>` against a `&Slice<T>`. A slice's two words carry no mark of their own, so how it is borrowed decides whether its elements are written, and a slice is made from a read-only pointer with no cast. A container hands out its element pointer the same way: `as_pointer(&this)` on a slice or an `Array<T>` gives a read-only `T*`, and `as_mutable_pointer(mut &this)`, called on one held writably, the `mut T*` its elements are written through.

**A container's reference converts to a slice reference.** A container that hands out its elements as a slice implements the standard library's `AsSlice<T>`, whose `as_slice(&this)` gives a `&Slice<T>`, and, when they may be written through it, `AsMutableSlice<T>`, whose `as_mutable_slice(mut &this)` gives a `mut &Slice<T>`. Where a `&Slice<T>` is wanted - an argument to a function or a method, a `return`, a declared binding's initializer, an assigned place, a field of a struct literal - a `&A` or `mut &A` of such a container is given as its `as_slice()`, and where a `mut &Slice<T>` is wanted a `mut &A` as its `as_mutable_slice()`; in a generic body a type parameter converts by a bound naming the trait. Read access never becomes write access: a `&A` where a `mut &Slice<T>` is wanted is refused (`E0251`), and `&x` there is the writable borrow of a writable `x`, as for any `mut &T`. A container's value, rather than a reference to it, does not convert, and neither does a container whose slice holds another element type (`E0214` at an argument). `Array<T>` implements both traits; `String.as_bytes()` gives a `&Slice<u8>` and no writable view, since writing its bytes could break its UTF-8.

**A fixed array's reference converts the same way.** The compiler answers for `[T; N]` where a container answers through its traits: where a `&Slice<T>` is wanted a `&[T; N]` or `mut &[T; N]` is given as the slice over its `N` elements, and where a `mut &Slice<T>` is wanted a `mut &[T; N]` as the slice that writes them, at the same places and with the same refusals - a `&[T; N]` for a `mut &Slice<T>` is `E0251`, and a fixed array's value, or one of another element type, does not convert (`E0214` at an argument). The slice holds the array's address and `N`, so a `[T; 0]` gives the empty slice and no element is read to make it; `for` over a fixed array iterates the same slice ([section 6.3](#63-for-loops)). In a generic body a `&[T; N]` converts to `&Slice<T>` for the body's own `T`. The slice methods are written on a fixed array as on a container and give the same slice: `values.as_slice()` on a `[T; N]`, a `&[T; N]` or a `mut &[T; N]` is the `&Slice<T>` over its elements, and `values.as_mutable_slice()` on a writable `[T; N]` or a `mut &[T; N]` the `mut &Slice<T>` that writes them (`E0251` on a `const` array or through a `&[T; N]`). The compiler answers both, so neither needs its trait in scope.

**How far `.` reads.** A field access or method call steps through every reference in front of the value and through one raw pointer: `r.x` reads the field with `r: &(&Foo)`, `r: &(Foo*)` or `p: (&Foo)*`. A second raw pointer anywhere in the chain is refused (`E0222`), since reading through it is a dereference the program should write: `p.x` with `p: Foo**` is written `(*p).x`. The rule counts the raw pointers before the value, so `xs.first().unwrap().x` on a `[Foo*]`, whose `first()` gives a `Foo**`, is refused the same way.

### 2.4 Array Types

Cryo has two array types: the **fixed array** `[T; N]`, which holds its `N` elements in place, and the **dynamic array** `[T]`, growable and heap-backed.  The dynamic array is the standard library's `Array<T>` with the default allocator: `[T]` is a spelling of that type, not a second one, so a `[T]` and an `Array<T>` are interchangeable everywhere.  An array with another allocator is written out, `Array<T, A>`; `[T]` never names one.

An array type is written in brackets: `[T]` is a dynamic array and `[T; N]` a fixed one of `N` elements.  The element between the brackets is a whole type, so `[&Node]` is an array of references, `&[Node*]` a reference to an array of pointers, `[(i32) -> i32]` an array of functions, and `[[u64; 2]; 3]` three rows of `[u64; 2]` - the length written nearest the element belongs to the inner array.  A `,` after the first type, `[T, U]`, is refused (E0104): a tuple is written `(T, U)`.

An array is never written after its element: a type followed by `[` is refused (E0104, "array types are written `[T]`: write `[i64]`"), and the diagnostic carries the bracketed spelling as a fix that an editor can apply.  The fix writes nested lengths outside-in, so `u64[2][3]` becomes `[[u64; 2]; 3]`, and drops parentheses the brackets make unnecessary, so `(&Node)[]` becomes `[&Node]`.  `new u8[n]` is not an array type but an allocation yielding a pointer ([section 14](#14-pointers-and-memory)), and keeps its spelling.

```cryo
import std::collections::array::{ Array };

function main() -> i32 {
    const buf: [int; 16] = [0; 16];      // fixed: 16 ints held in place
    mut   v:   [int] = [];               // dynamic: `Array<int>`, growable, heap-backed
    mut   w:   Array<int> = Array::new();  // the same type as `v`, written out
    v.push(buf[0]);
    w.push(1);
    return 0;
}
```

A fixed array given where a dynamic one of the same element is declared becomes one:

```cryo
function count(items: [i32]) -> i64 { return items.length(); }

function main() -> i32 {
    const fixed: [i32; 3] = [1, 2, 3];
    mut grows: [i32] = fixed;              // three elements, in memory of its own
    grows.push(4);
    return (count(fixed) + grows.length() - 7) as i32;
}
```

The elements are moved into memory the array allocates, or copied where they are `Copy`, so each such place costs an allocation: a function that only reads its elements takes `&[T]`, which costs none. It holds wherever a type is declared for a value ([section 16.1.1](#1611-implicit-converters) lists the places), and in generic code the call finds `T`. A method that takes the fixed array itself is chosen first. Nothing turns a dynamic array into a fixed one (`E0200`).

A dynamic array has `Array`'s methods, iterates with `for` as `Array` does, and is indexed through `Array`'s `Index` and `IndexMutable` implementations: a read `xs[i]` is `*(xs.index(i))` and a written one `*(xs.index_mutable(i))` ([section 10.6](#106-operator-overloading)), for an index of any integer type, in a generic body as anywhere else.  An index out of range panics, and the report names the `xs[i]` that wrote it (`![caller_location]`, [section 4.5](#45-intrinsic-functions)).

A fixed array `[T; N]` has `Eq`, `Ord` and `Hash` exactly when `T` does. The compiler answers for it: a call of the trait's method on the array - `a.equals(&b)`, `a.compare(&b)`, `a.hash(&hasher)` - is the call on the `&Slice<T>` over its elements, and each argument the method takes as `&This` is that argument's slice. A bound on the array is one on its elements, so in a generic body `where T: Eq` and `where [T; N]: Eq` say the same. The same holds in a generic body whose type argument is the array: `same<T: Eq>(a: &T, b: &T)` called with two `&[u8; 4]` compares their elements, and a struct holding a `[u8; 4]` field can name these traits in its `with` clause. Slices compare element by element, so two arrays are equal when every element is; they order lexicographically - the first unequal pair decides, and a slice that is a prefix of the other orders first; and they hash their length, then each element in order.

`Clone`, `Default`, `Display` and `Debug` are implemented for `[T; N]` by the library, each where `T` has it. A clone holds the clone of each element, a default the default of `T` in every place, and `f"{[1, 2, 3]}"` prints `[1, 2, 3]`, as a `[T]` or a slice does.

Diagnostics and the editor spell an array the way the annotation that declared it wrote it: one written `[i32]` shows as `[i32]`, one written `Array<i32>` as `Array<i32>`.  The spelling is for display only.  A type no annotation wrote, an inferred one, shows as `[T]` when its allocator is the default and as `Array<T, A>` otherwise.

An array literal written where an `Array<T>` with the default allocator is expected builds that array, in every form: `[a, b]`, `[]`, and `[value; n]` with `n` fixed or known only at run time.  The literal allocates the storage, so an `Array<T, A>` with another allocator is not initialised by one.  A literal passed for a `[T]` parameter whose `T` the call infers is the `Array` of its own element type, and its elements are what bind `T` (a `[]` has none, so it binds nothing): for `function generic_len<T>(xs: [T]) -> i64`, `generic_len([true, false])` calls `generic_len::<boolean>`.  An array literal whose elements are all numeric literals is as width-polymorphic as one numeric literal: when another argument or the expected type binds `T`, its elements are typed as that `T` instead of their defaults, so `count_eq([1, 2], wide)` with `count_eq<T>(xs: [T], y: T)` and `wide: i64` binds `T = i64` and passes an `[i64]`.  An element that cannot be that `T` (a float literal for an integer `T`, an integer out of its range) is refused as a single literal would be.  A `[]` standing where nothing says what it is an array of - `const a = [];`, `[[]]`, an argument whose parameter's `T` is still open - is refused (`E0307`).

An array's `length()` and `capacity()` are `i64`.  The fields behind them, and those behind every collection's `length()` and `capacity()`, are private to the collection's module (`E0353`), and the accessors are inline, so reading through one costs no call.

Every length, capacity, position and size in the standard library is an `i64`, whether a method returns it (`length()`, `find`, `index_of`, `Iterator::count`) or takes it (`get`, `insert`, `byte_substring`, `truncate`, `with_capacity`, `take`), so one integer type carries a position from where it is found to where it is used, with no cast.  A negative argument is never read as a huge unsigned one; what it means is fixed by the kind of method:

- a lookup that answers `Option` (`get`, `get_reference`, `byte_at`, `at`, `key_at`, `value_at`) answers `None`, as for any index past the end;
- a method that writes or cuts at a position (`set`, `insert`, `remove`, `swap_remove`, `split_off`, `byte_substring`, `subslice`) panics with "out of range";
- `truncate` and `resize` panic with "negative length";
- `chunks`, `windows` and `step_by` panic with "the size is below 1" or "the step is below 1";
- `reserve`, `reserve_exact` and `with_capacity` treat zero or less as nothing to do;
- `take(n)` with `n` negative yields nothing, and `skip(n)` skips nothing; `nth(n)` answers `None` and takes nothing.

The `N` in `[T; N]` is a **compile-time integer**: an integer literal, a named `const` (declared in this module or another, written bare or qualified, or a local `const` whose initializer is a compile-time integer, so `[0; n]` with `const n: i64 = 4;` is a `[T; 4]`), an enum variant, a cast between integer types, what a function gives while compiling (`#size()`, [section 3.1](#31-running-code-while-compiling)), a constant parameter standing alone (`const N: i64`, [section 11.9](#119-constant-parameters)), a macro's call whose value is one ([section 4.7](#47-macros)), or arithmetic, comparison, logical, and bitwise operators over those. The call of a function without the `#` runs only when the program does, so it is not one. The repeat expression `[value; N]` accepts exactly the same set and yields `[T; N]`, so a field and the initializer that fills it can share one name for their length; a count that is *not* a compile-time integer is legal there and yields a dynamic `[T]` sized at run time. A size that is neither is E0239. `value` is evaluated once and the same bits are stored in every slot, so its type must be a plain-copy type (one that satisfies `Copy`); an element that releases what it owns would be released once per slot, and is refused (E0453).

A compile-time integer is the value the running program computes: each operation is computed in its operands' types, wherever the value lands - an array size, a constant of a wider type, a static assertion. An operand has the type it has in the program: a constant its declared type (an unannotated one its initializer's, and one made only of literals `i32`, or `i64` or `u64` where `i32` does not hold its value), a cast its target type, a suffixed literal its suffix, `sizeof` and `alignof` `u64`. An operation is computed in the wider of its operands' types, a shift in its left operand's, so a complement flips the bits of its operand's width and a left shift drops the bits shifted past it: with `const N: u8 = 0xF0;`, `const W: u16 = ~N;` is `15`, `N << 4` is `0`, and `[T; ~N]` is a `[T; 15]`. An expression made only of unsuffixed literals has no type of its own: it is computed exactly, as a number from `i128::MIN` to `u128::MAX`, so `0xFFFF_FFFF_FFFF_FFFF >> 60` is `15` and `u128::MAX / 2 + 1` is `i128::MAX as u128 + 1`; beside a typed operand, or as a constant's initializer, it takes that type, a complement as its bit pattern ([section 1.4](#14-literals)). A step whose result leaves that range, and a division by zero, are not compile-time integers. An operation whose value its type does not hold overflows and is refused (E0465), an array size's included. A cast to an integer type wraps the value to that type as the running program does, so `-1 as u64` is `0xFFFF_FFFF_FFFF_FFFF`. An array's length is at most `i64::MAX`; a larger size is refused (E0010).

```cryo
const CAPACITY: i64 = 512;
type struct Grid { cells: [boolean; CAPACITY]; }
const cells: [boolean; CAPACITY] = [false; CAPACITY];
```

`sizeof`/`alignof` are **not** available in this position: an array's size is fixed before any layout is computed. `static_assert` runs after layouts exist and does accept them ([section 17.5](#175-compile-time-layout-assertions-static_assert)).

### 2.5 Function Types

Functions are first-class values. A function type names its parameter types and its return type.

```cryo
type struct Callbacks<T, U> {
    combine: (int, int) -> int;
    convert: (T) -> U;
    notify:  () -> void;
}
```

Function types appear most often as parameter types for higher-order combinators:

```cryo
function apply(f: (int) -> int, x: int) -> int {
    return f(x);
}
```

This is how `Option::map`, `Result::and_then`, and the iterator combinators take their callback.

A call through a function value - a parameter, a local, a global, or a value an expression computes, `pick()(x)` - supplies the arguments its type declares and is checked against them as a call of a function by its name is: too few or too many is refused (`E0216`, `E0215`), and so is an argument its parameter does not accept (`E0214`).

A function value can be a named function or a **lambda expression**:
`(params) -> Ret { body }`. Each parameter is written with its type, and so is
the return type of a body in braces. A lambda whose return type is
not `void` returns on every path through its body, as a function does; one
that can reach the end of its body is refused (`E0403`).

```cryo
function apply(f: (int) -> int, x: int) -> int { return f(x); }

function main() -> i32 {
    const inc: (int) -> int       = (n: int) -> int { return n + 1; };
    const add: (int, int) -> int  = (a: int, b: int) -> int { return a + b; };

    const first: int = apply(inc, 41);                                // 42 (named-as-value)
    const second: int = apply((n: int) -> int { return n * 2; }, 21);  // 42 (inline)
    return first - second + add(0, 0);
}
```

A body that is one value may be written `=> value`, without braces and `return`.
The return type may then be left out: it is the one wanted where the lambda
stands, and otherwise the type of the value.

```cryo
function main() -> i32 {
    const prices: [i64] = [3, 5, 8];
    const doubled: [i64] = prices.iter().map((price: i64) => price * 2).collect();
    const large: i64 = prices.iter().filter((price: &i64) => *price > 4).count();
    const exact: (i32) -> i64 = (n: i32) => n;             // an `i64`, as the type of `exact` says
    const half = (n: i64) -> i64 => n / 2;                 // the type written
    return (doubled[0] + large + exact(1) - half(18)) as i32;
}
```

The value goes on as far as an expression does, to the `,` or the `)` after it.
One that has no value, such as a call of a function that returns `void`, makes a
lambda that returns `void`. Where a function that returns `void` is wanted, a
lambda that gives any other value is refused, and its value is not dropped: such
a body is written in braces.

A lambda that references a binding from the enclosing scope **captures** it,
becoming a closure. How the closure holds what it captures is decided by
`move`:

- A value of a `Copy` type (i32, u64, bool, char, references, and any
  aggregate whose components are all Copy and which has no `Drop` impl - Copy
  is decided structurally, never declared) is **copied** into the closure
  where the closure is made, whichever form it is written in.
- A closure written without `move` **borrows** each captured value that is not
  `Copy`: it holds a reference to the variable, which stays usable after the
  closure is made and is still released by its own scope. Each call reads the
  variable as it is at that call.
- A `move` closure, `move (params) -> T { body }`, **takes ownership** of each
  captured value that is not `Copy`: the variable is moved into the closure
  where the closure is made - using it afterwards is E0452 - and the closure
  releases the value when the closure itself is released.

Inside the closure's body, a captured value that is not `Copy` **is** the
captured place: the variable a closure without `move` borrows, or the value a
`move` closure owns - never a copy of it in the body's own frame. So `&name`
in the body is the address of that place, and a closure written inside the
body that borrows `name` borrows the same place, however deeply the closures
nest. A `Copy` capture is the closure's own copy.

```cryo
import std::collections::string::{ String };

function main() -> i32 {
    const bias: i32 = 10;
    const add_bias = (x: i32) -> i32 { return x + bias; };  // copies `bias`
    add_bias(32);                                            // 42

    const name: String = String::from("cryo");
    const size = () -> i64 { return name.length() as i64; };        // borrows `name`
    size();                                                          // 4
    name.length();                                                   // `name` is still usable

    const owned = move () -> i64 { return name.length() as i64; };  // takes `name`
    name.length();          // error[E0452]: use of moved value `name`
    return 0;
}
```

A borrowing closure must not outlive what it borrows, so the places where it
could are refused, each with the fix that writes `move`:

| Refused                                                                                                  | Diagnostic |
| -------------------------------------------------------------------------------------------------------- | ---------- |
| Moving a borrowed variable while the closure can still run: until the end of the statement that makes the closure (for one made in an `if`'s or a loop's condition, the end of the condition), and while any binding in scope holds it | E0457 |
| Returning the closure, or a value holding it, from the function or closure that made it                  | E0457      |
| Giving it where `Send` or `Sync` is required: a borrowing closure is neither, except to a scoped thread's `spawn` ([section 15.4](#scoped-threads)) | E0306 |
| Holding it across an `await`                                                                             | E0455      |

```cryo
import std::collections::string::{ String };

function consume(text: String) -> void { }

function main() -> i32 {
    const name: String = String::from("cryo");
    const size = () -> i64 { return name.length() as i64; };
    consume(name);   // error[E0457]: cannot move `name` while a closure borrows it
    size();
    return 0;
}
```

A closure's body may not move a captured value out (**E0453**), nor a field
of one (`consume(holder.name)`): the closure keeps what it captures for every
call - a `move` closure until it is released, any other closure borrowed from
the value's owner - so a value moved out would be released again. Clone it
instead (`consume(name.clone())`).
A closure's captures cannot be assigned to (**E0218**), stepped with `++` or
borrowed for writing, `this` in a method among them: a call would write the
closure's own copy, or a value it only borrows. What a captured `mut &T` or
`mut T*` refers to is written through it (`*total = *total + 1`), as through any
copy of it.

The compiler synthesises an anonymous struct holding the captures - a
reference for each borrowed one, the value for each other - plus a
`__call__` method whose body is the lambda body; the closure value is the
struct instance and the call site dispatches directly through `__call__`.
Stack-allocated; no heap allocation. A closure that owns a captured value
that is not `Copy` implements `Drop` - an empty `drop`, after which the
captures are released as any aggregate's fields are - so a written `f.drop()`
releases what it captured exactly once, and so does leaving its scope; a
closure that owns no such value, a borrowing closure included, is itself Copy.

A closure can also be passed to a `(Args) -> Ret`-typed parameter; the
compiler specialises the receiver function per concrete closure type so
the body still issues a direct call, never an indirect one. Named
functions and non-capturing lambdas continue to bind to the same
parameter as bare function pointers, with no overhead change:

```cryo
function apply(f: (i32) -> i32, x: i32) -> i32 { return f(x); }
function tentimes(x: i32) -> i32 { return x * 10; }

function main() -> i32 {
    const bias: i32 = 10;
    const a: i32 = apply((x: i32) -> i32 { return x + bias; }, 32);  // 42 - capturing closure
    const b: i32 = apply((x: i32) -> i32 { return x * 2; }, 21);     // 42 - non-capturing lambda
    const c: i32 = apply(tentimes, 4);                               // 40 - named function pointer
    return a + b + c - 124;
}
```

**Naming a function as a value.** A named function used without a call is a
function value. When the name is overloaded ([section 4.6](#46-overloading)),
the expected function type picks the overload; with no expected type the use is
ambiguous (E0154), and the error's help shows the annotation that picks one.
An argument for a type parameter that a bound says is called, as
`f: F` is under `where F: (i32) -> i32`, is expected to be a function of that
signature. Where the bound leaves the result open, `where F: (i32) -> R`, what
`F` takes picks the overload, and what that one gives is `R`:

```cryo
function twice(x: i32) -> i32 { return x * 2; }
function twice(x: f64) -> f64 { return x * 2.0; }

const f: (i32) -> i32 = twice;    // the `twice(i32)` overload
const g = twice;                  // error[E0154]: `twice` is overloaded, and nothing here says which overload is meant
                                  // help: give the variable a function type to pick one: `const g: (i32) -> i32 = twice;`
```

A **generic** function used as a value infers its type arguments from its use,
as a call infers them from its arguments. The expected function type supplies
them, and the turbofish names them explicitly:

```cryo
function idf<T>(x: T) -> T { return x; }

const h: (i32) -> i32 = idf;         // idf::<i32>
const k = idf::<i64>;                // (i64) -> i64
const n: i32 = h(3);                 // 3
```

**A bare name in expression position is a value.** An identifier written alone in an expression is looked up among values only. A name that declares only a type is refused there - as a value (E0201) and as a callee (E0231) - so `Point(1, 2)` is an error and `Point { x: 1, y: 2 }` is the literal.

**Calling something that is not a function.** A call whose callee has a
non-function type is refused with E0213, whether the callee is a call's
result, a local or a field:

```cryo
type struct H { n: i32; }
function one() -> i32 { return 1; }

const x: i32 = 3;
const h: H = H { n: 1 };
const a: i32 = one()(3);   // error[E0213]: expected function, found `i32`
const b: i32 = x(3);       // error[E0213]: expected function, found `i32`
const c: i32 = h.n(4);     // error[E0213]: expected function, found `i32` (`n` is a field)
```

#### Callable bounds

A type parameter may be bounded by a function type, a **callable bound**:
`F: (T) -> U`, inline or in a `where` clause. A value of `F` is called with
those parameters and returns that type, and `F` may be given any type called
that way: a capturing closure, a non-capturing lambda, or a named function.
Each closure type is its own argument, so the copy of the callee made for it
calls the closure directly; every function pointer of the signature shares one
copy, which calls through the pointer.

```cryo
function apply<F>(f: F, x: i32) -> i32 where F: (i32) -> i32 { return f(x); }
function tentimes(x: i32) -> i32 { return x * 10; }

function main() -> i32 {
    const bias: i32 = 10;
    const a: i32 = apply((x: i32) -> i32 { return x + bias; }, 1);   // 11 - capturing closure
    const b: i32 = apply(tentimes, 4);                               // 40 - named function
    return a + b - 51;
}
```

The bound works in every callee shape - a free function in any module, a
method, a static method, a trait's default method - and the signature may name
the other parameters in scope, the owner's included. A parameter that appears
only in the signature is bound from the argument's own signature, so the type
argument is never written:

```cryo
type struct Cell<T> {
    value: T;
    map<U, F>(&this, f: F) -> U where F: (T) -> U, T: Copy { return f(this.value); }
}

function main() -> i32 {
    const bias: i32 = 10;
    const c: Cell<i32> = Cell::<i32> { value: 5 };
    const wide: i64 = c.map((x: i32) -> i64 { return (x + bias) as i64; });   // U = i64
    return (wide - 15) as i32;
}
```

A type that keeps a callable holds it through a callable-bounded parameter, and
a field of that type is called as a function-typed field is:

```cryo
import std::core::iter::{ Iterator };

type struct Mapped<I, F, O> where I: Iterator, F: (I::Item) -> O {
    inner: I;
    f: F;

    next_mapped(mut &this) -> Option<O> {
        match (this.inner.next()) {
            Option::Some(value) => { return Option::Some(this.f(value)); }
            Option::None        => { return Option::None; }
        }
    }
}
```

Outside the type's generic body the field holds the closure itself, and is
called through the field the same way, `h.f(x)`, when the type has no method
of that name; a method `f` is what `h.f(x)` calls.  Parentheses around the
access make it the field's value, so `(h.f)(x)` calls what the field holds -
a closure, a function, or a value of a callable-bound parameter - whatever
method shares its name.  A parenthesized member that names no field is
refused (**E0204** for a method, **E0213** for a field that cannot be called).

The argument must be called with exactly the bound's signature; one called
another way, or not called at all, is refused at the call (**E0306**, "the
callable bound `F: (i32) -> i32` is not satisfied"), and a type's callable
bound where the type is instantiated. A value of a type parameter is called
only through a callable bound on it: without one the call is **E0213**, and the
fix writes the bound from the call. A bound carries one signature, written
with its return type (**E0101** otherwise); it may stand beside traits
(`F: (i32) -> i32 + Copy`). A closure passed to a callable-bounded parameter is
passed by value, as any argument is: a closure that owns a capture moves into
the callee, which releases it once. A reference to such a value, `&F`, is
called as the value is (`compare(x, y)` with `compare: &F`), reading it rather
than consuming it. A lambda calls a callable it captures - a closure local, or a
parameter of a callable-bounded type - as the enclosing body would.

#### Where a capturing closure may be passed

A capturing closure is a value of its own type, so it goes wherever a value of
a type parameter goes: to a callable-bounded parameter, to a plain `T`
parameter, into a field or variant of a type parameter. A **function-typed**
parameter or slot is different: it holds a function pointer, which has no room
for the closure's captures. One function-typed parameter takes a capturing
closure - a non-generic free function's, when the function is declared in the
same module: that function is copied for each closure type passed to it, with
the parameter retyped to the closure. In the copy the parameter holds the
closure, so passing it on to another such function passes the closure, and
that function is copied for it in turn. The call's other arguments are
checked against the copy's parameters as any call's are against its
callee's: a value given for a trait object parameter becomes the object
there, and an argument of a type its parameter does not take is refused
(**E0214**), as is a closure whose parameters or result are not those the
function type writes. Everything else is refused at compile
time with **E0458** rather than compiled to a call through a pointer that is
not one:

| Where the capturing closure goes                         | Capturing closure           | Non-capturing lambda / named fn |
| -------------------------------------------------------- | --------------------------- | ------------------------------- |
| Callable-bounded or plain type parameter, any callee     | **yes**                     | yes                             |
| `(Args) -> Ret` parameter, non-generic free function of this module | **yes**          | yes                             |
| `(Args) -> Ret` parameter, any other callee (another module, generic, method, static, function value) | E0458 | yes |
| `extern "C"` callback parameter                          | never (no environment slot) | yes                             |

The refusal's help shows the callable-bounded form of the parameter. A slot of
function type cannot hold a capturing closure either: a variable, field, array
element or variant payload typed `(Args) -> Ret`, a place of that type assigned
to, and a function returning one are each refused where the capturing closure
meets them (**E0458**). A `Box<virtual (Args) -> Ret>` holds one and owns what it
captures ([section 10.7](#107-trait-objects)). A variable with no annotation takes the closure's own
type and holds it, which the variable's fix applies:

```cryo
function main() -> i32 {
    const bias: i32 = 40;
    const f = (x: i32) -> i32 { return x + bias; };              // ok: the closure's own type
    const g: (i32) -> i32 = (x: i32) -> i32 { return x + bias; }; // error[E0458]: a capturing closure cannot be held by a variable of function type `(i32) -> i32`
    return f(2) - 42;
}
```

The distinction is *capture*, not syntax. A lambda that captures nothing is an
ordinary function pointer and binds anywhere a function pointer does, including
every row above; a lambda that captures becomes an anonymous struct value.

A lambda written inside a generic body - a generic function, or a method of a
generic type - is generic over that body's type parameters, so its captures,
its parameters, its return type and its body may all mention them. Each copy
of the body has its own closure type, with the copy's arguments:

```cryo
type trait Valued { value(&this) -> i64; }

function apply<F>(f: F, x: i64) -> i64 where F: (i64) -> i64 { return f(x); }

function plus_value<T>(t: T) -> i64 where T: Valued {
    return apply(move (y: i64) -> i64 { return t.value() + y; }, 100);
}

function first<T>(t: T) -> T where T: Copy {
    const f = (x: T) -> T { return x; };
    return f(t);
}
```

What a copy may do with a captured `T` - copy it, move it - is decided in that
copy, by the type `T` is there.

The standard library's combinators take their callback through a callable
bound, so each takes a capturing closure, a non-capturing lambda or a named
function: `Option`'s `map`, `and_then`, `or_else`, `unwrap_or_else`,
`ok_or_else`, `filter`, `map_or`, `map_or_else`, `is_some_and`, `is_none_or`
and `inspect`, `Result`'s `map`, `map_err`, `and_then`, `or_else`,
`unwrap_or_else`, `map_or`, `map_or_else`, `is_ok_and`, `is_err_and`,
`inspect` and `inspect_err`, and `Iterator`'s `fold`, `for_each`, `any`, `all` and `find`,
and its adapters `map` and `filter`, which hold the callback until they are
iterated.
A combinator that infers a *new* type parameter from the callback's return
type - for example `Option::map<U, F>` - does so automatically: `U` is bound
from the callback's signature, and `F` is the callback's own type, so the type
arguments may be omitted:

```cryo
function tentimes(n: int) -> int { return n * 10; }

function main() -> i32 {
    const some: Option<int> = Option::Some(5);
    const out:  Option<int> = some.map((n: int) -> int { return n * 10; });  // U = int, inferred
    const out2: Option<int> = some.map(tentimes);                            // U = int, inferred

    const factor: int = 3;
    const out3: Option<int> = some.map((n: int) -> int { return n * factor; }); // a capturing closure
    return 0;
}
```

The explicit form writes every type argument, `_` for the callback's type
(`some.map::<int, _>(...)`), and is required only when a type parameter appears
*nowhere* the call can infer it from.

### 2.6 Tuple Types

A tuple groups a fixed number of values - of possibly different types - into one
compound value. Tuple types and tuple literals both use parentheses:

```cryo
type Pair   = (int, string);
type Triple = (int, int, int);

const p: (int, string) = (42, "answer");
const x: int    = p.0;     // positional element access: .0, .1, ...
const s: string = p.1;
const y: int    = p[0];    // `t[N]` indexing is equivalent to `t.N`
```

Because parentheses are also used for grouping, the unit type, and function
types, the forms are:

- `()` - the unit type / unit value, which also serves as the empty tuple (section 2.7).
- `(T)` / `(expr)` - **grouping**: just `T` / `expr`, *not* a 1-tuple.
- `(T,)` / `(x,)` - a **1-tuple**: the trailing comma distinguishes it from grouping.
- `(T, U)`, `(T, U, V)`, ... - 2-, 3-, ... element tuples.
- `(A, B) -> R` - a function type, not a tuple (the `->` disambiguates).

Element access is positional with an integer literal - `t.0`, `t.1`, ... (or the
equivalent `t[0]`, `t[1]`) - and the index is checked against the tuple's arity
at compile time. Chained access like `t.1.0` works (element 1, then element 0 of
that).

> **Note:** a leading `[` in a type starts an array type, `[T]` or `[T; N]`,
> so `[T, U]` is refused (E0104). Write `(T, U)`.

A tuple of up to 12 elements has `Eq`, `Ord`, `Hash`, `Clone`, `Default`,
`Display` and `Debug` where every element has them. The elements are compared in
order and the first that differs decides:

```cryo
import std::fmt;

function main() -> i32 {
    const version = (2, 0, "beta");
    if (version == (2, 0, "beta") && version < (2, 1, "alpha")) {
        fmt::println(f"{version}");      // (2, 0, beta)
        fmt::println(f"{version:?}");    // (2, 0, "beta")
    }
    return 0;
}
```

So a tuple can be the key of a `HashMap`, a list of tuples can be sorted, and a
type with a tuple field can derive these traits
([section 10.8](#108-derived-implementations-with-)). A comparison that one
element has no trait for is refused with that element named (`E0358`):
`(1.5, 2) < (2.5, 3)`, since a float has no `Ord`. Two tuples of different types are not compared (`E0229`). A
generic body that compares or copies a tuple of its own type parameters bounds
them, as it does for any other value: `where T: Eq` for `(T, i32)`. A trait of
your own is implemented for tuples as for any other type
([section 10.2](#102-implementing-a-trait)).

#### Tuple patterns

A `const`/`mut` declaration may take a tuple apart with a **tuple pattern**,
which names each element in order. Patterns nest, an element may be `_`, and the
type may be written after the pattern or left to the initializer, as a local's
may:

```cryo
function main() -> i32 {
    const (code, name) = (42, "answer");          // code: i32, name: string
    mut (count, (low, _)): (i64, (i32, i32)) = (3, (1, 9));
    const (only,) = (7,);                          // one element: trailing comma
    return code - 42 + low - 1 + only - 7;
}
```

The value is moved apart: each name owns its element as a local of its own, an
element a name gives away is not released again, and every other element is
released when its name goes out of scope. A `_` element is moved out too, into a
binding no name reaches, and released at the end of the scope with the others.
In a `mut` declaration every name is writable; in a `const` one, an element
written `mut name` is.

A name the scope never uses is warned about as an unused local is (`W0001`),
with `_` in its place as the fix; a name that begins with `_` is not.

A pattern is checked against the value's type. A value that is not a tuple is
refused (`E0361`, "cannot take apart `i32` with a tuple pattern: it is not a
tuple"), a pointer to a tuple among them: a pattern takes the elements apart by
value, so a loop over `iterate_references()` is refused, with help naming the
loops that hand out each tuple by value, `iterate()` (which moves it out) and
`.iter()` (which copies it). So is a pattern with fewer or more elements than the tuple
(`E0362`, "a tuple pattern of 2 elements cannot take apart `(i32, i32, i32)`,
which has 3"); for too few, the fix that discards the rest is suggested:

```
error[E0362]: a tuple pattern of 2 elements cannot take apart `(i32, i32, i32)`, which has 3
 suggestion [machine-applicable]: discard the remaining element with `_`
   |
 7 |     const (a, b, _) = triple;
   |               +++
```

An element is a name, `mut` and a name, `_`, or a tuple pattern; anything else
is refused where it is written (`E0113`), as are `()` and one element without a
trailing comma, `(a)`. A declaration takes every value apart, so a literal,
which can fail to match, is refused as an element with that reason. A name
bound twice in one pattern is `E0205`. The same patterns are a `for` loop's
binding ([section 6.3](#63-for-loops)), and a `match` arm's pattern or an
element of a variant's payload pattern, where they bind each element in place
and an element may also be a literal that tests it
([section 7.6](#76-tuple-patterns)).

### 2.7 The Unit Type

The unit type `()` represents "a value that carries no information." It is distinct from `void`:

- `void`: a function produces no value.
- `()`: a function produces a value, but the value has zero meaningful payload.

`()` appears in generic positions where a type parameter is required but no data is needed. The canonical example is `Result<(), Error>` for an operation that either succeeds (with nothing to return) or fails with an error.

The expression `()` is the one value of the unit type, and it has type `()`:

```cryo
function done() -> () { return (); }

const u: () = done();
const r: Result<(), i32> = Result::Ok(());
```

`()` is only the unit value.  It is not a null pointer: written where a pointer is expected (`const p: i32* = ();`, an assignment, an argument), it is a type mismatch.  The null pointer is `null`.

### 2.8 Type Aliases

A `type` alias introduces a new name for an existing type. Aliases are transparent: the alias and the original are interchangeable.

```cryo
type Byte           = u8;
type StringResult<T> = Result<T, string>;
type Callback        = (int) -> void;
```

A function's parameter and return types written as aliases are the types they name, as everywhere else: a parameter `cb: Callback` is called as a function, and a call returning `Byte` takes the operators of `u8`. So two overloads whose parameters differ only by an alias and its target, `pick(x: u8)` and `pick(x: Byte)`, have one signature, and the second is a redefinition (`E0206`).

A path through an alias names what the same path through its target names, type arguments included: with `type PI = Pl<i32>;`, `PI::plain(8)` is `Pl::<i32>::plain(8)`, and with `type Hue = Color;`, `Hue::Green` is `Color::Green`. An alias of an alias is followed. An alias with no parameters of its own fixes its target's arguments, so arguments written on it, `PI::<u8>::size()`, are too many and refused (`E0307`); a path with other arguments is written through the target, `Pl::<u8>::size()`. An alias of a type that has no members (`Callback`) names no path (`E0233`).

**An alias with type parameters** is written in a path with its own arguments, and the path is the one through the type they make: with `type Pairs<K> = Deque<(K, i64)>;`, `Pairs::<string>::new()` is `Deque::<(string, i64)>::new()`. This holds for a method called or taken as a value, a variant, a struct literal and a pattern.

```cryo
import std::collections::deque::{ Deque };

type struct Pair<A, B> { first: A; second: B; }

type Keyed<T>  = Pair<T, i64>;
type Pairs<K>  = Deque<(K, i64)>;
type Maybe<T>  = Option<T>;

function main() -> i32 {
    mut pairs = Pairs::<string>::new();
    mut more: Pairs<string> = Pairs::new();          // by the type expected
    const flag = Keyed { first: true, second: 3 };   // by the fields: a `Pair<boolean, i64>`
    const some = Maybe::Some(4);                     // by what it holds
    pairs.push_back(("one", 1));
    more.push_back(("two", 2));
    return pairs.length() as i32 + more.length() as i32 + flag.second as i32 + some.unwrap() - 9;
}
```

Its arguments may be left out, or one of them written `_`, where a path through the target could leave out its own ([section 4.2](#42-generic-functions)): they are found from the arguments, the fields or the type expected, beside what the alias itself says. So the numbers of `flag` above are an `i64`, and `const s: Deque<i32> = Pairs::new();` is a type mismatch (`E0200`). A parameter with a default that nothing else says is its default. What nothing says is refused with the alias's own parameters named (`E0307`), and so are too many or too few arguments.

### 2.9 Casting with `as`

Cryo never inserts a conversion that can change a value, and never an implicit pointer conversion. A number converts implicitly - at an initializer, an assignment, a compound assignment, an argument, a return, a struct literal's field, an array or tuple literal's element (to the element type the literal is expected to have: `[x, x]` with `x: f32` written where a `[f64; 2]` is expected), a two-branch expression's arm and a `match` expression's arm - only to a type that holds every value of its own:

- an integer to a wider integer of the same signedness, or an unsigned integer to a wider signed one (`u32` to `i64`);
- `usize` and `isize`, which are as wide as a pointer - 32 or 64 bits by target - only where the conversion keeps every value on every target: into `usize` from an unsigned type of at most 32 bits, into `isize` from a signed type of at most 32 bits or an unsigned one of at most 16; out of `usize` into an unsigned type of at least 64 bits or a signed one wider than 64, out of `isize` into a signed type of at least 64. A `u64` is not a `usize`, nor an `isize` an `i64`;
- an integer to a float that holds it exactly: an integer of at most 16 bits to `f32`, of at most 32 bits to `f64`;
- `f32` to `f64`.

The conversion keeps the value: an unsigned integer widens as unsigned and a signed one as signed, whatever the target's sign, so a `u32` holding 4294967295 is 4294967295 in an `i64`. Any other conversion - a narrowing, a change of sign at one width, an integer a float would round - is refused: `E0214` at an argument, `E0200` at an initializer, an assignment, a compound assignment and every other typed place. The diagnostic says to convert with `as` as help, and never writes the `as` in: whether a value that may change is what is meant is the writer's decision. An integer literal, or an expression made only of literals, is not converted but typed: it takes the type wanted where it stands when that type holds its value - a float when the float holds it exactly, so `x + 2` with `x: f32` adds the `f32` 2.0.

Two numeric operands of different types compute in the one that holds every value of the other, by the same rule: `a + b` with `a: i32` and `b: i8` is an `i32`. Where neither does - `i32` and `u32`, `i64` and `f64` - the operation is refused (`E0229`) and one side is converted with `as`. Two integers compare by their true values whatever their types, so any pair of integers compares: `-1 < n` holds for every unsigned `n`. `a += b` stores `a + b` back into `a`, so it is refused where that sum's type is not one `a` holds (`E0200`). Type-argument inference never widens: a type parameter is bound to the argument's own type. A shift's result is the shifted value's type ([section 1.4](#14-literals)).

To convert in any other way, use the `as` keyword. The compiler does not insert range checks for narrowing casts; this is a deliberate choice that keeps the conversion's cost visible.

```cryo
function main() -> i32 {
    const a: i64 = 42;
    const b: i32 = a as i32;          // narrowing: programmer's responsibility
    const text: string = "cryo";
    const p: u8* = text as u8*;       // pointer reinterpretation
    return b - 42;
}
```

A `*` after a cast's type is the type's pointer suffix when the token after it cannot begin an operand: `text as u8* + 2` is `(text as u8*) + 2`, and `text as u8* == q` compares two pointers. Before a token that can begin one it multiplies: `x as u64 * 8` and `x as i64 * -2` are products.

A cast to a struct, tuple or array **value** is a cast from a value of that same type, and nothing else: `p as Point` with `p` a pointer, or one aggregate cast to another, is refused (`E0208`); `*p` reads the value a pointer points at.

A struct, tuple or array value is not cast **to** a pointer or a scalar either (`E0208`), an instance of a generic struct such as a `String` included: `v as void*` is refused, and the value's address is written `&v` (and converted as `&v as void*`). Inside a method taking `&this`, `this` is that address already, so `this as void*` is allowed, and wherever a reference to the owner is declared - a parameter, a binding, a struct field, a return - `this` is that reference: `View { holder: this }` and `return this;` from a method returning `&Holder`.

### 2.10 Optional Types (`T?`)

`T?` is shorthand for `Option<T>`. It is pure sugar - the parser rewrites `T?`
to `Option<T>`, so the two are the *same* type. A `T?` value carries all of
`Option`'s methods (`is_some`, `is_none`, `unwrap_or`, `map`, ...) and is freely
assignable to and from `Option<T>`. The suffix works in every type position:
variable, parameter, return type, struct field, and generic argument.

```cryo
const slot: int? = Option::Some(7);   // int?  is  Option<int>
const back: Option<int> = slot;       // interchangeable both ways

function first(xs: [int]) -> int? {   // optional return
    if (xs.length() == 0) { return Option::None; }
    return Option::Some(xs[0]);
}

type struct Config {
    port: u16?;                       // optional field
}
```

`T?` nests like any other type argument: `Option<int?>` is
`Option<Option<int>>`.

---

### 2.11 Opaque Types (`implement Trait`)

`implement Trait` in a return type or a variable annotation is an *opaque
type*: it stands for one specific concrete type without naming it. The
compiler infers the real type and uses it everywhere; you simply do not have
to write it.

```cryo
import std::core::iter::{ Iterator };

type struct Countdown { left: i32; }

implement trait Iterator<i32> for struct Countdown {
    next(mut &this) -> Option<i32> {
        if (this.left == 0) { return Option::None; }
        this.left = this.left - 1;
        return Option::Some(this.left);
    }
}

type struct Timer {
    start: i32;

    // The concrete iterator (`Countdown`) never appears in the signature.
    ticks(&this) -> implement Iterator<i32> {
        return Countdown { left: this.start };
    }
}

function main() -> i32 {
    const timer: Timer = Timer { start: 3 };
    // A caller binds the result without naming the concrete type either.
    mut it: implement Iterator<i32> = timer.ticks();
    const n: i64 = it.count();          // trait methods are available
    return (n - 3) as i32;
}
```

Because Cryo monomorphises, this is a purely static, zero-cost construct: an
`implement Iterator<i32>` value *is* the underlying concrete type (here
`SliceIterator<i32>`), method calls dispatch statically, and there is no heap
allocation, vtable, or runtime indirection. It corresponds to "return some
single type that implements this trait", **not** to a dynamically-dispatched
trait object. (`implement` is the same keyword used for implement blocks; in
*type position* it introduces an opaque type, while at the *start of a
declaration* it introduces an implement block - the two never overlap.)

**Where it is allowed.** Two positions:

- **Return type** - the concrete type is inferred from the body's first
  `return` expression. That expression must currently be a *struct literal*
  (e.g. `return SliceIterator::<T> { ... }`), which is how every standard-library
  iterator is written.  A generic struct's literal may leave its type
  arguments out (`return Gen { f: move () -> i64 { ... } };`) in a free
  function, generic or not, and in a method, written in its type or in an
  `implement struct` block for it: the type is then the instance the
  literal's field values give it, decided when the function's body is
  checked, which happens before any other body of its module; a use of the
  function before that, in its own body included, is refused, and writing
  the literal's type arguments lets it stand.  A generic
  function's is decided in its own parameters (`Holder<T>` for `return
  Holder { value: value };` with `value: T`), a method's in its own and its
  type's (`Hold<T>` for `return Hold { v: this.tag };` in `Maker<T>`), and
  each call returns its arguments' instance - the receiver's and its own.
  This is the only way to return a value holding a closure, whose type has
  no spelling.  A trait's default method still writes the literal's type
  arguments; its own parameters among them (`return Doubled::<This, F> {
  ... };`) take each call's.
- **Variable binding** - `mut it: implement Iterator<i32> = expr;`. The type
  is taken from the initialiser, which is then checked to actually implement
  the named trait; a mismatch is `E0200`:

  ```cryo
  import std::core::iter::{ Iterator };

  function main() -> i32 {
      const some_non_iterator: i32 = 4;
      mut it: implement Iterator<i32> = some_non_iterator;  // error[E0200]
      return 0;
  }
  ```

  When the initialiser is a **concrete static constructor**
  (`mut it: implement Iterator<i32> = Range::<i32>::new(0, 10);`), you can
  re-adapt the local directly - `it.take(3)` specialises the adapter against
  the recovered concrete receiver. The binding's *visible* type is still the
  opaque trait; the compiler recovers the concrete initialiser type for
  combinator specialisation.

  This recovery only applies when the initialiser names its concrete type.
  When the producer itself returns an opaque iterator
  (`mut it: implement Iterator<i32> = arr.iter();`, where `iter` returns
  `implement Iterator<...>`), the concrete cursor is hidden behind that opaque
  return, so the local has no concrete receiver to specialise against - chain
  the combinator on the producing expression instead
  (`arr.iter().take(2).count()`).  The standard library's adapters are
  themselves returned as `implement Iterator<...>`, so a named local holding
  one is typed by the trait (`mut z: implement Iterator<(i32, i32)> =
  a.zip(b);`) and driven with `next`, `for` or a consuming method.

Anywhere else nothing says which type is meant, so `implement Trait` is
refused (`E0313`): as the type of a parameter, a field, what an enum's variant
holds or an alias, and inside another type (`Option<implement Trait>`).

To accept *any* iterator as a **parameter**, use a generic with a trait bound
instead - that is the tool for the input side, and a type that holds one takes
a type parameter in the same way:

```cryo
import std::core::iter::{ Iterator };

function sum<I>(mut it: I) -> i32 where I: Iterator<i32> {
    mut total: i32 = 0;
    for (x in it) { total = total + x; }
    return total;
}
```

**Multiple bounds** combine with `+`: `implement Iterator<i32> + Clone`.

**One concrete type per site.** An opaque return names a single underlying
type - every `return` in the body must produce the same one. Two iterators of
different concrete types cannot be returned from one `implement Trait`
function; choosing among types at run time is what a trait object does
([section 10.7](#107-trait-objects)).

The trait argument carries the trait's associated item: `Iterator<i32>` is
sugar for `Iterator<Item = i32>`, so a binding annotated `implement
Iterator<i32>` is verified both to implement `Iterator` *and* to have an
actual `Item` of `i32`. A genuine element-type mismatch (e.g. binding an
iterator of `String` to `implement Iterator<i32>`) is rejected as `E0200`.
The cross-check is category-level: it flags a structurally distinct item
(one user struct vs another, struct vs primitive) but stays silent when the
declared and actual items are implicitly inter-convertible (`i32` vs `i64`)
or differ only in representation (`String` vs `String<GlobalAllocator>`).

---

## 3. Variables and Constants

Every variable declaration in Cryo has three parts: a mutability qualifier (`const` or `mut`), a name with an **optional** type annotation, and an optional initialiser. When the annotation is omitted, the binding's type is inferred from its initialiser.

```cryo
function main() -> i32 {
    const name: string = "Cryo";   // immutable binding
    mut counter: int   = 0;        // mutable binding
    counter = counter + 1;         // reassignment requires `mut`

    const greeting = "hello";      // inferred: string
    mut total      = 3 + 4;        // inferred: i32
    const arr: [i32] = [1, 2, 3];
    mut it         = arr.iter();   // inferred: the concrete iterator type
    return counter - 1;
}
```

**Immutable by default.** A `const` binding cannot be reassigned after initialisation. Mutability is opt-in via `mut`, which makes mutation visible at the declaration site.

```cryo
function main() -> i32 {
    mut y: int;                     // declared without an initialiser; assigned later
    y = 3;
    return y - 3;
}
```

**A value before every use.** A local declared without an initialiser holds nothing until it is given a value: by an assignment to the whole local, or by an assignment to each of its fields - each slot, for a fixed-size array - outside any branch or loop. Storing to a member is not a use. Until every path to a use has given it one, the use is refused (`E0219`) - reading it, calling a method on it, and borrowing it with `&` alike, since a reference always names a value and a store through one releases what it displaces. The one exception is `&x` taken where a raw pointer (`T*`) is wanted: a pointer may address storage that holds nothing yet, which is how a function is handed a place to fill, and the local is taken to hold a value from there on. The rule holds for a local of every type - a number, a `Copy` struct, a reference and a pointer as much as an owning value - since reading storage that was never written reads whatever the stack held, and a reference or pointer read that way points anywhere. A buffer that is filled slot by slot at run-time positions is not followed slot by slot: give it a value where it is declared (`mut digits: [u8; 20] = [0; 20];`).

```cryo
type struct Buffer {
    size: i64;

    static new() -> Buffer { return Buffer { size: 0 }; }
}

function show(count: i64) -> void { }
function inspect(buffer: &Buffer) -> void { }
function fill_into(place: mut Buffer*) -> void { unsafe { *place = Buffer::new(); } }

function run(ready: boolean) -> void {
    mut count: i64;
    if (ready) { count = 1; }
    show(count);                    // error[E0219]: not given a value when `ready` is false

    mut owned: Buffer;
    if (ready) { owned = Buffer::new(); }
    inspect(&owned);                // error[E0219]: not given a value when `ready` is false

    mut filled: Buffer;
    fill_into(&filled);             // fill_into(place: mut Buffer*): allowed
    inspect(&filled);
}
```

**One name per scope; `_` is no name.** Declaring a local whose name the same block already declares is a redeclaration (`E0205`); a nested block may shadow it. A local named `_` declares no name: it holds its value to the end of its block and is released there like any other local, but no expression can read it (`E0201`), so a block may declare any number of them. A local's name is in scope after its declaration, so its own initializer does not read it: with an outer `a`, `const a: i32 = a + 1;` in a nested block reads the outer one, and with none the name is not found (`E0201`).

```cryo
import std::collections::string::{ String };

function open_log() -> String { return String::from("log"); }
function open_lock() -> String { return String::from("lock"); }

function main() -> i32 {
    const _ = open_log();           // kept until the block ends
    const _ = open_lock();          // a second `_` in the same block
    return 0;
}
```

**Globals.** Module-level `const` declares an immutable global; module-level `mut` declares mutable global state. Use the latter sparingly. A `const` global is written by nothing: assigning it or a part of it is refused (`E0218`), and so is borrowing it for writing (`E0251`) and calling a `mut &this` method on it (`E0250`). A global with no written type is of its initializer's type, wherever in the program what the initializer reads is declared; one whose initializer says no type alone (`[]`, `Option::None`), or reads the global itself, is refused (`E0307`), whatever reads the global. An initializer that is a constant expression is folded into the program: a number, a `null` or string literal, a function's name (its address), an array literal of those, and a struct literal writing every field with one of those; array and struct literals nest in each other. Any other - a call, another global's value - is computed once, before `main` runs, a module's globals after those of the modules it imports, in the order they are declared. The standard library's are computed before any of the program's, its modules in one order whichever of them a program reaches: the order of the standard library's own build. A folded integer constant's value is its initializer's wrapped to the declared type, the value the program reads at run time: with `const B: u8 = 100;`, `const A: u8 = B + 200;` is 44 wherever it is used - an array size, a `static_assert`, another constant's initializer - never 300. Read as a value, an integer of any width, boolean, `char` or float constant whose initializer folds is compiled as that value itself rather than as a read of its global; the global remains, and `&NAME` is its address. A `![thread_local]` global gets its folded initializer in every thread's copy, so its initializer must fold: one that would be computed would reach the main thread's copy only, and is refused (`E0646`). A freestanding program ([section 26.7](#267-freestanding-programs)) runs nothing before `main`, so there every global's initializer must fold (`E0648`); one for a system that a target file brings ([section 23.9](#239-target-files)) computes them as any other does. Both are refused by analysis, so `cryo check`, `cryo interpret` and the editor report them as a build does.

```cryo
function twice(value: i32) -> i32 { return value * 2; }

const VERSION:    string = "1.0.0";
mut   g_counter:  u64    = 0;
const LIMIT:      i32    = twice(3);   // 6, computed before `main`

function main() -> i32 {
    return LIMIT - 6;
}
```

> **Local type inference.** The type annotation may be omitted when an initialiser is present; the binding adopts the initialiser's *concrete* type (`const x = 10;` infers `i32`, `mut p = Point { ... };` infers `Point`). Because the inferred type is the concrete one the initialiser produces - not an erased `implement Trait` - methods on it stay callable, so `mut it = arr.iter(); it.take(3)...` works without naming the iterator type. Inference is purely local: it reads only the initialiser of the same statement, never later uses. A binding with no initialiser therefore still needs an annotation (`mut y: int;`), and an initialiser that yields no value (`void`) cannot be inferred (both are `E0104`). An inferred binding has no declared type, so no implicit conversion applies to its initialiser ([section 16.1.1](#1611-implicit-converters)), and there is no flow- or program-level inference.

---

**Code that runs or is chosen while compiling.** The rest of this section, [macros](#47-macros) and [attributes that a program declares](#164-attributes-a-program-declares) belong together. This is what each piece is for:

| Written | What it does | Described in |
|---|---|---|
| `#f(x)` | calls the function `f` while the program is compiled, and stands for what it gave | [3.1](#31-running-code-while-compiling) |
| `#execute { ... }` | runs a block of code while the program is compiled, and stands for what the block returned | [3.1](#31-running-code-while-compiling) |
| `#const n = ...;` | names a value that is worked out while compiling | [3.2](#32-choosing-code) |
| `#if (...) { ... } #else { ... }` | keeps one of two pieces of code | [3.2](#32-choosing-code) |
| `#error("...")`, `#warning("...")` | reports something about the program while it is compiled | [3.2](#32-choosing-code) |
| `fields_of(T)`, `#type T` | ask what the program declares | [3.3](#33-looking-at-the-program) |
| `functions_with(![name])`, `types_with(![name])`, `constants_with(![name])` | find everything in the program that an attribute is written on | [16.8](#168-finding-everything-with-an-attribute) |
| `#expression ...`, `#block { ... }` | a piece of code as a value, which a function may build and give back | [3.3](#33-looking-at-the-program) |
| `#expression::parse(text)`, `#block::parse(text)` | reads a piece of code from a text | [3.3](#33-looking-at-the-program) |
| `$name`, `($name + "_x")` | puts a piece of code, a type or a name into the code around it | [3.3](#33-looking-at-the-program), [3.4](#34-repeating-code) |
| `#for (item in items) { ... }` | writes its code once for each item | [3.4](#34-repeating-code) |
| `macro name(...) { ... }`, `name!(...)` | declares a macro, and calls it: it writes code where it is called | [4.7](#47-macros) |
| `macro ![name];`, `![name]` | declares an attribute, and writes it on a declaration | [16.4](#164-attributes-a-program-declares) |
| `macro ![name] on target: #struct { ... }` | declares an attribute that adds code beside what it is written on | [16.5](#165-attributes-that-add-code) |
| `#replace target { }`, `#original()` | gives the function an attribute is on another body, and calls it as it was | [16.6](#166-attributes-that-replace-a-body) |
| `#replace target { }` on a type | gives the struct or the union an attribute is on other fields, or the enum other variants | [16.7](#167-attributes-that-replace-fields-or-variants) |

What begins with `#` happens while the program is compiled, and `$` puts something into the code that is written there. The examples use functions, types, generics and traits, which have sections of their own further on, and some use a macro. If these are new to you, read [section 4](#4-functions), [section 8](#8-structs) and [section 10](#10-traits) first, and [section 4.7](#47-macros) before [section 3.3](#33-looking-at-the-program). A program needs none of this until it repeats itself in a way that a function cannot take away.

### 3.1 Running Code While Compiling

`#f(x)` calls `f` while the program is compiled, and stands for what the call gave. The function is an ordinary one: nothing marks it, and the running program may call it too.

```cryo
function squares() -> [i32; 5] {
    mut made: [i32; 5] = [0; 5];
    for (mut i: i64 = 0; i < 5; i++) { made[i] = (i * i) as i32; }
    return made;
}

const SQUARES: [i32; 5] = #squares();   // lies in the program: nothing is computed at start
const LARGEST: i32 = SQUARES[4];

function main() -> i32 {
    const room: [u8; #size_for(3)] = [0; #size_for(3)];
    return room[0] as i32 + LARGEST - 16;
}

function size_for(items: i64) -> i64 { return items * 16; }
```

**Where it stands.** Wherever a value does: in a body, as the initializer of a global, of a type's constant or of a field's default, in a `static_assert`, as the value of an enum's variant, and, giving an integer, as the length or the repeat count of an array. A constant made of one is a constant like any other: a pattern may name it and an array may be sized by it, wherever the constant is declared. In the body of a generic function code runs for each set of types the function is used with ([section 3.2](#32-choosing-code)).

**Code written where it runs.** `#execute { ... }` runs a block while the program is compiled, with no function to write for it:

```cryo
import std::fmt;

#execute { fmt::println("building the game"); }     // printed by the build

const SQUARES: [i32; 5] = #execute {
    mut made: [i32; 5] = [0; 5];
    for (mut i: i64 = 0; i < 5; i++) { made[i] = (i * i) as i32; }
    return made;
};

function main() -> i32 {
    #execute { fmt::println("Hello comp time!"); }  // printed by the build too
    fmt::println("Hello runtime!");                 // printed by the program
    return SQUARES[4] - 16;
}
```

It stands where `#f()` does and keeps the rules of this section, as if the block were the body of a function called there. `return` leaves the block, not the function around it, and gives the block its value. The type wanted where the block stands is that of each value returned, so `const N: i64 = #execute { ... };` may return an `i32` on one path and an `i64` on another. Where no type is wanted, or the first value does not become one of it, the first value returned says the type, and the others are of the same (`E0200`). Each path returns one where any does (`E0403`), and a block that returns none gives none. A last line without `;` is no value here (`E0100`). A `?` leaves the block as well, and needs to be told the type: by what is wanted where the block stands, or by a value returned before it (`E0235`). `break` and `continue` reach no loop around the block (`E0400`, `E0401`), `await` waits for nothing in it (`E0600`), and it reads the locals around it that an argument of `#f()` may read (`E0650`).

As a statement, and among the declarations of a file or the members of a type, its `}` is its end and no `;` follows (`E0102`). Among declarations it only runs where it returns nothing, and declares what is in the code it returns, `#execute { return #block { ... }; }` ([section 3.3](#33-looking-at-the-program)); any other value is refused there (`E0111`). The same goes for a call: `#hello();` of a function that returns nothing stands outside functions as it does in one, and only runs. A `#` in the block runs before the block does. What the block prints is printed whenever the program is compiled, and not by a `cryo build` that finds it up to date. Followed by anything but `{`, `execute` is a name like any other, and `#execute()` calls a function of the program.

**In what a declaration is made of.** The length of an array in a field, in what a function takes or returns or in the type of a global, and the value of a variant, are part of a declaration, and so is a type that code gives there ([section 3.3](#33-looking-at-the-program)):

```cryo
type struct Header { kind: u32; length: u32; }

function room_for(items: i64) -> i64 { return items * sizeof(Header) as i64; }

type struct Table {
    headers: [u8; #room_for(4)];
    used:    i32;
}

function main() -> i32 { return sizeof(Table) as i32 - 36; }
```

Such code runs before the declaration is there, once all that it uses is: `Header` and `room_for` come before `Table`, in whichever order and whichever files they are written. Code that uses the declaration it is part of, directly or through another, can never run and is refused (`E0120`). In the members of a generic type it may ask about the type's own parameters, and runs for each type that is given ([section 3.2](#32-choosing-code)). What a generic function takes and gives, what a generic alias stands for and what the methods of a trait take and give may depend on type parameters too ([section 3.3](#33-looking-at-the-program)).

**What it is given.** The arguments are part of what runs: `#f(g(2))` calls `g` while compiling too. They may read literals, globals, what `#const` names, and each `const` local and parameter of a macro whose value is a constant; any other local is known only when the program runs, and reading it is refused (`E0650`), with a note at its declaration.

**What it gives.** A value of any type made of numbers, addresses and values that own nothing, by whatever path the function computed it: a pointer, a slice or a string in it leads to a copy of what it led to, which lies in the program and lasts as long as it does. A borrow that only reads it, `&#table()`, is of the value that lies in the program, and may be returned; a writable one, where a `mut &T` is taken, is of a copy of its own. One that leads to something that does not outlive the call is no constant (`E0651`), and one that owns something is where its type allows it, as text and arrays do.

**What is changed where it lies.** An `Atomic` is changed through a shared borrow, so a constant with one in it - itself, or in a field, an element or a variant - is not shared by those who read it. Given to a global as its whole initializer it is that global, which lies in memory that may be written whether it is `const` or `mut`: `const NEXT: Atomic<u64> = #Atomic::<u64>::new(1);` needs nothing to run before `main`. Anywhere else each use is a value of its own, a borrow's too, which ends with its block. What an address in a constant leads to is never written, so an atomic there is refused (`E0651`): it is given a global of its own, and the address leads to that.

**What owns something.** A constant is never released, so a type with a destructor says whether its values may be constants by implementing `Constant` (`std::core::constant`). In the standard library these do: `String`, `Array`, `Box`, `Deque`, `BinaryHeap`, `BTreeMap`, `BTreeSet`, `HashMap`, `HashSet` and `PathBuf`, `Rc`, `Arc` and their `Weak`, a parsed `Value` or `Object` of `std::encoding` with the errors of its parsers, `Headers` and `WeightedIndex`. A type that is released only through its fields is one where each of them is. Anything else is refused (`E0651`), naming the part and its type. Given to a `const` global as its whole initializer, the value is the one that lies in the program, and it stays there: like any `const` global that owns something it is borrowed, and never moved out (`E0453`, [section 15.3](#153-move-checking)). Everywhere else - a local, an argument, a field's default, a part of a larger initializer, a `mut` global - each use is a copy, made with `clone()` when it is reached, which may be changed and is released like any other; its type has to implement `Clone` (`E0651`), a tuple or an array of a fixed length copying as its parts do. A use that only borrows it to read, as a `&this` method, `[]`, a borrow written `&` and an interpolation do, reads the one in the program and copies nothing.

```cryo
import std::collections::string::{ String };
import std::fmt;

function planets() -> [String] {
    mut found: [String] = [];
    for (mut i: i32 = 1; i <= 3; i++) { found.push(f"planet {i}"); }
    return found;
}

const PLANETS: [String] = #planets();   // lies in the program, its texts too: nothing is allocated

function main() -> i32 {
    mut mine: [String] = #planets();    // a copy, made here
    mine.push(f"planet {9}");
    fmt::println(f"{PLANETS.length()} {mine.length()} {PLANETS[2]}");
    return 0;
}
```

A constant `HashMap` or `HashSet` hashes under a key that is chosen while compiling, the same in each build of the same program. Anyone can read that key in the program, which does no harm in a map that takes no more entries; a copy of it, which does, draws a random key of its own where it hashes with `SipHasher`, as a map does by default.

A constant `Rc` or `Arc` leads to its value in the program, which nothing releases. Each copy of it is a handle to that same value, so using one anywhere allocates nothing, and nothing counts them: `strong_count` gives the greatest `u64`, and `get_mutable` gives `None`. A `Weak` in a constant keeps its value there with it, and one whose value was dropped by the end of the call upgrades to `None`.

The trait's one method, `prepare_constant(mut &this)`, runs while compiling on each value about to be kept, the outer one first: it gives back what a constant has no use for, as `String` and `Array` do with spare capacity. A type implements the trait where its fields, and what they lead to, are all there is to a value. Memory it allocated is; an open file, a lock or a thread is not. Where such a type holds a raw pointer to memory, everything from there to the end of the block goes with it: room nothing was written to stays empty, and `prepare_constant` clears out a value that was released and still lies there. Where what lies there is raw pointers, as in the buckets of a table, the same holds of what each leads to. A `mut &` borrow is refused in such a type as in any other: the type answers for its raw pointers only.

**Each call starts afresh.** Globals have their first values at the start of each `#` call, and what the call leaves in them is seen by nothing, the running program included.

**When it fails.** A panic, an `exit` or a crash of the code stops the build (`E0650`), said at the call, with the place it stopped and each call that led there. A call that needs its own result, through a constant or a function it uses, is refused the same way. What is made of a call that failed says nothing more. There is no limit on how long the code runs: once it has run for three seconds the build says which it is, on standard error. Each such piece of code may take 1 GB of memory at one time, with the items a `#for` goes through and the pieces of code it makes, and is refused (`E0650`) where it would take more, as one with a loop that never ends soon does. `compile_time_memory` in `cryoconfig` gives it more or less ([section 23.2](#232-compiler)). Nothing runs in a program whose names or declarations are refused. An editor runs the code of a project after a save, once its user has allowed that for the folder, and stops it after 5 seconds, or what `cryo.languageServer.codeRunLimit` says. Before that, while the user types, it works out what declares something, such as a `#for` in an attribute, only where that asks about the program and calls nothing but the standard library, for a short time and with no way to reach a file, a process or the network: `#for (field in target.fields)` is known at once, and one that calls a function of the project is known after the save.

**What cannot run while compiling.** A function gives the value it gives in the running program, and may use whatever that program could: files, other processes, threads, `async` functions, C libraries. The exceptions are few. Code that comes to one of them stops the build at the call (`E0650`, "the compiler cannot run this code"), and code that has one and does not come to it runs:

- inline assembly;
- a cast to an integer of a float that the integer's type cannot hold;
- a value of four gigabytes or more;
- a signal handler for a fault (`SIGSEGV`, `SIGBUS`, `SIGFPE`, `SIGILL`), or one that is told where the signal came from;
- in calls of C: `setjmp`, `longjmp` and `vfork`, a call from C of a function with variable arguments, and the parts of the system's own thread, lock and wait calls that the standard library does not use.

**Building for another machine.** The code still runs on the machine that compiles, as a program of that machine: when a build on Windows makes a Linux program, a `#` call that comes to a function written once for each system runs the `![windows]` one, and it opens this machine's files with this machine's calls. The functions of C it calls are linked by this machine's own C compiler, the first of `cc`, `gcc` and `clang` on `PATH`: `CRYO_CC` names the one for the machine the program is built for, and for that alone.

```cryo
![linux]
function separator() -> string { return "/"; }
![windows]
function separator() -> string { return "\\"; }

const HERE: string = #separator();      // the machine that compiles

function main() -> i32 {
    const there: string = separator();  // the machine the program runs on
    return HERE.length() as i32 - there.length() as i32;
}
```

What is written after the `#` is a part of the program, though, and is read as the program has it: in `#size_for(LONG_BYTES)` the constant is the target's, and so is a `sizeof` among the arguments. The value given back becomes one of the program's own: a function in it is the program's function, and a number, a field and a variant keep their values where the two machines lay a type out differently.

The two machines must agree on what passes between them. A function, a type or a constant that only the target has, one that takes, gives or holds something else on this machine, and a function whose body does not compile here are refused at the call (`E0650`), with what differs and where it is declared. Such code is declared for both machines, or runs when the program does, without `#`. A program that runs nothing while compiling needs none of this and is read once.

An address of a constant that the result leads to is the constant's own where the constant is named after the `#`, and may be that of a copy of it where only a function that was called names it: compare what is there, not the addresses.

**Without the standard library.** `#` calls, `#if`, `#const`, `#error`, `#warning`, macros and the questions code asks about the program need nothing of the standard library or the runtime, so a freestanding program may use them all, `new`, `delete` and panics in the code that runs included. What the language makes out of the library stays out of reach there as it does in the rest of the program: a growable array, `[T]`, is refused where nothing claims the `array` item (`E0203`), and an f-string where nothing makes its text (`E0202`); the message of `#error` is then a string literal.

### 3.2 Choosing Code

`#if` decides while compiling which code there is, and `#const` names a value that is worked out while compiling, by an expression that needs no `#` of its own:

```cryo
const POINTER_BITS: i32 = 64;

function widest(row: i32) -> i32 {
    #const half = POINTER_BITS / 2;
    #if (half == 32) {
        const scale: i32 = half / 8;
        return row * scale;
    } #else #if (half == 16) {
        return row * 2;
    } #else {
        return row;
    }
}

function name_of(code: i32) -> string {
    return match (code) {
        1 => { "one" }
        #if (POINTER_BITS == 64) { 2 => { "two" } }
        _ => { "other" }
    };
}

const SIZES: [i32; 3] = [1, #if (POINTER_BITS == 64) { 8, 16 } #else { 4, 8 }];

function main() -> i32 { return widest(2) - SIZES[1] + name_of(3).length() as i32 - 5; }
```

An `#if` stands among the declarations of a file, the members of a type, a trait, an `implement` block or an `extern` block, the statements of a body, the arms of a `match`, the elements of an array or a tuple, the arguments of a call and the fields of a struct literal, and its braces hold what that list does: any number of entries, or none. Its condition is a `boolean` and may read what an argument of a `#` call may; `#else` needs its `#`. Of the code that is not chosen the names are checked and the types are not, so it may use what only the other case has. Statements in the braces are a block: what they declare ends with them, and a name used after them is refused with a note at its declaration (`E0201`). A macro whose last line is an `#if` has the value that ends the code chosen, and none where nothing is chosen.

A directive above an `#if`, a `#for` or a macro's call among declarations or members is one of each declaration that it leaves there: `![test] #for (i in 0..3) { ... }` makes a test of each function, and they run in their place among the other tests of the file. Where it does not apply to one of them it is refused, as it is when written on that one (`E0151`). A platform gate above it, `![config(linux)] #if (ready()) { ... }`, is decided first: where the gate does not hold, nothing is left there and the condition is not looked at. Fields and variants take no gate: a constant that is gated says which platform it is, and an `#if` around the field asks it.

`#const` stands among statements, and is refused among the declarations of a file and the members of a type (`E0111`): a constant there is written `const NAME: i32 = #f();`. Its value is a constant by the rules above, may be taken apart (`#const (a, b) = pair();`), and is written with the declaration (`E0248`). Code that runs while compiling is part of no function that runs: a `return`, a `#return` or a `?` in it that would leave one is refused (`E0111`), and so is `#` before the name of a macro, whose code is pasted and not called. In a `static match` and among a macro's arguments these forms are refused (`E0120`).

**Among the declarations of a file.** An `#if` around declarations says which of them the file has:

```cryo
const SMALL_BUFFERS: boolean = false;

function room_for(items: i64) -> i64 { return items * 16; }

#if (SMALL_BUFFERS) {
    type Size = u16;
    const ROOM: i64 = room_for(8);
} #else {
    type Size = u64;
    const ROOM: i64 = room_for(1024);
}

function main() -> i32 {
    const size: Size = ROOM as Size;
    return (size / 1024) as i32 - 16;
}
```

What is chosen is declared as though it were written there without the braces: the whole file may use it, above and below, and so may every file that imports it. A global is computed in its place among the others ([section 3](#3-variables-and-constants)), whichever way it was chosen. What is not chosen is not declared, and none of its names are looked up, so it may name what only the other case has. A name that only a branch which was not chosen declares is refused where it is used, with a note at that branch. The braces hold declarations of a file, and an `#if` in them is decided once the one around it is. An `import` in them reads its file only where it is chosen ([section 13.3](#133-imports)).

The condition may call the program's own functions and read its constants, those another `#if` declares among them, in this file or another: each is decided once what it needs is declared, in whichever order they are written. An `#if` that needs what it declares itself, directly or through another, is never decided, and is refused at the name it needs (`E0201`, `E0202`, `E0203`).

**What runs first.** An `#if`, a `#for`, a macro's call and a `#` call that stand among declarations are called forms here: each leaves declarations in its place. `#for` and `$`, which the examples use, are described in [section 3.4](#34-repeating-code), and `#type` in [section 3.3](#33-looking-at-the-program).

Code that runs while compiling means by a name what the finished program means by it. So it runs once everything is declared that waits for no code itself, what a form leaves included, whichever name it declares and whichever type it implements a trait for or gives a method. That holds for all code that a declaration needs, as in the length `[u8; #size()]`, the value of a variant or a constant. `has::<Dog>()` below finds the implementation, though it is written after it.

```cryo
type trait Named { name(&this) -> string; }
type struct Dog { age: i32; }

function has<T>() -> boolean { return (#type T).implements(Named); }

#if (has::<Dog>()) { const NAMED: boolean = true; }
#if (true) { implement trait Named for struct Dog { name(&this) -> string { return "dog"; } } }
```

A name in the body of a function may be known only once the body is checked: one that `$` makes, as in `($name)(n)`, or one in code that a `#` call makes from a text. Such a name may be that of anything, and is one of those that may get no other meaning after the code ran (`E0654`, below). A function that waits for that code itself is refused where the body names it (`E0650`).

A function's body says nothing of what the program declares, so a function is declared even where only its body names what is not there yet, and the body is read once that is. Two bodies may name each other's functions, and a name in a body has the meaning it has once every form is decided. Code that runs waits for the body of each function it calls, and of each those call:

```cryo
function first() -> i32 { return second() + 1; }

function names() -> [string] { return ["second"]; }
#for (name in names()) { function ($name)() -> i32 { return 4; } }

#if (first() == 5) { function third() -> i32 { return first() * 2; } }

function main() -> i32 { return third() - 10; }
```

Two kinds of function are declared only with their body, since it says what they are: one whose result is written `implement Trait`, and one whose body is `asm` alone.

Where two pieces of such code may each need what the other declares, the one written first runs first, and what it declares is there for the other:

```cryo
function base() -> i64 { return 2; }

function first_count() -> i64 { mut count: i64 = 0; #for (name in ["base"]) { count = ($name)(); } return count; }
function second_count() -> i64 { mut count: i64 = 0; #for (name in ["made1"]) { count = ($name)(); } return count; }

#for (slot in 0..first_count()) { function ($f"made{slot}")() -> i64 { return 3; } }    // runs first: `made0` and `made1`
#for (slot in 0..second_count()) { const ($f"SLOT{slot}"): i64 = slot; }                // finds `made1`: SLOT0, SLOT1 and SLOT2
```

With the last two lines the other way around, `second_count` runs before `made1` is there, and is refused at the name (`E0202`), with a note at the `#for` that may declare it. What the second declares may change nothing of what the first saw either (`E0654`, below).

Where the code decides that very declaration it goes first, and the declaration may then change nothing of what the code saw. `#if (!has::<Dog>()) { implement trait Named for struct Dog { ... } }` is refused (`E0654`), at the implementation and with a note where the question was asked, and so is one more function or method of a name that the code already used, a method of a type whose methods were gone through, `Drop` for a type that code had a value of, and a name that code took from an `import ...::*`. The one more is refused whatever it takes: after `#if (area(2) == 4)` no second `area` is declared, not even one for another type, so that the functions of a name are all known before the first of them runs.

**Asking which machine the program is for.** `target::OS` of the standard library is the operating system the program is built for, an `Os`: `Windows`, `Linux`, `Macos`, `None` for a program that runs on the machine itself, or `Other` for one that a target file brings ([section 23.9](#239-target-files)). `is_unix()` holds for `Linux` and `Macos`, as `![unix]` does. `target::OS_NAME` is its name as a text, `"windows"`, `"linux"`, `"macos"` or `"none"`, or what the target file calls it, and `target::ARCH` is the processor, an `Arch`: `X86_64` or `Aarch64`.

```cryo
import std::core::target;
import std::core::target::{ Arch, Os };

type struct File {
    #if (target::OS == Os::Windows) { handle: i64; } #else { descriptor: i32; }
}

function main() -> i32 {
    if (target::OS.is_unix()) { return sizeof(File) as i32 - 4; }
    return sizeof(File) as i32 - 8;
}

#if (target::ARCH == Arch::X86_64) {
    const PAGE_LEVELS: i32 = 4;
} #else {
    const PAGE_LEVELS: i32 = 3;
}
```

The module is part of `std::core`, so a program with `no_std` has it; `std::target` is the same one.

In a build for another machine, `target::OS` written in the condition is that machine's. A function the condition calls runs on the machine that compiles, and reads its own machine's there, so give it the system as an argument: `#if (is_supported(target::OS))`. The same holds for every constant that a platform gate chooses ([section 3.1](#31-running-code-while-compiling)).

**Among members.** An `#if` in the braces of a type says which fields, variants, methods and constants the type has; in those of a trait, an `implement` block or an `extern` block, which functions and types stand there:

```cryo
const KEEPS_NAMES: boolean = true;

type struct Token {
    kind: i32;
    #if (KEEPS_NAMES) {
        name: string;
        length(&this) -> i64 { return this.name.length(); }
    } #else {
        length(&this) -> i64 { return 1; }
    }
}

type enum Step {
    Next;
    #if (KEEPS_NAMES) { Named(string); }
}

implement enum Step {
    #if (KEEPS_NAMES) {
        is_named(&this) -> boolean { return match (this) { Step::Named(_) => { true } _ => { false } }; }
    }
}

function main() -> i32 {
    const token: Token = Token { kind: 1, name: "plus" };
    return if (Step::Named(token.name).is_named()) { token.length() as i32 - 4 } else { 1 };
}
```

What is chosen is a member as though it were written there without the braces: fields and variants have the place they are written in, and `private:` and the like hold for the members in the braces too, while one that is written in the braces ends with them. A member that was not chosen is not there, and where it is used the error has a note at the `#if`.

The type is declared once all that its members ask is known, so the condition cannot ask about the type itself: `sizeof(Token)`, `fields_of(This)` or a constant of the type is refused in its own braces (`E0203`). An `implement` block is no part of the type it is for: what it asks about `This` is answered.

**Among the members of a generic type.** What decides them may ask about the type parameters, and each type that is given has members of its own:

```cryo
macro counted(T: #type) {
    #if (T.is_struct()) { parts: i64 = #fields_of(T).length(); } #else { parts: i64 = 1; }
}

type struct Point { x: i32; y: i32; }

type struct Slot<T> {
    held: T;
    #if (sizeof(T) < 8) { padding: i32 = 0; }
    counted!(T);
    is_padded(&this) -> boolean {
        #if (sizeof(T) < 8) { return this.padding == 0; } #else { return false; }
    }
}

type struct Columns<T> {
    #for (field in fields_of(T)) { ($field.name): [($field.type)] = []; }
}

type enum Reply<T> {
    Nothing;
    #if (sizeof(T) > 0) { Some(T); }
}

function main() -> i32 {
    const small: Slot<i32> = Slot::<i32> { held: 4 };
    const point: Slot<Point> = Slot::<Point> { held: Point { x: 1, y: 2 } };
    mut columns: Columns<Point> = Columns::<Point> { };
    columns.x.push(point.held.x);
    const reply: Reply<i32> = Reply::Some(3);
    const given: i32 = match (reply) { Reply::Some(value) => { value } Reply::Nothing => { 0 } };
    return if (small.is_padded() && !point.is_padded() && point.parts == 2) { given - 3 + columns.y.length() as i32 } else { 1 };
}
```

`Slot<i32>` has a field `padding`, and `Slot<Point>` has none. A name that only another type's members have is refused with a note at the form (`E0204`, `E0358`), and so is a variant where it is written of a type that lacks it (`E0640`, `E0233` with the values it would hold, `E0406` in a pattern); where nothing says which type is meant, whether the enum has the variant cannot be told (`E0307`). What a `with` clause derives is derived of the members each type has. An `implement` block for a generic type may choose its methods so too, but neither a trait nor an implementation of one may: whoever uses a trait counts on the same methods for every type (`E0111`). A form that asks about no type parameter is decided once, for every type. What is wrong in a member that is there for some types is refused for the first of them that is used, which the error names.

**In a generic function.** The body of a generic function or method, of a method of a generic type, and of one a trait gives may hold any of these forms, itself or by a macro it calls, and they ask about the types it is used with:

```cryo
type struct Player { score: i64; lives: i64; }
type struct Point { x: i64; y: i64; }

function total<T>(value: &T) -> i64 {
    mut sum: i64 = 0;
    #for (field in fields_of(T)) { sum += value.$field; }
    return sum;
}

function main() -> i32 {
    const player: Player = Player { score: 40, lives: 2 };
    const point: Point = Point { x: -40, y: -2 };
    return (total(&player) + total(&point)) as i32;
}
```

Such a function is made and checked once for each set of types it is used with, as if they were written in it where the type parameters are: `total(&player)` reads `score` and `lives`, and `total(&point)` reads `x` and `y`. So its body may do what the types it is given can do, whether or not a `where` clause says so, and `T::Low` is the variant, the constant or the method of that name that `T` has there, in a pattern too (the length of an array takes one through a `#const`: `#const room = T::ROOM;` and `[i32; room]`); a call is still judged by the function's signature and its `where` clause, as any call is. What is wrong in the body for some types is reported where it stands, with a note that names those types and the first use with them, and what is wrong for types nothing uses it with is not reported. The names in it are checked once, whatever it is used with. A generic function that holds none of these forms is checked once, by what its `where` clause says of its type parameters ([section 10.3](#103-trait-bounds-with-where)).

A chain of such functions in which each needs, while compiling, the next at a larger type has no end and is refused (`E0323`). Where the function is written to return `implement Trait`, the type it returns is one for every type it is used with, so code that looks at those may not decide it (`E0120`). And one whose body keeps a piece of the program for some types, such as a field in a plain `const`, runs only while compiling with those (`E0653`).

**Reporting.** `#error("message")` stops the build with the message (`E0652`), and `#warning("message")` says it and lets the build go on (`W0024`):

```cryo
const SLOTS: i32 = 12;

macro slot(index: i32) {
    #if (index >= SLOTS) { #error(f"there is no slot {index}: there are {SLOTS}"); }
    index
}

function main() -> i32 { return slot!(3) - 3; }   // slot!(12) would stop the build, at this call
```

Written in a macro, either is said at each call of the macro, with a note at its line in the macro. The message is one text, a `string`, `Str` or `String`, and is worked out while compiling by the rules of a `#` call's arguments, so an f-string may put values into it. Both report wherever their code is compiled, whether or not it would ever run: an `#if` around one decides, and an ordinary `if` does not. `#error` has the type `never`, so the code it stands in needs no value or `return` after it. In a function that a `#` call runs, a panic is the error at that call. Among the declarations of a file both stand by themselves, as `#error("...");`, and an `#if` around one decides there too.

After the message, `at:` names what the report is about, which is then underlined in the place of the line itself: the code a macro is given, a piece of the program that is declared somewhere, such as a field, or a part of a text that the program writes. `help:` is a text that says what to do about it. Each is written at most once (`E0111`, `E0200`). Where `#error` reports what a macro is given, no other error is reported of what that call pastes.

### 3.3 Looking at the Program

Code that runs while compiling may ask what the program declares. A piece of the program is a value to it, of one of the types `#field`, `#variant`, `#function`, `#parameter`, `#constant`, `#type`, `#expression`, `#block` and `#loop`, which copies as a number does and may be kept in a variable, a struct or an array, passed and returned:

```cryo
type struct Player {
    name: string;
    private score: i32 = 3;
}

function readable(kind: #type) -> i64 {
    mut count: i64 = 0;
    for (field in fields_of(kind)) {
        if (!field.is_private() && field.type.is(string)) { count++; }
    }
    return count;
}

function main() -> i32 {
    #const all = fields_of(Player).length();
    return (all - #readable(#type Player)) as i32 - 1;
}
```

Six functions are there in every program, with nothing to import and without the standard library; a function of the program's own of the same name is called before them:

| Function | Gives |
|---|---|
| `fields_of(T)` | the fields of the struct or the union `T`, or the elements of the tuple `T`, as `#field`s |
| `variants_of(T)` | the variants of the enum `T`, as `#variant`s |
| `methods_of(T)` | the methods `T` is declared with and those of its `implement` blocks that implement no trait, as `#function`s |
| `functions_with(![name])` | the functions and methods of the whole program with the attribute `![name]`, as `#function`s |
| `types_with(![name])` | the structs, unions and enums of the whole program with the attribute `![name]`, as `#type`s |
| `constants_with(![name])` | the constants and global variables of the whole program with the attribute `![name]`, as `#constant`s |

Each lists them in the order they are written, private ones among them. The last three are described in [section 16.8](#168-finding-everything-with-an-attribute). `T` is a type as it is written anywhere, or a `#type`. Everywhere else a type given as a value is written `#type T`: `#readable(#type Player)`.

A piece answers these questions. A fact is asked without parentheses; what is done, and whether something is so, with them (`E0204`):

| Of a | Questions |
|---|---|
| `#field` | `name`, `type`, `offset` in bytes, `documentation`, `is_private()`, `is_internal()`, `has_default()`, `default`, an `#expression`, `declaration`, a `#block`, `has(![name])`, `get(![name])` |
| `#variant` | `name`, `value`, `types` of what it holds, `documentation`, `declaration`, a `#block`, `has(![name])`, `get(![name])` |
| `#function` | `name`, `parameters`, `result`, `type_parameters`, `documentation`, `is_private()`, `is_internal()`, `is_async()`, `is_method()`, `owner`, the `#type` a method belongs to, `has_body()`, `body`, a `#block`, `has(![name])`, `get(![name])` |
| `#parameter` | `name`, `type` |
| `#constant` | `name`, `type`, `documentation`, `is_private()`, `is_internal()`, `is_mutable()`, whether a program may assign to it, `has(![name])`, `get(![name])` |
| `#struct`, `#union` | `name`, `fields`, `methods`, `type`, `documentation`, `is_private()`, `is_internal()`, `has(![name])`, `get(![name])` |
| `#enum` | `name`, `variants`, `methods`, `type`, `documentation`, `is_private()`, `is_internal()`, `has(![name])`, `get(![name])` |
| `#type` | `text()`, `size` in bytes, `arguments`, `is(T)`, `implements(Trait)`, `is_struct()`, `is_union()`, `is_enum()`, `has(![name])`, `get(![name])` |
| `#expression` | `text()`, `type`, `is_comparison()`, `left`, `right`, `operator`, `is_call()`, `called`, `arguments`, `is_name()`, `is_literal()` |
| `#block`, `#loop` | `text()`, `statements`, `expressions` |

An element of a tuple is a `#field` with its position for a `name`, `"0"` for the first. It has no documentation, no attribute, no default and no declaration, and is never private.

A `#struct`, a `#union` and an `#enum` are what an attribute on such a type is given ([section 16.5](#165-attributes-that-add-code)). `declaration` is all that a field or a variant is written with, as code ([section 16.7](#167-attributes-that-replace-fields-or-variants)), and `body` the statements of a function ([section 16.6](#166-attributes-that-replace-a-body)).

A method's receiver is its first parameter, named `this`. `type_parameters` are those the function itself is declared with, as `#type`s, and none of its type's. `is_method()` holds for a static method too, and for what is no method `owner` has no answer. The `owner` of a method that a trait declares is the trait: it can be named with `text()`, but is no type to insert (`E0313`). `text()` is the type as a program writes it, by the last part of its name: `Array<i32>`. `documentation` is the text of the `///` comment above, and is empty where there is none. What `is` takes is a type and what `implements` takes a trait, written in the parentheses (`E0200`). `has` and `get` ask for an attribute written above the declaration ([section 16.4](#164-attributes-a-program-declares)). Pieces are compared by what they say of themselves and not with `==` (`E0229`), and nothing they say can be assigned (`E0232`). A question that has no answer, such as the fields of an enum or the left side of a call, stops the build at the `#` call (`E0650`).

A generic type may be asked about before it is given anything, as `#type Pair`. Its `arguments` are then its own parameters, `implements` says whether it has the trait whatever it is given, and as what `is` takes, it stands for all that is made from it: `#type Pair<i32, i64>` answers `is(Pair)` with `true`. It has no `size`, and its fields no `offset`, since those depend on what it is given (`E0650`); `#type Pair<i32, i64>` has both.

The same goes for a type that is written with a type parameter, as the `type` of a field `first: A` is: a question whose answer depends on what `A` is given has none before that (`E0650`), be it its `size`, whether it `is(i32)` or `implements(Copy)`, or which fields it has. Whatever is the same for every type is answered: `Array<A>` is no `i32`. A trait that is implemented under a condition is had by some types alone, as `Clone` is by `Array<A>`, unless what `A` is bounded by meets the condition. In the body of a function or a method, code that runs while compiling is made for each set of types that the function is used with, and is answered there for the types it has:

```cryo
type struct Pair<A, B> {
    first: A;
    second: B;
    numbers(&this) -> i32 {
        mut count: i32 = 0;
        #for (field in fields_of(This)) { #if (field.type.is(i32)) { count += 1; } }
        return count;
    }
}

function main() -> i32 {
    const one: Pair<i32, string> = Pair::<i32, string> { first: 1, second: "b" };
    const two: Pair<i32, i32> = Pair::<i32, i32> { first: 1, second: 2 };
    return one.numbers() + two.numbers() - 3;
}
```

None of it is there when the program runs. A function that asks about the program or holds a piece of it is no part of the program built, so code that runs in the program can only call it with `#`, and a global that asks is refused as well (`E0653`); so is a trait's method that asks, unless its parameters or result are pieces of the program, since a program may call it through the trait. A `const` that names a piece already known while compiling, such as `const kind = field.type;` in a `#for`, holds none: the program has no variable for it, and what is asked of it is answered in its place. In a build for another machine the answers are those of the program being built: its fields, their offsets and its sizes.

**Looking at code.** In a macro, the name of a parameter that is given code is that code as a value, where `$name` pastes it. It may be asked how it is written and what it is made of, handed to a function that `#` runs, and each part of it may be pasted:

```cryo
import std::fmt;

macro check(condition: #expression) {
    #if (!condition.is_comparison()) {
        #error("`check` needs a comparison", at: condition, help: "write it like `check!(count == 3)`");
    }
    if (!$condition) {
        fmt::println(f"failed: {condition.text()}");
        fmt::println(f"  {condition.left.text()} is {($condition.left)}");
    }
}

function main() -> i32 {
    const score: i32 = 7;
    check!(score == 10);   // failed: score == 10
    return 0;              //   score is 7
}
```

`text()` is the code as the caller wrote it, its comments with it. Where the code holds a `$name` of another macro, that is written as what was given for it, in parentheses where an operator stands beside it: `score + 1` given to a macro that writes `$value * 2` reads `(score + 1) * 2`. An `#if` or a `#for` in it is written as it stands.

`is_comparison()` is so for `==`, `!=`, `<`, `<=`, `>` and `>=`. `left`, `right` and `operator`, a text, are there for every operator between two values; `called` and `arguments` for the call of a function or a method. `type` is the type of the value the code gives. Parentheses around the whole of the code are looked through. `statements` lists the statements of a block, its last value among them, and `expressions` every expression anywhere in it, in the order they are written, each before its own parts:

```cryo
function may_panic(body: #block) -> boolean {
    for (part in body.expressions) {
        if (part.is_call() && part.called.text() == "panic") { return true; }
    }
    return false;
}
```

A part is pasted as any code is, by its name, or in parentheses where it is a member: `($condition.left)`. It means what it means where the caller wrote it, and stands on its own: a statement that uses a variable another statement of the block declares is refused when it is pasted without it (`E0201`). A field's `default` means what it means where the field is declared. `$` pastes one piece, so a list is gone through with `#for` (`E0111`), or one item of it is pasted by its position, in the parentheses: `($body.statements[0])`, or `($values[1])` for a `values: #expression...`. The position is known while compiling, and one that the list does not have is refused, saying how many it has (`E0650`). Without parentheses `$value[0]` pastes the code `value` and takes an element of what that gives.

**Writing code as a value.** `#block`, `#expression` or `#type` before some code gives the code itself and not what it comes to. A function gives it back like any other value, and `$` puts it where it belongs:

```cryo
import std::fmt;

function times(factor: i32) -> #expression { return #expression { 10 * factor }; }

function summed(parts: [#expression]) -> #expression {
    mut result: #expression = #expression 0;
    for (part in parts) { result = #expression { $result + $part }; }
    return result;
}

function announced(name: string, count: i32) -> #block {
    return #block {
        #for (at in 0..count) { fmt::println(f"{name}, {at + 1} of {count}"); }
    };
}

function row_of(kind: #type) -> #type { return #type [$kind; 2]; }

function main() -> i32 {
    #const total = summed([times(3), #expression 12]);   // ((0 + (10 * 3)) + 12)
    #announced("ready", 2);
    const both: #row_of(#type i32) = [$total, #times(4)];
    return both[0] + both[1] - 82;
}
```

The braces are a block's own; those of an expression or a type may be left out where the code ends with what follows, `#expression 12`. Such a value is used as any piece of code is: kept in a variable, a struct or an array, passed on, asked what it is made of, given to a macro and pasted, any number of times. Only code that runs while compiling has it (`E0653`), so the function that writes it is called for a `#const` or with `#`.

`#` before the call of such a function puts the code it gives where the call stands: a block as a statement or as a value, an expression as a value, and a type wherever one is written. In a body it is the same as naming the code with `#const` and pasting that with `$`, and what is wrong with the code is reported at the call. To have the code itself, in a function that runs while compiling, the function is called without `#` (`E0200`). Code that puts more of itself each time is refused (`E0323`). In a declaration such a type is `#f()` or `$T`, where a `#for` around the declaration names `T`; the name of a trait is written, and no code gives it (`E0111`).

**Types that depend on other types.** Such a call may ask about type parameters where a function says what it takes and gives, in a `where` clause, in the length of an array, in an alias, in the methods of a trait, about `This` too, and in the types, constants and methods of a generic type. It runs once for each set of types:

```cryo
import std::fmt;

/// What adding many of `t` together gives: a number with room for it.
function total_of(t: #type) -> #type {
    if (t.is(#type f32) || t.is(#type f64)) { return #type f64; }
    return #type i64;
}

function bytes_of<T>() -> i64 { return sizeof(T) as i64; }

type Total<T> = #total_of(#type T);
type Bytes<T> = [u8; #bytes_of::<T>()];

function sum<T>(values: &[T]) -> Total<T>
where T: Copy {
    mut total: Total<T> = 0 as Total<T>;
    for (value in values.iterate_references()) { total += *value as Total<T>; }
    return total;
}

type struct Average<T> { total: Total<T>; count: i64; }

function main() -> i32 {
    const small: [i8] = [100, 100, 100];
    const total: i64 = sum(&small);
    const average: Average<f32> = Average { total: 7.5, count: 3 };
    const room: Bytes<i64> = [0; 8];
    fmt::println(f"{total} {average.total} {sizeof(typeof(room))}");
    return total as i32 - 300;
}
```

The result is that very type: `Total<i8>` is `i64`, and a value of one is a value of the other. A function that names such a type is made and checked for each set of types, as one with an `#if` in it is ([section 3.2](#32-choosing-code)), so `sum` adds two values of `i64` there. Where a declaration is held to another before any type is given, as an implementation is to its trait, an alias is one type for one `T` wherever it is written, while two calls written out are two types, even two of one function (`E0312`): a type that several declarations share is given a name. `T` is not found from an argument whose type is `Total<T>`, since more than one `T` may give it, and is written or found from another (`E0307`). What the code gives is checked for each set of types: that it is a type (`E0200`), that a length is not negative (`E0239`), and that it does not need itself (`E0650`), each with a note that names the types.

In the head of an `implement` block, as an associated type and as the default of a type parameter the call itself is refused (`E0120`), and the alias that names what it gives is written: `implement<T> trait Reads<Total<T>> for Cell<T>`.

The code remembers what it reads of the function that writes it. A variable or a parameter of that function, such as `factor`, is in the code the value it has when the code is written, whatever it becomes later, and a type parameter is the type it is then. What is remembered becomes a part of the program, so it is a value a constant may hold (`E0651`), and it has nowhere to be assigned (`E0232`). A variable that code written in the program's own function names, `#const more = #block { count += 1; };`, is that variable itself. What the code declares is its own, and is not seen where the code is put.

Each other name means what it does where the code is written, in that module. A value or a function that nothing there has the name of is looked up where the code is put, as `this` and `other` are here:

```cryo
function all_equal<T>() -> #expression {
    mut result = #expression true;
    for (field in fields_of(T)) { result = #expression { $result && this.$field == other.$field }; }
    return result;
}

type struct Point {
    x: i32;
    y: i32;

    is_same(&this, other: &Point) -> boolean { return #all_equal::<Point>(); }   // this.x == other.x && this.y == other.y
}

function main() -> i32 {
    const point: Point = Point { x: 1, y: 2 };
    return if (point.is_same(&Point { x: 1, y: 2 })) { 0 } else { 1 };
}
```

It is then the nearest one declared before that place, and among the declarations of a file it is one that the file declares or imports. Where other code is around it there, that is what this code declares, and then what is around it in turn. For code that `replace` put in place of a part, that is what the part could name, and then what there is where the changed code is put. A variable of a function that ran while compiling is over by then and is never meant. A name found in neither place is refused where the code is put, with a note at the name (`E0201`, `E0202`), so a misspelled name in code that is put nowhere is not reported. A type and a macro are always those where the code is written.

`$name` in it puts other code in, and is one operand there: an `$result + $part` put before `* 2` is multiplied as a whole. `$` inserts code or a name and never a number or a text, which are written by their names (`E0111`). An `#if` or a `#for` in it is decided when the code is put somewhere, by the values the code remembers.

`#return` in it returns from the function the code is put in, and a plain `return` is refused (`E0111`). `break` and `continue` are of a loop the code has itself, and never of one around the place it is written or put (`E0400`, `E0401`). An error in such code is reported where it is put, with a note that shows its line in the function that wrote it.

**Building code piece by piece.** A variable that holds code is changed in place:

| Written | Does |
|---|---|
| `code.add(more)` | puts the `#block` `more` at the end of the `#block` `code` |
| `code.replace(part, new)` | puts `new` where `part` is in the `#block` or `#expression` `code` |

```cryo
import std::fmt;

function check_slot(slot: i32) -> void { fmt::println(f"slot {slot}"); }

function make_checks(count: i32) -> #block {
    mut result = #block { };
    for (slot in 0..count) { result.add(#block { check_slot(slot); }); }
    return result;
}

function risky(n: i32) -> i32 { return n; }
function calm(n: i32) -> i32 { return n * 10; }

function calmer(body: #block) -> #block {
    mut changed = body;
    for (part in body.expressions) {
        if (part.is_call() && part.called.text() == "risky") { changed.replace(part, #expression calm($part)); }
    }
    return changed;
}

macro calmly(body: #block) { #calmer(body); }

function main() -> i32 {
    #make_checks(3);                                   // check_slot(0); check_slot(1); check_slot(2);
    calmly!({ fmt::println(f"{risky(1) + 1}"); });     // prints 11
    return 0;
}
```

A piece copies as a number does, so only that variable is changed, and the program is once the code is put in it. Both need a variable that may be changed: a `const` or a parameter is copied into a `mut` first (`E0250`), and what is no variable is refused (`E0232`).

What a block declares is seen by the blocks added after it, as if they were one block. The value of the whole is that of the last of them that is not empty. A block that takes values is not added (`E0650`).

A part is what the code was asked for: one of its `statements` or `expressions`, its `left`, or the code as a whole. Its place is what counts and not its text, so a piece that only reads the same is no part of it (`E0650`). A block takes the place of a statement, and an expression that of an expression (`E0200`). What stands there may hold the part itself, as `calm($part)` does. Once a part is gone, replacing it changes nothing. A name that a replaced statement declared is refused where the rest of the code still reads it (`E0201`).

**Code made from a text.** A function may write code as a text and have it read:

| Written | Gives |
|---|---|
| `#block::parse(text)` | the statements that `text` is, as a `#block` |
| `#expression::parse(text)` | the one expression that `text` is, as an `#expression` |
| `#type::parse(text)` | the one type that `text` is, as a `#type` |

```cryo
import std::collections::string::{ String };

type struct Point { x: i32; y: i32; }

function sum_of<T>(object: string) -> #expression {
    mut text: String = String::from("0");
    for (field in fields_of(T)) { text.append(f" + {object}.{field.name}"); }
    return #expression::parse(text);
}

function counted(name: string, count: i32) -> #block {
    return #block::parse(f"for (n in 0..{count}) {{ {name} += n; }}");
}

function main() -> i32 {
    const point: Point = Point { x: 3, y: 4 };
    mut total: i32 = #sum_of::<Point>("point");    // 0 + point.x + point.y
    #counted("total", 3);                          // for (n in 0..3) { total += n; }
    return total - 10;
}
```

The text is a `string`, a `Str` or a `String` (`E0200`). What comes out is a piece of code as any other: it is given back, put in place with `#` or `$`, added, replaced and asked about, and `cryo expand` prints it as the text spells it. A value goes into the text by its own text, `{count}` here, and code by its `text()`; a `$` in a text inserts nothing (`E0111`).

A text may hold declarations too: `#block::parse("function one() -> i32 { return 1; }")` is a block of declarations, and is put where one that is written as `#block { ... }` may be, among the declarations of a file or the members of a type ([section 3.4](#34-repeating-code)).

A value or a function that nothing in the text declares is what its name means where the code is put, as `total` and `point` are here, never a variable of the function that makes the text. In a macro that is the macro's own code, which does not see its caller's names: code that holds what a macro was given is better written with `#expression` or `#block`, where `$value` keeps what the caller meant. A type, a macro and a path are what they mean where the program has the function run.

**Reading a text that is given.** With this an ordinary function can read a language of its own. What it is given may be a text the program writes, and each part of that text knows where it is written, so a mistake is shown inside the string:

```cryo
import std::collections::str::{ Str };
import std::collections::string::{ String };

type struct User { id: i32; name: string; }

type struct Database {
    users: [User];

    name_of(&this, id: i32) -> String {
        for (user in this.users.iterate_references()) { if (user.id == id) { return String::from(user.name); } }
        return String::from("nobody");
    }
}

/// Reads `select name from users where id = {<value>}`.
function sql(query: string) -> #expression {
    const text: Str = Str::new(query);
    const column: Str = text.byte_substring(7, text.find(Str::new(" from ")).unwrap());
    if (column != Str::new("name")) { return #expression #error(f"a user has no `{column}`", at: column); }
    const open: i64 = text.find(Str::new("{")).unwrap();
    const value: #expression = #expression::parse(text.byte_substring(open + 1, text.length() - 1));
    return #expression database.name_of($value);
}

function main() -> i32 {
    const database: Database = Database { users: [User { id: 7, name: "bo" }] };
    const user_id: i32 = 7;
    const name: String = #sql("select name from users where id = {user_id}");   // database.name_of(user_id)
    return name.length() as i32 - 2;
}
```

An `#error` in the code that a function gives back is reported where that code is put, and an ordinary `if` decides which code that is: so `sql` refuses a column it does not know.

The `{user_id}` in the text is the caller's variable, for a name in a text means what it does where the code is put. A name or a type that is wrong in it is underlined there, and so is what `at:` is given:

```text
error[E0652]: a user has no `nme`
 --> src/main.cryo:28:39
28 |     const name: String = #sql("select nme from users where id = {user_id}");
   |                                       ^~~ a user has no `nme`
```

A part is what `byte_substring`, `trim`, `split` and the other methods of a `Str` give, or the text as a whole, and an empty part is the place between two characters. It is found whatever the string is written with: escapes, several lines, literals joined one after another, a `const` or a macro's argument. Where the string is not in the call itself, a note shows the call.

A text that the function puts together, such as an f-string or a `String` that is added to, is no part of one that is written. What is wrong in it is an error where the code is put, with the line of the made text and the call that made it into code:

```text
error[E0202]: cannot find function `shwo` where this code is put
 --> src/main.cryo:8:5
 8 |     #calls();
   |     ^~~~~~~~ in the code placed here
 note: the code is in the text made while compiling
 --> <text made at src/main.cryo:3:37>:2:1
 1 | show(1);
 2 | shwo(2);
   | ^~~~ not found there
 note: the text is made into code here
 --> src/main.cryo:3:37
```

An `at:` that is given such a text has no place to show, and says so in a note.

### 3.4 Repeating Code

`#for` writes the code in its braces once for each item of what it goes through:

```cryo
import std::fmt;

type struct Player { name: string; score: i32; }
type enum Color { Red; Green; Mixed(i32, i32); }

macro print_fields<T>(value: T) {
    #for (field in fields_of(T)) { fmt::println(f"{field.name} = {value.$field}"); }
}

function name_of(color: &Color) -> string {
    return match (color) {
        #for (variant in variants_of(Color)) { Color::$variant => { variant.name } }
    };
}

function main() -> i32 {
    print_fields!(Player { name: "ada", score: 3 });
    return name_of(&Color::Green).length() as i32 - 5;
}
```

Parentheses around a `#for` make a tuple, with as many elements as it leaves: a function over tuples of any length goes through what it is given and makes another.

```cryo
import std::fmt;

function defaults<T>() -> T { return (#for (element in fields_of(T)) { ($element.type)::default() }); }

function main() -> i32 {
    mut counted: (i32, i64) = defaults::<(i32, i64)>();
    #for (element in fields_of((i32, i64))) { counted.$element += 1; }
    const marked: (i32, i64, boolean) = (#for (element in fields_of((i32, i64))) { counted.$element } true);
    fmt::println(f"{marked}");
    return 0;
}
```

This prints `(1, 1, true)`.

What it goes through is worked out while compiling, by the rules of a `#` call's arguments, and is whatever a `for` takes: a range, an array, the fields of a type, a value with an iterator of its own. In a freestanding program that is an array of a fixed length, or the pieces `fields_of` and the functions beside it give. An item may be taken apart, `#for ((name, value) in pairs())`. All the items are worked out before the code is written once, so a range needs an end: `#for (slot in 0..)` goes on until it has taken all the memory it may (`E0650`), and the build warns of it as it begins (`W0026`). A `#for` stands wherever an `#if` does ([section 3.2](#32-choosing-code)). A `match` with an arm for every variant needs no `_`.

Each time the code is written, called a pass, the name after `#for` is that item. It is a value known while compiling: `#if`, `#const`, a `#` call and a `#for` inside may read it, and the program that runs may where the item is a value it can hold. A piece of the program is none, so there only what the piece says of itself is read, such as `field.name`. Each pass is a block of its own: what it declares is not seen by the next one, and different passes may give the same name another type. A `#for` is no loop of the program: a `break` or `continue` in it is of the loop around it, and is refused where there is none (`E0400`). An error in one pass says which pass it is and what the item is there.

**Names that are put together.** `$` writes a name that is worked out while compiling:

| Written | Is the name |
|---|---|
| `value.$field`, `value.$method(1)`, `Color::$variant` | of that piece of the program |
| `($field.name)` | which that text is |
| `($fields[0])` | of that item of a list, or which that text is |
| `($"LIMIT_" + which)` | which the parts of the sum are when put together |

A borrow of a piece or of a text is read through, so what `enumerate()` gives is inserted as an item of the list itself is: `#for ((i, field) in fields_of(T).enumerate()) { ... value.$field ... }`.

What `$` writes stands where a name of a member, a variant, a function or a constant does in a body: in what is read, called, borrowed or assigned, and in the pattern of a variant. The name means what it would mean written there by hand. One made from text is looked up where the `$` is written: among the locals of the function or the macro it stands in, and then among what the module declares and imports. So a macro does not find a local of its caller by a text; it is given the variable as an `#expression` instead. Such a name is refused as any other is where there is none (`E0201`, `E0202`, `E0204`). A `$` before a piece stands for exactly that piece: `value.$field` reads a private field of a type of another module, as `fields_of` lists it, and the `$variant` of one enum is no pattern of another (`E0640`). A type is written the same way, `($field.type)` or `$kind`, wherever a body writes one: `const copy: ($field.type) = value.$field;`. A macro is called with its `!` after the name, `$name!(value)` or `value.($"show_" + kind)!()` ([section 4.7](#47-macros)), and the name of an attribute is made in the same way, `![$name]` ([section 16.4](#164-attributes-a-program-declares)). Text that is no name, and a piece where another kind of thing stands, are refused (`E0111`).

**Putting declarations in a file.** A `#` call of a function that gives a block, followed by `;`, stands among the declarations of a file, and puts there what the block declares:

```cryo
type struct Unit { name: string; seconds: i64; }

function units() -> [Unit] { return [Unit { name: "minute", seconds: 60 }, Unit { name: "hour", seconds: 3600 }]; }

function lengths() -> #block {
    mut all: #block = #block { };
    for (unit in units()) { all.add(#block { const ($unit.name + "_length"): i64 = unit.seconds; }); }
    return all;
}

#lengths();                                // minute_length and hour_length

function getters() -> [#block] {
    mut each: [#block] = [];
    #for (name in ["low", "high"]) {
        each.push(#block { function ($f"is_{name}")(text: string) -> boolean { return text == name; } });
    }
    return each;
}

#for (getter in getters()) { $getter; }    // is_low and is_high

function main() -> i32 { return if (is_high("high")) { (hour_length / minute_length) as i32 - 60 } else { 1 }; }
```

It is the file's as though it were written there: the whole file may use it, above and below, and so may every file that imports it. A piece of code that holds a function, a type, an `implement` block or a macro is made of declarations only, the `#if`s, `#for`s and calls that put more of them included, and one with a statement beside them is refused (`E0111`). A block of constants and variables alone is good in both places. Such a block may name anything the file declares, what the call it is given to and the calls after it declare included: a function whose body it is put in waits for that. Where a macro puts a block nowhere, what is wrong in it is refused all the same. What gives statements, a value or a type is refused among declarations, and what declares something for a file is refused in a body (`E0111`). The function that gives the code runs before what it gives is there, so it may not need any of that (`E0201`, `E0202`, `E0203`). A macro is called there too ([section 4.7](#47-macros)).

**Putting members in a type.** The same call stands among the members of a type, a trait, an `implement` block or an `extern` block, and among the variants of an enum. So does a macro's call, and `$code;` for a block that a macro is given:

```cryo
function readable(names: [string]) -> #block {
    return #block {
        #for (name in names) {
            private ($"held_" + name): i32;
            ($name)(&this) -> i32 { return this.($"held_" + name); }
        }
    };
}

macro counted() {
    count: i32;
    count_on(mut &this) -> void { this.count += 1; }
}

macro choice(name: string, variants: #block) {
    type enum ($name) { Unset; $variants; }
}

type struct Reading {
    #readable(["low", "high"]);
    counted!();
}

choice!("Answer", { Yes; No; Other(string); });

function main() -> i32 {
    mut reading: Reading = Reading { held_low: 3, held_high: 9, count: 0 };
    reading.count_on();
    const answer: Answer = Answer::Yes;
    return match (answer) { Answer::Yes => { reading.low() + reading.high() - reading.count - 11 } _ => { 1 } };
}
```

They are members as though they were written there: fields and variants have the place of the call, and `private:` before it holds for them. Code that holds members of a type holds nothing else, and has the kind of members that the place takes: fields put in an enum, variants put in a struct, and either put in a file or a body are refused (`E0111`). `Name;` and `Name(value);` may be a variant or a statement, so where such code is put decides which it is; in a macro or a function's code, which may be put in either, a name that is no value is a variant's. What the type asks while it is made cannot ask about the type itself, as in an `#if` ([section 3.2](#32-choosing-code)).

**Repeating declarations.** A `#for` around declarations of a file declares what is in it once for each item. What the passes declare is the file's, so each needs a name of its own, put together the same way:

```cryo
import std::fmt::{ println };

type trait Labeled { label(&this) -> string; }

const UNITS: [(string, i64); 3] = [("minutes", 60), ("hours", 3600), ("days", 86400)];

#for ((name, seconds) in UNITS) {
    /// How many seconds `count` of the unit are.
    function ($name)(count: i64) -> i64 { return count * seconds; }

    type struct ($name + "_left") { count: i64; }
}

#for (T in [#type i32, #type i64]) {
    implement trait Labeled for $T { label(&this) -> string { return T.text(); } }
}

function main() -> i32 {
    const left: days_left = days_left { count: 2 };
    const small: i32 = 1;
    println(f"{days(left.count)} {small.label()}");    // 172800 i32
    return 0;
}
```

A name that is put together stands wherever a declaration writes one: as the name of a function, a constant, a global, a type, a trait or a macro, of a parameter's or a field's type, of what an `implement` block is for, and of a trait. A word of the language is such a name only where a written one may be: a member may be called `type`, and a constant may not (`E0111`). In a declaration a type may be named by a text too, as `($name + "_left")` is one. `$T` is the type itself, and an `implement` block for it is written as one for that type is, with `struct`, `enum` or `union` before one that is declared so.

All that a pass declares may be used by the whole file, above and below, by the other passes and by every file that imports it, and what is written in the declaration, the bodies of its functions included, reads the item of its pass. A name that is the same in two passes is declared twice, and is refused as two such declarations are (`E0205`, `E0206`, `E0207`, `E0308`). The items may be other `#for`s and `#if`s, decided in each pass, and `import`s, whose paths and names a pass may put together ([section 13.3](#133-imports)). What a `#for` goes through may call the program's own functions and read its constants, as the condition of an `#if` there may, and not what the `#for` itself declares. An error in what a pass declares says which pass it is.

**Repeating the fields of a literal.** A `#for` among the fields of a struct literal gives one for each item, so a value of a type can be made whatever its fields are. An `#if` in it leaves some to their defaults:

```cryo
type struct Settings { width: i32; height: i32; depth: i32 = 24; }

macro ![scaled] on target: #struct {
    implement struct $target {
        scaled(&this, by: i32) -> $target {
            return $target { #for (field in target.fields) { #if (!field.has_default()) { $field: this.$field * by } } };
        }
    }
}

![scaled]
type struct Window { width: i32; height: i32; border: i32 = 1; }

function square<T>(side: i32) -> T {
    return T { #for (field in fields_of(T)) { $field: side } };
}

function main() -> i32 {
    const window: Window = Window { width: 2, height: 3, border: 9 }.scaled(10);     // 20, 30, 1
    return window.width + window.height + window.border - square::<Settings>(17).depth * 3;
}
```

No `,` is needed after such a `#for` or `#if`. A macro's call gives no fields (`E0111`): it gives the value of one, `width: size!()`, or the whole literal.

**Repeating members.** A `#for` stands among the members of a type, a trait, an `implement` block or an `extern` block too, and leaves there what its braces hold once for each item:

```cryo
type struct Color {
    #for (name in ["red", "green", "blue"]) {
        ($name): i32;
        ($"twice_" + name)(&this) -> i32 { return this.$name * 2; }
    }
}

type struct Point { x: i32; y: i32; }

implement struct Point {
    #for (field in fields_of(This)) {
        ($"with_" + field.name)(&this, value: ($field.type)) -> Point {
            mut changed: Point = Point { x: this.x, y: this.y };
            changed.$field = value;
            return changed;
        }
    }
}

function main() -> i32 {
    const color: Color = Color { red: 1, green: 2, blue: 3 };
    const point: Point = Point { x: 0, y: 0 }.with_x(4).with_y(2);
    return color.twice_blue() - point.x - point.y;
}
```

The fields, variants, methods and constants of the passes are those of one type, so each needs a name of its own (`E0356` for a field, `E0205` for a variant). What the `#for` goes through may ask what the condition of an `#if` among members may ([section 3.2](#32-choosing-code)).

**Documenting what is repeated.** A doc comment in code that a `#for`, a macro or an attribute puts among declarations is filled in as the code is: `$name` there is what the name holds.

```cryo
#for ((T, name, least) in [(#type i8, "tiny", -128), (#type u8, "byte", 0)]) {
    /// The least `$T`, $least.
    function ($"least_" + name)() -> $T { return least as $T; }
}

function main() -> i32 { return least_tiny() as i32 + 128 + least_byte() as i32; }
```

The editor shows "The least `i8`, -128." for `least_tiny`, which is also its `documentation` and what `cryo expand` and the documentation tools read. A text and a character stand there without quotes, a piece of the program by its name, and code as it is written. A `$` before anything else stays as it is, and so does a name whose value has no text of one line, such as an array.

## 4. Functions

### 4.1 Function Declarations

```cryo
import std::fmt::{ printf };

function add(a: int, b: int) -> int {
    return a + b;
}

function greet(name: string) -> void {
    printf("Hello, %s!\n", name);
}

function main() -> int {
    greet("Cryo");
    return 0;
}
```

The return type follows the parameter list, separated by `->`. If you omit it, the function returns `void`. Parameters take the form `name: Type` and may not be inferred: a parameter written without its type is refused where it is written (`E0104`). A parameter has no default value, so a call gives every argument; one written with `= value` is refused (`E0111`).

**Arguments given by name.** A call may give an argument by the name of its parameter, `name: value`. Those given in order come first, and those given by name follow in any order:

```cryo
type struct Window {
    title: string;

    resized(&this, width: i64, height: i64) -> i64 { return width * height; }
}

function open(title: string, width: i64, height: i64) -> Window { return Window { title: title }; }

function main() -> i32 {
    const window: Window = open("Notes", height: 600, width: 800);
    return (window.resized(height: 3, width: 4) - 12) as i32;
}
```

They are for functions, methods and static functions alike, and for one with type parameters; a macro's are given in the same way ([section 4.7](#47-macros)). Each parameter gets one argument: a name that no parameter has and a parameter given twice are refused (`E0215`), and so are a parameter left out (`E0216`) and an argument given in order after one given by name (`E0214`).

- The arguments are evaluated in the order the call writes them, whatever the order of the parameters.
- Of overloads, a call means those that have parameters of the names it gives, and its types choose among them as ever ([section 4.6](#46-overloading)). Where two of them would take the arguments in different orders, the call is ambiguous (`E0154`).
- A method that an implementation gives is called by the names its trait declares, whether through a value of the type, a bound or a trait object, so an implementation may call its parameters what it likes.
- A method's receiver has no name. In a call through a path, `Window::resized(&window, height: 3, width: 4)`, it comes first.
- A function type names no parameters, so a call through a function value gives its arguments in order, and so does a variant of an enum (`E0111`).

The names of a function's parameters are therefore part of what a library offers: one that gives a parameter another name breaks the calls that name it.

Functions can be recursive, and there is no forward-declaration requirement: the compiler collects every function signature in a dedicated pass before type-checking any body, so call ordering in source is irrelevant.

### 4.2 Generic Functions

Type parameters appear in angle brackets after the name. They are available throughout the signature and body.

```cryo
function identity<T>(x: T) -> T {
    return x;
}

function swap<T>(a: mut T*, b: mut T*) -> void where T: Copy {
    const temp: T = *a;
    *a = *b;
    *b = temp;
}
```

At the call site, supply the concrete type after `::` - the *turbofish*:

```cryo
function identity<T>(x: T) -> T { return x; }

function main() -> i32 {
    const n: int    = identity::<int>(42);
    const s: string = identity::<string>("hello");
    return n - 42;
}
```

The `::` is required: in an expression `<` after a name compares, so `identity<int>(42)` parses as `(identity < int) > (42)`. Where the name between the angle brackets is a type and no value, a name, path or member followed by `<Type>(arguments)` is read as the call it was meant to be and refused at its `<` (`E0111`, "type arguments in an expression are written with `::<`"), with nothing reported against the comparisons; the fix inserting the `::` is offered when that call is otherwise accepted. Values on both sides, `a < b > (c)`, stay comparisons. A written list holds at least one type: an empty `::<>`, or `<>` after a type's name, is refused (`E0104`), with the fix that deletes it.

A call with type arguments written takes the arguments its instance's parameters number, and is refused for any other count (`E0216` too few, `E0215` too many). A static call through a generic owner written bare - `String::new()`, `HashMap::new()`, its arguments defaulted or left to inference - is counted against the owner's methods of that name before its instance exists.

A call writes **all** of its type arguments or **none** of them. A type argument it leaves to inference is written `_`, which is inferred exactly as an unwritten list's arguments are, with the written ones beside it already bound:

```cryo
import std::core::convert::{ From };

function convert<T, F>(value: F) -> T where T: From<F> { return T::from(value); }

function main() -> i32 {
    const a: i64 = convert::<i64, _>(7);   // T written, F inferred from the argument
    const b: i64 = convert::<_, _>(7);     // the same as writing none
    return (a - b) as i32;
}
```

`_` stands for a whole type argument wherever a call or a path writes type arguments - a free function, a method (`some.map::<int, _>(f)`), a static method, an owner's arguments on a path (`Cell::<_>::wrap(11)`), a struct literal (`Two::<u8, _> { ... }`), a variant (`Result::Ok::<_, i64>(16)`) and a generic function or method taken as a value (`second::<i64, _>`, bound by the expected function type). A list writing fewer arguments than the callee has type parameters without a default is refused for the count (`E0307`, "`pick` has 2 type parameters, and 1 type argument is written"), with the fix that writes `, _` for each one missing. A list writing more arguments than there are type parameters is refused for the count too, and so is any list written on a function or method that has none (`plain::<i64>()`, `ns::plain::<i64>()`, `s.area::<i32>()`: "`plain` has 0 type parameters, and 1 type argument is written"). A written argument binds its parameter, so an argument of another type conflicts with it (`E0214`). A `_` that nothing infers - in a call with no arguments whose parameter its result's expected type does not name either - is refused at the `_` (`E0307`, "cannot infer the type argument `T` for `make_default`"), and so is the same call written with no type arguments at all. `_` names no type of its own: written in a declared type, a parameter's type, an impl head, a bound, or inside a type argument (`Array<_>`), it is refused where it is written (`E0307`, "the type placeholder `_` is not allowed here").

Without the turbofish the type arguments are inferred from the arguments: each argument's type is matched against its parameter's, part by part, through references, pointers, instantiations, function types, fixed arrays of the same length, or of one that a constant parameter stands for, and tuples of the same arity. With `third<T>(values: &[T; 3])` and `values: [u64; 3]`, `third(&values)` calls `third::<u64>`; with `second_of<T>(pair: (i32, T))` and `pair: (i32, u64)`, `second_of(pair)` calls `second_of::<u64>`. A tuple's positions are read in a generic body whatever its elements are: `pair.1` there is a `T`. An argument that converts to its parameter is matched as what it converts to: a fixed array or a container given for a `&Slice<T>` is the slice it becomes, so with `last_of<T>(items: &Slice<T>)`, `last_of(&values)` calls `last_of::<u64>` for `values` a `[u64; 4]` or an `Array<u64>`, as written bare, through a module, or as a static or instance method. A type parameter the arguments leave open is bound by the type expected of the call, and where a `?` or a method call takes the result apart, by the one expected of what that gives: with `get<T>(name: Str) -> Result<T, Missing>`, `const port: i64 = get("port")?;` calls `get::<i64>`, as does `const port: i64 = get("port").unwrap();`. A call that still leaves one unbound is refused: at the first argument whose type neither has its parameter's shape nor converts to it (`E0214`; `third(&four)` with `four: [u64; 4]` is not a `&[T; 3]`), and otherwise at the call, which must write the type argument (`E0307`). A type parameter a where-bound reads off another's implementation is bound by it: with `block_on<F, R>(future: F) -> R where F: Future<R>`, the `Future<R>` implementation of the argument's type gives `R`, and an argument whose type implements `Future` at no arguments at all leaves the bound unmet at the call (`E0306`, "the trait bound `i32: Future<R>` is not satisfied"). A bound that says how a parameter is called is read the same way, also where the argument is of a type parameter that has such a bound itself: with `apply<F, R>(f: F) -> R where F: (i32) -> R`, a generic function `twice<F, R>(f: F) -> R where F: (i32) -> R` calls `apply(f)`, and `R` there is its own `R`.

Each call produces a fully specialised version of the function. See [section 11.6 Monomorphisation](#116-monomorphisation).

In expression position `<` opens generic arguments **only immediately after `::`**; anywhere else it is the comparison operator. So `identity::<int>(42)`, `Array::<int>::new()`, `Pair::<int, int> { first: 1, second: 2 }`, `obj.method::<T>(x)` and `Scope::method::<T>(x)` name a specialization, while `g(LIMIT < x, MAXV > (y))` is two comparisons whatever `LIMIT` and `MAXV` are - the same text never means two things by where its names were declared. Every `::` after the arguments is an ordinary path step. Type position is unaffected: `Array<int>` in an annotation, a `where` bound or a `static match` arm, and `new Array<int>(..)`, are written as before, because a `<` after a type name is never a comparison. The functions of `Array` are written after an array type as well: `[i32]::new()` is `Array::<i32>::new()`, and `[HashMap<string, i32>]::with_capacity(4)`, `[[i32]]::new()` and `[T]::new()` in a generic body name an array of those elements. It is the library's `Array` even where a program declares another type of that name. A type of a fixed length, `[i32; 3]`, has no functions, and what is written after a value is a member, with `.` (`E0101`).

To require capabilities of `T` (such as the ability to compare it with `<`), use a `where` clause:

```cryo
function smaller<T>(a: T, b: T) -> T
    where T: Ord {
    return if (a.compare(&b) == Ordering::Less) { a } else { b };
}
```

### 4.3 Variadic Functions

The last parameter of a function may take any number of arguments of one type, written with `...` after the type:

```cryo
import std::fmt;

function total(numbers: i32...) -> i32 {
    mut sum: i32 = 0;
    for (number in numbers) { sum += number; }
    return sum;
}

function longest(first: Str, others: Str...) -> Str {
    mut found: Str = first;
    for (other in others) { if (other.length() > found.length()) { found = other; } }
    return found;
}

function main() -> i32 {
    fmt::println(f"{total(1, 2, 3)} {total()} {longest("sun", "moonlight", "star")}");   // 6 0 moonlight

    const scores: [i32] = [10, 20, 30];
    fmt::println(f"{total(...scores)}");                                                 // 60
    return 0;
}
```

In the function, `numbers` is a `&Slice<i32>`: it has a length, is looped over and is read by an index. A call puts its arguments side by side in memory of its own and lends them, so it allocates nothing, and what they own is released after the call. The function may read the values and not take them; one that keeps them takes a `[T]`.

**A list as the arguments.** `...` before the last argument gives the elements of a list where they are, without copying them: an array of either kind, a slice, and any type that implements `AsSlice`. It gives the whole list, so nothing else is given to that parameter beside it (`E0214`), and the list is still there after the call. What an iterator gives is collected into an array first.

- Methods, static functions, methods of a trait and functions with type parameters may have such a parameter, and an implementation has it where its trait does (`E0312`). It comes last, and takes no name in a call (`E0111`); the parameters before it may be given by theirs.
- `...` before an argument is refused where no parameter takes any number of them (`E0214`). It is not a way to give a list to parameters that take one argument each.
- A function that has a parameter for each argument of a call goes before one that takes any number of them. Of several that take any number, the types of the arguments choose, and among those that fit, the one with the most parameters before it.
- As a value, `total` is a `(&Slice<i32>) -> i32`. The type of a function, a closure and a function of another library have no such parameter (`E0111`).

A macro's last parameter is written in the same way, and holds an array of its own ([section 4.7](#47-macros)).

**As C has it.** A trailing `...` marks a function as variadic. The signature mirrors C's variadic calling convention, so variadic functions stay ABI-compatible with the `printf`-family at the FFI boundary.

```cryo
// An FFI declaration: a bare `...` bucket, no body.
extern "C" {
    function printf(fmt: u8*, ...) -> i32;
}
```

A user-defined variadic function names the bucket (`args...`). The compiler emits `va_start`/`va_end` around the body and binds `args` to the raw `va_list` pointer. Wrap it in a `VariadicArguments` (`std::core::variadic_arguments`, in the prelude) to read typed values without hand-rolling `va_arg`:

```cryo
function sum(count: i32, args...) -> i64 {
    mut va: VariadicArguments = VariadicArguments::new(args);
    mut total: i64 = 0;
    for (mut i: i32 = 0; i < count; i++) {
        const v: i64 = va.next();      // ![implicit]: T inferred from `v`'s type
        total += v;
    }
    return total;
}
```

`va.next::<T>()` is the explicit form; `va.next()` infers `T` from the expected type at the call site (see [section 16](#16-directives-and-attributes) on `![implicit]`). `va.as_pointer()` returns the raw `va_list` pointer for forwarding to a C `v*printf` callee - equivalently, pass the original `args` identifier.

Two limits are inherited from C varargs and no wrapper can remove them:

- **Not count-safe.** Nothing records how many arguments were passed or their types; the callee must learn that out of band (a format string, a leading count, a sentinel).
- **Only the C-promoted scalar set crosses.** A C variadic callee reads each argument as an `int`-or-wider integer, a `double` or a pointer, so `VariadicArgument` is implemented only for `i32`, `u32`, `i64`, `u64`, `f64` and `string`; `va.next::<i8>()` is a compile error - read it as `i32` and narrow. Pass `i64`-typed values when reading with `next::<i64>()`.

A call checks the arguments it passes past the callee's declared parameters: each must have a type that implements `VariadicArgument`, or be a pointer. Any other value is refused (E0306, ``the trait bound `Str: VariadicArgument` is not satisfied``), because nothing records its type and the callee would read it back as other bytes - an aggregate such as `Str` or `String`, and a scalar narrower than those (`i8`, `u16`, `boolean`, `char`, `f32`), which the call does not widen. Convert a scalar first (`port as u32`, `ratio as f64`); write an aggregate with an f-string, or pass its pointer and length to a `%.*s` conversion. A type parameter is accepted when a bound in scope gives it `VariadicArgument`:

```cryo
function show<T>(value: T) -> string where T: VariadicArgument {
    return fmt::format("%lld", value);   // accepted: T is bounded
}

const view: Str = Str::new("hello world").byte_substring(0, 5);
fmt::format("[%s]", view);                       // error[E0306]: `Str: VariadicArgument`
fmt::format("[%.*s]", view.length() as i32, view.as_pointer());   // accepted
```

### 4.4 Extern Functions

`extern` declares a function whose body is provided by the linker, typically a C library symbol. One function is declared on its own, with or without the `"C"` linkage written; several are declared together in an `extern "C"` block.

```cryo
extern function abs(value: int) -> int;
extern "C" function toupper(c: int) -> int;

extern "C" {
    function puts(s: string) -> int;
    function atoi(s: string) -> int;
}

function main() -> int {
    if (abs(-3) != 3 || toupper(97) != 65 || atoi("12") != 12) { return 1; }
    return 0;
}
```

See [section 17](#17-foreign-function-interface) for full FFI semantics, including `extern "C" { ... }` blocks and the `extern module c := "C" { #include <header.h> }` form.

### 4.5 Intrinsic Functions

`intrinsic function` declares a function that the compiler lowers directly to LLVM IR rather than emitting a real call. The standard library uses intrinsics for primitives such as pointer reads and writes, bit operations, atomics, float operations, and the panic mechanism. An intrinsic is claimed by the name it is declared under, from a table the compiler fixes; a name the table does not hold is refused where it is declared (`E0367`), since a function defined in C is declared in an `extern "C"` block. Its directives are read as any function's are ([section 16](#16-directives-and-attributes)).

```cryo
import std::core::intrinsics::{ Location };

intrinsic function ptr_diff(a: void*, b: void*) -> i64;
intrinsic function popcount64(value: u64) -> u32;
intrinsic function sqrt64(value: f64) -> f64;
intrinsic function panic(message: string, loc: Location) -> never;
```

`printf`, `print`, `println`, `eprint` and `eprintln` are *not* intrinsics - they are ordinary functions in `std::fmt`. C library functions such as `memcpy` and `strlen` are `extern "C"` declarations in `std::ffi::libc`; `std::core::intrinsics` also declares C's `malloc`, `realloc` and `free` that way.

The intrinsics module, `std::core::intrinsics`, is not in the prelude. Reach an intrinsic by path after importing the module (`import std::core::intrinsics;`, then `intrinsics::malloc(64)`), or import it by name (`import std::core::intrinsics::{ malloc, free };`). The complete list is the file [`stdlib/core/intrinsics.cryo`](../stdlib/core/intrinsics.cryo). User code does not typically declare its own intrinsics; they are a contract between the standard library and the compiler.

A place in the source is the value of the intrinsic function `location()`, a `Location` (both declared in `std::core::intrinsics`). `panic`, `assert` and the testing framework use it to report where a failure happened without the caller passing the place by hand:

```cryo
type struct Location {
    file(&this) -> string;     // the source file, as the build was given it
    line(&this) -> u32;        // from 1
    column(&this) -> u32;      // from 1
    function(&this) -> string; // the readable qualified name of the enclosing function
}
```

A file of the standard library is named `stdlib/` followed by its path below the stdlib's root (`stdlib/core/option.cryo`), wherever the stdlib lives, so the stdlib's compiled code is the same in every installation.

Only the compiler makes a `Location`: its fields are private, so a program reads a place through these methods and cannot build one or change one (E0353).

Each call answers the place it is written: the line and column of the call itself, and the function it is written in, named by its qualified path (`App::Main::main`, `App::Main::Probe::own`), never by its linker symbol. Two calls on one line answer two columns. Code the compiler moves into a function of its own is named for the function it is written in: a lambda's or a closure's body names the enclosing function, an `async function`'s body the async function, and every specialization of a generic function or method the generic as written (`App::Main::Holder::at`).

```cryo
import std::fmt;
import std::core::intrinsics;

function main() -> i32 {
    const here: intrinsics::Location = intrinsics::location();
    fmt::println(f"{here.file()}:{here.line()}:{here.column()} in {here.function()}");
    return 0;
}
```

Inside a function marked `![caller_location]`, `location()` is instead the place of the call to that function: every call passes the address of its own `Location` as a hidden trailing argument, and a call made from inside another `![caller_location]` function passes on the one it was given, so a chain of them reports the first call outside the chain - its file, line, column and function. A lambda written in such a body is a function of its own and not `![caller_location]`: a place made in it is its own.  The standard library's index bounds check is marked this way, so an out-of-range `xs[i]` reports the line of the `xs[i]`, and so are `Option`'s `unwrap`, `unwrap_pointer` and `expect` and `Result`'s `unwrap`, `expect`, `unwrap_err` and `expect_err`, and the prelude's `assert`, `unreachable` and `todo`, so their panic names the line that called them.  So is every other public function and method of the standard library that panics on an argument it was given - an index, a range or a position out of bounds, a zero size, step or capacity, an alignment that is not a power of two, a range whose low end is not below its high end, or arithmetic on a `Duration` or an `Instant` that leaves its range: `Array`'s `insert` and `remove`, `Layout::new`, `cmp::clamp`, `Iterator`'s `step_by`, `RandomSource`'s `next_range` and `d1 + d2` among them.  Such a function cannot be taken as a value (E0151), by its name, its path, or a static method's path: a call through the value would have no location to pass.  The type check refuses it, so `cryo check` and the editor report it.  The directive is refused on a variadic function or method (E0151): the hidden argument follows the written ones, and a variadic call's written arguments have no fixed end.  In an `async` function or method it is the place of the call that made the future, wherever the future is awaited or spawned: the future keeps it.  On a trait method it marks the default body: each implementation that takes the default takes its caller's location with it, and one that writes the method itself marks its own method or does not.  A call through a trait object is of the trait's method, so it passes its place where that one is marked, whatever the implementation behind the object writes; where only the implementation's own is marked, `location()` in it is the place the method is declared at.  A trait method with no default body has no body to mark, so the directive is refused there (E0151).

```cryo
import std::core::intrinsics;

![caller_location]
function expect_positive(n: i64) -> i64 {
    if (n <= 0) {
        panic("expected a positive number", intrinsics::location());
    }
    return n;
}

function main() -> i32 {
    expect_positive(-1);   // panics reporting this line
    return 0;
}
```

`panic` takes the place as a `Location`, `panic(message, intrinsics::location())`, and a panic's report names all of it in its first line: `panicked at <file>:<line>:<column> in <function>: <message>`, here the file, line and column of `expect_positive(-1)` and the qualified name of `main`.  The checks the compiler inserts (division by zero, a `match` with no arm for its value, an out-of-range index) report their place the same way.  A place with no column leaves it out, and one with no function leaves out `in ...`. In code a macro pasted, the place is the call of the macro that the program writes, and `<function>` goes on to say which macro's code it is and the line there: ``main, from macro `check` at src/tools.cryo:4:9``; `location().function()` answers the same.  Code that is handed to a macro is the caller's: its place is its own line, wherever the macro puts it.

### 4.6 Overloading

A function name may be declared more than once with different parameter types. A call selects the one overload its arguments fit; there is no ranking among overloads that fit equally, and no implicit conversion makes an argument fit.

```cryo
function conv(x: i32) -> i32 { return 32; }
function conv(x: i64) -> i32 { return 64; }
function conv(x: f64) -> i32 { return 2; }

const a: i32 = conv(1);          // conv(i32): an integer literal is i32 here
const b: i32 = conv(1 as i64);   // conv(i64)
const c: i32 = conv(1.5);        // conv(f64): a float literal is f64 here

const s: i16 = 1 as i16;
const d: i32 = conv(s);          // error[E0214]: no overload of `conv` accepts these arguments
```

An untyped literal argument takes one fixed type where the overloads differ in that parameter: an integer literal is `i32` and a float literal is `f64`, the same defaults a literal takes anywhere else. Write the type you mean with `as` (`conv(1 as i64)`). A qualified call (`Json::conv(1)`) selects among that module's overloads the same way.

A non-generic overload does not win over a generic one by being non-generic, and no generic overload wins over another. A call both accept is ambiguous (`E0154`), and so is a call two generic overloads of its arity accept (with `pick<T>(a: T, b: i32)` and `pick<U>(a: i32, b: U)`, `pick(x, x)` for an `x: i32`); a call none accepts is `E0214`. A generic function whose `where` clause the arguments fail does not accept them. A call only the generic function accepts calls it, whichever of the two is declared first and whether the call is bare or through a module path. A written type argument names a generic function: the only one of the call's arity, or among several the one the written arguments and the call's arguments fit, so with `pick<T>(a: T, b: i32)` and `pick<U>(a: boolean, b: U)`, `pick::<i64>(true, s)` calls the second. Two that both fit are ambiguous (`E0154`), as the same call without them is: with `pick<T>(a: T, b: i32)` and `pick<U>(a: i32, b: U)`, `pick::<i32>(x, x)` is refused. With one generic and one non-generic function:

```cryo
function same<U>(u: U) -> i32 { return 1; }
function same(u: i32) -> i32 { return 2; }

const x: i32 = 7;
const a: i32 = same(x);          // error[E0154]: `same` is ambiguous
const b: i32 = same::<i32>(x);   // the generic function
const c: i32 = same("seven");    // the generic function: only it accepts a `string`
```

An overloaded name used as a value without a call is picked by its expected function type ([section 2.5](#25-function-types)).

Overloads may differ in visibility. The one a call or an expected type selects is asked whether it is visible, once it is selected: a call that means a `private` overload of another module is refused (`E0353`), and never goes to a public one instead.

### 4.7 Macros

A **macro** writes code where it is called. It is declared, exported and imported like a function, and a call has a `!` between its name and what it is given:

```cryo
import std::fmt;

macro repeated(times: i32, body: #block) {
    for (_ in 0..times) { $body; }
}

macro largest<T>(a: T, b: T) where T: Ord {
    if (a > b) { a } else { b }
}

function main() -> i32 {
    mut steps: i32 = 0;
    repeated!(3, { steps += 2; });              // the block is pasted in the loop
    const most: i32 = largest!(steps, 4);       // a value: the macro's last line
    fmt::println(f"{most}");
    return most - 6;
}
```

A function does for most things and is the first choice. A macro is for what a function cannot do: take code and decide how often it runs, return from the function around the call, show how what it was given is written, or write code that differs with the fields or the type of a value.

**The `!`.** It tells a macro's call from a function's where the call is read, and stands before any type arguments, `largest!::<i64>(a, b)`. A macro called without one, and anything else called with one, is refused with the fix (`E0111`), and a name with a `!` that no macro has is not looked for among functions (`E0202`). A declaration, an import and an export name the macro without it. The arguments are in parentheses (`E0100`).

**What a parameter takes.**

| The parameter's type | Is given | Stands for it in the macro |
|---|---|---|
| any type, `i32`, `&T` | a value of that type, which may be a block that gives one ([section 6.13](#613-blocks-that-give-a-value)) | its name, a variable |
| `#expression` | an expression | `$name` |
| `#block` | statements in braces, `{ ... }` | `$name` |
| `#block(i32, i32)` | a block that is given values, `(column, row) { ... }` | `$name(x, y)` |
| `#loop`, `#loop(i32)` | a block that is the body of a loop of the macro | `$name`, `$name(x)` |
| `#type` | a type | `$name` |

A value is worked out once, in the order the call is written, before the macro's code. What it borrows of a value that nothing names lives until the macro's code ends, as it lives until a function that is given it returns: with `macro show(text: &String)`, `show!(&greeting())` is good in all of the code, and what `greeting()` gave is released where the code ends or is left. So the macro may not give a borrow of it (`E0460`), nor of a local its own code declares (`E0455`). Code is worked out wherever the macro pastes it: as often as that is, or never. The name of such a parameter without `$` is the code itself, which may be asked how it is written ([section 3.3](#33-looking-at-the-program)). The last parameter, written `values: T...`, takes any number of arguments.

**A path that begins with a type.** A `#type` stands wherever the name of the type would: before `::` and before the braces of a struct literal too, in a value, a pattern, a `new` and the length of an array.

```cryo
type struct Point { x: i32; const SIDES: i32 = 3; static new() -> Point { return Point { x: 7 }; } }
type enum Color { Red; Mixed(i32); }

macro total(T: #type) {
    {
        const values: [i32; $T::SIDES] = [1, 2, 3];
        $T::new().x + $T { x: 4 }.x + values[2]
    }
}
macro amount(T: #type, color: #expression) { match ($color) { $T::Mixed(n) => { n } _ => { 0 } } }

function main() -> i32 { return total!(Point) + amount!(Color, Color::Mixed(6)) - 20; }
```

The type is the one the call gives, with its arguments: `$T::new(3)` for `Held<i32>` is `Held::<i32>::new(3)`, and a list `[i32]` is `Array<i32>`. A generic type given without its arguments takes them as its name does: with `Held` given, `$T<i32>` is `Held<i32>`, `$T::<i32> { value: 3 }` is a literal of it, and `new $T<i32>` makes one. Arguments for a type that has none, that has them already, or that takes another number of them are refused where the `$` is (`E0307`). A pattern names the enum alone, as every pattern does. What the type does not have is refused at the call, by the name of the type (`E0233`, `E0201`, `E0204`, `E0406`). In a body, a type that a `#const` or a `#for` names begins a path in the same way; the name of a type, a text, begins none there (`E0200`), and does in what code declares. `T::new()` without the `$` is refused (`E0203`): `T` is a value while compiling, and only a type parameter, `macro total<T>()`, is written so.

Arguments are given in order and then by name, `retry!(3, body: { ... })`, the named ones in any order (`E0214`, `E0215`, `E0216`). They are given by name to a function as well ([section 4.1](#41-function-declarations)). An argument given as a block that names its values or as a type, and a comma after the last argument, belong to a macro's call alone (`E0111`).

**What the code means.** The names in a macro's body are resolved in the macro's own module, once, so a macro may use what is private there, wherever it is called. Code the caller gives means what it does where the caller wrote it. No name in the macro's code is the caller's, and in a body none of its own is seen by the caller, so neither has to avoid the other's. The name of the macro itself is the one the module declares or imports, whatever the locals of the function are.

**The value of a call** is the macro's last line, written without its `;`. A macro declares no return type.

Where that value is a constant and nothing but constants are declared before it, the call is a constant too: it may be the length of an array, the value of an enum's variant or the value of a `const`, as the code would be if it were written there. The same goes for code that a function gives and for what `#if` chooses:

```cryo
macro padded(size: i32) { const block: i32 = 8; (size + block - 1) / block * block }

type struct Packet { header: [u8; padded!(5)]; body: [u8; padded!(20)]; }
type enum Room { Small = padded!(1); Large = padded!(100); }

function main() -> i32 { return sizeof(Packet) as i32 + Room::Large as i32 - 136; }
```

A value given to a parameter with a type is a constant of that type, so an operation on it is computed in that type.

**Type parameters.** A macro may have type parameters and a `where` clause. A call's type arguments are found from what it gives, or written, and held to the bounds as a function's are (`E0214`, `E0306`, `E0307`). In the pasted code each parameter is the type that call gives it.

**Blocks that are given values.**

```cryo
import std::fmt;

macro each_cell(columns: i32, rows: i32, body: #loop(i32, i32)) {
    for (row in 0..rows) {
        for (column in 0..columns) { $body(column, row); }
    }
}

function main() -> i32 {
    mut seen: i32 = 0;
    each_cell!(3, 2, (column, row) {
        if (column == 1) { continue; }          // the next cell
        seen += column + row;
    });
    return seen - 6;
}
```

The caller names the values before the block, or leaves one unread with `_`. Each value is worked out once for each paste, in order, as the type the macro says (`E0200`), and the names are as many as the values (`E0214`, `E0215`, `E0216`). Code handed on to another macro, `$body` where a parameter takes code, is of the kind that parameter takes and is given as many values (`E0214`).

**Any number of arguments.** The last parameter of a macro may take every argument that is left. Its type is what each of them is, with `...` after it:

```cryo
import std::fmt;

macro show(level: string, values: #expression...) {
    fmt::println(f"[{level}] {values.length()}");
    #for (value in values) { fmt::println(f"  {value.text()} = {$value}"); }
}

macro largest_of<T>(first: T, others: T...) where T: Ord {
    mut most: T = first;
    for (other in others) { if (other > most) { most = other; } }
    most
}

function main() -> i32 {
    const score: i32 = 7;
    show!("info", score, score * 2);
    return largest_of!(1, score, 3) - 7;
}
```

Given no argument, it is an empty list. They are given in order, after what the other parameters take, and not by name (`E0111`); a call that lacks one of the others is refused (`E0216`), and each argument is held to the type or the kind of code (`E0214`). Where code is taken, the name is the list of its pieces, which has `length()` and is read by index, `values[0]`, while compiling: `#for` pastes each where it writes `$value`. An item of code that takes a block is handed on to another macro as a block, `run!({ $body })`. Where values are taken, each is worked out once, in order, before the macro's code, and the name is an array of them, `[T]`, that the macro owns. Code that runs while compiling may read it where every one of them is known then (`E0650`). A macro of the same name that takes exactly as many arguments as a call gives is called before one that takes any number. `this` is one value, no parameter follows one that takes what is left, and a function takes no `...` of this kind: it takes a `&Slice<T>` (`E0111`).

**Declaring with a macro.** A macro whose code is declarations is called among the declarations of a file, with a `;`, and what it declares is the file's:

```cryo
type trait Named { name(&this) -> string; }

macro counter(name: string, start: i32) {
    mut ($name): i32 = start;

    function ($"next_" + name)() -> i32 {
        ($name) += 1;
        return ($name);
    }
}

macro named(T: #type, body: #block) {
    implement trait Named for $T { name(&this) -> string { return T.text(); } }
    $body;
}

counter!("tickets", 40);
named!(i32, { const FIRST: i32 = 1; });

function main() -> i32 {
    next_tickets();
    return next_tickets() - 42 + FIRST.name().length() as i32 - 3;
}
```

Its functions, types and globals are visible to the whole file and to the files that import it, as any others, and are declared in the file that calls the macro. A second call declares them again, which is refused where the names are the same (`E0205`, `E0206`), so a macro that is called more than once is given a name to make them of. The names it uses still mean what they do where the macro is written, private ones included, and those of a block it is given mean what they do where the caller wrote them. A value the macro is given is worked out while compiling, once, and is a constant in what the macro declares (`E0651`).

A macro whose code is members, `name: T;`, methods or the variants of an enum, is called in the braces of a type, a trait, an `implement` block or an `extern` block in the same way ([section 3.4](#34-repeating-code) has the rules).

**A macro of a function.** A function may declare a macro among its statements, for what it alone repeats. The code of that macro is part of the function: it reads and changes the locals declared before it, and uses the function's type parameters and `this`.

```cryo
function parse(text: string) -> i32 {
    const bytes: &Slice<u8> = text.as_bytes();
    mut at: i64 = 0;
    macro next_is(wanted: u8) { at < bytes.length() && bytes[at] == wanted }
    macro digits() {
        {
            mut value: i32 = 0;
            while (at < bytes.length() && bytes[at] >= '0' as u8 && bytes[at] <= '9' as u8) {
                value = value * 10 + (bytes[at] - '0' as u8) as i32;
                at += 1;
            }
            value
        }
    }

    mut total: i32 = digits!();
    while (next_is!('+' as u8)) {
        at += 1;
        total += digits!();
    }
    return total;
}

function main() -> i32 { return parse("12+30+4") - 46; }
```

It is there for the statements that follow it in its block, and for no others (`E0202`): not before it, not after the block and not in another function. What is declared after it is not seen by its code (`E0201`), and neither is a local that a call of it finds beside itself: a name means what it does where the macro is written. It has the name of no local of the same block (`E0205`), while one in an inner block may have it, since a macro and a value are told apart by the `!`. A macro of an inner block is called before one of an outer block or of the file that takes as many arguments, and several may share a name as those of a file do. An attribute is declared outside every function (`E0111`).

**A name that is put together.** The macro of a call may be named by `$` ([section 3.4](#34-repeating-code)), in a body, among declarations and among members:

```cryo
import std::fmt;

macro check_low(value: i32) { value >= 0 }
macro check_high(value: i32) { value <= 100 }

function is_valid(value: i32) -> boolean {
    #for (end in ["low", "high"]) {
        if (!($"check_" + end)!(value)) { return false; }
    }
    return true;
}

function main() -> i32 { return if (is_valid(40) && !is_valid(140)) { 0 } else { 1 }; }
```

The name finds the macros that a written one would find there, those of the function too, and is refused as a written one is: where no macro has it (`E0202`), and where it is that of a function, which is called without the `!` (`E0111`).

**Arguments that are chosen and repeated.** Among what a macro is given, `#if` chooses and `#for` repeats, as among the elements of an array. What they give is counted, named and matched to the parameters as though it were written there, and may be code, a type or an argument by name:

```cryo
macro total(values: #expression...) { { mut sum: i32 = 0; #for (value in values) { sum += $value; } sum } }
macro area(width: i32, height: i32) { width * height }

type struct Prices { bread: i32; milk: i32; name: string; }

const IS_WIDE: boolean = true;

function main() -> i32 {
    const prices: Prices = Prices { bread: 3, milk: 2, name: "today" };
    const sum: i32 = total!(#for (field in fields_of(Prices)) { #if (field.type.is(#type i32)) { prices.$field } }, 10);
    return sum * area!(#if (IS_WIDE) { width: 4, height: 1 } #else { 1, 1 }) - 60;
}
```

Too many or too few are refused as they are for any call (`E0215`, `E0216`), with a note that says which pass of the `#for` the argument is from. A function takes the arguments that are written (`E0111`), and so does an attribute (`E0120`).

**Leaving.** What leads out of a macro's call depends on who wrote it:

| Written | In code the caller gives | In the macro's own code |
|---|---|---|
| `return value;` | returns from the caller's function | refused (`E0111`): the macro gives its last line |
| `#return value;` | | returns from the function the macro is called in |
| `break`, `continue` in a `#block` | of the loop around the call | of a loop of the macro |
| `break`, `continue` in a `#loop` | `continue` goes on to the next time the macro's loop runs, `break` leaves the outermost loop of the macro around it | of a loop of the macro |

A caller's block awaits as it reads, too. A `#loop` is pasted in a loop (`E0400`). Neither `return` nor `#return` leaves a function from inside a lambda the code is pasted in (`E0111`).

**Called on a value.** A macro whose first parameter is named `this` may also be called on a value: `player.scaled!(2)` is the call `scaled!(player, 2)`.

```cryo
type struct Player { score: i32; }

macro scaled(this: &Player, times: i32) { this.score * times }

function main() -> i32 {
    const player: Player = Player { score: 4 };
    return player.scaled!(2) - 8;
}
```

The value is given to `this`, borrowed where that is a reference, and the rest is given as in any call of a macro. `this` has a written type, since a macro belongs to no type; it takes a value, not code; and no other parameter is named `this` (`E0111`). A member of the value's type may have the macro's name, a method or a field that holds a function: `player.scaled(2)` is always the member, and `player.scaled!(2)` always the macro, so no macro, declared or imported, changes what a call of a member does.

**Macros of one name.** Macros share the names of functions, and a macro and a function of one module do not have the same name (`E0205`). Macros of a module may share one: a call means those that take as many arguments, by the names it gives them by (`E0215`, `E0216`). Where that is one, it is called as a macro with a name of its own is. Where it is several, the types of the values choose among them by the rules for overloaded functions ([section 4.6](#46-overloading)) (`E0154`, `E0214`), and one the caller may not call is refused, never passed over for another (`E0353`). Two that have as many parameters take the same code in the same places, by the same names (`E0205`), and differ in the types of the values they take (`E0206`). On a value, those whose first parameter is `this` are the ones the call may mean, and whether each takes the value itself or a reference to it does not choose between them.

**A macro that calls itself** ends by an `#if` ([section 3.2](#32-choosing-code)). Macros that paste each other without end are refused (`E0323`).

**Errors and panics.** An error in the code a macro pastes is reported at the call the program writes, with a note that shows the line in the macro and one for each call between the two, and what the call gives that line is marked in the call. An error in code the call gives is reported where that is written, and where the error is of the whole of it, a note shows where the macro uses it. A value of the wrong type that a macro's call gives is shown with the macro's last line, which gives it. What a macro's own code is warned of is shown in the macro, once, with a note of a call. A value that must be used and that a call gives is dropped by whoever writes the call, so `W0017` is reported at each such call. A panic in a macro's code, and `location()` written there, give the line of the call and name the macro and its own line after the function ([section 4.5](#45-intrinsic-functions)). A macro refuses what it cannot use with a message of its own, `#error` ([section 3.2](#32-choosing-code)).

**Seeing what a call becomes.** `cryo expand` prints a file with its calls filled in ([section 24.1](#241-commands)). A debugger is shown a macro as a function whose code stands in line at the call: it steps into the macro's own lines or over them, stops at the macro by its name or at a line of it, and shows the code a call gives in the function that wrote it.

#### Macros a Library Offers

A macro of a library runs its code in the program that calls it, so what a new version of the library may change needs saying. The library's version says it, as for everything else a library offers ([section 23.5](#235-dependencies)).

**What a version promises.** Until the next version that may break a program, for each macro the library lets other packages name:

- its name and where it is imported from;
- every call that is accepted. The names of its parameters are part of that, since a call may give arguments by name, and so are their order, the kind of code each takes, the bounds of its type parameters, and whether it may be called on a value;
- the type of what a call gives, and what the documentation says the call does: how often and in what order it runs the code it is given, and whether it may return from the caller's function.

A new version may take more: another macro of the same name for a call that was refused before, or a bound left out. A macro that refuses a call it accepted, with an `#error` of its own as much as by its parameters, breaks the programs that make it.

**What it does not promise.** The code a macro writes is the library's own business, as the body of a function is: which functions it calls, what `cryo expand` prints, and the wording of its errors. What it writes may name what is `private` or `internal` in the library, so a macro never makes a helper public, and the helper may change with the macro.

The private and the internal fields of a library's types are not promised either, although `fields_of` lists them: code that goes through the fields of another package's type is to expect fields it has not seen.

**What its documentation says.** What a caller cannot see from the call: whether a block runs more than once or not at all, whether the macro returns from the function around it, and, where its code runs while compiling, which files, programs or hosts it reaches.

**What it may reach while compiling.** Code a library runs while compiling runs on the machine that builds the program, with all that whoever builds may do ([section 3.1](#31-running-code-while-compiling)). Building a program is trusting the packages it depends on, as running it is ([section 23.5](#235-dependencies)).

---

## 5. Operators

### 5.1 Arithmetic

| Operator            | Description                             |
| ------------------- | --------------------------------------- |
| `+` `-` `*` `/` `%` | Add, subtract, multiply, divide, modulo |
| `-` (unary)         | Negation                                |
| `++` `--`           | Pre/postfix increment, decrement        |

Integer division truncates toward zero. The prefix forms `++x`, `--x` evaluate to the new value; the postfix forms `x++`, `x--` evaluate to the old value (C semantics).

**Overflow.** An integer `+`, `-`, `*`, unary `-`, `++` or `--` (and the compound `+=`, `-=`, `*=`) *overflows* when its true result is outside its type's range, for signed and unsigned types alike. A compound assignment's type is its target's, since the target holds the right side's type: with `b: i16` and `x: u8`, `b += x` overflows where `b + x` is outside `i16`'s range, whatever `x`'s width and sign. What an overflow does is the build profile's `overflow_checks`:

- **Checked** (`overflow_checks = true`, the `debug` profile's default): the program panics, naming the operation - `attempt to add with overflow`, `attempt to subtract with overflow`, `attempt to multiply with overflow`, `attempt to negate with overflow` - at the operator's place.
- **Wrapping** (`overflow_checks = false`, the `release` profile's default and every other profile's): the result is the true result reduced modulo 2<sup>N</sup> for an N-bit type, two's complement. This is a defined result, never undefined behavior.

```cryo
function next_after(x: i32) -> i32 {
    return x + 1;   // with x == i32::MAX - debug: a panic, "attempt to add with overflow"; release: -2147483648
}
```

The optimization level has no part in it: a profile names its own setting in its table, and the command line's `--overflow-checks=on` or `--overflow-checks=off` overrides the profile for one build.

```toml
[profile.release]
overflow_checks = true
```

Code that means to wrap says so, and wraps in every profile: each integer type has `wrapping_add`, `wrapping_subtract`, `wrapping_multiply`, `wrapping_negate` and `wrapping_power`. The methods that compute as the operators do overflow as they do: `power` as `*`, and a signed type's `abs` as unary `-`, so `i32::MIN.abs()` panics where checks are on and is `i32::MIN` where they are off. Code that must detect overflow asks `checked_add`, `checked_subtract`, `checked_multiply`, `checked_power` and `checked_abs` (`None` where the true result does not fit), `overflowing_add` and its kin (a `Pair`: the wrapped result `first`, and whether it wrapped `second`), or clamps with `saturating_add` and its kin. There is no automatic widening; `as` between integer types truncates or extends and never overflows.

**Division and remainder** by zero panic in every profile (`attempt to divide by zero`), as do the signed `MIN / -1` and `MIN % -1`, whose quotient is one past the type's maximum (`attempt to divide with overflow`). A divisor the compiler can see is neither zero nor `-1` costs nothing at run time. Floating-point division is never checked: it gives an infinity or a NaN.

**A constant expression that overflows is refused** in every profile (`E0465`): an integer `+`, `-`, `*`, `/` or unary `-` whose operands are compile-time integers - literals, module constants, type constants such as `i32::MAX`, local `const` bindings initialized with compile-time integers, and expressions of them - and whose true result its type does not hold would overflow whenever it ran. A local `const` is the binding its scope gives the name, so an inner block's `const` shadows an outer one; a `mut` local and a parameter are not constants, and their arithmetic is checked as it runs. The refusal names the value, and helps with a type that holds it and with the wrapping method:

```cryo
const SMALL: u8 = 200;
const SUM: u8 = SMALL + 100;      // error[E0465]: its value is 300, which `u8` does not hold
const WIDE: u16 = (SMALL as u16) + 100;
const WRAPPED: u8 = SMALL.wrapping_add(100);
```

A constant `MIN % -1` is refused the same way (`E0465`) though its value, 0, fits: the remainder is computed by a division whose quotient its type does not hold, so it panics whenever it runs, in every profile. The help computes it in the next wider type, `(i32::MIN as i64) % -1`.

An array size is a constant expression computed in its operands' types too, so `[u8; SMALL * 2]` is refused the same way, with help that computes it in `u16`. An overflow inside a larger constant expression is refused where it happens, once: an expression on a refused constant, and an array it sizes, report nothing more. A negated literal is one literal, so `-128` as an `i8` holds; and an expression made only of literals stored in a typed place is its exact value, judged whole by the literal rule (`E0010`).

### 5.2 Comparison

| Operator          | Description                                                                           |
| ----------------- | ------------------------------------------------------------------------------------- |
| `==` `!=`         | Equal / not equal                                                                     |
| `<` `>` `<=` `>=` | Ordering comparisons                                                                  |
| `<=>`             | Three-way comparison (spaceship); yields an `Ordering` (`Less` / `Equal` / `Greater`) |

Comparison operators return `boolean`. On numeric types and pointers they emit native instructions; on user-defined types that implement `Eq`/`Ord` they are **overloaded** - `a == b` becomes `a.equals(&b)` and `a < b` becomes `a.compare(&b).is_less()` (see operator overloading, [section 10.6](#106-operator-overloading)). The two sides of `==` and `!=` are one type, so the right operand is typed with the left operand's type as its expected type, as an initializer is with its declared type: with `opt: Option<i64>`, `opt == Option::Some(4)` builds an `Option<i64>` and `r == Result::Ok(1)` infers `r`'s error type. A pointer or a reference on the left sets no expectation. Two `string`s compare their text, by `string`'s own `Eq` and `Ord`: `"abc" < "abd"` is true, in a generic body as anywhere.

**Unrelated types are not compared.** Two values of different enum types, or two pointers neither of which converts to the other, are refused (E0200) by every comparison operator. An enum compares its discriminant, so `A::Z == B::W` would otherwise answer by variant position; two pointers to unrelated structs never hold the same address. A pointer still compares with `null`, with a `void*`, and with a pointer it converts to (`T*` with `const T*`):

```cryo
type enum A { X; Z; }
type enum B { Y; W; }

const same: boolean = A::Z == B::W;   // error[E0200]: cannot compare `A` with `B`
```

**A reference is not compared with a plain value.** When one operand is a reference and the other is a number, `boolean`, `char`, string or enum, the comparison is refused (E0229) - the same rule arithmetic follows, where `x % 2` with `x: &int` is already an error. Dereference explicitly:

```cryo
function is_seven(x: &i32) -> boolean {
    return x == 7;     // error[E0229]: a reference compared with a value
    return *x == 7;    // compares the value x refers to
}
```

The alternative - quietly dereferencing - was rejected because the comparison did not previously dereference: it compared the reference's *address* with `7`, which compiled and was silently false. Refusing it makes the one meaning explicit at the call site. What stays allowed: two references compared with each other, and a reference compared with `null`. Two references compare the values they refer to, by the referent's implementation of the operator's trait - `Eq` for `==` and `!=`, `Ord` for `<`, `>`, `<=` and `>=` - whatever kind of type it is, so `a == b` on two `&i64` is `a.equals(b)` and always agrees with it. When the referent does not implement the trait, the comparison is refused (E0229): two references never compare their addresses, since `a == b` reads as a comparison of values and an order of two addresses says nothing about them. The help writes what the program can mean. A referent whose own operator compares it is shown its values compared (`*a == *b`, `*a < *b`); a float, which has `Eq` but no total order, is shown its values compared and `total_compare` for an ordering. A user type is told to implement the trait, and beside `==` and `!=` is also shown its addresses compared, both references converted to pointers (`(a as T*) == (b as T*)`); any other referent is shown its addresses:

```cryo
const four: i64 = 4;
const other_four: i64 = 4;
const same: boolean = &four == &other_four;     // true: 4 equals 4, at two addresses

type struct Plain { value: i64; }

function same_place(a: &Plain, b: &Plain) -> boolean {
    return a == b;                            // error[E0229]: `Plain` does not implement `Eq`
    return (a as Plain*) == (b as Plain*);    // compares the addresses
}

function earlier(a: &f64, b: &f64) -> boolean {
    return a < b;      // error[E0229]: `f64` does not implement `Ord`
    return *a < *b;    // compares the values
}
```

**A reference is not compared with a pointer or a function.** Two references compare values and a pointer compares addresses, so `r == p` would have to pick one; it is refused (E0229) and the help writes both out. `*r == *p` compares the values. `(r as T*) == p` compares the addresses: a `&T` converts to a `T*`, and the pointers then compare as pointers do. A reference beside a function value is refused the same way; where it refers to a function, `*r == f` compares that function:

```cryo
function holds(r: &Point, p: Point*) -> boolean {
    return r == p;                 // error[E0229]: cannot compare `&Point` with `Point*`
    return *r == *p;               // the values
    return (r as Point*) == p;     // the addresses
}
```

**A value is not compared with a pointer or a function.** A struct, enum, number, boolean or other value has no address to compare, so beside a pointer, a function or `null` it is refused (E0229). The help writes the comparison the program can mean: beside a pointer to its own type, the value compared with the one the pointer points to (`v == *p`, where the type compares) and its address (`(&v as T*) == p`, where it is a place); beside a `void*`, its address; beside `null`, which a value never is, nothing - the comparison always answers the same and is removed. A function compares only with a function or `null`:

```cryo
function check(n: i64, p: i64*, f: () -> void) -> boolean {
    return n == p;                  // error[E0229]: cannot compare `i32` with `i32*`
    return n == *p;                 // the values
    return (&n as i64*) == p;       // the addresses
    return n == f;                  // error[E0229]: Cannot compare Int and Function
}
```

### 5.3 Logical

| Operator | Description                    |
| -------- | ------------------------------ |
| `&&`     | Logical AND (short-circuiting) |
| `\|\|`   | Logical OR (short-circuiting)  |
| `!`      | Logical NOT (unary)            |

### 5.4 Bitwise

| Operator     | Description                                                    |
| ------------ | -------------------------------------------------------------- |
| `&` `\|` `^` | AND / OR / XOR                                                 |
| `~`          | Bitwise NOT (unary)                                            |
| `<<` `>>`    | Left / right shift (arithmetic on signed, logical on unsigned) |

**A shift amount must be less than the width.** `x << n` and `x >> n` with `n` at or above the bit width of `x`'s type panic, in every build, with `shift amount <n> is not less than the width <w>`, and with a negative `n` they panic with `shift amount <n> is negative`; such a shift has no meaningful result. A constant amount below the width costs nothing at run time, and a constant amount out of range, or negative, is refused at compile time (`E0464`). An amount in range shifts at the width of `x`'s type whatever the amount's own type: with `b: u8` and `n: i64` holding 7, `b << n` is the `u8` `b` shifted by 7, its bits past the eighth gone.

Dividing the least value of a signed type by -1 (`i32::MIN / -1`, and `%` the same) panics with `attempt to divide with overflow`: the quotient is one past the type's greatest value. A zero divisor panics with `attempt to divide by zero`.

### 5.5 Assignment

Only `mut` bindings can be assigned to, and only a *place* is: a variable, a field or an element of a place, or what a pointer or reference reaches. A value - a literal, a call's result, an operator's result, a struct literal, a tuple, or a field of one - has nowhere to store, and neither has a name of something other than a variable; assigning to one is refused (`E0232`). `++` and `--` write their operand, so it is held to the same rules as an assignment's left-hand side.

| Operator                    | Description         |
| --------------------------- | ------------------- |
| `=`                         | Simple assignment   |
| `+=` `-=` `*=` `/=` `%=`    | Compound arithmetic |
| `&=` `\|=` `^=` `<<=` `>>=` | Compound bitwise    |

Assignments nest from the right, and an assignment whose place is of a `Copy` type has a value: a copy of what was stored, so `a = b = 5` gives both places `5`. An assignment to a place of any other type has no value (`void`), because the place owns what was stored and nothing is left to give: `a = b = make()` with `String` places is refused (`E0200`). Write it as two statements, which say which place keeps the value and which takes a clone. A place of a type parameter's type counts as `Copy` where a bound says it is.

### 5.6 Other Operators

| Operator       | Description                                                                                                                                   |
| -------------- | --------------------------------------------------------------------------------------------------------------------------------------------- |
| `->`           | Return-type arrow. Not a member-access operator: `.` auto-dereferences pointers (one raw pointer, any number of references; section 2.3), so write `p.field`, never `p->field`. |
| `=>`           | Pattern-to-body separator inside `match`.                                                                                                     |
| `::`           | Scope resolution: static methods, enum variants, module members.                                                                              |
| `?` `:`        | Ternary conditional.                                                                                                                          |
| `?` (postfix)  | Error propagation ("try"): on a `Result`/`Option`, yields the `Ok`/`Some` payload, else returns the `Err`/`None` from the enclosing function. |
| `??`           | Null-coalescing: `opt ?? fallback` yields a `Some`'s payload, else `fallback` (evaluated only when `opt` is `None`).                          |
| `\|>` `<\|`    | Pipeline: thread a value into a call (`x \|> f(a)` => `f(x, a)`; `f(a) <\| x` => `f(a, x)`).                                                  |
| `as`           | Explicit type cast.                                                                                                                           |
| `.`            | Member access.                                                                                                                                |
| `&`            | Address-of (unary).                                                                                                                           |
| `*`            | Dereference (unary).                                                                                                                          |
| `sizeof(T)`    | Compile-time size of `T` in bytes.                                                                                                            |
| `alignof(T)`   | Compile-time alignment of `T` in bytes.                                                                                                       |
| `typeof(expr)` | Compile-time type of `expr`, used in type position.                                                                                          |
| `new` `delete` | Heap allocation / deallocation.                                                                                                               |

> **Reserved.** `...` in call position is recognised by the lexer but not yet lowered. See [section 21](#21-reserved-syntax). (The range operators `..` / `..=` *are* fully lowered - see [section 5.7](#57-operator-precedence).)

**Pipeline (`|>`, `<|`).** The pipeline operators thread a value into a call. `x |> f` is `f(x)`; with an argument list the piped value is **prepended** - `x |> f(a, b)` is `f(x, a, b)`. The backward form **appends** instead - `f(a, b) <| x` is `f(a, b, x)`. Pipes are left-associative, so `x |> f |> g` is `g(f(x))`. They are a compile-time rewrite to an ordinary call, with no runtime cost.

```cryo
function parse(text: string) -> int { return 1; }
function validate(value: int, strict: boolean) -> int { return value; }

function checked(data: string, strict: boolean) -> int {
    const out: int = data |> parse |> validate(strict);   // validate(parse(data), strict)
    return out;
}
```

**Null-coalescing (`??`).** `opt ?? fallback` unwraps an `Option<T>` to its `T`, substituting `fallback` when it is `None`. The left operand is evaluated once and `fallback` only when needed. `??` is right-associative and binds looser than the pipes, so a chain reads as `a ?? (b ?? c)`: every operand but the last is an `Option<T>`, and the final `c` is the bare `T`.

```cryo
function config_port() -> Option<u16> { return Option::None; }
function env_port() -> Option<u16> { return Option::Some(3000); }

function main() -> i32 {
    const port: u16 = config_port() ?? env_port() ?? 8080;
    if (port != 3000) { return 1; }
    return 0;
}
```

**Error propagation (`?`).** A postfix `?` on a `Result<T, E>` evaluates to `T` when the value is `Ok`, and otherwise returns the error from the enclosing function; on an `Option<T>` it yields `T` for `Some` and returns `None`. It applies to any value whose type implements `std::core::ops::Try` (`E0234` otherwise), in a function whose return type implements `FromResidual` of the operand's `Residual` (`E0235` otherwise): a `Result` or an `Option` returns into a matching `Result` / `Option`, and a program's own `Try` type into whatever return type it implements `FromResidual` for. That implementation's where-clause is read at the residual, and a `?` it does not hold for is refused (`E0306`). When the function returns `Result<U, F>` and `F` is not `E`, the error is converted through `From`: the function returns `Err(F::from(e))`, and `?` is refused (`E0214`) when no `From<E>` for `F` exists - in a generic function, when no `where F: From<E>` bound gives it.

`x?` is `match (x.branch()) { ControlFlow::Continue(v) => { v } ControlFlow::Break(r) => { return R::from_residual(r); } }`, `R` the enclosing function's return type, through the standard library's `std::core::ops` traits: `Try`, whose `branch` splits a value into the `ControlFlow` it goes on with (`Continue`, its `Output`) or stops with (`Break`, its `Residual`), and `FromResidual<R>`, whose `from_residual` builds the function's return value from a residual. A `Result<T, E>`'s residual is the `Result<(), E>` holding its error, and `Result<U, F>` is built from it for any `E` that `F` has a `From` of - `F` from itself through the blanket `From<T> for T`, unchanged. An `Option<T>`'s residual is `Option<()>`.

A `?` written against its operand, with no space or comment between them, is this operator whatever follows it: `x?[i]`, `x?.field`, `x?.method()`, `x? - y` and `x? * y` all apply to `x?`, and `&f()?` is the address of `f()?`. A `?` with a space before it is the ternary's ([section 6.9](#69-ternary)) when a true branch can follow it, and the try operator when what follows cannot begin an expression (`x ?;`). The value of `x?` is the payload's type wherever it stands: `(x?).field` reaches the payload's field whatever type the whole expression is wanted as.

When the function returns `Result<U, F>` and `F` cannot hold an `E` as it is, the error is converted on the way out: `?` returns `Err(F::from(e))`, through `F`'s implementation of `std::core::convert::From<E>`. An `E` that `F` already holds is returned unchanged. With no `From<E>` for `F`, the `?` is refused (`E0214`); convert the error with `map_err` first, or implement the conversion.

```cryo
import std::alloc::allocator::{ AllocationError };
import std::collections::array::{ Array };
import std::core::convert::{ From };

type struct StoreError { code: i32; }

implement trait From<AllocationError> for struct StoreError {
    static from(err: AllocationError) -> StoreError { return StoreError { code: 1 }; }
}

function fill(out: mut &Array<u8>, bytes: &Slice<u8>) -> Result<(), StoreError> {
    out.try_append(bytes)?;          // an AllocationError leaves as a StoreError
    return Result::Ok(());
}
```

In a generic function, a conversion that involves a type parameter is the one a bound gives the function's error type: a parameter `F` with `where F: From<E>`, or the error type as written, `where IoError: From<E>` ([section 10.3](#103-trait-bounds-with-where)), and each instantiation calls the `from` of the implementation its own types select. A body is typed by its bounds, so without such a bound - none, or one naming another argument - the `?` is refused where it is written (`E0214`), whether or not anything instantiates the function.

```cryo
import std::core::convert::{ From };

function lift<E, F>(r: Result<i32, E>) -> Result<i32, F> where F: From<E> {
    const n: i32 = r?;               // Err(F::from(e)) in every instance
    return Result::Ok(n + 1);
}
```

```cryo
import std::collections::string::{ String };
import std::fs::file::{ File };
import std::fs::path::{ Path };
import std::io::error::{ IoError };

type struct Config { size: i64; }

function parse_config(text: String) -> Config { return Config { size: text.length() }; }

function load(path: string) -> Result<Config, IoError> {
    const text: String = File::read_text(Path::new(path))?;     // returns Err(e) on failure
    return Result::Ok(parse_config(text));
}
```

**Type-of (`typeof`).** `typeof(expr)` resolves to the static type of `expr` and is used **in type position** - anywhere a type annotation is expected: variable bindings, pointer/array/optional wrappers, generic arguments, and `as` cast targets. It is a compile-time construct that names a type, not a value, so it cannot appear where a value is expected. `expr` is only type-checked, never evaluated.  It is read where a body writes it: the type of a parameter, a result, a field or a constant has no body to read it in, and a `typeof` there is refused (`E0203`).

```cryo
function read_count() -> i32 { return 3; }

function main() -> i32 {
    const x: i32 = read_count();
    const y: typeof(x) = 0;        // y : i32
    const p: typeof(x)* = &x;      // p : i32*
    const n: i64 = 5;
    const back = n as typeof(x);   // back : i32
    return back - 5;
}
```

### 5.7 Operator Precedence

From **lowest** to **highest**:

| Level | Operators                                                     | Associativity |
| ----- | ------------------------------------------------------------- | ------------- |
| 1     | `=` `+=` `-=` `*=` `/=` `%=` `&=` `\|=` `^=` `<<=` `>>=`      | Right         |
| 2     | `??` (null-coalescing)                                        | Right         |
| 3     | `\|>` `<\|` (pipeline)                                        | Left          |
| 4     | `? :` (ternary)                                               | Right         |
| 5     | `..` `..=` (range)                                            | Left          |
| 6     | `\|\|`                                                        | Left          |
| 7     | `&&`                                                          | Left          |
| 8     | `\|`                                                          | Left          |
| 9     | `^`                                                           | Left          |
| 10    | `&`                                                           | Left          |
| 11    | `==` `!=`                                                     | Left          |
| 12    | `<` `>` `<=` `>=` `<=>`                                       | Left          |
| 13    | `<<` `>>`                                                     | Left          |
| 14    | `+` `-`                                                       | Left          |
| 15    | `*` `/` `%`                                                   | Left          |
| 16    | `as`                                                          | Left          |
| 17    | `-` `!` `&` `*` `~` `++` `--` (unary prefix), `new`, `delete` | Right         |
| 18    | `()` `[]` `.` `?` (postfix try) `++` `--` (postfix)           | Left          |

`as` sits between multiplication and unary, so `x * y as i64` casts `y`, not the product. Use parentheses if you mean `(x * y) as i64`.

The range operators `..` / `..=` bind looser than every arithmetic and comparison operator, so `a + 1 .. b * 2` is `(a + 1) .. (b * 2)`. They desugar at parse time to `Range::new` / `RangeInclusive::new` (see [section 6.3](#63-for-loops)). A range may leave an end open where the next token cannot start its operand - `]`, `)`, `,`, `;` or `}`: `a..` is `RangeFrom::new(a)`, `..b` is `RangeTo::new(b)` and a bare `..` is `RangeFull::new()`, the forms a slice takes ([section 10.6](#106-operator-overloading)). `RangeFrom` is an endless iterator over a `Step` type: `for (n in 5..)` counts up until the loop breaks. A range passed for a parameter whose type is the method's own type parameter, bound by a trait written with arguments, takes its element type from that bound: `map.range(10..20)` on a `BTreeMap<i64, V>`, whose `range<R>` requires `R: RangeBounds<K>`, passes a `Range<i64>`. The same holds for any static call written there without its owner's type arguments: the owner's implementation of the bound's trait at those arguments decides them (`Wrap::new(5000000000)` for `R: Measures<i64>` with `implement<T> Measures<T> for Wrap<T>` is a `Wrap<i64>`). An argument of a type of its own keeps it, and is checked against the bound.

### 5.8 Evaluation Order

**Operands are evaluated left to right.** Each operand is evaluated completely, its calls and their effects included, before the next one begins:

- a binary operator's left operand before its right one; `&&`, `||` and `??` evaluate the right operand only when the left one does not decide the result;
- an assignment's place before its value, for `=` and every compound assignment ([section 5.5](#55-assignment)): the calls and indexes that locate the place run first, so `slots[note(1)] = note(2)` and `pair_at(note(1)).second += note(2)` both run `note(1)` before `note(2)`;
- a call's arguments in the order they are written, each before the function is entered;
- an array literal's elements in the order they are written, and a repeat `[value; count]`'s value before its count, so `[note(1); note(2)]` runs `note(1)` before `note(2)`;
- a method call's receiver before its arguments.

The order is part of a program's meaning, so it is the same at every optimisation level. Precedence decides only how operands group, not when they run: in `note(1) + note(2) * note(3)` the three calls run in the order written, and the product is formed before the sum.

```cryo
mut trace: u64 = 0;

function note(digit: u64) -> u64 {
    trace = trace * 10 + digit;
    return digit;
}

function combine(first: u64, second: u64) -> u64 {
    return first + second;
}

function main() -> i32 {
    const s: u64 = note(1) + note(2) * note(3);   // trace is 123
    const c: u64 = combine(note(4), note(5));     // trace is 12345
    if (s != 7 || c != 9 || trace != 12345) { return 1; }
    return 0;
}
```

---

## 6. Control Flow

### 6.1 If / Else

Bodies are always braced; there is no single-statement form. The parentheses around a condition may be left out. A condition may also test a pattern, `if const Option::Some(n) = find() { ... }` ([section 7.8](#78-patterns-in-conditions)).

```cryo
import std::fmt::{ println };

function describe(x: i32) -> void {
    if (x > 0) {
        println("positive");
    } else if (x < 0) {
        println("negative");
    } else {
        println("zero");
    }
}
```

`if` may also be used as an **expression** that evaluates to the value of the chosen branch. When used this way, both arms are required and must produce the same type. Arms of which one converts to the other implicitly and not back (`u32` and `u64`) produce the wider: the expression has that type, whichever arm it is in, and the narrower arm's value is widened. Of a `mut T*` and a `T*` that is the `T*`, which only reads. Arms of which neither converts to the other implicitly - `i32` and `u32`, which convert each way only by a cast, as well as unrelated types - are refused (E0238), since either arm's type would reinterpret the other's value; the help is the cast, which the program writes on the arm it means to convert. An arm that is `null` beside a reference arm is refused the same way, since `null` converts to a pointer and not to a reference. An arm that is a numeric constant - `1`, `-1`, `1 << 40` - beside an arm that is not one takes that arm's type, by the rule a constant operand takes the other operand's type in `a + 1`: whichever arm comes first, and whatever is expected where the expression stands. So `(if (c) { 1 } else { wide }) as u64` with `wide: u64` is a `u64` and never narrows `wide`, and `const x: u32 = if (c) { 1 } else { wide };` is a `u64` too and is refused (E0200), as `wide` alone would be. As beside an operand, a bare literal the other arm's type does not hold is refused there (`if (c) { 300 } else { byte }` with `byte: u8` is E0010), and a constant written with an operator that the type does not hold keeps its own type, so `if (c) { -1 } else { wide }` is refused (E0238). Two arms that are both constants take the type expected where the expression stands. An arm that is `null` converts to any pointer, so the expression has the other arm's type, whichever arm the `null` is in: `if (c) { null } else { b }` is a `B*` for `b: B*`, and is refused where an unrelated pointer type is declared. Likewise, an arm that constructs a variant of a generic enum without naming its instance, `Option::None` or a `Result::Ok(x)` whose payload binds only some of the enum's parameters, takes the instance of that enum another arm has, so `if (c) { Option::None } else { Option::Some(4) }` is an `Option<i32>` where no type is expected of it. An arm of another type names no instance for it, and a variant no arm, payload or expected type names one for is refused (E0307). The conditional form `c ? x : y` follows the same rules, and so do the arms of a `match` expression.

```cryo
function is_even(n: i32) -> boolean {
    const even: boolean = if (n % 2 == 0) { true } else { false };
    return even;
}
```

Each branch is a block that gives a value ([section 6.13](#613-blocks-that-give-a-value)), so it may hold statements before the line that is its value, and `else if` chains as it does in the statement form:

```cryo
function sign_of(n: i32) -> i32 {
    const sign: i32 = if (n > 0) { 1 } else if (n < 0) { -1 } else { 0 };
    return sign;
}

function clamped(n: i32, limit: i32) -> i32 {
    return if (n > limit) { const over: i32 = n - limit; limit - over } else { n };
}
```

### 6.2 While Loops

```cryo
import std::fmt::{ printf };

function main() -> i32 {
    mut i: int = 0;
    while (i < 10) {
        printf("%d\n", i);
        i = i + 1;
    }
    return 0;
}
```

A `while` runs its body as long as its condition holds. It may test a pattern as an `if` does, on a new value before each pass ([section 7.8](#78-patterns-in-conditions)).

### 6.3 For Loops

A C-style `for` with three components: initializer, condition, post-update. The initializer is a statement of its own, a declaration or an expression, run once before the condition is first tested; a variable it declares is visible in the condition, the post-update and the body, and nowhere after the loop, and what it owns is released when the loop is left. The post-update is an expression statement, run at the end of every iteration that reaches the back edge (after a `continue` too, never after a `break`), so a value it displaces by assignment, or an owning result it discards, is released there as at any other statement (see [section 15.2](#152-the-drop-trait)).

```cryo
import std::fmt::{ printf };

function main() -> i32 {
    for (mut i: int = 0; i < 10; i++) {
        printf("%d\n", i);
    }
    return 0;
}
```

`for (x in <expr>)` iterates a sequence. The expression is evaluated exactly once and bound to a hidden mutable local; the parser lowers the loop to a `loop { match (iter.next()) { Some(x) => { ... } None => break; } }`, where `next` is `std::core::iter::Iterator`'s and `Some`/`None` are `std::core::option::Option`'s, each the declaration that claims its language item (`iterator_next`, `option_some`, `option_none`) - a module that declares its own `Option` or `Iterator` changes nothing about the loop. In the same way `??` matches `option_some` and `option_none`, `<=>` calls `ord_compare`, and a range calls its type's `new` (`range_new`, `range_inclusive_new`, `range_from_new`, `range_to_new`, `range_full_new`); a build where one of these is not claimed refuses the syntax that uses it (`E0203`). The expression is an iterator when its type implements `Iterator`; a type parameter does when a `where` bound in scope - the function's, the implementation's or the owner declaration's - gives it `Iterator` or a trait `Iterator` is a supertrait of, so `for (x in parts)` with `parts: I` under `where I: Iterator<i32>` iterates each copy's `I`. `break`, `continue`, and `return` inside the body bind to the synthesised loop, and the iterator binding is dropped at the end of the enclosing block. A temporary the expression makes lives until the loop ends, so the body may read through an iterator that borrows it (see the borrowed-temporary rule in [section 15.2](#152-the-drop-trait)).

The scrutinee may be:

- An **`Iterator`** directly - a type that `implement trait Iterator<T>`, including the stdlib's `Range<T>` / `RangeInclusive<T>`, or a type parameter bounded by `Iterator`. A method that is merely spelled `next` does not make a type iterable.
- A **range literal** `a..b` (half-open) or `a..=b` (inclusive). These are sugar for `Range::new(a, b)` / `RangeInclusive::new(a, b)`; see the precedence table in [section 5.7](#57-operator-precedence).
- An **iterable**: a value whose type implements the language's `Iterable` (`std::core::iter::Iterable`, the `iterable` language item), which is not itself an iterator. The loop **consumes** it: the lowering calls `Iterable::iterate` on it - the trait's method, whatever else the type spells `iterate` - and drives the iterator that returns. The value is moved into the loop, so a later use of it is a use after move (`E0452`), and each element is handed to the body as a value of its own. The standard library's iterables are `Array<T>`, any `T`, whose iterator `ArrayIterator` hands each element out by value and releases the ones not handed out when the loop ends early; `Slice<T>` where `T: Copy`, a view whose elements stay the storage's; and the hash and B-tree maps and sets where their entries are `Copy`, whose entries are copied out (a map's as a `Pair` of key and value) before the collection is released. A loop that only borrows writes its borrowing iterator: `xs.iter()` (`Copy` elements, by copy), `xs.iterate_references()` (a pointer to each element), or a map's `entries()`.
- A **reference to a slice**, `&Slice<T>`: the loop reads through it to the `Slice<T>` it refers to, a view the loop takes a copy of, so `for (x in s)` with `s: &Slice<i32>` loops over its elements. It is the one reference a loop reads through. Any other reference or pointer is looped over only if an implementation for the reference itself gives it `Iterator` or `Iterable`; a reference to an iterable is refused, since a loop consumes what it loops over and a reference gives away nothing it refers to.
- A **fixed-size array** `[T; N]`. The lowering views it as the `&Slice<T>` over its `N` elements that its reference converts to ([section 2.3](#23-references)), so a `[T; 0]` runs no iteration, and its elements must be `Copy`.

Anything else is refused at the expression, once (`E0306`, "`i32` cannot be looped over: it implements neither `Iterator` nor `Iterable`"). A reference to an iterable is told how to loop over it:

```
error[E0306]: `&[i32]` cannot be looped over: it implements neither `Iterator` nor `Iterable`
 help: a loop consumes what it loops over, and a reference gives away nothing it refers to: loop over the `[i32]` itself to consume it, or over an iterator that borrows its elements, such as `iterate_references()`
```

An iterable whose implementation's where-clause the type does not meet - a `HashMap<String, i32>`, a fixed array of `String` - is refused at the expression as the call of `iterate` would be (`E0358`, "the trait `Iterable` is not implemented for ..."). The refusal is the one any method call gets whose implementation's where-clause its receiver does not meet, and its note names the bound that is unmet, as the receiver's own types spell it: "the implementation of `Iterable` for this type requires `String<GlobalAllocator>: Copy`, which is not satisfied".

In a generic body, a loop over a parameter bounded by `Iterable` needs one more bound, which says what its iterator, `C::Iteration`, gives:

```cryo
import std::core::iter::{ Iterable, Iterator };

function total<C>(items: C) -> i32
where C: Iterable, C::Iteration: Iterator<i32> {
    mut sum: i32 = 0;
    for (each in items) { sum += each; }
    return sum;
}

function main() -> i32 {
    const numbers: [i32] = [1, 2, 3];
    return total(numbers) - 6;
}
```

With a type parameter in its place, `C::Iteration: Iterator<T>`, the call finds `T` from the collection. Without the bound the loop is refused where it is written (`E0306`, "`C` cannot be looped over here: no bound says what its elements are"). A parameter bounded by `Iterator` takes the iterator itself: `where I: Iterator<i32>`, called with `numbers.iterate()`.

```cryo
import std::collections::array::{ Array };
import std::collections::string::{ String };
import std::fmt;

function main() -> i32 {
    mut sum: i32 = 0;
    for (i in 0..5) {            // range literal; 0,1,2,3,4
        sum = sum + i;
    }
    // sum == 10

    const xs: [i32; 3] = [7, 8, 9];
    for (x in xs) {              // fixed-size array
        sum = sum + x;
    }

    mut names: Array<String> = Array::new();
    names.push(String::from("ada"));
    for (name in names.iterate_references()) { fmt::println(f"{*name}"); }  // borrows
    for (name in names) { fmt::println(f"{name}"); }  // consumes: `names` is moved
    return 0;
}
```

A loop variable the body never reads is warned about as an unused local is (`W0001`), with `_` in its place as the fix: `for (_ in 0..3) { ... }` runs the body three times and names nothing. A name that begins with `_` is not warned about.

The binding may be a tuple pattern instead of a name, taking each item apart as a tuple destructuring declaration does ([section 2.6](#tuple-patterns)): patterns nest, an element may be `_`, and the item must be a tuple of as many elements as the pattern writes (`E0361`, `E0362`). The loop's arm binds the item to a hidden local, and the body's block begins `mut <pattern> = item;`, so each name owns its element for one iteration: an element the body gives away is not released again, and every other element, a `_` one included, is released at the end of the iteration, after `continue` and `break` too. As with a name, every name the pattern binds is writable.

```cryo
import std::collections::array::{ Array };
import std::collections::string::{ String };
import std::fmt;

function main() -> i32 {
    mut pairs: Array<(i32, String)> = Array::new();
    pairs.push((1, String::from("one")));
    for ((number, word) in pairs) {          // each item is moved apart
        fmt::println(f"{number}: {word}");
    }

    mut rows: Array<(i64, (f64, f64))> = Array::new();
    mut total: f64 = 0.0;
    for ((_id, (x, _)) in rows) { total = total + x; }   // nested; the second coordinate is discarded
    return 0;
}
```

An iterator's `enumerate()` yields each element with its index, as the tuple `(index, element)`, the index an `i64` counting from 0, so a loop that wants the index takes it apart:

```cryo
import std::collections::array::{ Array };
import std::collections::string::{ String };
import std::fmt;

function main() -> i32 {
    mut names: Array<String> = Array::new();
    names.push(String::from("ada"));
    names.push(String::from("grace"));
    for ((i, name) in names.iterate().enumerate()) {
        fmt::println(f"{i}: {name}");          // 0: ada, then 1: grace
    }
    return 0;
}
```

`zip` walks two iterators side by side, yielding the tuple `(a, b)` until either runs out: `for ((name, score) in names.iterate().zip(scores.iterate())) { ... }`.

Range literals are ordinary expressions and may appear anywhere, not only in a `for` header: `const r: Range<i32> = 2..7;`. `..` binds looser than the arithmetic operators, so `a..b + 1` parses as `a..(b + 1)`.

### 6.4 Loop

`loop { ... }` is an unconditional infinite loop. Prefer it over `while (true)`; it communicates "this runs until something inside breaks out" without misdirection.

```cryo
import std::fmt::{ printf };

function main() -> i32 {
    mut count: int = 0;
    loop {
        if (count >= 5) { break; }
        printf("%d\n", count);
        count = count + 1;
    }
    return 0;
}
```

### 6.5 Do-While

```cryo
function main() -> i32 {
    mut tries: i32 = 0;
    do {
        tries = tries + 1;
    } while (tries < 3);
    return tries - 3;
}
```

The body executes at least once, then the condition is checked.

### 6.6 Break and Continue

`break` exits the innermost loop. `continue` skips to the next iteration.

```cryo
import std::fmt::{ printf };

function main() -> i32 {
    for (mut i: int = 0; i < 20; i++) {
        if (i % 2 == 0) { continue; }
        if (i > 10)     { break; }
        printf("%d\n", i);
    }
    return 0;
}
```

### 6.7 Match: Statement Form

`match` is the language's primary discriminator. It branches on enum variants, integer values, and other patterns; the compiler enforces that every case is covered.

```cryo
import std::fmt::{ println };

type enum Color { Red; Green; Blue; }

function show(color: Color) -> void {
    match (color) {
        Color::Red   => { println("red"); }
        Color::Green => { println("green"); }
        Color::Blue  => { println("blue"); }
    }
}
```

There is no fallthrough between arms. See [section 7](#7-pattern-matching) for the full pattern language.

### 6.8 Match: Expression Form

Used as an expression, `match` evaluates to the value of the matching arm. All arms must produce the same type, and that type is the expression's: its arms are unified as an `if` expression's branches are. The type expected where the `match` stands - an initializer's, an argument's parameter, a return's - reaches each arm's value as it reaches an `if` expression's branches, so where every arm is a literal each takes it (`take_u64(match (e) { E::A => { 4000000000 } _ => { 1 } })` passes `u64`s), and a numeric constant arm beside arms that are not takes the type they agree on, as an `if` expression's arm does; it never types the `match` itself, which then converts where it stands as any value does. An arm that never reaches its end - it returns, leaves a loop or panics - gives no value and has no say in the type; where no arm reaches its end the `match` does not either. An arm that does reach its end and gives no value, beside one that gives one, is refused (E0238). The subject is matched as the value it is: nothing is expected of it, so a `match` as another's subject is typed by its own arms.

```cryo
function name_of(n: i32) -> string {
    const name: string = match (n) {
        1 => { "one" }
        2 => { "two" }
        _ => { "other" }
    };
    return name;
}
```

### 6.9 Ternary

```cryo
function absolute(x: int) -> int {
    const abs: int = x >= 0 ? x : -x;
    return abs;
}
```

The ternary is right-associative: `a ? b : c ? d : e` parses as `a ? b : (c ? d : e)`.

The ternary's `?` takes a space before it. A `?` written against the condition is the postfix try operator ([section 5.6](#56-other-operators)), so `flag?a:b` is refused (E0100): write `flag ? a : b`.

### 6.10 Return

```cryo
function add(a: int, b: int) -> int {
    return a + b;
}
```

`return` exits the current function. If the function has a non-`void` return type, a value is required, and every path through its body ends in a `return`, a call that does not return (`-> never`, such as `panic`), or a `loop` with no `break`; a body that can reach its end is refused (`E0403`). A generic function or method, and every method of a generic type, is checked once against its own type parameters, whether or not it is ever instantiated. A `static match` in a generic body ends a path only when every one of its arms does, since any arm may be the one an instance keeps.

### 6.11 Unsafe Blocks

`unsafe { ... }` is the boundary of the checked language. Outside it the compiler guarantees memory safety ([section 15.5](#155-memory-safety)); inside it a small, fixed set of **unsafe operations** is allowed, whose soundness the compiler cannot see and the program keeps instead:

- reading or writing through a raw pointer: `*p`, `p[i]`, `p.f` where the last step is a raw pointer, and pointer arithmetic (`p + i`);
- `delete`, and the allocator intrinsics that hand out or take back raw memory (`malloc`, `free`, `realloc`);
- `as` from an integer to a pointer, and `mem::transmute`;
- reading a field of a `union`;
- calling an `extern` function, or a function declared `unsafe function` - one whose contract its caller keeps, such as `Slice::from_raw` (a length the pointer's storage really has) and `pointer::read` (a value taken out of storage that will not release it again);
- inline `asm`.

`unsafe` is written in two more places, each a keyword before the declaration whose promise the program keeps, as `async` is written before a function. `unsafe function name(...)` declares a function whose caller keeps its contract, so a call to it is an unsafe operation; its body is checked as any other, and the unsafe operations it performs are each written in an `unsafe { }` block of their own. `unsafe implement<T> trait Send for struct Box<T> where T: Send { }` declares that a type built on raw pointers may be moved to another thread (`Sync`: shared with one), which the compiler cannot see from its fields ([section 15.4](#154-the-send-and-sync-traits)); `Send` and `Sync` are implemented only so.

```cryo
import std::core::intrinsics::{ malloc, free };

function fill(count: u64) -> u8 {
    unsafe {
        const raw: mut u8* = malloc(count);
        raw[0] = 7;
        const first: u8 = raw[0];
        free(raw);
        return first;
    }
}
```

**`unsafe` relaxes nothing else.** Every other check stays in force inside the block - use after a move, a value released twice, a reference outliving what it names, the borrow rules, bounds, initialisation. An operation that is refused outside `unsafe` for any reason but being unsafe is refused inside it too, so wrapping code in `unsafe` never silences a diagnostic it did not name. Making a raw pointer, copying one and comparing one are safe and need no block; so is `null` as a value.

An unsafe operation outside `unsafe` is reported as a warning (`W0025`) while existing code moves its operations into blocks, and becomes an error (`E0462`) at 2.0. *Not yet enforced, and `unsafe function` and `unsafe implement` are not yet accepted; see the rollout in [section 15.5](#155-memory-safety).*

### 6.12 Inline Assembly

`asm { ... }` embeds target assembly directly, lowering to an LLVM inline-assembly call. The block body is **raw assembly** - written without string quoting - and Cryo values are bound into it through `${ ... }` operand holes. Bare `{` and `}` are literal assembly text, so target syntax that uses braces (AVX-512 mask registers such as `{k1}`, for instance) passes straight through. A text or a character keeps its quotes and its escapes, which are the assembler's to read: `.section .rodata, "a"`, `.ascii "one\n"`. What the assembler does not take is an error of the build (`E0647`), with the assembler's own words and the line within the block.

A mandatory `![arch(<arch>, <dialect>)]` directive must appear immediately above the block. It names the processor the block is for, `x86_64` or `aarch64` (which *gates* the block - see below), and the assembly dialect (`intel` or `att`); any other name is refused (`E0152`):

```cryo
function copy_value(value: u64) -> u64 {
    mut out: u64 = 0;
    ![arch(x86_64, intel)]
    asm {
        mov ${=out}, ${value}
    }
    return out;
}
```

**Operands.** Each `${ ... }` hole binds a Cryo variable. A prefix selects its direction and an optional `:` suffix pins a register or constraint class:

| Form         | Meaning                                          |
| ------------ | ------------------------------------------------ |
| `${x}`       | input - the value of `x` is read into a register |
| `${=x}`      | output - the result is written back to `x`       |
| `${+x}`      | in-out - `x` is both read and written            |
| `${x:"rax"}` | pin the operand to a specific register           |
| `${x:m}`     | memory operand - `x` is addressed in memory      |
| `${x:i}`     | immediate - `x` must be a compile-time constant  |

Referencing the same variable more than once collapses to a single operand, and a variable used as both an input and an output is promoted to in-out. Operands must be register-sized scalars or pointers.

On `aarch64` an operand of up to 32 bits in a register is written as the register's 32-bit half, `w0`, and a wider one as the whole, `x0`, so `str ${value}, [${place}]` stores the four bytes of a `u32`.

**Clobbers.** Registers, `flags`, or `memory` that the block overwrites but doesn't name as operands are declared with `![clobber(...)]`, so the compiler doesn't assume their values survive the block:

```cryo
function double(v: u64) -> u64 {
    mut out: u64 = 0;
    ![arch(x86_64, intel)]
    ![clobber(rax, flags)]
    asm {
        mov rax, ${v}
        add rax, rax
        mov ${=out}, rax
    }
    return out;
}
```

**Outputs and results.** An `asm` block is a statement; values leave it through `${=x}` / `${+x}` operands, and a block may have any number of outputs. Each is written, so it names a place that may be: a `const` binding there is refused (`E0218`).

**Dialects.** `intel` is destination-first and prefix-less (`mov rax, 60`); `att` is source-first with `%` registers and `$` immediates (`movq $60, %rax`). The assembly of `aarch64` has one form, the processor's own, which is destination-first and has no prefix on a register (`mov x0, #60`); it is written `att`, and `intel` is refused there (`E0152`). The dialect is always stated explicitly in the `![arch(...)]` directive.

**Blocks for several processors.** `<arch>` is matched against the processor the program is built for, and a block for another is left out. So blocks for several stand side by side, each written for its own:

```cryo
![arch(x86_64, intel)]
asm { syscall }

![arch(aarch64, att)]
asm { svc #0 }
```

Where all of them are for other processors, nothing would do what they do, and that is refused (`E0655`):

```cryo
function wait() -> void {
    ![arch(aarch64, att)]
    asm { wfi }          // error[E0655] in a program for x86-64: `wait` has no `asm` block for `x86_64`
}
```

The blocks of a function are taken together, those in its closures among them, and so are the blocks that a file has outside its functions. What only one processor has is put behind a gate, and is then not there for the others: `![aarch64] function wait() ...`.

**OS and build gating.** A `![config(...)]` / `![windows]` / `![linux]` / `![not(...)]` gate written above an `asm` block, beside its `![arch(...)]`, drops the block when it does not hold, exactly as it drops a declaration ([section 16](#16-directives-and-attributes)). This holds at module scope and inside a body.

**Module-level assembly.** An `asm { ... }` written at module scope (outside any function, with no operands) emits module-level inline assembly - for naked/global stubs, `.globl` symbols, or raw data.

A `write` system call on x86_64 Linux, pulling the buffer and length in as operands:

```cryo
function write_stdout(buf: u8*, len: u64) -> void {
    ![arch(x86_64, att)]
    ![clobber(rax, rdi, rsi, rdx, rcx, r11, memory)]
    asm {
        movq $1, %rax        // SYS_write
        movq $1, %rdi        // fd = stdout
        movq ${buf}, %rsi    // buffer pointer
        movq ${len}, %rdx    // length
        syscall
    }
}
```

> **Note.** LLVM passes the assembly text through to the target assembler unchanged - Cryo does not parse it - so a typo in a mnemonic or register name surfaces as an assembler error at build time, not a Cryo diagnostic. Only `${ ... }` introduces an operand; a literal `$` (an AT&T immediate such as `$60`) and bare `{` / `}` are emitted verbatim.

---

### 6.13 Blocks That Give a Value

A block stands wherever a value does. Its last line, written without `;`, is the value, as in a `match` arm, and the names it declares end with it:

```cryo
function add(a: i32, b: i32) -> i32 { return a + b; }

function main() -> i32 {
    const total: i32 = { const base: i32 = 4; base * 10 };
    const sum: i32 = add({ const side: i32 = 5; side * side }, 1);
    return total + sum - 66;
}
```

The type expected where the block stands is expected of its last line. What the block owns is dropped once the value is made, in the order the locals of any block are, and a local that is the value is moved out. `return`, `break`, `continue`, `?` and `await` in it mean what they do around it: `return` leaves the function, and gives the block no value. The block of an `#execute` is the exception: `return` leaves that block and gives its value ([section 3.1](#31-running-code-while-compiling)).

The last line may itself be a block, a `match`, or an `if` with an `else`, which gives its value in the same way. A block whose last line ends with `;`, whose last line is a declaration or a loop, or that is empty gives no value, and is refused where one is used (`E0200`, or `E0238` for a branch).

**Where `{` already means something else.**

- Where a statement begins, `{` opens a block that is the whole statement. To go on with its value, put it in parentheses: `({ make() }).run();`. Without them, what follows the `}` is refused (`E0102`).
- In a condition written without parentheses, `{` opens the body. `if n == ({ limit() }) { ... }` compares with a block, and so does `if (n == { limit() }) { ... }`.
- After the name of a struct, `{` holds its fields. Braces that hold `name: value` with no name before them are refused (`E0102`): a struct literal is written with its name.
- As an argument of a macro, a block is given as code to a `#block` or `#loop` parameter, and as its value to any other.

---

## 7. Pattern Matching

A pattern describes the shape of a value. When a value matches, any variables in the pattern are bound to the corresponding parts.

### 7.1 Pattern Forms

| Pattern             | Syntax                         | Matches                                 |
| ------------------- | ------------------------------ | --------------------------------------- |
| Literal             | `42`, `"hello"`, `true`, `'A'` | Exactly that value.                     |
| Identifier          | `x`                            | Any value; binds it to `x`.             |
| Constant            | `LIMIT`, `codes::NOT_FOUND`, `u32::MAX` | Exactly the constant's value.  |
| Wildcard            | `_`                            | Any value; discards it.                 |
| Enum (unit)         | `Color::Red`                   | That variant, no payload.               |
| Enum (with payload) | `Shape::Circle(r)`             | That variant; binds the payload to `r`. |
| Range               | `'0'..='9'`                    | Any value in the range, both bounds included. |
| Tuple               | `(a, _, (b, c))`, `(0, x)`, `(LIMIT, x)` | A tuple of that arity whose tested elements match; binds its elements. |
| Struct              | `Point { x: 0, y }`, `Point { x, .. }` | A struct whose tested fields match; binds its fields. |
| Or                  | `pat \| pat \| pat`            | Any of the listed patterns.             |

A name in a pattern - on its own or in a payload position - is a constant pattern when it names a constant where the pattern is written, wherever the constant is declared: in the same module, brought in by an import, or reached through a module path (`codes::NOT_FOUND`, `C::NOT_FOUND` through `import codes as C;`). It compares the subject against the constant. Any other name, including a local spelled like a constant, binds. A path naming a function or a `mut` global is refused (`E0113`), and a constant the writer cannot reach is refused as it is anywhere else (`E0353`). `mut` before a constant's name is refused (`E0113`), since the pattern makes no name that could be changed.

A payload-less path whose leading segments name a type means what the same path means as a value. A constant the type declares (`u32::MAX`, `Limits::TOP`, an enum's own constant, one reached through an alias of the type, one of a generic type, `Ring::<u8>::BLOCK`, or of a trait the type implements) is a constant pattern; a variant of an enum stays that variant. A type cannot declare a constant and another member by one name, so the two never compete. Through a type that is not an enum, a leaf naming no constant is refused: a method is not a constant (`E0113`), and a leaf the type does not declare names nothing (`E0201`). A type parameter may stand for any type, so a path through one is no pattern (`E0113`), but in a generic function that is checked for each type it is used with ([section 3.2](#32-choosing-code)), where it is that type.

```cryo
// src/errors.cryo
namespace errors;

const NOT_FOUND: u32 = 404;
const DENIED: u32 = 403;
```

```cryo
// src/main.cryo
namespace Main;

import errors::{ NOT_FOUND };

function classify(code: u32) -> i32 {
    return match (code) {
        NOT_FOUND           => { 1 }   // compares against errors::NOT_FOUND
        errors::DENIED      => { 2 }   // a qualified constant
        u32::MAX            => { 4 }   // a constant the type declares
        other               => { 3 }   // not a constant: binds the subject
    };
}

function main() -> i32 {
    return classify(404) - 1;
}
```

An arm written after an unguarded arm that matches every value - `_` or a binding - can never be chosen, and is reported (`W0009`).

A literal or range pattern is of its literal's kind, and that kind must be the subject's own type: an integer pattern matches an integer subject, a float pattern a float, a string pattern a `string`, a character pattern a `char`. A pattern of any other kind is refused at the pattern (`E0200`) rather than built as an arm that never matches - `"x"` against a struct subject is an error, not a dead arm.

A string pattern also matches a subject of another type that a string converts to where that type is declared (section 16.1.1): the subject's type declares the literal's type, as a typed binding does, so the literal is converted by the same converter, and the arm is taken when the subject `==` the converted literal - the `==` of two values of the type, answered by its `Eq`. A `Str` subject matches its text this way, by length and bytes, so a view into longer text matches a pattern of exactly its own text. The subject is evaluated once, and the patterns are tested in order as any others are. A subject's type with no converter from a string is refused as before (`E0200`); one with a converter and no `Eq` is refused at the pattern as the `==` would be (`E0229`). A reference is not looked through: `match (*s)` matches the text a `&Str` refers to.

```cryo
function command(word: Str) -> i32 {
    return match (word) {
        "start" | "go" => { 1 }
        "stop"         => { 2 }
        _              => { 0 }
    };
}
```

A constant pattern is held to the subject's type the same way: the constant's type must be the subject's own (in a payload position, the payload's), so a `u32` constant against an `i32` subject is refused (`E0200`) rather than read at the subject's width. A constant is compared by value, so its type must be an integer, `char`, `boolean`, float, `string` or an enum whose variants carry no payload; a constant of any other type is refused (`E0113`). A `string` constant compares by content. A float constant compares as `==` does: `0.0` and `-0.0` match each other, and NaN matches nothing - an `f64::NAN` arm is never chosen, and a NaN subject falls through every float constant. An arm whose constant's value is NaN is reported (`W0016`); test for NaN with `is_nan()` in a guard instead.

### 7.2 Enum Destructuring

```cryo
import std::fmt::{ printf, println };

type enum Shape {
    Circle(f64);
    Rectangle(f64, f64);
    Point;
}

function describe(s: Shape) -> void {
    match (s) {
        Shape::Circle(r)        => { printf("Circle r=%f\n", r); }
        Shape::Rectangle(w, h)  => { printf("Rectangle %f x %f\n", w, h); }
        Shape::Point            => { println("A point"); }
    }
}
```

In each arm, the variables are introduced for the payload of that variant. The compiler enforces that the count and types match the variant's declaration: a pattern that writes more or fewer values than the variant holds is refused (`E0362`), with `_` for one the arm does not read. A variant named with no values at all, `Shape::Circle`, asks only which variant the value is. A pattern that names a variant where the value it tests is no enum, or is another enum, is refused (`E0200`).

A variant is looked for through every reference and pointer in front of its enum, for the whole value matched and for each part of it a pattern takes apart: `Option::Some(Shape::Circle(r))` matches an `Option<&Shape>`, and `(Shape::Point, Shape::Circle(r))` a `(&Shape, &Shape)`. What such a pattern binds lies where the reference leads, and is written where the reference is a `mut &`.

**A binding of a `Copy` value is a copy taken when the arm is entered.** In a `match` on a variable by value, a binding not written `mut` whose payload is `Copy` holds the payload as it was when the arm was chosen: assigning the variable inside the arm does not change the binding, and writing the binding (where the variable is writable) does not change the variable. A name binding the whole subject (`whole => ..`) is the same. A binding written `mut`, and a binding of a payload that is not `Copy`, names the payload where it lies in the variable: a write to it writes the variable, and assigning the variable is seen through it. A `match` through a borrow or a pointer (`match (&x)`, `match (&this)`, `match (p)` with `p: T*`) binds every name inside the value it reaches, so `&value` of a binding points into that value.

```cryo
type enum Inner { A(i32, i32); B; }
type enum Outer { X(i32, Inner); Y(i32); }

function main() -> i32 {
    mut v: Outer = Outer::X(7, Inner::A(11, 13));
    match (v) {
        Outer::X(a, b) => {
            v = Outer::Y(1);
            // `a` is still 7 and `b` still Inner::A(11, 13)
        }
        Outer::Y(_) => { }
    }
    match (v) {
        Outer::Y(mut n) => { n = 5; }   // writes v: it is now Outer::Y(5)
        Outer::X(_, _) => { }
    }
    return 0;
}
```

If you don't need a payload, use `_`: `Option::Some(_) => { ... }`. A name an arm's pattern binds - a payload's, a tuple element's, or the whole subject's - that neither the arm nor its guard reads is warned about as an unused local is (`W0001`), with `_` in its place as the fix, in every alternative of the arm; a name written `mut` is renamed `_name` instead. A name that begins with `_` is not warned about. A name for the whole subject is the value matched: in a `match` on a `&Kind`, `other => { weight(other) }` gives that `&Kind` on, while a variant beside it is looked for in the `Kind` it leads to.

**An arm that gives away a value its pattern bound takes the subject apart.** A payload that is not `Copy` lies in the subject, so when an arm moves one out - passes it to a function that takes it by value, returns it, stores it - the subject is moved there, and using it afterwards is refused (`E0452`). The arm then owns every element its pattern reaches: each one it does not give away, whether a name binds it or a `_` stands for it, nested patterns included, is released when the arm ends, on whichever path it ends by, in element order, as the subject's own release would release it. An arm that only reads what it bound leaves the subject whole, released where it goes out of scope. A value whose type implements `Drop` is never taken apart, as a field is never moved out of a struct whose type does: its `drop` runs over the whole value, so giving away a name a pattern bound inside such a value, at any depth the pattern reaches, is refused (`E0453`). Read the payload where it lies, clone it, or match on a borrow (`match (&value)`); a name that binds the whole value may still be given away.

An arm that assigns the subject a new value, or assigns what the subject is a field of, leaves it with that value. What the arm did not give away is then released by the assignment, and on a path without one where the variable is released:

```cryo
import std::collections::string::{ String };

type struct Job { name: String; next: i32; }

function load(id: i32) -> Option<Job> {
    return if (id > 0) { Option::Some(Job { name: String::from("job"), next: id - 1 }) } else { Option::None };
}

function run(name: String) -> void { }

function run_all(first: i32) -> void {
    mut job: Option<Job> = load(first);
    loop {
        match (job) {
            Option::Some(Job { name, next }) => {
                run(name);
                job = load(next);
            }
            Option::None => { return; }
        }
    }
}
```

A payload reached through a borrow or a pointer is not the arm's to give away: its owner still releases it, so moving one out is refused (`E0453`) whether the value matched is itself a borrow (`match (&value)`, `match (this)` in a `&this` method), a reference lies on the way to the name inside it, or the name is one such a pattern gave and another `match` takes apart. A payload with nothing to release may be passed on.

```cryo
import std::collections::string::{ String };

type enum Two { Both(String, String); Neither; }

function make_pair() -> Two { return Two::Both(String::from("a"), String::from("b")); }
function consume(text: String) -> void { }

function main() -> i32 {
    match (make_pair()) {
        Two::Both(first, _) => { consume(first); }   // the second element is released here
        Two::Neither => { }
    }
    return 0;
}
```

An arm with alternatives does not know, where it ends, which alternative matched, so it cannot give a value away while a `_` in one of them stands for an element that needs releasing (`E0463`); write each alternative as an arm of its own.

The alternatives of an or-pattern bind **one** variable per name, whichever alternative matched, so every alternative must bind the same names, each at the same type and each written `mut` alike; otherwise the arm is refused (`E0407`). Each alternative binds a name from the place it names, so `Shape::Left(_, v) | Shape::Right(v, _)` reads the second payload of a `Left` and the first of a `Right`, and `(0, x) | (x, 1)` reads whichever element its matching alternative names:

```cryo
type enum Shape { Circle(f64); Rectangle(f64, f64); }

function size(s: Shape) -> f64 {
    return match (s) {
        Shape::Circle(r) | Shape::Rectangle(r, _) => { r }   // one `r`, an f64 either way
        Shape::Rectangle(w, h) | Shape::Circle(w) => { w }   // error[E0407]: `h` is not bound in the second alternative
    };
}
```

### 7.3 Range Patterns

A range pattern `a..=b` matches every value from `a` to `b`, both included. They are most useful for character classification. Bounds must be integer or char literals of the same kind. A range stands wherever a literal does: as an arm's pattern, in a variant's payload (`Option::Some(1..=9)`), in a tuple and in a field.

A pattern is never written `a..b`: the range *expression* `a..b` stops before `b`, so a pattern spelled that way would read as excluding a value it matches. It is refused (`E0113`), and the fix writes `a..=b`.

```cryo
import std::fmt::{ println };

function classify(ch: char) -> void {
    match (ch) {
        '0'..='9'                       => { println("digit"); }
        'a'..='z' | 'A'..='Z' | '_'     => { println("ident-start"); }
        _                               => { println("other"); }
    }
}
```

### 7.4 Guard Clauses

An arm may carry a **guard**: a boolean condition written `if (cond)` between the pattern and the `=>`. The guard is evaluated only after the pattern matches; if it is false, matching falls through to the next arm. Any bindings introduced by the pattern are in scope inside the guard.

```cryo
function size_class(n: i32) -> i32 {
    return match (n) {
        x if (x > 100) => { 3 }
        x if (x > 10)  => { 2 }
        x if (x > 0)   => { 1 }
        _              => { 0 }
    };
}

function scaled(o: Option<i32>) -> i32 {
    return match (o) {
        Option::Some(v) if (v > 5) => { v * 10 }
        Option::Some(v)            => { v }
        Option::None               => { -1 }
    };
}
```

The parentheses around the condition are required. A guarded arm does **not** count toward exhaustiveness (the guard could always be false), so a `match` whose only arm for some case is guarded still needs a fall-through arm.

### 7.5 Exhaustiveness

The compiler checks that the arms of a `match` cover every value of the type matched, whatever the type is, and at every depth: an arm that takes a value apart covers only the values its nested patterns match, in a generic enum (`Option`, `Result`, a program's own) as in any other. A value no unguarded arm matches is an error (`E0405`) that names what is missing, `_` standing for any value, and suggests an arm for it. The wildcard `_` is the explicit way to opt in to a default arm. Where a pattern of the `match` is itself refused, which values its arm takes is not known, and only the pattern is reported.

What covers a type depends on its values:

| Matched value                    | Covered by                                                                 |
| -------------------------------- | -------------------------------------------------------------------------- |
| An enum                          | An arm for each variant, each payload covered in turn.                      |
| `boolean`                        | `true` and `false`.                                                        |
| An integer or a `char`           | Literals, ranges and constants that leave no value out, such as `0..=127` and `128..=255` for a `u8`. |
| A tuple or a struct              | Arms whose elements or fields together leave no combination out.            |
| A `string`, `Str`, float and any other type | An arm for the rest: `_`, or a name.                            |

`usize` and `isize` are as wide as a pointer of the target, so ranges cover them for one target only; end such a `match` with `_` to have it hold on every one.

```cryo
type enum Problem {
    Empty;
    TooLong(i64);
}

function length_of(parsed: Result<i64, Problem>) -> i64 {
    return match (parsed) {   // error[E0405]: `Result::Err(Problem::TooLong(_))` is not covered
        Result::Ok(length)          => { length }
        Result::Err(Problem::Empty) => { 0 }
    };
}

function grade(points: u8) -> char {
    return match (points) {
        0..=49   => { 'C' }
        50..=79  => { 'B' }
        80..=255 => { 'A' }       // every `u8` is covered, so no `_` is needed
    };
}

function days_in(month: i32) -> i32 {
    return match (month) {        // error[E0405]: `0` and other values of `i32` are not covered
        2                             => { 28 }
        4 | 6 | 9 | 11                => { 30 }
        1 | 3 | 5 | 7 | 8 | 10 | 12   => { 31 }
    };
}
```

### 7.6 Tuple Patterns

The tuple patterns of [section 2.6](#26-tuple-types) are also a `match` arm's pattern and an element of a variant's payload pattern. Each element is a name, `mut` and a name, `_`, a literal or range, a constant or a variant, or a nested tuple pattern. A name is a constant pattern or a binding by the rule a payload's name follows ([section 7.1](#71-pattern-forms)): one that names a constant where the pattern is written compares the element against it, and any other name, a local spelled like a constant included, binds. A path names a type's constant (`u32::MAX`), a qualified constant or a variant, as it does at the top of an arm. A literal, range, constant or variant element tests its element as that pattern tests a whole subject of the element's type: a literal's kind and a constant's type must be the element's own type (`E0200`), a constant must be of a type a pattern compares by value (`E0113`), a string element compares by content, and a string literal is never converted to another element type as it is to a whole subject. An arm matches when every element it tests matches, testing them in order; one that misses goes on to the next arm with the subject whole. A tuple pattern whose elements test nothing matches every tuple of its arity, so an unguarded arm of one covers the subject, or its variant's payload, as `_` would, and an arm after it is unreachable (`W0009`); one that tests an element covers only what it tests, as a literal pattern does. Arms that all test an element have to leave no combination out ([section 7.5](#75-exhaustiveness)), so the last arm is usually one that tests nothing. The subject or payload must be a tuple (`E0361`) of the pattern's arity (`E0362`); a pattern with fewer elements is offered the `, _` it lacks.

```cryo
function percent(found: Option<(i32, i32)>) -> i32 {
    return match (found) {
        Option::Some((count, total)) if (total > 0) => { count * 100 / total }
        Option::Some((_, _))                        => { 0 }
        Option::None                                => { -1 }
    };
}

function sum_of(pair: (i32, (i32, i32))) -> i32 {
    return match (pair) {
        (first, (second, _)) => { first + second }
    };
}

function direction(step: (i32, i32)) -> string {
    return match (step) {
        (0, 0)       => { "stays" }
        (0, 1..=7)   => { "along a file" }
        (_, 0)       => { "along a rank" }
        (_, _)       => { "elsewhere" }
    };
}

const EDGE: i32 = 7;

function column_of(square: (i32, i32)) -> i32 {
    return match (square) {
        (EDGE, row)        => { row }        // compares the first element with EDGE
        (i32::MAX, _)      => { -1 }
        (column, _)        => { column }     // not a constant: binds
    };
}
```

The names bind in place as a variant's payload does ([section 7.2](#72-enum-destructuring)), each one on its own: a `Copy` element bound by a name not written `mut` is a copy taken when the arm is entered, and any other names the element where it lies in the subject. An arm that gives away an element it bound takes the subject apart, and the elements it does not give away, `_` included, are released when the arm ends, in element order.

### 7.7 Struct Patterns

A struct pattern takes a struct apart by its fields. It is an arm's pattern, an element of a variant's payload or of a tuple pattern, or another field's pattern.

```cryo
type struct Point { x: i32; y: i32; }
type enum Shape { Dot(Point); Line(Point, Point); Empty; }

function describe(p: Point) -> string {
    return match (p) {
        Point { x: 0, y: 0 }       => { "the origin" }
        Point { x: 0, .. }         => { "on the y axis" }
        Point { x, y } if (x == y) => { "on the diagonal" }
        Point { .. }               => { "elsewhere" }
    };
}

function width(shape: &Shape) -> i32 {
    return match (shape) {
        Shape::Line(Point { x: from, .. }, Point { x: to, .. }) => { to - from }
        Shape::Dot(_)                                           => { 1 }
        Shape::Empty                                            => { 0 }
    };
}
```

| Field               | Meaning                                                              |
| ------------------- | -------------------------------------------------------------------- |
| `x`, `mut x`        | Binds the field to a new local of the field's name.                  |
| `x: left`, `x: mut left` | Binds the field to `left`.                                      |
| `x: 0`, `x: 1..=5`, `x: LIMIT` | Tests the field.                                          |
| `x: Point { .. }`, `x: Option::Some(n)` | Takes the field apart by a pattern of its own.   |
| `x: _`              | Names the field and discards it.                                     |
| `..`                | Leaves out every field not named. It is written last.                |

- Every field is named once, or the pattern ends with `..`. Leaving a field out without it is an error (`E0362`), so a field added to a struct shows each pattern that has to consider it. A field named twice is `E0356`, and one the struct does not have is `E0350`.
- A field written alone always binds a new local, also where a constant has the same name. After `:`, a name that names a constant is that constant ([section 7.1](#71-pattern-forms)).
- The struct is written without type arguments; they are those of the value. `This` names the struct inside its own `implement` block, and an alias of the struct may be written for it, one with type parameters too.
- A private field is named only where it can be read (`E0353`). `..` covers the ones that cannot.
- A value behind a reference or a pointer is taken apart in place, as an enum's is: a `mut` name changes the field it stands for, and a name that owns something cannot be given away (`E0453`). Neither can a field of a struct that implements `Drop`, whose `drop` runs over the whole value.
- A union is not taken apart (`E0113`), since nothing in it says which field it holds.

### 7.8 Patterns in Conditions

The condition of an `if` or a `while` may test a value against a pattern. It is written as a declaration is: `const` or `mut`, the pattern, `=` and the value. The branch runs when the value fits the pattern, and may use the names the pattern gives.

```cryo
import std::fmt::{ println };

type struct Player { name: string; health: i32; }

function find_player(id: i32) -> Option<Player> {
    return if (id == 1) { Option::Some(Player { name: "Ann", health: 3 }) } else { Option::None };
}

function main() -> i32 {
    if const Option::Some(player) = find_player(1) && player.health > 0 {
        println(player.name);
    } else {
        println("nobody");
    }

    mut waiting: [i32] = [1, 2, 3];
    while const Option::Some(next) = waiting.pop() {
        println(f"{next}");
    }

    const health: i32 = if const Option::Some(player) = find_player(2) { player.health } else { 0 };
    return health;
}
```

- Every pattern of a `match` arm may stand there, several with `|` between them included. A pattern that every value fits tests nothing and is refused (`E0408`): declare the names before the `if`, or write `loop`.
- Plain conditions may follow the value, each after `&&`. They run only when the value fits, and may use the names. The whole condition may stand in parentheses, `if (const Option::Some(n) = find() && n > 2)`.
- The value ends before the first `&&`, and what follows ends before any operator that binds looser than `&&`. Where the value or a condition after it holds such an operator (`||`, `??`, `?:`) or an `&&` of its own, put it in parentheses: `if const true = (ready && open) { ... }`. Without them it is refused (`E0111`).
- The names are known after the value and in the branch, or the body of the `while`. The value itself, an `else` and what follows the statement do not see them, so `if const Option::Some(id) = id { ... }` tests the `id` outside and names its content `id` inside.
- A name after `const` is not assigned to (`E0218`), unless the pattern writes `mut` before that name. After `mut`, every name may be. As in a `match`, such a name stands for the part of the value where it lies, so `if mut Option::Some(n) = slot { n = 5; }` changes `slot`, which has to be `mut` itself.
- One pattern stands in a condition, and it comes first. A second one is tested by an `if` inside the first. The condition of a `do`-`while`, of a `for`, of `? :`, of `#if` and of an arm's guard takes no pattern (`E0111`).

What the value makes is released when the branch ends, on whichever path it ends, and before an `else` begins. A lock taken to test a value is therefore held in the branch and free again in the `else`:

```cryo
import std::sync::{ Mutex };

function start(count: &Mutex<i32>) -> i32 {
    if const 0 = *count.lock().as_pointer() {
        return 0;                                   // the lock is held until here
    } else {
        mut held = count.lock();                    // it was released before
        *held.as_mutable_pointer() -= 1;
    }
    return 1;
}

function main() -> i32 {
    const count: Mutex<i32> = Mutex::<i32>::new(2);
    return start(&count) - 1;
}
```

A `while` makes the value again for each pass and releases it after each. An `if` that gives a value cannot give a borrow of what its condition made (`E0460`), since that is gone when the value is used.

A branch that gives away what the pattern names takes the value apart as an arm does ([section 7.2](#72-enum-destructuring)). A `while` that takes a variable apart assigns it a new value before the next pass (`E0452`).

---

## 8. Structs

A struct is a value type with named fields and (optionally) methods. Structs live on the stack, are passed by value, and are the right choice for plain data.

### 8.1 Declaration

```cryo
type struct Point {
    x: int;
    y: int;
}
```

A value has a size, so neither a struct nor an enum may hold itself by value (`E0236`), whatever the value lies in: another type of the program, a tuple, an array or an `Option`. Hold it behind an address, which has a size of its own:

```cryo
type struct Node { value: int; next: Node?; }   // error[E0236]: an `Option<Node>` holds a `Node`
type struct Link { value: int; next: Box<Link>?; }   // fine
```

### 8.2 Fields and Visibility

Struct fields are **public by default** - readable and writable wherever the struct itself is visible. Restrict a field with `private`; a private field is then accessible only from the **module that declares the struct** (enforced as `E0353`). Calling a function-typed field, `h.run(1)`, reads it, so a private one is refused outside that module as reading it is. Which module code is in is the module whose file it is written in, not the type it belongs to: a free function beside the struct may read the field, and an `implement` block written in another module may not, however it names the type. Visibility blocks group fields that share an access level:

```cryo
type struct Rect {
private:
    cached_area: int;   // only code in Rect's own module may touch this
public:
    width:  int;
    height: int;
}
```

A struct literal sets every field of the struct, including the ones it leaves to their defaults, so **a literal may be written only where every field is visible**. One private field and code outside the module cannot write the literal at all; it goes through a constructor the module provides. A field the literal leaves out and may not reach is refused by `E0353` alone, never also reported missing (`E0355`): writing it in would be refused the same way. Setting a private field is the more dangerous operation, not the less: reading one leaks information, while setting one breaks the invariant the field exists to protect, so there is no exception for construction.

```cryo
// module app::money
type struct Cents {
private:
    n: i64;
public:
    static of(n: i64) -> Cents { return Cents { n: n }; }   // the module builds it
}

// module app::report
const c: Cents = Cents { n: 5 };       // E0353: field `n` of `Cents` is private
const d: Cents = Cents::of(5);         // fine
```

Visibility may also be declared per-field with a leading `private` / `public`. Within a struct, only `public:` and `private:` blocks are valid; `protected:` is refused (`E0117`).

A member that a macro or a `#` call puts in a type is private to the module of the type and may also be used by the module its code is written in, so that code may use a member it adds. A method is declared in the module its declaration is written in: a `private` method in an `implement` block is private to the block's module, not to the module of the type it extends. A private method, static or not, is refused outside its module whether it is called or its path is named as a value: `Cents::round(5)` and `const f: (i64) -> i64 = Cents::round;` are both `E0353` in `app::report` when `static round(n: i64) -> i64` is private.

A destructure (`const { n: x }: Cents = c;`) binds every field of the type, so like a literal it may be written only where every field it binds is visible.

These rules hold for a generic struct's members exactly as for a concrete struct's: a private field of `Cell<T>` is refused outside its module whether it is reached through `Cell<i32>`, through a `&Cell<T>` in a generic body, by a literal or by a destructure, and so are its private methods and statics.

> Field visibility (a `private` *field*, `E0353`) is a different axis from a top-level type being `private` (`E0503` - see [section 13.4](#134-visibility)); both are scoped to the declaring module. A `public` struct may have `private` fields, and a `private` struct's fields are public to the rest of its own module.

Fields may declare **default values** with `= <expr>`. When a struct literal
omits a field that has a default, the default is used; a field with no default
must still be supplied, and omitting one is `E0355`. A default is a standalone
expression - it cannot reference the other fields - and is evaluated afresh at
each construction that omits the field.

A generic struct's literal follows the same rule whichever way its arguments
are given - written (`Settings::<i64> { .. }`), a generic body's own parameter
(`Settings::<T> { .. }`), or taken from the expected type or the field values
(`Settings { .. }`).

A default of a generic struct is checked once, where the struct declares it,
and must be a value of the field's type **whatever the arguments are**. One
that fits only some instances is refused there (`E0200`, or `E0214` for an
argument in it), whether or not a literal uses it: `start: T = 1` is no value
of `T` when `T` is `string`. What the parameter's bounds promise may be used,
as in `start: T = T::zero()` with `where T: Zero`; otherwise the field has no
default and each literal gives it.

```cryo
type struct Config {
    debug:   boolean = false;
    verbose: boolean = false;
    retries: i32     = 3;
}

const c: Config = Config {};              // -> { false, false, 3 }
const d: Config = Config { retries: 5 };  // -> { false, false, 5 } (supplied value wins)
// Omitting a field that has NO default is still `E0355`.

type struct Settings<T> {
    limit: i64       = 10;
    inner: T;
    extra: Option<T> = Option::None;
}

const s: Settings<i64> = Settings::<i64> { inner: 1 };  // -> { 10, 1, None }

type struct Counter<T> {
    start: T = 1;       // error[E0200]: `1` is a value of `T` only for some `T`
}
```

### 8.3 Methods

Methods are functions inside a struct body whose first parameter declares how the method takes the receiver:

- **`&this`**: shared (read-only) borrow. The body may not modify fields.
- **`mut &this`**: exclusive (mutating) borrow. The body may modify fields.
- **`this`** / **`mut this`**: by-value (consuming) receiver. The receiver is *moved* into the method; the caller's value is consumed and may not be used afterward. Use this for a method that dismantles a value - unwrapping it into its parts, or handing its storage off. `mut this` additionally lets the body reassign the receiver binding.

A receiver may be written with its type, as any parameter is: `this: &Rect` is `&this`, and `this: mut &Rect` is `mut &this`.

```cryo
type struct Rect {
    width:  int;
    height: int;

    area(&this) -> int {
        return this.width * this.height;
    }

    scale(mut &this, factor: int) -> void {
        this.width  = this.width  * factor;
        this.height = this.height * factor;
    }
}
```

The receiver shape is part of the signature, so a caller knows whether a method borrows or consumes the receiver without reading the body.

Every method that is not `static` writes its receiver: a method in a type body, an implement block or a trait with no receiver is refused where it is named (`E0118`), with a help naming the three forms. No form is assumed, since reading the receiver and changing it are different signatures. The receiver is the first parameter; one written after another is refused (`E0119`), with the fix that writes it first.

The receiver is the type the method is declared on, `This`. In a generic type's body that is the type over its own parameters, and in an `implement` block the type its head names, so a method of `type struct String<A = GlobalAllocator>` is a method of `String<NativeHeap>` as much as of `String<GlobalAllocator>`, and a method of `implement<A> trait Eq for String<A>` is one of every `String<A>`. A parameter's default never narrows it: the defaults fill a parameter a *use* of the type leaves out, and the receiver is not a use.

In a method on `string`, as on any type, `this` reads the receiver whatever it is written as, so `this.length()`, `const text: string = this;` and `*this` all read the `string`, as does `*this` in a generic body instantiated at `string`. `*s` on any other `string` is its first byte, a `char`.

A method is reached only by calling it.  `r.area` with no call, where `area` is a method and no field has that name, names no value and is refused (E0204), with help saying to call it.

#### Struct-destructuring bindings

A `const`/`mut` binding may use a **destructuring pattern** - `{ field, field, ... }` with a type annotation naming the struct - to move a struct's fields out into individually named locals. Each field is moved into a like-named local (field order need not match the declaration). This is the idiomatic companion to a consuming (`this`) receiver: binding the fields marks the receiver as *fully consumed*, so its automatic drop is suppressed and the fields can be handed off without a double free. Any bound field you don't move onward is dropped normally at the end of scope. A pattern binds every field, so a field the code does not use is bound to a name that begins with `_` (`alloc: _alloc`); a destructured local that is never used, under any other name, is warned about as any unused local is (`W0001`), with that rename as the fix. A tuple is taken apart the same way with a tuple pattern, `const (a, b) = pair;` ([section 2.6](#tuple-patterns)).

```cryo
import std::alloc::allocator::{ GlobalAllocator };

type struct Box<T, A = GlobalAllocator> {
    ptr:   T*;
    alloc: A;

    // Consume the Box and return its raw pointer, transferring ownership
    // to the caller. Destructuring `this` moves both fields out, so the
    // Box itself is not dropped (that would free `ptr`); `_alloc` is dropped
    // at function end (a no-op for GlobalAllocator).
    into_raw(mut this) -> T* {
        const { ptr, alloc: _alloc }: Box<T, A> = this;
        return ptr;
    }
}
```

### 8.4 Static Methods

A static method belongs to the type itself, not an instance. It is called with `::`.

```cryo
type struct Point {
    x: int;
    y: int;

    static new(x: int, y: int) -> Point {
        return Point { x: x, y: y };
    }

    static origin() -> Point {
        return Point { x: 0, y: 0 };
    }
}

const p: Point = Point::new(10, 20);
```

A struct has no constructor; a `static new(...)` factory is the idiom, and simply returns a struct literal.

A static method takes no receiver, so it is never called through a value: `p.origin()`, `this.origin()`, a call through a `Deref` value such as a `Box<Point>`, and a trait's static through a bounded parameter (`t.default()` under `T: Default`) or through `this` in a trait default are refused (`E0358`), with the call through the type (`Point::origin()`, `T::default()`) as the help.

### 8.5 Struct Literals

A struct literal names each field inside braces, and a name the type does not declare is refused (`E0204`). Only a struct or a union is written so: an enum's value is one of its variants, and a number, a tuple or a trait has no such literal (`E0209`, and `E0313` for a trait). A field is set once; one named twice is refused (`E0356`). Field order does not need to match declaration order, but every non-defaulted field must be specified. The values are evaluated in the order the literal writes them, and each is stored in its field as soon as it is evaluated.

```cryo
type struct Point { x: int; y: int; }

const p: Point = Point { y: 20, x: 10 };
```

An `#if` or a `#for` among the fields gives those in its braces, and `$` inserts the name of one ([section 3.4](#34-repeating-code)). The fields that are given are held to the same rules: each once, each declared, and every one that has no default.

### 8.6 Generic Structs

```cryo
type struct Pair<T> {
    first:  T;
    second: T;

    static new(a: T, b: T) -> Pair<T> {
        return Pair { first: a, second: b };
    }

    swap(mut &this) -> void where T: Copy {
        const temp: T = this.first;
        this.first  = this.second;
        this.second = temp;
    }
}

const ints: Pair<int>    = Pair::<int>::new(1, 2);
const strs: Pair<string> = Pair::<string>::new("hello", "world");
```

`Pair<int>` and `Pair<string>` are independent types. See [section 11.6](#116-monomorphisation).

A static call through a generic type's path calls the method of one instance, and something must say which: the owner's type arguments written on the path (`Pair::<int>::new(1, 2)`), the call's arguments (`Pair::new(a, b)` for `a, b: i64`), the expected type (`const p: Pair<int> = Pair::new(1, 2);`, a parameter, a return type, or what a `?` or a method call after it is to give) or the parameters' defaults (`String::new()`). A call none of them decides - `const v = Array::new();`, or `Array::new()` passed for a generic function's `[T]` - is refused where it is written (`E0307`), with the fix that writes the owner's arguments.

A generic struct's literal written without type arguments is one instance of it: the one its expected type names, or else the one its field values bind. Inside a generic body that instance may be over the body's own parameters, so `return Pair { first: a, second: b };` in `new` above is a `Pair<T>`, and `Holder { f: f }` returned from `function hold<F>(f: F) -> Holder<F>` is a `Holder<F>`. The owner's own literal follows the same rule: in a method of `type struct Two<A, B>` declared `-> Two<B, A>`, `return Two { a: this.b, b: this.a };` builds a `Two<B, A>`, not the `Two<A, B>` the method belongs to. With nothing expected, its fields decide it there as anywhere: in a method of `type struct Box<T> { f0: T; }`, `Box { f0: x }` with `x: u16` is a `Box<u16>`, and in `Box::make(Box { f0: p })`, the owner's arguments left to the call, the literal is a `Box<Pixel>` for `p: Pixel` and the call's owner `Box<Box<Pixel>>`; `Box { f0: this.f0 }` is the body's own `Box<T>`.

Where the field values bind the instance, a value in a field written over the struct's parameters is typed on its own, as a generic function's argument is: `Holder { inner: 3, peeked: Option::Some(2) }` is a `Holder<i32>` because `3` and `Some(2)` say so, and a variant's payload binds the parameters it carries (`Result::Ok(5)` binds the `T` of a field `Result<T, E>`, leaving `E` to the other fields). A value that only its field can type - `Option::None`, an empty `[]` - takes the instance's field once the other values have bound it. Every value is then checked against the instance's field, so `Pair { a: 1, b: true }` for `type struct Pair<T> { a: T; b: T; }` is refused (E0200) at `true`.

### 8.7 Unions

A `type union` is an untagged, C-style union: all fields occupy the **same** storage, overlapping at offset 0. The union's size is that of its largest member and its alignment that of its most-aligned member.

```cryo
type union Value {
    i: i64;
    f: f64;
    bytes: u8;
}
```

Here `sizeof(Value) == 8` - the size of the largest member (`i64`/`f64`), not their sum. Writing one member and reading another *reinterprets* the shared bytes:

```cryo
type union Value { i: i64; f: f64; bytes: u8; }

function main() -> i32 {
    mut v: Value = Value { i: 0 };
    v.f = 1.5;               // writes the 8-byte storage as an f64
    const bits: i64 = v.i;   // reads the same bytes back as an i64
    return 0;
}
```

A union is **untagged**: it carries no discriminant recording which member is active, so reading a member other than the one last written is the programmer's responsibility (the reinterpretation is well-defined; whether it's *meaningful* is not checked). When you want a tagged, exhaustively-checked sum type, use [`type enum`](#9-enums) instead.

**Literals.** A union literal initialises **exactly one** field; naming zero or more than one is a compile error (`E0363`):

```cryo
type union Value { i: i64; f: f64; bytes: u8; }

const ok:  Value = Value { i: 42 };       // OK
// const bad: Value = Value { i: 1, f: 2.0 };  // error E0363: exactly one field
```

**Methods.** Like structs, unions may declare methods inline (instance and `static`), or in an [`implement` block](#12-implement-blocks):

```cryo
type union Tagged {
    raw: i64;
    handle: i64;

    static from_raw(n: i64) -> Tagged { return Tagged { raw: n }; }
    get(&this) -> i64 { return this.raw; }
}
```

**Generics.** Unions may be parameterised:

```cryo
type union Either<A, B> {
    a: A;
    b: B;
}

const e: Either<i64, f64> = Either::<i64, f64> { a: 100 };
const f: Either<i64, f64> = Either { b: 1.5 };              // the instance expected
```

A generic union's literal written without type arguments is of the instance its expected type names, or of the one its field's value binds, as a [struct's](#86-generic-structs) is; where that leaves a parameter unknown (`Either { a: 100 }` alone does not say `B`), it is refused (`E0307`).

**Layout control.** `![repr(c)]` and `![align(N)]` apply to unions exactly as they do to structs (see [section 16](#16-directives-and-attributes)).

**Matching.** A union value is not matched variant-wise the way an enum is (there is no discriminant). You `match` on a *member's value* - e.g. `match (v.i) { 0 => ..., _ => ... }` - and `static match (T)` works inside a generic union's methods.

**Ownership.** A union's members are never auto-dropped, since the active member is unknown. If a union owns a resource, implement `Drop` for it (`implement trait Drop for Handle { drop(mut &this) -> void { ... } }`); an inherent method merely named `drop` is not a destructor ([section 15.2](#152-the-drop-trait)).

### 8.8 Constants

A type may declare named constants, reached through the type with `::`. A struct or union writes them in its body, beside its fields and methods, or in an `implement struct` (or `implement union`) block:

```cryo
type struct Point {
    x: i32;
    y: i32;

    const ORIGIN: Point = Point { x: 0, y: 0 };
    const DIMENSIONS: i32 = 2;

    static new(x: i32, y: i32) -> Point { return Point { x: x, y: y }; }
}

implement struct Point {
    const UNIT: Point = Point { x: 1, y: 1 };
}

const o: Point = Point::ORIGIN;
mut coordinates: [f64; Point::DIMENSIONS] = [0.0, 0.0];
```

An enum's constants go in an `implement enum` block, since its body holds only variants, and a primitive's in an `implement` block on the primitive ([section 12.3](#123-implement-blocks-on-primitives)):

```cryo
type enum Level { Quiet; Normal; Loud; }

implement enum Level {
    const DEFAULT: Level = Level::Normal;
}
```

**What a constant is.** The constant of a type without type parameters follows the rules of a module-level constant ([section 3](#3-variables-and-constants)): its initializer is folded into the program when it is a constant expression, and otherwise computed once, before `main`; its type annotation may be left to the initializer. It is one global with an address, so `&Point::ORIGIN` is a pointer to it. An integer constant folds wherever a compile-time integer is wanted, so it may size an array. A constant is reached through an alias of its type as through the type (`Int::ANSWER` with `type Int = i32;`), as an array length too.

**Names.** Inside the type, in its methods and in its constants' initializers, `This::ORIGIN` names the constant as `Point::ORIGIN` does. A constant is reached only through its type: `p.ORIGIN` on a value `p` is refused (`E0204`), with a help line giving `Point::ORIGIN`. A module-level constant of the same name is a different constant. A constant shares its name with no other member of its type - another constant, a field, a method in any `implement` block, or an enum variant (`E0205`).

**Visibility.** A constant is public by default; `private` (inline, or a `private:` block) confines it to the module that declares it, and reading it from another module is refused (`E0353`).

**On a generic type.** The constant of a generic type says its type (`E0245`), and has a value for each set of types the type is used with:

```cryo
type struct Ring<T> {
    items: [T];

    const BLOCK: i64 = 4096 / sizeof(T) as i64;
    const EMPTY: string = "nothing here";
}

function is_full(count: i64) -> boolean {
    return match (count) {
        Ring::<i64>::BLOCK => { true }
        _                  => { false }
    };
}
```

The type arguments are written after the type, `Ring::<i64>::BLOCK`, and may be left out where they are known: `This::BLOCK` in the type itself, an alias, `type Bytes = Ring<u8>;` with `Bytes::BLOCK`, and a constant whose type or place says them. `Ring::BLOCK` alone is refused, since it does not say which `T` (`E0307`).

Each value is worked out once while compiling, so reading it costs nothing when the program runs, and `&Ring::<i64>::BLOCK` is one address for the whole program. Everything in it must therefore be known while compiling (`E0255`): numbers, text, other constants, `sizeof`, tuples, structs, enums and fixed arrays of these, and calls of your own functions written with `#` ([section 3.1](#31-running-code-while-compiling)). A variable, a call without `#` and a growing array are not. A value that cannot be computed is refused (`E0650`) with the place that first used that constant: one that needs itself, or a division that is by zero for one of the types.

An array's length may be such a constant, `[u8; Table::<i32>::SLOTS]` with `const SLOTS: i64 = 16;`. Lengths are settled before the sizes of types are known, so one whose value has a `sizeof` in it is refused there (`E0239`), as the `sizeof` itself is.

A trait declares constants for its types the same way ([section 10.1](#101-declaring-a-trait)).

**Where a constant may not be written.**

- A constant is written with a value: `const EMPTY: Gauge;` is refused (`E0248`).
- A type declared inside a function body declares no constants (`E0249`); declare the type at module level.

---

## 9. Enums

Cryo enums are algebraic data types. Variants may be unit or carry a payload. The compiler enforces exhaustive matching.

### 9.1 Unit Enums

```cryo
type enum Color {
    Red;
    Green;
    Blue;
}

const c: Color = Color::Red;
```

Variants are accessed through the enum name with `::`, so `Color::Red` and `TrafficLight::Red` are unambiguous.

Variants may have explicit integer values for FFI or protocol encoding:

```cryo
type enum ErrorCode {
    Ok       = 0;
    NotFound = 404;
    Internal = 500;
}
```

A variant's value is its **discriminant**, and it is written as a compile-time integer: the set an array size accepts (an integer literal, a named `const`, a variant written through its enum, a cast between integer types, what a function gives while compiling, a macro's call whose value is one, and arithmetic, comparison, logical and bitwise operators over those). A variant with none takes the one after its predecessor's, and a first variant with none 0, so `{ A = 4; B; }` is 4 and 5.

```cryo
type enum Access : u32 {
    Read      = 1 << 0;
    Write     = 1 << 1;
    Execute   = 1 << 2;
    ReadWrite = Access::Read | Access::Write;
}
```

A discriminant's names mean what they mean where the enum is declared, as a constant's initializer's do, so the enum's own variants are written `Access::Read` there as everywhere outside the enum's body; a bare `Read` names a constant called `Read` if the module has one. A discriminant may name a later variant (`X = E::Y + 10; Y = 3;`). `sizeof` and `alignof` are not constants here: a tag is fixed before any layout is computed.

An enum value is not an integer, and an integer is not an enum value: one passed for the other's parameter is refused (E0214). `as` converts a variant to its discriminant (`Access::Read as u32`).

The other way round, an enum that lists `FromNumber` finds the variant a number stands for:

```cryo
import std::core::convert::{ FromNumber };

type enum Opcode : u8 with [FromNumber] { Load = 1; Store = 2; Halt = 8; }

function main() -> i32 {
    const read: Option<Opcode> = Opcode::from_number(8);     // Some(Opcode::Halt)
    const none: Option<Opcode> = Opcode::from_number(264);   // None, and not Halt
    return if (read.is_some() && none.is_none()) { 0 } else { 1 };
}
```

`from_number` takes an integer of any type and looks at all of it, so a number too large for the enum is no variant's. `8 as Opcode` checks nothing and is for a number already known to be one of the enum's.

A base that is no integer type is refused where it is written (E0066): `: string`, `: f64`, and `: boolean` and `: char` too. Refused at the variant:

- a discriminant that is not a compile-time integer - a float literal, a call, two that name each other (E0065);
- an operation in one that overflows its operands' type (E0465);
- a value no 64-bit pattern holds, written or taken after a predecessor at `u64::MAX` (E0010);
- a value the enum's declared base type does not hold, written or taken after its predecessor's: `: u8` with `= 256`, or `= -1` under an unsigned base (E0010). A `usize` or `isize` base holds only what it holds on every target, as a literal of that type does;
- two variants with the same value, however each was reached (E0064).

### 9.2 Variants with Payloads

A variant can carry one or more values:

```cryo
type enum Shape {
    Circle(f64);
    Rectangle(f64, f64);
    Point;
}

const s: Shape = Shape::Circle(5.0);
```

A `Shape` value is always exactly one variant; the compiler tracks which one and enforces exhaustive matching.

### 9.3 Generic Enums

Enums can be parameterised over types. The standard library's `Option` and `Result` are the canonical examples:

```cryo
type enum Option<T> {
    Some(T);
    None;
}

type enum Result<T, E> {
    Ok(T);
    Err(E);
}

const v: Option<int>          = Option::Some(42);
const r: Result<string, int>  = Result::Ok("success");
```

Each instantiation is an independent type at the machine level; `Option<int>` and `Option<string>` share no runtime representation.

A variant constructs one instantiation, and something must say which: type arguments written on the path (`Option::<i32>::None`, `Result::Ok::<i32, i32>(4)`), the expected type (an annotation, a parameter, a return type), or the variant's own arguments (`Option::Some(42)` is an `Option<i32>`). The expected type reaches each arm of an `if`, `?:` or `match` expression standing where it is expected, so in `take(if (c) { Option::None } else { found })` the `None` is the instance `take`'s parameter names, as it is in an annotated declaration's initializer. A variant nothing instantiates - `const n = Option::None;`, or `Result::Ok(1)` with `E` unbound - is refused (`E0307`). A variant's arguments are checked against its payloads in the instantiation it constructs, as a call's are against its parameters, however that instantiation is named and in a non-generic enum too: `Result::<i32, i32>::Ok("x")`, `Option::Some(w)` where an `Option<i64>` is expected and `w` is a struct, and `Slot::Full(w)` for a `Full(i64)` payload are refused (`E0214`). It is constructed with as many as it holds: fewer or more are refused (`E0216`, `E0215`), and so is a variant that holds something named without it, as a value or a function (`Shape::Circle` alone, `E0216`). An argument converts there as it does at a parameter, so `Option::Some(&c)` where an `Option<virtual &Shape>` is expected holds a trait object ([section 10.7](#107-trait-objects)), and in `Option::<u8>::Some(200)` the literal is a `u8`. A value given where the payload is a reference to its type is borrowed, as a value passed to a reference parameter is, and the payload holds its address; since the payload outlives the construction, that borrow warns (`W0023`) unless it is written (`Option::Some(&detail)`), and a later 1.x release refuses it.

### 9.4 Methods on Enums

Enums cannot declare methods inline. Methods are added via an `implement` block, which is also how the standard library gives `Option` and `Result` their rich API, and where an enum's constants are declared ([section 8.8](#88-constants)):

```cryo
import std::core::intrinsics;

type enum Maybe<T> {
    Some(T);
    None;
}

implement enum Maybe<T> {
    is_some(&this) -> boolean {
        match (this) {
            Maybe::Some(_) => { return true; }
            Maybe::None    => { return false; }
        }
    }

    unwrap(&this) -> T where T: Copy {
        match (this) {
            Maybe::Some(value) => { return value; }
            Maybe::None        => {
                panic("unwrap on None", intrinsics::location());
            }
        }
    }
}
```

Two of `Option`'s methods move a value out of an option in place, each returning what it held as an `Option` of its own: `take(mut &this)` leaves `None` behind, and `replace(mut &this, value: T)` leaves `Some(value)`. The returned option is the only owner of the previous value, so releasing it - or discarding it, as `slot.replace(next);` does - releases what the option held, and nothing is released twice.

See [section 12](#12-implement-blocks) for the full implement-block grammar.

---

## 10. Traits

A trait names a set of methods that a type may implement. Traits are how generic code expresses requirements on its type parameters and how the standard library models capabilities such as equality, ordering, hashing, formatting, and I/O.

### 10.1 Declaring a Trait

```cryo
type trait Shape {
    area(&this) -> i64;
    same_size(&this, other: &This) -> boolean;
}
```

Inside the trait body, `This` refers to the implementing type. Methods may have default bodies:

```cryo
import std::collections::array::{ Array };
import std::io::error::{ IoError };

type trait Read {
    read(mut &this, buf: mut u8*, len: i64) -> Result<i64, IoError>;

    /// Default: keep reading until end-of-stream or error.
    read_all(mut &this, out: mut &Array<u8>) -> Result<i64, IoError> {
        mut chunk: [u8; 64] = [0; 64];
        mut total: i64 = 0;
        mut count: i64 = this.read(&chunk[0], 64)?;
        while (count > 0) {
            for (i in 0..count) { out.push(chunk[i]); }
            total = total + count;
            count = this.read(&chunk[0], 64)?;
        }
        return Result::Ok(total);
    }
}
```

A default body is written over `This`, bounded by its trait alone, and a method call in it on a value of type `This` (`this.read(...)`, or `other.compare(...)` with `other: &This`) names the trait's method. Each implementation's copy of the default calls that implementation's own: not a method of the type's own of the same name, and, for a trait implemented at several arguments (`Measure<i64>` and `Measure<i32>` for `Square`), not another of its implementations'.

**Constants.** A trait may declare constants, which each type that implements it has. One written without a value is given by every implementation, and one with a value may be left out by an implementation, which then has the trait's:

```cryo
import std::fmt;

type trait Limited {
    const LIMIT: i64;
    const NAME: string = "value";
    const HALF: i64 = This::LIMIT / 2;
}

type struct Speed { value: i64; }

implement trait Limited for Speed {
    const LIMIT = 120;
    const NAME = "speed";
}

function told<T>(value: i64) -> void
where T: Limited {
    match (value) {
        T::LIMIT => { fmt::println(f"{T::NAME}: at the limit"); }
        _        => { fmt::println(f"{T::NAME}: {value} of {T::LIMIT}, half is {T::HALF}"); }
    }
}

function main() -> i32 {
    told::<Speed>(100);              // speed: 100 of 120, half is 60
    return (Speed::HALF - 60) as i32;
}
```

The trait says the type of each (`E0245`); an implementation may leave it out, and one it writes must be the trait's. An implementation that leaves out a constant without a value, or gives one the trait does not declare, is refused (`E0312`). A constant is read through a type, `Speed::LIMIT`, `This::LIMIT` or `T::LIMIT` with `T` bounded by the trait; `Limited::LIMIT` names no type's (`E0233`). Where two traits give a type a constant of one name, `(Limited for Speed)::LIMIT` says which. What the value may be is said in [section 8.8](#88-constants). A value behind a trait object does not say its type, so its constants are not read through it.

A trait declares each method name once: its methods are found by name alone, so a second method of a name the trait already declares is refused at its name (`E0205`: "the method `area` is declared twice in this trait"), whatever its parameters.

A trait may inherit from a base trait; implementations of the derived trait must also implement the base:

```cryo
type trait Ord : Eq {
    compare(&this, other: &This) -> Ordering;
}
```

An implementation of the derived trait for a type that does not implement the base is refused where the `implement` block is written (`E0312`: "`Square` does not implement `Eq`, which `Ord` requires, so `Square` cannot implement `Ord`"). A base written with arguments, `type trait Sized<U> : Measure<U>`, must be implemented at them, with the derived implementation's arguments put in: `Sized<i64>` for a type needs `Measure<i64>` for it. A generic implementation, `implement<T> trait Ord for Box<T>`, needs an implementation of the base for the same generic type, whose where-clause is not compared with the derived one's.

A trait's type parameter may have a default, written as a type's is ([section 11.2](#112-generic-structs)), and a use of the trait that leaves the argument out gets the default. The uses of a trait are an implementation head, a bound and a supertrait:

```cryo
type trait Same<Rhs = This> {
    same(&this, other: &Rhs) -> boolean;
}
type trait Close : Same { }                                     // Close : Same<This>

type struct Meters { value: i64; }
type struct Feet { value: i64; }

implement trait Same for struct Meters {                        // Same<Meters>
    same(&this, other: &Meters) -> boolean { return this.value == other.value; }
}
implement trait Same<Feet> for struct Meters {                  // a second implementation
    same(&this, other: &Feet) -> boolean { return this.value * 3 == other.value; }
}
function both<T>(a: &T, b: &T) -> boolean where T: Same {       // T: Same<T>
    return a.same(b);
}
```

The default is answered where the trait is declared, not where it is used: its names mean what they mean in the trait's own scope, `This` is the type the trait is used on (the type an implementation is for, a bound's subject, the type implementing the subtrait, or the subject of a bound naming the subtrait: `where T: Close` gives `T: Same`, which is `T: Same<T>`), and a default may name the parameters ahead of it (`type trait Mix<A, B = A>`). A diagnostic spells a trait as a use would write it, leaving out each trailing argument its default gives (`E0306`, "the trait bound `U: Same` is not satisfied"). A type implementing the trait at the default and at a written argument has two implementations, told apart by the argument: with `Meters` above, `both(&m, &n)` takes the first and `m.same(&feet)` the second, and a type implementing only `Same<Feet>` does not meet `where T: Same` (`E0306`, "the trait bound `Meters: Same` is not satisfied"). An implementation head may leave out only parameters that have a default, and one leaving out a parameter without one is refused where the trait is written (`E0317`, "`Mix` takes at least 1 type argument in an implementation, and 0 are written"). An object type writes every parameter and associated type of its trait ([section 10.7](#107-trait-objects)); a default does not fill one there.

A trait is not a type. Written where a value's type goes - `p: Shape`, a return type, a field, a local, a type argument, an alias's target - it is refused where it is written (`E0313`), and so are `&Shape` and `Shape*` with `Shape` a trait. Code that accepts any type implementing a trait takes a bounded type parameter instead ([section 10.3](#103-trait-bounds-with-where)), or a trait object ([section 10.7](#107-trait-objects)):

```cryo
function area_of(p: Shape) -> i32 { ... }                      // error[E0313]: `Shape` is a trait, not a type
function area_of(p: &Shape) -> i32 { ... }                     // error[E0313]: `Shape` is a trait, so `&Shape` is not a type
function area_of<T>(p: &T) -> i32 where T: Shape { ... }       // ok: one copy per implementing type
function area_of(p: virtual &Shape) -> i32 { ... }             // a trait object: one copy for every type
```

`&This` inside a trait names the implementing type and is not a trait object.

### 10.2 Implementing a Trait

`implement trait <Trait> for <Type> { ... }` provides the method bodies for a concrete type.

```cryo
import std::core::cmp::{ Ordering };

type struct Celsius { degrees: i32; }

implement trait Eq for Celsius {
    equals(&this, other: &Celsius) -> boolean {
        return this.degrees == other.degrees;
    }
}

implement trait Ord for Celsius {
    compare(&this, other: &Celsius) -> Ordering {
        if (this.degrees < other.degrees) { return Ordering::Less;    }
        if (this.degrees > other.degrees) { return Ordering::Greater; }
        return Ordering::Equal;
    }
}
```

You may implement a trait for any type a program can name, including primitive types.

An implementation's methods are the trait's methods, each with the signature the trait declares, read with `This` as the type implemented for (written as `This`, or as the type itself over the head's own parameters, `Wrap<T>` in `implement<T> trait Tr for Wrap<T>`), the trait's parameters as the head's arguments, its associated types as the implementation binds them, and a method's own type parameters by position, whatever they are named. Every disagreement is refused at the method, or at the head for a missing one (`E0312`):

- a method the trait declares without a body is missing; one the trait gives a body may be left out, and the trait's body is used;
- a method the trait does not declare;
- a static method written with a receiver, or the reverse;
- a receiver of another form (`this`, `&this`, `mut &this`);
- a different number of the method's own type parameters, or of its parameters;
- a parameter of another type, or another return type.

```cryo
type trait Shape {
    area(&this) -> i32;
    scale(mut &this, k: i32) -> void;
}

implement trait Shape for struct Sq {
    area(&this) -> i64 { ... }            // error[E0312]: `area` returns `i32` in trait `Shape`, but `i64` here
    scale(&this, k: i32) -> void { ... }  // error[E0312]: `scale` takes `mut &this` in trait `Shape`, but `&this` here
}
```

A trait has at most one implementation for any type, and that is decided by the heads alone. Two implementations of one trait whose heads unify - some type both would accept - are refused at the later one (`E0308`), whether the heads are identical, one generic and one concrete (`Show for Wrap<T>` beside `Show for Wrap<i32>`: a `Wrap<i32>` would select both), or told apart only by their `where` clauses (`Emit for Holder<T> where T: Alpha` beside `Emit for Holder<T> where T: Beta`: a bound narrows which types a head is for but nothing can prove two bounds disjoint). There is no specialisation and no selection by declaration order. Heads that no type satisfies together are distinct implementations: `Show for Pair<T, T>` beside `Show for Pair<i32, u8>`, or `From<i8> for u64` beside `From<u8> for u64`. A `where` bound does keep two heads apart where they meet at one named type: when the heads unify with every parameter of both standing for a named type, they would both be selected only for that type at those trait arguments, and a head whose bounds that type does not meet does not accept it. `From<E> for ErrorReport where E: Error` beside `From<T> for T` meet only at `From<ErrorReport> for ErrorReport`, so while `ErrorReport` implements no `Error` the two are distinct, and an implementation of `Error` for `ErrorReport`, in any module, makes them overlap (`E0308`).

An implementation's target may be a parameter of its own: `implement<T> trait Make<T> for T` implements `Make<T>` for every type `T`. A bound is satisfied by it (`where F: Make<E>` with `F` and `E` the same type), and so, when the implementation has no `where` clause, is a bound on a generic body's own type parameter: in `function pass<T>(value: T) -> T`, a call needing `T: Make<T>` is accepted with no bound written, since every copy of the body has it. It gives the parameter only what it writes (`T: Make<i64>` is still refused, `E0306`), and an implementation with a `where` clause does not answer for a parameter, which each copy would meet or not on its own. A bound is not a lookup: `T::make(value)` on a parameter with no bound naming the trait finds no method (`E0358`), nor does a call on a type over one, as `Holder<T>` is, and neither does `T::from(value)` beside `From<T> for T`; the body writes the bound, `where T: Make<T>`, and the call then finds the method through it. Besides bounds, a call through a type's path reaches it when the arguments select none of the type's own methods of that name (`i32::make(11)`, and `Wide::make(w)` beside `Wide`'s own `Make<i32>`, whose `Wide::make(3)` runs `Wide`'s), and each type runs its own copy of its methods. It overlaps every head of the trait that some type would satisfy together with it: `Make<Wide> for Wide` and a second `Make<U> for U` are refused (`E0308`), `Make<i32> for Wide` is not, since `Make<T> for T` gives `Wide` only `Make<Wide>`. Such a head's methods may take a receiver, `&this` being a `&T`.

An implementation may be written for references: `implement<T> trait Describe for &T where T: Describe` implements `Describe` for every `&T` whose `T` meets the bound, and `for mut &T` for the mutable references alone. The name after `&` is a type parameter of the implementation's own; a reference to a named type (`for &i64`) or to an instantiation (`for &Holder<T>`) is refused (`E0104`). Inside it `&this` is a `& &T`, so `*this` is the reference and `(*this).describe()` the referent's method, while `this.describe()` - a call the bound `T: Describe` answers - is the referent's too. A reference meets a bound only through such an implementation, and a call through the bound runs that implementation's method: in `function through<D>(value: &D) -> i64 where D: Describe { return value.describe(); }`, `through(&r)` with `r: &i64` binds `D` to `&i64` and runs the implementation for references, never `i64`'s method. It overlaps a head for every type (`for T`) and any other head for references to a type its parameter can be (`for &X`); `for &T` and `for mut &T` do not overlap. Which method a call on a reference names is in [section 12.4](#124-which-method-a-call-names). The standard library implements `Eq` and `Ord` this way for both `&T` and `mut &T` where `T` has them: a reference equals and orders as the value it refers to, so `Array<&i64>.sort()` sorts by the values, never by the addresses.

An implementation may be written for a tuple: its target is the tuple type, whose elements are types or parameters of the implementation's own.

```cryo
type trait Area { area(&this) -> i64; }

implement trait Area for i64 { area(&this) -> i64 { return *this * *this; } }

implement<A, B> trait Area for (A, B)
where A: Area, B: Area {
    area(&this) -> i64 { return this.0.area() + this.1.area(); }
}
```

`(3, 4).area()` is then 25 with both numbers an `i64`, and a `(A, B)` meets the bound `T: Area` where `A` and `B` do. Each number of elements is a type of its own, so `(A, B)` says nothing of `(A, B, C)`, and a tuple of one element is written `(A,)`. The tuple's static methods are called through an alias or a type parameter: `type Pair = (i64, i64);` and `Pair::default()`. Two heads for tuples overlap as any others do: `for (A, B)` and `for (i64, i64)` are refused together (`E0308`). A tuple has no methods but those of traits, so `implement (A, B) { ... }` is refused (`E0104`), and so are a tuple after `&` or after `struct`, and a single type in parentheses, `for (i64)`.

### 10.3 Trait Bounds with `where`

A generic parameter is constrained to types that implement specific traits via a `where` clause:

```cryo
function smallest<T>(xs: &Array<T>) -> Option<T>
    where T: Ord + Copy {
    if (xs.length() == 0) { return Option::None; }
    mut best: T = xs.get(0).unwrap();
    for (mut i: i64 = 1; i < xs.length(); i++) {
        const next: T = xs.get(i).unwrap();
        if (next.compare(&best) == Ordering::Less) {
            best = next;
        }
    }
    return Option::Some(best);
}
```

Multiple bounds on the same parameter are joined with `+`. Multiple constrained parameters are separated with `,`:

```cryo
import std::core::hash::{ Hash };

function keep<T, V>(key: T, value: V) -> T where T: Hash + Eq, V: Clone { return key; }
```

A bound on a parameter may also be written where the parameter is declared: `<T: Ord + Copy>` means exactly `where T: Ord + Copy`. The two forms merge, so `type struct Pair<T: Clone> where T: Default` gives `T` both traits, and each is checked and assumed as the other is. The inline form is accepted wherever a `where` clause is, and nowhere else: a trait or a type alias takes neither, and a bound on one of their parameters is refused (E0101).

```cryo
import std::fmt::display::{ Display };

type trait Describe { describe(&this) -> i32; }
type struct Holder<T> { inner: T; }

function largest<T: Ord>(items: &[T]) -> &T { return items.get_reference(0).unwrap(); }
implement<T: Display> trait Describe for struct Holder<T> { describe(&this) -> i32 { return 1; } }
```

A `where` clause is written on functions and methods, on `implement` blocks, and on type declarations — a struct, union or enum — after the parameter list and before the body:

```cryo
type trait Tagged { tag(&this) -> i32; }

type struct Holder<T> where T: Tagged {
    inner: T;
    label(&this) -> i32 { return this.inner.tag(); }   // reached through the bound
}

type enum Slot<T> where T: Tagged {
    Empty;
    Full(T);
}
```

Every trait a bound or a supertrait names must be one in scope where it is written; a name that finds none is refused there (E0242, "cannot find trait `X` in this scope"), whether or not anything calls through the bound.

A call to a function or method with bounds is checked at the type arguments it binds, and a bound on a trait written with arguments holds only where an implementation binds the trait at those arguments: under `where F: From<E>`, `convert::<Unrelated, Plain>(x)` is refused where it is written (E0306, "the trait bound `Plain: From<Unrelated>` is not satisfied") although `Plain` implements `From` of itself. A refused call still has the type its return names with its type arguments put in - `min(a, b)` on two `Plain`s is a `Plain` - so a typed binding of its result is not refused a second time. An associated type written positionally (`where P: Produce<O>`) is such an argument. A bound's arguments fill the trait's type parameters, then its own associated types, in the order the trait declares them, and a bound writing more arguments than that is refused where it is written (E0317, "`IndexMutable` takes at most 1 type argument in a bound, and 2 are written") - in a where clause, as a supertrait, and as an associated type's declared bound alike. A supertrait's associated types are not positions of the trait's: `IndexMutable<Idx>` takes one argument, and `where C: IndexMutable<u64>, C: Index<u64, i32>` says what `IndexMutable<u64, i32>` would have meant. An implementation's arguments are compared as the types they denote: `type Output = Array<u8>;` leaves `Array`'s allocator to its default, and is the type `[u8]`.

```cryo
type trait Sub : Missing { go(&this) -> i32; }                // error[E0242]: cannot find trait `Missing` in this scope
function f<T>(x: &T) -> i32 where T: Nowhere { return 1; }    // error[E0242]: cannot find trait `Nowhere` in this scope
```

A type's bound is checked once per instantiation: `Holder<Plain>` with a `Plain` that does not implement `Tagged` is an error (E0306) at the annotation that wrote it, with the bound as declared beside it. An instantiation reached without an annotation — a literal, a static call — is refused the same way where it is specialised.

A function's or method's bound may be written on any type, not only on a parameter: a named type (`where HighError: From<E>`) or an instantiation (`where Wrapper<T>: Describe`). Inside the body the bound is an assumption, as a parameter's is: a path through the type (`HighError::from(e)`) whose arguments are the ones the bound's trait takes at the bound's arguments calls that trait's member, a `?` converts through it, and a method call on a value of the type (`w.describe()`) reaches the bound's trait. The type's own methods still outrank the trait's ([section 12.4](#124-which-method-a-call-names)): when `HighError` declares a `from` of its own that takes `e`, `HighError::from(e)` calls it, and the impl-qualified path `(From<E> for HighError)::from(e)` names the bound's. A `?` always converts through `From`. Each instantiation calls the implementation its own types select - `lift::<LowError>` the `From<LowError>` implementation, `lift::<MiddleError>` the `From<MiddleError>` one - and a call whose types select none is refused where it is written (E0306), naming the trait with its arguments: "the trait bound `HighError: From<OtherError>` is not satisfied". A path whose arguments the bound's trait does not take is the type's own, as without the bound.

```cryo
import std::core::convert::{ From };

type struct LowError { code: i32; }
type struct HighError { code: i32; }
implement trait From<LowError> for HighError {
    static from(value: LowError) -> HighError { return HighError { code: value.code }; }
}

type trait Describe { describe(&this) -> i32; }
type struct Wrapper<T> { value: T; }

function lift<E>(r: Result<i32, E>) -> Result<i32, HighError> where HighError: From<E> {
    const n: i32 = r?;                 // Err(HighError::from(e)), through the bound
    return Result::Ok(n);
}

function describe_it<T>(w: &Wrapper<T>) -> i32 where Wrapper<T>: Describe {
    return w.describe();               // Describe for Wrapper<i32>, or for Wrapper<i64>, per instantiation
}
```

Such a bound may be written on a type declaration or an `implement` block as well, and means the same there. In the declaration's methods it is an assumption, as a function's is. On a type declaration it is checked for every instantiation: `Converter<OtherError>` below is refused (E0306), naming the bound and the trait with its arguments. On an `implement` block it is a condition on the implementation applying: `Holder<E>` implements `Describe` for exactly the `E` that `HighError` converts from, so a call needing `Holder<OtherError>: Describe` is refused, and a non-generic block (`implement trait Describe for Plain where HighError: From<LowError>`) applies when its bound holds as written. A condition that asks for the trait again at a type no smaller than the one implemented (`implement<T> trait Grows for struct Layer<T> where Layer<Layer<T>>: Grows`) asks without end: after 16 such steps the question is stopped and the build refused (E0900), where the bound is asked - a copy's bound, or a call in a generic body, whether or not anything instantiates the body.

```cryo
import std::core::convert::{ From };

type struct LowError { code: i32; }
type struct HighError { code: i32; }
implement trait From<LowError> for HighError {
    static from(value: LowError) -> HighError { return HighError { code: value.code }; }
}

type trait Describe { describe(&this) -> i32; }
type struct Holder<E> { tag: i32; error: E; }

type struct Converter<E> where HighError: From<E> {
    tag: i32;
    static convert(error: E) -> HighError { return HighError::from(error); }
}

implement<E> trait Describe for struct Holder<E> where HighError: From<E> {
    describe(&this) -> i32 { return this.tag; }
}
```

Inside the body that declares it, a parameter has only the methods its bounds give it. A method call on a parameter that no bound in scope names — the function's `where` clause, the enclosing `implement` block's, or the type declaration's — is an error (E0358) where the call is written, whether or not anything instantiates the body.

```cryo
type struct Sink<W> {
    w: W;
    total(&this) -> u64 { return this.w.count(); }   // error[E0358]: no method named `count` found on type `W`
}
```

The same holds for a **call** that needs a bound. A generic body that passes its own parameter to a function or method whose `where` clause bounds it is refused at the call (E0306) unless a bound in scope gives that trait - the body's own clause, a trait it is a supertrait of, the enclosing `implement` block's or the type declaration's - whether or not anything instantiates the body. A structural marker (`Copy`, `Send`, `Sync`) required of a type that names a parameter (`Wrap<T>: Send`) is decided by each instantiation, since such a type has no shape to walk until its parameters are bound.

```cryo
function largest<T>(a: T, b: T) -> T where T: Ord { if (a > b) { return a; } return b; }
function pick<T>(a: T, b: T) -> T { return largest(a, b); }                   // error[E0306]: the trait bound `T: Ord` is not satisfied
function pick_ordered<T>(a: T, b: T) -> T where T: Ord { return largest(a, b); }  // fine
```

The same holds for **operators** and **fields**. An operator applies to a parameter only when a bound licenses it - the language's own trait for that operator (`Add` for `+`, `Ord` for `<`, `Eq` for `==`; see [section 10.6](#106-operator-overloading)) - and a bound never gives a parameter fields, whatever the type it is later instantiated with declares. Both are refused on the generic body, whether or not anything instantiates it:

```cryo
function add<T>(a: T, b: T) -> T { return a + b; }                      // error[E0229]: the `+` operator cannot be applied to `T`: its bounds do not give it `std::core::ops::Add`
function less<T>(a: T, b: T) -> boolean where T: Ord { return a < b; }  // fine: `Ord` licenses `<`

type struct Cell<T, A> { v: T; tag: A; }
implement struct Cell<T, A> {
    tagged(&this) -> i32 { return this.tag.n; }    // error[E0204]: no field `n` on type `A`
    tag_ref(&this) -> &A { return &this.tag; }     // fine; read `.n` where `A` is a concrete type
}
```

A user trait that is merely *named* `Add` does not license `+`; the bound must name the language's trait (`std::core::ops::Add`, in the prelude).

Inside the body, a parameter is **one type**: a binding, a `return`, an assignment, a branch or a call's argument that expects `T` takes a value of type `T` and nothing else, whatever `T` is later instantiated with. `Array::get` answers `Option<T>`, so it is matched or unwrapped before it is used as a `T`. A method whose own `where` clause constrains the owner's parameter (`get` requires `T: Copy`) is callable on the body's `Array<T>` only when the body's bounds give `T` that trait. Inside a `static match (T)` arm, `T` is the arm's type, and that includes the declared return type and a field declared `T`:

```cryo
function first<T>(xs: &Array<T>) -> T where T: Copy {
    const v: T = xs.get(0);           // error[E0200]: expected `T`, found `Option<T>`
    return v;
}

function push_first<T>(xs: mut &Array<T>) -> void where T: Copy {
    xs.push(xs.get(0));               // error[E0214]: expected `T`, found `Option<T>`
}

function first_of<T>(xs: &Array<T>) -> Option<T> where T: Clone {
    return xs.get(0);                 // error[E0358]: the trait bound `T: Copy` is not satisfied
}

function halve<T>(x: T) -> T {
    static match (T) {
        f64 => { const h: f64 = x / 2.0; return h; }   // fine: in this arm `T` is `f64`
        _   => { return x; }
    }
}
```

### 10.4 Standard Library Traits

| Trait                                                                                                         | Purpose                                                                                                           |
| ------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------- |
| `Copy`                                                                                                        | Marker for types that are bitwise-copyable (no `Drop` impl).                                                      |
| `Primitive`, `Numeric` (`: Primitive`), `Integer` (`: Numeric`), `SignedInteger` / `UnsignedInteger` (`: Integer`), `Float` (`: Numeric`), `Bitwise` | The primitive traits: markers the built-in value types alone have - see [section 11.8](#118-primitive-traits).    |
| `Drop`                                                                                                        | Explicit destructor; types implementing it are non-`Copy`.                                                        |
| `Clone`                                                                                                       | Explicit deep duplication via `clone()`.                                                                          |
| `Default`                                                                                                     | A canonical zero value: `static default() -> This`.                                                               |
| `Eq`                                                                                                          | Equality (backs `==` / `!=`; see [section 10.6](#106-operator-overloading)). On `f32` / `f64` it is the IEEE `==`: `0.0` equals `-0.0`, a NaN equals nothing, itself included. |
| `Ord` (`: Eq`)                                                                                                | Total ordering via `compare(...) -> Ordering` (backs `< > <= >=`). `f32` / `f64` implement none - no total order agrees with an equality under which NaN is unequal to itself; `total_compare` on each float type is the explicit IEEE total order (`-NaN < -inf < ... < -0.0 < +0.0 < ... < +inf < +NaN`), for sorting. |
| `Hash`                                                                                                        | Type-level hashing into a `Hasher`. A float hashes as it compares: the two zeros alike, every NaN as one value - and since a NaN equals nothing, a NaN key is never found again. |
| `Add`/`Sub`/`Mul`/`Div`/`Rem`, `Neg`, `BitAnd`/`BitOr`/`BitXor`/`Shl`/`Shr`, each of the two-sided ones in place (`AddAssign` and so on), `Not`/`BitNot`, `Index`/`IndexMutable`, `Deref`/`DerefMutable` | Operator overloading - see [section 10.6](#106-operator-overloading).                                             |
| `Iterator`                                                                                                    | Lazy sequence with an associated `Item` and `next() -> Option<Item>` (see [section 10.5](#105-associated-types)). |
| `From<T>` / `Into<T>`                                                                                         | Infallible conversions.                                                                                           |
| `TryFrom<T>` / `TryInto<T>`                                                                                   | Fallible conversions returning `Result`.                                                                          |
| `Read` / `Write`                                                                                              | Byte-level I/O.                                                                                                   |
| `Display` / `Debug`                                                                                           | Formatting.                                                                                                       |
| `FormatWrite`                                                                                                    | Sink trait for the formatter.                                                                                     |
| `Allocator`                                                                                                   | Heap allocation strategy.                                                                                         |

Every standard-library trait is declared in [`stdlib/core/`](../stdlib/core/) with the exception of `Read`/`Write` (in `stdlib/io/traits.cryo`), `Display`/`Debug`/`FormatWrite` (in `stdlib/fmt/`), and `Allocator` (in `stdlib/alloc/allocator.cryo`).

The collection iterator entry points (`Array::iter`, `HashMap::keys`/`values`, `Str::split`, ...) return [`implement Iterator<...>`](#211-opaque-types-implement-trait) rather than naming their concrete cursor structs, so you consume them through the trait and a `for-in` loop without ever spelling the underlying type.

### 10.5 Associated Types

A trait may declare an **associated type** - a type that each implementation
supplies, named once in the trait and referred to by every method. The
standard `Iterator` is written this way:

```cryo
type trait Iterator {
    type Item;                              // each impl chooses its element type
    next(mut &this) -> Option<This::Item>;  // `This::Item` projects it
    // ... defaults (count, fold, map, filter, ...) all in terms of This::Item ...
}
```

`This::Item` is a **projection**: inside the trait it stands for "the `Item`
this implementation bound". Projections also work off a generic parameter - a
generic adapter names its source's element as `I::Item`:

```cryo
type struct MapIterator<I, Mapper, O> where I: Iterator, Mapper: (I::Item) -> O { inner: I; f: Mapper; }
```

A projection is answered by the parameter's bounds, so `I::Item` needs a bound on `I` whose trait declares `Item`. Without one, or when no bound's trait declares the name, the projection is refused where it is written (E0203, "associated type `Item` not found for `I`"). A bound on a trait that *inherits* `Iterator` answers too: the projection resolves through the bound trait's supertraits.

```cryo
type trait DoubleEnded : Iterator { next_back(mut &this) -> Option<This::Item>; }

function first<I>(it: mut &I) -> Option<I::Item> where I: DoubleEnded {   // Iterator's `Item`
    return it.next();
}

type struct Loose<I> { f: () -> I::Item; }   // error[E0203]: associated type `Item` not found for `I`
```

In a generic body a projection is the type a bound on its base writes for it, or a supertrait of the bound's trait, or the implementation the body belongs to: under `where I: Iterator<T>`, `I::Item` is `T`, and either spelling stands where the other is declared. A projection none of them writes a type for is a type of its own, equal to itself alone, as a type parameter is: a value of another type is refused where it is declared, and a value of it where another type is (E0200, or E0214 for an argument), whatever the types the body is used at:

```cryo
function first_of<I, T>(mut it: I) -> Option<T> where I: Iterator<T> {
    const item: Option<I::Item> = it.next();
    return item;                    // `I::Item` is `T`
}

function total<I>(mut it: I) -> i64 where I: Iterator {
    return it.next().unwrap();      // error[E0200]: expected `i64`, found `I::Item`; write `I: Iterator<i64>`
}
```

A projection may be the subject of a bound itself: `where C: Source, C::Item: Put` gives a value of type `C::Item` the methods of `Put` in the body, and each copy of the body calls the implementation of `Put` for its own `Item`, which may be an implementation for every reference (`implement<T> trait Put for mut &T where T: Put`) when `Item` is one. Such a bound is checked where a call binds the parameters, as a bound on a parameter is: `store(&plain)` with `plain`'s `Item` an `i64` is refused there (E0306, "the trait bound `i64: Put` is not satisfied").

A trait's default method may bound one of the trait's own associated types: `Iterator`'s `min` and `max` are written `where This::Item: Ord`. Such a default is a method of exactly the implementations whose binding has the trait, and of no other: its body is copied into, and checked for, only those, so an implementation whose binding lacks the trait is accepted and has no such method. A reference has the traits an implementation for references gives it, not its referent's. The standard library gives `&T` and `mut &T` the `Eq` and `Ord` of their `T`, comparing the values they refer to, so an iterator of `&i64` or of `&Slice<u8>` has `min` and `max`, which answer a reference to the smallest or largest value. An iterator of `&Plain`, whose `Plain` implements no `Ord`, has neither, and a call of one is refused where it is written (E0358), with the bound and the binding that fails it:

```cryo
import std::core::iter::{ Iterator };

type struct Plain { value: i64; }
type struct Each { values: &Slice<Plain>; position: i64; }

implement trait Iterator<&Plain> for struct Each {        // fine: no `min` or `max` here
    next(mut &this) -> Option<&Plain> { return Option::None; }
}

function smallest(each: mut &Each) -> void {
    each.min();                                          // error[E0358]: no method named `min` found on type `Each`
                                                         // help: implement `Ord` for `Plain`
}
```

Since the body is checked as it is copied, a call in it on a value of the associated type is written to name that type's own method whatever it is: `min` compares with `(&value).compare(&best)`, whose receiver steps to `Item` itself, where `value.compare(&best)` with `Item` a `&i64` would step to `i64`'s `compare` ([section 12.4](#124-which-method-a-call-names)).

**A trait with parameters.** A type may implement a trait that has generic
parameters more than once, at different arguments, and each implementation
binds the trait's associated types for itself. A projection is taken at the
arguments its bound writes: under `where T: Get<boolean>`, `T::Out` is the
`Out` of `T`'s `Get<boolean>` implementation. `This::Out` is taken at the
trait's own arguments where it is written, and an associated type of a
supertrait at the arguments the trait writes on that supertrait:

```cryo
type trait Get<K> { type Out; get(&this, k: K) -> This::Out; }

type struct Table { size: i32; }
implement trait Get<i64> for struct Table { type Out = i32;     get(&this, k: i64) -> i32 { return this.size; } }
implement trait Get<boolean> for struct Table { type Out = boolean; get(&this, k: boolean) -> boolean { return k; } }

function flag<T>(t: &T) -> T::Out where T: Get<boolean> { return t.get(true); }   // `boolean` for a Table

type trait Reader<Idx> { type Output; read(&this, i: Idx) -> &This::Output; }
type trait Writer<Idx> : Reader<Idx> { write(mut &this, i: Idx) -> mut &This::Output; }   // Reader<Idx>'s Output

type struct Pair<T> { a: T; b: T; }
implement<T> trait Reader<i64> for struct Pair<T> { type Output = T; read(&this, i: i64) -> &T { return &this.a; } }
implement<T> trait Writer<i64> for struct Pair<T> { write(mut &this, i: i64) -> mut &T { return &this.a; } }   // This::Output is T
```

A parameter bounded by the same trait twice has two such types, so the
projection is refused as ambiguous (E0203, "ambiguous associated type `Out`
in bounds of `T`"):

```cryo
function both<T>(t: &T) -> T::Out where T: Get<i64>, T: Get<boolean> { ... }   // error[E0203]
```

**A type with parameters.** An associated type may have type parameters of its
own, and is then one type for each argument. Each use writes the arguments,
`This::Row<i64>` or `S::Row<string>`, and an implementation writes the type
over them:

```cryo
type trait Shelf {
    type Row<T>;
    static row<T>(first: T) -> This::Row<T>;
    static count<T>(row: &This::Row<T>) -> i64;
}

type struct Lists {}
type struct Pairs {}

implement trait Shelf for struct Lists {
    type Row<T> = [T];
    static row<T>(first: T) -> [T] { return [first]; }
    static count<T>(row: &[T]) -> i64 { return row.length(); }
}

implement trait Shelf for struct Pairs {
    type Row<Item> = (Item, i32);          // the parameter's name is the implementation's own
    static row<T>(first: T) -> (T, i32) { return (first, 7); }
    static count<T>(row: &(T, i32)) -> i64 { return row.1 as i64; }
}

type struct Holder<S, T> where S: Shelf { held: S::Row<T>; }

function counted<S>(shelf: &S) -> i64 where S: Shelf {
    const texts: S::Row<string> = S::row("one");
    const numbers: S::Row<i64> = S::row(1);
    return S::count(&texts) + S::count(&numbers);     // 2 for `Lists`, 14 for `Pairs`
}
```

A parameter may stand for a constant, `type Grid<const N: i64>;`
([section 11.9](#119-constant-parameters)). It has no bound and no default, as
a type alias's parameter has none (`E0101`): what an implementation needs of
it is a bound on the methods that use the type, `static row<T>(first: T) ->
This::Row<T> where T: Hash`. A use with another number of arguments is refused
where it is written (`E0307`, "`S::Row` has 1 type parameter, and no type
arguments are written"), and so is an implementation that gives the type other
parameters than the trait does (`E0312`, "`Row` has 1 type parameter in trait
`Shelf`, but 0 here").

A call finds a type argument through such a type once it knows what the base
is: with `function put<S, T>(shelf: &S, row: S::Row<T>)`, `put(&Lists {}, [1,
2])` has `T` as `i32`. Neither a bound nor an object can say by position what
such a type is, so a bound leaves it out, and no object is made of a trait that
declares or inherits one (`E0316`).

**Binding the associated type.** An implementation binds each associated type
in one of two ways:

```cryo
import std::core::iter::{ Iterator };

type struct Counter { n: i32; }
type struct Steps { n: i32; }

// 1. Positional sugar - `Iterator<i32>` == `Iterator<Item = i32>`. Available
//    only when the trait has no generic params of its own (Iterator's case).
implement trait Iterator<i32> for struct Counter {
    next(mut &this) -> Option<i32> { this.n = this.n + 1; return Option::Some(this.n); }
}

// 2. Explicit body form - always available, and required when a value
//    expression rather than sugar is clearer.
implement trait Iterator for struct Steps {
    type Item = i32;
    next(mut &this) -> Option<i32> { this.n = this.n + 2; return Option::Some(this.n); }
}
```

What an implementation writes may name another of the trait's types,
`type First<T> = [This::Second];`, in any order. One that leads back to itself,
`type Row<T> = This::Row<[T]>;`, is no type and is refused (`E0236`, "`Row`
names no type: what it is here comes back to `Row`").

The positional form scales to where-clause adapters, whose element flows from
the source: `implement<I, A> trait Iterator<A> for struct TakeIterator<I> where I:
Iterator<A>` binds `Item := A := I::Item`.

A parameter an implementation writes in its trait's arguments and not in its
target is bound by each call when a method takes it in its parameters: in
`implement<T, E, F> trait Lift<Result<(), E>> for enum Outcome<T, F> where F:
From<E>`, `Outcome::<i32, High>::lift(r)` binds `E` from `r`, so a `High`
converting from two error types runs a copy of `lift` for each.  The same
holds for a call a bound answers and for an operator: with
`implement<T, I> trait Index<I> for struct Cells<T> where I: Position`,
`c[0 as u8]` and `c[1 as i64]` each run the copy of `index` at their index
type, and so does `c[i]` in a body bounded by `C: Index<i64, i32>`.  A bound
on such a parameter is checked by each call that binds it, not when the
type is asked whether it implements the trait: `c[true]` is refused at the
index with `E0306`.  A parameter
no method takes in its parameters is the one the where-clause derives, as `A`
is above.  When no where-clause derives it either and a method only returns
it, as in `implement<T> trait RangeBounds<T> for struct RangeFull`, that
method is generic over it too: a call through a bound takes it from the
bound's arguments (`bounds.start_bound()` under `R: RangeBounds<i64>`
returns a `Bound<&i64>`), and a call on the type itself takes it from its
type arguments (`RangeFull::new().start_bound::<i64>()`) or from the type its
result is expected to have, and is refused without either (`E0307`), as any
call to a method whose type parameter nothing in the call fixes is.

The type the call returns is read with the parameter bound.  With
`implement<T, I> trait Index<I> for struct Cells<T> where I: Position<T>`
binding `type Output = I::Output`, `c[1 as i64]` on a `Cells<i32>` is the
`Output` of `i64`'s implementation of `Position<i32>`.  That implementation,
`implement<T> trait Position<T> for i64`, has a parameter only its trait's
arguments carry as well, and the projection binds it to `i32`.  An
implementation's parameters are its own and relate to the type's only
through its head, whatever order it lists them in.

An implementation whose every parameter is lent to its methods is its
target's own, not a template its instantiations copy, so the target need
not be generic: `implement<K> trait Scale<K> for struct Meter where K:
Position` gives `Meter` a `scale` generic over `K`, whose calls each bind
`K`, and its methods that take no lent parameter are `Meter`'s plain
methods.

A plain method has no lent parameter to name.  With `implement<E> trait
Convert<E> for struct Report`, a `level(&this) -> i64` whose body writes
`Option<E>` is refused there (`E0322`, "`level` names `E`, a parameter of
its implementation that nothing binds for it"): no call of `level` says
which `E` it means, as every `E` has the implementation.  A parameter the
head names in neither its target nor its trait's arguments, and its
where-clause does not derive, is lent to no method, so any method naming
it is refused the same way.

**Declaration-site bounds.** An associated type may carry a bound
(`type Item: Copy;`). Every impl's concrete binding is checked against it - an
impl whose `Item` does not satisfy the bound is rejected with `E0306`. A
generic body still names the bound it needs, `where S: Seq, S::Item: Copy`:

```cryo
import std::collections::string::{ String };

type struct NotCopy { name: String; }
type struct Holder { count: i32; }

type trait Seq { type Item: Copy; next_one(&this) -> i32; }
implement trait Seq<NotCopy> for struct Holder {             // error[E0306]: Item not Copy
    next_one(&this) -> i32 { return this.count; }
}
```

**Diagnostics.** Three errors guard the rules:

- `E0306` - an impl binds an `Item` that does not satisfy a declaration-site
  bound (`type Item: Copy;`).
- `E0309` - an impl of a trait that declares an associated type binds none of
  them (no positional arg and no `type Item = ...;` body). The projection could
  never reduce, so it is rejected up front.
- `E0310` - an associated type bound *positionally* on a trait that also has
  generic parameters. Positional args fill the declared generic params in
  order, so an associated type of such a trait must be bound with the explicit
  body form (`type Out = ...;`).

Because Cryo monomorphises, a projection is fully resolved at compile time:
`MapIterator<Range<i32>, (i32) -> i64, i64>::Item` reduces to `i64` with no runtime cost.

### 10.6 Operator Overloading

Operators on a user-defined type desugar, in the compiler, to a call to the
corresponding **operator trait** method. Implement the trait and the operator
works on your type; the rewrite happens during semantic analysis, so there is
no runtime dispatch and the result monomorphises like any other method call.

The rewrite is **type-directed** and **LHS-driven**: `a OP b` dispatches on the
type of `a`, and it only fires when the built-in rule does not already apply.
Primitive arithmetic (`1 + 2`), pointer stepping, and native integer/pointer
comparison keep emitting raw instructions. Every primitive type implements the
trait of each operator that applies to it natively, with itself as operand and
result (`i32: Add<i32, i32>`): the arithmetic traits and `Neg` on every integer
and floating-point type, the bitwise and shift traits and `BitNot` on every
integer type, and `Not` on `boolean`. So a bound such as `T: Add<T, T>` admits
`i32` and `f64`, at a free call and at a method call alike, and `x.add(&y)` may
be written on a primitive; the operator itself, in a generic body's copy at a
primitive as anywhere else, still compiles to the native instruction. `char`'s
mixed arithmetic (`c - '0'`) is not a trait implementation. The operator traits
live in
[`stdlib/core/ops.cryo`](../stdlib/core/ops.cryo) (`Eq`/`Ord` are in
[`stdlib/core/cmp.cryo`](../stdlib/core/cmp.cryo)).

| Operator(s)            | Trait (`core::ops` / `core::cmp`)     | Method / desugar                                             |
| ---------------------- | ------------------------------------- | ------------------------------------------------------------ |
| `+` `-` `*` `/` `%`    | `Add` `Sub` `Mul` `Div` `Rem`         | `a + b` -> `a.add(&b)` (etc.)                                |
| `+=` `-=` `*=` `/=` `%=` | `AddAssign` `SubAssign` `MulAssign` `DivAssign` `RemAssign` | `a += b` -> `a.add_assign(&b)` (etc.); without the trait, `a = a + b` |
| `&=` `\|=` `^=` `<<=` `>>=` | `BitAndAssign` `BitOrAssign` `BitXorAssign` `ShlAssign` `ShrAssign` | `a &= b` -> `a.bitand_assign(&b)` (etc.); without the trait, `a = a & b` |
| `-` (unary)            | `Neg`                                 | `-a` -> `a.neg()`                                            |
| `&` `\|` `^` `<<` `>>` | `BitAnd` `BitOr` `BitXor` `Shl` `Shr` | `a & b` -> `a.bitand(&b)` (etc.)                             |
| `!` `~` (unary)        | `Not` `BitNot`                        | `!a` -> `a.not()`, `~a` -> `a.bitnot()`                      |
| `==` `!=`              | `Eq<Rhs>` (`Rhs` is `b`'s type)       | `a == b` -> `a.equals(&b)`, `a != b` -> `!a.equals(&b)`      |
| `<` `>` `<=` `>=`      | `Ord` (`: Eq`)                        | `a < b` -> `a.compare(&b).is_less()` (`is_greater`/`is_less_or_equal`/`is_greater_or_equal`) |
| `<=>`                  | `Ord` (`: Eq`)                        | `a <=> b` -> `a.compare(&b)`                                 |
| `a[i]` read            | `Index<Idx>` (`type Output`)          | `a[i]` -> `*(a.index(i))`                                    |
| `a[i]` written         | `IndexMutable<Idx>` (`: Index<Idx>`)  | `a[i]` -> `*(a.index_mutable(i))`                            |
| `a[r]` read, a view    | `IndexView<Idx>` (`type View`)        | `a[r]` -> `a.view(r)`                                        |
| `a[r]` written, a view | `IndexViewMutable<Idx>` (`type ViewMutable`) | `a[r]` -> `a.view_mutable(r)`                          |
| `*a` (deref) read      | `Deref` (`type Target`)               | `*a` -> `*(a.deref())`                                       |
| `*a` (deref) written   | `DerefMutable` (`: Deref`)            | `*a` -> `*(a.deref_mutable())`                               |

Each arithmetic/bitwise trait carries `Rhs` and `Output` type parameters, so an
operator can mix types (add a scalar to a vector, shift by a plain integer) and
choose its result type. The right operand is taken **by reference** (`rhs: &Rhs`)
to avoid moving an owned aggregate.

```cryo
type struct Vec2 { x: i64; y: i64; }

implement trait Add<Vec2, Vec2> for struct Vec2 {
    add(&this, rhs: &Vec2) -> Vec2 { return Vec2 { x: this.x + rhs.x, y: this.y + rhs.y }; }
}
implement trait Mul<i64, Vec2> for struct Vec2 {          // scalar on the right
    mul(&this, rhs: &i64) -> Vec2 { return Vec2 { x: this.x * *rhs, y: this.y * *rhs }; }
}
implement trait Neg<Vec2> for struct Vec2 {
    neg(&this) -> Vec2 { return Vec2 { x: -this.x, y: -this.y }; }
}

const a: Vec2 = Vec2 { x: 1, y: 2 };
const b: Vec2 = Vec2 { x: 3, y: 4 };
const c: Vec2 = a + b;      // Vec2 { 4, 6 }
const d: Vec2 = a * 3;      // Vec2 { 3, 6 }
const e: Vec2 = -a;         // Vec2 { -1, -2 }
```

**Equality and ordering.** Implement `Eq` for `==`/`!=` and `Ord` (which extends
`Eq`) for `< > <= >=`. A single `compare` backs all four relational operators
through the `Ordering` predicates:

```cryo
import std::core::cmp::{ Ordering };

type struct Vec2 { x: i64; y: i64; }

implement trait Eq for struct Vec2 {
    equals(&this, other: &Vec2) -> boolean { return this.x == other.x && this.y == other.y; }
}
implement trait Ord for struct Vec2 {
    compare(&this, other: &Vec2) -> Ordering {
        if (this.x != other.x) { return this.x.compare(&other.x); }
        return this.y.compare(&other.y);
    }
}

function main() -> i32 {
    const a: Vec2 = Vec2 { x: 1, y: 2 };
    const b: Vec2 = Vec2 { x: 3, y: 4 };
    const eq: boolean = a == b;   // a.equals(&b)      -> false
    const lt: boolean = a < b;    // a.compare(&b).is_less() -> true
    if (eq || !lt) { return 1; }
    return 0;
}
```

`Eq` takes the right-hand type as a parameter that defaults to the type itself (`type trait Eq<Rhs = This>`, [section 10.1](#101-declaring-a-trait)), so `implement trait Eq for Vec2` compares two `Vec2`s and a type may also equal values of another type, as `+` adds one: `a == b` calls the `equals` of the implementation of `Eq<B>` for `A`, `A` and `B` the operands' types, and neither operand is converted. The standard library's text types compare across each other this way: a `string`, a `Str` and a `String` each with the other two (`view == "abc"`, `"abc" == view`, `owned == view`), comparing the bytes, a `string` read up to its NUL. `Ord` stays one type on both sides (`Ord : Eq` is `Eq<This>`).

**Three-way comparison.** `a <=> b` is `Ord::compare` and yields its
`Ordering`, on every type, the integers and `char` included. The call names
the language's trait by identity: a type with a `compare` of its own beside
its `Ord` implementation compares through `Ord`'s, and a type that does not
implement `Ord` is refused at the left operand (`E0306`), whatever methods
named `compare` it has.

**Compound assignment.** `a += b` changes `a` in place where `a`'s type
implements `AddAssign` for `b`'s type: it is `a.add_assign(&b)`. On a type that
implements only `Add` it is `a = a + b`, so a small value needs no second
implementation. The same holds for each arithmetic, bitwise and shift operator,
with the traits `AddAssign`, `SubAssign`, `MulAssign`, `DivAssign`,
`RemAssign`, `BitAndAssign`, `BitOrAssign`, `BitXorAssign`, `ShlAssign` and
`ShrAssign`. Each takes the right operand's type as a parameter that defaults to
the type itself:

```cryo
type struct Tally { names: [i32]; }

implement trait AddAssign<i32> for struct Tally {
    add_assign(mut &this, name: &i32) -> void { this.names.push(*name); }
}

function main() -> i32 {
    mut tally: Tally = Tally { names: [] };
    tally += 7;                     // tally.add_assign(&7): the array grows
    mut text: String = String::from("more");
    text += " and more";            // appended to `text`, which is not copied
    return tally.names.length() as i32 - 1;
}
```

The place is worked out once, before the right operand. It has to be one that
may be changed (`E0218`, `E0250`), and a type that implements neither trait for
the right operand is refused (`E0229`), as is an `Add` whose result is another
type than the place's (`E0200`). A type implements the in-place trait where
changing the value costs less than making a new one: `String` appends,
`PathBuf` takes a further part with `/=`, and `HashSet` and `BTreeSet` take in
and drop elements with `|=`, `-=` and `^=`. Every primitive type implements the
ones for its operators, so a bound such as `T: AddAssign` admits `i32`; the
operator on a primitive compiles to the native instruction.

**Indexing.** `a[i]` is read through `Index<Idx>` and written through
`IndexMutable<Idx>`, which has `Index<Idx>` as its supertrait.  The element
type is `Index`'s associated type `Output`, which each implementation of
`Index` binds in its body (`type Output = i32;`) and `IndexMutable` reads as
`This::Output`: a type that implements `IndexMutable` at an index type
implements `Index` at the same one, or the `IndexMutable` implementation is
refused (E0312), and an `index_mutable` returning another element than that
`Output` is refused too (E0312), so reading and writing `a[i]` always reach
the same element type.  A bound may write the `Output` it needs after the
index type, `where C: Index<u64, i32>`.
`index(&this, i)` returns a **reference** to the element (`&Output`), so a read
`v = a[i]` is `*(a.index(i))`.  `index_mutable(mut &this, i)` returns a
writable one (`mut &Output`), and `a[i]` is `*(a.index_mutable(i))` wherever it is
written: assigned (`a[i] = v`), given a compound assignment (`a[i] += v`, one
call), made the receiver of a `mut &this` method (`a[i].push(x)`), or holding
a member that is (`a[i].x = v`).  Writing calls a `mut &this` method on `a`,
so `a` must itself be writable, as for any write (E0250); a type that
implements only `Index` is read-only through `[]`, and writing it is refused
naming the missing trait (E0229).  Fixed-array, string and pointer indexing
keep their native path.  A type may implement each trait once per index type;
the call is answered by the implementation whose `Idx` is the index's own
type.  `Array<T>`, `[T]` and `Slice<T>` are indexed this way: the standard
library implements `Index` and `IndexMutable` for each once, generic over
the index type `I` under `I: SliceIndex<T>`, a trait of its own that every
integer type implements with `type Output = T`.  Each `xs[i]` binds `I` to
the index's type, so it takes an index of any integer type, and inside an
implementation for one of them `this[i]` is the element in that
implementation's own parameters (`T`), which a method called on it is
selected for.  A type parameter is indexed only through a bound that gives
it `Index`, and a type nothing indexes is refused at the `[]` (E0200), in a
generic body as anywhere else; the methods are
`![inline]`, so it costs no call; and an index at or past the length (a
negative one included) panics.  `SliceIndex` is internal to the standard
library: a program can neither name nor implement it, and an index of
another type is refused at the `[]` naming the bound it does not meet
(`E0306`).  The help such a refusal carries asks for a type that implements
the trait, never for an implementation of an internal trait outside its
package.
In a generic body, a container whose type carries the body's parameters
(`xs: &Array<T>`) is indexed through its own implementations exactly as a
concrete one is, and a type parameter is written through `[]` only under an
`IndexMutable` bound.

```cryo
type struct Grid { cells: [i32; 9]; }
implement trait Index<u64> for struct Grid {
    type Output = i32;
    index(&this, i: u64) -> &i32 { return &this.cells[i]; }
}
implement trait IndexMutable<u64> for struct Grid {
    index_mutable(mut &this, i: u64) -> mut &i32 { return &this.cells[i]; }
}

function main() -> i32 {
    mut g: Grid = Grid { cells: [0; 9] };
    const first: i32 = g[0];  // *(g.index(0))
    g[0] = 42;                // *(g.index_mutable(0)) = 42
    g[0] += 1;                // index_mutable called once
    return g[0] - 43;
}
```

**Views.** `a[r]` is a *view* - a value standing for part of `a`, not one
element - where `a`'s type implements `IndexView<Idx>` at `r`'s type: it is
`a.view(r)`, a value of the implementation's `View`, returned by value.
That is one question, asked before `Index`'s: a container and index type
with no `IndexView` implementation are indexed through `Index` as above.
Where the view is written - an element of it assigned (`xs[1..3][0] = v`),
the view made the receiver of a `mut &this` method, or the view passed for
a parameter that writes (`mut &Slice<T>`) - it is `a.view_mutable(r)`, the
`ViewMutable` of `IndexViewMutable<Idx>` (whose supertrait is
`IndexView<Idx>`), and a place reached through it is exactly as writable as
`a` (E0250 on a `const` binding; E0251 for the argument, naming the `const`
binding or the read-only reference `a` is reached through).  A type that
implements only `IndexView` is read-only through the view (E0229).  A view
is not checked for lifetime: like any reference, it must not outlive `a`.

A `[T; N]`, or a reference to one, is viewed through the slice over its elements that its
reference converts to: `fixed[r]` is `fixed.as_slice().view(r)`, written
`fixed.as_mutable_slice().view_mutable(r)`.  In a generic body a container
written in the body's parameters (`&Array<T>`, `&[T; N]`, `&Slice<T>`) is
viewed when an implementation applies to it as written, and each copy of
the body calls that implementation for its own `T`.  A base that is itself
a type parameter is viewed when a bound in scope gives it `IndexView` at the
index's type - naming it, or naming a trait it is a supertrait of, at the
arguments that trait writes on it, so `C: IndexViewMutable<Range<i64>>` gives
`IndexView<Range<i64>>` - and its view is the parameter's `View`; a range
literal indexing a parameter its bounds give `IndexView<Range<i64>>` is typed
`Range<i64>` (`function first_two<C>(c: &C) -> C::View where C:
IndexView<Range<i64>> { return c[0..2]; }`).  Where such a parameter is
writable (`c: mut &C`, or a `mut` binding) and a bound gives it
`IndexViewMutable` at the index's type, `c[r]` is always `c.view_mutable(r)`,
a value of `C::ViewMutable`, read or written: the two associated types are
different types in the body, and the methods and elements reached through
the view are the ones the bounds on `C::ViewMutable` give it (`where
C::ViewMutable: Put` makes `c[r].put(v)` a call, and `where C::ViewMutable:
IndexMutable<i64>` makes `c[r][i] = v` an assignment).  A read-only one is
`c.view(r)`, a value of `C::View`.  An associated type of a parameter has
the methods its bounds give it and no others (E0358), and is indexed when a
bound on it gives it `Index`.  Any other parameter base is indexed through
`Index` alone.

The standard library slices by a range.  On an `Array<T>`, a `[T]` or a
`Slice<T>`, `xs[r]` is a `&Slice<T>` of the elements `r` names, and written a
`mut &Slice<T>`; on a `Str` or a `String`, `s[r]` is the `Str` of the bytes
`r` names.  `r` is any of the five range forms over any integer type:
`a..b` (`Range`), `a..=b` (`RangeInclusive`), `a..` (`RangeFrom`), `..b`
(`RangeTo`) and `..` (`RangeFull`), a missing start being `0` and a missing
end the length.  A range reaching outside `[0, length]`, or starting after
its end, panics, and on a string so does an end inside a UTF-8 character
(neither end may split one: `Str.is_char_boundary`); the report names the
`[]` that asked (`![caller_location]`).

```cryo
import std::collections::str::{ Str };

function main() -> i32 {
    mut xs: [i64] = [1, 2, 3, 4, 5];
    const middle: &Slice<i64> = xs[1..4];   // 2, 3, 4
    xs[3..][0] = 40;                        // xs.view_mutable(RangeFrom::new(3))[0]
    const text: Str = Str::new("héllo");
    const tail: Str = text[3..];            // "llo"; text[0..2] panics
    return 0;
}
```

**Dereference and auto-deref.** `*b` is read through `Deref`, whose
associated type `Target` is the pointee, and written through `DerefMutable`
(supertrait `Deref`, so a type written through `*` is read through it, as
the same `Target`; E0312 otherwise), by the same rule:
`deref(&this)` returns `&Target` and a read `*b` is `*(b.deref())`;
`deref_mutable(mut &this)` returns `mut &Target` and a written `*b` is
`*(b.deref_mutable())`.  Member access **coerces** through them too: when a
receiver lacks a field or method but implements `Deref`, `b.field` /
`b.method()` retry on the pointee (transitively), inserting the `.deref()`
chain for you - or the `.deref_mutable()` chain, where the member is written
or the method takes `mut &this` - the smart-pointer pattern.  On each
pointee a call `b.m()` names the method `m` before a field `m`, as a call on
the pointee itself does, so a private field never hides a public method of
its name; a pointee with no such method has its field `m` called, when the
field holds a function.  A receiver reached through a reference or a raw
pointer (`b: &Boxed<Vec2>`, `b: Boxed<Vec2>*`) coerces the same way: its
members are the referenced value's, so they are that value's `Target`'s
where it has none.

```cryo
import std::core::ops::{ Deref, DerefMutable };

type struct Vec2 { x: i64; y: i64; }

type struct Boxed<T> { value: T; }
implement<T> trait Deref for struct Boxed<T> {
    type Target = T;
    deref(&this) -> &T { return &this.value; }
}
implement<T> trait DerefMutable for struct Boxed<T> {
    deref_mutable(mut &this) -> mut &T { return &this.value; }
}

function main() -> i32 {
    mut b: Boxed<Vec2> = Boxed::<Vec2> { value: Vec2 { x: 1, y: 2 } };
    const v: Vec2 = *b;   // *(b.deref())
    b.x = 10;             // auto-deref: (*b.deref_mutable()).x - b has no field `x`
    return 0;
}
```

**Reference operands.** A by-reference operand (`&T`, the common
container/parameter case) overloads exactly like a value - `v[i]`, `a + b`,
`-a`, and `a == b` all work when `a`/`v` is a `&T`. In particular `&x == &y`
compares **by value** (`x.equals(&y)`), never by pointer identity, and is
refused where the referent does not implement `Eq`. A raw pointer `T*` is never unwrapped this way: `p ==
null` and pointer arithmetic stay on the primitive path, and a reference is
not compared with a pointer at all ([section 5.2](#52-comparison)).

**Reflected (primitive left operand).** When the left operand is a primitive and
the right is a user type, the operator dispatches to a trait implemented **on
the primitive** - `2 * v` calls `(2).mul(&v)` given `implement trait Mul<Vec2,
Vec2> for i64`. This is the one case where the right operand's type pulls in the
impl; `Eq`/`Ord` are excluded (their operands share `This`).

**In generic code** an operator on a type parameter is licensed by its bounds
alone, checked once on the generic body rather than per instantiation: under
`where T: Add<T, T>`, `a + b` is `Add::add`, and with no such bound it is refused
(E0229) even if every type the body is instantiated with implements `Add` (see
[section 10.3](#103-trait-bounds-with-where)). The desugar is carried through
monomorphisation, so `Container<i32>::index` (etc.) specialises correctly. On a
concrete type that lacks the required impl, the compiler names the missing trait.

```cryo
import std::core::ops::{ Add };

type struct Vec2 { x: i64; y: i64; }
implement trait Add<Vec2, Vec2> for Vec2 {
    add(&this, rhs: &Vec2) -> Vec2 { return Vec2 { x: this.x + rhs.x, y: this.y + rhs.y }; }
}

function sum<T>(a: T, b: T) -> T where T: Add<T, T> { return a + b; }

function main() -> i32 {
    const a: Vec2 = Vec2 { x: 1, y: 2 };
    const b: Vec2 = Vec2 { x: 3, y: 4 };
    const v: Vec2 = sum::<Vec2>(a, b);   // Vec2 { 4, 6 }
    return 0;
}
```

### 10.7 Trait Objects

`virtual &Shape`, `virtual mut &Shape` and `virtual Shape*` are trait objects: a value of any type implementing `Shape`, held with a table of that type's methods for the trait. Code taking one is compiled once and serves every implementing type, where a bounded type parameter ([section 10.3](#103-trait-bounds-with-where)) is compiled once per type.

```cryo
type trait Shape { area(&this) -> i32; }
type struct Square { side: i32; }
type struct Rect { w: i32; h: i32; }
implement trait Shape for struct Square { area(&this) -> i32 { return this.side * this.side; } }
implement trait Shape for struct Rect { area(&this) -> i32 { return this.w * this.h; } }

function total(shapes: [virtual &Shape]) -> i32 {
    mut sum: i32 = 0;
    for (s in shapes) { sum = sum + s.area(); }   // each call goes through the value's table
    return sum;
}

const sq: Square = Square { side: 2 };
const r: Rect = Rect { w: 2, h: 3 };
const n: i32 = total([&sq, &r]);                 // 10
```

**Spelling.** These three forms borrow the value, borrow it mutably, or point at it. A trait object is a type of its own, not a reference or a pointer: it is two words, the value's address and its table's, 16 bytes at 8-byte alignment in every form, and it is copied as a reference is, owning nothing. The suffixes after an object apply to it: `virtual Shape*?` is an optional object pointer, `[virtual &Shape]` an array of objects, and `virtual Shape**` a pointer to an object pointer.

- `virtual` written on anything but a trait - a struct, a primitive, a type parameter - is refused (`E0316`), and so is a trait object anywhere in an `extern` function's signature, whose C side has no table to call through (`E0316`).
- A trait object has no fields: `s.width` is refused (`E0204`), whatever the value behind it holds.
- `delete` of a trait object is refused (`E0200`): the object borrows its value or points at it, and does not say which allocator gave the block. A `Box<virtual Shape>` owns both.

**A box that owns the value.** `virtual Shape` with no `&` and no `*` is the value itself, of any type that implements `Shape`. Its size is not known where it is used, so the type is written in one place, as what a `Box` owns: `Box<virtual Shape>` keeps the value's address and its table's, releases the value as its own type is released, and gives its block back to the box's allocator.

```cryo
import std::alloc::box::{ Box };
import std::fmt::{ println };

type trait Shape { area(&this) -> i32; }
type struct Square { side: i32; }
type struct Rect { w: i32; h: i32; }
implement trait Shape for struct Square { area(&this) -> i32 { return this.side * this.side; } }
implement trait Shape for struct Rect { area(&this) -> i32 { return this.w * this.h; } }

function main() -> i32 {
    mut shapes: [Box<virtual Shape>] = [Box::new(Square { side: 2 })];
    shapes.push(Box::new(Rect { w: 2, h: 3 }));
    mut sum: i32 = 0;
    for (shape in shapes.iterate_references()) { sum += shape.area(); }
    println(f"{sum}");                            // 10
    return 0;
}
```

- `*shape` of such a box is a place: `&*shape` is a `virtual &Shape`, and `shape.area()` calls the method through the table. A box that may be written gives a `virtual mut &Shape` too.
- Nothing takes the value itself: it is not copied, moved out, assigned to, compared or matched (`E0316`: "`virtual Shape` is used here as a value, and can be of any size").
- A field, a local, a parameter, a result, an array element, an argument of any other generic type and `sizeof` all need the size, so `virtual Shape` is refused there (`E0316`: "`virtual Shape` can be a value of any size, so only a `Box` can hold it"). So is a function or a method that would be compiled for `virtual Shape` and needs its size, as `Box::new` and a function over `&Box<T>` do; a method of `Box` that only reads or gives its address, `get_reference` or `into_raw`, is not.
- The box is `Send` where the trait requires `Send`, whatever the value in it is.
- A `Box<Square>` becomes a `Box<virtual Shape>` wherever one is expected and `Square` implements `Shape`, as `&square` becomes a `virtual &Shape`. Nothing is allocated or copied for it: it is the same block, with the table put beside its address, and a box with an allocator of its own keeps that allocator, so a `Box<Square, Pool>` becomes a `Box<virtual Shape, Pool>`. The first box is moved. In `const shape: Box<virtual Shape> = Box::new(square)` the box is made for `Square`, then converted.
- What goes in must borrow nothing: a value that holds a reference, a borrowed trait object or a closure that borrows is refused (`E0315`: "`Box<View>` cannot become `Box<virtual Shape>`: `View` holds a `&i32`, and a box that hides what it owns takes no value that borrows"). In a generic function this is asked of each copy. The future of an `async` function borrows what its function was given borrowed, its receiver among that: `store.read()` with `async read(&this)` borrows `store`. What the function borrows of its own locals across an `await` is in the future itself and does not count, so an `async function` that takes its `Arc<Store>` by value can await a method of it and still be boxed. A raw pointer and a `Str` do not count: how long what they lead to lasts is the program's own to know.
- A `Box<virtual Shape>` does not become a `Box<Square>` again, nor a box of a supertrait (`E0200`).
- The two sides of a conditional and the arms of a `match` have one type before it is converted, as for the borrowed forms: make each a `Box<virtual Shape>` by itself, in a function that returns one or in a variable.

**A box that owns a callable.** A function type may be written in the trait's place. `Box<virtual (i32) -> i32>` owns any value that is called with an `i32` and gives one: a closure with what it captures, a lambda that captures nothing, or a named function. All of them have one type then, so a field, a list or a map can hold them, and a function can return one:

```cryo
import std::alloc::box::{ Box };
import std::fmt::{ println };

type struct Button { on_click: Box<virtual (i32) -> i32>; }

function twice(x: i32) -> i32 { return x * 2; }
function adder(by: i32) -> Box<virtual (i32) -> i32> {
    return Box::new(move (x: i32) -> i32 { return x + by; });
}

function main() -> i32 {
    const button: Button = Button { on_click: adder(10) };
    const all: [Box<virtual (i32) -> i32>] = [Box::new(twice), adder(1)];
    mut sum: i32 = button.on_click(5);            // 15
    for (f in all.iterate_references()) { sum += f(3); }
    println(f"{sum}");                            // 15 + 6 + 4 = 25
    return 0;
}
```

- It is called as a function is, `f(3)`, and in a field as a function-typed field is, `button.on_click(5)`. So is any other value whose `Deref` leads to something that is called, a `Box<(i32) -> i32>` for one. A value that is called itself is not read through `Deref`.
- The value must be called exactly as the type says (`E0315`: "`(i64) -> i32` is not called as `(i32) -> i32`, so `Box<(i64) -> i32>` cannot become `Box<virtual (i32) -> i32>`"). In a generic function a callable bound says it, `where F: (i32) -> i32`.
- What goes in must borrow nothing, as for a trait. A closure written without `move` borrows each captured value that is not `Copy`, so one that captures such a value is refused (`E0315`: "this closure borrows what it uses, so it cannot become `Box<virtual () -> i64>`"); write it with `move`. A call that does not keep the closure can take it lent, as a `virtual &(i32) -> i32`, which any closure can be, and which `&*f` makes of a box.
- The pointer form puts the function type in parentheses, `virtual ((i32) -> i32)*`: without them the `*` belongs to the result.
- An object of a function type satisfies a callable bound of the same signature, so `&*f` goes to a parameter of type `F` with `where F: (i32) -> i32`. It has no methods. It is not a function pointer and is not given where `(i32) -> i32` or a C callback is wanted.

**A box that threads can have.** What the value must be beside its trait is written after `where`. `Box<virtual Shape where Send>` and `Box<virtual (i32) -> i32 where Send>` own a value that is `Send`, so the box is `Send` whatever its trait requires. That is what a closure needs to go with a task or a thread:

```cryo
import std::alloc::box::{ Box };
import std::fmt::{ println };
import std::core::marker::{ Send };
import std::future::{ JoinHandle, Task };

type struct Job { run: Box<virtual (i32) -> i32 where Send>; }

async function work(job: Job) -> i32 { return job.run(2); }

async function main() -> i32 {
    const by: i32 = 21;
    const task: JoinHandle<i32> = Task::spawn(work(Job { run: Box::new(move (x: i32) -> i32 { return x * by; }) }));
    const product: i32 = (await task).unwrap();
    println(f"{product}");                        // 42
    return 0;
}
```

A box that several threads use at once must be `Sync`, and `where Send + Sync` asks for both:

```cryo
import std::alloc::arc::{ Arc };
import std::alloc::box::{ Box };
import std::fmt::{ println };
import std::core::marker::{ Send, Sync };
import std::thread;

type Rule = Box<virtual (i32) -> i32 where Send + Sync>;

function main() -> i32 {
    const by: i32 = 3;
    const rule: Arc<Rule> = Arc::new(Box::new(move (x: i32) -> i32 { return x * by; }));
    const other: Arc<Rule> = rule.clone();
    const there: thread::JoinHandle<i32> = thread::spawn(move () -> i32 { return (*other)(2); });
    println(f"{(*rule)(1) + there.join().unwrap()}");   // 3 + 6 = 9
    return 0;
}
```

- What goes in must be what the box says (`E0315`: "this closure is not `Send`, so it cannot become `Box<virtual () -> i32 where Send>`"). A type parameter needs the bounds, and a value made of parameters is asked in each copy.
- A box that says only `Send` is not `Sync`, so a reference to it does not go to another thread, and one that says only `Sync` is not `Send`. That holds for a task too, which keeps what it lends across an `await`: `job.run(await next())` lends `job.run` while it waits, so the task is `Send` where the box says `where Send + Sync`. A box whose trait inherits from either of them is both.
- `Send` and `Sync` are the only traits that may follow (`E0316`), in either order, and only where the value is owned: `virtual &Shape` is written without them. For two traits of your own, declare one that inherits from both.
- A box becomes one that says less where that is expected: a `Box<virtual Shape where Send + Sync>` a `Box<virtual Shape where Send>` or a `Box<virtual Shape>`. `&*shape` of any of them becomes a `virtual &Shape`. A box never becomes one that says more (`E0200`).

**Type arguments.** The trait's arguments are written after its name, `virtual &Conv<i64>`: its type parameters first, then its associated types, each in the order the trait declares it, so `virtual mut &Iterator<i32>` binds `Iterator`'s `Item`. An object writes one argument for each of them, no more and no fewer (`E0317`, the wrong number of trait arguments, as for a bound that writes too many: "`Iterator` takes 1 type argument in an object type, and 0 are written"). A generic function's parameter is inferred through an object's arguments as through an instantiation's.

**Conversion.** A value becomes an object wherever it is checked against a declared object type - an initializer, an assignment, a return, a struct-literal field, an array element, and an argument, whatever the call's callee is: a function, a method, a function value held in a local or computed by an expression, or an enum variant whose payload is the object: `&c` becomes a `virtual &Shape` or a `virtual mut &Shape`, as it becomes a `&Circle` or a `mut &Circle` parameter; a pointer `c_ptr: Circle*` becomes a `virtual Shape*`. The object holds the value's address and the table of its type's implementation of the trait. An object converts to one that says less, below; a reference to no `virtual Shape*`, and a pointer to no borrowed object (`E0200`).

- The value's type must implement the trait, at the object's arguments: its implementation's trait arguments and associated types must be the ones the object writes (`E0315`: "`Square` does not implement `Shape`, so `&Square` cannot become `virtual &Shape`"; "`Square` does not implement `Conv<i32>`, ..." for a `Square` implementing only `Conv<i64>`).
- A value whose implementation is generic converts at the instantiation it has: `&b` with `b: Tank<i64>` and `implement<T> trait Sink for struct Tank<T>` becomes a `virtual mut &Sink` whose table holds `Tank<i64>`'s copies of the methods, and a `Tank<i32>` has a table of its own. So does an implementation written for one instantiation, `implement trait Meter for struct Gauge<i64>`, and the standard library's `String` as a `virtual mut &FormatWrite`.
- In a generic body, a value whose type names a parameter converts where every copy of the body implements the trait for it: a type parameter whose bound names the trait at the object's arguments (`s` with `s: &S` and `where S: Shape` becomes a `virtual &Shape`), `This` in a default of that trait (`&this` in a default of `Shape`), and the receiver of an implementation of the trait whose methods are checked over parameters - a generic implementation's, or one written for an instantiation. Each of the three counts for the traits its trait inherits too, at the arguments written on them: with `type trait Square : Shape`, `where S: Square` and `This` in a default of `Square` give a `virtual &Shape`. An associated type the object writes must be the one the bound writes, or the parameter's own where the bound writes none (`virtual &Source<S::Item>`). The body is checked once; each copy's object holds the table of the copy's own type. A parameter no bound says implements the trait, one bounded only by traits that do not inherit it, and `This` in a default of such a trait do not convert (`E0315`: "`&T` cannot become `virtual &Shape`: `T` is a type parameter, and no bound in scope says it implements `Shape`", with a help naming the bound to add).

**Supertraits.** The table holds the methods of every supertrait of the object's trait as well, so the value's type must implement each of them, directly or through another supertrait (`E0315`: "`Square` does not implement `Named`, which `Shape` requires, so `&Square` cannot become `virtual &Shape`"). A supertrait's arguments are the ones the subtrait writes on it, with the object's arguments put in for the subtrait's own: an object of `Sized<i64>`, with `type trait Sized<U> : Measure<U>`, needs the value's type to implement `Measure<i64>`. A supertrait that a type has by its parts, `Send` or `Copy`, is asked of the parts here too. An associated type of a supertrait written without arguments, `type trait Twice : Pick`, is bound by no object of the subtrait, and the value's type may bind it to anything.

**An object that says less.** Where an object of a supertrait is wanted, an object of the trait is given for it, in the same form:

```cryo
import std::fmt;

type trait Named { name(&this) -> string; }
type trait Shape: Named { area(&this) -> i32; }

type struct Square { side: i32; }
implement trait Named for struct Square { name(&this) -> string { return "square"; } }
implement trait Shape for struct Square { area(&this) -> i32 { return this.side * this.side; } }

function greet(who: virtual &Named) -> void { fmt::println(f"hello, {who.name()}"); }

function main() -> i32 {
    const square: Square = Square { side: 3 };
    const shape: virtual &Shape = &square;
    greet(shape);
    const named: virtual &Named = shape;
    return if (named.name() == "square") { 0 } else { 1 };
}
```

It costs an addition at most: the table of the supertrait lies in the table of the trait, so nothing is looked up or allocated. A `virtual Shape*` becomes a `virtual Named*` and a `Box<virtual Shape>` a `Box<virtual Named>` in the same way. A `virtual mut &Shape` is also given for a `virtual &Shape` or a `virtual &Named`, and an object that requires `Send` or `Sync` for the same one that requires less. The supertrait's arguments are those the trait writes on it; one whose associated types the trait does not write is reached by no conversion. Nothing makes an object of a trait from one of its supertrait, or from one of an unrelated trait (`E0200`).

**Calls.** `s.area()` on an object calls the method its trait or one of its supertraits declares under that name, through the table: the function of the value's type's implementation of the declaring trait at the method's position, or that trait's default where the implementation writes none, with the value's address as its receiver.

- Which trait answers is the nearest, as for a bound: the object's own trait, then its supertraits in the order they are written, then theirs. An object of `Label` calls `Label`'s `area` even when the value's type also implements an unrelated `Shape` declaring one, and a subtrait's own `id` is called before its supertrait's.
- A method none of them declares is refused (`E0358`), and so is a type argument written on the call, `s.area::<i32>()`: a method callable through an object has no type parameters of its own (`E0307`, "`Shape::area` has 0 type parameters, and 1 type argument is written"), as on a call of any method that has no type parameters of its own (`s.double::<i32>()`).
- A call through a reference or a pointer to an object, `r.area()` with `r: &virtual &Shape` or `p: virtual Shape**`, at any depth, calls through the object it reaches, as a call on the object itself does.
- A call sees the method's parameters and return with the object's arguments put in: `next` through a `virtual mut &Iterator<i32>` returns `Option<i32>`, and `convert` through a `virtual &Conv<i64>` returns `i64`.

**Object safety.** A method is callable through an object only when its signature names the implementing type as its receiver alone: a `&this` or `mut &this` receiver, no type parameters of its own, and `This` in no other parameter and not in its return, except as the base of an associated type, `This::Item`, which the object's arguments bind. Any other method is refused at a call through an object (`E0314`), with the reason in a note, as is one whose signature names an associated type the object does not bind (a supertrait's, written without arguments); the object's other methods stay callable, and the table holds no function for it. A `mut &this` method is callable through either borrowed form, as a `mut &T` parameter accepts either reference.

**An object satisfies its own trait.** An object satisfies a bound of its own trait and of each of its supertraits, in every form: `Keeper<virtual mut &Counter>` is accepted where `type struct Keeper<C> where C: Counter`, and so is `ident(o)` with `o: virtual &Counter` where `function ident<B>(b: B) -> i32 where B: Base` and `Base` is a supertrait of `Counter`. No implementation is written for it; the compiler makes one, in which each method is called through the object's table, so a bounded call in the generic body reaches the implementation of the value behind the object, a default the table holds included, and one instance of `Keeper<virtual mut &Counter>` serves every type implementing `Counter`. An associated type of the trait, `S::Item` with `S` the object `virtual &Source<i64>`, is the object's own argument, `i64`.

- Every method of the bound's trait and its supertraits that has no default must be callable through an object: a trait with such a method that has type parameters of its own, or names `This` outside its receiver, is satisfied by no object (`E0306`, "the trait bound `virtual &Grow: Grow` is not satisfied").  The note names the first such method and why a table cannot hold it, in the words a call of it through the object is refused with (`E0314`): "the method `grow` of `Grow` has no default, and cannot be called through `virtual &Grow`: it has type parameters of its own, and a table holds one copy of each method".  No implementation can be written for an object, so the help does not ask for one: "use a type that implements `Grow` in place of `virtual &Grow`, or an object of a trait whose methods a table can hold".  An object whose trait neither is nor inherits the bound's trait never satisfies it, and its help says so: "use a type that implements `Size` in place of `virtual &Grow`; an object implements only its own trait and that trait's supertraits".
- A default the table cannot hold - `map` and `filter` of `Iterator<i32>`, or `take`, which returns `This` - does not stand in the way: a bounded call of it is compiled once per object type, in the trait's module, with `This` the object, and each call on the receiver inside it goes through the table. So `it.map(f)` in `function sum<I>(it: I) where I: Iterator<i32>` runs with `I` the object `virtual mut &Iterator<i32>`, calling `next` of the value behind it.
- The value behind an object a generic struct holds is borrowed, not owned, and nothing checks that it outlives the struct.

**Overrides of such a default.** The instance compiled for an object is the trait's default and nothing else: a type that writes its own `map` in its implementation of `Iterator` has it called directly and under a bound, but not through an object, which reaches the default. A default the table holds is not affected: its slot holds the type's own override where the implementation writes one.

**`null` and comparison.** `null` is a `virtual Shape*` where one is expected, both words null. A `virtual Shape*` compares with the `null` literal by `==` and `!=`, testing the value's address; it compares with nothing else, and a borrowed object does not compare at all (`E0229`).

The table's layout and the object's calling convention are in `compiler/docs/abi.md`; the symbols of a table and of an object type in `compiler/docs/cryo-mangling-spec.md`.

### 10.8 Derived Implementations: `with [...]`

A struct or enum header may list standard traits after `with`, in square brackets; the compiler writes one implementation of each, field by field:

```cryo
import std::core::default::{ Default };
import std::core::hash::{ Hash };
import std::fmt::display::{ Debug };

type struct Point with [Eq, Ord, Hash, Clone, Debug, Default] {
    x: i64;
    y: i64 = 7;
}

type enum Shape with [Eq, Clone, Debug] {
    Dot;
    Segment(Point, Point);
}
```

The clause comes after the name and its parameters (and an enum's `: base`) and before `where`. A long header is written one clause per line, with its `{` on a line of its own:

```cryo
import std::core::hash::{ Hash };
import std::fmt::display::{ Debug, Display };

type struct Pair<T: Display>
    with [Eq, Clone, Debug]
    where T: Hash
{
    left: T;
    right: T;
}
```

Ten traits can be derived, and the six text-format traits through two of them (below). Each generated method works through the type's parts in declaration order:

| Trait     | The generated method                                                                                                                   |
| --------- | -------------------------------------------------------------------------------------------------------------------------------------- |
| `Eq`      | Every field equal. Two enum values are equal when they are the same variant with equal payloads.                                      |
| `Ord`     | The first field that compares unequal decides; all equal is `Equal`. A variant declared earlier is less than one declared later, and two of the same variant compare their payloads in order. `Ord` requires `Eq` (`E0312` without it). |
| `Hash`    | Each field hashed in turn. An enum hashes its variant's position, then the payloads.                                                  |
| `Clone`   | A new value built from each field's `clone()`; an enum rebuilds the variant from its payloads' clones.                                |
| `Debug`   | `Point { x: 1, y: 2 }` through the formatter's `debug_struct`, a variant as `Segment(.., ..)` through `debug_tuple` and a variant without a payload as its name; `{x:#?}` writes the same members one per line. |
| `Default` | A field with a written default takes it, every other field its type's `Default`. An enum cannot derive `Default`: which variant is the default is the type's own choice. |
| `Described` | None: the trait's own methods look at the type while the program is compiled, and list its fields or its variants and hand out its fields by name ([section 10.9](#109-described-types)). It asks nothing of the fields' types or of a type parameter. |
| `FromNumber` | `from_number(number)`, which gives the variant whose discriminant is `number`, and `None` where there is none ([section 9.1](#91-unit-enums)). For an enum whose variants carry nothing. |
| `ToValue`  | A struct as a JSON object holding each field's `to_value()` under the field's name, in declaration order; an enum as the string naming its variant. |
| `FromValue` | A struct from an object: each field from the member under its name through its type's `from_value`, a refusal there reported at that member (`at .limits.count: expected an i64, found a string`). Members the struct does not name are ignored. An absent member reads as whatever the field's type reads `null` as - an `Option` field is `None` - and a type that reads nothing from `null` refuses it as missing (`at .count: expected a value, found nothing`). An enum from the string naming one of its variants. |

A text format's traits are listed too, each derived as the data-model trait it reads or writes through, since every type with that trait has the format's: `FromJson`, `FromYaml` and `FromToml` derive `FromValue`, and `ToJson`, `ToYaml` and `ToToml` derive `ToValue`. So `type struct Server with [FromJson, ToJson]` reads and writes JSON with only `json::{ FromJson, ToJson }` imported; the generated implementation names `FromValue` and `ToValue` itself. Two entries derived as one trait - `with [FromValue, FromJson]`, or `with [FromJson, FromYaml]` - would implement it twice and are refused (`E0318`); a type that reads several formats lists `FromValue` once.

`ToValue` and `FromValue` are derived only for an enum whose variants carry nothing: a variant's name says nothing of the values a variant carries, so such an enum implements them by hand. A field's JSON member is adjusted with the `![json(...)]` directive, written on the field, any of these options together:

```cryo
import std::collections::string::{ String };
import std::encoding::value::convert::{ FromValue, ToValue };

type struct Server with [ToValue, FromValue] {
    ![json(rename = "port_number")]
    port: u16;              // the member is `port_number`, read and written
    ![json(skip)]
    connections: i64;       // never written; read as `i64`'s `default()`
    ![json(default)]
    retries: i64;           // an absent member reads as `default()`
    ![json(skip_none)]
    nickname: Option<String>;  // left out of the object when it writes `null`
}
```

`rename` names the member in both directions. `skip` leaves the field out of both: it is never written and is read as its type's `default()`. `default` reads an absent member as the type's `default()` instead of as `null`. `skip_none` leaves out of the written object a member whose value writes `null`, which `FromValue` then reads back as `null` reads. A `skip` or `default` field's type must have `Default`; a type parameter has only the `FromValue` bound the derived implementation places on it, so such a field of a parameter's type is refused.

A generic type gets one implementation of each trait, which requires the trait of every type parameter (`Described` and `FromNumber` require nothing of one) and keeps the type's own bounds: `Pair<T>` above derives `Eq` as `implement<T> trait Eq for Pair<T> where T: Eq, T: Display, T: Hash`. Apart from a JSON member's options there is no per-field control; a type that needs one field skipped or compared differently implements the trait by hand. `Copy` is never listed: whether a type is `Copy` is decided from its fields ([section 15.1](#151-the-copy-trait)). Since `f32` and `f64` have `Eq` and `Hash` but no `Ord`, a type with a float field derives `Eq` and `Hash` and is refused `Ord` at that field.

The entry chooses what is generated by its spelling, `Eq` or `cmp::Eq`, which must name the standard library's trait where the type is declared: a module's own trait spelled `Eq` is refused, and so is a trait imported under another name (`import std::core::hash::{ Hash as H };` then `with [H]`). Everything the generated code calls - the traits' methods, `Ordering`, `Formatter` - is the standard library's own, whatever the module declares under those names.

Each refusal is `E0318`, at the entry or the field it is about: an empty list, a trait listed twice, a trait that cannot be derived, a union, `Default` on an enum, `ToValue`, `FromValue` or `FromNumber` on an enum whose variants carry values, `FromNumber` on a struct, a type declared in a function body (the implementations are module items), a field or payload whose type lacks the trait ("`Wrapper` cannot derive `Hash`: field `inner` has type `Opaque`, which does not implement `Hash`"), and a `skip` or `default` field whose type lacks `Default`. A derived `Default` or `FromValue` (and so `FromJson`, `FromYaml`, `FromToml`) reaches each field's implementation through the impl-qualified path `(Trait for Type)::member`, which names a type as an implementation head does, so a field whose type is a pointer, a reference or a function type is refused too, and for `FromValue` one whose type is a tuple or a fixed array ("`Sized` cannot derive `Default`: field `a` has type `i32*`, which the derived code cannot name"); `[T]` is the array type and is named. An option `![json]` does not know is `E0152`, and the directive anywhere but on a field is `E0151`. `with` written after `where` is refused as out of order (`E0101`), and a trait both derived and implemented by hand is a conflicting implementation (`E0308`). A type whose declaration has a syntax error derives nothing: its own errors are the only ones reported. A `rename` key is the text its string literal stands for, quotes and backslashes included.

### 10.9 Described Types

A type that lists `Described` (`std::described`) can be asked while the program runs what it is made of. `T::description()` gives a `&TypeDescription`: the type's name and size, and its `fields` or its `variants` in the order they are declared. Code that knows only a field's name, from a file, a command or an inspector, reads the field by it:

```cryo
import std::described::{ Described };
import std::fmt;

type struct Player with [Described] {
    name:           string;
    score:          i32;
    private secret: i64;
}

type enum Status with [Described] { Idle; Running = 5; }

function print_all<T>(value: &T) -> void where T: Described {
    for (field in T::description().fields.iterate_references()) {
        match (value.text_of(field.name)) {
            Option::Some(text) => { fmt::println(f"{field.name} = {text}"); }
            Option::None       => { fmt::println(f"{field.name}: {field.type_name}"); }
        }
    }
}

function main() -> i32 {
    const player: Player = Player { name: "ada", score: 40, secret: 9 };
    print_all(&player);                                    // name = ada, score = 40, secret: i64
    const score: Option<&i32> = player.read("score");      // Some(&40)
    const wrong: Option<&i64> = player.read("score");      // None: it is an `i32`
    const now: string = Status::Running.variant().unwrap().name;   // "Running"
    return (*score.unwrap() - 40) + wrong.is_some() as i32 + (now.length() - 7) as i32;
}
```

| Method | Gives |
| --- | --- |
| `T::description()` | What there is to know of the type. Each field has a `name`, a `type_name`, an `offset` and a `size` in bytes, `is_private` and `is_internal`; each variant a `name` and the integer it stands for, `value`. |
| `value.text_of(name)` | The field as `Display` writes it; `None` where there is no such field, or its type has no `Display`. |
| `value.read::<V>(name)` | A reference to the field; `None` where there is no such field, or its type is not `V`. |
| `value.variant()` | The variant an enum's value is; `None` for a struct. |

A field that is `private` or `internal` is listed and marked, and its value is not handed out: `text_of` and `read` give `None` for it, in the type's own module too. Nothing here writes a field. A description is made while the program is compiled and lies in the program only for a type that lists `Described`; every other type costs nothing. A value of a type that does not list it, given where a bound asks for it, is refused (`E0306`) with the clause to write.

---

## 11. Generics

Generics let you write code once and have the compiler specialise it for each concrete type used. The model is **monomorphisation**: at compile time, every distinct instantiation produces a dedicated copy of the code. There is no boxing, no vtable, and no runtime type information.

### 11.1 Type Parameters

Type parameters are declared in angle brackets after the name. By convention they use single uppercase letters: `T` for a general type, `E` for an error type, `K` and `V` for key / value, `A` for an allocator. A parameter may stand for a constant instead, `const N: i64` ([section 11.9](#119-constant-parameters)).

### 11.2 Generic Structs

```cryo
import std::core::pointer;
import std::core::intrinsics::{ malloc, free };

type struct Box<T> {
    ptr: mut T*;

    static new(value: T) -> Box<T> {
        const p: mut T* = malloc(sizeof(T)) as mut T*;
        *p = value;
        return Box { ptr: p };
    }

    get(&this) -> &T {
        return &*this.ptr;
    }
}

// The destructor. Only an `implement trait Drop` defines one; a method that is
// merely named `drop` in the struct body would be an ordinary method.
implement<T> trait Drop for Box<T> {
    drop(mut &this) -> void {
        pointer::drop_in_place::<T>(this.ptr);   // release the boxed value
        free(this.ptr as mut u8*);           // then its storage
    }
}
```

A struct can have multiple type parameters, and a parameter can have a default. The standard library uses defaults extensively to make the common case ergonomic:

```cryo
import std::alloc::allocator::{ GlobalAllocator };
import std::core::hash::{ SipHasher };

type struct Stack<T, A = GlobalAllocator> { items: mut T*; allocator: A; }
type struct Table<K, V, A = GlobalAllocator, H = SipHasher> { keys: mut K*; values: mut V*; allocator: A; hasher: H; }
```

The standard library declares `Array<T, A = GlobalAllocator>` and `HashMap<K, V, A = GlobalAllocator, H = SipHasher>` the same way.

Calling `Array::<int>::new()` uses `GlobalAllocator`; calling `Array::<int, Arena>::new_in(my_arena)` parameterises the container over a custom allocator.

A written type takes at most as many type arguments as its declaration has parameters, and at least as many as it has parameters without a default: with `type struct Box<T>`, `Box<i32, i64>` is refused where it is written (E0307, "`Box` has 1 type parameter, and 2 type arguments are written"), and so is `Pair<i32>` for `type struct Pair<A, B>`.  An enum, a union and a generic alias are counted the same way, and so are the arguments on a literal's path, `Pair::<i32> { .. }`.  A type that has no parameters takes none (`Plain<i32>`), nor does a type parameter (`T<i32>`).  A call writing more type arguments on a method than the method has type parameters of its own is refused the same way, `s.pick::<i32, u8>(4)` for `pick<T>`, and so is a call writing fewer, `c.map::<i64>(f)` for `map<U, F>`: a call writes every type argument, `_` for one it leaves to inference ([section 4.2](#42-generic-functions)).

The name of a generic type alone is no type of a value while a parameter of it has no default: `b: Box`, `sizeof(Box)` and `[Box]` are refused where they are written (E0307, "`Box` has 1 type parameter, and no type arguments are written"). The name stands alone where something else gives the arguments or none are needed: in a literal and in a path to a member, which infer them (`Box { v: 1 }`, `Box::new(1)`), and where code asks about the type or is given it (`fields_of(Box)`, `#type Box`, `made!(Box)`). What `$` inserts is held to the same rule where it stands: with `Box` given for `kind`, `$kind { v: 1 }` and `$kind<i32>` are right, and `x: $kind` is refused.

A default resolves **in the module where the type is declared**, not at the use site: writing `Array<int>` fills in `GlobalAllocator` as `collections::array`'s own scope sees it, so the user never imports `GlobalAllocator` to use the default. A user who writes `Array<int, GlobalAllocator>` names `GlobalAllocator` themselves and needs it in scope, because they wrote it. This is the general rule - a name resolves in the scope where it is written - and it is also why a function body, a type alias's right-hand side and an `implement` body resolve where they are written. A name that exists nowhere is an error in every position, expression and type-argument positions included: `sizeof(Nope)`, `1 as Nope` and `Array<Nope>` are refused, not silently accepted.

A use leaves out only trailing arguments, so in any list of type parameters - a type's, a trait's or a function's - a parameter with no default may not follow one with a default (`type struct Middle<T = i64, U>` is refused at `U`, `E0321`: "the type parameter `U` has no default, and follows `T`, which has one"). A default may name the parameters ahead of it (`<A, B = A>`) and no other: it is resolved without its own parameter and the ones after it in scope, so `<A = B, B = i64>` and `<T = T>` look the name up where the declaration is written, and are refused when nothing there has it (`E0203`, "cannot find type `B` in this scope"). A default is checked against the declaration's bounds where it fills a parameter, as a written argument is: with `type struct Bounded<T = String> where T: Copy`, a `Bounded` written without its argument is refused there (`E0306`).

A use inside the type's own body is a use like any other, so a spelling means one thing wherever it is written: in `String<A>`'s methods a bare `String` in a signature is `String<GlobalAllocator>`, not the `String<A>` the method belongs to. A signature that means the owner itself names its arguments, `String<A>`, or writes `This`. Where the type has a parameter without a default, its bare name is refused there as it is anywhere: a node of `Node<T>` holds `next: This*;` or `next: Node<T>*;`, not `next: Node*;`.

The owner of a static call written without type arguments is not such a use: its arguments are inferred at the call, and the defaults fill only the parameters nothing there decides. With `type struct Defaulted<T = i64>` and `small: i8`, `Defaulted::plain(small)` is `Defaulted<i8>` (from the argument), `const d: Defaulted<u8> = Defaulted::zero();` is `Defaulted<u8>` (from the expected type), and `Defaulted::plain(7)` and `Defaulted::zero()` with nothing expected are `Defaulted<i64>`: the default, not the literal's own type. `String::new()` is `String<GlobalAllocator>` the same way. A parameter with no default that only a numeric literal argument could decide is refused (E0307) whatever the parameters after it default to: with `type struct Box<T, A = GlobalAllocator>`, `Box::new(41)` with nothing expected is refused, and the fix writes the parameters without a default, `Box::<T>::new(41)`, `T` to be replaced by the type meant. The expected type of a method call reaches a static call written as its receiver through what the method returns on it: in `const b: Box<i64> = Box::try_new(41).unwrap();`, `unwrap` on the `Result<Box<T>, AllocationError>` that `try_new` returns gives a `Box<T>`, which the expected `Box<i64>` makes `Box<i64>`, so `T` is `i64`. The same holds for any method of the receiver's type without type parameters of its own (`expect`, `unwrap_or`, `ok`); a method whose return names none of the owner's parameters (`is_ok()`) binds nothing, and the literal alone is refused as above.

A struct literal written without type arguments is inferred the same way: from the expected type first, then from its field values, and the defaults fill only the parameters neither decides. `Defaulted { value: small }` is `Defaulted<i8>`, `const d: Defaulted<u8> = Defaulted { value: 200 };` is `Defaulted<u8>`, and inside `Defaulted<T>`'s own body `Defaulted { value: T::default() }` is `Defaulted<T>`. A numeric literal in a field does not decide a parameter: `Defaulted { value: 7 }` is `Defaulted<i64>`, and the `7` is then typed as that instance's field, so `Defaulted { value: 1.5 }` is refused (E0200) rather than read as `Defaulted<f64>`. A literal whose expected type and fields decide nothing is the default instance, and where a parameter has no default it is refused (`E0307`).

A default fills a parameter that a *use* leaves out. An **`implement` head is not a use**: it names every parameter of the template it is written for, either as parameters of its own or as a concrete instantiation, and a head that leaves one out is an error (E0302), whether every parameter has a default or only the trailing ones do. `implement trait Display for String` would read as an impl for every `String<A>` while binding only `String<GlobalAllocator>`, so the writer says which is meant:

```cryo
import std::alloc::allocator::{ GlobalAllocator };

type trait Describe { describe(&this) -> i32; }
type trait Measure { measure(&this) -> i32; }

type struct Label<A = GlobalAllocator> { allocator: A; }
type struct Rows<T, A = GlobalAllocator> { first: T; allocator: A; }

implement<A> trait Describe for Label<A> { describe(&this) -> i32 { return 1; } }           // every Label<A>
implement trait Measure for Label<GlobalAllocator> { measure(&this) -> i32 { return 2; } }  // this instantiation
implement<T, A> trait Describe for Rows<T, A> { describe(&this) -> i32 { return 3; } }      // not `Rows<T>`
```

The *trait* a head names is a use of the trait, so a parameter of the trait that has a default may be left out there: `implement trait Same for Meters` is `Same<Meters>` for `type trait Same<Rhs = This>` ([section 10.1](#101-declaring-a-trait)).

An inherent block declares its parameters in the same list that names them, so `implement enum Option<T> { /* ... */ }` is the one spelling for `Option<T>`.

A trait head declares its parameters in the leading list. A name in the trailing list that is declared nowhere is the same error (E0302), with the head spelled as it must be written: `implement trait Atomic<T> for Cell<T>` with no `T` declared is refused, and `implement<T> trait Atomic<T> for Cell<T>` is the head it meant.

### 11.3 Generic Enums

```cryo
type enum Result<T, E> {
    Ok(T);
    Err(E);
}
```

Each `Result<T, E>` instantiation is a distinct compile-time type.

### 11.4 Generic Functions

```cryo
function identity<T>(x: T) -> T {
    return x;
}

const n: int = identity::<int>(42);
```

### 11.5 Generic Implement Blocks

When you add methods to a generic type via `implement`, the block itself is generic. Methods may introduce additional type parameters:

```cryo
type enum Outcome<T, E> {
    Done(T);
    Failed(E);
}

implement enum Outcome<T, E> {
    is_done(&this) -> boolean {
        match (this) {
            Outcome::Done(_)   => { return true;  }
            Outcome::Failed(_) => { return false; }
        }
    }

    map<U>(&this, op: (T) -> U) -> Outcome<U, E> where T: Copy, E: Copy {
        match (this) {
            Outcome::Done(value) => { return Outcome::Done(op(value)); }
            Outcome::Failed(err) => { return Outcome::Failed(err);     }
        }
    }
}
```

`Outcome`'s parameters `<T, E>` are fixed by the type; `map` introduces an additional `<U>`.

**Naming the enclosing type.** Inside an implement block (a trait's included) or a type body, generic or not, `This` is the enclosing type with its own parameters as arguments, so `This::of(..)` in `implement struct Pair<T>` means `Pair<T>::of(..)`, and a parameter typed `&This` there is `&Pair<T>`: on a `Pair<i32>` it takes a `&Pair<i32>`. A generic type's bare name written there without arguments, `Pair::of(..)`, infers its arguments from the call. The types a declaration writes for its own fields, and for what its variants hold, read `This` the same way, so a node may write `next: This*;` and a buffer `data: [u8; This::SIZE];`:

```cryo
type struct Pair<T> { a: T; b: T; }

implement struct Pair<T> {
    static of(a: T, b: T) -> Pair<T> { return Pair { a: a, b: b }; }

    swapped(&this) -> Pair<T> where T: Copy { return This::of(this.b, this.a); }   // the enclosing Pair<T>
    copy(&this)    -> Pair<T> where T: Copy { return Pair::of(this.a, this.b); }   // arguments inferred from the call
}
```

A pattern names the enclosing type the same way: `This::Low` is the variant or the constant `Low` of the type it is written in, and `This::High(n)` takes the variant apart, and in a struct's own block `This { x, .. }` takes the struct apart ([section 7.7](#77-struct-patterns)). As with an enum's own name, a generic enum's arguments are those of the value matched. In a trait's own declaration `This` is no type yet, so a pattern that names a member of it is refused (`E0113`).

```cryo
type enum Level { Low; High(i32); }

implement enum Level {
    rank(&this) -> i32 {
        return match (this) {
            This::Low     => { 0 }
            This::High(n) => { n }
        };
    }
}
```

In a trait's own declaration `This` is whichever type implements the trait. `This::member` in a default body names the trait's member, typed by the trait's declaration of it, and each implementation's copy of the default calls that implementation's member, its own or the trait's default:

```cryo
type trait Seven {
    static base() -> i64;
    static build_default() -> i64 { return This::base() + 1; }   // the implementor's base()
}
```

A parameter a method introduces must not spell one its owner already declares: `map<T>` inside `Result<T, E>` is refused at the method's `T` (`E0311`), as is a second `T` in one list, a trait method's `<T>` inside `trait Conv<T>`, and an impl method's `<T>` inside `implement<T>`. An enclosing generic parameter is in scope for every declaration nested in its owner, so an inner one of the same name could only be that parameter again - there is nothing for the inner declaration to mean. A method's parameter that shadows a *type* of the same spelling, or a value parameter spelled like a generic one, is ordinary shadowing and is allowed.

### 11.6 Monomorphisation

When the compiler sees:

```cryo
type struct Couple<T> {
    first: T;
    second: T;

    static new(first: T, second: T) -> Couple<T> { return Couple { first: first, second: second }; }
}

function main() -> i32 {
    const a: Couple<int>    = Couple::<int>::new(1, 2);
    const b: Couple<string> = Couple::<string>::new("x", "y");
    return 0;
}
```

it generates two independent types and two specialised function bodies, one for each instantiation. There is no shared dispatch; every call is a direct call to a fully-typed function. The trade-off is binary size: each instantiation produces its own code.

Generic bodies are type-checked once, as templates, **before** monomorphisation: a body is checked against its parameters' bounds, never against the types it is later instantiated with, so an error in a generic body is reported whether or not anything instantiates it. That includes a path through a type parameter naming a member none of its bounds declares (`T::m()`, `T::m`, `(Tr for T)::m`): it is reported once, where the template is checked, for a body nothing instantiates as for one instantiated many times (section on calls through a bound). Monomorphisation then copies each instantiated body with its type arguments substituted and binds every call in the copy to its concrete callee; the copies are not type-checked again, so a call the template check accepts must be one every copy can bind. A method call on the body's own instantiation of a generic type (`xs.get(i)` with `xs: &Array<T>`) is therefore refused where it is written when its arguments bind to no method of the name, by the rule a call's arguments bind by - a `u64` passed for `get`'s `i64` index is refused (E0214), as is an overload set none of whose members takes the arguments. Which copies a build needs, and the types and callees of each, are worked out while the MIR is built, over the one MIR body the copies of a function share ([`compiler/src/compiler/mir/`](../compiler/src/compiler/mir/), `building.cryo` and `instances.cryo`), and code generation writes each copy from that body.

Each copy is one level deeper than the copy whose body or fields asked for it, and a chain of copies may be at most 128 deep. A generic that asks for itself at type arguments built from its own has no last copy: `nest<T>` calling `nest(Wrap { inner: value })` asks for `nest<Wrap<T>>`, which asks for `nest<Wrap<Wrap<T>>>`, and so on, and a type `Grow<T>` with a field of type `Grow<Grow<T> >*` does the same through its fields. Such a chain is refused at the generic that started it, once per build (`E0323`: "`nest` asks for copies without end: instantiating `Wrap` from it reached the instantiation depth limit of 128"). A recursion that names the type arguments it was given (`nest::<T>` inside `nest<T>`) asks for the copy being made, which ends the chain. One that asks for two larger ones (`visit::<Option<T>>` and `visit::<[T]>` inside `visit<T>`) is refused at the end of the first way down, and so is a type that points at two larger instances of itself. A type that holds a larger instance of itself **by value** has no size, whatever the depth, and is refused as any type is that holds itself (`E0236`): "its variant `Two` holds a `Tree<Option<i32>>` by value".

The type arguments of one copy are written with at most 16384 types, counting each as often as it stands there. A chain that gives its own type argument more than once, `nest::<(T, T)>` inside `nest<T>`, doubles it at each level, and is refused there (`E0323`: "the type arguments of `nest` grew past 16384 types"), whether or not it would end.

Once monomorphisation has bound every call it will, each call is checked to have something to call: the function, method or implementation it was bound to, or the value it calls through (a local, a global or a field of function type, an enum variant, a trait object's table, a release). A call with neither is refused at the call with an internal compiler error (`E0910`), naming the callee as written and the function whose body holds it - for a copy, where its template is written - instead of being compiled into a call to nothing. Every such call is one analysis accepted that it should have refused where it is written: a gap in the compiler's checks, not an error in the program, so it is reported as a bug to report. A note names the forms that let a call name one callee, which may avoid it meanwhile: its type arguments, the impl-qualified path `(Trait for Type)::member(...)`, or the method form `value.member(...)`.

Every copy is analysed - its diagnostics do not depend on whether anything calls it - but an executable emits only the copies its code can reach. Once analysis is done, the compiler walks from every function that is not a copy, through every call and every function named as a value, and through what code generation calls with no call written: a trait-object table's methods, a type's `Drop` and `Allocate` implementations, an operator's, an index's and a `?`'s method, and the release of each value a body drops. A copy the walk never reaches is left out of every object. The standard library's archive is walked the same way, from the archive's own functions: a copy its build does not reach is left out of it and not listed in its manifest, and a program linking the archive defines every copy it needs that the manifest does not list in its own objects. Any other library, and a single object, assembly or IR file (`-o` naming one), keeps every copy, since what calls them is not in the build. The walk is in [`mir/uses.cryo`](../compiler/src/compiler/mir/uses.cryo); a reference code generation makes to a copy the walk left out is an internal error (E0900) naming the copy.

Each copy a build emits is defined in one module's object, chosen from the modules declaring each named type its type arguments are built from (through pointers, references, arrays, tuples, function types and instantiations, and into the arguments of an instantiated type, which come before the instantiated type's own module, but not into a type's fields), in argument order, and then the template's module: the first of these that none of the others depends on, directly or through its own dependencies. A module depends on the modules it imports, except where imports form a cycle, as the standard library's modules do among themselves: there the build order the compiler chose decides which of two modules depends on the other. When one of them depends on all the others, it is the one chosen, so the object holding the copy references nothing its module does not already depend on: a copy of a program's own generic function, or of a standard-library template over a program's type, is defined in the program's module, and `Array<i64>` in `collections::array`'s object, never in the allocator's, which its default allocator argument merely names. When none depends on all the others, a type argument's module is chosen before the template's: `Result<TlsStream, IoError>` is defined with `TlsStream`, so `core::result`'s object, which nearly every program links, does not reference the TLS library. The choice depends on the template and its arguments alone, not on which module uses the copy or in what order. A copy of a method with type parameters of its own is placed by the same rule, its own type arguments first, then its receiver as one more type argument (the receiver's arguments, then its module), then the module declaring the method: `Array<i64>::sort_by_key` given a program's closure, and `String::append` given a program's type, are defined in the program's module, wherever `Array<i64>` and `String` themselves are; a trait implementation's method is placed the same way. The exception is an instance asked for on an instantiation the compiler has not made yet (the receiver of a chained call, `xs.iterate().map(f).map(g)`): it is copied with that instantiation when it is made, and defined with it. An implementation an instantiation carries that was written in another module than its template's is placed by the same rule with the module it was written in a candidate just ahead of the template's: a program's `implement trait Measure for struct Slice<i32>` of its own `Measure` is defined in the program's module, not with `Slice<i32>`, and the standard library's `Display` for a `Pair` is defined beside `Display`, keeping the `Pair` object free of formatting. Every other object that calls the copy refers to it by name, and every copy is linked as one definition the linker may meet more than once (the archive and a program can each define it), keeping one.

### 11.7 `static match` — Compile-Time Type Dispatch

`static match` selects a body by inspecting a type parameter *at compile time*. It is the mechanism that lets one generic function accept several unrelated types without a trait bound and without runtime dispatch.

```cryo
import std::collections::array::{ Array };

type struct Writer {
    bytes: Array<u8>;

    write_u8(mut &this, value: u8) -> void { this.bytes.push(value); }

    write<T>(mut &this, value: T) -> void {
        static match (T) {
            u8      => { this.write_u8(value); }
            i8      => { this.write_u8(value as u8); }
            boolean => { this.write_u8(if (value) { 1 as u8 } else { 0 as u8 }); }
        }
    }
}
```

The subject is a **type**, not a value, and each arm is a type rather than a pattern. During monomorphisation the compiler knows what `T` is, keeps the one matching arm, and discards the rest — so there is no branch and no runtime cost in the emitted code. Every arm is still type-checked first, on the generic body (see below).

**Arms may group types with `|`, and `_` is the wildcard:**

```cryo
function width<T>(item: T) -> i32 {
    return static match (T) {
        u8 | u16 | u32 | u64 => { item as i32 }
        string               => { item.length() as i32 }
        _                    => { 0 }
    };
}
```

**Omitting `_` makes the arm list the accepted-type list.** A `T` that matches no arm is a compile error, so a generic can accept exactly these types without inventing a trait:

```cryo
type struct Total {
    sum: u64;

    // Accepts the unsigned integer types and nothing else: any other T is
    // rejected at compile time, because there is no `_` arm.
    add_unsigned<T>(mut &this, value: T) -> void {
        static match (T) {
            u8  => { this.sum = this.sum + value as u64; }
            u16 => { this.sum = this.sum + value as u64; }
            u32 => { this.sum = this.sum + value as u64; }
            u64 => { this.sum = this.sum + value; }
        }
    }
}
```

**With `_`, the listed arms are special cases of a general one.** `text_length` measures text directly and formats every other type its `Display` bound admits:

```cryo
import std::collections::str::{ Str };
import std::collections::string::{ String };
import std::fmt::display::{ Display };

function text_length<T>(item: T) -> i64
where T: Display {
    return static match (T) {
        String  => { item.length() }
        Str     => { item.length() }
        string  => { Str::from(item).length() }
        _       => { f"{item}".length() }
    };
}
```

**Statement and expression position both work.** As an expression, every arm's body yields the value of its final expression, the one before the body's `}`, which alone may go without its `;` (`return` always ends with `;`); and all arms must agree on a type — as in the `text_length` example above, where each arm yields `i64`. A closure's body is not an arm: it returns its value with `return`, as a function's body does, and never yields its final expression ([section 2.5](#25-function-types)).

**Every arm is checked, each against its own type.** The arms are type-checked on the generic body, before monomorphisation, so a broken arm is an error even if no instantiation selects it:

- A **single-type arm** narrows `T` to that type inside the arm: in `String => { ... }`, `item` is a `String`, so `item.as_str()` is fine.
- A **multi-type arm** (`u8 | u16 | u32 | u64 => ...`) is checked once for each listed type, and must be valid for all of them.
- The **wildcard arm** `_` knows only `T`'s declared bounds, like ordinary generic code: a method, operator or field its bounds do not give is refused (E0358, E0229, E0204).

```cryo
function show<T>(x: T) -> i32 {
    return static match (T) {
        string    => { x.length() as i32 }   // `x: string` here
        i32 | i64 => { x as i32 }            // checked as i32, then as i64
        _         => { 0 }                   // only `T`'s bounds; `x.length()` here would be E0358
    };
}
```

This is what makes the construct useful: an arm may use operations valid only for its own type, without every arm having to compile for every `T`.

**The subject may be any type parameter in scope** — the enclosing type's parameter, or one introduced by the method itself:

```cryo
type struct Slot<T> {
    value: T;

    // `T` here comes from the type.
    is_flag(&this) -> boolean {
        return static match (T) {
            boolean => { true }
            _       => { false }
        };
    }
}

type struct Counter {
    integers: i32;

    // `T` here is introduced by the method.
    note<T>(mut &this, item: T) -> void {
        static match (T) {
            i32 | i64 => { this.integers = this.integers + 1; }
            _         => { }
        }
    }
}
```

Whichever arm an instance keeps gives the value of the whole `static match`, so where one is read each arm's value is of the type expected of it (E0200 otherwise), or, where nothing is expected, of the type of the first arm's, and an arm that gives none leaves the `static match` (E0238).

`static match` is also permitted in a trait's default method body, which is what lets `io::Write::write<T>` dispatch on the payload type without each implementor restating the arms.

**A primitive-trait bound makes the arm list checkable.** When a [primitive trait](#118-primitive-traits) bounds the subject - written on it, or the supertrait of a trait written on it - the bound names a closed set of types, and a `static match` with no `_` arm must name every one of them. A missing type is an error (E0645) in the generic body itself, before any instantiation asks for it:

```cryo
function code<T>() -> i32 where T: UnsignedInteger {
    return static match (T) {     // error[E0645]: no arm for `u128`, `usize`, which the bounds of `T` allow
        u8  => { 1 }
        u16 => { 2 }
        u32 => { 3 }
        u64 => { 4 }
    };
}
```

A `_` arm takes every allowed type no arm names. An arm naming a type outside the set - `boolean` under `T: Integer` - can never be chosen, since no copy binds `T` to it, and is warned about (W0009), one warning per such type, with or without a `_` arm. With no primitive-trait bound, the arm list stays the accepted-type list, checked per instantiation as above; when such a match's arms name exactly one primitive trait's types and an instantiation has another type, the E0645 for it names that trait as the bound that would refuse the type where it is given.

**When to reach for it.** Prefer a trait bound when the operation is genuinely the same across types and the set is open. Reach for `static match` when the set of accepted types is closed and each one needs *different* code — width-specific integer handling, or a conversion whose implementation differs per source type. The standard library uses it for `Hash::fold`, `String::append`/`try_append`, `Str::from`, `Atomic<T>`, and `io::Write::write`.

### 11.8 Primitive Traits

`std::core::marker` declares seven marker traits, in the prelude, that the built-in value types alone have:

| Trait             | Supertrait  | Types                                                                 |
| ----------------- | ----------- | --------------------------------------------------------------------- |
| `Primitive`       |             | every integer, `f32`, `f64`, `boolean`, `char`, `string`              |
| `Numeric`         | `Primitive` | every integer, `f32`, `f64`                                           |
| `Integer`         | `Numeric`   | `i8`, `i16`, `i32`, `i64`, `i128`, `isize`, `u8`, `u16`, `u32`, `u64`, `u128`, `usize` |
| `SignedInteger`   | `Integer`   | `i8`, `i16`, `i32`, `i64`, `i128`, `isize`                            |
| `UnsignedInteger` | `Integer`   | `u8`, `u16`, `u32`, `u64`, `u128`, `usize`                            |
| `Float`           | `Numeric`   | `f32`, `f64`                                                          |
| `Bitwise`         |             | every integer, `boolean`: the types whose values combine bit by bit under AND, OR and XOR into another value of the type |

They have no methods. The compiler decides each from the type, as it decides `Copy`, so no implementation of one is written, and an `implement` of one is refused (E0312) - for another type, which a `static match` over the trait's types would have no arm for, and for a built-in type, which has it already. A trait may name one as a supertrait (`type trait Halve : UnsignedInteger { ... }`); it can then be implemented only for a type the primitive trait admits.

A bound of one says, in the signature, which types a generic accepts - a call with any other is refused where it is written (E0306 for a function, E0358 for a method) - and closes the set a `static match` over the parameter must cover ([section 11.7](#117-static-match--compile-time-type-dispatch)). The standard library writes them where its generics switch on the built-in types: `Hasher::fold` takes a `Primitive`, `RandomSource::next_range` a `Numeric`, and `Atomic<T>`'s `fetch_add` and `fetch_subtract` need `T: Integer`, so on an `Atomic<boolean>` they are refused (E0358) rather than adding to its 0/1 byte. Its `fetch_and`, `fetch_or` and `fetch_xor` need `T: Bitwise`, a marker trait in `std::core::marker` that the integers and `boolean` implement, so on an `Atomic<char>` or `Atomic<f64>` they are refused (E0358): the AND of two characters is no character.

### 11.9 Constant Parameters

A parameter written `const N: i64` stands for a constant instead of a type. An array's length may be such a parameter, so a type or a function is written once for arrays of every length:

```cryo
type struct Grid<const N: i64> { cells: [i32; N]; }

implement struct Grid<const N: i64> {
    static filled(value: i32) -> Grid<N> { return Grid { cells: [value; N] }; }

    sum(&this) -> i32 {
        mut total: i32 = 0;
        for (cell in this.cells) { total += cell; }
        return total;
    }
}

function total<const N: i64>(numbers: [i32; N]) -> i32 {
    mut sum: i32 = 0;
    for (mut i: i64 = 0; i < N; i++) { sum += numbers[i]; }
    return sum;
}
```

`Grid::<4>::filled(3)` is a `Grid<4>`, and `total([1, 2, 3])` reads that `N` is 3 from the array it is given. Each constant makes a copy of its own, as each type does, and `Grid<3>` and `Grid<4>` are two types (`E0214`).

**Declaring one.** Its type is an integer type, `boolean` or `char`; any other is refused (`E0325`, "a type parameter cannot stand for a constant of type `f64`"). It stands in the list among the parameters that stand for types, may have a default (`type struct Ring<T, const N: i64 = 4>`), and takes no bound. An inherent block declares it as the type does, `implement struct Grid<const N: i64>`, and a trait's implementation in its leading list, `implement<const N: i64> trait Total for Grid<N>`. An implementation may also be for one constant: `implement<> struct Grid<2> { ... }`.

**Giving one.** An argument is a literal, `-` and a number, or the name of a constant or of another constant parameter of the same type: `Grid<4>`, `Offset<-1>`, `Grid<SIZE>` with a module's `const SIZE: i64 = 4;`, `Letter<'x', true>`. What is worked out from a constant is given a name first: `const DOUBLE: i64 = SIZE * 2;`. A type where a constant goes, a constant where a type goes, a constant of another type and one past the range of the type are refused (`E0325`), and so is a local, whose value the types of a function cannot depend on. A constant that nothing in the call says is refused as a type is (`E0307`), and is written: `made::<8>()`.

**Using it.** In the body the parameter is a constant of its type: a value that is read, compared and calculated with, though not a pattern (`E0113`), and never assigned. As a type it is no name (`E0325`).

**As a length.** An array's length is an `i64`, so the parameter that stands for one is too. It stands alone there: `[T; N + 1]` is refused (`E0239`), since what a call gives could not say what `N` is; a length worked out from another is a parameter of its own. An array as long as `N` is no array of a length written out, whatever the copies are given (`E0200`). A constant below zero is refused where a copy would have an array of that length (`E0239`).

**A trait for every fixed array.** The target of an implementation may be a fixed array:

```cryo
type trait Total { total(&this) -> i64; }

implement<const N: i64> trait Total for [i64; N] {
    total(&this) -> i64 {
        mut sum: i64 = 0;
        for (number in *this) { sum += number; }
        return sum;
    }
}

implement<T, const N: i64> trait Total for [[T; N]; 2]
where [T; N]: Total {
    total(&this) -> i64 { return this[0].total() + this[1].total(); }
}
```

`[1, 2, 3].total()` calls the first, and an array meets the bound `T: Total` through it. A static method is called through an alias or a type parameter, `type Four = [i64; 4];` and `Four::zero()`. An array has no methods but those of traits, so `implement [i64; 3] { ... }` is refused (`E0104`), and so are an array after `&` or after `struct`; `[T]` is the `Array<T>` of the library and is named so. `Drop`, `Copy`, `Send` and `Sync` are a fixed array's and a tuple's by what their elements are, and `Eq`, `Ord` and `Hash` a fixed array's ([section 2.4](#24-array-types)): an implementation of one of these for one of them is refused (`E0308`). So is one of a trait that the library implements for every fixed array: `Clone`, `Default`, `Display` and `Debug`.

---

## 12. Implement Blocks

`implement` adds methods to a type without modifying its original declaration. There are three forms.

The type a head names may be written after a kind keyword, `struct`, `enum` or `union` (`implement struct Point`, `implement trait Eq for enum Color`). The keyword is optional, and when written it names the kind of that type: `struct` a struct, `enum` an enum, `union` a union, and an alias the type it names. A keyword naming another kind is refused (E0319), with the type's own keyword as the fix; a type that is none of the three, such as a primitive, takes no keyword, and the fix removes it.

A head may name the type through an alias, since an alias is the type it names: with `type PointAlias = Point;`, `implement trait Measure for PointAlias` implements `Measure` for `Point`, and `implement PointAlias { .. }` gives `Point` its methods. They are reached through either name - on a `Point` value, on a `PointAlias` value, as `Point::at(..)` or `PointAlias::at(..)`, through a bound and through a trait object - and an alias of an alias reaches the same type. The alias must reach a type a head names by its declaration, a struct, an enum, a union or a primitive; one naming a generic instance (`type WideWrapper = Wrapper<i64>;`), a pointer, an array or a function type is refused (E0320). A generic instance is implemented for by writing it after `for` (`implement trait Widen for Wrapper<i64>`).

### 12.1 Inherent Implementation

Adds methods to a type. For a struct, an inherent block is interchangeable with declaring the methods inline:

```cryo
type struct Point { x: i32; y: i32; }

implement struct Point {
    distance_to(&this, other: Point) -> f64 {
        const dx: f64 = (this.x - other.x) as f64;
        const dy: f64 = (this.y - other.y) as f64;
        return (dx * dx + dy * dy).sqrt();
    }
}
```

Inherent blocks are the **only** way to add methods to enums:

```cryo
type enum Color { Red; Green; Blue; }

implement enum Color {
    to_string(&this) -> string {
        match (this) {
            Color::Red   => { return "red";   }
            Color::Green => { return "green"; }
            Color::Blue  => { return "blue";  }
        }
    }
}
```

**Methods for some instances.** An inherent block on a generic type whose head starts with its own parameter list, `implement<T>`, writes the type's arguments rather than declaring them, so they may be types: the block's methods belong to exactly the instances its head accepts. A call on any other instance does not find them (`E0358`), and a generic body calls them only on a receiver every instantiation of which the head accepts:

```cryo
type struct Wrap<T> { value: T; }

implement<T> struct Wrap<Wrap<T>> {
    inner(&this) -> T where T: Copy { return this.value.value; }
}

function main() -> i32 {
    const nested: Wrap<Wrap<i32>> = Wrap { value: Wrap { value: 4 } };
    const four: i32 = nested.inner();
    // Wrap { value: 4 }.inner()    // E0358: `Wrap<i32>` is not a `Wrap<Wrap<T>>`
    return four - 4;
}
```

A head with no leading list, `implement struct Wrap<T>`, declares its names and is for every instance. A block for one instance whose arguments are all types writes an empty leading list, `implement<> struct Wrap<i64>`: without it the names after the type would be declared, and `i64` is no name to declare.

**A block for some instances adds names.** A method of a block for some instances is refused (`E0308`) where the type's own body declares one of the same name, or where an earlier inherent block whose head accepts an instance this one accepts too declares one, and so is a method of a block for every instance written after such a block: heads overlap as trait heads do (section 12.2). `implement<T> struct Wrap<Wrap<T>>` and `implement<T> struct Wrap<Pair<T>>` accept no instance in common, so each may declare a method of one name; either overlaps `implement struct Wrap<T>`. Blocks for every instance, like the type's body, may overload a name by its parameters; two methods every instance has that share a name and take the same parameter types - in the body, in blocks for every instance, or one in each - are refused (`E0308`), since a call is selected by its arguments and could never reach one of them. The receiver's form (`&this`, `mut &this`) does not tell two methods apart, and a block's parameters are compared as the type's own: `takes(&this, x: T)` in `implement struct Wrap<T>` is the same as in the body of `Wrap<T>`. Two such methods in one module are reported at the later ("defined again here"), the earlier labelled "first defined here". In two modules neither is earlier, so the error is reported at the one whose module imports the other's, the other labelled "also declared here": a program's method beside the standard library's is reported at the program's, since every program reaches the standard library and the standard library no program.

### 12.2 Trait Implementation

Provides the method bodies a trait requires for a specific type. Use this to make `T` participate in generic code that has a `where T: SomeTrait` bound.

```cryo
type struct Meters { value: i32; }

implement trait Eq for Meters {
    equals(&this, other: &Meters) -> boolean {
        return this.value == other.value;
    }
}
```

A generic implementation with a where-clause implements the trait only for the instantiations whose arguments satisfy it: `implement<T> trait Clone for struct Array<T> where T: Clone` gives `[i32]` a `clone`, and gives none to `[Ref]` when `Ref` does not implement `Clone`. A call of such a method on an instantiation the clause refutes is refused where it is written (E0358, naming the trait and noting the where-clause).

A bound in the clause that writes its trait with arguments holds only at those arguments: `implement<E, F> trait Lift for struct Pair<E, F> where F: From<E>` gives `Pair<Low, High>` a `lift` only where `High` implements `From<Low>`, and every type implementing `From` of itself does not make the clause hold for every pair. A parameter the implementation writes only in its trait's arguments takes the argument the trait is asked at: `implement<E, F> trait Convert<E> for struct Wrap<F> where F: From<E>` makes `Wrap<High>` a `Convert<Low>`, and a bound `W: Convert<Low>` passed a `Wrap<Plain>` is refused (E0306).

Inside a generic body, a receiver whose type still names the body's parameters (`w: &Wrap<T>`) has such a method only where the body's own bounds give the clause, since every copy of the body calls the method the body selects: `w.dup()` under `implement<T> trait Dup for struct Wrap<T> where T: Dup` needs `where T: Dup` on the function, its implementation's, or its type's declaration, and is refused at the call without it (E0358, naming the bound to add). A clause whose trait takes arguments needs a bound at those arguments: `where F: From<G>` does not give `F: From<E>`.

### 12.3 Implement Blocks on Primitives

Implement blocks may target primitive types, which is how the standard library hangs methods off `boolean`, the integer types, and `string`:

```cryo
implement boolean {
    to_i32(&this) -> i32 {
        if (this) { return 1; }
        return 0;
    }

    static default() -> boolean {
        return false;
    }
}
```

After the block is loaded, `my_bool.to_i32()` resolves like any other method call. Resolution is at compile time; no dynamic dispatch.

An `implement` block on a primitive may declare constants as well, which are reached through the primitive and through an alias of it ([section 8.8](#88-constants)):

```cryo
implement i32 {
    const ANSWER: i32 = 42;
}

const a: i32 = i32::ANSWER;
```

A path naming a constant the primitive does not declare names no value and is refused (`E0201`), through an alias of the primitive too. The standard library declares the primitives' limits this way:

| type | constants |
|---|---|
| every integer type, `i8` to `i128`, `u8` to `u128`, `isize`, `usize` | `MIN`, `MAX`, and `BITS: u32`, the width in bits |
| `char` | `MIN` (`'\0'`), `MAX` (`'\u{10FFFF}'`), and `BITS: u32` (32) |
| `f32`, `f64` | `EPSILON`, `MAX`, `MIN` (the most-negative finite value), `MIN_POSITIVE` (the smallest positive normal value), `INFINITY`, `NEGATIVE_INFINITY`, `NAN` |

`boolean` declares none. An integer limit is a compile-time integer, so `[u8; u64::MAX >> 61]` is an array of 7 and `static_assert(i32::MAX == 2147483647)` holds.

### 12.4 Which Method a Call Names

A method call `recv.m(...)` names the one method `m` its arguments bind to, and no kind of method outranks another. Two methods of one name that both fit the arguments make the call ambiguous, and it is an error; in particular, a non-generic method does not win over a generic one by being non-generic:

```cryo
type struct Box2 { v: i32; }
implement struct Box2 {
    put(&this, x: i32) -> i32 { return x; }
    put<T>(&this, x: T) -> i32 { return 0; }
}

const b: Box2 = Box2 { v: 0 };
const n: i32 = b.put(1);    // error[E0154]: both `put`s apply
```

A static method is chosen the same way, its generic overloads by the type arguments its arguments (or its turbofish) bind. With `conv<U>(u: U)` and `conv<U>(u: U, w: U)` on `Plain`, `Plain::conv(7, 9)` calls the second. A static call two overloads accept is E0154, whether both are generic or one is not, and a call none accepts is E0214. A generic overload whose `where` clause the arguments fail does not accept them, as for a free function: with `h<U>(u: U) where U: Shout` and `h(u: i32)` on `P`, and an `x: i32`, `P::h(x)` calls the second.

**A receiver that is a reference.** A call's receiver is a `&X` - written so, or an `X` the call borrows - and the methods of `X` itself come first: when `X` is a reference, those an implementation for references ([section 10.2](#102-implementing-a-trait)) gives it. Only when `X` has no method of the name is the reference looked through, and the referent asked the same way, one step at a time. So `r.describe()` with `r: &i64` is `i64`'s `describe` (`X` is `i64`), while `rr.describe()` with `rr: & &i64` is the `describe` of `Describe for &T` (`X` is `&i64`), and with `rrr: & & &i64` the same implementation's at `X = & &i64`. A call a bound answers in a generic body names the method of the type the parameter becomes, the same way, even when that type is a reference.

A receiver with an **inherent** method `m` - one its own type declares - and a trait impl that also provides an `m` the arguments bind to calls the inherent method: a type's own method outranks a trait's, whichever order the `implement` blocks were written in and whether the receiver or either method is generic. The path forms are the same call and the same choice: `T::m(recv, ...)`, `T::m()` for a static method, and `T::m` as a value. The trait's method is named by the impl-qualified path `(Tr for T)::m(&recv, ...)` below. The method form chosen this way warns (`W0019`): `recv.m(...)` on a receiver of a concrete type whose own `m` hides a trait's `m` the arguments bind to as well names both methods and the call that reaches each, the trait-qualified `Tr::m(&recv, ...)` and the type's path `T::m(&recv, ...)`. Either written out warns nothing, nor does a call made through a bound. So a method a later release adds to a type, the standard library's included, cannot silently take over a call a trait's method of the same name used to answer: the program still builds and calls the type's own, and the warning says so. Through 1.x it is a warning; at 2.0 it is an error. A name two traits provide, with no inherent method the arguments bind to, is an error (E0156), whether the call is written `recv.m(...)`, `T::m(recv, ...)`, `T::m()` for a static method, or `T::m` as a value, and never a pick by declaration or import order. On an instantiation of a generic type (`String`'s `fmt`, from `Display` and `Debug`) each implementation counts whether it is written for the template (`implement<A> trait Display for String<A>`) or for that instantiation. The error names each candidate where it is declared and the spelling that chooses. A call made through a bound (`x.m()` where `x: &T` and `where T: Tr`, or the path `T::m(...)` and the value `T::m` under the same bound) names `Tr::m`, since `T` has no methods but its bounds' where the call is written — the concrete type it is later instantiated with does not change that, even when it has an inherent `m` or implements a second trait providing `m`. The arguments of the method form and of the path form `T::m(x, ...)`, receiver first, are checked where the call is written, against `Tr::m` at the bound's arguments, whether the bound is written on `T` or reached through a supertrait (`where T: Sub`, `Sub : Tr`) or a projection (`where C::Item: Tr`): a missing argument is refused (E0216), an extra one (E0215) and a mistyped one (E0214), in a generic body nothing instantiates as in one instantiated. A parameter bounded by two traits that both provide `m` directs nothing, and the instantiation reports the tie. A member none of the parameter's bounds declares is refused at the member: `x.m()` where it is written (E0358), and the path `T::m(...)` and the value `T::m` (E0358), or `(Tr for T)::m` where `Tr` declares no `m` (E0233), once the body is instantiated - a generic body nothing instantiates is not refused for such a path. A bound written on a type that has methods of its own (`where HighError: From<E>`, [section 10.3](#103-trait-bounds-with-where)) does not change which of them a call names: `HighError::from(e)` is `HighError`'s own `from` when that takes `e`, and the bound's otherwise; `(From<E> for HighError)::from(e)` is always the bound's.

```cryo
type trait Beta { go(&this, u: i32) -> i64; }
type struct IgTn { v: i32; }
implement trait Beta for IgTn { go(&this, u: i32) -> i64 { return 2; } }
implement struct IgTn { go<U>(&this, u: U) -> i64 { return 1; } }

function via<T>(x: &T) -> i64 where T: Beta { return x.go(0); }

const ig: IgTn = IgTn { v: 5 };
const a: i64 = ig.go(7);                     // 1: the inherent `go` outranks `Beta::go`, and warns (W0019)
const d: i64 = IgTn::go(&ig, 7);             // 1: the same choice through the path
const b: i64 = (Beta for IgTn)::go(&ig, 7);  // 2
const c: i64 = via::<IgTn>(&ig);             // 2: the bound names `Beta::go`
```

**A head for every type comes last.** An implementation written for every type, `implement<T> trait Twice for T where T: Describe`, gives its methods to each type whose value meets its where-clause. A call finds such a method only when the receiver's own methods and the implementations written for its type give none of the name: then `x.twice()`, a call through a bound, `Twice::twice(&x)` and `i64::twice(&x)` all call the head's method, with `T` bound to the receiver's type. A static method is called through the type's path alone, `Plain::make(n)`. Through a path as through a method call, a head gives its methods only to a type that meets its where-clause: with `implement<T> trait Build for T where T: Make`, `Lacking::build(6)` on a type without `Make` finds no method (`E0233`). The arguments of a call through a path bind to the head's method as they bind to any method's: a string literal where it declares a `Str` is converted ([section 16.1.1](#1611-implicit-converters)) and a `String` is read as its view, so `Plain::measure("text")` passes a `Str`. A written implementation of the head's own trait for a type the head accepts is refused as an overlap (E0308), so the two never compete for one call.

**A method as a value.** A method named by path without a call is a function value. A static method's value has the method's own signature; a method with a receiver takes the receiver as its first parameter: for `step(&this, u: i32) -> i64`, `Pt::step` is a `(&Pt, i32) -> i64`, called `f(&p, 7)`; `mut &this` gives `mut &Pt` and `this` gives `Pt`. A primitive's and an enum's methods are values the same way, those from a trait's implementation included: `i64::compare` is a `(&i64, &i64) -> Ordering`, so `values.sort_by(i64::compare)` sorts, and `Level::weight` is a `(&Level) -> i32`; a variant of the name is the variant. The value names one method, chosen as a call's is: an inherent `m` beside a trait's `m` is the inherent one, and `(Tr for T)::m` is the trait's. A method generic in its own parameters, or a method of a generic owner, is taken as a value the same way, and its type arguments are inferred from the use, as a generic function's are ([section 2.5](#25-function-types)): `const g: (&Wrap<i32>) -> i32 = Wrap::get;`. A generic owner's method with parameters of its own binds both sets: the owner's from the arguments written on the owner or the expected type, the method's from its turbofish or the expected type, so `Wrap::<i32>::conv::<u8>` and `const k: (&Wrap<i32>, u16) -> i32 = Wrap::keep;` are each one instance. A parameter nothing binds is E0307. An overloaded method is chosen as an overloaded function is: the overload whose value fits the turbofish and the expected function type, so with static methods `conv<U>(u: U)` and `conv<U>(u: U, w: U)` on `Plain`, `const f: (u8, u8) -> u8 = Plain::conv::<u8>;` takes the second. When no expected type and no turbofish choose, or more than one overload fits, the value is refused as ambiguous (E0154). In a generic body, `T::m` through a bounded parameter is the value of the bound's method the same way, with `This` being `T` and the bound's trait arguments put in: `T::compare` under `where T: Ord` is a `(&T, &T) -> Ordering` and `T::default` under `where T: Default` a `() -> T`, so a generic function it is passed to binds its own parameters from that type where the body is written, and each copy calls the method of the type `T` becomes. That type is not looked through as a receiver is: with `T` bound to `&i64`, `T::compare` - taken as a value or called - is the `compare` the implementation of `Ord` for references gives `&i64`, which takes the `& &i64` it is handed, never `i64`'s.

```cryo
type struct Pt { v: i32; }
implement struct Pt { step(&this, u: i32) -> i64 { return (this.v + u) as i64; } }

const p: Pt = Pt { v: 5 };
const f = Pt::step;                      // (&Pt, i32) -> i64
const n: i64 = f(&p, 7);                 // 12
```

**The impl-qualified path.** `(Tr for T)::m` names the `m` that `Tr`'s implementation for `T` delivers, whatever other traits provide `m` for `T`. It is one rule for every shape the tie takes: a static method, `(Tr for T)::m()`, which no receiver could select; a method with a receiver, `(Tr for T)::m(&recv, ...)`, the receiver its first argument; a method taken as a value, `(Tr for T)::m`; and the form inside a generic body, `(Tr for U)::m()` with `U` a type parameter, which selects `Tr`'s implementation for whatever `U` is instantiated with, or `(From<E> for HighError)::from(e)` under `where HighError: From<E>`, which selects the implementation of `From` each instantiation's `E` selects. The head reuses `for` exactly as `implement trait Tr for T` writes it - a trait, then a type by name with generic arguments if any - and is followed by `::` and one member. A head whose type does not implement the trait is refused (E0306, the bound the head asserts), one whose implementation has no such member is refused at the member (E0233), and the call's arguments are checked against that implementation's signature. A generic trait implemented for the type at several argument lists is implemented as many times, and the head's written arguments name one of them: with `implement trait Tag<i64> for Square` and `implement trait Tag<i32> for Square`, `(Tag<i32> for Square)::twice(&s)` runs the second's `twice`, and `(Tag for Square)::twice(&s)` names neither and is refused (E0156), naming each implementation and the heads that choose. The method form `s.twice()` names neither either and is refused the same way, never sent to the implementation written first; a method call whose arguments one implementation's method takes better than the other's - with `conv(&this, x: T)` in each, `s.conv(true)` for `Conv<i64>` and `Conv<boolean>` - calls that one. Every form of the call follows this, and so does the method taken as a value: `s.twice()`, `Square::twice(&s)` and `Tag::twice(&s)` are refused alike, for a concrete type, for a generic one in a generic body, for a type parameter that two bounds give the name, and where two implementations for every type give it. A generic method's own type parameters bind from the path's turbofish, `(Tr for T)::m::<u8>(&recv, x)`, or from the arguments after the receiver, as they do for `recv.m(x)`. The trait-qualified call `Tr::m(&recv, ...)` also resolves, by the receiver's type, but only where there is a receiver; the impl-qualified path is the form E0156 proposes. A receiver that is a trait object has no implementation written for it, so `Tr::m(obj, ...)` calls the method `Tr` holds in the object's table: with `obj: virtual &Error`, whose trait inherits both `Display` and `Debug`, `Debug::fmt(obj, f)` calls `Debug`'s. A trait the object's trait neither is nor inherits from is refused at the path (E0306). The method form `obj.fmt(f)` names neither, and since the object's concrete type is not known no implementation can choose, so it is refused (E0156), naming each trait's declaration and the path form that chooses, `Display::fmt(obj, f)`; a method only one of the object's traits declares is called by the method form as it is. It has the return of the implementation the receiver selects, a generic trait's included: `Peek::peek(&p)` with `trait Peek<R>` and `implement trait Peek<i32> for Plain` is an `i32`, and a receiver whose type does not implement the trait is refused at the path (E0306). In a generic body the receiver may be a type parameter: `Show::show(p)` with `p: &P` under `where P: Show` runs the implementation of whatever type each instantiation binds `P` to, as `p.show()` does, and has the trait's declared return at the bound's arguments (`Peek::peek(p)` under `where P: Peek<i32>` is an `i32`). The arguments are checked against the trait's method at that bound. A parameter no bound in scope gives the trait is refused at the path (E0306), whatever it is instantiated with.

```cryo
type trait Beta  { go(&this) -> i32; static make() -> i32; }
type trait Gamma { go(&this) -> i32; static make() -> i32; }
type struct P { v: i32; }
implement trait Beta  for P { go(&this) -> i32 { return 2; } static make() -> i32 { return 2; } }
implement trait Gamma for P { go(&this) -> i32 { return 5; } static make() -> i32 { return 5; } }

const p: P = P { v: 1 };
const a: i32 = P::make();               // error[E0156]: two traits provide `make`
const b: i32 = (Beta for P)::make();    // 2
const c: i32 = (Gamma for P)::go(&p);   // 5
const f: () -> i32 = (Gamma for P)::make;
```

---

## 13. Modules and Imports

Cryo organises code into modules using a hierarchical namespace system. Every source file declares its namespace, and files reference each other through `import`.

### 13.1 Namespaces

Every Cryo source file begins with a `namespace` declaration that establishes its position in the module hierarchy: `namespace MyApp;` in a program's entry file, `namespace MyApp::Utils;` in a file of utilities beside it, `namespace std::collections::array;` in the standard library's array file.

```cryo
namespace MyApp::Utils;

function clamp_to_byte(value: i32) -> i32 {
    if (value > 255) { return 255; }
    return value;
}
```

The namespace serves as the file's identity within the project. The compiler uses it to resolve imports and to mangle symbol names so that two unrelated functions named `parse` from different modules do not collide at link time.

An import finds a module's file among the `.cryo` files below the project's source roots and the standard library's, by the namespace each declares or by its path below one of those roots. The source roots are the entry point's directory, each of the cryoconfig's `source_paths`, each dependency's root and, under `cryo test`, the project's `tests/` directory: these are the files a build indexes, and every file it can load is one of them, so a file elsewhere in the project's directory - beside the cryoconfig, say, when the entry point is `src/main.cryo` - is no module an import can name (`E0500`). A path written in the standard library names only the standard library's files, and one written in a dependency or a vendored library never names a file of the program that uses it: a package does not depend on its user, so a program's `core/_module.cryo`, or a file of its declaring `namespace alloc::box;`, is never the standard library's `core` or `alloc::box`. A directory whose name begins with `.` holds no sources - a build's outputs, such as `stdlib/.bin`, or a tool's state - so a file inside one declares no module an import can name (`E0500`). A directory named `projects` below the project's `tests/` directory holds the test packages `cryo test` builds one by one, each with its own cryoconfig, so no file inside one is a module of the project; a `projects` directory anywhere else is read like any other. What each file declares is kept in a namespace-index cache, keyed by the compiler, the root, the file's path below it and a digest of its content, so a run lexes only the files whose content it has not read before; a build keeps it in `<output_dir>/namespace-index`, a single-file `cryo check`, which writes no build, in `.bin/namespace-index` beside the file, and the language server keeps none.

### 13.2 Module Aggregators

A directory of related files uses a `_module.cryo` aggregator to declare which submodules exist and how far each reaches.

```cryo
// src/geometry/_module.cryo
namespace app::geometry;

module point;
module {
    line;
}
internal module cache;
```

```cryo
// src/geometry/point.cryo
namespace app::geometry::point;

type struct Point { x: i32; y: i32; }
```

```cryo
// src/geometry/line.cryo
namespace app::geometry::line;

type struct Line { length: i32; }
```

```cryo
// src/geometry/cache.cryo
namespace app::geometry::cache;

const CAPACITY: i64 = 64;
```

```cryo
// src/main.cryo
namespace app;

import app::geometry::point::{ Point };

function main() -> i32 {
    const origin: Point = Point { x: 0, y: 0 };
    return origin.x;
}
```

The standard library's `std::future` aggregator is written the same way: `module future::poll;`, `module { future::waker; future::traits; }`, `internal module future::reactor;`.

A submodule is public: `module x;` declares one, and `module { a; b; }` declares several, each entry ending in `;`. Each names a file of the declaring file's own package, looked for first beside it as `x.cryo` or `x/_module.cryo`; a line naming no such file is refused where it is written (`E0500`). Every file the build indexes to find its modules has its `module` lines checked so, whether or not the program imports that file, so whether a line is refused never depends on what the program imports. A line behind a platform gate names its file only where the gate holds: `![windows] module registry;` is no part of a program for Linux, which neither looks for the file nor reads it, and the same is so of a gated `import` or `export`. `public module` is refused (`E0117`), since there is no other kind of module for `public` to tell it from. `internal module x;` and `internal module { a; b; }` declare submodules that reach only their own package, one cryoconfig project. An import or an export of an internal module from another package is refused (`E0353`), and so is a module declared under one, which reaches no further than its parent. The line that declares a module decides its reach even when nothing a program imports loads the file holding that line, as when the program imports the module directly. Everything an internal module declares reaches its package however it is marked: a `public` function in it called from another package is `E0353`, a type named from there is `E0503`, and a public signature may not name it (`E0506`, [section 13.4](#134-visibility)).

A `module` line is written only in an aggregator - a directory's `_module.cryo` - or in its package's root file: the program's entry point (its cryoconfig's `entry_point`, and each `[[bin]]`'s) or a library's `lib.cryo`, the standard library's among them. A `module` line in any other file is refused where it is written (`E0511`), whether or not the program imports that file, and the help names the aggregator of the file's directory to move the line into. A file is a root by being its package's entry, not by its name: a `lib.cryo` that is no library's root is any other file. So what a directory holds is declared where the directory is described, and a module never declares its siblings.

A `module` line is **structure only**: it declares that a submodule exists, drives discovery, and suppresses a build-order edge. It does not bring the child's name or the child's symbols into any importer's scope. Importing `std::collections` therefore does not let you name `Array` — reaching a submodule takes an `import` of that submodule, or an `export` in the aggregator (see [section 13.5](#135-re-exports)).

A `module` line declares a module of its own package, never one of another: a program's `internal module { log; }` is never the standard library's `std::log`. Its path is looked for first in the directory of the file writing it, so `module abi;` in `gates/_module.cryo` declares `gates/abi.cryo` even when the package has a top-level `abi` too; a path not found there is looked for as an import's is, within the package. A submodule's file is found under its name as written, in lowercase, or in snake case: `module NodeLocator;` finds `node_locator.cryo`. Whichever spelling found it, the file is named as its directory spells it - in diagnostics, panic locations and `location()` - so a filesystem that ignores case does not change the name a program reports.

### 13.3 Imports

```cryo
import std::collections::array;                          // import the module
import std::core::cmp::*;                                // wildcard: everything public
import std::collections::hashmap as maps;                // aliased
import std::collections::str::{ Str, Utf8Error };        // selective import (brace list)
import std::collections::string::{ String as Owned };    // an item under another name
import std::core::pair::Pair as Couple;                  // the same, for one item
```

A plain `import std::collections::array;` binds the module and no names from it: its items are reached by path, `array::Array`. A brace import binds the module the same way and its entries besides: `import std::collections::str::{ Str };` brings `Str` in bare and leaves `str::Utf8Error` reachable by path, so the plain line is never needed beside it. Only the wildcard brings a module's names in bare, and the compiler's own prelude is the one wildcard a file gets without writing it. An import whose path names no module is refused at the import (`E0502`), and the help names the module the path abbreviates (`core::option` for `std::core::option`).

An entry's `as` binds the declaration it names under another name, and only that name: `import Toml::{ parse as toml_parse };` makes `toml_parse` Toml's `parse`, and does not bring `parse` into scope. The alias is the declaration itself - its overloads, its generic parameters, a type's statics and methods - not a second spelling looked up later.

A module alias names the module itself. `import Math::Vector as V;` makes `V::Vec2`, `V::Vec2::new(..)`, `V::length(..)`, `V::Axis::X` and the value `V::length` mean what the same paths through `Vector` mean; `Math` need not be a module. An alias is a module's name in its file, so an alias spelled like another module the file imports is refused (E0205). A path continues through an alias into the module's sub-modules as well as its own names:

```cryo
// src/json.cryo
namespace Json;

function twice(value: i32) -> i32 { return value * 2; }
```

```cryo
// src/json/inner.cryo
namespace Json::Inner;

function deep() -> i32 { return 7; }
```

```cryo
// src/main.cryo
namespace Main;

import Json as J;

function main() -> i32 {
    const n: i32 = J::twice(3);          // Json::twice
    const m: i32 = J::Inner::deep();     // Json::Inner::deep
    return n + m - 13;
}
```

An import's name continues the same way, plain or braced: with `import A::Toml;` or `import A::Toml::{ one };`, `Toml::Sub::three()` names `A::Toml::Sub::three`, and the sub-module is loaded although nothing imports it.

`import A::B as C;` names the item `B` of the module `A`, or the module `A::B`. When `A` declares an item `B` and `A::B` is also a module, the path names both, and neither is chosen: the import is an error (E0244). The braced forms are the same error, aliased or not, so there is no import that picks the item out of the pair; the fix is to rename one of the two. The module stays reachable by its path:

```cryo
// src/shapes.cryo
namespace Shapes;

type struct Json { n: i32; }
```

```cryo
// src/shapes/json.cryo
namespace Shapes::Json;

function encode(value: i32) -> i32 { return value; }
```

```cryo
// src/main.cryo
namespace Main;

import Shapes::Json as J;          // error[E0244]: `Shapes::Json` names both an item of `Shapes` and a module
import Shapes::{ Json };           // error[E0244]
import Shapes::{ Json as K };      // error[E0244]
import Shapes::Json;               // the module, as `Json::..`

function main() -> i32 {
    return Json::encode(0);
}
```

A name a file declares and a name it imports are one scope. Declaring a local item with the name of an import, or with an import alias, is a redeclaration (E0205); neither the local declaration nor the import wins:

```cryo
import std::collections::str::{ Str };
import std::collections::hashmap as Maps;

type struct Str { n: i32; }        // error[E0205]
type struct Maps { n: i32; }       // error[E0205]
```

A library registered with `cryo vendor` is imported as `vendor::<Name>`, and that is its module's name: `import vendor::RayLib;` binds the module, and `RayLib::InitWindow(..)` reaches its items. The generated binding declares `namespace RayLib;`, but a module reached through a `vendor::` import is named by the path the import writes. A build checks the bindings of each library it imports, pinned by a `[vendor.<Name>]` section or not: when the library's headers, include directories, defines, target, libclang or the generator have changed since they were generated, they are generated again before the import reads them.

In a file of a package that declares a C library `<name>` in a `[native.<name>]` section (23.6), `vendor::<name>` is that library, bound from its headers at the first import, and the machine's registry is not asked for the name. No other package can import it: each package's `vendor::<name>` is the library its own cryoconfig declares, so two packages that each declare `zstd` have two modules, and neither sees the other's.

Each `import` declaration imports from a single path. To bring two items from the same module into scope, use the selective brace form (`import M::{A, B};`) or write two separate `import` statements.

Wildcard imports are convenient but can cause name collisions; prefer the brace form or using the module name directly.

A brace entry brings its name in once. A second brace entry bringing in a name an earlier one already brought into the file, in the same namespace - another module's item of that name, or the same item again - is refused at the second import (E0243, "`parse` is imported twice"). The first import stays the name's, and a qualified path still names its own module's item:

```cryo
// src/json.cryo
namespace Json;

function parse(text: string) -> i32 { return 1; }
```

```cryo
// src/toml.cryo
namespace Toml;

function parse(text: string) -> i32 { return 2; }
```

```cryo
// src/main.cryo
namespace Main;

import Json::{ parse };
import Toml::{ parse };               // error[E0243]: `parse` is imported twice

function main() -> i32 {
    const b: i32 = Toml::parse("1");  // Toml's `parse`
    return parse("1") + b - 3;        // Json's `parse`
}
```

The fix is to remove one of the imports, or to bind one under another name: `import Toml::{ parse as toml_parse };`. An alias is a name like any other, so two entries binding one alias are E0243 too. A module's overloads of one function are one entry, not a repetition.

A wildcard is not a brace entry: two wildcards offering one name make only the bare use of that name ambiguous (E0154).

Types and values are separate namespaces, for imports as for declarations. A type `Tag` from one module and a function `Tag` from another, both imported, do not collide: `Tag` in a type position names the type and a call `Tag(..)` names the function. Two imports tie only in the namespace they share, so two wildcards offering a type `Tag` make the type uses ambiguous (E0154) and leave a function `Tag` imported from a third module callable:

```cryo
// src/shapes.cryo
namespace Shapes;

type struct Tag { id: i32; }
```

```cryo
// src/labels.cryo
namespace Labels;

function Tag(value: i32) -> i32 { return value; }
```

```cryo
// src/main.cryo
namespace Main;

import Shapes::{ Tag };                   // a type
import Labels::{ Tag };                   // a function: no collision

function main() -> i32 {
    const t: Tag = Tag { id: 3 };         // Shapes's type
    const n: i32 = Tag(4);                // Labels's function
    return n - t.id - 1;
}
```

**Imports that code chooses.** An `import` or an `export` stands in the braces of an `#if` or a `#for` among the declarations of a file, and in the code that a macro's call or a `#` call puts there. It does what the same line does in the file: the whole file may use what it names, above and below, and an `export` offers its names to whoever imports the file.

```cryo
// src/drivers/disk.cryo
namespace Main::drivers::disk;

function open() -> i32 { return 1; }
```

```cryo
// src/drivers/net.cryo
namespace Main::drivers::net;

function open() -> i32 { return 2; }
```

```cryo
// src/unix.cryo
namespace Main::unix;

function open_file() -> i32 { return 3; }
```

```cryo
// src/windows.cryo
namespace Main::windows;

function open_file() -> i32 { return 3; }
```

```cryo
// src/main.cryo
namespace Main;

import std::target;
import std::target::{ Os };

const DRIVERS: [string; 2] = ["disk", "net"];

#if (target::OS == Os::Windows) { import Main::windows::{ open_file }; } #else { import Main::unix::{ open_file }; }

#for (name in DRIVERS) { import Main::drivers::$name::{ open as ($"open_" + name) }; }    // open_disk, open_net

macro uses_maps() { import std::collections::hashmap::{ HashMap }; }
uses_maps!();

function main() -> i32 {
    mut seen: HashMap<i32, boolean> = HashMap::<i32, boolean>::new();
    for (opened in [open_file(), open_disk(), open_net()]) { seen.insert(opened, true); }
    return seen.length() as i32 - 3;
}
```

A file is read when a line that is chosen names it, and one that no such line names is not read at all: what is wrong in it is not said, and it may be missing. Where a line that is chosen names no module, or a name the module does not offer, that is refused as in the file (`E0500`, `E0502`), with where the code comes from. A name that only a branch which was not chosen imports is refused where it is used, with a note at that branch.

- `$` inserts any name of the line: a part of the path, an entry of the braces or what follows `as`. Each is one name, and a path of several is written with a `::` between them.
- Code that asks about a name waits for an `#if` or a `#for` that imports it, as it waits for one that declares it ([section 3.1](#31-running-code-while-compiling)), and asks once the module is there with what it implements.
- Code that a call puts in a file may import what the file, or the same code called before, imports already. Two lines that the file writes itself are refused then (`E0243`), in an `#if` too.
- A `module` line stands in no braces and in no code (`E0111`): it says what the package is made of, which is known before any code runs. None of the three lines stands in a function's body (`E0111`).

### 13.4 Visibility

| Modifier            | Meaning                                                                                  |
| ------------------- | ---------------------------------------------------------------------------------------- |
| *(none)* / `public` | Accessible to any module that imports this one. This is the default for top-level items. |
| `internal`          | Accessible to every module of the declaring package - for items and members alike.       |
| `private`           | Accessible only within the declaring module - for items and members alike.               |

A **package** is one cryoconfig project: the program being built, each of its dependencies, each vendored library, and the standard library, which is one package. `internal` is written wherever `private` can be - on an item, a field, a method, a static, a type's constant, a function or global in an `extern` block or the block itself ([section 17.1](#171-extern-blocks)), and as a member label `internal:` - and reaches every module of its own package and none of another's. A module is public; an `internal module` and everything it declares reach its package alone ([section 13.2](#132-module-aggregators)), so an item's reach is the narrower of its own and its module's.

Top-level items are **public by default**; mark an item `private` to confine it to its own module, or `internal` to its package. For top-level types (`struct` / `union` / `enum`, an alias and a trait), visibility is enforced across modules: naming a `private` type from another module, or an `internal` one from another package - in a type annotation, a struct literal, a bound, or a function signature - is rejected with `E0503`. Such a type remains fully usable where it is visible. A `private` function, constant or global named from another module, or an `internal` one from another package, by a path or an import, is `E0353`, as is a field, method or static reached so.

A signature may not name a type that reaches fewer modules than the signature does (`E0506`): a public signature may not name a `private` or an `internal` type, nor an internal one a `private` type. The signatures are a function's parameters, return and bounds, a type's fields and methods (seen as far as both the member and its type reach), an enum's payloads, an alias's target, a constant's type and a trait's methods. A trait implemented for a type is seen by every module that sees both, so neither the trait's arguments in its head nor the associated types it binds may name a type that reaches fewer: `implement trait Convert<Ledger> for Book` and `type Output = Ledger;` in `implement trait Produce for Book` are refused with a private `Ledger` when the trait and `Book` are public, and allowed when the trait or the type is private. A value of a type therefore never reaches a module that cannot name it; to hide a concrete type, return `implement Trait`. An `export` passes a declaration on with the reach it was declared with: an internal one re-exported stays its package's.

A trait's methods have no visibility of their own: they are reachable wherever the trait is. A `private` trait's methods are refused outside its module (`E0353`), and an `internal` trait's outside its package, even when a public type implements it, so `p.hidden()` from another module is refused whatever `p`'s type is.

This is the mechanism behind hiding iterator engines: a cursor struct can be `private` while its producer returns [`implement Iterator<...>`](#211-opaque-types-implement-trait), so callers consume the sequence through the trait and can never name the concrete type.

```cryo
// src/engine.cryo
namespace app::engine;

import std::core::iter::{ Iterator };

private type struct Cursor {                      // hidden outside app::engine
    at: i32;
    end: i32;
}

implement trait Iterator<i32> for struct Cursor {
    next(mut &this) -> Option<i32> {
        if (this.at == this.end) { return Option::None; }
        this.at = this.at + 1;
        return Option::Some(this.at);
    }
}

public function scan(count: i32) -> implement Iterator<i32> {
    return Cursor { at: 0, end: count };
}
```

```cryo
// src/main.cryo
namespace app;

import app::engine;

function main() -> i32 {
    mut total: i32 = 0;
    for (x in engine::scan(3)) { total = total + x; }          // fine - never names Cursor
    const c: engine::Cursor = engine::Cursor { at: 0, end: 0 };  // error[E0503]: `Cursor` is private to `app::engine`
    return total;
}
```

### 13.5 Re-exports

An `export` declaration lets a module pass names it did not declare on to its own importers. This is how an aggregator presents a flat surface over a directory of files.

```cryo
// src/clock/waker.cryo
namespace app::clock::waker;

type struct Context { ticks: i32; }
type struct Waker { id: i32; }
```

```cryo
// src/clock/poll.cryo
namespace app::clock::poll;

type struct Poll { ready: boolean; }
```

```cryo
// src/clock/_module.cryo
namespace app::clock;

module waker;                                     // structure (section 13.2)
module poll;
export app::clock::waker::{ Context, Waker };     // re-export two names
export app::clock::poll;                          // re-export the whole submodule
```

```cryo
// src/main.cryo
namespace app;

import app::clock;

function main() -> i32 {
    const context: clock::Context = clock::Context { ticks: 0 };
    const state: clock::Poll = clock::Poll { ready: true };   // poll's name, through the facade
    const same: poll::Poll = state;                           // the module poll itself
    return context.ticks;
}
```

After this, a file that writes `import app::clock;` reaches `clock::Context`, `clock::Waker` and `poll`'s names through the facade (`clock::Poll`), and the module `poll` itself (`poll::Poll`). A plain import binds the module and no names from it (section 13.3), so none of these is in scope bare: `Context` alone is refused. `import app::clock::{ Context, Waker };` brings those two in bare, and `import app::clock::*;` everything the facade offers. The standard library's `std::future` presents its children the same way.

**The rule, entire: an `export` grants an importer of this module exactly what the same path would grant if it were imported here** — and it grants this module the same thing, so a module that re-exports a name may also use it without writing the path a second time. The forms mirror `import`:

```cryo
export std::collections::str;                         // importers get the module, hence str::Str
export std::collections::str::{ Str, Utf8Error };     // importers get Str and Utf8Error, as Facade::Str
export std::collections::str as text;                 // importers get the name text
export std::collections::str::{ Str as View };        // importers get View, naming Str
```

An export entry takes `as` as an import entry does: `export std::fmt::{ printf as print };` binds `print` in the exporting module and offers it to its importers, where `print`, `Facade::print` and a glob all name `printf` itself.

There is deliberately **no `export M::*;`**. A glob re-export is the one form under which an importer's in-scope set changes because some *child* module gained a declaration, with the new name written down at neither end. `import M::*;` remains legal, where its effect is confined to the one file that wrote it.

Two rules follow and are not optional:

- **An export never widens visibility.** A `private` declaration stays unreachable through any number of hops. Naming one in a brace list is `E0241`, reported where the export is written, because that is the only place an author can fix it.
- **Re-exports chain, and every hop is explicit.** An `export` may name something the exporting module itself obtained through an `export`, so a chain can be as long as you like — but a module that writes no `export` re-exports nothing. No name arrives anywhere by accident, and moving a declaration between a module's children stays invisible to that module's ancestors.

A re-exported name is one declaration reachable by many paths: through the facade it is the same item, with the same identity, as at its home. A name that two of the facade's children both declare and both reach it through is refused where it is used through the facade (`E0155`), in a call as in a type annotation; neither child is picked.

Because an `export` changes what is *reachable* and never what is *compiled first*, two modules may re-export from each other without either becoming unsatisfiable. For the same reason the order modules are compiled in never decides what an `export` offers: a module in an import cycle with the exporter imports a re-exported name as any other importer does.

### 13.6 Modules and Types Share One Namespace

In a file's scope a name is a module or a type, never both. A module is spelled by any whole-segment suffix of its namespace — `Buffer`, `Gpu::Buffer`, `App::Gpu::Buffer` for `namespace App::Gpu::Buffer;` — once it is imported, and by that suffix inside its own file; a type is spelled by its name once it is declared or imported. A type whose name spells a module reachable from the same scope is a redeclaration, refused at the declaration or import that completed the pair (`E0205`, the same error as declaring a name twice):

```cryo
// src/gpu/buffer.cryo
namespace App::Gpu::Buffer;

type struct Buffer { handle: u64; }    // error[E0205]: `Buffer` is this module
```

```cryo
// src/gpu/vertex.cryo
namespace App::Gpu::Vertex;

type struct Point { x: f32; y: f32; }
```

```cryo
// src/main.cryo
namespace App::Main;

import App::Gpu::Vertex;

type struct Vertex { v: i32; }         // error[E0205]: `Vertex` spells the imported module

function main() -> i32 { return 0; }
```

A module may declare a type named like a *different* module, and a type may be reached through its module's path (`Buffer::Handle`) without being imported. The consequence is that a scope segment names exactly one owner, so `Buffer::make` is the module's function or nothing — there is no rule choosing between a module and a same-named type, because no scope holds both.

### 13.7 Name Lookup

A bare name is looked up through three tiers, innermost first:

1. the locals and generic parameters in scope at the use;
2. the file's own scope: the module's items, private ones included, and the names its imports bind - one scope, so a clash between the two is a redeclaration (E0205, [section 13.3](#133-imports));
3. the prelude.

An inner tier shadows an outer one silently. A local named like an imported function is not a diagnostic, and an imported type named like a prelude type replaces it in that file:

```cryo
// src/shapes.cryo
namespace Shapes;

type struct Option {
    n: i32;
}

function twice(value: i32) -> i32 {
    return value * 2;
}
```

```cryo
// src/main.cryo
namespace Main;

import Shapes::{ Option, twice };     // Shapes's own `Option` struct

function main() -> i32 {
    const o: Option = Option { n: 3 };   // Shapes::Option, not the prelude's
    const twice: i32 = 4;                // a local; `twice` is that local below
    return o.n + twice - 7;
}
```

Two candidates are ambiguous only within one tier: two wildcards offering one name (E0154), two brace entries binding it (E0243).

What a type is called and what a function, a macro, a constant or a variable is called are two sets of names, and each is looked up on its own: a file that declares a function `Shape` still sees the type `Shape` it imports, and one that declares a type sees an imported function of that name.

Nothing outside the tiers is reachable. A name declared exactly once in the whole program still does not resolve where nothing brings it into scope, and a path whose first segment no tier binds is not found, however fully it is spelled: `std::math::power(2.0, 3.0)` in a file that imports no `std::math` is E0203.

When a name is found nowhere in the program, and nothing there is spelled nearly like it, the error says where the standard library offers it. If one public declaration is meant, the error names its module and offers the `import` as an edit: `println("hi")` without an import of `std::fmt` offers `import std::fmt::{ println };`, and `fmt::println("hi")` offers `import std::fmt;`. If several modules declare the name, the error lists them and chooses none. A function called with `!`, or a macro called without it, is said to be one. What the library keeps to itself is never named, a program built with `no_std` is offered only what `std::core` declares, and one built with `no_core` nothing.

A path resolves one segment at a time. Its first segment is a bare name, looked up as above in the type namespace, since it names what owns the rest of the path - a type or a module, never a function or a variable; each later segment is looked up in what the segment before it named. A first segment spelled like a primitive type (`u16`, `boolean`, `string`) names that type before any tier is asked, as it does in a type annotation, so a function named `u16` neither hides `u16::MAX` nor is reached by it, and a plain call `u16()` still names the function:

```cryo
function u16() -> i32 { return 7; }

function main() -> i32 {
    const top: u16 = u16::MAX;            // the primitive's constant
    const next: u16 = u16::wrapping_add(top, 2);
    if (next != 1) { return 1; }
    return u16() - 7;                     // the function, which returns 7
}
```

A function sharing its name with a type of the same scope leaves the path through the type: `Limits::make()` is the type's static method beside a `function Limits()`. A module is found only among those the file can see - its own and the ones it imports, spelled as [section 13.6](#136-modules-and-types-share-one-namespace) allows - never by searching the program for its spelling, so what a path means never depends on which other modules exist in the program. A path that does not resolve is an error, with a suggestion where one exists.

---

## 14. Pointers and Memory

Cryo is a systems language. There is no garbage collector. Memory is managed through owning types: a type that owns memory implements `Drop`, and its destructor releases what its constructor acquired. Below them sit raw pointers and explicit allocation, which are unsafe operations ([section 6.11](#611-unsafe-blocks)): the examples in this section that read or write through a pointer, allocate or `delete` are written inside `unsafe` in a program.

### 14.1 Address-of and Dereference

The `&` operator takes the address of a value. The `*` operator follows a pointer to its target.

```cryo
mut x: int   = 42;
const ptr: int* = &x;       // ptr holds the address of x
const val: int  = *ptr;     // val is 42
```

A `string` is a pointer to bytes, and `s[i]` (or `*s`) reads the byte at `i` as a `char`. Like a `T*`, a `string` only reads the bytes it points at, whatever binding holds it: `s[i] = c` and `*s = c` are refused (E0250), and a `string` becomes a `mut u8*` or `mut void*` only by `as`, while a `mut` binding of a `string` is reassigned like any other. A `char` is wider than a byte, so there is no `char` in memory there to point at: `&s[i]` and `&*s` are refused (E0223). `s + i` is the pointer to the byte at `i`.

Pointer indexing is supported: `ptr[0]` is `*ptr`, and `ptr[n]` accesses the n-th element from the pointer's base.  This holds whatever the pointer points at: `p[i]` with `p: [T]*` is the `i`-th array from `p`, not an element of the array `p` points at; write `(*p)[i]` for that.

### 14.2 Heap Allocation

**Low level (`malloc` / `free`)** for raw byte buffers and FFI-shaped allocations:

```cryo
import std::core::intrinsics::{ malloc, free };

function main() -> i32 {
    const buf: mut u8* = malloc(1024);
    buf[0] = 0xFF;
    free(buf);
    return 0;
}
```

A bare `malloc`, `free` or `realloc` means a declaration in scope, as any bare name does: the module's own `intrinsic function`, an `extern "C"` it declares, or an import. With no such declaration in the writing module the bare name is an **error**, and the fix is to say which one is meant - `libc::free` for the C allocator, `allocator::free` for the Cryo one. There is no freestanding exception: under `no_std` the name is declared (extern or intrinsic), so the rule holds there as everywhere.

**Heap values (`new` / `delete`):**

```cryo
import std::collections::str::{ Str };

type struct Person { name: Str; age: i32; }

function main() -> i32 {
    const p: Person* = new Person { name: "Alice", age: 30 };
    const o: Option<i64>* = new Option<i64>::Some(41);
    delete p;
    delete o;
    return 0;
}
```

`new T { .. }` places a struct literal on the heap and yields a `T*`; `new E::V` does the same for a unit variant. What is placed is a value, and it is written: a type alone, `new Person` or `new i64`, is refused (`E0200`), since the memory would hold whatever it last held. A trait is no type (`E0313`), an enum is placed as one of its variants (`E0200`), a variant with a payload is given it (`E0216`), and a generic type written without arguments is of the instance expected (`const c: mut Cell<i64>* = new Cell { value: 7 };`), or refused where none is known (`E0307`).

**Placing a call's value (`new Path(args)`).** `new` followed by a call places the value the call returns and yields a pointer to it:

```cryo
import std::collections::hashmap;

type struct DefTable {
    count: i64;

    static new(count: i64) -> DefTable { return DefTable { count: count }; }
}

type struct Cell<T> {
    value: T;

    static make(value: T) -> Cell<T> { return Cell { value: value }; }
}

function make_pair(a: i32, b: i32) -> (i32, i32) { return (a, b); }

function main() -> i32 {
    const defs: mut DefTable* = new DefTable::new(0);        // a static method's value
    const cell: Cell<i32>* = new Cell<i32>::make(5);         // a generic type's, its arguments on the type
    const some: Option<i64>* = new Option<i64>::Some(41);    // a variant's
    const pair: (i32, i32)* = new make_pair(3, 4);           // a function's
    const map: hashmap::HashMap<i32, i32>* = new hashmap::HashMap<i32, i32>::new();   // through a module path
    delete defs;
    delete cell;
    delete some;
    delete pair;
    delete map;
    return 0;
}
```

One rule places every value: the call may return a value of any type - a struct, an enum, a tuple or a primitive - and `new` places it the same way, yielding a pointer to that type. The call is the call `Path(args)` written anywhere else: its path is resolved, its arguments checked and moved, and an argument left to inference inferred against the expected pointer's pointee, as for any call. Generic arguments written on a segment before the last are its scope's (`Cell<i32>::make`). The call runs first, then the storage is taken - from the value type's own `Allocate`, if it has one, else from the global allocator - and the value is moved into it. Nothing releases it where the `new` is written: `delete` releases it, its `Drop` first. A struct is not a function, so `new Point(1, 2)` is refused as `Point(1, 2)` is (`E0231`); a call that returns no value leaves nothing to place (`E0200`). A path naming a variant without parentheses names it in an enum only: `new Table::new` after a struct is refused (`E0640`).

**Array allocation (`new T[n]`):**

```cryo
const arr: int* = new int[100];
```

`new T[n]` allocates room for `n` contiguous `T` and yields a `T*`. The memory is **uninitialized** - it is the typed equivalent of `malloc(n * sizeof(T))`. Free it with `intrinsics::free(arr)`. For constructed, growable, bounds-checked storage prefer `Array<T>`.

**Where `new` gets its memory (`Allocate`).** `new` and `delete` are sugar over the trait `std::core::ops::Allocate`, as `a[i]` is over `Index` and `*p` over `Deref`:

```cryo
type trait Allocate {
    static allocate(size: u64, align: u64) -> mut void*;
    static release(ptr: mut void*, align: u64) -> void { }
}
```

`new T { ... }` of a struct that implements `Allocate`, and `new Path(args)` whose value is one, takes its storage from `T::allocate(size, align)`, with `T`'s size and alignment 16; the literal or the value is then stored into it as for any `new`. `new T[n]` of such an element type takes the block from the same `allocate`. A type with no implementation uses the global allocator, unchanged.

**When there is no memory.** `new`, `new T[n]`, a boxed enum variant and the heap storage of an array literal store into the storage their allocator returns without checking it, so no allocator that serves them returns null. The global allocator does not: when it has no memory it writes `out of memory allocating <size> bytes` to stderr and ends the process with exit code 101. It does not unwind, under either panic strategy, since an unwind runs drops and a drop may need memory; no `catch_unwind` sees it. A type's own `allocate` keeps the same contract: with no memory left it ends the program itself (a panic) rather than returning null. A program that can recover from running out allocates through an `Allocator` (`GlobalAllocator::allocate`, `Box::try_new`), which returns the error instead.

`delete p` releases `*p` as a scope exit releases a value of `p`'s pointee type: that type's `Drop`, if it has one, then the values its fields own, each released the same way. Then `delete p` hands `p` to the same implementation's `release` with the pointee type's alignment, instead of freeing it. `release` does nothing unless an implementation writes it, which is what an arena wants: its storage is reclaimed whole, never one object at a time. An allocator that does free single objects writes both methods. Where `p` is null, `delete p` does nothing, whatever the type: no `Drop` runs and no `release` is called.

```cryo
mut g_pool: [u8; 4096] = [0; 4096];
mut g_used: u64 = 0;

type struct Node {
    tag: i32;
}

implement trait Allocate for struct Node {
    static allocate(size: u64, align: u64) -> mut void* {
        g_used = (g_used + align - 1) & ~(align - 1);
        const p: mut void* = &g_pool[g_used as i64];
        g_used = g_used + size;
        return p;
    }
}

function main() -> i32 {
    const n: Node* = new Node { tag: 2 };   // from g_pool, through Node's implementation
    delete n;                               // Node's release: nothing
    return 0;
}
```

The compiler's own AST nodes are allocated this way: each node struct implements `Allocate` over the arena it reclaims at each target boundary. A generic type's implementation (`implement<T> trait Allocate for struct Cell<T>`) serves each instance's `new` and `delete`. `new Cell<i32> { .. }` allocates the instance `Cell<i32>`, and `new Cell { .. }` written without arguments allocates the instance the literal `Cell { .. }` would be: the one the expected pointer's pointee names, or else the one its field values bind. An implementation for any other type, an enum or a primitive, is refused (`E0312`), since `new` of such a type never calls one. An implementation is checked against the trait as any is ([section 10.2](#102-implementing-a-trait)): an `allocate` written with other parameters, another return type or a receiver is refused (`E0312`), and `release` may be left out, since its default does nothing.

**Taking it from an allocator for a while (`with_allocator`).** Every `new` written in a `with_allocator` block takes its storage from the block's allocator, any value whose type implements `Allocator`. An `Arena` is the usual one: a graph of nodes is built with plain `new`, used, and released whole when the arena is.

```cryo
import std::alloc::arena::{ Arena };
import std::fmt::{ println };

type struct Node {
    value: i64;
    next:  Node*;
}

function sum_of_squares(count: i64) -> i64 {
    mut arena: Arena = Arena::new();
    mut total: i64 = 0;
    with_allocator(arena) {
        mut head: Node* = null;
        for (i in 0..count) { head = new Node { value: i * i, next: head }; }
        while (head != null) {
            total += head.value;
            head = head.next;
        }
    }
    return total;                  // the arena releases every node here
}

function main() -> i32 {
    println(f"{sum_of_squares(4)}");   // 14
    return 0;
}
```

- **What it reaches.** The `new` and the `delete` written between the braces, those of closures and macros declared there, and those of a block given there to a macro. A function called from the block, and the code of a macro declared elsewhere, allocate as they always do. In a block within a block the inner allocator serves. Collections and `Box` take their allocator as a type argument, and are not changed by it.
- **`delete`.** In the block, `delete p` runs the value's `Drop` as anywhere, and gives the storage back to the block's allocator. So a value made outside the block is deleted outside it. What the block makes and does not delete is not dropped: its storage goes when the allocator lets it go.
- **A type with its own storage.** `new` of a type that implements `Allocate` asks that implementation, in the block too.
- **What is made in the block stays there** (`E0455`). Its storage may be gone once the block ends, so the pointer may not be assigned to a place that outlives the block, returned, or given to a call beside a `mut` reference to such a place that could keep it. The same holds for a pointer into it, for what holds it, and for what a closure of the block makes. What it holds may be copied out, as `total` is above, and a pointer to something made elsewhere may be handed on. What a function called from the block does with a pointer it is given is that function's own affair, as for any raw pointer.
- **The allocator** is lent to the block, so it is a place that can be written: `with_allocator(arena)` of a `const` is refused (`E0250`), a value that nothing names is (`E0460`), and so is one whose type is no `Allocator` (`E0306`). As for any borrow, no `await` may be written in the block (`E0455`). A `new` whose allocator returns an error panics.

`with_allocator` is a name everywhere else: only where `(...) {` follows it at the start of a statement does it open a block.

```cryo
import std::alloc::arena::{ Arena };

type struct Node { value: i64; }

function kept() -> Node* {
    mut arena: Arena = Arena::new();
    mut last: Node* = null;
    with_allocator(arena) {
        last = new Node { value: 1 };   // error[E0455]: what `new` makes in a `with_allocator` block cannot leave the block
    }
    return last;
}
```

**Higher level (`Box<T>` and the collections).** Prefer `Box<T>` over raw `malloc` for owning a single heap value, and prefer `Array<T>` / `String` / `HashMap<K, V>` over manual allocation for collections. They handle reservation, growth, and cleanup, and they implement `Drop`.

### 14.3 Null

`null` is the null pointer literal, valid in any pointer context. The primitive `string` is pointer-shaped (a NUL-terminated `u8*`), so it counts as a pointer context: `null` assigns to, initializes, returns as, and compares with a `string` without a cast.

```cryo
import std::fmt::{ println };

function main() -> i32 {
    const p: int* = null;
    if (p == null) { println("null"); }

    const s: string = null;          // string is pointer-shaped
    if (s == null) { println("no name"); }
    return 0;
}
```

A function-pointer type `(A) -> R` is a pointer context too, so an optional
callback slot takes a bare `null` wherever the type is stated - a binding's
annotation, a `return`, a struct-literal field ([section 17.4](#174-function-pointer-callbacks)):

```cryo
type struct Vtable {
    drop_fn: (void*) -> void;
    data:    void*;
}
const vt: Vtable = Vtable { drop_fn: null, data: null };
```

This is the `null` literal taking the type its context states, not a conversion
between `void*` and a function pointer. That conversion stays explicit in both
directions, so an arbitrary `void*` still cannot become callable without an
`as`.

Dereferencing a null pointer is undefined behaviour. For "may be absent" semantics on a value, use `Option<T>` rather than a nullable pointer; the compiler then forces you to handle the absent case at every use.

### 14.4 NonNull

`core::pointer::NonNull<T>` is a thin wrapper around `T*` that is never null. `NonNull::new` checks its pointer once and panics if it is null, so code holding a `NonNull<T>` never checks again. Containers and smart pointers in the standard library use `NonNull<T>` internally for that reason.

```cryo
import std::core::intrinsics::{ malloc, free };
import std::core::pointer::{ NonNull };

function main() -> i32 {
    const buf: mut u8* = malloc(16);
    const non_null: NonNull<u8> = NonNull::new(buf);   // a null `buf` would stop the program here
    free(non_null.as_pointer());
    return 0;
}
```

### 14.5 Volatile Places

Some memory answers when it is read or acts when it is written: a device's registers, a word an interrupt handler changes. The optimizer takes a program's memory to be the program's own, so it leaves out a write that a later one covers, reads once what is read twice, and drops a read nothing uses. `volatile`, written on the type of a place, says that every read and write of that place counts.

```cryo
type struct Uart {
    data:   volatile u32;
    status: volatile u32;
}

function send(uart: mut &Uart, byte: u32) -> void {
    while ((uart.status & 1) == 0) { }   // reads the register on every turn
    uart.data = byte;                    // one write, never left out
}

function clear(register: mut volatile u32*) -> void {
    unsafe { *register = 0; }
}

function main() -> i32 {
    mut uart: Uart = Uart { data: 0, status: 1 };
    send(&uart, 65);
    clear(&uart.data);
    return uart.data as i32;
}
```

**Where it stands.** `volatile T` is the type of a place, never of a value. It is written on a field, a `mut` global, the element of a fixed array (`[volatile u32; 4]`), and on what a pointer or a reference leads to. A local, a parameter, a result and a constant have no such type (`E0254`). A `*` binds after it: `volatile u32*` is a pointer to a volatile place, read-only as any `T*` is, `mut volatile u32*` one that is written through, and `volatile (u32*)` a volatile place holding a pointer.

**What it is of.** One instruction reads or writes the place, so `T` is an integer of up to 64 bits, a float, a `boolean`, a `char`, a pointer, or an enum whose variants carry nothing. A struct, an array, a `u128` is refused (`E0254`); mark its fields or its elements. Of a type parameter, `volatile T` is judged for the types it is used with, at the read or write. A field of a [`![repr(packed)]`](#1633-reprpacked) type may be volatile only where its type lies at any address, as a `u8` does (`E0467`).

**What an access is.** Reading the place gives a plain `T`, by one load, made even where nothing uses the value: the statement `*register;` reads. Writing it is one store. `place += x` and `place++` are one load and one store. Volatile accesses are made in the order the program makes them. A value with volatile places inside it is made, and moved, as any other value is: only an access that names the place is one of these, so the first contents of a struct literal are written like ordinary memory. Such a struct is not `Copy`, and where it lies in a global or behind an address it is neither read nor written over whole (`E0254`): copying it says neither how often nor how wide each place in it is accessed. The functions that move any value, such as `mem::swap` and `pointer::read`, copy it as ordinary memory.

**Its address.** `&place` is a `&volatile T`. It is passed where a `&volatile T` or a `volatile T*` is taken, and never as a `&T` or a `T*`, through which the place would be read and written as ordinary memory (`E0214`, `E0200`); `as` makes such a pointer where the program means it. The other way is free: a `&T` or a `T*` is given where a volatile one is wanted. Passing `place` itself to a `&T` parameter reads it and lends the value read. A `mut &T` parameter or receiver would write to that value and not to the place, so it is refused (`E0254`), and so are a slice of volatile elements, a `for` loop over them, and a pattern that reads a volatile field.

**What it is not.** A volatile access is not atomic, and orders nothing but the other volatile accesses: another thread, and ordinary memory a device reads by itself, need an atomic operation or a fence as well. While a program is interpreted, or run while compiling, nothing outside it changes its memory, so a volatile place is an ordinary one. A C header's `volatile` is not carried into the declarations made from it: declare the struct in Cryo, or cast the pointer.

---

## 15. Ownership, Copy, and Drop

Cryo implements a static ownership model that is enforced at compile time. It is built around `Copy`, `Drop`, and a flow-sensitive check of every function body that follows moves, initialisation and borrows. Using a value after it has been moved is a hard error (`E0452`, see [section 15.3](#153-move-checking)). Borrows are checked by the rules of [section 15.5](#155-memory-safety), which need no lifetime annotations. Raw pointers are not tracked: what is done through them is unsafe ([section 6.11](#611-unsafe-blocks)).

### 15.1 The `Copy` Trait

A type is `Copy` if it can be duplicated by a bitwise copy of its bytes. The compiler infers `Copy` for:

- All primitive types (integers, floats, `boolean`, `char`, `string` (the raw `u8*` view), pointers, references, function pointers).
- Struct, enum, and tuple aggregates **iff** every field is `Copy` **and** the type does not implement `Drop`.
- Generic parameters are conservatively non-`Copy` unless a bound in scope makes them `Copy`: `T: Copy`, or a bound naming a trait `Copy` is a supertrait of, written in the function's own `where` clause, in its owner's (`type struct Holder<T> where T: Copy`), or in its implementation's. A method's own `where T: Copy` on its owner's parameter makes `T` `Copy` in that method only. A type built of `Copy` parts that names such a parameter (`(T, T)`) is `Copy` there too.

`Copy` is a marker trait declared in `stdlib/core/marker.cryo`; you do not implement it explicitly. Implementing `Drop` automatically makes a type non-`Copy`.

### 15.2 The `Drop` Trait

A type implements `Drop` to attach a destructor:

```cryo
import std::core::intrinsics::{ free };

// The trait, as `std::core::drop` declares it:
//
//     type trait Drop {
//         drop(mut &this) -> void;
//     }

type struct Buffer { data: mut u8*; }

implement trait Drop for Buffer {
    drop(mut &this) -> void {
        free(this.data);
    }
}
```

Implementing `Drop` declares "I own resources that must be released." The compiler **automatically synthesises drop calls** for non-`Copy` `const`/`mut` bindings. A value is released at four points:

- **Scope exit**, in reverse declaration order, at every exit from the declaring scope (block end, early `return`, `break`, `continue`). Within one value the parts are released in order: a struct's fields as its type declares them, a fixed-size array's elements by index. A local declared without an initialiser and given its fields or elements one at a time is released in that same order, whatever order they were given in.
- **Assignment over a live value**: `x = new_value` releases whatever `x` held. Without this every reassignment of an owning type leaks the previous value, without bound in a loop.
- **A discarded result**: an expression statement whose value is owning - a call result nobody binds, such as the option `o.replace(v)` hands back - releases it at the end of the statement.
- **A borrowed temporary**: a call result or struct literal that is only borrowed - `f(&make())`, `make()` passed to a `&T` parameter, `make().len()` with a borrowing receiver, an f-string hole `f"{make()}"`, a `Copy` field read off it through any number of fields `make().inner.tag` - releases it at the end of the statement that made it, after every call that borrows it has returned. The condition of an `if`, `while`, `do`-`while` or `for` is a statement of its own for this rule: its temporaries are released before the branch, at every test of a loop. A condition that tests a pattern keeps them until the end of the branch it chooses, and releases them before an `else` ([section 7.8](#78-patterns-in-conditions)). So is each arm of a `match` or `static match`, as an expression as well as a statement: the temporaries an arm's value borrows are released when the arm ends, before the arm's own locals (a temporary may borrow one) and before the statement holding the `match` goes on, so in `take(match (k) { A => { peek(&make()) } ... })` the temporary is released before `take` runs. An `if` expression's branch is not a statement: its value's temporaries are released with the enclosing statement's, after `take(if (c) { peek(&make()) } else { 0 })` has called `take`. A `match` statement keeps its subject's temporaries until the whole `match` ends, a macro's code keeps those of the values it is given until it ends ([section 4.7](#47-macros)), and a `for (x in <expr>)` loop keeps its iterable's until the loop ends: the iterator may borrow one (`for (word in make().iterate_references())`), so they are released after the loop, on every way out of it - in an `async` function too, where a body that suspends runs the loop across several polls and the function's frame holds them until the loop ends. A `return`, `break` or `continue` that leaves a statement early releases the temporaries made so far, and one made on a path that was not taken (`ready && f(&make())`) is not released at all.

The last three are released at the statement that performs them, and every statement counts as one wherever it stands: a braceless loop body or `if` branch, and a `for` loop's update clause, release exactly as they would inside braces.

A statement's temporaries are released in reverse order of creation, and a discarded result counts as the last one created: it is released first, before any temporary it may borrow. `watch(&make());`, where `watch` returns a value holding the reference it was given, releases what `watch` returned while `make()`'s value is still alive, then `make()`'s value; `watch_two(&make(1), &make(2));` releases the result, then `make(2)`'s value, then `make(1)`'s. A temporary is created when its value is complete, after the temporaries its own members made: `peek(&(T { f: peek(&(T { f: 0 })) }))` releases the outer `T` first, then the inner one. The value an assignment displaces - what its destination held before the store - is older than every value its statement makes, so it is released last, after all of the statement's temporaries: `v = combine(&make(1), &make(2));` releases `make(2)`'s value, then `make(1)`'s, then the value `v` held. Such an assignment stores between the two: the right side is evaluated, the statement's temporaries are released, the new value is stored, and the displaced value is released last, so a temporary's release that reads the destination still finds the value it held before the statement. An assignment whose destination has nothing to release - its type has no destructor, as an `i64` has none - stores its value as soon as the right side is evaluated, before the statement's temporaries are released, so a temporary's release that reads that destination finds the new value: in `plain = plain_make(2, &(PlainWatcher { target: plain_pointer }));`, where `plain` is an `i64` holding 1, `plain_pointer` points at it and the watcher's release reads `*target`, the watcher reads 2.

A reference into a borrowed temporary does not outlive its statement: `const s: Str = make_string().as_str();` would leave `s` pointing at released storage, and is refused (`E0460`). Bind the value first (`const text: String = make_string();`) and borrow the binding. The compiler cannot see what a call's result points into, so it refuses a local declaration whose initializer borrows an owning temporary - a borrowing method's receiver, an argument passed by reference, the operand of `&`, or the value a field of one is read from - when the local's type has room for an address and owns nothing, and the borrow reaches it through results of such types (`make_words().get_reference(0).unwrap().as_str()`). An assignment to an existing local is a statement of its own whose temporaries are released when it ends, so it is refused the same way (`s = make_string().as_str();`), whether the local was declared with a value or without one. So is an assignment to a place that outlives the statement as a local does - a field (`holder.s = make_string().as_str();`), a field reached through a pointer, an array's element, or what a pointer points at (`*p = ...`). A result that owns something is a value of its own (`make_string().clone()`), and a scalar holds no address (`make_words().length()`), so neither is refused; a type that is still generic is not judged. A method that returns a view of something other than its receiver (a string literal, say) is refused all the same when called on a temporary: bind the temporary first. The borrow is found wherever the value holds it: in a field of a struct literal (`Holder { token: &make() }`), an element of a tuple or an array, a variant's payload (`Option::Some(&make())`), behind `?` or `??`, in the branch of an `if` or the arm of a `match`, and through a name a `match` binds out of a temporary subject. A block releases the temporaries of its own value when it ends, so one that gives a borrow of such a temporary is refused too: `match (k) { 1 => { make().name.as_str() } ... }`. A macro's code is such a block, for what it is given as well: `macro same(token: &Token) { token }` called as `same!(&make())` is refused. An array literal owns its elements, so `const numbers: &[i32] = &[7, 8, 9];` is refused as any other borrow of a temporary is: declare the array, and borrow that. A temporary whose type cannot lead to what the result points at is not counted: a `string` leads to characters alone, so one a call gives is never a borrow of a list of integers.

A temporary that owns nothing has nothing to release, and its storage lasts until the enclosing block ends: with `pair()` a function that returns an `Option<Pair>` of two integers, `const p: Pair* = &pair()?;` leaves `p` good for the rest of the block.

Auto-drop covers `const x: T = ...` and `mut x: T = ...` declarations, and members of such a local reached by field or constant-index access (`x.f`, `x[0]`). It does **not** yet cover pattern bindings (`match` arms).

#### What assignment releases

Assignment releases the destination **only where the compiler can establish that it holds a live value**. That means a place carved out of a local's own storage - the local itself, or a chain of field projections and constant indices over it - or a place reached through a reference: `*r = v`, `r.f = v`, **including `this.f = v` and `*this = v`** in a `&this` / `mut &this` method, and a chain of field projections and constant indices below the reference. A place reached through the reference a method call returns is one too: `xs[i] = v` on a collection is `*(xs.index_mutable(i)) = v`, and releases the element it replaces, as `*xs.slot(i) = v` and `xs[i].f = v` release what they replace. The call is made once, before the right-hand side runs. A reference always refers to a live value, so what it overwrites is released.

Where a place is reached through several dereferences, the **nearest** one decides: `this.buffer.f = v` with `buffer` a raw pointer field is a store through the pointer, and releases nothing, though `this` is a reference.

The destinations below do *not* release what they overwrite, because nothing visible in the frame distinguishes a live value from reserved, never-written memory:

| destination | why not |
| --- | --- |
| `*p = v` where `p` is a raw pointer | `p` may address storage that has been reserved but never written |
| `p[i] = v` where `p` is a pointer | the same - this is exactly how a collection fills fresh capacity |
| `p.f = v` where `p` is a raw pointer | the same: whatever `p` addresses may not have been initialised |
| `xs[i] = v` with a run-time `i`, `xs` a fixed-size array | no single member for the compiler to track |
| a module-level global | globals are never auto-dropped |

A local whose value the assignment's own right-hand side takes holds nothing to release: `t = takes_it(t)` releases nothing, and `t = if (c) { t } else { make() }` releases the old value exactly when `c` is false, the branch that left it in place.

What is released is what the destination holds once the right-hand side has run. A right-hand side may change the destination through a reference first - `v = D { f: set(&v) }`, where `set` assigns a member of what it is given - and the assignment then releases the value `set` left there, not the one `v` held before the statement began.

A store through a reference also releases nothing when the function moved a value out from behind the same binding earlier, or the store's own right-hand side does (`this.f = wrap(pointer::read(&this.f))`): the place still holds the bits of a value its new owner releases. A place reached through the reference a method call returns belongs to the binding the call's receiver is rooted at: after `pointer::read(&xs[i])`, no store into `xs` releases anything. `pointer::write(p, v)` is that store written out: it puts `v` in the storage `p` addresses and releases nothing the storage held, whatever `p` is - the take's counterpart, as in `mem::swap`'s `const temp: T = pointer::read(a); pointer::write(a, pointer::read(b)); pointer::write(b, temp);`.

A local or by-value parameter of an `async function` is a local for these rules even when it is carried in a field of the generated future: reassigning it releases the displaced value, and it is released at its scope's exits, exactly as in a function that never suspends (see [section 18.4](#184-how-an-async-function-is-compiled)).

At those destinations, release the old value yourself. `Array::set` is the canonical example: it drops the previous occupant before reusing the slot, precisely because `this.ptr[index] = value` does not. Through a reference, do not: releasing the old value by hand and then storing over it releases it twice. To take the value out of a place behind a reference, exchange it with `core::mem::swap`.

#### Members are tracked separately

A local filled member by member has no single moment at which the whole value becomes live, so each member is tracked on its own:

```cryo
import std::collections::string::{ String };

type struct Pair { a: String; b: String; }

function make() -> String { return String::from("a"); }

function main() -> i32 {
    mut p: Pair;          // nothing live yet
    p.a = make();         // p.a live; p.b still uninitialized
    return 0;             // scope exit releases p.a, and only p.a
}
```

Releasing `p` as a whole here would run `Drop` over `p.b`'s uninitialized stack memory - a `free` of whatever the stack happened to hold, not a leak.

**A user `drop` runs in addition to field drop-glue, not instead of it.** After a type's own `drop` body returns, its droppable fields are released for it, exactly as they would be for the same type with no `Drop` impl at all. A destructor therefore releases only what the *type itself* owns beyond its fields - a raw handle, an OS resource - and never has to release a field by hand:

```cryo
type struct Buffer { size: i64; }

implement trait Drop for struct Buffer {
    drop(mut &this) -> void { }
}

type struct Owner { inner: Buffer; }        // Buffer implements Drop

function shutdown() -> void { }

implement trait Drop for struct Owner {
    drop(mut &this) -> void {
        shutdown();                         // `inner` is released after this returns
    }
}
```

**Releasing a field by hand releases it twice**, which is why the next rule is a requirement rather than advice.

**A destructor cannot move a field of `this` out** (`E0453`). Handing a field to `mem::drop`, matching on it by value, or binding it to a local copies its owning handle into a second owner, and field glue releases the field again when `drop` returns. A destructor that must release a field before the rest of its body runs puts another value in its place with `mem::replace`, which gives back what was there, and drops that:

```cryo
import std::core::mem;

type struct Socket { handle: i32; }

implement trait Drop for struct Socket {
    drop(mut &this) -> void { }
}

type struct Session { socket: Option<Socket>; }

function log_closed() -> void { }

implement trait Drop for struct Session {
    drop(mut &this) -> void {
        mem::drop(this.socket);             // error[E0453]: released again after the body

        // The field now holds None, and what it held is released here, once.
        mem::drop(mem::replace(&this.socket, Option::None));
        log_closed();
    }
}
```

> **A value is released exactly once.** Whichever way a value leaves - the end
> of its scope, an assignment over it, a move into a call, a `match` that takes
> its payload, a partial move, a `break` or a `return` - the compiler runs its
> `drop` once, so a `drop` need not guard against running twice: the `Buffer`
> destructor at the start of [section 15.2](#152-the-drop-trait) frees its data
> with no check that it has not already done so.
>
> A destructor runs on every value it is given, though. In the swap above, the
> `None` swapped into the field is a value of its own, and the field glue
> releases it when the body returns; swap in a value whose release does
> nothing.

**Do not call `drop` by hand.** A call that names a `Drop` implementation's
`drop`, `x.drop()`, is refused (`E0453`): the compiler releases the value
itself, so a destructor called through a reference runs while the owner still
releases the value, and one called on a field runs while the owner releases
the field again. To release **early**, use `mem::drop(x)`, which takes the
value - so the move checker rejects any later use and the scope-exit drop is
suppressed.

**Only `implement trait Drop` defines a destructor.** A method merely named `drop` - declared in a struct body or an inherent `implement` block - is an ordinary method: it is not run at scope exit, it does not make the type satisfy `where T: Drop`, and calling it releases nothing else.

**Releasing a value behind a pointer.** Code that owns a `T` through a raw `T*` (a container's storage, a box) releases it with the `drop_in_place` intrinsic from `std::core::pointer`. After monomorphisation it runs that type's destructor and field drop-glue, or nothing for a `Copy` type, so `T` needs no bound. Calling `.drop()` on an unbounded `T` is refused, and the error says what to write:

```cryo
import std::core::pointer;

function release<T>(p: T*) -> void {
    pointer::drop_in_place::<T>(p);   // fine for every T
}

function release_wrong<T>(p: T*) -> void {
    (*p).drop();                  // error[E0358]: no method named `drop` found on type `T`
                                  // help: use `std::core::pointer::drop_in_place(p)`
}
```

### 15.3 Move Checking

Non-`Copy` bindings are tracked by a flow-sensitive analysis ([`passes/move_check.cryo`](../compiler/src/compiler/passes/move_check.cryo)). A *storage-duplicating* move transfers ownership; using the original afterward is a hard error (`E0452`). Move sites are:

- binding a non-`Copy` value to a new name (`const b: T = a;`),
- assigning a non-`Copy` value into a slot (`x = a;`),
- placing a non-`Copy` value into an aggregate literal,
- passing a non-`Copy` value to a function or method parameter that is **not** a reference type (`function f(t: T)` moves; `function f(t: &T)` borrows), and
- calling `binding.drop()` or any method whose receiver is taken by value (`this` or `mut this`).

A branching expression's value is the value of the branch that ran, so where an `if` expression, a `?:` or a `match` expression is itself at a move site, the value each branch yields is moved there: `const c: T = if (f) { a } else { make() };` moves `a` when `f` holds, and only then. A binding moved on some branches only, by yielding it or inside the branch (`if (f) { take(a) } else { 0 }`), is possibly moved after the expression, so a later use is refused (`E0452`) as after an `if` statement that moves it in one branch; at scope exit it is released on exactly the paths that kept it.

A `break` leaves its loop with whatever was moved on the path that reached it. A binding declared outside the loop and moved before a `break` (`while (more()) { if (done()) { take(a); break; } }`) is possibly moved after the loop, and at scope exit it is released only when the loop ended some other way. A binding moved before a loop and assigned a new value only in its body is the other way round: it holds a value after the loop on the paths that ran the body and none on the path that ran it zero times. Its release at scope exit runs only where it holds one, and each value the body displaces is released when the next is stored; using it after a `while` or `for` is a use after a move (`E0452`), since such a loop may be left before its body runs, with the moves it began with. After a loop a binding is moved if it is moved on any path that leaves the loop: a `do-while` runs its body at least once and is left by its condition, and a `loop` is left by a `break` alone, so a binding either one assigns on every path to its exits holds a value after it and may be used there.

**A global is not moved out.** A global that owns something, `const` or `mut`, holds it for as long as the program runs, so nothing takes it, a field or an element of it, or what a `match` on it by value would bind (`E0453`): what took it would release it, and the global would be used afterwards. Borrow it, `f(&NAMES)` and `for (name in NAMES.iterate_references())`, or take a copy, `NAMES.clone()`. What a `mut` global holds is taken by leaving another value in its place, `mem::swap(&mine, &current)`, or `None` in an `Option`, `waiting.take()`.

References (`&T` / `mut &T`) and raw pointers borrow; passing `&x` keeps `x` usable. Reassigning a binding re-initialises it, so `consume(x); x = make();` is legal and `x` is live again after the assignment. A moved-from binding holds nothing, so that second assignment releases nothing - the callee owns what it took (see [section 15.2](#152-the-drop-trait) for what assignment does release).

A generic body is checked once, over its own type parameters, and not again for each instance: a value of a parameter that no bound in scope makes `Copy` ([section 15.1](#151-the-copy-trait)) is moved where it is used, whatever the calls instantiate the body at. So `function twice<T>(p: T) -> (T, T) { return (p, p); }` is refused (`E0452`) even when every call passes an integer, and is accepted written `where T: Copy`; a field read by value through `&this` in a method of `Holder<T>` (`return this.value;`) is refused the same way (`E0453`) unless `T` is bounded `Copy`. This holds for a function nothing calls, for a trait's default method, and for an `async` function or method, whose body is checked under its own bounds and its owner's.

```cryo
import std::collections::array::{ Array };

type struct Buffer { bytes: Array<u8>; }

function make_buffer(size: i64) -> Buffer { return Buffer { bytes: Array::with_capacity(size) }; }

function consume(buffer: Buffer) -> void { }

function main() -> i32 {
    const a: Buffer = make_buffer(1024);
    const b: Buffer = a;   // moves a -> b
    consume(a);            // error[E0452]: use of moved value `a`
    return 0;
}
```

Two move/ownership hazards that are unambiguous memory errors, called out as their own hard-error classes for clearer diagnostics, are:

- **Loop-carried move** (`E0452`) - a value moved inside a loop and re-read on the next iteration would be freed twice.  A loop's condition, and a `for`'s update, run again at every back edge, so a value or field moved in them is refused, even when the body assigns it a new one, unless the body always leaves the loop with `break` or `return`.  A binding the condition or update declares itself - the residual a `?` in `while (f()?)` binds, a `match` arm's payload inside the condition - is made afresh at every test, so moving it is not carried; a binding an enclosing loop's body declares is the same binding at every test of an inner loop, and moving it there is refused.  An assignment moves its value as an initializer does, whatever it writes: `slot = value;`, `p.field = value;` and `values[i] = value;` in a loop body move `value` again on every pass, unless the body gives `value` a new one before the next.
- **Returning the address of a local** (`E0455`) - `return &local;` hands back a pointer into the stack frame that is freed when the function returns. The same holds for every value the function owns: a by-value parameter and a by-value receiver (`this`, `mut this`) are released when it returns too, so `return &param;` is refused for a by-value parameter and `return &this.name;` for a by-value receiver, and so is a reference to one of them carried out through a reference local (`const r: &i64 = &x; return r;`), on any path that reaches the `return` - a local assigned one in a branch or a loop counts - or through a field or element of one. A value that nothing names is the function's too, so `return &make();` and `return &make().name;` are refused. A block releases its own locals when it ends, so one that gives a borrow of such a local is refused where it is written: `const x: &Token = { const t = make(); &t };`. That borrow is found in a field, an element or a payload of what the block gives, in a branch or an arm, and through a reference that is given no other value; a macro's code is such a block. A reference parameter, a `&this` or `mut &this` receiver and what they reach are the caller's, and are returned freely; so is a `match` binding over a subject reached through one, and a reference a call returns (whose arguments [section 15.5](#155-memory-safety)'s loans govern). A reference kept in a struct or a global is a view's question ([section 15.5](#155-memory-safety), rule 3), not yet enforced.
- **A field moved out on some paths only** (`E0453`) - a field moved out of a local runs its owner's release without that field at scope exit, which is sound only when the move certainly happened.  So a field may be moved out of a local of a struct with no destructor at the nesting level the local is declared at, and is refused inside an `if`, `match` or loop body, on the right of `&&` or `||`, and in an arm of `?:` or of an `if` expression entered after the local's declaration - each runs on some paths only.  A local declared inside a loop body, a branch or an arm is created and released within that one pass, so a field moved out of it at its own level is moved on every path to its release:

```cryo
import std::collections::array::{ Array };
import std::collections::hashmap::{ HashMap };
import std::collections::string::{ String };
import std::core::pair::{ Pair };

function index(source: Array<Pair<String, i64>>, out: mut &HashMap<String, i64>) -> void {
    for (pair in source) {
        const entry: Pair<String, i64> = pair;
        out.insert(entry.first, entry.second);   // both fields moved; `entry` releases nothing
    }
}
```

A `return`, `break` or `continue` before the move releases the whole local, and one after it releases what is left.  The loop's own binding (`pair`) is a pattern binding, which is never taken apart.  The refusal names the local and the field ("cannot move field 'a' out of `h` on only some paths"); a field moved out of a value whose type implements `Drop` is refused as owning a destructor, and one out of any other value the partial move does not track (a tuple, a pattern binding, a field of a field) as a value that drops it at scope exit.
- **A `match` subject used after its payload was given away** (`E0452`) - a payload binding lies in the subject, so an arm that gives one away moves the subject there ([section 7.2](#72-enum-destructuring)): passing the subject on, returning it or matching it again afterwards would release that payload a second time.  An arm with alternatives that gives a value away while a `_` in one of them stands for an element that needs releasing is refused (`E0463`): where the arm ends, which alternative matched is not known, so neither is what is left to release.
- **A payload given away out of a value with a destructor** (`E0453`) - giving away a name a `match` pattern bound takes the subject apart, and a value whose type implements `Drop` is never taken apart: its `drop` runs over the whole value.  The rule holds for every value the pattern reaches on its way to the name, so `Plain::Holds(Guarded::Both(_, second))` refuses giving `second` away when `Guarded` implements `Drop`.  Reading the payload, copying a `Copy` one and matching on a borrow are accepted; where the payload's type implements `Clone`, the refusal suggests moving `.clone()` instead.
- **A payload given away through a borrow** (`E0453`) - a name that a `match` on a pointer or a reference bound (`match (&value)`, `match (this)`), or that a pattern bound behind a reference inside the value matched, names a payload its owner still releases.  Clone it, or match on the value itself.
- **A reference to a value with a field moved out** (`E0452`) - a reference names the whole value, and a store through it releases what it displaces, so `&p`, `p` passed where a reference is taken, and a method called on `p` are refused once a field has been moved out of `p`, until that field is given a new value.  The fields that remain may still be read and borrowed (`&p.b`).
- **A field moved out of a value no binding owns** (`E0453` with a destructor) - `const n: String = make().name;` moves `name` out of the call's result, and the result's other fields are released, each once, when the statement ends; the same holds through fields of fields (`make().inner.name`) and for a tuple's element (`pair().1`).  Read only as a borrow (`make().name.length()`, `&make().name`), the field is released with the rest of the value then.  A value with a destructor is never taken apart: when the value, or any value the field is read out of, has a type that implements `Drop`, moving the field out is refused ("cannot move field `inner` out of a value that owns a destructor"), and borrowing it is allowed - the destructor runs over the whole value when the statement ends.
- **An owning array read by value through a pointer or reference** (`E0453`) - `const xs: [T] = p.items;` or `xs = p.items;`, with `p` a pointer or reference, copies the array's handle while the struct `p` names still owns the same buffer, so the buffer is released twice.  `[T]` and `[T; N]` alike; borrow the field (`&p.items`) or clone it.  A take that is sound - the old value is meant to leave - swaps it out with `mem::swap`.
- **A by-value method called through a pointer or reference** (`E0453`) - `p.unwrap()` or `p.into_id()`, where the method takes `this` by value and `p` is a pointer or reference to a value that owns a destructor, moves the value out of storage that still releases it, exactly as the written `(*p).unwrap()` does.  A value without a destructor is copied and is accepted.  Call a method that borrows its receiver, clone the value first, or empty the storage with a method that leaves a value behind (`Option::take`).
- **A payload given away out of a field matched by a `match` used as a value** (`E0453`) - `const s: Section = match (manifest.lib) { Option::Some(found) => { found } ... };`, with `manifest` an owned local, binds `found` in the field itself, which `manifest` still releases when it goes out of scope.  Move the field into a local first (`const lib = manifest.lib;`) and match on that, or match on a borrow and clone what is kept.  A `match` statement on the same field moves the field out of `manifest` whole and is accepted, as is a `match` used as a value whose arms only read the payload.
- **A field matched by value through a pointer or reference** (`E0453`) - `match (p.slot)`, with `p` a pointer or reference (including `this` in a `&this` or `mut &this` method) and the field's type owning a destructor, gives the match's subject its own copy of the field's owning handle, released when the match ends whether or not an arm binds the payload, while the storage `p` names still holds the field.  Match on a borrow instead - `match (&p.slot)` - and the arms read the payload without owning it.  A take swaps a replacement in with `mem::swap` first.
- **A field read by value through a pointer or reference** (`E0453`) - the same holds wherever such a field is read into a second owner: `const x: T = p.slot;`, `x = p.slot;`, `return this.slot;` from a `&this` or `mut &this` method, `take(p.slot)` for a by-value parameter, and `Other { slot: p.slot }`.  Each copies the field's owning handle while the storage `p` names still releases it.  Borrow the field (`&p.slot`), swap it out with `mem::swap`, or read it from a receiver the method owns: `outcome(mut this) -> T { return this.slot; }` consumes the value it is called on, so the field has one owner.  A take whose storage is then overwritten or freed without being released is written `pointer::read(&p.slot)`, an unsafe operation; `unsafe` does not make the plain read legal.  A closure reading what it captured is not such a read: its captures are fields of the closure itself.
- **A capture moved out of a closure's body** (`E0453`) - the closure keeps what it captures for every call, and releases it once with itself (a `move` closure) or leaves it to the value's owner (any other closure), so a captured value, or a field of one, given away by the body would be released again.  Clone it (`take(name.clone())`); `unsafe` does not change this.
- **A borrowed variable moved while a closure borrows it** (`E0457`) - a closure written without `move` holds a reference to each captured value that is not `Copy`, so the variable may not be moved until the end of the statement that made the closure, nor while a binding in scope holds the closure; nor may the closure, or a value holding it, be returned from the function that made it.  Write `move` before the closure to give it the value instead.
- **A whole value read by value through a reference** (`E0453`) - `return this;` in a `&this` or `mut &this` method, with the type owning a destructor, reads the receiver by its implicit dereference and hands the caller a second owner of the storage the receiver names, so it is released twice.  Clone it, or take the receiver by value (`this` or `mut this`) when the method is meant to consume what it is called on; a by-value receiver is not a reference, and its `return this;` is an ordinary move.  As for a field, the take is `pointer::read(&this)`, and `unsafe` does not make the plain read legal.
- **An element or a tuple position read by value** (`E0453`) - `const x: T = values[i];`, `x = values[i];`, `return pair[0];`, with an element type owning a destructor, copy the element's owning handle while the array or tuple still releases it, so it is released twice.  This holds out of an owned array and through a reference alike (`values: &[T; N]`, `items: &[T]`, `pair: &(T, U)`); only indexing a raw pointer (`ptr[i]`, `ptr: T*`) reads storage the program manages itself.  Borrow the element (`&values[i]`) or clone it.

Whether a reference outlives what it names, and what may be done to a place while it is borrowed, is the subject of [section 15.5](#155-memory-safety). E0457 above is the part of it already enforced: a closure's borrow of what it captures.

---

### 15.4 The `Send` and `Sync` Traits

`Send` means a value may be moved to another thread; `Sync` means it may be
shared between threads by reference. Like `Copy`, they are **decided by the
compiler, never declared** - `implement trait Send for T { ... }` is not how a
type becomes `Send`, and writing one has no effect. The declarations in
`stdlib/core/marker.cryo` are empty marker traits that exist so bounds can
name them.

The rule is structural, and identical for both traits today (they are separate
predicates so a type that is one and not the other can be told apart without
an API change):

- Primitives, function pointers, and **raw pointers** are `Send` and `Sync`.
- A reference `&T` (or `mut &T`) shares `T` with whoever holds it, so it is
  `Send` and `Sync` exactly when `T` is `Sync`.
- Arrays, optionals, and tuples are `Send`/`Sync` if every component is.
- Structs and enums are `Send`/`Sync` if every field - or every
  variant payload - is, **and** the type is not on the deny-list below.
- Generic parameters and unresolved positions are conservatively **not**
  `Send`/`Sync`; say `where T: Send` when a generic needs it.

A small deny-list overrides the structural answer for types that are
genuinely thread-unsafe despite being built from `Send` parts. It is matched
on the fully-qualified name, so a type of your own merely *named* `Rc` is not
caught by it:

| Type                                  | Why                                                    |
| ------------------------------------- | ------------------------------------------------------ |
| `std::alloc::rc::Rc`                  | non-atomic refcount; use `Arc` across threads          |
| `std::sync::mutex::MutexGuard`        | POSIX mutexes must be released by the acquiring thread |
| `std::sync::read_write_lock::ReadWriteLockReadGuard`  | as above                                               |
| `std::sync::read_write_lock::ReadWriteLockWriteGuard` | as above                                               |
| `std::thread::Scope`                  | records its threads without a lock; see [scoped threads](#scoped-threads) |

A value holding a closure that borrows from the frame it was made in (one
written without `move` that captures a value that is not `Copy`) is neither
`Send` nor `Sync`, whatever it borrows: another thread may outlive that frame.
The one exception is the scope's own `spawn`, below.

#### Scoped threads

`thread::scope(body)` calls `body` with a scope handle and joins every thread
spawned through the handle before it returns `body`'s result. Because those
threads cannot outlive the call, `Scope::spawn` accepts a closure written
without `move`: its `F: () -> T + Send` bound is met by a borrowing
closure whose parts are `Send` - each borrowed value `Sync`. Scoped threads may
therefore read the caller's locals, and update shared state through a
`Mutex` or an atomic, whose operations all take `&this`:

```cryo
import std::collections::string::{ String };
import std::sync::atomic::{ Atomic, MemoryOrder };
import std::sync::mutex::{ Mutex };
import std::thread;

function main() -> i32 {
    const words: [String] = [String::from("a"), String::from("bc")];
    const total: Mutex<i64> = Mutex::<i64>::new(0);
    thread::scope((s: mut &thread::Scope) -> void {
        s.spawn(() -> void { mut g = total.lock(); *g.as_mutable_pointer() += words[0].length() as i64; });
        s.spawn(() -> void { mut g = total.lock(); *g.as_mutable_pointer() += words[1].length() as i64; });
    });
    // both threads are joined; `total` holds 3

    const hits: Atomic<u64> = Atomic::<u64>::new(0);
    thread::scope((s: mut &thread::Scope) -> void {
        for (_ in 0..4) {
            s.spawn(() -> void { hits.fetch_add(1, MemoryOrder::Relaxed); });
        }
    });
    // `hits` holds 4: each thread borrowed the one cell
    return 0;
}
```

`Scope::spawn` returns a `ScopedJoinHandle<T>` for the body's result, and
`join` on it returns `Result<T, PanicInfo>`, as a `JoinHandle`'s does. A handle
that is dropped without `join` leaves its thread to the scope, which joins it
and releases the result. The handle may be returned out of the scope's body:
the thread was joined when the scope ended, and the handle still holds what it
returned.

```cryo
import std::thread;

function main() -> i32 {
    const values: [i64] = [1, 2, 3, 4];
    const total: i64 = thread::scope((s: mut &thread::Scope) -> i64 {
        const left = s.spawn(() -> i64 { return values[0] + values[1]; });
        const right = s.spawn(() -> i64 { return values[2] + values[3]; });
        return left.join().unwrap() + right.join().unwrap();
    });
    // `total` holds 10
    return (total - 10) as i32;
}
```

The guarantee holds only while the handle stays inside the scope's body. The
handle is `&Scope` or `mut &Scope`; `Scope` is on the deny-list, so `&Scope`
is not `Send`, and a closure that uses the handle cannot be given to
`Scope::spawn` or `thread::spawn` - a scoped thread cannot spawn through it.
Every other place a borrowing closure is refused (section 2.5) applies to a
closure that uses the handle, and the handle itself may only be a local or a
parameter of type `&Scope` / `mut &Scope`: a field, variant payload, tuple,
global or other value holding it is refused, as is returning it and capturing
it in a `move` closure (**E0455**). `Scope` has no public constructor; the
handle comes only from `thread::scope`.

#### A value set once, permits, and values of each thread's own

A `OnceValue<T>` is empty until its value is set, and then never changes, so
threads read it without a lock. `get_or_set` gives the value, and the first one
to ask makes it: however many ask at once, one of them runs the function and
the others wait for it. `set` sets it by hand and gives the value back as the
`Err` where there is one already, and `get` never waits. In a global, `#` makes
an empty one while the program is compiled:

```cryo
import std::fmt::{ println };
import std::sync::once_value::{ OnceValue };

const GREETING: OnceValue<String> = #OnceValue::<String>::new();

function greeting() -> &String {
    return GREETING.get_or_set(() -> String { return String::from("hello"); });
}

function main() -> i32 {
    println(f"{greeting()}");       // makes the value
    println(f"{greeting()}");       // reads it
    return 0;
}
```

A function that panics leaves the value unset, and the next one to ask makes
it. One that asks for the value it is making panics, as it would wait for
itself.

A `Semaphore` has a number of permits. `acquire` takes one, waiting while there
is none, `try_acquire` answers `None` instead of waiting, and a permit is given
back when it is dropped: so no more threads than that are past the `acquire` at
once. A `ThreadLocal<T>` has a value for each thread, made by its function when
that thread first asks, and released when the thread ends. The value of the
thread that ends the program is not released, as a global's is not.

```cryo
import std::sync::semaphore::{ Semaphore, SemaphorePermit };
import std::thread::local::{ ThreadLocal };

const DOWNLOADS: Semaphore        = Semaphore::new(4);
const COUNT:     ThreadLocal<i64> = ThreadLocal::new(() -> i64 { return 0; });

/// Fetches one more, and answers how many this thread has.
function download() -> i64 {
    const _permit: SemaphorePermit = DOWNLOADS.acquire();     // at most four at once
    // ...
    *COUNT.get() += 1;
    return *COUNT.get();
}

function main() -> i32 { return (download() - 1) as i32; }
```

#### `Send` is advisory at the edges

Bounds are genuinely enforced: `Send`/`Sync` are checked at every explicit
`where T: Send` / `where T: Sync`, and the thread entry points carry them. A
thread's body is a callable taking no arguments - a `move` closure, a
non-capturing lambda or a named function - and `thread::spawn`, `try_spawn`,
`spawn_with_attributes` and `Builder`'s `spawn` / `try_spawn` take it as
`F: () -> T + Send` with `T: Send`; `Scope::spawn` takes `F: () -> T + Send` with `T: Send` too,
and a task spawned on an `Executor` is a `Send` future with a `Send` output.
A closure is `Send` when everything it owns is, so moving an `Rc<T>` or a lock
guard into another thread is a compile error, and so is giving `thread::spawn`
a closure written without `move`, which borrows from the spawning function;
the error's fix writes `move`:

```cryo
import std::thread;

function main() -> i32 {
    const n: i32 = 21;
    const h: thread::JoinHandle<i32> = thread::spawn(move () -> i32 { return n * 2; });
    const r: i32 = h.join().unwrap();   // 42
    return r - 42;
}
```

`join` returns `Result<T, PanicInfo>`. Under the unwinding strategy a panic in
a thread's body ends that thread, not the process: the thread catches it,
writes the panic report, and `join` returns `Err` with the panic's message and
place (the message is the joining thread's copy, valid until it joins another
panicked thread). `thread::scope` joins every scoped thread and then panics,
`thread::scope: a scoped thread panicked`, if any of them did and no
`ScopedJoinHandle::join` returned that panic. Under
`--panic=abort` a panic on any thread ends the process.

What the rule does **not** do is make `Send` a safety guarantee:

- **Raw pointers are `Send + Sync` today.** The rule is that they are
  neither: the compiler cannot see who else writes what a `T*` points at, so a
  pointer handed to another thread is a data race waiting for its other end. A
  type built on raw pointers that shares them soundly - `Box`, `Arc`, `Array`,
  `String`, `channel::Sender` - says so by implementing the marker traits, an
  unsafe declaration ([section 6.11](#611-unsafe-blocks)) with an empty body:
  `unsafe implement<T> trait Send for struct Array<T> where T: Send { }`. The
  type's own `unsafe` code is what keeps the promise, and the bound limits it to
  the instances whose parts keep it too. Written without `unsafe`, an
  implementation of `Send` or `Sync` is refused. The structural rule then
  answers for every other type, and a type built on raw pointers that implements
  neither trait - `Rc`, the lock guards - is neither. *Not yet enforced (today a
  written implementation has no effect, as above); see the rollout in
  [section 15.5](#155-memory-safety).*
- **The deny-list is a fixed list, not a derivation.** A new thread-unsafe
  type is `Send` until someone adds it.
- **Lock constructors do not yet carry `T: Send` bounds**, so a
  `Mutex<Rc<_>>` is still constructible. That is the known remaining edge.

Treat a `Send` bound as "the compiler checked the parts it can see", not as
proof that a value is safe to move across a thread. Where a type wraps a raw
pointer whose target is not thread-safe, the obligation is the author's.

### 15.5 Memory safety

**The guarantee.** A program in which no `unsafe` block, `unsafe function` or
`unsafe implement` is written - its own code; the standard library's
`unsafe` code is the library's promise - does not read or write memory that is
released, was never written, or lies outside the value it was reached from; does not
release a value twice; and does not let two threads write, or one write and another
read, the same memory without synchronisation. Every rule that buys this is checked
at compile time, except four that are checked when the program runs and panic: an
index out of bounds, a division by zero or `MIN / -1`, a shift by the width or more,
and a collection changed while an iterator over it is in use. None needs a lifetime
or any other annotation.

The rules, each with where it is stated:

1. **Ownership.** Every value has one owner; a move transfers it; use after a move,
   and a value released twice, are refused ([section 15.3](#153-move-checking)).
2. **Initialisation.** Every local holds a value on every path before it is read
   (`E0219`, [section 3](#3-variables-and-constants)).
3. **Views.** A reference, and any type holding one, is a view, kept only by a local,
   a parameter, a return value or another view ([section 2.3](#23-references)). A view
   in a field of a type that is not one, a global, a `Box`, `Rc` or `Arc`, a `move`
   closure or a thread's body is refused (`E0461`). Being a view is the marker trait
   `View` (`std::core::marker`), decided from a type's parts as `Copy` is: a
   reference, a borrowing closure and an aggregate with a view among its parts are
   views. A type built on raw pointers whose values point into storage they do not
   own is a view by an empty implementation, `implement trait View for struct Str { }`,
   which needs no `unsafe`, since it only narrows where the type's values may be kept.
   No declaration makes a type with a view among its parts anything else.
4. **Returns borrow their arguments.** A view a function returns borrows from every
   reference argument and from a borrowed `this`. One rooted in the function's own
   locals, by-value parameters or by-value receiver is refused (`E0455`).
5. **Loans.** Taking a reference to a place - `&x`, `&x.f`, `&xs[i]`, a `&this` or
   `mut &this` call whose result is a view - makes a *loan* on that place, which lasts
   while the reference, or any view made from it, is still used later in the function.
   A place is a local and a path of fields and constant indices below it: `x.a` and
   `x.b` are different places, `x` contains both, and `xs[i]` with a run-time `i` is a
   loan on the whole of `xs`. While a loan on a place is live, the place, and anything
   containing it, is not moved, released (by `mem::drop`, by its scope ending, or as a
   temporary at its statement's end), or assigned (`E0450`):

   ```cryo
   import std::collections::string::{ String };
   import std::core::mem;
   import std::fmt;

   function release_while_borrowed(name: String) -> void {
       const r: &String = &name;
       mem::drop(name);            // E0450 once loans are checked: `name` is released while a borrow of it is used
       fmt::println(r.as_str());   // the borrow is used here
   }
   ```

   1.0 does not check loans yet (see the rollout table below), so this function is
   still accepted, and calling it reads released memory.

   This includes a `match` subject while a binding the match made into it is used:
   `o = Option::None;` in an arm that later reads the payload it bound is refused.
6. **Shared or writable, never both.** A loan for writing - a `mut &x`, a `mut &this`
   call, an assignment to a place - excludes every other loan of the same place while
   either is live, and a loan for reading excludes writing (`E0451`). This is what makes
   a reference into a collection safe: `push` takes the collection for writing, so it
   is refused while a reference to an element, a slice of it or an iterator over it
   is still used. The arguments of a call are evaluated before the call takes its
   receiver for writing, so `xs.push(xs.length())` is allowed. At one call, a writable
   reference argument does not overlap any other reference argument.
7. **Unsafe operations** are allowed only inside `unsafe`, and `unsafe` relaxes no
   other rule ([section 6.11](#611-unsafe-blocks)).
8. **Threads.** A value reaches another thread only if it is `Send`, and is shared
   with one only if it is `Sync`; a raw pointer is neither, and a type holding one is
   either only by an `unsafe implement` of the trait
   ([section 15.4](#154-the-send-and-sync-traits)).
9. **Run-time checks.** Indexing, division, shifts, and iteration over the standard
   collections are checked as described above; a collection counts its changes, and
   an iterator or element reference that finds the count moved panics with
   `Array modified while it is being iterated` (and the same for the other
   collections).

**What the rules give up.** A view cannot be kept in a long-lived owning structure: a
structure that needs to remember a place keeps an index, a key or an `Rc` instead, or
is itself a view held as a local. A function returning a view keeps every reference
argument borrowed, even one the result does not point into; bind what it returns
before borrowing those arguments for writing. Types that refer to themselves are
built with raw pointers inside `unsafe`.

**The rollout.** These rules arrive in phases, and each new refusal arrives first as a
warning, so that existing code can move to them, and becomes an error at 2.0
([section 25.1](#251-the-language)):

| phase | rules | today |
|---|---|---|
| 1 | initialisation of every local (rule 2: `E0219`); a reference carried out of its function through a local, a by-value parameter or a by-value receiver (rule 4, `E0455`); generic bodies checked once against their own type parameters; the shift check; `unsafe` no longer accepting the reads of [section 15.3](#153-move-checking) that release a value twice | initialisation enforced, for a local of every type; a reference carried out of its function enforced; `unsafe` accepting none of those reads enforced, a take written `pointer::read`; generic bodies checked once enforced; the shift check enforced (`E0464` for a constant amount) |
| 2 | unsafe operations (rule 7): warning `W0025`, then `E0462` | not yet |
| 3 | views (rule 3): warning `W0020`, then `E0461` | not yet |
| 4 | loans and shared-or-writable (rules 5 and 6): warnings `W0021` and `W0022`, then `E0450` and `E0451` | not yet |
| 5 | threads (rule 8) | not yet |
| 6 | the collections' change counters (rule 9) | not yet |

Until a phase's rules are enforced, the operations they refuse compile; the guarantee
above holds in full once phase 4 has.

**What is checked today.** Versions 1.0 and 1.1 enforce phase 1 and nothing after
it. A program they accept:

- moves a value out of a binding, a field or a match subject only where the
  binding is not used again, and releases every value once
  ([section 15.3](#153-move-checking)): a read through a pointer or reference that
  would make a second owner is refused (`E0453`) inside `unsafe` as outside it, and a
  take is written `std::core::pointer::read`;
- reads no local before it holds a value on every path, of any type (`E0219`);
- returns no reference rooted in its own locals, by-value parameters or by-value
  receiver (`E0455`);
- checks each generic body once, against its own type parameters and their bounds,
  rather than only the instances a program happens to use;
- passes no pointer or reference where its target's type is declared, and no value
  where a pointer to it is (`E0214`);
- panics, in every profile, on an index out of bounds, a division or remainder by
  zero, a signed `MIN / -1` or `MIN % -1`, and a shift by a negative amount or by the
  width or more; a constant shift amount out of range is refused (`E0464`).

It does not yet check phases 2 to 6: an operation that needs `unsafe` compiles
outside it, a reference may be stored where it outlives its owner, a place may be
changed or released while a reference to it is used, a raw pointer may cross to
another thread, and a collection may be changed while it is iterated. Those are the
programs whose safety is left to their author. Phases 2 to 4 arrive in 1.x
releases as warnings, and become errors at 2.0.

## 16. Directives and Attributes

Directives are compile-time annotations attached to declarations using `![...]` syntax. Those of the compiler, described first, say how it treats the declaration. A program may declare attributes of its own ([section 16.4](#164-attributes-a-program-declares)), which hold values for code that asks, add code beside the declaration, or change it.

```cryo
![inline]
function hot_path(x: int) -> int {
    return x * 2;
}

![repr(packed)]
type struct PackedHeader {
    magic:   u32;
    version: u8;
    flags:   u8;
}

![align(16)]
type struct AlignedData {
    data: f64;
}
```

A declaration's directives come before everything else written on it, its visibility keyword included, wherever it is declared: at the top level, in a struct or union body, in an `implement` block and in an `extern` block.

```cryo
type struct Gauge {
    private level: i64;

    ![inline]
    public reading(&this) -> i64 { return this.level; }
}
```

### 16.1 Recognised Attributes

| Directive                                                 | Target                             | Description                                                                                                                                                                                                                                                                                                                                                                                                                     |
| --------------------------------------------------------- | ---------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `![inline]`                                               | function, method                   | Every call is inlined, at every optimization level and across modules: a module calling the function compiles its own copy of the body, which is discarded once inlined, and the defining module keeps the one definition. A generic function's instances are inlined the same way.                                                                                                                                            |
| `![noinline]`                                             | function, method                   | The function is never inlined.                                                                                                                                                                                                                                                                                                                                                                                                  |
| `![caller_location]`                                      | function, method, trait method with a default body | `location()` in the body is the place of the call ([section 4.5](#45-intrinsic-functions)). The function cannot be taken as a value, and cannot be variadic. On a trait method it marks the default body, which every implementation taking the default takes with it.                                                                                                                                                                                                                                                                                 |
| `![deprecated]` / `![deprecated("msg")]`                  | any decl, field, enum variant, trait method | Whatever names it is warned of (`W0028`), with the message where there is one: `![deprecated("use `load`")]`. See [section 16.9](#169-warnings-and-their-levels). |
| `![symbol("name")]`                                       | extern fn / method / fn definition | Override the linker symbol: Cryo callers use the declared name while the symbol emitted / resolved at link time is `name`. On an extern decl or body-less method it renames the *imported* symbol; on a function *definition* it renames the *emitted* symbol. Used by the C++ binding generator to pin a decl to its Itanium-mangled symbol.                                                                                   |
| `![no_mangle]`                                            | function / method                  | Emit the definition under its bare declared identifier instead of the mangled `C$…` symbol, so it can be linked from C (or serve as a runtime lang-item) without a wrapper; Cryo code in any module calls it by that symbol. The preferred unmangling directive; `![symbol("name")]` is for the *rename* case.                                                                                                                                                                   |
| `![weak]`                                                 | function / method                  | A definition of the same link name in another module replaces this one: its body is left out of the program, and every call runs the other. Alone, it is emitted with weak linkage (and an any-selection COMDAT), so on Linux a C object's definition overrides it too; on Windows the two collide at the link. For user-overridable runtime symbols (allocator, panic hook).                                                                                                                                                                                                                                               |
| `![section("name")]`                                      | function / method                  | Place the emitted symbol in object-file section `name`.                                                                                                                                                                                                                                                                                                                                                                         |
| `![naked]`                                                | function                           | Emit no prologue/epilogue (sets LLVM's `naked` attribute); the body must be a single `asm { … }` block that provides its own `ret`/`jmp`/exit. For a freestanding `_start` and other raw entry points. A non-`asm` body is an error (`E0151`).                                                                                                                                                                                  |
| `![constructor]` / `![destructor]`                        | function                           | Have the function called before `main` / when the program ends. See [section 16.1.2](#1612-before-and-after-main). |
| `![allow(W0001)]` / `![warn(W0001)]` / `![deny(W0001)]`   | any decl, file, block              | Say how the warnings named are reported of what is in it: not at all, as warnings, or as errors. Each takes at most one `reason = "..."`, a non-empty string. See [section 16.9](#169-warnings-and-their-levels). |
| `![implicit]`                                             | function / method                  | Two roles. On a **generic** function or method it lets a call omit the generic type arguments: the compiler recovers them by unifying the declared return type against the call's *expected* type (the type of the `const x: T = ...` it initialises). Every type parameter must appear in the return type. A call with no expected type reports `E0307`; write the arguments explicitly (`f::<T>(...)`) there. Used by `VariadicArguments::next` so `const n: i64 = va.next()` reads cleanly. On a **non-generic** function or static method of one parameter it makes the function a *converter*: a value of the parameter's type is converted to the return type where that type is declared. See [section 16.1.1](#1611-implicit-converters). |
| `![config(<atom>)]` / `![target(<atom>)]` / `![<atom>]`   | any decl, `static_assert`, block, asm block | Platform / build-flavor gate. `<atom>` is a system, `windows`, `linux`, `macos` or `unix` (the last two), `musl` for Linux with musl as its C library, `custom` for one that a target file brings, a part of the system, `platform(files)` ([section 23.9](#239-target-files)), a processor, `x86_64` or `aarch64`, or `not(<atom>)`. The bare-atom form (`![windows]`) is sugar for `![config(windows)]`. The decl, `static_assert`, block or `asm` block is stripped from the AST when the gate doesn't match; an `import`, `export` or `module` line names no module then ([section 13.2](#132-module-aggregators)). A field or a variant takes none (`E0151`).                                                                                                                            |
| `![repr(C)]` / `![repr(packed)]` / `![repr(transparent)]` | struct / union / enum              | Memory layout control. See [section 16.3](#163-memory-layout).                                                                                                                                                                                                                                                                                                                                                                  |
| `![repr(u8)]`, any integer type                           | enum                               | The integer type the enum's numbers are stored in, as `: u8` after its name says it. See [section 16.3.6](#1636-enums). |
| `![align(N)]`                                             | struct / union / enum / variable   | Minimum alignment in bytes; N must be a power of two. See [section 16.3](#163-memory-layout).                                                                                                                                                                                                                                                                                                                                   |
| `![arch(<arch>, <dialect>)]`                              | asm block                          | Required directly above an `asm { ... }` block (see [section 6.12](#612-inline-assembly)). Names the target architecture - which *gates* the block, like `![config]` - and the assembly dialect (`intel` or `att`).                                                                                                                                                                                                             |
| `![clobber(...)]`                                         | asm block                          | Lists registers, `flags`, or `memory` that an `asm` block overwrites but does not bind as operands.                                                                                                                                                                                                                                                                                                                             |
| `![language("name")]`                                     | function / method / trait method / struct / enum / enum variant / trait | Marks the declaration as the language item `name`: a declaration the compiler reasons about by identity, such as the trait an operator lowers to or a function generated code calls. Only the standard library marks items: a declaration outside it is refused (`E0151`) and claims nothing. It marks each of its items so, and the compiler finds them by the directive and by nothing else; a call the compiler generates names its item and is never refused for visibility. `name` must be one of the compiler's items (`E0152`), and an item has one declaration: a second is refused at both (`E0152`).                                                                                          |
| `![must_use]`                                             | function / method / struct / union / enum | The value must be read. A statement that discards a value of the type, or the value the function or method returns, warns (`W0017`). A value bound to a name, assigned, returned, passed on, matched, or produced as the value of a `match` expression's arm is read. Where a `?` after the call would return its error from the function, the warning shows the call with one. To discard one on purpose, bind it to `_` with its type: `const _: Token = make_token();`. Takes no arguments. |
| `![pure]`                                                 | function / method / trait method / extern function | The function changes only its own variables and what its `mut` parameters lead to, uses no global that can change, and calls only functions that are pure too; the compiler refuses one that does more (`E0368`). See [section 16.1.3](#1613-pure-functions). |
| `![json(rename = "key", skip, default, skip_none)]`       | field                              | Adjusts the field's member in a derived `ToValue` / `FromValue`: its key, left out entirely, read as `default()` when absent, left out when it writes `null`. See [section 10.8](#108-derived-implementations-with-). An unknown option is `E0152`. |

A method declared in a trait body takes `![language]`, `![deprecated]`, `![pure]`, `![allow]`, `![warn]` and `![deny]`, and `![caller_location]` where it has a default body; any other directive is refused there (`E0151`), and so is each written above an associated type. An enum variant takes `![language]` and `![deprecated]` and no other directive (`E0151`).

#### 16.1.1 Implicit Converters

A converter lets text be written where a `Str` or a `String` is declared, without spelling the constructor each time:

```cryo
import std::fmt;

const GREETING: Str = "Hello, world!";       // Str::new("Hello, world!")

function main() -> int {
    const local: Str = "local";               // Str::new("local")
    const owned: String = "owned";            // String::from_string("owned")
    print_view("argument");                   // print_view(Str::new("argument"))
    fmt::println(f"{GREETING} {local} {owned}");
    return 0;
}

function print_view(text: Str) -> void { fmt::println(f"{text}"); }
```

**How a converter is registered.** A function, or a static method of a struct, union or implementation, marked `![implicit]` with exactly one parameter, no type parameters and a resolved return type is the converter from its parameter's type to its return type. The compiler registers each one when it processes the directives, keyed by that pair of types, and the first registered for a pair is the one used. A declared type that is an instance of a generic type (`String<GlobalAllocator>`) is also reached by a converter to the generic type itself (`String`). The standard library registers `Str::new` (`string` to `Str`), `String::from_string` (`string` to `String`), and `Path::new` and `Path::from` (`string` and `Str` to `Path`). An instance method is never a converter.

**Where a conversion applies.** Where a value's type is not the one declared and a converter from its type to the declared type is registered, the compiler wraps the value in a call to the converter:

- a call's argument, against its parameter's type, for a function, a method or a static method;
- a typed binding's initializer, `const x: T = value;` or `mut x: T = value;`, at module level as well as in a body;
- a returned value, against the function's declared return type (`return "text";` from a function returning `Str`);
- an assigned value, against the type of the place assigned (`view = "text";`; a compound assignment is an operator, below);
- a struct literal's field value, and a field's declared default, against the field's type (`Holder { text: "text" }`, `label: Str = "text";`);
- an array literal's element, against the element type the literal is declared to have (`const names: [Str] = ["a", "b"];`, `[Str; 2]`, or a `[Str]` parameter). A literal with no declared type takes its first element's type, which is no declaration: a later element is converted to it only by a trait.

Each of these sites asks the same two questions in the same order: whether a trait makes the value's type into the declared one (a trait object, a slice reference, or a `Deref` target, below), and if not, whether a converter is registered for the pair.

**An owner read as its view.** A value whose type implements `Deref` with a `Target` that is the declared type, where that target is `Copy`, is read as its target at each of these sites: `*value.deref()`, copied out of storage the value owns. So a `String` is passed, bound, returned, assigned or stored where a `Str` is declared, and a `PathBuf` where a `Path` is:

```cryo
import std::collections::str::{ Str };
import std::collections::string::{ String };

function length_of(text: Str) -> i64 { return text.length() as i64; }

function main() -> i32 {
    const name: String = String::from("ada");
    length_of(name);                              // length_of(*name.deref())
    const view: Str = name;                       // name is read, not moved
    return 0;
}
```

The owner is borrowed for the read and stays whole; the view is valid while the owner is, and an owner that is a temporary lives to the end of its statement. The read is one step: a `Box<String>` is not read as a `Str`, and a target that is not `Copy` is not copied out (a `Box<String>` where a `String` is declared is refused, `E0214`). A reference to an owner is not an owner: `&String` where a `Str` is declared is a mismatch. The read and a converter are not chained either: a `String` where a converter's parameter type, not its result, is the `Deref` target (`fmt::println(name)`, whose parameter is `Arguments`, converted from a `Str`) is refused; write `name.as_str()` or an f-string.

**Where it does not.** Nothing else converts, and the value must already have the declared type (`E0200`, or `E0214` for an operator's operand):

- an array literal's element where no element type is declared;
- an operator's operand: an operator calls the implementation of its trait at the operands' own types, so `view == "text"` is `Str`'s `Eq<string>` ([section 10.6](#106-operator-overloading)), with no conversion, and a pair no implementation takes is refused as a mismatched argument;
- a method call's receiver, but for a `string`'s, below;
- an argument a variadic call passes past its declared parameters, which has no declared type to convert to.

A converter is one call, not a chain: a value is never converted twice to reach a type.

**The receiver of a text method.** A method that `string` does not have, by itself or by a trait it implements, is looked for on `Str`, and the `string` is viewed as one for the call, whether it is a literal, a variable or what a call gives:

```cryo
function main() -> i32 {
    const text: string = " a,b ";
    const parts: i64 = text.trim().split(",").count();     // Str::new(text).trim()
    const found: boolean = "a,b".contains(",");            // Str::new("a,b").contains(",")
    return if (found && parts == 2) { 0 } else { 1 };
}
```

The view is of the same bytes and copies nothing. A `string` does not know its length, so each call counts it up to the NUL: text asked many questions is better held as a `Str`. No other type is viewed so.

The test-mode directives (`![config(testing)]`, `![test]`, `![ignore]`, `![should_panic]`, `![test_child]`) are documented in the next subsection.

A program may declare attributes of its own ([section 16.4](#164-attributes-a-program-declares)). A name that neither the compiler nor the program declares is warned about (`E0153`) and means nothing. A list of reserved-but-unimplemented directive names is in [section 21](#21-reserved-syntax).

#### 16.1.2 Before and After `main`

A function marked `![constructor]` is called before `main`, and one marked `![destructor]` when the program ends:

```cryo
import std::fmt;

mut table: [i64; 4] = [0; 4];

![constructor]
private function fill_table() -> void { for (i in 0..4) { table[i] = i * i; } }

![destructor]
private function say_goodbye() -> void { fmt::println("done"); }

function main() -> i32 { return (table[3] - 9) as i32; }
```

Nothing else in the program has to name such a function, and it may be private. It takes nothing, gives nothing, and is neither generic, `async` nor a method (`E0151`).

- **Order.** A module's constructors run after its globals have their values, in the order they are written, and after those of every module it imports. Destructors run the other way round.
- **When the program ends** is when `main` returns and when a panic ends the program. A program that C's `abort` or a signal stops runs none, and `std::sys::exit`, which ends it at once, runs none on Linux, so a program does not count on them there.
- **A panic** in a constructor ends the program with exit code 101, as one in `main` does, and `main` is not called.
- **The arguments** of the program are not known yet, so a constructor does not read `env::args()`.
- A program without the C runtime (`no_runtime`) has nothing that would call them, so both are refused there. On a system that a target file brings constructors run and destructors are refused.

#### 16.1.3 Pure Functions

`![pure]` says that a call of a function does nothing but give its result, and the compiler checks it:

```cryo
import std::fmt;

type struct Rectangle {
    width:  i32;
    height: i32;

    ![pure]
    area(&this) -> i32 { return this.width * this.height; }
}

![pure]
function doubled(shape: &Rectangle) -> i32 { return shape.area() * 2; }

![pure]
function widen(shape: mut &Rectangle, by: i32) -> void { shape.width += by; }

function main() -> i32 {
    mut shape: Rectangle = Rectangle { width: 2, height: 3 };
    widen(&shape, 1);
    fmt::println(f"{doubled(&shape)}");   // 18
    return 0;
}
```

A pure function

- changes only its own variables, the memory it takes itself, and what a parameter leads to that is a `mut &T`, a `virtual mut &Trait` or a `mut T*`, or is declared `mut` and holds one;
- uses no global that can change: a `const` may be read, a `mut` global, one of a C library and an atomic one may not;
- calls only pure functions, and functions that never return. A panic is no change, and catching one is refused;
- makes no volatile access and runs no assembly;
- calls no function that it is given as a value, since that may be any function.

Anything else is refused where it is written (`E0368`).

**Generic functions.** A call that a bound allows is pure as far as the type argument's method is. `apply` below may be marked, and a pure function may give it `square`; one that is not pure may still give it anything:

```cryo
import std::fmt;

![pure]
function apply<F>(action: F, value: i32) -> i32
where F: (i32) -> i32
{
    return action(value);
}

![pure]
function square(value: i32) -> i32 { return value * value; }

![pure]
function fourth_power(value: i32) -> i32 { return apply(square, apply(square, value)); }

function main() -> i32 {
    fmt::println(f"{fourth_power(3)}");   // 81
    apply((value: i32) => { fmt::println(f"{value}"); value }, 4);
    return 0;
}
```

The same goes for a value that the function releases: its type's `drop`, and those of its parts, must be pure. A closure written in a pure function is held to what the function is, and a derived method is pure where the methods of the parts are.

**Traits.** A trait's method without a body that is marked `![pure]` asks it of every implementation, and may then be called through any trait object in a pure function. On a method with a default body the mark is that body's alone: an implementation that writes its own is free to do more. An implementation may mark its own method where the trait does not ask.

**Trait objects.** Through a `virtual mut &Trait` that a parameter leads to, a pure function may call every method: what those do is what the caller gave the object for. Where a pure function makes such an object itself, the methods of the value's type must be pure. That is how text is formatted in a pure function: an f-string is pure where the `fmt` of each value in it is.

**The standard library.** Its functions are marked where they are pure. Those that are not, though they look it: making a `HashMap` or a `HashSet` with the hasher they have by themselves, whose seed is another in each program, and cloning an `Rc` or an `Arc`, which counts in what is shared. A `BTreeMap` and a `BTreeSet` are pure where their keys' `compare` is.

**C functions.** The compiler does not see what a function of an `extern "C"` block does. One marked `![pure]` there is taken at its word.

A statement that drops the result of a pure function that has no `mut` parameter and no type parameter of its own does nothing, and is warned of (`W0017`), unless the function is marked `![caller_location]`: one such as `unwrap` is also called for its panic. An `async` function cannot be pure (`E0151`).

### 16.2 Test Directives

The test framework introduces a small set of directives recognised by the compiler ([section 20](#20-testing) covers usage):

| Directive            | Description                                                        |
| -------------------- | ------------------------------------------------------------------ |
| `![config(testing)]` | Marks a file as a test source. May appear next to its `namespace`. |
| `![test]`            | Marks a function, `async` or not, as a discoverable test. One that takes parameters or returns anything but `Result<(), TestError>` is refused (`E0151`). |
| `![ignore]`          | Skips the test unless `cryo test --ignored` is passed.             |
| `![should_panic]`    | Asserts the test panics; passing the test means observing a panic. |
| `![test_child]`      | Not a test: a function a test starts as a child process by name, through `std::test::test_child::TestChild::command`. The runner neither runs nor lists it. |

### 16.3 Memory Layout

Cryo is a systems language and gives programmers explicit control over the in-memory layout of user-defined types. Layout matters for FFI (matching a `struct` declared in a C header), for binary protocols (network packets, on-disk records, hardware register maps), and for memory-conscious data structures.

#### 16.3.1 The Default Layout (`repr(Cryo)`)

Without any explicit directive, a struct has the **default Cryo layout**:

- Fields are laid out in source order.
- Each field is placed at the lowest offset that satisfies its natural alignment.
- The size of the type is rounded up to the type's alignment (the maximum alignment among its fields, or 1 for empty types).
- Padding bytes inserted to satisfy alignment have undefined content.

The default layout currently matches the platform's C ABI for primitive-typed fields. The language reserves the right to optimise the default layout in future versions (e.g. reordering fields). **Do not rely on the default layout for FFI or binary serialisation; use `![repr(C)]` for those cases.**

#### 16.3.2 `![repr(C)]`

```cryo
![repr(C)]
type struct timespec {
    tv_sec:  i64;
    tv_nsec: i64;
}
```

`![repr(C)]` guarantees that the type's layout matches the platform's C ABI:

- Fields are laid out in source order.
- Padding follows the C rules: each field starts at the lowest offset that is a multiple of its alignment.
- The size of the type is rounded up to the type's alignment.
- The compiler will not reorder fields under any circumstances.

`![repr(C)]` is the correct choice for any type that is exchanged with C code, mapped to a C header, or used as a binary record. Combine with `![align(N)]` to over-align such a struct.

#### 16.3.3 `![repr(packed)]`

```cryo
![repr(packed)]
type struct PacketHeader {
    version: u8;
    flags:   u8;
    length:  u32;     // no padding before this field
    crc:     u32;
}
```

`![repr(packed)]` removes all inter-field padding:

- Fields are laid out in source order.
- Each field is placed at the next byte offset, regardless of its natural alignment.
- The type's alignment is 1.
- The size of the type equals the sum of its fields' sizes.

A field of a `repr(packed)` type may lie at any address, whatever its type needs. A reference promises the address its type needs, so none is made to such a field or to a part of it (`E0466`), by a written `&` or by what borrows without one: a method that takes `&this` or `mut &this`, an argument for a `&T`, an operator of a type's own, a loop over an array, a pattern. Copy the value into a variable first, and borrow that:

```cryo
type struct Checksum with [Eq] {
    value: u32;
    is_empty(&this) -> boolean { return this.value == 0; }
}
implement trait Copy for struct Checksum { }

![repr(packed)]
type struct Frame with [Eq] {
    kind:     u8;
    checksum: Checksum;
}

function is_unchecked(frame: &Frame) -> boolean {
    const checksum: Checksum = frame.checksum;  // `frame.checksum.is_empty()` is refused
    return checksum.is_empty();
}
```

What reads or writes the value itself needs no reference, and the compiler emits the unaligned load or store for it:

- reading and writing the field, and computing with a number in it: `header.length += 1`, `header.length < 64`;
- a method that takes `this` itself;
- a formatted text that shows a `Copy` field, as `f"{header.length}"` does;
- the methods that a [`with` list](#108-derived-implementations-with-) writes, where every field is `Copy`.

A field whose type lies at any address, such as a `u8`, a `[u8; 6]` or another packed struct, is borrowed as any other. So is a raw pointer made of any field, by `&header.length` where a `u32*` is wanted or by `&header.length as u8*`: it promises nothing about its address. Reading a `u32` through that `u32*` is undefined behaviour where the address is not one for a `u32`; read its bytes through a `u8*`, or copy the field.

A `volatile` field is the exception to what the compiler does for an unaligned read: each read and write of a volatile place is one access, and some processors make one only on the place's own boundary. So a packed type has no `volatile` field that needs a boundary, and no field with such a place inside it (`E0467`); `volatile u8` and `volatile boolean` lie anywhere. A device's registers are laid out with [`![repr(C)]`](#1632-reprc), which leaves no gap where each register is on its boundary already:

```cryo
![repr(C)]
type struct Registers {
    data:    volatile u32;
    status:  volatile u16;
    control: volatile u16;
}
```

`![repr(packed)]` and `![align(N)]` are mutually exclusive on the same type.

#### 16.3.4 `![repr(transparent)]`

```cryo
![repr(transparent)]
type struct Pid {
    inner: i32;
}
```

`![repr(transparent)]` declares a wrapper type whose layout is identical to a single contained field:

- The type must have exactly one field whose size is non-zero.
- The wrapper has the same size, alignment, and ABI as that inner field.
- A `Pid` and an `i32` are interchangeable at the ABI level - passing `Pid` to an `extern "C"` function is identical to passing `i32`.

This is the recommended idiom for type-safe wrappers around primitive FFI types (file descriptors, error codes, opaque handles) where the wrapper exists purely for type discipline at the source level.

#### 16.3.5 `![align(N)]`

```cryo
![align(64)]
type struct CacheLine {
    payload: [u8; 64];
}
```

`![align(N)]` sets the minimum alignment of the type to `N` bytes:

- `N` must be a power of two between 1 and 65536.
- The actual alignment of the type is `max(natural_alignment, N)`.
- The size of the type is rounded up to its alignment.

On an enum it means the same, simple or not: an array of an aligned enum is strided by its size, and a member of one starts on its boundary. An aligned simple enum is passed and stored as a value of that size holding its tag, not as the bare tag, and converts with `as` to and from its tag's integer as any simple enum does.

`![align(N)]` is compatible with `![repr(C)]` and `![repr(transparent)]`; it is mutually exclusive with `![repr(packed)]`.

`![align(N)]` on a variable, a local or a global, raises that variable's alignment for the lifetime of its storage; on a global imported from an `extern` block it is refused (`E0151`), since the library that defines the global places it; this is useful for stack buffers that must satisfy SIMD or hardware-register alignment requirements.

#### 16.3.6 Enums

A unit enum (no variant payloads) has a discriminant whose type defaults to `i32`. The discriminant type can be set explicitly with the type-annotation syntax or, below, with a directive:

```cryo
type enum Color : u8 {
    Red    = 0;
    Green  = 1;
    Blue   = 2;
}
```

`![repr(u8)]` above the enum says the same thing: `![repr(u8)] type enum Color { Red; Green; Blue; }` is one byte wide. An enum says it once, so the two together are refused (`E0152`), and so is the directive on a struct or a union (`E0151`), which has no numbers.

An ADT enum (variants with payloads) is laid out as a tag (`i32`) followed by a payload area sized to the largest variant, with padding so the payload area is naturally aligned. `![repr(C)]` on an ADT enum is reserved syntax and currently produces the same layout as the default.

#### 16.3.7 Inspecting Layout: `sizeof(T)` and `alignof(T)`

`sizeof(T)` and `alignof(T)` return compile-time `u64` constants reflecting the type's chosen layout - including any `![repr]` or `![align]` directives applied to it. They are the recommended way to verify FFI struct layout against a C header in a test:

```cryo
![config(testing)]
namespace MyApp::Tests::Layout;

import std::test::assert::{ expect_equal };
import std::test::error::{ TestError };

/// C's `struct timespec` on a 64-bit target.
![repr(C)]
type struct timespec {
    tv_sec: i64;
    tv_nsec: i64;
}

![test]
function timespec_matches_c() -> Result<(), TestError> {
    expect_equal(sizeof(timespec), 16 as u64)?;
    return expect_equal(alignof(timespec), 8 as u64);
}
```

### 16.4 Attributes a Program Declares

A program declares attributes of its own with `macro` and the attribute as it is written. One that ends in `;` changes nothing about what it is written on ([sections 16.5](#165-attributes-that-add-code) to [16.7](#167-attributes-that-replace-fields-or-variants) have those that do). It holds what it is given, and code that runs while compiling asks for that:

```cryo
import std::fmt;

/// The least and the most a number may be.
macro ![range(min: i32, max: i32)];

type struct Player {
    ![range(0, 100)] health: i32;
    ![range(min: 1, max: 60)] level: i32;
    name: string;
}

function is_valid(player: &Player) -> boolean {
    #for (field in fields_of(Player)) {
        #if (field.has(![range])) {
            #const range = field.get(![range]);
            if (player.$field < range.min || player.$field > range.max) { return false; }
        }
    }
    return true;
}

function main() -> i32 {
    const good: Player = Player { health: 80, level: 3, name: "ada" };
    const bad: Player = Player { health: 80, level: 61, name: "bob" };
    return if (is_valid(&good) && !is_valid(&bad)) { 0 } else { 1 };
}
```

**What it is given.** An attribute's parameters are a macro's ([section 4.7](#47-macros)): arguments are matched in order or by name, and the last parameter may take any number with `...`. Each is a value of a type, or a type where the parameter is a `#type`; the other kinds of code are refused (`E0111`). The values are worked out while compiling, by the rules of a `#` call's arguments, and see the names of the file and none of the declaration they are written on. An attribute without parameters is declared and written without parentheses, `macro ![saved];` and `![saved]`.

**Asking for it.** A `#field`, a `#variant`, a `#function`, a `#constant`, a `#type` and what an attribute is given as its target answer two questions about what is written above their declaration:

| Question | Gives |
|---|---|
| `has(![name])` | whether the attribute is written there |
| `get(![name])` | what it holds, each value under its parameter's name; one with `...` is a list |

The attribute is asked for by its name alone (`E0150`), and a name that nothing declares is refused there (`E0153`). A name that `$` makes asks for the attribute it spells, `field.has(![$name])`, one of the compiler's too. Asking for one that is declared for another kind of declaration, a field for one that is `on target: #struct` ([section 16.5](#165-attributes-that-add-code)), is always `false` and is warned of (`W0027`). `get` of an attribute that is not there stops the build (`E0650`), so ask `has` first where it may be missing. `has` also answers for the attributes of the compiler, `method.has(![inline])`, and `get` does not: those hold nothing a program reads. A type that no declaration of a program makes, such as `i32` or a pointer, carries none.

**Where it is written.** On a type, a function, a method, a field, a variant, a trait, a constant or a macro, once on each (`E0151`). On a local (`E0102`), an import, an `implement` block, an `extern` block or another name for a type (`E0151`) it is refused, since nothing could ask for it there.

**Its name.** Attributes have a name space of their own: a program may have a type, a function and an attribute named `range`. Visibility and imports are those of any declaration, so `import game::rules::{ range };` brings in an attribute as it does a function, and `![rules::range(0, 9)]` names one by its module. The name of an attribute of the compiler cannot be declared again (`E0205`). A name that no import brings in is an unknown attribute, which is only warned about where it is written (`E0153`).

`$` makes the name of an attribute where it is declared and where it is written, as it makes that of a macro ([section 4.7](#47-macros)):

```cryo
import std::fmt;

#for (kind in ["button", "slider"]) {
    macro ![($"is_" + kind)(label: string)];
}

macro widget(name: string, kind: string, label: string) {
    ![($"is_" + kind)(label)]
    type struct ($name) { width: i32; }
}

widget!("Start", "button", "Go");
widget!("Volume", "slider", "Loudness");

function main() -> i32 {
    #for (kind in ["button", "slider"]) {
        #for (each in types_with(![($"is_" + kind)])) {
            fmt::println(f"{kind} {each.text()}: {each.get(![($"is_" + kind)]).label}");
        }
    }
    return 0;
}
```

The attributes of the compiler are read before any code runs, so above a declaration their names are written out: `![$name]` is refused there where the name is one of theirs (`E0111`).

### 16.5 Attributes That Add Code

An attribute with a body puts the declarations in it beside what it is written on. `on` names that, and says which kind of declaration it is:

```cryo
import std::fmt;

/// Gives a type a method for each of its fields, which reads the field.
macro ![getters] on target: #struct {
    implement struct $target {
        #for (field in target.fields) {
            ($f"get_{field.name}")(&this) -> &($field.type) { return &this.$field; }
        }
    }
}

![getters]
type struct User { id: i32; age: i32; }

![getters]
type struct Pair<A, B> { first: A; second: B; }

function main() -> i32 {
    const user: User = User { id: 4, age: 30 };
    const pair: Pair<i32, i64> = Pair::<i32, i64> { first: 6, second: 7 };
    return *user.get_id() + *pair.get_first() - 10;
}
```

**What it is written on.** `#struct`, `#union`, `#enum`, `#function`, `#field` or `#variant`, and the attribute is refused above anything else (`E0151`). A `#function` is a function, a method, or a method a trait asks for; a `#field` is one of a struct or a union, and a `#variant` one of an enum. The body reads it by its name, `target.fields`, `target.name`, `target.parameters`, as code that looks at the program does ([section 3.3](#33-looking-at-the-program)), and `$target` puts its name where a type stands. After `implement struct $target` a generic type has the type parameters and the bounds that it is declared with, without either being written.

**On a generic type.** What an attribute adds is declared once for the generic type, so what decides which declarations and which members there are cannot ask what a type parameter is given (`E0650`). In the bodies that it adds, `target` is the type with what it is given, and so are its fields, its variants and its methods:

```cryo
import std::fmt;

/// Gives a type a method that says how each of its fields is typed.
macro ![described] on target: #struct {
    implement struct $target {
        describe(&this) -> void {
            #for (field in target.fields) {
                #if (field.type.implements(Copy)) { fmt::println(f"{field.name}: {field.type.text()}, copied"); }
                #else { fmt::println(f"{field.name}: {field.type.text()}"); }
            }
        }
    }
}

![described]
type struct Held<T> { item: T; count: i32; }

function main() -> i32 {
    Held::<i64> { item: 6, count: 1 }.describe();       // item: i64, copied; count: i32, copied
    Held::<[i32]> { item: [6], count: 1 }.describe();   // item: Array<i32>; count: i32, copied
    return 0;
}
```

The same holds for the body that an attribute gives a generic function: `target.parameters[0].type` is there what the function is used with.

**What it adds.** Any declarations that may stand in a file: functions, types, globals, `implement` blocks, calls of macros. They are declared in the file the attribute is written in, beside the item it is on, or beside the type where it is on a field, a variant or a method, and the item itself is left as it is; [section 16.6](#166-attributes-that-replace-a-body) has how an attribute changes a function, and [section 16.7](#167-attributes-that-replace-fields-or-variants) how it changes a type. A name in the body means what it does where the attribute is declared, as in a macro, so an attribute of a library may use what is private there. Two uses of one attribute in a file declare its names twice, so an attribute makes them of the target's, `($f"about_{target.name}")`.

**What it reaches.** `$target` reaches what the attribute is written on, private or not, wherever the attribute is declared: whoever wrote it there agreed to that. `$target(1)` and `value.$target()` call a private function or method, `$target { ... }` builds a type that has private fields, and `$target::LIMIT` and `$target::make()` are its private constant and its private static method. A field is read by `this.$field`, private or not. A member that the code spells, as in `this.secret`, is held to the rules of the module the attribute is declared in ([section 13.4](#134-visibility)), so a private one of another module is refused there (`E0353`).

What the attribute is on may use what it adds: the body of the function, or of a method of the type, calls it as any other code does. What the item is declared with, a parameter's type or a field's, may not, since the attribute is told of that before it adds anything. Nor may a body that says what the function is: one whose result is `implement Trait`, which hides the type that the body returns, or one that is `asm` alone. The refusal of such a name says which attribute would declare it.

```cryo
macro ![counted] on target: #struct {
    function ($f"fields_of_{target.name}")() -> i32 { return target.fields.length() as i32; }
}

![counted]
type struct Player {
    health: i32;
    armor:  i32;
    size(&this) -> i32 { return fields_of_Player(); }
}

function main() -> i32 { return Player { health: 1, armor: 2 }.size() - 2; }
```

An attribute on a union may refuse one of the wrong size, and one on a variant may declare what belongs to it:

```cryo
macro ![sized(bytes: i64)] on target: #union {
    #if (target.type.size != bytes) { #error(f"`{target.name}` has {target.type.size} bytes, not {bytes}"); }
}

macro ![retry(times: i32)] on target: #variant {
    function ($f"retries_{target.name}")() -> i32 { return times; }
}

![sized(8)]
type union Packet { whole: u64; bytes: [u8; 8]; }

type enum Fault { ![retry(3)] Timeout; Missing; }

function main() -> i32 { return retries_Timeout() - 3; }
```

**What it is given.** An attribute with a body has parameters as one without has, and the body reads each by its name. What it is given is held as well: `has` and `get` ask for it as for any other.

```cryo
macro ![limit(low: i32, high: i32)] on target: #struct {
    implement struct $target {
        fits(&this, value: i32) -> boolean { return value >= low && value <= high; }
    }
}

![limit(1, 10)]
type struct Dial { value: i32; }

function main() -> i32 {
    #const limit = (#type Dial).get(![limit]);
    const dial: Dial = Dial { value: 3 };
    return if (dial.fits(7) && !dial.fits(11) && limit.high == 10) { 0 } else { 1 };
}
```

**Several of them.** Each attribute above a declaration adds its own code, the first one first. What one adds may carry attributes in turn. An attribute may stand in the code of a macro, and the rest of that code may name what it declares; such code is checked where the macro is called. One whose code writes the attribute again without end is refused (`E0323`), and an `#if` in the body ends it.

**Errors.** An error in the code an attribute adds is reported where the attribute is written, with a note that shows the line in its body. An attribute refuses what it cannot use with a message of its own, `#error`. `cryo expand` prints a file with what its attributes added. It leaves out an attribute that ran, which would add its code a second time, so a printed file that asks for one with `has` or `get` is not answered as the file is.

### 16.6 Attributes That Replace a Body

`#replace target { ... }` gives the function an attribute is on another body, and `#original()` in it calls the function as it was:

```cryo
import std::fmt;

mut depth: i32 = 0;

/// Prints when a function begins and what it gives.
macro ![traced] on target: #function {
    #replace target {
        depth += 1;
        fmt::println(f"{target.name} at depth {depth}");
        const result = #original();
        depth -= 1;
        return result;
    }
}

![traced]
function sum_to(n: i32) -> i32 {
    if (n == 0) { return 0; }
    return n + sum_to(n - 1);
}

function main() -> i32 { return sum_to(3) - 6; }
```

Whoever calls the function runs the new body, the function itself where it calls itself too, so this prints four lines. Its name, its parameters, its result and its documentation stay. The attribute may stand on any function that has a body: a method, a static one, one that implements a trait or is a trait's default, `drop`, a generic or an `async` function, a test, `main`. A method that a trait only asks for has none (`E0151`).

**The body as it was.** `#original()` is given nothing (`E0215`): it passes on the function's own parameters, with the values they have at that moment, and `this` in a method. It gives what the function gives, and in an `async` function that is the finished result, with nothing to await. It may be called on some ways through the body and not on others, or never. Each call runs the function once. A parameter that owns what it holds is moved by the call as by any other, so a second call, one in a loop, or a use of the parameter afterwards is refused (`E0452`), as is a call in a closure (`E0453`), and a parameter that no call took is released when the new body ends. A function that takes any number of values with `...` cannot have them passed on (`E0151`).

**The names in it.** The new body is written without knowing the function, so it does not see the names of the parameters: a name in it means what it does where the attribute is declared. `$` puts a parameter there, one of `target.parameters` or one named by a text, and `this` is the receiver of a method:

```cryo
import std::fmt;

/// Refuses a call that is given a number below zero.
macro ![no_negatives] on target: #function {
    #replace target {
        #for (parameter in target.parameters) {
            #if (parameter.type.is(i32)) {
                if ($parameter < 0) { return -1; }
            }
        }
        return #original();
    }
}

/// Counts the calls of a method in the field `calls` of what it is called on.
macro ![counted] on target: #function {
    #replace target { this.calls += 1; return #original(); }
}

![no_negatives]
function area(width: i32, height: i32) -> i32 { return width * height; }

type struct Meter {
    calls: i32;
    ![counted]
    read(mut &this) -> i32 { return this.calls * 10; }
}

function main() -> i32 {
    mut meter: Meter = Meter { calls: 0 };
    meter.read();
    return area(-2, 4) + area(2, 4) + meter.read() - 27;
}
```

A parameter is known in the function's own body only: one that `$` puts in another function has no value there (`E0201`).

**What it gives back.** `return` leaves the function, with a value of its result's type. A body that calls `#original()` and gives nothing back is told to return what it gave (`E0403`). Where the result is `implement Trait`, the type behind it stays the one that the function had before the attribute: the new body gives back what `#original()` gives, or another value of that type, and one of another type is refused (`E0200`) even if that type implements the trait.

**Deciding.** `#if` in the attribute decides whether it replaces. One that does not leaves the function as it is. An attribute gives one body (`E0151`), and may add declarations beside it.

```cryo
macro ![doubled] on target: #function {
    #if (target.name != "exact") {
        #replace target { return #original() * 2; }
    }
}
macro ![one_more] on target: #function { #replace target { return #original() + 1; } }

![doubled]
function exact() -> i32 { return 4; }

![doubled]
![one_more]
function both() -> i32 { return 5; }

function main() -> i32 { return exact() + both() - 15; }
```

**Several of them.** They replace in the order they are written, so `#original()` of a lower one calls what the one above it left, and the lowest runs first: `both` gives `5 * 2 + 1`.

**The order does not matter.** Code that runs while compiling and calls a function waits until its attributes have given it its body, wherever the two are written. There is no answer where what decides the body calls that function itself, through another function or through a constant, or where two attributes each call the function that the other is on. That is refused (`E0650`), with each step of the circle.

**Changing the body.** `target.body` is the body the function is written with, as a `#block`. It can be looked at and changed like any other piece of code ([section 3.3](#33-looking-at-the-program)), and `($target.body)` puts it in the new one, where it reaches the function's own parameters by their names:

```cryo
import std::fmt;

/// Prints each statement of the function before it runs.
macro ![stepped] on target: #function {
    #replace target {
        #for (each in target.body.statements) {
            fmt::println(f"{target.name}: {each.text()}");
            $each;
        }
    }
}

/// `code` with each number in it a hundred times as large.
function with_hundreds(code: #block) -> #block {
    mut changed = code;
    for (part in code.expressions) {
        if (part.is_literal()) { changed.replace(part, #expression ($part * 100)); }
    }
    return changed;
}
macro ![in_cents] on target: #function { #replace target { #with_hundreds(target.body); } }

![stepped]
function area(mut width: i32, height: i32) -> i32 {
    width *= height;
    return width + 1;
}

![in_cents]
function price(count: i32) -> i32 { return count * 3; }

function main() -> i32 { return area(2, 3) + price(1) - 307; }
```

`area` prints `area: width *= height;` and then `area: return width + 1;`, and `price(1)` is `300`.

- A `return` in the body leaves the function, so nothing the attribute writes after `($target.body)` runs once it is reached. To do something with the result, call `#original()`.
- Statements put one by one, as in `stepped`, are each a block of their own: a variable that one of them declares is not known in the next (`E0201`). `($target.body)` keeps them together.
- The names in the body mean what they mean where the function is written, and those of the attribute what they mean in the attribute: neither sees the variables of the other.
- `target.body` is the body as it is written, also where an attribute above has replaced it. One that uses it in place of `#original()` would lose what the attribute above did, and is refused (`E0151`): write it above that one, so that it changes the code first. One that calls `#original()` as well, or that uses neither, is accepted.
- `This` in the new body of a method is the type that has the method, as in the old one. In that of a function outside a type it is refused (`E0203`).
- `target.body;` is the piece of code and does nothing. What runs is `($target.body)`, in parentheses, since `$target` alone puts the function's name.
- A method that a trait only asks for, and a function of an `extern` block, have no body. `has_body()` says so, and `body` is refused there (`E0650`).
- The body may be put in another function only where it names nothing of its own: a parameter has no value there (`E0201`), and a type parameter or `This` is no type there (`E0203`).

A stack trace and a debugger show both functions, the one that was as `f$original`. `cryo expand` prints the new body in the function's place and after it the old one, where that is called, by a name that nothing in the file has.

### 16.7 Attributes That Replace Fields or Variants

In an attribute on a struct or a union, `#replace target { ... }` gives the type other fields. `($field.declaration);` in it keeps a field as it is written:

```cryo
/// Gives a type a number of its own, after the fields it has.
macro ![numbered] on target: #struct {
    #replace target {
        #for (field in target.fields) { ($field.declaration); }
        /// Which one it is.
        id: i64 = 0;
    }
    implement struct $target { is_first(&this) -> boolean { return this.id == 0; } }
}

![numbered]
type struct Player with [Eq, Clone] {
    health: i32 = 10;

    hurt(mut &this) -> void { this.health -= 1; }
}

function main() -> i32 {
    mut player: Player = Player { id: 4 };
    player.hurt();
    const same: Player = player.clone();
    return if (same == player && !same.is_first()) { player.health - 9 } else { 1 };
}
```

`Player` has the fields `health` and `id` wherever a program names it, before and after the attribute, in this file and in others: in a literal, in a pattern, in its size, and in what `fields_of` lists.

**On an enum** it gives other variants, and `($variant.declaration);` keeps one, with the values it holds. `$variant;` is a variant of that name with none.

```cryo
macro ![or_unknown] on target: #enum {
    #replace target {
        #for (variant in target.variants) { ($variant.declaration); }
        Unknown(i32);
    }
}

![or_unknown]
type enum Color { Red; Mixed(i32, i32); }

function code(color: Color) -> i32 {
    return match (color) {
        Color::Red         => { 1 }
        Color::Mixed(a, b) => { a + b }
        Color::Unknown(n)  => { n }
    };
}

function main() -> i32 { return code(Color::Mixed(2, 3)) + code(Color::Unknown(4)) - 9; }
```

**What stays.** The name, the type parameters, the documentation, the methods and the constants of the type. A `#replace` holds fields alone, or variants alone (`E0111`): a method goes in an `implement` block beside it. A field that is kept has its default, its documentation, its attributes and its `private` as they are written, and the names in it mean what they mean there. A field that is not kept is gone, and a method that uses it is refused (`E0204`), with a note that shows the attribute. What was written must still be right by itself: a type that nothing declares is refused in it (`E0203`). An enum may be written empty where an attribute gives it its variants, such as one for each type that another attribute marks ([section 16.8](#168-finding-everything-with-an-attribute)); one that has none in the end is refused (`E0057`), and so is a union without a field (`E0054`). `This` in the new fields and variants is the type itself, so `[u8; This::WIDTH]` has the length that its constant `WIDTH` says.

**What sees which.** `target.fields` and `target.variants` are those that the type had before this attribute, also after the `#replace`. Everything else sees the new ones: the implementations of a `with` clause, `target.type.size`, and `fields_of` and `variants_of`. An attribute on a field that is kept, or on a new one, runs once for it, and one on a field that is gone does not.

**Only some fields.** An attribute on a field or a variant cannot replace it (`E0111`). Write the attribute on the type, and mark the fields or the variants with a tag, which `has` asks for:

```cryo
macro ![wide];

/// Makes each field marked `![wide]` an `i64`.
macro ![widened] on target: #struct {
    #replace target {
        #for (field in target.fields) {
            #if (field.has(![wide])) { $field: i64; } #else { ($field.declaration); }
        }
    }
}

![widened]
type struct Counters {
    ![wide] total: i32;
    last: i32;
}

function main() -> i32 { return (sizeof(Counters) - 16) as i32; }
```

**Code that asks waits.** Code that runs while compiling and asks for the fields or the size of a type waits until its attributes have run, wherever the two are written. Only where each needs the other, such as an attribute that gives `Half` a field when the size of `Pair` is above 8, and `Pair` holds a `Half`, is there no answer, and the code that asks is refused (`E0650`).

**Deciding.** `#if` in the attribute decides whether it replaces, and one that does not leaves the type as it is. An attribute gives a type its contents once (`E0151`). Several attributes run in the order they are written, and each is given the fields that the ones above it left. That holds for one that only adds code too, so write an attribute that lists the fields below the one that adds some:

```cryo
macro ![with_id] on target: #struct {
    #replace target {
        id: i32 = 0;
        #for (field in target.fields) { ($field.declaration); }
    }
}
macro ![counts_written] on target: #struct { function written() -> i64 { return target.fields.length(); } }
macro ![counts_all] on target: #struct { function in_all() -> i64 { return target.fields.length(); } }

![counts_written]
![with_id]
![counts_all]
type struct City { people: i32; }

function main() -> i32 {
    // 1 field above `![with_id]`, 2 below it.
    return (written() * 10 + in_all() - 12) as i32;
}
```

`cryo expand` prints the type once, with what it holds in the end.

### 16.8 Finding Everything With an Attribute

`functions_with(![name])` gives every function and method of the program that the attribute is written on, `types_with(![name])` every struct, union and enum, and `constants_with(![name])` every constant and global variable. So a program can list its commands, its settings or its event handlers without a table that someone has to keep up to date:

```cryo
import std::fmt;

/// A function that the program can be told to run, by `name`.
macro ![command(name: string)];

![command("greet")]
function say_hello() -> i32 { fmt::println("hello"); return 0; }

![command("count")]
function count_up() -> i32 { return 3; }

type struct Files {
    ![command("list")]
    static list_all() -> i32 { return 4; }
}

/// Runs the command `wanted`; -1 where there is none of that name.
function run(wanted: string) -> i32 {
    #for (each in functions_with(![command])) {
        if (wanted == each.get(![command]).name) { return $each(); }
    }
    return -1;
}

function main() -> i32 { return run("greet") + run("count") + run("list") + run("sing") - 6; }
```

A new command is a function with `![command(...)]` above it, in any file of the program, and `run` finds it.

**What is listed.** Every module of the program, those of the packages it uses too. A file that nothing imports is no part of the program, so what it declares is not found. A type whose parameters all have defaults is listed with those, as its name alone means, and any other generic type before it is given anything ([section 3.3](#33-looking-at-the-program)). The modules come in the order of their names, and what is in a module in the order it is written, with the code that a `#for`, a macro or an attribute put there where that stands. The attribute is named as it is above a declaration, without values (`E0150`), and may be one of the compiler's, `functions_with(![inline])`. One that nothing declares is refused (`E0153`), and one that is written on nothing gives an empty list. One whose code is for another kind of declaration, `functions_with(![name])` where `name` is declared `on target: #struct`, can be on none of them, and is warned of (`W0027`).

**Using what is found.** `$each` is that very function, whatever else has its name, and needs no import: `$each(1)` calls it and `$each` alone is the function as a value. It is held to the same rules as a call that is written out: a function that is private to another module is refused (`E0353`), and so is a call with other arguments than it takes (`E0216`). Only `$target`, in the code of an attribute, reaches what is private elsewhere ([section 16.5](#165-attributes-that-add-code)): whoever wrote the attribute there agreed to its code, and a function that is found did not. A method is called on a value, `value.$each()`, and a static one as it is. One that a trait declares is called on any value that has the trait, and is the one it has by that trait, also where the type has a method of its own by the name; a value without the trait is refused (`E0306`). `#if` leaves out what does not fit, or tells whoever wrote it:

```cryo
import std::fmt;

/// A page of the site, found at `path`.
macro ![handles(path: string)];

![handles("/home")]
function home() -> i32 { return 1; }

type struct Site {
    name: string;
    ![handles("/about")]
    about(&this) -> i32 { return 2; }
}

function main() -> i32 {
    #for (each in functions_with(![handles])) {
        #if (each.is_method()) {
            #warning(f"`{each.name}` is a method of `{each.owner.text()}`, and a page is a function");
        }
        #else { fmt::println(f"{each.get(![handles]).path} {$each()}"); }
    }
    return 0;
}
```

Types are found in the same way. Each is a `#type`, which is asked about or put in place with `$`:

```cryo
macro ![saved];

![saved]
type struct Player { health: i32; armor: i32; }
![saved]
type enum Color { Red; Green; Blue; }
type struct Scratch { data: [i32; 100]; }

/// The size of the largest type that is saved.
function largest() -> i64 {
    mut most: i64 = 0;
    for (kind in types_with(![saved])) {
        if (kind.size > most) { most = kind.size; }
    }
    return most;
}

const LARGEST: i64 = #largest();

/// For each of them, a function that gives its name.
#for (kind in types_with(![saved])) {
    function ($"name_of_" + kind.text())() -> string { return kind.text(); }
}

function main() -> i32 {
    return if (LARGEST == 8 && name_of_Player() == "Player" && name_of_Color() == "Color") { 0 } else { 1 };
}
```

A generic type is in the list once, without arguments, and is given them where it is used:

```cryo
macro ![kept];

![kept]
type struct Cell<T> { value: T; }
![kept]
type struct Pair<T> { left: T; right: T; }

function main() -> i32 {
    mut sum: u64 = 0;
    #for (kind in types_with(![kept])) { sum += sizeof($kind<i32>); }
    return if (sum == 12) { 0 } else { 1 };
}
```

A constant that is found is a `#constant`, and `$setting` is that very one: its value where a value stands, and for a global variable the place that `$setting = 3;` changes. Those that a type declares are in the list too, and are put there with their type before them. A constant that is private to another module is refused where it is put (`E0353`), as it is by its name; `is_private()` leaves it out:

```cryo
import std::fmt;

/// A value that the program is set up with.
macro ![setting(help: string)];

![setting("the most players in a game")]
const PLAYERS: i32 = 8;

![setting("how often the world is saved, in seconds")]
mut save_every: i64 = 60;

type struct Window {
    title: string;
    ![setting("how wide the window is")]
    const WIDTH: i32 = 1280;
}

function main() -> i32 {
    #for (setting in constants_with(![setting])) {
        fmt::println(f"{setting.name} = {$setting}: {setting.get(![setting]).help}");
    }
    return 0;
}
```

This prints:

```text
PLAYERS = 8: the most players in a game
save_every = 60: how often the world is saved, in seconds
WIDTH = 1280: how wide the window is
```

`is_mutable()` says whether it is declared `mut`. Only such a one may be assigned to, so code that changes what it finds asks first:

```cryo
macro ![setting(help: string)];

![setting("the most players in a game")]
const PLAYERS: i32 = 8;

![setting("how often the world is saved, in seconds")]
mut save_every: i32 = 60;

/// Gives every setting that may change the value `to`.
function set_all(to: i32) -> void {
    #for (setting in constants_with(![setting])) {
        #if (setting.is_mutable()) { $setting = to; }
    }
}

function main() -> i32 {
    set_all(5);
    return save_every + PLAYERS - 13;
}
```

The `type` of one that is declared without a type is its value's. Where that value is worked out by the code that asks, it is not known yet, and is refused (`E0650`): write the type.

**It is always the whole list.** Code that asks waits until all other code that is made while compiling is there, wherever in the program it is written: a function that a `#for`, a macro or another attribute declares is found like any other. The code that asks runs last, so it cannot add to what it asked for. A declaration that would have been in a list after code has read it is refused (`E0654`), at the declaration and with a note where the list was read:

```cryo
macro ![command];

![command]
function greet() -> i32 { return 1; }

#for (each in functions_with(![command])) {
    ![command]
    function ($"again_" + each.name)() -> i32 { return $each(); }   // error[E0654]: `again_greet` is given the attribute `![command]` after code that ran has read which declarations have it
}
```

Leave the attribute off what is made from the list, or give it another one. Two pieces of code may each ask for one attribute and declare something with another; where each adds to what the other one asks for, no order gives both the whole list, and that is refused too.

### 16.9 Warnings and Their Levels

`![deprecated]` on a declaration, a field or an enum variant says that a program should not use it any more. Each place that names it is warned of (`W0028`), with what the attribute says and where it is written:

```cryo
![deprecated("use `load`")]
function read_all(path: string) -> i32 { return load(path); }

function load(path: string) -> i32 { return path.length() as i32; }

function main() -> i32 {
    return read_all("") - load("");     // warning[W0028]: function `read_all` is deprecated: use `load`
}
```

Among several functions with one name, only a call of the one that has the attribute is warned of. An `import` is not, nor is a use inside something that is deprecated itself, such as a method of a deprecated type. Code of another package is warned of when that package is built.

Every warning has a code, which its message starts with. Three attributes say how the warnings they name are reported in what they are written on:

| Attribute         | What becomes of the warning                                                    |
| ----------------- | ------------------------------------------------------------------------------ |
| `![allow(W0028)]` | Nothing is said, and `-Werror` does not count it.                              |
| `![warn(W0028)]`  | It is a warning, where an attribute around this one says otherwise.            |
| `![deny(W0028)]`  | It is an error, and says which attribute makes it one.                         |

They stand on a declaration, on a block, or on the `namespace` line for the whole file, and the innermost one that names the warning decides. Each names one code or several, and may say why:

```cryo
![deny(W0001, W0017)]
namespace Parser;

![allow(W0028, reason = "kept for programs of the first version")]
function first_version() -> i32 { return old_total(); }

![deprecated]
function old_total() -> i32 { return 0; }

function main() -> i32 {
    ![allow(W0001)] {
        const unused: i32 = 1;
    }
    return first_version();
}
```

What a macro pastes is first held to what is written around the macro, and then to what is written around its call. `-Werror` and `-Werror=W0028` ([section 24](#24-command-line-interface)) make errors of the warnings that are left, those under `![warn]` too. A name that is not the code of a warning is refused (`E0152`), the code of an error too: no attribute changes an error.

---

## 17. Foreign Function Interface

Cryo follows the platform C ABI and uses an LLVM backend, so calling C from Cryo and Cryo from C is straightforward.

### 17.1 Extern Blocks

Declare C function signatures with Cryo syntax inside an `extern "C"` block. The compiler trusts the declarations and the linker resolves the symbols.

```cryo
extern "C" {
    function puts(s: string) -> int;
    function atoi(s: string) -> int;
}
```

A standalone extern is also valid:

```cryo
extern function exit(code: int) -> void;
```

It is the programmer's responsibility to ensure the Cryo signature matches the C signature; the compiler cannot verify this across the language boundary.

Two extern blocks may declare one C symbol; a call binds the declaration its name reaches. When they give it signatures C passes differently, at most one can match the C definition, so each such declaration in the package being built is warned about (`W0011`), with the help naming another declaration of the symbol that differs; a function a header import declares is reported at the `extern module` statement that imports it. C sees representations, not names: every pointer is one pointer whatever it points at (a `string`, a borrow and a function value are pointers there too), an integer or floating type is its width, and a record passed by value is its fields in order, so a header's `char*` against another binding's `u8*`, or the same header imported in two modules (whose records are two types, one per import), is not a clash, while `i32` against `i64` is. The clash is judged once every module's declarations are known, so the same declarations are reported, in the order they are written, whatever order the modules are compiled in. Two declarations C sees as the same say nothing.

C's `long` and `unsigned long` are 64 bits on Linux and 32 on Windows, so no fixed-width integer spells them on both. `std::ffi::libc` declares `CLong` and `CUnsignedLong`, a type alias per target, and writes every binding whose C header says `long` with them: `libc::lround(value: f64) -> CLong`. A result is an `i32` on Windows and an `i64` on Linux, and widens implicitly into an `i64`.

A function declared in an `extern` block is a top-level declaration of the
module that holds the block, with the top-level visibility default: it is
public - importable as `import ffi::libc::{ puts }` and nameable as
`libc::puts` - unless written `private function`, which keeps it to that
module, or `internal function`, which keeps it to its package. `public
function` says the default outright.

A visibility written before the block is the visibility of every function
and imported global in it that writes none, so a block of public bindings is
marked once. One written on the function or global itself decides its own:

```cryo
public extern "C" {
    function strlen(s: u8*) -> u64;            // public, from the block
    private function strerror(code: i32) -> u8*; // private: its own keyword
}
```

An `extern` block also declares **imported globals** — variables whose storage
belongs to the library being linked:

```cryo
extern "C" {
    function gv_bump() -> void;
    mut  gv_counter: i32;      // read and written through the C library's storage
    const gv_name:   u8*;
}
```

The type is required and an initializer is rejected. There is nothing to infer a
type from, and an initializer would *define* the symbol here, colliding with the
library that already defines it.

`mut` and `const` describe what **Cryo** may do with the binding, not what the
library may. A `const` imported global is not assumed to hold still: the owning
library may change the value at any time, so the compiler never treats a read of
one as foldable.

Use **`![symbol("name")]`** when the C symbol is not a valid Cryo identifier —
for instance when it collides with a keyword:

```cryo
extern "C" {
    ![symbol("type")]
    mut type_: i32;
}
```

An imported global is reached like any other: bare inside its own module, and
qualified (`Binding::gv_counter`) from outside. It takes a visibility as an
imported function does: `private mut gv_counter: i32;` keeps it to its module.

### 17.2 C Header Import

For larger C libraries, transcribing every signature by hand is error-prone. Cryo can import a C header directly. The compiler drives **libclang** (Clang's stable C API), which parses the header and generates Cryo declarations for the functions **and the structs, unions, enums, and typedefs** it finds.

```c
// src/my_header.h
typedef struct Point { int x; int y; } Point;
```

```cryo
// src/main.cryo
namespace Main;

import std::fmt;

extern module c := "C" {
    #include <ctype.h>       // angle: system include search path
    #include "./my_header.h" // quoted: relative to this source file
}

function main() -> int {
    const upper: i32 = c::toupper(97);
    // Imported C types are reached through the alias too:
    const p: c::Point = c::Point { x: 1 as i32, y: 2 as i32 };
    fmt::println(f"{upper as char} {p.x + p.y}");
    return 0;
}
```

Each `#include` takes either an angle-bracketed name (`<stdio.h>`, resolved on the C preprocessor's system include search path) or a quoted path (`"./my_header.h"`, resolved relative to the importing file) - exactly as in C. The identifier after `extern module` (`c` here) introduces a namespace into which the imported declarations are placed; access both functions and types with `::` (`c::printf`, `c::Point`) to prevent collisions between C and Cryo names. Only declarations from the named header(s) are imported - types pulled in transitively from system headers (`size_t`, `int32_t`, ...) are resolved to their Cryo primitive directly rather than re-emitted. An angle-bracketed name imports the declarations written in that header itself and in each system header it includes directly, one level down, since a C library commonly declares a header's interface in such a file: `#include <math.h>` binds `c::sqrt` whether the C library declares it in `<math.h>` or in a header `<math.h>` includes. A system header included any deeper is filtered: `#include <ctype.h>` binds `c::toupper`, but not a `size_t` that `<ctype.h>` reaches only through a header two levels down. The headers of one block are read together, as one C file that includes them in the order written: a declaration two of them reach, such as a typedef `<stdio.h>` and `<stdlib.h>` both include, is bound once.

A header is read for the target of the program, as its C compiler would: a `long` has 4 bytes for Windows and 8 for Linux, wherever the program is built. The headers of another system's C library are those of the C compiler that [links for it](#239-target-files), or that `CRYO_CC` names. Without one a header that includes none of them is still read, and any other is refused; those of this machine never stand in for them.

A header that cannot be read is refused at the import (`E0806`, "imported here"): a quoted path naming no file, an angle-bracketed name with a character other than letters, digits and `. _ / + -`, a header libclang cannot parse at all, and one it reports an error for - an `#include` inside it that it cannot find, a declaration it cannot parse - the last with libclang's own report in the message. Nothing is bound from a block with such an error in any of its headers, even one libclang recovered from, since what it recovers with binds wrong types.

Type mapping: C's plain `char` is an `i8` for every target, also for ARM64, where C gives it no sign; a C `struct` becomes a `![repr(c)]` `type struct` and a named C `union` a native `type union` (one field per member, accessed directly); a tag that the header declares but never defines - the opaque-handle idiom, and any tag completed only on another platform - becomes a zero-field opaque record, usable through a pointer exactly as in C; a named `enum` becomes a `type enum` with its explicit discriminant values; an **anonymous** `enum` (which has no nameable type - its constants are plain integers in C) contributes one alias-namespaced `const` per constant (`enum { LO = 1, HI = 2 }` -> `c::LO`, `c::HI`); a `typedef` becomes a `type alias`; function-pointer parameters/fields map to Cryo `(Args) -> Ret`. Imported types and constants are namespaced under the alias only (`c::Point`, `c::LO`), never the global namespace.

Some C constructs have no first-class Cryo equivalent, so they are translated to **layout-faithful opaque storage** - a struct of that type round-trips by value over the FFI boundary (correct size and alignment, verifiable with `static_assert`; see [section 17.5](#175-compile-time-layout-assertions-static_assert)) but offers no member access to that part: a **bitfield run** (adjacent `unsigned x : 3` fields share a storage unit) collapses to one blob field; a C11 **anonymous struct/union member** (`union { ... };` with no field name) becomes an aligned blob field named `_anon0`, `_anon1`, ...; and a field whose type is an inline **anonymous struct/union** likewise maps to a blob rather than a pointer. Each such approximation is reported (see below).

A function's array parameter is imported as the pointer C passes for it: `unsigned short state[3]` as `mut u16*`, `const char text[8]` as `i8*`, `const char *const words[]` as `(i8*)*`.

Object-like `#define` constants are imported too, each as an alias-namespaced `const` with an inferred type: a **numeric** literal (`#define MAX_LEN 256` -> `c::MAX_LEN: i32`; hex, octal, negative, and floating-point are supported, an integer typed by C's rule for its literal: the first of its types that holds the value, so a decimal literal without `u` stays signed, a hexadecimal or octal one past `int` is unsigned (`0xFD2FB528` -> `u32`), and an `ll` suffix makes it 64 bits whatever its value (`5ull` -> `u64`); a lone `l` is read as no suffix, since `long` is 32 bits on Windows and 64 elsewhere); a **string** literal (`#define NAME "cryo"` -> `c::NAME: string`, with C escape sequences decoded); and a **character** literal (`#define TAB '\t'` -> `c::TAB: char` carrying the code point).

A body that is not a bare literal is **constant-folded by clang** and bound to the value it computes. That covers the shape most current C APIs use for flags, where a macro's body is another macro's invocation pinning the constant's width (`#define SDL_INIT_VIDEO SDL_UINT32_C(0x20)`), as well as ordinary constant arithmetic (`#define AREA (W * H)`). So is integer arithmetic over literals, which has C's type: `#define SIZE_UNKNOWN (0ULL - 1)` binds as `u64` with the value 2^64 - 1, not as an `i32` -1. The **width** and signedness the C expression has are the ones bound: `SDL_UINT64_C(0x10000000)` binds as `u64` even though its value would fit `u32`, because an API that ORs it into a 64-bit field needs it to.

Macros that still can't be bound - **function-like** macros (`#define SQUARE(x) ...`), valueless guards (`#define HEADER_H`), and bodies that are not constant expressions (`#define NOW time(0)`) - are reported rather than silently dropped. So is a floating constant, written or folded, whose value is an infinity or a NaN (`#define BIG (1e300 * 1e300)`): no float literal spells one, so naming it is refused rather than given another value.

Macros are taken from **any header the import pulled in**, not only the file named in the `#include` line: a library's entry header is typically an umbrella of `#include`s that defines nothing itself. The compiler's own predefined macros (`__STDC__` and friends) live in no header and are excluded, and so are the macros of system headers, but for the ones an angle-bracketed `#include` binds.

A header's `extern` **globals** bind as [imported globals](#171-extern-blocks) under the alias (`extern int errno_value;` -> `c::errno_value`), including the loader idiom of exposing each entry point as a global function pointer. A `static` global is skipped and reported: it has no symbol outside the translation unit that defines it.

Every construct that is skipped or approximated is recorded and printed as a per-block **translation report** under `--debug` or `--log=bindgen=info` (`[skip]` for an unbound construct, `[approx]` for a layout-only binding), so nothing is lost silently.

To import only a header's function prototypes - suppressing all struct/enum/typedef emission - apply the **`![functions_only]`** directive to the extern-module block. It is valid only on a C-import extern module:

```c
// src/api.h
typedef struct { int level; } Settings;   // skipped under functions_only
int scale(int level);
```

```cryo
// src/main.cryo
![functions_only]
extern module c := "C" {
    #include "./api.h"   // binds c::scale; the header's types are skipped
}

function main() -> i32 {
    return 0;
}
```

A prototype that names one of the skipped types is still bound, through the type's C layout: a pointer to a record as `void*`, a record by value as storage of its size and alignment, an enum as the integer type C gives it.

An aliased import block holds **only** `#include` directives, never Cryo declarations; conversely, a plain `extern "C"` block (section 17.1) holds **only** hand-written Cryo signatures, never `#include`. Don't also hand-declare a symbol that an imported header already defines (e.g. `puts` from `<stdio.h>`) - reach it through the alias (`c::puts`) instead.

### 17.3 Calling Cryo from C

Cryo emits each declaration under its [mangled symbol name](../compiler/docs/cryo-mangling-spec.md). To make a function callable from C, apply **`![no_mangle]`** to its definition: it then ships under its bare declared identifier, which your C header declares directly.

```cryo
![no_mangle]
function cryo_add(a: i32, b: i32) -> i32 { return a + b; }
// emits `cryo_add` (not the mangled `C$…` symbol); C sees `int cryo_add(int, int);`
```

Use **`![symbol("name")]`** instead when the exported name must differ from the Cryo identifier. The older approach - a thin wrapper inside an `extern "C"` block that forwards to the mangled function, declared in C under the wrapper's mangled symbol - still works and is the only option when you cannot annotate the definition itself (e.g. exporting a stdlib function you don't own).

A link name belongs to one definition. Two functions or methods of a program given the same one - two overloads under `![no_mangle]`, two `![symbol]` directives with one string, or a function named `main` this way beside the program's own - are refused, since a call of either would run only one of them:

```cryo
![no_mangle]
function area(side: i32) -> i32 { return side * side; }

![no_mangle]
function area(radius: f64) -> f64 { return 3.14159 * radius * radius; }   // error[E0253]
```

So is a directive on a method of a generic type, once the program compiles the method for more than one instance. A generic function takes no `![no_mangle]` and no `![symbol]` (`E0151`): each instance is a function of its own, linked under its mangled name, and one name is one function's. The program's `main` is linked as `main`, or, where it may be unwound, as `__cryo_user_main` with a `main` that calls it; both names are the program's own `main`'s, so no other definition takes them. A declaration with no body names a function defined elsewhere and clashes with nothing. A [`![weak]`](#16-directives-and-attributes) definition is not refused beside one in another module, which replaces it. The two have one signature, since the callers of one call the other; a replacement of another type is refused (`E0253`).

### 17.4 Function-pointer callbacks

Many C APIs take a function pointer (`qsort`, event loops, AST visitors). Declare the parameter with Cryo's function-pointer type `(Args) -> Ret` and pass a **named Cryo function by its bare name** - taking the address is implicit, no `&`:

```cryo
extern "C" {
    function qsort(base: void*, nmemb: u64, size: u64,
                   compar: (const void*, const void*) -> i32) -> void;
}

function cmp_i32(a: const void*, b: const void*) -> i32 {
    const pa: i32* = a as i32*;
    const pb: i32* = b as i32*;
    return *pa - *pb;
}

// qsort(&arr[0] as void*, n, 4, cmp_i32);   // sorts in place via the callback
```

The callback must be a **bare function pointer** - a named function or a non-capturing lambda. A capturing closure is *not* C-compatible: a C function pointer has no environment slot. Thread per-call state through an explicit `void*` client-data parameter instead (the standard C idiom, e.g. libclang's `clang_visitChildren(cursor, visitor, client_data)`):

```cryo
extern "C" {
    function with_each(items: void*, n: u64,
                       visit: (void*, void*) -> i32, client: void*) -> void;
}
```

Where a C API documents an *optional* callback, a typed `null` is a valid value: pass `null` and guard the call site with `f == null`.

### 17.5 Compile-time layout assertions (`static_assert`)

When binding a C library, a Cryo struct must match the C struct's layout exactly. `static_assert` checks a condition at compile time and fails the build (E0237) if it is false - so a binding can verify its own layout against the numbers the C side guarantees, rather than miscompiling silently.

```cryo
type struct Color { r: u8; g: u8; b: u8; a: u8; }

static_assert(sizeof(Color) == 4);
static_assert(alignof(Color) == 1);
static_assert(sizeof(Color) == 4, "Color must be 4 bytes to match the C ABI");
```

`static_assert` is a module-scope declaration: `static_assert(cond)` or `static_assert(cond, "message")`. It takes every condition that `#if` takes ([section 3.2](#32-choosing-code)). What is a compile-time integer in an array size ([section 2.4](#24-array-types)), with `sizeof(T)` and `alignof(T)` beside it, is worked out as a constant once layouts are computed; any other condition is code that runs while the program is compiled, with no `#` before it. A condition that is false is a compile error (E0237), and so is one that gives no `boolean` (E0200); a compile-time integer is taken too, and 0 is false. (It is a general feature, not FFI-only, but layout verification is its primary use.) A gate above it (`![target(linux)]`, [section 16.1](#161-recognised-attributes)) leaves it out for the other systems, with all it names; no other directive applies to it (`E0151`).

```cryo
const CAPACITY: i64 = 512;
type struct Grid { cells: [u8; CAPACITY]; }

static_assert(CAPACITY == 512, "the wire format fixes the capacity");
static_assert(sizeof(Grid) == CAPACITY);
```

```cryo
type struct Message { kind: u32; length: u32; body: u64; }

function room_for(messages: i64) -> i64 { return messages * sizeof(Message) as i64; }

static_assert(fields_of(Message).length() == 3, "the other end reads three fields");
static_assert(room_for(4) == 64, "four messages fill one block");
```

### 17.6 Loading a library while the program runs

A library named with `![link]` is one the program needs: the system loads it
before `main`. `std::ffi::library` loads one when the program asks, for a
library that may not be there or whose name is known only then:

```cryo
import std::ffi::library::{ Library, LibraryError };

function sum(a: i32, b: i32) -> Result<i32, LibraryError> {
    const library: Library = Library::open("plugin.dll")?;
    const add: (i32, i32) -> i32 = library.symbol("add")?;
    return Result::Ok(add(a, b));
}
```

`Library::open` takes a path, or a name alone, which is looked for where the
system keeps its libraries. `symbol<T>` finds what the library offers by a
name: `T` is a function type for a function and a pointer (`i32*`) for a
variable, and it is what the binding expects or is written,
`library.symbol::<() -> void>("start")`. A library says nothing of the types
behind its names, so `T` is believed. The error of either names the library or
the symbol and gives the system's reason:
``could not find the symbol `add`: the library offers no such name``.

The library is unloaded when its `Library` is dropped. What was found in it
must not be used after that.

---

## 18. Asynchronous Programming

Cryo supports `async` / `await` as a first-class language feature. An `async` function is compiled into a state machine: its body is split at every suspension point, the values that must survive a suspension become fields of a generated struct, and calling the function builds that struct instead of running the body. Nothing runs until the resulting future is polled.

The model is **stackless**. A future is an ordinary struct with no hidden heap allocation, no separate stack, and no runtime machinery of its own - `async` is a compile-time transformation, and the executor that drives futures is an ordinary library (`std::future`), not part of the language.

This section describes the surface. For how the lowering and the runtime are built - and why there is no pinning type - see [`compiler/docs/async-internals.md`](../compiler/docs/async-internals.md).

### 18.1 Async Functions

`async` before `function` makes the function asynchronous. The declared return type is the value the function eventually produces, **not** the future:

```cryo
async function ready_value(n: i64) -> i64 {
    return n;
}

async function add_later(a: i64, b: i64) -> i64 {
    const base: i64 = await ready_value(a);
    return base + b;
}
```

`add_later(1, 2)` returns a future whose output is `i64`. The body has not begun.

An `async` function may return `void`, be generic, and be declared in any order relative to its callers:

```cryo
import std::collections::str::{ Str };
import std::fmt;

async function log_it(message: Str) -> void {
    fmt::println(message);
}

async function first<T>(a: T, b: T) -> T {
    return a;
}
```

### 18.2 The `await` Operator

`await` suspends the enclosing `async` body until its operand - which must implement `Future` - completes, and evaluates to that future's output.

```cryo
async function add_later(a: i64, b: i64) -> i64 {
    return a + b;
}

async function three() -> i64 {
    const n: i64 = await add_later(1, 2);
    return n;
}
```

`await` is an ordinary prefix operator and may appear **anywhere an expression may appear**: in a condition, a loop body, an operand of a larger expression, a `match` subject, a `match` arm body, and a `match` arm guard.

```cryo
import std::collections::array::{ Array };

type enum Status {
    Clean;
    Dirty(i64);
}

/// Numbers to drain, in reverse order of `pop`.
type struct Queue {
    items: Array<i64>;

    async has_more(&this) -> boolean { return !this.items.is_empty(); }

    async pop(mut &this) -> i64 { return this.items.pop().unwrap(); }

    async status(&this) -> Status { return Status::Clean; }

    async can_retry(&this) -> boolean { return false; }
}

async function drain(mut q: Queue) -> i64 {
    mut total: i64 = 0;
    while (await q.has_more()) {
        total = total + (await q.pop()) * 2;
    }
    match (await q.status()) {
        Status::Clean          => { return total; }
        Status::Dirty(n) if await q.can_retry() => { return total - n; }
        _                      => { return 0; }
    }
}
```

`await` is only legal inside an `async` function or method. Using it elsewhere - an ordinary function or method, a global's initializer, or a lambda's body, which is a function of its own even when the lambda is written in an `async` body - is an error at the `await` (`E0600`).

### 18.3 The `Future` Trait

`await` is defined in terms of one trait, from `std::future`:

```cryo
import std::future::poll::{ Poll };
import std::future::waker::{ Context };

type trait Future {
    type Output;
    poll(mut &this, cx: Context*) -> Poll<This::Output>;
}
```

| Type      | Meaning                                                                                        |
| --------- | ---------------------------------------------------------------------------------------------- |
| `Poll<T>` | `Poll::Ready(T)` or `Poll::Pending`. Helpers: `is_pending()`, `is_ready()`, `into_ready()`.    |
| `Context` | The poll context. `cx.waker()` yields the `Waker` to register for a wake-up.                   |
| `Waker`   | A handle that reschedules the task. `Waker::noop()` is the no-op waker used by simple drivers. |

`poll` returns `Poll::Pending` only after arranging for `cx.waker()` to be invoked when progress becomes possible; a future that returns `Pending` without registering a waker will never be polled again by a real executor.

The bound is written `Future<T>`, which binds the associated `Output` positionally (see [section 10.5](#105-associated-types)):

```cryo
import std::future;
import std::future::traits::{ Future };

function drive<F, R>(fut: F) -> R where F: Future<R> {
    return future::block_on(fut);
}
```

Hand-written futures are ordinary types implementing the trait, and are indistinguishable to `await` from compiler-generated ones:

```cryo
import std::future::poll::{ Poll };
import std::future::traits::{ Future };
import std::future::waker::{ Context };

type struct Countdown {
    n: i64;
    total: i64;
}

implement trait Future for struct Countdown {
    type Output = i64;

    poll(mut &this, cx: Context*) -> Poll<i64> {
        if (this.n == 0) { return Poll::Ready(this.total); }
        this.n = this.n - 1;
        cx.waker().wake();
        return Poll::Pending;
    }
}
```

### 18.4 How an Async Function Is Compiled

Each `async` function generates one struct - the state machine - plus a `Future` implementation for it. The original function becomes a constructor returning that struct.

- A `state` field records which suspension point to resume at. Each poll dispatches on it and re-enters there.
- Every local and parameter that a suspension finds in use becomes a field: one that a later step reads, one with a destructor that has not run, and one whose address was taken - by `&`, as a slice or as the receiver of a method - until its scope ends, since whoever has the address may use it. Any other stays an ordinary stack local. Two that are never in use at the same suspension may share the storage of one field.
- A local is released where its scope ends - the end of its block, or a `break`, `continue` or `return` that leaves it - latest declared first, exactly as in a function that never suspends ([section 15.2](#152-the-drop-trait)). An `await` in between does not move the release.
- Every awaited sub-future is stored in a field and polled from the resuming state.
- `Poll::Pending` from a sub-future records the state and returns `Pending`; the next poll resumes at that state.

Two consequences are worth stating because they are guarantees, not implementation details:

- **No hidden allocation.** The state machine is a value type. Its size is known at compile time, and a future is only heap-allocated if you put it somewhere that allocates (spawning it as a task, for example).
- **A future may be moved until it is first polled, and not after.** Before its first poll nothing in it has run, so it is built, returned, stored in a struct and handed to an executor as any value is. From its first poll on it may hold addresses of its own fields: its body may take the address of a local, and a future it awaits is polled where it lies in it. Moving a future that has been polled is therefore an error, `E0459`. There is no pinning type; a driver that polls by hand keeps the future where it is until it is done with it, as `block_on` and `Executor` do.

### 18.5 Async Methods

`async` applies to methods in `type struct` and `implement` blocks, with any receiver form:

```cryo
type struct Counter {
    base: i64;

    async bump(&this, n: i64) -> i64 {
        const step: i64 = await tick();
        return this.base + n + step;
    }

    async consume(this) -> i64 {
        return this.base;
    }

    static async make(n: i64) -> Counter {
        return Counter { base: n };
    }
}

async function tick() -> i64 {
    return 1;
}
```

A `&this` / `mut &this` receiver stays borrowed for the whole operation, including across suspensions: a method may read and write through `this` after an `await` exactly as it does before one. The future may be awaited where the method is called or kept and awaited later, and the receiver may be a temporary where the call is awaited at once, since a temporary lives until its statement ends. A future kept past that end would point into a released temporary, and is refused (`E0460`).

### 18.6 Async Trait Methods

A trait method may be `async`, with or without a default body:

```cryo
import std::collections::array::{ Array };

type trait Source {
    async next_chunk(mut &this) -> Array<u8>;

    /// A default body, written once over `next_chunk`.
    async two_chunks_length(mut &this) -> i64 {
        const first: Array<u8> = await this.next_chunk();
        const second: Array<u8> = await this.next_chunk();
        return first.length() + second.length();
    }
}
```

Each implementation's `async` method lowers to its own state machine, so two implementors return two *different* concrete future types while the trait declares one signature. This is expressed with an implicit associated type: `async next_chunk(...) -> Array<u8>` declares an associated future type and returns it, and each `implement trait` block binds that associated type to its own generated future. Default bodies are instantiated per implementation and may be overridden.

A generic consumer needs only the trait bound. The future's own bound is implied by the trait and is never respelled at the use site, as with the standard library's `AsyncRead`:

```cryo
import std::collections::string::{ String };
import std::io::error::{ IoError };
import std::io::traits::{ AsyncRead };

async function first_line<S>(mut s: S) -> Result<String, IoError>
where S: AsyncRead {
    return await s.read_line(1024);
}
```

### 18.7 Restrictions

The rules below keep a future from holding, across a suspension, an address of something that may be gone when it resumes. That a future stays in place once it is polled is a rule of its own ([section 18.4](#184-how-an-async-function-is-compiled)).

| Rule                                                                                                                                                                       | Diagnostic |
| -------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------- |
| A reference may not be held live across an `await`. Owned values are unrestricted.                                                                                         | `E0455`    |
| A closure that borrows what it captures (one written without `move` that captures a value that is not `Copy`) may not be held live across an `await`; a `move` closure may. | `E0455`    |
| An `async` function may not await itself, directly or transitively - the state machine would contain itself and have no finite size. Rewrite the recursion as a loop.      | `E0600`    |
| There are no `async` fields.                                                                                                                                               | `E0364`    |

An `await` may stand in any block of an `async` body, an `unsafe` block and an arm of a `static match` among them, and so may a `break` or `continue` that leaves or repeats a loop that awaits.

The first rule is for a reference the body itself binds. A parameter that is a reference is the caller's, who keeps what it leads to for as long as the future is in use, and may be read after an `await`. The address of a local may be kept as a pointer, and an address or a slice of one may be handed to a future the body awaits: the local is a field of the future ([section 18.4](#184-how-an-async-function-is-compiled)), so it stays where it is until the body ends.

```cryo
import std::collections::array::{ Array };
import std::core::slice::{ Slice };

async function tick() -> i64 {
    return 1;
}

async function sum(values: &Slice<i64>) -> i64 {
    mut total: i64 = await tick();
    for (mut i: i64 = 0; i < values.length() as i64; i++) {
        total += values[i];
    }
    return total;
}

async function good(n: i64, values: Array<i64>) -> i64 {
    const p: i64* = &n;                                // the address of a local of this future
    const total: i64 = await sum(values.as_slice());   // a slice of another
    return *p + total;
}

async function bad(values: &Array<i64>) -> i64 {
    const first: &i64 = &values[0];
    const step: i64 = await tick();
    return *first + step;                              // error[E0455]: `first` is held across the `await`
}
```

Reading the value out before the `await` is always available. The standard library's async I/O goes further: an operation that needs a buffer *owns* the buffer for the duration and hands it back on completion, rather than borrowing one from the caller's frame.

### 18.8 `async function main`

`main` may be declared `async`:

```cryo
import std::future;

async function answer() -> i32 {
    return 42;
}

async function main() -> i32 {
    const value: i32 = await answer();
    return value - 42;
}
```

The compiler renames the asynchronous body out of the entry-point slot and synthesises a synchronous `main` in its place that creates an `Executor` scoped to the entry point, drives the body to completion on it, and tears the runtime down at exit. Arguments and the environment are read through `std::env`, as from a synchronous `main`.

Its signature follows [the rules for `main`](#261-program-startup): no parameters, and `-> i32` or `-> void` (a `void` one exits with 0). A generic `main`, one with parameters, or any other return type, is an error (`E0365`).

### 18.9 Driving Futures

A future does nothing until something polls it. `std::future` provides two drivers.

**`block_on`** runs a single future to completion on the calling thread, polling in a loop with a no-op waker. It has no reactor, so it suits compute-only futures that make progress on every poll:

```cryo
import std::future;

async function add_later(a: i64, b: i64) -> i64 {
    return a + b;
}

function main() -> i32 {
    const n: i64 = future::block_on(add_later(1, 2));
    return (n - 3) as i32;
}
```

**`Executor`** is the real runtime: a worker pool with a ready queue, a reactor for I/O and timer readiness, a blocking pool for work no reactor can drive, and `catch_unwind` isolation at the poll boundary so one panicking task cannot take down a worker. Under `--panic=unwind` a task that panics writes the same `panicked at <file>:<line>:<column> in <function>: <message>` report a thread's caught panic writes, and its handle is awaited or joined as `Err(JoinError::Panicked(info))`.

The blocking pool exists because readiness is not universal. `getaddrinfo` has no non-blocking form on either platform, and a regular file is always "ready" as far as `epoll` is concerned, so neither can be parked on the reactor. Calling one directly inside a `poll` stalls a worker for its whole duration — on a single-threaded executor, the whole runtime. `std::future::blocking` runs such calls on threads nobody polls on and fires a `Waker` when they finish; `dns::Resolve` and `AsyncFile` use it, so an `async` name lookup or file read costs a worker nothing while it waits.

A task hands its own blocking work - a closure - to the pool with `Task::spawn_blocking(work)`, and awaits the `JoinHandle` it returns for the closure's result.

The pool creates threads only on demand and only when none is idle, so its ceiling costs nothing until the work arrives; jobs beyond it queue. Because one pool serves every offloading caller in an executor, that ceiling has to cover their combined in-flight count — a caller that holds one job while waiting on a second deadlocks against a ceiling too low to run both. The default is deliberately generous; `Executor::with_threads_and_blocking` overrides it.

```cryo
import std::future::executor::{ Executor, JoinError, JoinHandle };

async function work(n: i64) -> i64 {
    return n * 10;
}

function main() -> i32 {
    mut ex: Executor = Executor::new();

    mut h1: JoinHandle<i64> = ex.spawn(work(1));
    mut h2: JoinHandle<i64> = ex.spawn(work(2));

    const a: Result<i64, JoinError> = h1.join();
    const b: Result<i64, JoinError> = h2.join();
    return 0;
}
```

Inside a task - an `async function main`, or any future an executor drives - `Task::spawn` starts another future on the executor polling the caller, and the task awaits the handle rather than blocking a worker on `join`. Each worker records its executor for the thread, which is where `Task::spawn` finds it; on any other thread there is no executor to find, and the call panics at its own place.

A spawned task runs beside whatever spawned it, and any worker may poll it, so `Executor::spawn`, `spawn_detached` and `Task::spawn` take a future that is `Send` and whose output is `Send` (**E0306**): one that is given an `Rc`, or holds one across an `await`, is refused. The root given to `block_on`, and an `async function main`, need not be: the thread that starts it waits for its end.

```cryo
import std::future;
import std::future::{ JoinHandle, Task };

async function work(n: i64) -> i64 {
    return n * 10;
}

async function main() -> i32 {
    const first: JoinHandle<i64> = Task::spawn(work(1));
    const second: JoinHandle<i64> = Task::spawn(work(2));
    const a: i64 = (await first).unwrap();
    const b: i64 = (await second).unwrap();
    return (a + b - 30) as i32;
}
```

| Operation                                   | Meaning                                                                  |
| ------------------------------------------- | ------------------------------------------------------------------------ |
| `Executor::new()`                           | Create a runtime with a default worker pool and its reactor.             |
| `Executor::with_threads(n)`                 | Same, with exactly `n` worker threads (clamped to >= 1).                 |
| `Executor::with_threads_and_blocking(n, m)` | Same, and cap the blocking pool at `m` threads instead of the default.   |
| `ex.spawn(fut)`                             | Schedule `fut` as an independent task; returns a `JoinHandle<T>`.        |
| `ex.block_on(fut)`                          | Drive one future to completion on this executor and return its output.   |
| `Task::spawn(fut)`                          | From inside a task, schedule `fut` on the executor polling it.           |
| `Task::spawn_blocking(work)`                | From inside a task, run the closure `work` on the blocking pool.         |
| `h.join()`                                  | Block the thread until the task finishes; `Ok` its output, or `Err` why. |
| `await h`                                   | The same `Result`, parking only the awaiting task.                       |
| `h.abort()`                                 | Cancel the task.                                                         |
| `h.detach()`                                | Let the task run without holding the handle. Dropping a handle detaches. |

`Executor` implements `Drop`, so an executor held in a local tears its runtime down at the end of that scope; join the work you care about before then. Timer and I/O futures require an executor's reactor, so they cannot be driven by the plain `block_on`.

### 18.10 Timers and Combinators

`Sleep` completes after a delay, using the reactor's deadline chain rather than blocking a thread:

```cryo
import std::future::timer::{ Sleep };
import std::time::clock::{ Instant };
import std::time::duration::{ Duration };

async function pause(deadline: Instant) -> void {
    await Sleep::new(Duration::from_milliseconds(50));
    await Sleep::until(deadline);
}
```

The `Futures` namespace composes futures. Each takes two futures and nests for higher arities:

| Combinator                          | Behaviour                                                                     |
| ----------------------------------- | ----------------------------------------------------------------------------- |
| `Futures::join(a, b)`               | Completes when both complete; yields both outputs, a `Pair` with `a`'s first. |
| `Futures::try_join(a, b)`           | Completes on the first error, abandoning the sibling; otherwise both outputs. |
| `Futures::select(a, b)`             | Completes with whichever finishes first; the loser is dropped.                |
| `Futures::timeout(dur, fut)`        | `fut`'s output, or `Elapsed` if the deadline passes first.                    |
| `Futures::timeout_at(instant, fut)` | The same against an absolute deadline.                                        |

The duration comes first, so the deadline reads before the work it bounds:

```cryo
import std::collections::str::{ Str };
import std::future::combinator::{ Futures };
import std::time::duration::{ Duration };

async function fetch(url: Str) -> i32 {
    return 200;
}

async function status(url: Str) -> i32 {
    match (await Futures::timeout(Duration::from_seconds(5), fetch(url))) {
        Result::Ok(code) => { return code; }
        Result::Err(_)   => { return 0; }   // timed out
    }
}
```

### 18.11 Cancellation

Cancellation is **a plain drop**. There is no cancellation token and no separate cancel operation: dropping a future before it completes cancels the operation it represents, and the future's `Drop` releases whatever it holds - deregistering a waker from the reactor, disarming a timer, closing a socket it owns. This is why `select` cancels its loser and `timeout` cancels its victim simply by releasing them, and why `Executor::drop` cancels tasks still parked.

An `async` function's future given up at an `await` releases what its body holds there as a `return` at that `await` would, latest declared first.

Because a future owns the resources of an in-flight operation, cancellation is complete by construction: there is no window in which a cancelled read is still writing into a buffer someone else now owns.

### 18.12 Async I/O

`std::net` is asynchronous. The reactor is `epoll` on Linux and IOCP with `\Device\Afd` on Windows, presented through one interface.

A program awaits the sockets' `async` methods. `TcpListener::bind` leaves the listener non-blocking; `listener.accept()` takes the next connection, `TcpStream::connect(address)` makes one, `stream.read_some(limit)` reads what has arrived as an owned `Array<u8>` (empty once the peer closes its end), and `stream.write_all(bytes)` writes every byte of an owned `Array<u8>`. `UdpSocket` has `send_to(bytes, destination)` and `receive_from(limit)`, and once `connect` has pinned a peer `send(bytes)` and `receive(limit)`. What a method writes is taken owned and what it reads is handed back owned, because a borrowed slice cannot be held across a suspension (`E0455`).

```cryo
import std::collections::array::{ Array };
import std::io::error::{ IoError };
import std::net::socket::tcp::{ TcpListener, TcpStream };

async function echo(listener: TcpListener) -> Result<(), IoError> {
    mut server: TcpListener = listener;
    mut stream: TcpStream = (await server.accept())?;
    const request: Array<u8> = (await stream.read_some(4096))?;
    return await stream.write_all(request);
}
```

The methods are built on futures that **own the handle and the buffer** for the duration of the operation and hand both back on completion. That is what makes them sound rather than merely careful: a future may outlive the frame that made it, so a buffer identified by a pointer into the caller's frame would be written through a stale address. The futures (`TcpConnect`, `TcpAccept`, `TcpRead`, `TcpWrite`, the UDP ones and the TLS handshake, read and write) are internal to the standard library, and so are `TlsStream::from_parts` and the connector's and acceptor's step that hands back a handshake not yet run: a program awaits the methods, and naming one of these from another package is `E0353`.

A method's future can be raced or given a deadline like any other. Dropping it cancels the operation in flight: a read dropped by `Futures::timeout` releases its reactor registration, and the socket closes if the future owned it.

The `AsyncRead` and `AsyncWrite` traits ([section 18.6](#186-async-trait-methods)) abstract over transports, so protocol code is written once and runs over plain TCP or TLS:

```cryo
import std::collections::str::{ Str };
import std::io::error::{ IoError };
import std::io::traits::{ AsyncWrite };

async function greet<S>(mut conn: S) -> Result<(), IoError>
where S: AsyncWrite {
    conn.queue(Str::new("HELLO"))?;
    return await conn.send(Str::new("\r\n"));
}
```

**Files.** `std::fs::AsyncFile` is a file whose operations a task awaits. Each runs on the blocking pool (or at once, where no executor runs), so a slow disk holds up no other task. It has what `File` has - `open`, `create`, `open_with`, `seek`, `metadata`, `set_length`, `synchronize_all`, and `read_text`, `read_bytes`, `write_text`, `write_bytes` and `append_text` for a whole file - with `read_some`, `read_to_end` and `write_all` as a socket's, and it is an `AsyncTransport`, so a `BufferedStream` takes it. `AsyncFile::from(file)` takes over an open `File`, and `into_file()` gives it back.

```cryo
import std::fs::{ AsyncFile };
import std::io::error::{ IoError };

async function first_bytes(path: string) -> Result<i64, IoError> {
    mut file: AsyncFile = (await AsyncFile::open(path))?;
    return Result::Ok((await file.read_some(4096))?.length());
}
```

**A child's pipes.** `std::process` has `AsyncChildStdin`, `AsyncChildStdout` and `AsyncChildStderr`, each made from the pipe that a running child gives up, so a task talks with the child while it runs:

```cryo
import std::collections::array::{ Array };
import std::io::error::{ IoError };
import std::process::{ AsyncChildStdout, Child, Command, Stdio };

async function first_output(program: Str) -> Result<Array<u8>, IoError> {
    mut command: Command = Command::new(program);
    command.stdout(Stdio::Piped);
    mut child: Child = command.spawn()?;
    mut printed: AsyncChildStdout = AsyncChildStdout::from(child.stdout.take().unwrap());
    const bytes: Array<u8> = (await printed.read_some(4096))?;
    (await child.join())?;
    return Result::Ok(bytes);
}
```

A read of a file or a pipe that is given up, by a timeout say, loses nothing: what it was reading is given to the next read.

`TlsConnector::connect` and `TlsAcceptor::accept` are `async` and drive a TLS handshake without blocking: each `WANT_READ` / `WANT_WRITE` becomes a reactor registration rather than a spin, and the direction to wait on is taken from the TLS error code. The future either returns can be passed to `Futures::select` or `Futures::timeout`.

---

## 19. The Standard Library

The standard library is written entirely in Cryo and ships with the compiler as a single static library plus its sources. It is organised into a small `core` (no allocation, no I/O), a heap-allocation layer (`alloc`), a collection layer (`collections`), and a set of domain-specific modules. The complete top-level manifest with one-line descriptions lives in [`stdlib/lib.cryo`](../stdlib/lib.cryo).

### 19.1 The Prelude

The prelude is auto-imported into every Cryo source file. Currently:

| Module               | What it brings in                                                                                                     |
| -------------------- | --------------------------------------------------------------------------------------------------------------------- |
| `core::panic`        | `panic(message: string, loc: intrinsics::Location) -> never` (does not return; see §23.2, Panic strategies), `assert(condition, message)`, `unreachable()`, `todo()` |
| `core::option`       | `Option<T>` (`Some` / `None`) and its methods                                                                         |
| `core::result`       | `Result<T, E>` (`Ok` / `Err`) and its methods                                                                         |
| `core::primitives`   | Methods on built-in types (`(-5 as i32).abs()`, `(2.0).sqrt()`, `x.clamp(lo, hi)`, `char::is_digit`, ...)             |
| `core::variadic_arguments`      | `VariadicArguments`, the compiler-assigned type of a function's `args...` bucket                                                 |
| `core::common`       | `Error`, the trait every error implements (`Display` for the message, `Debug`, an optional `source`); the carriers of `std::error`, `ErrorReport` and `BoxedError`, are imported |
| `core::drop`, `core::marker`, `core::cmp`, `core::clone` | `Drop`, the marker traits (`Copy`, `Send`, `Sync`), `Eq` / `Ord` / `Ordering`, `Clone` |
| `collections::array` | `Array<T>`, the type `[T]` names                                                                                       |
| `collections::string`, `collections::str` | `String` (owned text), `Str` (a borrowed view of text; declared in `core::str`, and `collections::str` adds what gives a new `String`) and `Utf8Error` (what `from_utf8` refuses with; `String::from_utf8_lossy` reads any bytes, each one outside well-formed UTF-8 as U+FFFD) |
| `core::slice`        | `Slice<T>`, backing the for-in lowering over fixed-size arrays (`for (x in arr)` where `arr: [T; N]`)                 |
| `core::ops`          | `Range` / `RangeInclusive` / `RangeFrom` / `RangeTo` / `RangeFull`, backing range literals (`a..b` desugars to `Range::new`); `RangeBounds<T>`, implemented by all five forms (`RangeFull` for every `T`), answers each end as a `Bound<&T>` (`Included`, `Excluded`, `Unbounded`) |
| `core::iter`         | `Iterator`, the trait the for-in sugar drives the scrutinee through                                                   |
| `alloc::box`         | `Box<T>`                                                                                                              |
| `alloc::rc`          | `Rc<T>`                                                                                                               |

The prelude is deliberately small. Anything else is an explicit `import` - notably, `printf` and the `print` / `println` / `eprint` / `eprintln` family live in `std::fmt` and are **not** auto-imported, and neither are the compiler intrinsics (`malloc`, `free`, ...) in `std::core::intrinsics`.

`std::core` itself is not a prelude module: the prelude takes core's modules one by one, so a path through `core` (`core::mem::swap(...)`) reaches nothing in a file that does not import `std::core`, and `std::core::mem::swap(...)`, a path from the package root, always does. The `std::core` facade re-exports core's types and traits from their own modules, so one brace import names them: `import std::core::{ Ordering, TryFrom, NonNull };`. Its exports bind nothing in a file that does not import them.

Each module of the standard library offers its common names one level up, from its own facade, so a brace import of the module names them: `import std::sync::{ Atomic, Mutex };`, `import std::time::{ Duration, Instant };`, `import std::net::{ SocketAddress, TcpListener };`. The full path through the declaring module (`std::sync::mutex::{ Mutex }`) names the same declaration. Nothing is exported at the root of `std`: `import std::{ String };` is refused.

Several standard library types implement the operator traits (§10.6):

- `Duration`: `a + b`, `a - b`, `d * n` and `d / n` (`n: u64`). Each panics where its `checked_*` method answers `None`: a sum or product past the largest span, a difference below zero, a division by zero.
- `Instant`: `later - earlier` is the `Duration` between them, saturating at zero as `saturating_duration_since` does; `instant + duration` and `instant - duration` panic where `checked_add` and `checked_subtract` answer `None`.
- `HashSet` and `BTreeSet`: `a | b` (union), `a & b` (intersection), `a - b` (difference) and `a ^ b` (symmetric difference) build a new set of clones, leaving both operands as they were.
- `Path` and `PathBuf`: `path / segment` is `path.join(segment)`, so `project / "src" / "main.cryo"` builds a `PathBuf`. A segment carrying a root of its own replaces the path: `path / "/etc"` is `/etc`.
### 19.2 Module Map

| Module            | Highlights                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             |
| ----------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **`core`**        | The language foundations, which need no operating system, no allocator and no C library: beside what follows, `core::str`, `core::utf8`, `core::fmt`, `core::atomic`, `core::layout`, `core::allocator`, `core::math` and `core::target` declare what `collections`, `encoding`, `fmt`, `sync`, `alloc`, `math` and `target` give on. `Option<T>` and `Result<T, E>` with their combinators - beyond `map` / `and_then` / `or_else`, `filter`, `map_or`, `map_or_else`, `and`, `or`, `xor` and `zip` (both values as the tuple `(a, b)`), `unwrap_or_default`, `is_some_and` / `is_none_or` (`is_ok_and` / `is_err_and`), `inspect` (`inspect_err`), `expect_err`, and `flatten` on an `Option<Option<T>>` alone; a combinator that discards a value or an error releases it. `Slice<T>`, `NonNull<T>`, `Range<T>`, `RangeInclusive<T>`, `Ordering`. `Pair<A, B>`, two owned values as `first` and `second`, is the library's form of a two-value result with named members: a map's entries, `overflowing_add` and its kin, `u64::parse_radix_prefix`, `Futures::join` and `try_join`, `UdpSocket.receive_from`. Traits: `Copy`, `Drop`, `Clone`, `Default`, `Eq`, `Ord`, `Hash` (a reference hashes as what it refers to), `Borrow<Q>` (a value read as another form of itself that compares and hashes as it does, what a keyed collection's lookup takes: every type borrows as a reference to itself, and a `String` as its `Str`), `Iterator<Item>` (beyond the lazy adapters, `collect` builds any `FromIterator<T>` - an `Array`, a `HashMap` from `Pair`s, a `HashSet`, a `String` from `char`s - as the type wanted where it stands, `sum` adds into any `Sum` number, `reverse` reverses a `DoubleEndedIterator` such as a range or a slice's iterator, `peekable` returns a `Peekable<T>`, an iterator that reads ahead with `peek`, `enumerate` yields each element with its index as the tuple `(index, element)`, the index an `i64` from 0, `zip` yields the tuple `(a, b)` of two iterators' elements until either runs out, `flat_map` yields each element's iterator in turn and `flatten` the elements of an iterator of iterators; `take_while` and `skip_while` stop or start at the first element a test refuses, testing no further, `step_by(n)` yields the first element and every `n`-th after it (a step below 1 panics), and `filter_map` yields the values inside the `Some`s its function returns; among the consumers, `last`, `nth(n)` (from 0, taking the elements it passes), `position` (the index of the first match), `min_by` / `max_by` with a comparison and `min_by_key` / `max_by_key` with a key - ties going to the first for a minimum and the last for a maximum, as for `min` and `max` - and `product`, which multiplies into any `Product` number, one for an empty iterator), `From`/`Into`/`TryFrom`/`TryInto`, `Step`, and `error::Error` (supertraits `Display` and `Debug`; `source()` names the error this one was caused by, `None` by default), which every standard library error implements - `IoError`, `Utf8Error`, `JsonError`, `FormatError`, `AllocationError`, `ConversionError`, `RandomError`, `DecodeError`, `ValueDecodeError`, `UrlError`, `YamlError`, `TomlError`, `DateTimeError`, `ArgumentError`, `LogSpecificationError`, `SpawnError`, `JoinError`, `SendError<T>`, `TrySendError<T>`, `ReceiveError`, `TryReceiveError`, `ReceiveTimeoutError` and `TestError`; the carriers any error converts into own memory and are in `std::error`, which offers `Error` too: `ErrorReport::from_error(&error)` keeps the text of any `Error` and of each source - `message()`, `causes()` - and prints them joined by `: ` (through `Debug`, each cause on a line of its own). Every `Error` converts into its `ErrorReport` through `From`, so `?` in a function returning `Result<T, ErrorReport>` passes any standard error on as a report; `BoxedError` owns the error itself instead of its text - any `Error` that borrows nothing, a program's own included, in a `Box<virtual Error>` (`error()` gives the `virtual &Error`, its `source` chain included; an error that holds a reference is refused, `E0315`, and an `ErrorReport` takes it) - and every `Error` converts into one through `From`, so `?` in a function returning `Result<T, BoxedError>` passes errors of any types on, each dropped with its carrier; it prints the error's `Display` text, and through `Debug` that text and each cause on a line of its own. Neither carrier is an `Error` itself, so its `From` and `From<T> for T` never both convert one type. `Error` is a prelude name; `ErrorReport` and `BoxedError` are imported (`import std::error::{ BoxedError };`); generic `cmp::min` / `cmp::max` (`where T: Ord`). Memory utilities (`copy`, `zero`, `swap`, `transmute`). Hashing (`Hasher`; `FnvHasher`, FNV-1a, fixed and reproducible across runs, for digests and for maps whose keys are trusted; `SipHasher`, keyed SipHash - `with_keys_1_3` and `with_keys_2_4` - for a hash whose input an adversary chooses; a default `SipHasher` is SipHash-1-3 under a key drawn per hasher from a per-process random seed).                                                                                                                                                                                                                                                                                                                                                                                                                                            |
| **`alloc`**       | `Layout`, `Allocator` trait, `GlobalAllocator`, `Box<T>`, `Arena` (bump allocator with reset), `Pool` (fixed-slot slab), `Rc<T>` (single-threaded reference counting), `Arc<T>` (atomic reference counting for cross-thread sharing). Both dereference to the shared `T`, read-only: `*a` reads it, and `a.method()` or `a.field` that the handle itself lacks is the `T`'s.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      |
| **`collections`** | `Array<T, A>` (growable contiguous; besides the lazy iterators, it builds a new collection in one call: `map` gives an array of what a function returns for each element, `filter` an array of clones of the elements a test keeps (`T: Clone`), and `join` a `String` of the elements' `Display` text with a separator between each two; `for_each`, `fold` and `enumerate`, which yields `(index, &element)`, read each element in place, as on a `Slice<T>`, and so do `find`, `position`, `any` and `all`, which stop at the element that decides; `chunks(n)` and `windows(n)` give slices of `n` neighbours, one after another or each one further; each function takes the element by reference, so any element type works. `extend` adds what an iterator yields, `split_off(at)` takes the end off as an array of its own, and `drain(range)` takes a range out and yields its elements), `Str` (borrowed length-typed UTF-8 view; `chars()` yields each `char` it decodes and `char_indices()` each with its byte offset, as `Read::read_char` reads one `char` from a stream; `split`, `split_nonempty`, `split_whitespace` and `lines` iterate borrowed pieces, the separator `join`s an iterator of pieces - `Str::new(", ").join(words.split_whitespace())` - and `repeat`, `char_count` and `is_char_boundary` round it out; `text.parse::<T>()` reads the text as any `T` with a `TryFrom<Str>` - an integer in decimal, a float when the whole text is one decimal or scientific number, its point `.` under any numeric locale, with no blank before or after it, no hexadecimal form and no `inf`, `infinity` or `nan`, `boolean` from exactly `true` or `false`, `char` from exactly one character - and answers `Result<T, ConversionError>`), `String<A>` (owned UTF-8; `String::from(x)` holds any `Display` value's text; `a + b` with a `String` or `Str` on the left and a `Str`, `string`, `String` or (after a `String`) a `char` on the right is a new `String` of both texts, leaving both sides as they were, and `+=` appends the right side to the string in place, so a loop may add piece by piece; it holds a `Str` view of its text and dereferences to it, so every `Str` method reads a `String` - `s.trim()`, `s.split(...)` - and the string adds only what changes or owns text: `append` (any `Display` value's text, returning the string so calls chain), `push` (one `char`) and their kin, `insert`, `remove` and `pop` working a scalar at a time at char boundaries, `truncate`, `reserve`; once it has storage the byte after its text is always a NUL outside its length, so `as_c_string` reads it as a C string allocating nothing, and a string with no storage reads as the static `""`), `HashMap<K, V, A, H>` (separate-chaining; keys hashed by `H`, by default a `SipHasher` keyed per map, so which keys share a bucket cannot be worked out by whoever chooses them; `HashMap<K, V, GlobalAllocator, FnvHasher>` names the faster unkeyed hasher, and `with_hasher` builds a map around a given hasher; `get`, `get_reference`, `get_mutable`, `contains_key` and `remove` take the key in any form it borrows as, `Borrow<Q>`: a reference to it, `map.get(&key)`, or for a `String` key a `Str` or a bare string literal, `map.get("ada")`, so no `String` is made to ask; a `string`, a `Str` and a `String` of the same text hash alike - the length, then the bytes - which a `String`'s `Borrow<string>` relies on, and a `String` holding a NUL of its own borrows as a `string` only up to it, so it is asked by its `Str`; a form the key does not borrow as is refused (`E0306`)), `HashSet<T, A, H>` (the same hasher parameter, and `contains` and `remove` take a borrowed form as a map's lookups do), `BTreeMap<K, V, A>` and `BTreeSet<T, A>` (a B-tree kept in `Ord` order: O(log n) lookup, insert and remove, `first`/`last` and `pop_first`/`pop_last`, iterators that run in ascending order from either end, and `range`, which walks the entries whose keys a `RangeBounds` holds, `map.range(low..high)`, finding its two ends in O(log n)), `Deque<T, A>` (`for_each` and `fold` walk it front to back) and `BinaryHeap<T, A>`. All allocator-generic with `GlobalAllocator` default.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           |
| **`io`**          | `Read` / `Write` traits with rich defaults (`read_byte`, `read_until`, `read_to_end`, `read_to_string`, `write_all`, `write_str`, `write_line`); `read`, `read_all` and `read_exact` fill a `mut &Slice<u8>` (`file.read(&chunk)`), as `write_some` takes a `&Slice<u8>`, and `BufferedReader` / `BufferedWriter` / `LineWriter` borrow their source by reference (`BufferedReader::new(&file)`). `Stdin`, `Stdout`, `Stderr` handles with `is_terminal()`/`as_file_descriptor()`. On a Windows console, standard output and standard error - these handles and the `fmt` print family alike - are written as UTF-16 through the console's own write call, so UTF-8 text shows as written whatever the console's code page, and a character split across two writes still shows whole; a pipe or a file gets exactly the bytes written, each line feed as one byte, since the runtime puts every program's standard streams in binary mode before `main` runs. `Stdin` reads a Windows console through its UTF-16 read, so typed text arrives as UTF-8 whatever the code page, each CR LF as one LF, and a Ctrl-Z ends the input there (a line that begins with one is the end of input); a piped or redirected standard input is read in binary mode, so its bytes arrive exactly as sent - a CR LF stays two bytes and a Ctrl-Z byte is data. `io::terminal` styles text: `Style::new().foreground(Color::Red).bold().paint(value)` prints `value` between the escape sequence for the style and a reset (a `Style` that sets nothing writes the value alone), and `Terminal::supports_color(StandardStream::Error)` says whether a stream takes colour - it is a terminal, `NO_COLOR` is unset or empty and `TERM` is not `dumb`; on Windows it also turns on the console's escape-sequence processing. `BufferedWriter<W>` / `LineWriter<W>` / `BufferedReader<R>` (each over a `mut` pointer to its source or sink; `BufferedReader.lines()` yields owned, UTF-8-checked lines without their endings). POSIX flag constants and an `IoError` / `IoErrorKind` mapping `errno` and Windows error codes; an `IoError` carries the operation that failed (`IoOperation`) and the path it named, and prints as `could not open config.toml: not found`; a kind's `label` (`not_found`) and `description` (`not found`) and an operation's `verb` (`open`) are `Str` views of static text. `IoErrorKind`, `IoOperation` and the standard library's other fieldless kind and error enums implement `Eq` and `Clone`, so `error.kind == IoErrorKind::NotFound` holds wrapped too, as an `Option<IoErrorKind>` or in a `Result`. `read_to_string` refuses bytes that are not UTF-8.                                                                                                                                                                                                                                                                                                                                                                                                                                                                     |
| **`fmt`**         | What needs no allocator and no system is `core::fmt`, and is found here too: the traits, `Formatter`, `FormatWrite`, `FormatError`, `Arguments` and the float writers. `Display` and `Debug` traits (`x.to_string()` is the owned `String` of what `{x}` writes, a method of the trait `ToString`, which every `Display` type has: code generic over a `T: Display` writes `f"{x}"`, or names `ToString` in its bound; a reference displays and debugs as the value it refers to, so `f"{name}"` with `name: &String` prints the string). A float displays as the shortest text that reads back as the same value at its own width - `3.5`, `0.1`, an `f32`'s `0.1` too, `1e+20` and `1e-05` with the exponent's digits at least two on every host - and a whole value keeps a point, `2.0`; a precision (`{x:.2}`) writes that many fixed decimals instead. The standard library's own types print: `Array`, `Slice`, `Deque` as `[1, 2]`, the maps and sets as `{k: v}` and `{a, b}` (the B-tree ones in key order), the ranges as written (`1..5`, `1..=5`), `Box`/`Rc`/`Arc` as the value they hold, a `Path`/`PathBuf` as its text (debugged quoted), an `encoding::value::Value` as compact JSON (debugged as its tree, `Object({"a": Number(Int(1))})`), and `{x:?}` covers `Ordering`, `IoErrorKind`, `FileType`, `Metadata`, `Instant`, `SystemTime`, `DateTime`, the address types, `Url`, `Method`, `StatusCode` (`404 Not Found`), `Headers`, `Request`, `Response` (the body by its length) and `Mutex` (`Mutex { .. }`, which never takes the lock); `Formatter` borrowing its sink as a `virtual mut &FormatWrite`, `FormatWrite`, `FormatError` (`Sink`, the sink refused the text, which any `IoError` passed on with `?` becomes, or `Allocation(error)`), `fmt::Arguments` (an f-string written where it goes: `sink.write(f"...")`; a literal or a `Str` converts to one), `print` / `println` / `eprint` / `eprintln`, which take `Arguments` and consume nothing (a `String` is passed as `name.as_str()` or in an f-string), `show!(a, b * 2)`, a macro that prints each value to standard error as its code and its `Debug` text, `a = 1`, `format_to_string`, `format_debug_to_string`; a `Debug` text built member by member - `f.debug_struct("Point").field("x", &this.x).field("y", &this.y).finish()` writes `Point { x: 1, y: 2 }`, `f.debug_tuple("Some").field(&value).finish()` writes `Some(1)`, and a formatter made by `Formatter::pretty` writes one member per line, indented four spaces a level; `format` / `printf` / `eprintf` for C-style `%s`/`%d` text, `format` into an owned `String`. Heap-free float writers into a caller's `mut &Slice<u8>` (`f64.to_buffer`, `to_buffer_with`, `to_buffer_roundtrip`), each returning the bytes written or `None`, writing nothing, for a slice shorter than `F64_MAX_DIGITS` (one byte more per decimal past 13). A float is read from text by `f64::try_from` (see `collections`).                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         |
| **`encoding`**    | Byte-to-text codecs. `Base64` names an RFC 4648 variant - `standard`, `standard_unpadded`, `url_safe`, `url_safe_unpadded` - with `encode(&Slice<u8>) -> String`, `encode_into(bytes, mut &String)` and `decode(Str) -> Result<Array<u8>, DecodeError>`. `PercentEncoding` (RFC 3986): `encode_component` escapes every byte but the unreserved characters, `encode_path` keeps `/` as well, and `decode` turns `%XX` back into bytes and refuses a result that is not UTF-8. A `DecodeError` names its `DecodeErrorKind` and the input byte it was found at, and prints as `invalid padding at byte 2`. `hex::encode`, and the `Utf16` codec the wide-character Windows calls take: `Utf16::encode(Str)` with a NUL after, `Utf16::encode_into(bytes, mut &Array<u16>)` for UTF-8 arriving in pieces (it answers the bytes it used, leaving a character cut short at the end for the next piece), `Utf16::decode`, which refuses a lone surrogate, and `Utf16::decode_lossy`, which reads it as U+FFFD. |
| **`hash`**        | Message digests, apart from the encodings since a digest cannot be decoded. `Sha256` (FIPS 180-4) hashes a message arriving in pieces (`update`, then `finish`) or held whole (`Sha256::digest`), giving a `Sha256Digest` that prints as 64 lowercase hexadecimal digits; `Sha1` (RFC 3174) has the same shape and gives a `Sha1Digest` of 40 digits, for protocols that name it, such as the WebSocket handshake, and is not a security primitive. `HmacSha256` and `HmacSha1` (RFC 2104) key either into a message authentication code with the same shape - `new(key)`, `update`, `finish`, or `mac(key, data)` for a message held whole - giving the code as the function's digest; a key longer than a block is hashed first, and `verify(key, data, tag)` compares a received code in time that does not depend on where it differs, as checking one must. The `Hash` trait and a hash table's hashers are `core::hash`. |
| **`encoding::value`** | The data model every text format reads into and writes from, a directory module inside `encoding`: `Value` (`Null`, `Bool`, `Number`, `String`, `Array`, `Object`), `Number` (`Int`, `UInt`, `Float`, as the source wrote it), `Object` (insertion-ordered), and `Extract` (`value.as::<T>()`). `ToValue` writes a value as a `Value` (`ports.to_value()`) and `FromValue` reads one back (`Array::<u16>::from_value(&value)`), for `boolean`, every integer width, `f32`, `f64`, `String`, `Array<T>`, and `HashMap<String, V>` / `BTreeMap<String, V>` (an object), and `Option<T>` (`None` as `Null`); `Str` is written only. Reading refuses a value of the wrong shape, an integer out of range or with a fraction, with a `ValueDecodeError` that says where (`at .servers[2].port: expected a u16, found a string`). Each format names the two steps together, for every type with `FromValue` or `ToValue` through an implementation for every such type, beside its own type: `json::FromJson` / `json::ToJson` (`Server::from_json(text)`, `server.to_json()`, `server.to_pretty_json()`), `yaml::FromYaml` / `yaml::ToYaml` (`from_yaml`, `to_yaml` in flow style, `to_pretty_yaml` in block style) and `toml::FromToml` / `toml::ToToml` (`from_toml`, and `to_toml`, which returns a `Result` since TOML cannot spell every value). A refused read is a `FromTextError<E>`: `Parse(E)`, the format's own error, when the text is not the format, or `Decode(ValueDecodeError)` when its value is not the type; it prints as the error it holds and is an `Error` when that error is, so `?` passes it on as a `BoxedError`. A type gets them all from `with [FromValue, ToValue]`, or from one format's pair, `with [FromJson, ToJson]` and so on, which derives the same two. |
| **`encoding::json`** | RFC 8259 JSON text, a directory module inside `encoding`, read into and written from a `Value` through the `Json` type: `Json::parse(text) -> Result<Value, JsonError>`, `Json::to_text(&value)`, `Json::to_pretty_text(&value)`, and `Json::write_text` / `Json::write_pretty_text` appending to a caller's `String`. `Json::parse` is strict; `Json::parse_with(text, &JsonParseOptions::with_comments())` also reads `//` and `/* */` comments wherever whitespace may stand, and a refusal's position counts them. The writers never write a comment. A `Value` displays as its compact JSON text.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| **`fs`**          | Each operation on the type it is about, all re-exported from `std::fs`. `File`: `open` / `create` / `open_with(path, &OpenOptions)` (`Read + Write + Seek`, closed on drop, `metadata`, `set_length`, `synchronize_all`) and whole-file statics `read_text` (UTF-8 checked) / `read_bytes` / `write_text` / `write_bytes` / `append_text` / `copy` / `hard_link` / `symbolic_link` / `set_permissions` / `set_read_only` / `remove` (`hard_link(from, to)` gives the file a second name, one file under both; it never replaces an existing `to`, and a link to another volume fails with `IoErrorKind::CrossesDevices`, where `copy` puts the file there instead; `symbolic_link(target, link)` makes `link` lead to `target`, looked up from the directory `link` is in, which on Windows takes developer mode or the right to make links; `set_permissions(path, 0o644)` says who may read, write and run a file, of which Windows keeps only whether anybody may write it). `Directory`: `create` / `create_all` / `remove` / `remove_all` / `entries` (a `DirectoryEntries` iterator of `DirectoryEntry`: `name`, `path`, `file_type`, `metadata`). `Path` (borrowed; a `string` or `Str` converts to one implicitly) and `PathBuf` (owned, `push` and `pop` changing it; it holds a `Path` view of its text and dereferences to it, so every `Path` method reads a `PathBuf`): lexical `parent` / `file_name` / `stem` / `extension` / `with_extension` / `join`, and what is at the path: `exists`, `is_file`, `is_directory`, `metadata` / `symlink_metadata` (typed `Metadata`), `rename_to`, `canonicalize`. `AsyncFile`: a file whose operations a task awaits ([section 18.12](#1812-async-io)). `TemporaryFile` / `TemporaryDirectory`: created exclusively under `env::temporary_directory()`, removed when dropped unless `keep` is called. Every failure is an `IoError` naming its path. Windows goes through the wide-character (`*W`) calls, so any filename works. |
| **`ffi`**         | The C ABI boundary. `libc` is the single home for every `extern "C"` the stdlib needs (POSIX I/O, sockets, math) and the named POSIX constants. A C string is a `string`; `Str::new` reads one, and `String::with_null` / `as_c_string` make one. `library::Library` loads a library while the program runs ([section 17.6](#176-loading-a-library-while-the-program-runs)).                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| **`env`**         | `args() -> Array<String>`, `var(name) -> Option<String>`, `vars()`, every variable as it is now, `set_var`, `remove_var`, `temporary_directory() -> PathBuf`. On Windows `args()` reads the vector the runtime's entry split from the wide command line before `main` (the current C runtime's quoting rules: `""` inside quotes is a literal quote), and these others, `vars`, `current_directory`, `set_current_directory` and `current_executable` go through the wide-character calls (the UTF-16 environment block for `vars`, which leaves out the `=C:` drive records), so non-ASCII arguments, variables and directories round-trip; a lone surrogate in an argument or variable reads as U+FFFD. `env::arguments` reads a command line against a declaration: `ArgumentParser::new(program)` with chained `flag(long, short, help)`, `option(long, short, value_name, help)`, `positional(name, help)` and `optional_positional(name, help)`; `parse(arguments.as_slice())` gives `ParsedArguments` - `flag(name)`, `occurrences(name)` (`-vvv` is 3), `value(name)` (the last given) and `values(name)` - or an `ArgumentError` naming the argument and its `ArgumentErrorKind`, printed as `unknown option '--colour'`. An option's value is written `--name=v`, `--name v`, `-nv` or `-n v`, short flags group (`-cv`), and `--` ends the options. `help_text()` is a usage line and an aligned list of every declaration.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           |
| **`math`**        | `f64` functions: `cbrt`, `power`, `power_integer`, `hypot`, `mul_add`, `exp` / `exp2` / `expm1`, `ln`, `log` / `log2` / `log10` / `log1p`, `sin` / `cos` / `tan` (plus the `a*` inverses, `atan2`, and the `*h` hyperbolics), `floor`, `ceil`, `round`, `trunc`, `fract`, `copysign`, `fmod`, `signum`, classification (`is_nan`, `is_finite`, `classify`, ...), integer `gcd` / `lcm` / `is_power_of_two`, `align_up` / `align_down`, and the mathematical constants (`PI`, `TAU`, `E`, `SQRT_2`, ...); the float types' limits are constants of the types (`f64::EPSILON`, `f64::INFINITY`, [section 12.3](#123-implement-blocks-on-primitives)). `sqrt`, `abs`, `checked_abs` and `clamp` are **methods of each numeric primitive** in `core::primitives`, not `math` functions: `(16.0).sqrt()`, `(-5 as i32).abs()`, `x.clamp(lo, hi)`. A float's `abs` clears the sign bit; there is no `fabs`.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           |
| **`time`**        | `Duration` (normalized seconds + sub-second nanoseconds; `from_seconds`/`from_milliseconds`/`from_microseconds`/`from_nanoseconds`, `as_seconds`/`as_milliseconds`/`as_microseconds`/`as_nanoseconds`/`subsec_*`, which panic when the total overflows `u64`; `checked_add`/`checked_subtract`/`checked_multiply`/`checked_divide` answer `None` where `+`, `-`, `* n` and `/ n` panic, and the `saturating_*` forms clamp; `try_from_seconds_f64` refuses NaN, a negative and infinity, which `from_seconds_f64` panics on; `is_zero`, `Eq` + `Ord`). `Instant` (monotonic `CLOCK_MONOTONIC`; `now`, `elapsed`, `saturating_duration_since`, zero when the other reading is the later). `SystemTime` (wall `CLOCK_REALTIME`; `now`, `unix_epoch`, `duration_since_epoch`; `duration_since` is `None` when the clock was stepped back between the readings, `saturating_duration_since` zero). `sleep(Duration)` (EINTR-restarting). `DateTime`, a civil reading at a fixed `UtcOffset` (`utc`, `from_seconds` in whole minutes, and the system's local offset: `local_at(unix_seconds)`, daylight saving included, rounded to a whole minute, UTC where the system cannot place the instant, and `local()` for now; `DateTime::now_local` reads the current instant at it; named zones are not in the library): `parse_rfc3339` / `format_rfc3339` (`Display` writes the same text, `1996-12-19T16:39:57-08:00`; a parse error is a `DateTimeError` naming the byte; a leap second is refused), `from_parts` checking every field, `unix_seconds`, `weekday`, `to_offset`, and `add` / `subtract` / `duration_since` with a `Duration`. Every timeout the library takes is a `Duration` (`HttpServer.with_read_timeout` and `with_write_timeout`, `Futures::timeout`, `Child.wait_timeout`). `timed!("load", { read() })`, a macro, gives the value of the block and prints how long it took to standard error, `load: 1.39ms`, however the block is left.                                                                                                                                                                                                                 |
| **`described`**   | What a program knows of a type while it runs. A type that lists `with [Described]` has `description()`, a `&TypeDescription` of its name, its size and its `fields` (`FieldDescription`) or `variants` (`VariantDescription`), and reads a field by its name: `text_of(name)` as text, `read::<V>(name)` as a reference; `variant()` says which variant an enum's value is ([section 10.9](#109-described-types)).                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| **`target`**      | The machine the program is built for, which an `#if` can ask ([section 3.2](#32-choosing-code)): `target::OS`, an `Os` (`Windows`, `Linux`, `Macos`, `None`, `Other`; `is_unix()`), `target::OS_NAME`, its name, and `target::ARCH`, an `Arch` (`X86_64`, `Aarch64`). It is `core::target`, found here too. |
| **`log`**         | `Logger::new(area)` names an area and logs at a `LogLevel` (`Error`, `Warning`, `Information`, `Debug`, `Trace`): `log.warning(f"no route for {path}")`, `error` / `information` / `debug` / `trace`, or `log(level, message)`. The message is an f-string formatted only when a sink writes it, so a refused record costs one atomic load; the record carries the logging call's location. `Logging` holds the process-wide settings: `set_level`, `set_area_level` (an area's level covers the areas below it, `http` for `http::server`; the longest named area wins), `configure("information,http=debug")` and `configure_from_environment(variable)`, which apply nothing when an entry cannot be read (`LogSpecificationError`), and `set_sink(&sink)` for a `LogSink` of the program's own, which receives one `LogRecord` (level, area, message, location, time) at a time. Until then records at `Warning` and above go to `StandardErrorSink`: `2026-11-09T14:03:07Z warning http: ...`, the level coloured when standard error takes colour. |
| **`random`**      | Free functions over the thread's own OS-seeded generator: `random::range(low, high)`, `float()`, `boolean()`, `value::<T>()`, `choose(&items)`, `shuffle(&items)` - see [section 19.4](#194-random-numbers). The `RandomSource` trait: `next<T>` (any integer width, `boolean`, `f32`/`f64`, `char`), unbiased `next_below(bound)` / `next_range(lo, hi)` (rejection-sampled; integers, `f32` and `f64`), `fill`, `choose`, `shuffle`. `Rng`, a fast non-cryptographic xoshiro256** source seeded via `from_seed(u64)` (reproducible: a seed's stream is the same on every version), `from_operating_system()`, or the thread's own `for_current_thread()`. `SecureRng` draws from the kernel CSPRNG (`try_fill(&view)` reports `EntropyUnavailable` where `fill` panics); use it for keys/tokens/nonces - `Rng` is not cryptographic. Distributions (`UniformI64`, `Normal`, `Bernoulli`, `WeightedIndex`, ...) sample from any source.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      |
| **`net`**         | `IpV4Address`, `IpV6Address`, `IpAddress`, `SocketAddress` (`SocketAddress::parse` reads the text it displays, `127.0.0.1:8080` or `[::1]:8080`, refusing an IPv6 address out of brackets, a bad address or a port past 65535 with a `ConversionError` saying which), `TcpStream` (`AsyncTransport`; `peer_address()` and `local_address()` are the two ends of the connection; `set_no_delay(true)` sends each write at once, where the system otherwise holds a small one back for more to join it), `TcpListener`. **Every operation that can wait is a future** driven by an `Executor` — there is no blocking socket surface. **HTTP/1.1 layer (`net::http`):** `Method`, `StatusCode`, `Headers` (an ordered list of fields: `append` keeps a repeated name such as `Set-Cookie`, `insert` replaces every value, `get` is the first, `get_all` each in order), bodies framed by `Content-Length` or the chunked transfer coding (read by the connection; both framings at once, or two different lengths, are refused with 400, another transfer coding with 501, and a response with neither runs to the end of the connection), `Request`, `Response`, `Router` and `HttpServer`, whose handlers are functions or closures that own what they use (`Send` and `Sync`, since requests may be handled on several threads at once) and give a `Response`, a future of one, as an `async function` does, or a type of the program's own that implements `IntoAnswer` (`router.get("/", show)` takes each; `await router.dispatch(request)` answers a request with no server), with keep-alive + `Connection: close` opt-out + a cap on how long a request may take to arrive (`with_read_timeout`) and on how long a peer may take none of its answer (`with_write_timeout`), 30 seconds each by default + a request body limit (`with_body_limit`, 16 MiB by default; a larger body is answered 413), serving one connection at a time with `run` or each in a task of its own with `run_concurrent` (`run_on` and `run_concurrent_on` serve a listener the caller bound, such as one on port 0), and one `Client` (`net::http::client`) whose `get`/`post`/`send` take a `Url`: the scheme picks TCP or TLS, every address the host resolves to (IPv6 included) is tried in turn, HTTP/2 is offered by ALPN when it is built `with_http2()`, a connection is kept after its response for the next request to the same server (`with_idle_connections(count)` says how many are, 8 by default and none with 0), `with_timeout(Duration)` bounds the whole request with its redirects (`TimedOut`), and 301/302/303/307/308 are followed up to `with_redirect_limit` (20 by default), a 303 - or a 301/302 after a `POST` - as a body-less `GET`, without `Authorization`/`Cookie` when the redirect leaves the origin. `Url.join` resolves a reference such as a `Location` against a URL. **TLS** (`net::tls`, OpenSSL-backed `TlsStream`; a `TlsConnector` trusts the system's roots - OpenSSL's default verify paths on Unix; on Windows a server's chain is built and checked by Windows itself, which fetches a root the machine does not hold yet - and any root added with `add_root_certificate(pem)`, which `Client` passes through), **UDP** (`UdpSocket`, `async` `send_to`/`receive_from`, and `send`/`receive` once connected), **DNS** (`net::dns`; `Resolve` runs `getaddrinfo` on the executor's blocking pool rather than stalling a worker), **HTTP/2** (`net::http2`, HPACK + single-stream framing), and **WebSocket** (`net::ws`, RFC 6455) all ship in 1.0. A `TcpStream` connects to an IPv4 or IPv6 address. |
| **`process`**     | Subprocess spawning: `fork + execve` on POSIX, `CreateProcessW` on Windows, with the command line, the environment block and the working directory in UTF-16, so non-ASCII arguments, variables and paths reach the child intact. `Command` builder (`argument`, `arguments` from an iterator of `Str`, `env`, `env_remove`, `env_clear`, `stdin`/`stdout`/`stderr`, `current_directory`; every setter returns the command, so `cmd.argument(a).argument(b).stdout(Stdio::Piped)` chains), `Command::shell(Str)` for a whole command line, `Stdio` (`Inherit`, `Null`, `Piped`, `Fd`), `Child`, `ExitStatus`, `ChildStdin`/`ChildStdout`/`ChildStderr`, `Signal` (and its `SignalNumber`, both `Eq`: `Signal::from_i32(2).unwrap() == Signal::interrupt()`). A program that cannot be started is `spawn`'s `IoError`, naming the program (`could not start tool: not found`; `NotExecutable` for a file that is no program) or the working directory it could not enter. A piped stream is taken out of a running child with `child.stdout.take()`, and `AsyncChildStdin`, `AsyncChildStdout` and `AsyncChildStderr` are made from one for a task to await ([section 18.12](#1812-async-io)). `cmd.collect()` awaits the child with both streams captured; `cmd.collect_at_most(limit)` keeps only the first `limit` bytes of each, reading the rest and throwing it away so a child that prints without end neither grows the program nor blocks on a full pipe, and `Output.stdout_truncated()` and `stderr_truncated()` say whether a stream wrote more. `cmd.group_descendants()` starts the child as the root of its own process tree (a process group on POSIX; a job object and a console process group of its own on Windows), and `child.kill_tree()` then ends it together with everything it started. `ExitStatus.peak_memory_bytes()` is the most physical memory the child held at once; `ExitStatus.shell_status()` is the status a POSIX shell gives the child - its exit code, or 128 plus the signal for a child a signal ended (137 for `SIGKILL`) - and on Windows its exit code, a crash's own status included. `Command::shell` returns that status (-1 when the shell cannot be started), and `cryo run` exits with its program's, as `cryo test` does with its unit-test program's, so a signal death reads the same as from a shell; `process::memory::SystemMemory::query()` reads the machine's installed and available memory. On Windows, `send_signal` supports `Signal::kill()`, and `Signal::interrupt()` to a grouped child, delivered as Ctrl-Break; on every platform it refuses (`InvalidInput`) a child already waited for. `process::signal_handling::Signals::listen()` receives the interrupt and terminate signals for a clean shutdown (SIGINT/SIGTERM on POSIX; on Windows Ctrl-C and Ctrl-Break as interrupt, a console close, logoff or shutdown as terminate, after which Windows still ends the process at its own time limit, 5 seconds by default): while a `Signals` lives they no longer end the process, and `wait()`, `wait_timeout(d)` and `try_wait()` hand each one over once.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          |
| **`sync`**        | A generic `Atomic<T>` (`T` = an integer of 8 to 64 bits, `usize`, `isize`, `boolean`, `char`, `f32` or `f64`, dispatched at compile time via `static match`; `load` / `store` / `swap` / `compare_exchange` on every cell, a float cell's comparing bit patterns, `fetch_add` / `fetch_subtract` on an integer one and `fetch_and` / `fetch_or` / `fetch_xor` on a `Bitwise` one - an integer or `boolean`; every one taking `&this`, so a cell is updated through any shared reference to it), `MemoryOrder`, `fence`, `compiler_fence`, `Mutex<T, A>`, `ReadWriteLock<T, A>`, `ConditionVariable`, `Once`, `OnceValue<T>` (a value set once, or made by the first who asks), `Semaphore`, `Barrier` ([section 15.4](#154-the-send-and-sync-traits)). A lock is never poisoned: a thread that panics holding a guard releases it as it unwinds, and the next holder sees the value as that thread left it. `channel::Channel::unbounded` / `bounded` open a channel: its `Sender<T>` sends (`send` waits for room in a full bounded channel, `try_send` hands the value back instead) and its `Receiver<T>` receives (`receive`, `receive_timeout`, `try_receive`) and is an `Iterator<T>` that ends once every sender has dropped. RAII guards (`MutexGuard`, `ReadWriteLockReadGuard`, `ReadWriteLockWriteGuard`) are `!Send`; each reads the guarded value through `as_pointer()` (a read-only `T*`), and the two exclusive guards, held writably, write it through `as_mutable_pointer()` (a `mut T*`). `Send` / `Sync` are computed structurally with call-site enforcement - see [section 15.4](#154-the-send-and-sync-traits).                                                                                                                                                                                                                                                                                                    |
| **`thread`**      | `ThreadLocal<T>`: a value each thread has its own of, made on its first `get` and released when the thread ends or calls `clear`. `thread::spawn` / `try_spawn` / `JoinHandle<T>` (returning the body's value on `join`), `spawn_with_attributes`, scoped threads (`thread::Scope`, whose `spawn` returns a `ScopedJoinHandle<T>`), `thread::current` / `yield_now` (a thread sleeps with `time::clock::sleep`), plus `sync::channel` channels (`Channel::unbounded` / `Channel::bounded`, each giving a `Pair` of its `Sender` and `Receiver`) all ship in 1.0, built on `pthread`. The `sync` primitives and `Arc<T>` ship alongside. `Builder` (`Builder::new().stack_size(bytes).name(str).spawn`/`try_spawn`) configures the stack size and OS thread name for a spawn.                                                                                                                                                                                                                                                                                                             |
| **`test`**        | Built-in unit-test framework. Tests live in `<project>/tests/`, are marked `![test]`, and are discovered and run fork-per-test by `cryo test`. `expect`, `expect_equal`, `expect_not_equal`, `bail`, `bail_other`, and `check!`, a macro that takes any condition. `test::pending::PendingThenReady` is a future pending a set number of times and then ready, to drive async code's suspensions without I/O. See [section 20](#20-testing).                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                |

### 19.3 Naming Conventions in the Standard Library

The standard library follows a small set of conventions that user code is encouraged to mirror.

- **No NUL-terminated strings outside `ffi/`.** Every other module works in `Str` and `String`, and turns a C string into one at the boundary (`Str::new`, `String::with_null` / `as_c_string`).
- **Text in as `Str`, text out as `String`.** A function that reads text takes it as a `Str` by value, so a literal is passed as written (`line.starts_with("#")`, `Response::text(status, "ok\n")`) and a `String` as its view (`name.as_str()`); one that builds text returns a `String`. Output is written with an f-string (`println(f"{name}: {count}")`), and a `Str` is matched against string patterns directly ([section 7.1](#71-pattern-forms)).
- **`Result` for fallible operations, `panic` for broken invariants.** A function returns `Result<T, E>` whenever failure is part of its contract; it panics only when the contract truly cannot be preserved (e.g., an out-of-bounds index on a function whose contract excludes it).
- **Explicit resource management.** Every owning type implements `Drop` (`implement trait Drop for ...`), and its docstring identifies the ownership obligation. The compiler runs these destructors at scope exit (see [section 15.2](#152-the-drop-trait)); to release a value early, call `mem::drop(x)`; `x.drop()` is refused (E0453).
- **Allocator-generic containers.** `Array<T>`, `HashMap<K, V>`, `String`, etc. accept any `Allocator` implementation, defaulting to `GlobalAllocator`.

### 19.4 Random Numbers

`std::random` gives a program a random number without a generator to carry. Its free functions draw from the calling thread's own generator, seeded from the operating system the first time the thread draws:

```cryo
import std::random;

function main() -> i32 {
    const roll: i32 = random::range(1, 7);          // 1 to 6: `high` is excluded
    const offset: f64 = random::range(-0.5, 0.5);   // any integer type, f32 or f64
    const unit: f64 = random::float();              // in [0.0, 1.0)
    const heads: boolean = random::boolean();
    const key: u64 = random::value::<u64>();        // any integer width, boolean, f32/f64, char

    mut cards: [i32; 5] = [1, 2, 3, 4, 5];
    random::shuffle(&cards);                         // in place, every order equally likely
    const drawn: i32 = match (random::choose(&cards)) {   // Option<&T>: None for an empty slice
        Option::Some(card) => { *card }
        Option::None => { 0 }
    };
    return 0;
}
```

`range` panics unless `low < high`, and for floats unless the span is finite. Every draw is uniform: an integer range rejects the draws that would make some values likelier than others rather than taking a remainder, and a float range never returns `high`. `shuffle` and `choose` take anything that converts to a `Slice<T>` - a fixed array, an `Array<T>`, a slice - and `choose` borrows the element in place rather than copying it out.

A sequence that must repeat - a test, a simulation, a replayable game - comes from an `Rng` made from a seed, which has each of these as a method (`range` is `next_range`, `value` is `next`, `float` is `next::<f64>()`):

```cryo
import std::random::generator::{ Rng };
import std::random::source::{ RandomSource };

function main() -> i32 {
    mut generator: Rng = Rng::from_seed(42);        // the same seed draws the same values
    const first: i32 = generator.next_range(1, 7);
    mut cards: [i32; 5] = [1, 2, 3, 4, 5];
    generator.shuffle(&cards);
    return 0;
}
```

`Rng::for_current_thread()` is the thread's generator the free functions use, for code written against `R: RandomSource`, such as a `distribution` sampler. `Rng` is xoshiro256**: fast and statistically strong, but its output can be predicted from what it has produced, so it is **not for cryptography**. Keys, tokens and nonces come from `secure::SecureRng`, which reads the operating system's cryptographic generator (`getrandom` on Linux, `RtlGenRandom` on Windows) and has the same methods.

### 19.5 Stability

What 1.0 promises about the standard library, by tier (the promises about the
language and the tools are in [section 25](#25-stability)):

- **Stable**: every module not named below. A stable declaration keeps its name, its signature, the names of its parameters and its behaviour through every 1.x release; additions are made beside it. Networking's foundations are stable: the address types (`net::address`: IP and socket addresses, `Url`), DNS resolution and the TCP and UDP sockets.
- **Preview**: `net::http`, `net::http2`, `net::ws` and `net::tls`. They work and are tested, and they may change shape in a 1.x release: a body is read and written whole, and every failure is an `IoError`, each of which is expected to change.
- **Unstable**: `ffi` (the libc and OpenSSL bindings), `sys` (raw system calls), `platform` (what the library asks of the system a program runs on) and `core::intrinsics` (C's allocation functions and the operations the compiler lowers directly). They bind the platform's or the compiler's own interface as it is and follow it, or, in `platform`, what the library itself needs; their signatures may change in any release.

Two rules hold across every tier:

- **A standard-library enum may gain variants**, except `Option`, `Result`, `Ordering` and `Bound`, whose variants are fixed. Matching is exhaustive, so a `match` over any other standard-library enum (`IoErrorKind`, `FileType`, `LogLevel`, ...) should keep a `_` arm; a 1.x release that adds a variant does not count as a change to the enum's shape.
- **`printf`, `eprintf` and `format` are the legacy text path.** They read a C format string: when it is a literal, the compiler compares each directive's category with its argument and warns on a mismatch (W0013), and a format made at run time is not checked at all. They stay public and supported; new code writes an f-string, `println(f"{name} is {age}")`, whose every value is formatted through `Display` or `Debug`.

---

## 20. Testing

Cryo ships a built-in unit-test framework. Tests live in `<project>/tests/` files whose namespace declaration carries the `![config(testing)]` directive. Inside such a file, every function marked `![test]` is auto-discovered by the compiler and run fork-per-test by `cryo test`.

```cryo
![config(testing)]
namespace MyApp::Tests;

import std::test::assert::{ expect_equal, expect, bail };
import std::test::error::{ TestError };

![test]
function addition_is_commutative() -> Result<(), TestError> {
    return expect_equal(1 + 2, 2 + 1);
}

![test]
![ignore]
function expensive_integration_test() -> Result<(), TestError> {
    // Run only when the user passes --ignored.
    return expect(setup_real_environment(), "environment ready");
}

function setup_real_environment() -> boolean {
    return true;
}

![test]
![should_panic]
function unwrap_none_panics() -> Result<(), TestError> {
    const empty: Option<int> = Option::None;
    const _value: int = empty.unwrap();   // panics
    return bail("unwrap should have panicked");
}
```

A test function takes no parameters and returns `Result<(), TestError>`; one of another shape is refused (`E0151`). `Ok(())` is success; `Err(...)` is failure with a message. An `async` one is driven to its end on an `Executor` of its own, as an [`async function main`](#188-async-function-main) is, and what it returns decides. The `assert` module provides:

- `expect(condition, message)`: fails if the condition is false.
- `expect_equal(a, b)`: fails if `a != b` (requires `T: Eq + Display`).
- `expect_not_equal(a, b)`: fails if `a == b`.
- `check!(condition)`: fails if the condition is false. The message shows the condition as it is written and, for a comparison, both of its sides.
- `bail(message)`: unconditional failure.
- `bail_other(message)`: non-assertion failure (treated as an error rather than a test fail).

`check!` is a macro, imported by its name as the functions are. Like them it gives a `Result`, so a `?` after the call returns the failure from the test; without it the failure is not noticed, which is warned of (`W0017`):

```cryo
![config(testing)]
namespace MyApp::Tests::Totals;

import std::test::{ check, TestError };

function total(count: i32) -> i32 { return count * 5; }

![test]
function totals_are_added_up() -> Result<(), TestError> {
    check!(total(0) == 0)?;
    check!(total(5) > 20 && total(5) < 30)?;
    check!(total(5) == 25)?;
    return Result::Ok(());
}
```

Were the last of them `total(5) == 30`, the test would fail with

```text
`total(5) == 30` does not hold
  left:  25
  right: 30
```

Each side of a comparison is worked out once and is only looked at, so a value that is compared is still there afterwards. The sides are shown as `Debug` writes them; one whose type does not implement `Debug` is compared all the same, and its type is shown.

The runner forks a child process per test, captures its output, and applies the `![should_panic]` inversion if requested. Run with:

```bash
cryo test                          # run every discoverable test
cryo test some_filter              # run tests whose name contains "some_filter"
cryo test --list                   # discover only; print and exit
cryo test --ignored                # also run ![ignore]-marked tests
cryo test --exact                  # treat the filter as an exact match
cryo test -q, --quiet              # suppress per-test ok / ignored lines
cryo test --suite=projects         # one suite alone: unit, compile-fail or projects
```

A project's `cryo test` runs three suites in order: its unit tests, the
compile-fail files under `tests/negative/`, and the projects under
`tests/projects/`. `--suite=` runs one of them alone, so separate runs can
proceed side by side; a run of the compile-fail or project suite builds no unit
test binary and finds the standard library the way that build would.

### Output format

The runner ships three output formats; `--format=<mode>` picks per-run:

| Format    | Layout                                                                                                                                                  |
| --------- | ------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `plain`   | One `test NAME ... ok` line per test; CI-friendly. **Default.**                                                                                         |
| `pretty`  | Tests grouped under their namespace, indented leaves, `[PASS]` / `[FAIL]` / `[skip]` chips. Colored on a TTY.                                           |
| `compact` | One line per namespace with a dot-stream of results (`.` pass, `F` fail, `s` skip, `P` did-not-panic, `E` runner error) and a trailing per-group tally. |

Color follows `--color=<auto|always|never>`. `auto` (default) emits ANSI escapes only when `Terminal::supports_color` says stdout takes them (a terminal, `TERM` not `dumb`); the `NO_COLOR` environment variable, set to any value, forces it off per <https://no-color.org/>.

Configuration precedence is **CLI flag > environment variable > `cryoconfig` > built-in default**:

```bash
cryo test --format=pretty --color=always
CRYO_TEST_FORMAT=compact CRYO_TEST_COLOR=never cryo test
```

```ini
# cryoconfig
[test]
format = "pretty"   # one of: plain | pretty | compact
color  = "auto"     # one of: auto  | always | never
```

`cryo test` forwards `[test] format = "..."` to the spawned test binary as `--format=...`, so the cryoconfig defaults travel without needing exported environment variables.

---

## 21. Reserved Syntax

The lexer and grammar reserve the following forms because the language plans to use them. The compiler does not yet lower them; using them today either errors at parse time or is silently ignored by later passes. Treat this list as a roadmap, not as features.

| Reserved                                      | Status                                                                                                                                                                                                                                                                                           |
| --------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `yield`                                       | The parser reads a `yield` expression, and it is refused (`E0209`); no generator semantics exist. `async` / `await` are fully implemented - see [section 18](#18-asynchronous-programming).                                                                                                                                     |
| `...` among the elements of an array          | `[1, ...rest]` is refused (`E0102`). `...` gives a list as the arguments of a call ([section 4.3](#43-variadic-functions)).                                                                                                                                                                      |
| Macros                                        | `macro` is a reserved word, so no program names anything `macro` (a member may, as it may with every keyword - [section 1.2](#12-keywords)). Macros and code that runs while compiling are described in [section 4.7](#47-macros) and [section 3.1](#31-running-code-while-compiling), and the attributes a program declares in [section 16.4](#164-attributes-a-program-declares) to [16.8](#168-finding-everything-with-an-attribute). An attribute or a macro whose name `$` inserts, the other forms `#` begins, and a `$` that names a declaration of a body or stands alone as a pattern are read and refused where they are written (`E0120`). The syntax is in [`grammar.md`](grammar.md). |
| `![const]`                                    | Reserved. No function needs it to run while compiling: `#` before a call does that ([section 3.1](#31-running-code-while-compiling)).                                                                                                                                                            |
| `![noreturn]`                                 | Reserved. Will declare a function that never returns normally.                                                                                                                                                                                                                                   |

When any of these moves out of "reserved" and into "implemented," it will be added to the relevant section of this document and removed from this table.

An unknown directive is a warning (E0153) that names the nearest one of the compiler's or the program's, if one is spelled close enough, as help. A rename to a built-in is also offered as a machine-applicable fix only when it is certain to be accepted where it lands: the directive was written without arguments, and the built-in takes none, may be written on that declaration, and asks nothing more of it (`inline`, `noinline`, `caller_location`, `no_mangle`, `weak`, `must_use`, `thread_local`, `functions_only` and the bare OS gates).

---

## 22. Grammar Summary

The complete formal grammar is in [`docs/grammar.md`](grammar.md), written in EBNF following ISO/IEC 14977. What follows is a condensed overview of the major productions.

### 22.1 Program Structure

```
program         = { directive } [ namespace_decl ] { top_level_item }
top_level_item  = import_decl | module_decl | var_declaration
                | function_declaration | extern_function_decl | extern_block
                | c_header_import | intrinsic_decl
                | struct_declaration | union_declaration
                | enum_declaration | trait_declaration
                | type_alias_declaration | implementation_block
                | macro_declaration
```

### 22.2 Statements

```
statement       = var_declaration | function_declaration | struct_declaration
                | union_declaration | enum_declaration | trait_declaration
                | type_alias_declaration | implementation_block
                | if_statement | while_statement | for_statement
                | loop_statement | do_while_statement
                | match_statement | static_match
                | break_statement | continue_statement | return_statement
                | unsafe_block | block | expression_statement

static_match    = "static" "match" "(" type ")" "{" static_match_arm* "}"
static_match_arm = ( type { "|" type } | "_" ) "=>" ( block | expression )
```

`static_match` is also an expression form (see section 11.7).

### 22.3 Expression Hierarchy

Expressions are stratified by precedence; each level delegates to the next-higher-precedence level.

```
expression          = assignment_expr
assignment_expr     = coalesce_expr [ assignment_op assignment_expr ]
coalesce_expr       = pipe_expr [ "??" coalesce_expr ]
pipe_expr           = conditional_expr { ( "|>" | "<|" ) conditional_expr }
conditional_expr    = logical_or_expr [ "?" expression ":" conditional_expr ]
logical_or_expr     = logical_and_expr { "||" logical_and_expr }
logical_and_expr    = bitwise_or_expr { "&&" bitwise_or_expr }
bitwise_or_expr     = bitwise_xor_expr { "|" bitwise_xor_expr }
bitwise_xor_expr    = bitwise_and_expr { "^" bitwise_and_expr }
bitwise_and_expr    = equality_expr { "&" equality_expr }
equality_expr       = relational_expr { ( "==" | "!=" ) relational_expr }
relational_expr     = shift_expr { ( "<" | ">" | "<=" | ">=" | "<=>" ) shift_expr }
shift_expr          = additive_expr { ( "<<" | ">>" ) additive_expr }
additive_expr       = multiplicative_expr { ( "+" | "-" ) multiplicative_expr }
multiplicative_expr = cast_expr { ( "*" | "/" | "%" ) cast_expr }
cast_expr           = unary_expr { "as" type }
unary_expr          = unary_op unary_expr | postfix_expr
postfix_expr        = primary_expr { postfix_op }
```

For the full grammar, including type and pattern productions, see [`grammar.md`](grammar.md).

---

## 23. Project Configuration (cryoconfig)

A project is a directory containing a `cryoconfig` file. `cryo build`, `cryo run`, and `cryo test` search upward from the working directory for it, then build the project it describes. Scaffold a starter project with `cryo init [dir]`, which asks nothing: it scaffolds `dir`, creating it and any missing parent, or the current directory when no `dir` is given. It writes a cryoconfig, a `.gitignore` naming the `build/` directory and `src/main.cryo`, a hello world; with `--library`, a cryoconfig whose `[lib]` says `version = "0.1.0"`, `src/lib.cryo` (section 23.4), a test of it under `tests/` and a `README.md` saying how a program depends on it. The project's first `cryo build`, `cryo run` (for an executable) and `cryo test` pass. `cryo test` builds a library-only project's tests into an executable with the library. The project is named by `--name <name>`, which must start with a letter and hold only letters, digits, `-` and `_`, or else after its directory, made into such a name: the characters before the first letter are dropped and any other character is written as `-` (`7 my project.2` -> `my-project-2`). Init never overwrites a file: in a directory that already has a cryoconfig, or one of the source files it would write, it fails naming it before writing anything; a `README.md` or `.gitignore` already there is kept as it is.

`cryoconfig` is an INI-like file: `[section]` headers, `key = value` lines, `#` comments. List values use TOML-style arrays (`["a", "b"]`). A comment may also follow a value on its line; a `#` inside quotes is part of the text. A key or a section Cryo does not know is ignored with a warning. A value a key cannot have (`panic = "no"`), and a line that is neither a section nor a key with its value, are errors that say what to write, and so are keys removed in 1.0, which name the replacement. A list stands on one line, except in `[package]`, which only `cryo pkg` reads.

### 23.1 `[project]`

Project identity and source layout.

```ini
[project]
project_name  = "my-app"            # display name
target_type   = "executable"        # executable | library | stdlib
entry_point   = "src/main.cryo"     # main file (executables only)
source_dir    = "src"               # source root (libraries / stdlib)
output_dir    = "build"             # where build artifacts are written
source_paths  = ["../shared/src"]   # extra source roots to scan for modules
target_triple = ""                  # a target's name or a target file (section 23.9); empty => this machine
stdlib_root   = ""                  # project-pinned stdlib root (see section 23.3)
```

`entry_point`, `source_dir` and a relative `output_dir` are paths in the project's directory, the one holding its cryoconfig, wherever the build is started from: `cryo build app/` writes `app/build/`. A single file built on its own (`cryo build app/main.cryo`) is a project rooted at the file's directory and writes `app/build/` the same way. A `--build-dir=PATH` given on the command line, for a project or a single file, replaces that directory and is read against the directory the command runs in.

An executable starts at the `main` its `entry_point` file declares (`function main() -> i32`, or [`async`](#188-async-function-main)). A build that links one from an entry file declaring no `main` is refused (`E0366`). A library has no entry point, a build writing a single object (`-o x.o`) or stopping at its objects (`cryo build --no-link`) links nothing, so whoever links them names the entry, and `cryo test` supplies its own `main`. A build whose linker or archiver fails is refused with `E0706`, naming the command it ran and the file of objects it gave it, with the tool's own output as a note: a symbol declared in an `extern` block and defined in nothing the build links is reported there, by the linker. `llvm-config` answering no link flags for a static build is `E0706` too. A build that finds no C driver, or no archiver, is refused with `E0705`, and one whose LLD or musl is missing with [`E0707`](#233-link). A file the build writes and cannot (a response file, IR text, the library manifest, a copy of the executable) is refused with `E0802`, naming the path.

`target_triple` (e.g. `"x86_64-pc-windows-gnu"`) cross-compiles: it is threaded into LLVM and selects the target ABI and toolchain. For `x86_64-pc-windows-gnu` the build drives a full mingw-w64 link to a `.exe`: from a Linux host with `clang-20 --target=x86_64-w64-mingw32` over the mingw-w64 sysroot, and the environment variable `CRYO_CC` names another driver.  The driver is found by searching `PATH`, not by starting it; what it answers about its toolchain (whether it unwinds through libgcc, and whether the linker it runs by itself is GNU ld) is kept in the stdlib's `.bin/<triple>/toolchain/` and asked again only for a driver that resolves to another program, or to the same program with another size or modification time.  On Linux, `aarch64-unknown-linux-gnu` is linked with `aarch64-linux-gnu-gcc`, and `aarch64-pc-windows-gnu` is linked with `aarch64-w64-mingw32-clang` on Linux and on Windows ([section 23.9](#239-target-files)). For `x86_64-unknown-linux-musl` and for `arm64-apple-macosx` Cryo links alone, on Linux and on Windows ([section 23.9](#239-target-files)). For other triples without a known toolchain (windows-msvc, ...) the host link step is skipped and the object files are left for a manual link. Code is made for x86-64 and ARM64: a triple for another architecture (riscv64, ...) is refused with `E0647`, which gives LLVM's reason, and so is an object file LLVM cannot write. The standard library beyond `std::core` is for Linux and Windows on x86-64 and ARM64, for macOS on ARM64, and for a system of your own as far as it has the parts. A program for no system at all, a UEFI program and every other choice about the code and the link is said in a target file ([section 23.9](#239-target-files)). The CLI `--target=TARGET` overrides it.

With no `target_triple` and no `--target`, a build targets the host. On Windows the host's ABI follows the C driver the link will run: `x86_64-pc-windows-gnu` when `CRYO_CC` names a gcc (the program it starts, without its directory and `.exe`, is `gcc` or ends in `-gcc`), whether or not that gcc is on `PATH`; otherwise `x86_64-pc-windows-gnu` when `x86_64-w64-mingw32-gcc` is on `PATH`; otherwise `x86_64-pc-windows-msvc` when `lld-link` or `link` is on `PATH`, whose objects are left for a manual link; otherwise `x86_64-pc-windows-gnu`. `cryo version --triple` prints the answer.

### 23.2 `[compiler]`

Code-generation knobs.

```ini
[compiler]
debug      = false                  # compiler logging, as --log=debug
optimize   = "O2"                   # O0 | O1 | O2 | O3 (default: the profile's)
emit_llvm  = false                  # also write LLVM IR (.ll) beside the object
no_std     = false                  # of the standard library, std::core alone: no operating system needed
no_core    = false                  # nothing of the standard library, std::core included
no_runtime = false                  # freestanding: no crt0 / libc; the runtime's own entry
panic      = "unwind"               # unwind | abort (see Panic strategies below)
compile_time_memory = 1024          # megabytes each piece of code run while compiling may take
args       = ["emit=hir"]           # command-line options with no key of their own
```

**`compile_time_memory`** is how much memory each piece of code that runs while
compiling may take at one time, in megabytes, from 1 to 1048576. The interpreter
keeps three bytes for each byte of the code's own values, so the 1024 it has
without the key are enough for some forty million `i64` at once. Only the project
being built is asked.

**`args`** lists options of the command line that every `cryo build`, `cryo run`
and `cryo test` of the project takes, one an entry, with or without the dashes:
`"emit=hir"` is `--emit=hir`. A value goes in the same entry. The options a
project may list are `emit`, `mir-phase`, `skip-mir-pass`, `trace-releases`,
`Werror`, `no-incremental` and `locked`. An option that has a cryoconfig key is
refused with the key to write (`emit-llvm` is `emit_llvm = true`), so one file
never says two things about it, and an option about a single run
(`apply-fixes`) is refused too. On the command line, `--emit=` and
`--mir-phase=` replace what `args` says; `-Werror=` and `--skip-mir-pass=` add
to it. Only the project being built is asked: a dependency's `args` are not read.

**`no_std`, `no_core` and `no_runtime`.** The first two say how much of the
standard library the program has, the last what it is linked with. Each can also
be set for one build with `--no-std`, `--no-core` and `--no-runtime` (a flag can
turn the option *on*, never off):

| Option       | What the program has                                                                                                    |
| ------------ | ----------------------------------------------------------------------------------------------------------------------- |
| none         | The whole library and its prelude ([section 19.1](#191-the-prelude)), the C library, and the hosted runtime.             |
| `no_std`     | `std::core`, which needs no operating system, no allocator and no C library, and the prelude of `std::core`.             |
| `no_core`    | Nothing of the library: no `Option`, no `for` over a range, no `?`, unless the program declares them itself. It wins over `no_std`. The runtime and `std::core` are built this way. |
| `no_runtime` | The freestanding runtime in place of the hosted one, and no C library ([section 26.7](#267-freestanding-programs)).       |

`no_std` alone leaves a hosted program: it still links the C library and the
hosted runtime. A kernel or a boot loader sets `no_std` and `no_runtime`.
`no_runtime` without `no_std` leaves the whole library in reach of a program that
has no C library to link it with, so what it uses of it fails to link.

The prelude of `std::core` is the library's own prelude without what allocates:
`Option`, `Result`, `Str`, `Slice`, the ranges and `Iterator`, the operator
traits, `Eq`, `Ord` and `Clone`, `Drop` and the marker traits, `Error`, `panic`
and `assert`. A name the program declares itself goes before it, as it goes before
any prelude name. The rest of `std::core` is imported: `std::core::fmt`,
`std::core::atomic`, `std::core::mem`, `std::core::intrinsics` and the others. An
import of a module that `std::core` does not hold is refused (`E0500`), and so are
an f-string that would make a `String` (`E0202`) and an `async function` (`E0233`),
whose types the library declares outside it. A program without the whole library
is built with those functions and globals of `std::core` it reaches, and no others.
A module of core that it uses nothing of writes no object and no IR file, and
`artifacts` in `build-manifest.json` lists the IR files that were written, for a
program that links by hand.

The runtime's freestanding entry (`_start`) is the program's entry point; it
captures the arguments, runs `main` and exits with its result.  The optimizer never
turns a freestanding program's code into a call to a C library function it
did not write (a byte loop into `memset`), since nothing would answer it.

`new` and `delete` allocate through the functions claiming the `alloc` and
`dealloc` language items, which the standard library declares outside `std::core` (a type with
its own `Allocate` uses that instead).  A `no_std` build has no such
declaration, and allocates through the runtime's `__cryo_alloc` and
`__cryo_dealloc`, which every runtime configuration defines: from libc's
heap in a hosted build, from the operating system's mappings in a
freestanding one.  The runtime's `__cryo_alloc` never returns null for a
request `new` makes: with no memory to give, it reports out of memory and
ends the process with 101, as the standard library's allocator does.  It
never returns null for a direct call either.  An alignment of 0 is taken as
1; one that is not a power of two is the caller's error, and the call panics
`alignment <align> is not a power of two` (exit 101 when nothing catches it)
rather than reporting out of memory, since no amount of memory serves it.
`new` never asks for such an alignment.  Both are weak, so a program that defines either itself replaces the runtime's.  A
program's own `__cryo_alloc` keeps the same contract: `new` stores into what it
returns unchecked, so it must not return null; with no memory to give it
reports that itself, or calls the runtime's
`__cryo_out_of_memory(size: u64) -> never`, which writes the report and ends
the process ([section 26.5](#265-memory)).

`![config(no_runtime)]` / `![config(not(no_runtime))]` gate a declaration on the
freestanding build flag, exactly like the OS atoms (`![config(linux)]`, …), and
`![config(panic_unwind)]` / `![config(not(panic_unwind))]` on the unwind panic
strategy.

**The runtime.** Every program links the Cryo runtime: the entry where a
program starts in Cryo, the panic funnel and check handlers, and for a
freestanding program its allocator and backtrace.  It is one library, the
`runtime/` directory beside the compiler and the stdlib, built in three
configurations - freestanding, hosted under `abort`, hosted under `unwind` -
whose declarations are gated on the options above.  The compiler that links a
program builds the configuration the program needs the first time it needs
it, and keeps it in `runtime/.bin/<triple>/<configuration>/`; the archive is
rebuilt when the compiler, a runtime source or the target changes.
`CRYO_RUNTIME` names another runtime source directory to use; one that holds
no `lib.cryo` is refused. Without it the runtime is the first of
`$CRYO_HOME/runtime`, `<bindir>/../runtime`, `<bindir>/../../runtime` (the
compiler's own directory, `<bindir>`) and the `runtime` directory beside the
stdlib that holds a `lib.cryo`; a build that links a program and finds none
is refused with `E0900`, which names `CRYO_RUNTIME`.

#### Panic strategies

A panic - `panic`, a failed `expect` or `unwrap` - ends in the runtime's
panic funnel, which reports `panicked at <file>:<line>:<column> in <function>:
<message>` on stderr (no column when it is unknown, no function when it has no
name), and below it the calls that led there ([section 26.3](#263-panics)). What happens next is the build's panic strategy, `panic = "unwind"` or
`"abort"` in `[compiler]`, or `--panic=unwind|abort` on the command line, which
takes precedence:

- **`unwind`**, the default for a hosted build: the panic unwinds the stack and
  each frame's destructors run on the way out ([section 26.3](#263-panics) lists
  what is not cleaned up). `catch_unwind` stops it and
  returns `Err(PanicInfo)`. A panic no `catch_unwind` stops reaches the catch
  the compiler wraps `main` in, which writes the report and exits with code
  101. The `main` that `cryo test` makes for a test program is wrapped the
  same way, so a failing test's destructors run before its report. A panic
  with no catch around it at all - in a module constant computed before
  `main` runs - finds nothing to unwind to: it writes its report and exits
  with code 101 without running destructors, on Windows as elsewhere.
- **`abort`**: the report is written and the process exits with code 101 at
  once. No destructor runs, and `catch_unwind` does not compile.
- A freestanding build (`no_runtime = true`) always aborts.

The report is one write (its first line cut short, before its newline, past 2047
bytes), so reports from two threads do not interleave. The process ends once:
the first panic to reach its exit ends it; a panic on another thread after
that writes its report and waits for the process to end; a panic on the same
thread - raised by an exit handler or a destructor the exit runs - ends the
process at once with code 101, and the exit handlers still queued do not run.

A failed runtime check - an index out of bounds, a division or remainder by
zero, a `match` no arm takes, an array allocation whose byte size overflows -
is a panic like any other, under every strategy and in a freestanding build:
it writes the same report, with the operands in the message where the check
has them (`index 5 out of bounds for length 3`), then aborts with exit code
101 or unwinds.

Under `unwind`:

- `PanicInfo.msg` is the runtime's per-thread copy of the message, so it reads
  back whole even when the panicking code built the message in a value the
  unwind destroyed. It stays valid until the same thread panics again. A
  message longer than 1023 bytes is cut at a character boundary and ends in
  `...`.
- An exception that foreign code raised (a C++ `throw`) and that unwinds into
  Cryo frames runs their destructors like a panic. `catch_unwind` catches it,
  with a `PanicInfo` whose message names it as a foreign exception and whose
  file is `<foreign code>`; the catch around `main` reports it the same way and
  exits 101.
- A forced unwind - a thread's exit or cancellation through the C library - is
  never caught: it runs the destructors of the frames it passes, passes over
  every `catch_unwind` and the catch around `main` without entering them (the
  frame that called `catch_unwind` drops nothing of its own on the way), and
  reaches the code that forced it.
- A panic raised while a panic on the same thread is unwinding - by a
  destructor the unwind runs - is not unwound. The panic being unwound is
  reported first, `panicked at <file>:<line>:<column> in <function>:
  <message>`, then the new one as raised again while unwinding, `panicked
  again while unwinding, at <file>:<line>:<column> in <function>: <message>`,
  and the process ends at once with exit code 101, as under `abort`: no
  further destructor runs, and no `catch_unwind` takes either panic. A panic
  a `catch_unwind` has taken is no longer unwinding, so a panic raised after
  the catch is reported and unwound as any other.

**Build profiles.** A build runs under a named *profile* that supplies a
default optimization level, debug-info setting and overflow checking, and
names the per-profile cache subtree. Two are built in:

| Profile           | Optimization | Debug info   | Overflow checks |
| ----------------- | ------------ | ------------ | --------------- |
| `debug` (default) | `O0`         | DWARF (`-g`) | on              |
| `release`         | `O2`         | off          | off             |

A build that names no profile is a `debug` build. Set another default in
cryoconfig, or pick one per build with `--release` / `--dev` (`--dev` = the
`debug` profile) / `--profile=NAME`:

```ini
[profile]
default = "release"                 # debug | release
```

An explicit `[compiler] optimize` overrides the level of the profile the
cryoconfig selects.  A profile picked on the command line (`--release`, `--dev`,
`--profile=NAME`) sets the level itself, over `[compiler] optimize`, so `--dev`
is always a fast debug build; `--opt-level=N` overrides everything; `-g` forces
debug info on regardless of profile. What a debugger makes of it is in
[section 26.9](#269-debuggers).

The level decides what runs over each module's IR before its object is
emitted.  At `O1`..`O3` that is LLVM's full optimization pipeline at that
level, and a module is given a copy of each small function it calls from
another module or from the standard library, which the pipeline inlines where
that pays and then discards.  At `O0` nothing is copied but `![inline]`
functions, and it is one light pass that keeps local variables in registers
instead of in memory and otherwise leaves the code as written, so a debug
build stays quick to compile and steps line by line. With debug information the
program's own functions are left out of that pass, so that a debugger finds each
of their variables ([section 26.9](#269-debuggers)).  `![inline]` functions
are inlined at every level, `O0` included.  The `.ll` a build writes when
asked (`emit_llvm`, `--emit-llvm`) is each module's IR as generated, with
`![inline]` calls inlined and before this optimization; at `O1`..`O3` the
copies are in it, marked `available_externally`.  A single-file
build's `-o <file>.ll` is the module after it, as its object would be
emitted, so it shows what the level does to the code.

**Build directory layout.** The final artifact is **hoisted** to the root of
`output_dir` so it runs as `build/<name>` regardless of profile; everything
else lives under a visible, per-profile cache (`target/<profile>/`) grouped by
**package origin** - the standard library (`std/`), the local project
(`local/`), and one subtree per third-party dependency (`<depname>/`):

```
build/
+-- <name>                          # hoisted final executable  (cryo run / [[bin]])
+-- lib<name>.a                     # hoisted final library     ([lib] target)
+-- target/
    +-- <profile>/                  # release | debug
        +-- <name>                  # per-profile build (the hoist source)
        +-- <name>.ll               # combined LLVM IR          (when emit_llvm)
        +-- build-manifest.json     # per-profile metadata + fingerprint
        +-- std/                    # standard library package
        |   +-- deps/  *.o          #   per-module objects: what the stdlib archive lacks
        |   +-- ir/    *.ll         #   per-module IR (when emit_llvm)
        +-- local/                  # the local project package
        |   +-- deps/  *.o
        |   +-- ir/    *.ll
        |   +-- incremental/        #   rebuild fingerprint
        +-- <depname>/              # one subtree per dependency
            +-- deps/  *.o
            +-- ir/    *.ll
```

An executable takes the standard library's code from an archive the stdlib
is compiled into once, in `<stdlib>/.bin/<triple>/prebuilt/<key>/`: its
`std/` objects hold only the generic instances the archive lacks, and a
library a `[[bin]]` derives from its own objects holds the same.  The body of
a library function the archive holds was checked when the archive was built, so
a program's build reads its declaration and checks its body only where the
program needs it: to make an instance of a generic one, or to inline it.  The key is
the compiler, every stdlib source, the target and the optimization,
debug-info and panic settings; when no archive has the build's key, the
compiler builds one first, with itself.  Where the stdlib lives is no part
of the key: a program names a stdlib file `stdlib/` followed by its path
below the stdlib's root, in a panic's location and in debug info, so an
archive is the same bytes whichever copy of the stdlib it was built from, and
a release ships the archives of the two built-in profiles (`--dev` and
`--release`) built.  A build on the
native heap (`native_alloc`), and a `[lib]` built on its own, compile the
stdlib modules they reach.

`cryo build` is incremental: if no input changed (sources, the C headers an
`extern "C"` block's `#include` read - the named header and every non-system
file it includes - the resolved knobs, the compiler binary, or the linked
stdlib) and the artifact still exists, the build is skipped (`<name> is up to
date`). Under `emit_llvm` each module's `.ll` is an artifact too, so one that is
missing makes the build run again. Pass `--no-incremental` to force a full rebuild and refresh the
manifest.

### 23.3 `[link]`

Native libraries to link, named by *intent* rather than by raw linker flag - so a project never has to juggle two similar lists.

```ini
[link]
system = ["ssl", "crypto"]          # system libraries        -> -l<name>
search = ["/usr/lib/llvm-20/lib"]   # extra -L dirs to resolve `system` libs
static = ["vendor/libhelpers.a"]    # local archives, passed to the linker by path
```

| Key      | Role                                                                                        | Linker form        |
| -------- | ------------------------------------------------------------------------------------------- | ------------------ |
| `system` | A library the linker finds on its default search path.                                      | `-l<name>`         |
| `search` | Extra directories to search - only needed for `system` libs that live off the default path. | `-L<dir>`          |
| `static` | A local archive in your project; linked by its path.                                        | the path, verbatim |

Per-OS overlays `[link.unix]` and `[link.windows]` carry the same three keys. Bare `[link]` is common (applied to every target); the overlay whose OS matches the effective target triple is appended on top, so a project can name a library differently per platform - or link a platform-specific archive - without a cross-compile dragging in the other OS's libs:

```ini
[link]
system = ["ssl", "crypto"]           # linked everywhere

[link.unix]
static = ["helpers/libhelpers-unix.a"]

[link.windows]
static = ["helpers/libhelpers-windows.a"]
system = ["ws2_32"]                  # winsock, windows targets only
```

A section named by a processor and a system is read for that target alone, after the two above. An archive of C code is for one processor, so a library that brings one for each says which is which:

```ini
[link.unix]
system = ["pthread"]

[link.x86_64-linux]
static = ["native/linux/libzstd.a"]

[link.aarch64-linux]
static = ["native/linux-aarch64/libzstd.a"]
```

The names are `x86_64-linux`, `x86_64-linux-musl`, `x86_64-windows`, `aarch64-linux`, `aarch64-linux-musl`, `aarch64-windows` and `aarch64-macos`; a build warns of a `[link.…]` section with any other name, which is read for no target. A program for Linux with musl reads the section with `-musl` and not the other, since C code compiled for glibc does not fit musl. A `--release-static` build reads the section of its target too.

The link line names every section's `search` directories, then every section's `static` archives, then every section's `system` libraries. A linker reads each archive and library once, in order, keeping only what an earlier input needs, so a library an archive calls into is found after the archive that needs it. Every section's lists, and the bytes of every `static` archive, are inputs of the build: a build after one of them changes links the program again, though no source changed.

A program is linked with the LLD that comes with Cryo, `lib/lld/ld.lld` (`ld.lld.exe` on Windows) of the install or checkout the compiler is in. The C driver starts it, with the start files and libraries of its toolchain, and no other LLD on the machine is used. The directory is looked for as the [runtime's](#232-compiler) is: below `$CRYO_HOME`, one and two directories above the compiler's, then beside the stdlib. A link that finds none is refused with `E0707`; it does not take another linker instead. `lib/musl`, the C library of a program for Linux with musl, is looked for in the same places and refused in the same way.

A `CRYO_CC` that names a linker, with `-fuse-ld` or `--ld-path`, links with that one: `CRYO_CC="gcc -fuse-ld=bfd"` links with GNU ld. A static library built by gcc for link-time optimization (`-flto`, with no ordinary code beside it) needs it, since LLD cannot read one. On Linux to build for Windows, GNU ld is no choice: binutils' relocates thread-local offsets, so a program it links faults on its first thread-local access once Windows moves the image.

A `static` list can name a linker script, which is written in GNU ld's language. LLD reads one that names inputs, symbols and versions for a Linux program. One that lays out sections (`SECTIONS`) or includes another file (`INCLUDE`), and any script for a Windows program, is linked by the linker the C driver runs by itself.

A Windows program is linked with 8 MiB of stack for its main thread, and for each thread started with no stack size of its own, whichever linker links it. On Linux both are the system's to set, 8 MiB by default; a program with musl gives each such thread 8 MiB.

A library's `[link]` sections are its own: a program that depends on it, directly or through another library, links what every one of them declares, with no `[link]` of its own for them. A relative `search` directory or `static` archive in a library's sections is read from the library's directory.

`[link.release-static]` carries the same three keys and is read only by a `--release-static` build, which links it in place of `[link.unix]`: the unix overlay names the host's shared libraries, which a program built this way is not to need, and this section names their static equivalents. The program holds LLVM and the C++ runtime, and loads the C library of the system it runs on. The compiler's own project uses it for the static libclang archive its release links; LLVM's static archives come from `llvm-config` either way.

```ini
[link.unix]
static = ["/usr/lib/llvm-20/lib/libclang-20.so.1"]

[link.release-static]
static = ["../.toolchains/libclang-static/libclang.a"]
```

> Migrating from pre-1.0: `link_libs` -> `[link] system`, `link_paths` -> `[link] search` (or `[link] static` for a local archive). `[compiler] args = ["--emit-llvm"]` -> `emit_llvm = true`. `[compiler] include_paths` -> `[project] source_paths`. `[project] target` -> `[project] target_triple`.

### 23.4 Multi-target: `[lib]` and `[[bin]]`

A project can build a library and one or more executables from one source tree. `[lib]` declares the library; each `[[bin]]` (array-of-tables) declares an executable. When present these take precedence over the single-target `[project] target_type` / `entry_point`.

`cryo build` of a project with `[[bin]]` targets builds the executables only: its `[lib]` is what a project depending on it compiles (a dependency is compiled from its source, never linked from an archive). A project with a `[lib]` and no `[[bin]]` builds `lib<name>.a`.

**A library's namespace is the one its `lib.cryo` declares.** The library's `source_dir` holds a `lib.cryo`, and the `namespace` line at its top names the library: a program depending on it imports that namespace (`import Json5;`). No cryoconfig key names it. A dependency whose `[lib]` has no `lib.cryo`, or whose `lib.cryo` declares no namespace, is E0509. A library has that one top-level namespace: every file of the package declares it or a namespace below it (`Json5::reader`), and a file declaring any other (`Helper`, or `Json5Extra`, which only begins with it) is E0510, so what a program can import from a library is exactly what lies under the name it imports. Both rules hold in the library's own project too, in every build of it that indexes the library's `source_dir`, so a library is refused where it is written rather than where it is first used; there the library's files are those under its `source_dir`, and a binary's entry point outside that directory is the program's (E0509 and E0510 name the package "the program"). `cryo init --library` writes a `lib.cryo` beginning with the library's name as its namespace (`regex` -> `namespace regex;`, `my-lib` -> `my_lib`).

```ini
[lib]
name       = "mylib"
source_dir = "src/mylib"

[[bin]]
name        = "mytool"
entry_point = "src/main.cryo"
```

### 23.5 `[dependencies]`

Each entry is a package of the registry, a directory on this machine (`path`) or a git repository (`git`). `cryo fetch` resolves them and writes `cryoconfig.lock`.

```ini
[dependencies]
cryo-tar = "^0.1"
mylib    = { path = "../mylib", version = "0.1" }
regex    = { git = "https://github.com/jakelequire/regex", version = "0.1" }
pinned   = { git = "https://example.com/pinned.git", tag = "v2.0.1" }
edge     = { git = "https://example.com/edge.git", branch = "next" }
exact    = { git = "https://example.com/exact.git", rev = "4f1c0d2e9a7b3c5d6e8f0a1b2c3d4e5f6a7b8c9d" }
```

A dependency is a library: its `cryoconfig` has a `[lib]` section, and the namespace its `lib.cryo` declares is the one a program imports it by. **A library's version is the `version` key of its `[lib]`** - `MAJOR.MINOR.PATCH`, optionally with a pre-release (`1.0.0-rc.1`) and build metadata after `+` - and nothing else: no git tag, branch name or lock entry says what version a library is. A cryoconfig whose `[lib] version` is not a version is refused when it is read. `cryo init --library` writes `version = "0.1.0"`, and a library's build names its version (`Building regex 0.1.0 [debug]`).

**A registry dependency** is `name = "<requirement>"`, or the same as a table, `name = { version = "<requirement>" }`: the package of that name, 1 to 64 characters of `a`-`z`, `0`-`9` and `-`, at a version the requirement accepts. A build reads the version from `cryoconfig.lock` and the package's files from the cache, as it does a git dependency's commit, and downloads nothing; only the commands that follow ask the registry. `cryo add <name>` writes the entry, `cryo remove <name>` takes one out, and `cryo fetch` and `cryo update` choose the versions and download them (below). The registry is `https://api.pkg.cryolang.org`, unless `--registry URL` or else the environment's `CRYO_REGISTRY` names another (`CRYOPKG_REGISTRY` is read when `CRYO_REGISTRY` is not set).

A git dependency names a commit by at most one of `tag`, `branch` or `rev` (a commit id); with none, it is the head of the repository's default branch. It may set `subdir` (the path to the dependency's `cryoconfig` inside the repo). Tags are never required, and Cryo never searches a repository's history or tags for a version. The name on the left of a `path` or `git` entry is local to the cryoconfig that writes it: it labels the dependency in messages and names its output folder, and nothing else.

**The version requirement.** A path or git dependency may write `version = "<requirement>"`, and a registry dependency is one: the versions of the library it accepts, checked against the library's `[lib] version` by every `cryo fetch`, `cryo update` and build. A requirement that is not met fails, naming the requirement and the version found, and shows the entry that accepts the version found. A requirement is a version, whole or in part, after an optional operator, or several of them:

| requirement | accepts |
|---|---|
| `1.2.3`, `^1.2.3`, `1.2`, `1` | that version and later ones below the next major: below 2.0.0 |
| `0.2.3`, `^0.2.3`, `0.2` | below 1.0.0 the minor version breaks: 0.2.3 (0.2.0) and later, below 0.3.0 |
| `0.0.3` | 0.0.3 only |
| `~1.2.3`, `~1.2` | below the next minor: below 1.3.0 |
| `=1.2.3`, `=1.2` | 1.2.3 only; every 1.2 |
| `>1.2.3`, `>1.2` | above 1.2.3; 1.3.0 and later |
| `>=1.2`, `<2` | 1.2.0 and later; below 2.0.0 |
| `<=1.2.3`, `<=1.2` | up to 1.2.3; up to the last 1.2 |
| `1.2.*`, `1.x`, `*` | every 1.2; every 1; every release (`*`, `x` and `X` are one) |
| `1.2 - 2.3` | `>=1.2, <=2.3` |
| `>=1.2, <1.5`, `>=1.2 <1.5` | what every part accepts |
| `^1.4 \|\| ^2` | what either alternative accepts |

A pre-release version is accepted only by a requirement, or an alternative of one, that names a pre-release of the same `MAJOR.MINOR.PATCH`, and orders below its release; two pre-releases of one release order identifier by identifier, numbers by value (`rc.9` before `rc.10`) and before words. A git dependency's library must say its version, and a registry package's must be the version it is locked at; a path dependency's must when the entry writes a requirement. A git dependency pinned by a `tag` that names a version (`v0.2.0`, or `0.2.0`) must find that version in the tagged commit's `[lib] version`, or `cryo fetch` refuses it and shows the `rev` that takes the commit anyway; a tag that names no version (`stable`) is not compared.

**One version of each library.** A build holds one version of each library, however many cryoconfigs in the dependency graph name it, the program's and every dependency's alike. A git library is its repository, the same however its URL is spelled (`https://Example.com/acme/json5.git/`, `https://example.com/acme/json5` and `git@example.com:acme/json5` are one repository: the scheme, a `user@`, a trailing `/` and `.git` dropped and the host in lower case; a `file://` URL is its path as written), with the `subdir` the entry names; a path library is its directory; a registry library is its package's name. Every entry naming a library takes part:

- **One major version.** The versions that may replace one another without breaking a program share a major version (`2.x`), or below 1.0.0 a minor too (`0.2.x`). Each entry asks for one such series: its requirement's, or with none, that of the version its own ref names; a requirement that accepts versions of more than one (`>=1.2`, `^1 || ^2`) asks for none. Entries asking for two series are refused by `cryo fetch` and by every build, naming each entry, the cryoconfig that writes it and the version it names, and showing the change that builds the newest version named: the program's entry rewritten to name it, or the entry a version of the dependency asking for an older series would write.
- **One version that meets every requirement.** Each entry's own version must meet its own requirement (the refusal above). Of the versions the entries name, the build takes the newest that every requirement accepts, for all of them: the program taking tag `v1.2.0` with `version = "1.2"` and a dependency taking tag `v1.5.0` with `version = "1.5"` both build 1.5.0, and `cryo fetch` says so. When no version named meets every requirement, it is refused, naming each requirement and the version its entry names, and showing the entries rewritten to accept the newest.

The version chosen decides which dependencies the library brings in, so the graph is walked again with each choice until every library is built at the version chosen for it. The lock pins every entry's own ref, and every build makes the same choice from it.

**Fetching and updating.** `cryo fetch` pins each git dependency to a commit: the one the lock already records while the entry's ref is unchanged and the recorded version still meets the requirement, otherwise the one the ref names now. `cryo update` takes the commit every ref names now, so a `branch` dependency, or one on the default branch, moves to the branch's newest commit, its version checked again.

`cryo fetch` keeps a registry package at the version the lock records while every requirement on it, the program's and its dependencies', accepts that version. Otherwise, and for every registry package under `cryo update`, it takes the newest version they all accept: never a yanked one, and one whose `[package] cryo` requirement accepts this toolchain before a newer one whose does not. A version the lock records stays even when it has since been yanked. When it has asked the registry about a package, it warns that the package is deprecated, or that the version chosen is yanked or made for another toolchain. When no version meets every requirement, it fails, naming each requirement and the versions the registry has.

The archive chosen is downloaded once, into `registry/` in the cache, and refused unless its SHA-256 is the one the registry lists for that version. A published version never changes, so a registry that lists another checksum than the one the lock records for the same version is refused, by `cryo update` too. Its files are then unpacked, refusing an archive that holds a link or a path outside the package, or that expands past 256 MiB or 100,000 files and directories. A package already in the cache is not asked for again, so `cryo fetch` needs no network while the lock and the cache hold everything.

`cryo add <name>` writes `<name> = "^<version>"` for the newest version, or the requirement given after the name, under `[dependencies]` in the project's cryoconfig, changing no other line, and then fetches. When the project does not resolve with the new entry, the cryoconfig is put back as it was.

**The lock.** `cryoconfig.lock` (JSON, `schema_version` 3, or 4 when it holds registry packages or native libraries, 23.6) pins each git dependency, found by its repository, however the URL is spelled, and the ref its entry writes (never by the name on the left): the library's `version`, the `commit` the ref resolved to, and the `content` hash of that commit's files, `sha256-<hex>` over every file in the byte order of its path, each as its path, a NUL, its length in decimal, a NUL and its bytes. The bytes are the ones git stores, so the hash is the same on every host. A registry package is pinned in the `registry` array by its `name`, with its `version`, the `checksum` of the archive the registry published (`sha256-<hex>`) and the `content` hash of its files. A project whose lock has no registry packages and that has a `cryopkg.lock` beside its cryoconfig takes them from there at its first `cryo fetch`, which reads that file once. **Every build checks the cached files against `content`** and refuses a dependency whose files differ, naming it and the remedy: `cryo fetch` extracts the commit again. `cryo fetch` keeps an extraction that still matches, extracts any other afresh, and records the hash from what it extracted, so the lock's hash always comes from git. A lock that is there and is not one - one with a merge conflict in it, for instance - is refused by a build and by `cryo fetch`, naming where it stops being JSON; `cryo update`, which chooses every version again, writes a new one. A schema 2 lock (no content) builds nothing until `cryo fetch` rewrites it; a build never writes the `packages` section.

A path dependency names a directory holding a `cryoconfig`, relative to the cryoconfig that writes it. One that names a directory that does not exist, or one without a `cryoconfig`, fails the build and names the dependency.

**How a program names a dependency's code.** An import names a dependency's modules by the namespaces its files declare (`import Json5;`), exactly as it names the program's own. A dependency entry takes no second name for them: `alias` is refused.

- **A top-level namespace belongs to one package in a build.** Two packages declaring the same one (`Util` in the program and in a dependency, or in two dependencies) is E0507, naming both packages and a file of each; so is a package declaring `std`, the standard library's. The program counts as a package.
- **A package names only what its own cryoconfig declares.** A module path written in a package names that package's own modules, the standard library's, a vendored C library's (of the C libraries packages declare, its own alone, 23.6), and those of the dependencies its own `[dependencies]` lists. Naming a module of any other package in the build - one the program declares but the package does not, or one only a dependency of a dependency declares - is E0508, naming the package to add and the cryoconfig to add it to. This holds for the program too: it names its direct dependencies, not theirs. A package never names the program that uses it.

**What a git dependency may name.** Every cryoconfig in the dependency graph writes these values, the dependencies' own included, so they are checked before anything is done with them, and a refused one fails as soon as its cryoconfig is read:

- The URL is `https://host/path`, `ssh://[user@]host/path`, `user@host:path`, or `file:///path` for a repository on this machine. `http://` and `git://`, which carry no encryption, a local path written without `file://`, and any other transport are refused.
- Neither the URL, its user, its host, nor a `tag`, `branch` or `rev` value may begin with `-`, and none may hold a space or a control character, so that no value is ever read by git or ssh as an option.
- A commit read back from `cryoconfig.lock` must be a full 40-digit commit id.
- A `file://` repository may be named by the program, and by a package that is itself on this machine: one reached from the program through path dependencies and `file://` repositories alone. A package fetched from an `https` or `ssh` repository or from the registry, and every package below it, names only remote repositories, so a repository nobody on this machine controls cannot point the build at this machine's files.

A git dependency's repository and the files of its pinned commits are cached under a directory named by the first 16 hex digits of the SHA-256 of its repository's identity (the URL with the spelling differences above removed) and that identity's last path segment (`<16 hex digits>-json5`), so every spelling of one repository shares an entry, two repositories never do, and a cached file's path stays the same length however long the URL is: the bare clone in `git/<id>`, a commit's files in `src/<id>/<commit>`. A registry package's files are in `src/registry/<name>-<version>-<first 16 hex digits of the checksum>`, and the archive they came from in `registry/`, under the same name with `.tar.zst`.

A commit's files are extracted from the bare clone as git stores them, each blob's bytes as they are: there is no working tree, so no line-ending conversion, no `.gitattributes` filter and no hook applies, and one commit is the same bytes on every host. Each file is made read-only once written, so an editor or a stray tool does not change a cached commit by accident (the content check refuses one changed on purpose). They are written beside their place and moved into it once all are there, so an interrupted extraction never reads as done, and the next one removes what it left. A commit holding a submodule, a symbolic link, or a path with an empty, `.`, `..` or `.git` segment, a `\` or a `:`, is refused, naming the dependency. A build whose extraction is missing makes it again from the bare clone, which is local; a build never fetches. Builds and tests running at once share the cache, so a process clones, fetches, extracts or checks a repository's entries only holding that repository's lock, the directory `git/<short id>.lock` beside its bare clone; a lock left by a process that died is cleared once it is an hour old.

Each `git` process the build or `cryo fetch` starts may use only the transport its URL names (`-c protocol.allow=never` plus that one), and is given every URL and path after `--`.

**Fetching runs nothing of a package, and building runs what it runs while compiling.** `cryo fetch` copies files, with `git` and nothing else: a package has no fetch hook. It has no build script either, and its C files (23.6) are compiled by the C compiler that links the program. But a `#` call in its code, or in a macro of it the program calls, runs on the machine that builds, and may read and write files, start programs and reach the network, as the finished program may ([section 3.1](#31-running-code-while-compiling)). `cryo build`, `cryo check` and `cryo test` therefore run code of the packages a project depends on, and so does an editor its user has allowed to. Where a package is not trusted, fetch it and read it before building with it.

### 23.6 `[native.<name>]`

A C library the package uses: where a copy of it is found, and the headers its bindings are generated from. The package's own files import it as `vendor::<name>` (13.3), so a program that depends on the package installs nothing in the machine's registry and writes no `[link]` section for it.

```ini
[native.zstd]
headers = ["zstd.h", "zstd_errors.h"]   # bound as `vendor::zstd`
system  = "zstd"                        # the system's copy: -lzstd

[native.zstd.bundled]                   # the source to build when the system has none
source_dir   = "native/zstd"
files        = ["lib/common/*.c", "lib/compress/*.c", "lib/decompress/*.c"]
include_dirs = ["lib"]
defines      = ["ZSTD_DISABLE_ASM"]
```

| Key            | Section    | Role                                                                                                   |
| -------------- | ---------- | ------------------------------------------------------------------------------------------------------ |
| `headers`      | `[native]` | The headers bound, as an `#include` names them. Required.                                               |
| `system`       | `[native]` | The libraries linked from the system's copy, one name or a list, each as `-l` takes it.                 |
| `use`          | `[native]` | `"system"` or `"bundled"`: the copy the program asks for (below).                                       |
| `source_dir`   | `.bundled` | The directory of the bundled source, relative to the package. Required in the section.                  |
| `files`        | `.bundled` | The `.c`, `.s` and `.S` files compiled, relative to `source_dir`. `*` in the last segment stands for any characters. Required in the section. |
| `include_dirs` | `.bundled` | `-I` directories, relative to `source_dir`.                                                             |
| `defines`      | `.bundled` | Macros, `NAME` or `NAME=VALUE`.                                                                         |

A library names a `system` copy, a `.bundled` one, or both. `<name>` is a C identifier, and not the name of a type the headers declare, since a module and a type share one namespace (13.6).

**Which copy a build uses.** The system's when it has one, and otherwise the bundled source. The system has a copy when the C compiler that links the program finds every header and links an empty program with every `system` name, the program's own `[link] search` directories included; where `pkg-config` knows the library, named as `system`'s first name is with or without `lib`, the directories it reports are searched too, for a build of this machine's own target. The answer is kept in the machine's package cache and asked again when the compiler, the search directories or a header found changes; `cryo fetch` always asks again, so run it after installing a library whose bundled source a build has been using. When neither copy is there, the build fails, naming the library, the package that declares it, what was not found and what to install.

The program decides with `use` in its own cryoconfig, for the library of that name in every package of the build. The section may hold nothing else, when only a dependency declares the library; a `use` in a dependency's cryoconfig is ignored.

```ini
[native.zstd]
use = "bundled"     # build the packages' own source, whatever the system has
```

**Building the bundled source.** The C compiler that links the program compiles each file with `-O2`, in the source directory, and the objects are kept as one archive in the machine's package cache, `native/<package>-<name>-<key>`, where the key is the source's content, the section's keys, the compiler and the target. It is built once for each, and any change of one builds it again. A build for another target compiles it with that target's compiler, the one its link uses. A build that links nothing (`cryo check`, `--no-link`) reads the headers and compiles no C.

**What the lock records.** For each library and system built for, `cryoconfig.lock` records in its `native` array the `package`, the `library`, the `target` (`x86_64-linux`, `x86_64-linux-musl`, `x86_64-windows`), the `source` that satisfied it (`system` or `bundled`) and its `version`: the system copy's as `pkg-config` gives it, empty when it knows none, or the bundled source's content hash. `cryo fetch` looks for each library, compiles the ones it has to and records them; a build records a library that is satisfied otherwise than before and says so; under `--locked` it refuses it instead.

Every library declared is linked, whether or not a file imports it. A program's C code has one namespace for all of its symbols, so two packages that bundle two versions of one library define the same functions twice, and the linker takes each from the first archive that has it: give both the system's copy, or the same version.

Every value is checked as the cryoconfig is read. A `system` name is letters, digits and `.`, `_`, `+`, `-`; a path is relative, inside the package and written with `/`; `files` names source and never an archive or an object. A package therefore chooses what is compiled from its own files, and cannot pass an option to the C compiler or name a file outside itself.

### 23.7 `[test]`

Defaults for the test runner; forwarded to the spawned test binary unless overridden on the CLI.

```ini
[test]
format = "pretty"                   # plain | pretty | compact
color  = "auto"                     # auto | always | never
```

### 23.8 `[package]`

What the registry shows about a library, and what its archive leaves out. A build reads none of it; `cryo fetch` asks the registry for each version's `cryo` when it chooses one (23.5).

```ini
[package]
description = "Tar archives: read, write and safely unpack them."
license     = "MIT"
repository  = "https://github.com/example/tar"   # an https:// address
keywords    = ["tar", "archive"]
categories  = ["compression"]
cryo        = ">=1.1"                            # the toolchains it builds with
exclude     = ["tests/large", "notes.md"]        # left out of the archive, with all they hold
```

**What is published.** `cryo pkg pack` writes a library's archive and `cryo pkg publish` uploads it: the project of the cryoconfig in the directory named, which needs a `[lib]` with a `version` and with a name the registry takes (23.5). The archive holds every file below that directory, under `package/`, but a `.git` wherever it is, `.cryo`, the build's `output_dir`, a `.tar.zst` at its top and what `exclude` names. `pack`, and `publish --dry-run`, list them, so what is about to be public can be read first, and a path in `exclude` with nothing at it is warned of. The same files always give the same bytes, on any machine whose files have the same permissions.

The registry reads the cryoconfig as TOML, so a library's has every text value in quotes: `optimize = "O2"`, where a build alone also takes `optimize = O2`.

**A package is source.** It is refused when it could not be built elsewhere, by a dry run and by `pack` too:

- a file of it is a compiled library (`.a`, `.lib`, `.so`, `.so.1`, `.dll`, `.dylib`): C code a package brings is source, in `[native.<name>.bundled]` (23.6);
- a file below the library's `source_dir` imports `vendor::<name>` and the cryoconfig declares no `[native.<name>]`: that import is of a library registered with `cryo vendor` on the author's machine alone;
- it holds a link, or its archive is more than 16 MiB.

`publish` refuses a library with a path or git dependency as well, since the registry holds only what it can promise stays there.

**A published version never changes**, and is never deleted. `cryo pkg yank` keeps `cryo add`, `fetch` and `update` from choosing a version, while a project whose lock has it keeps building; `cryo pkg deprecate` says what to use instead of a package and takes nothing away. Both are undone with `--undo`.

**The account.** A change is made with an API token of one of the package's owners: `CRYO_TOKEN`, or the one `cryo pkg login` kept for the registry the command asks. `login` keeps it in `registry-tokens.json`, in `$CRYO_HOME`, or else `$XDG_CONFIG_HOME/cryo` or `~/.config/cryo`, and on Windows `%LOCALAPPDATA%\cryo`. On Linux the file is readable by its user alone; on Windows it has the permissions of its directory, and `%LOCALAPPDATA%` is closed to other users. A kept token is sent to the registry it was kept for and no other, and no token is sent to an address that is neither `https://` nor on this machine. Reading the registry sends none.

### 23.9 Target Files

`target_triple` and `--target=` take the name of a target or the path of a target file, which ends in `.target`. `cryo target list` prints Cryo's own targets and how far each is supported:

| Target                      | Support | What it is                                                                  |
| --------------------------- | ------- | --------------------------------------------------------------------------- |
| `x86_64-pc-windows-gnu`     | tested  | Windows                                                                     |
| `x86_64-unknown-linux-gnu`  | tested  | Linux                                                                       |
| `x86_64-unknown-linux-musl` | tested  | Linux, with the C library in the program                                    |
| `aarch64-unknown-linux-gnu` | builds  | Linux on ARM64                                                              |
| `aarch64-pc-windows-gnu`    | builds  | Windows on ARM64                                                            |
| `arm64-apple-macosx`        | builds  | macOS on ARM64                                                              |
| `x86_64-unknown-none-elf`   | builds  | no system at all: a kernel, or anything else that runs first on the machine |
| `aarch64-unknown-none-elf`  | builds  | the same on ARM64                                                           |

There are two levels of support:

- **Tested**: programs built for the target are run at each check of Cryo itself. A change that breaks one is not made.
- **Builds**: programs are built for the target at each check, and not run. A change that stops them from building is not made. One that makes them do something else can go unnoticed for a while: the tests are run on such machines by hand, now and then, and not for every change.

The level says how often a target is checked, and not how much of Cryo is there:

| Target                      | Standard library | Linked by                                  | Linked on      | Cryo itself runs there |
| --------------------------- | ---------------- | ------------------------------------------ | -------------- | ---------------------- |
| `x86_64-pc-windows-gnu`     | all of it        | a C compiler for mingw-w64                 | Windows, Linux | yes                    |
| `x86_64-unknown-linux-gnu`  | all of it        | `cc`                                       | Linux          | yes                    |
| `x86_64-unknown-linux-musl` | all of it        | Cryo alone                                 | Windows, Linux | as on any Linux        |
| `aarch64-unknown-linux-gnu` | all of it        | `cc`, or `aarch64-linux-gnu-gcc` on x86-64 | Linux          | yes                    |
| `aarch64-pc-windows-gnu`    | all of it        | `aarch64-w64-mingw32-clang`                | Windows, Linux | not yet                |
| `arm64-apple-macosx`        | all of it        | Cryo alone                                 | Windows, Linux | not yet                |
| `x86_64-unknown-none-elf`   | `std::core`      | Cryo alone, as a target file says          | Windows, Linux | no                     |
| `aarch64-unknown-none-elf`  | `std::core`      | Cryo alone, as a target file says          | Windows, Linux | no                     |
| a system of your own        | the parts it has | Cryo alone                                 | Windows, Linux | no                     |

Where a target is not linked, a build for it stops at its object files. A target made by a target file is checked as little or as much as you check it. What is special to each target follows below.

A target file makes another target of one of these. It is written as a cryoconfig is, and says only what it changes:

```ini
# kernel.target
[target]
name       = "my-kernel"                 # names the directories it is built in
based_on   = "x86_64-unknown-none-elf"   # one of `cryo target list`

[code]
red_zone   = false                       # may a function keep data below the stack pointer
fixed_address = true                     # does the program run only where it is linked for
code_model = "kernel"                    # small | kernel | medium | large
features   = "+popcnt"                   # processor features, added to the base's

[link]
script     = "linker.ld"                 # the linker script, from this file's directory
entry      = "kernel_entry"              # the symbol the program starts at
```

- The keys of `[target]` are needed; every other may be left out. A key, a section or a value that is not understood is an error, never a warning: a misspelt `red_zone` would be a kernel that fails now and then.
- `code_model` says where the program may lie: `small` below 2 GiB, `kernel` in the topmost 2 GiB, `medium` with its large data anywhere, `large` anywhere. ARM64 has `small` and `large` only: a `small` program there may lie anywhere, as long as all of it is within 4 GiB.
- `red_zone = true` is refused for ARM64, whose code never keeps data below the stack pointer.
- `fixed_address = true` links a program for Linux with musl for one place in memory, for a system that loads no other. Without it the system puts the program somewhere else on each run, which makes an attack on it harder. A program for no system always has a fixed address, so `false` is refused there, and `true` is refused for Windows and for Linux with glibc.
- `features` takes the names LLVM has for the processor's features, each with `+` or `-` before it and a comma between two. They are added to the base's, so one named in both is as the file says.
- `script` is given to the linker as it is. Without `entry` the program starts where the script's `ENTRY` says; a symbol that nothing defines is refused.
- `subsystem` stands in a file based on `x86_64-pc-windows-gnu`, and makes a program the UEFI firmware starts: `efi_application`, `efi_boot_service_driver` or `efi_runtime_driver`. The file it makes ends in `.efi`.

The path in `target_triple` starts from the cryoconfig's directory, and the one in `--target=` from the working directory. Whatever the file says is part of what a build is reused for, and so is the text of the linker script: a build after a change of either is made again.

**Linux with musl.** A program for `x86_64-unknown-linux-gnu` loads the C library of the system it runs on, glibc, and needs one at least as new as that of the machine it was linked on. A program for `x86_64-unknown-linux-musl` has its C library in it, [musl](https://musl.libc.org), which comes with Cryo: it is one file that runs on any x86-64 Linux, and in a container that holds nothing else.

```sh
cryo build --target=x86_64-unknown-linux-musl
```

Cryo's linker links it alone, so this works the same on Linux and on Windows, with no C compiler, no linker and no library of the machine's. What differs from a program with glibc:

- Every library it links is a static one, `lib<name>.a`, built for musl. Those of a Linux system are built for glibc and do not fit. For a library of your own build, name its directory in `[link] search`. `std::net::tls` needs OpenSSL built that way.
- A package's C library ([section 23.6](#236-nativename)) is compiled from the source the package bundles; the system's copy is not looked for, and a package that bundles none is refused. Its C source needs a C compiler: `cc` on Linux and `clang` on Windows, unless `CRYO_CC` names another.
- C headers that the program imports are musl's.
- It loads no shared library while it runs: `dlopen` and `std::ffi::library` always fail.
- Memory is slower to get and to give back. A program that makes and frees many small objects, most of all in several threads at once, takes several times as long as with glibc; one that does not is as fast.
- A few functions that `std::ffi::libc` declares are glibc's alone, and a program that calls one does not link: `arc4random` and its kind, `execveat`, `fcloseall`, `on_exit` and `pvalloc`.
- It has musl's behaviour where C libraries differ: the name of a host is looked up in `/etc/hosts` and DNS alone, whatever `nsswitch.conf` says, and text is always UTF-8, whatever the locale.
- musl's license asks that its notice, `THIRD_PARTY_LICENSES/MUSL-LICENSE.txt` of an install, goes with a program that you give to others.

ARM64 Linux has no musl here yet: a build for `aarch64-unknown-linux-musl` stops at its object files.

**ARM64 Linux.** A program for `aarch64-unknown-linux-gnu` has the whole standard library. Cryo runs on ARM64 Linux itself, and there this is the target of a build that names none, linked by `cc`. On x86-64 Linux it is linked by the C compiler for ARM64, `aarch64-linux-gnu-gcc`, which a distribution has as a package (`gcc-aarch64-linux-gnu` on Debian and Ubuntu), unless `CRYO_CC` names another. On Windows a build stops at its object files.

```sh
sudo apt install gcc-aarch64-linux-gnu qemu-user
cryo build --target=aarch64-unknown-linux-gnu
qemu-aarch64 -L /usr/aarch64-linux-gnu build/app
```

The last line runs it on a machine with another processor, in an emulator. What differs from x86-64:

- `std::sys::syscall` declares the calls the ARM64 kernel has. It never had the older form of a few, such as `open`, `stat`, `fork` and `poll`, so `Syscall::open` and `sys_open` are unknown names there; `openat`, `newfstatat`, `clone` and `ppoll` are on both.
- The kernel's pages are 4, 16 or 64 KiB, as it was built. Ask `libc::sysconf(libc::_SC_PAGESIZE)` and count on no size.
- A thread's stack is 128 KiB or more, where on x86-64 it is 16 KiB or more.
- The processor lets other threads see two writes in another order than they were made, where x86-64 does not. A program that gave an atomic operation too weak a `MemoryOrder` may work on x86-64 and fail here, and an emulator on x86-64 does not show it.
- A whole number divided by zero still panics, and so does one whose result does not fit: the check is Cryo's own.

**ARM64 Windows.** A program for `aarch64-pc-windows-gnu` has the whole standard library. On Linux and on Windows it is linked by `aarch64-w64-mingw32-clang`, unless `CRYO_CC` names another. That compiler comes with [llvm-mingw](https://github.com/mstorsjo/llvm-mingw): unpack its release for your machine and put its `bin` on `PATH`. Cryo itself does not run on ARM64 Windows yet.

```sh
cryo build --target=aarch64-pc-windows-gnu
```

The program needs nothing but what Windows 10 and later have. What differs from x86-64:

- Two writes may be seen by other threads in another order, as on ARM64 Linux above.
- `std::net::tls` needs OpenSSL built for ARM64, which MSYS2 has as `mingw-w64-clang-aarch64-openssl`. Name its directory in `[link] search`.
- A C function with variable arguments takes none of them in a float register. Cryo passes them so; assembly that calls one must do it too.

**ARM64 macOS.** A program for `arm64-apple-macosx` is linked by Cryo alone, on Linux and on Windows, and signed as every program on those machines has to be. No Mac and nothing of Apple's is needed for that: the linker reads which functions macOS has from a list that comes with the standard library. A library of macOS that the list does not cover is named with a list of its own, a `.tbd` file, under `static` in `[link.aarch64-macos]`.

It has the whole standard library. A program runs on macOS 11 and later, or from the version on that the triple names:

```sh
cryo build --target=arm64-apple-macosx14.0
```

- A C function with variable arguments takes all of them on the stack. Declare it with `...` as C does: with the arguments named one by one it works on other systems, and reads something else there.
- A weak definition is all the linker needs to keep one of several copies of generic code.
- The linker leaves debug information in the object files there, so Cryo puts those of a debug build into the program, which names functions and lines in its reports wherever it runs. `strip` takes the names away.
- Two writes may be seen by other threads in another order, as on ARM64 Linux above.
- `std::net::tls` needs OpenSSL built for macOS, which is not part of the system.
- `SystemMemory` says of `committed_bytes` what processes hold of their own, since macOS promises no memory ahead of its use.

**No system.** A program for `x86_64-unknown-none-elf` or `aarch64-unknown-none-elf`, or for a target based on one, is always built with `no_std`, without the C runtime and with `panic = "abort"`; the cryoconfig need not say so. On x86-64 its code keeps no red zone, since an interrupt may be taken on the stack in use, and uses no vector or floating-point register, since a kernel does not save them. `f32` and `f64` therefore need a target file that switches the registers on: `features = "-soft-float,+x87,+mmx,+sse,+sse2"`.

On ARM64 its code reads and writes nothing off its boundary, which the processor refuses until the program has turned the translation of addresses on; a program that does so first may say `features = "-strict-align"`. The code does use the vector and floating-point registers, which the processor keeps switched off at the start, so the first thing a program does is to switch them on, or it says `features = "-fp-armv8,-neon"` and computes with whole numbers alone:

```cryo
![aarch64]
![arch(aarch64, att)]
asm {
    .globl start
    start:
        mov x0, #(3 << 20)      // the two bits of CPACR_EL1 that let them be used
        msr cpacr_el1, x0
        isb
        adrp x0, stack_top      // from the linker script
        add x0, x0, :lo12:stack_top
        mov sp, x0
        bl kernel_main
}
```

No gate of a system holds (`![config(linux)]`, `![config(windows)]`, `![config(unix)]`).

**The link.** With a `[link]` section the linker that comes with Cryo links the program alone: no C compiler is started, and no start file and no C library comes into it. `[link]` of the cryoconfig still names libraries of the project's own. Such a program starts where its target says, so it needs no `main`. On a target that has a system, the project sets `no_runtime = true`, without which it is refused. Without a `[link]` section a program for no system stops at its object files.

**A system of your own.** A target file can name a system that Cryo does not know, an operating system you write for one, and say where the code is that makes the standard library work there. Programs for it then have `println`, `File`, `HashMap`, threads and the rest, as far as the system has what they need. [Bring Up Your Own System](own-system.md) is a guide to it: it starts with an empty machine, writes a small kernel and ends with programs that use the standard library there.

```ini
# floe.target
[target]
name     = "x86_64-floe"
based_on = "x86_64-unknown-linux-gnu"    # how its calls and its files are made
os       = "floe"                        # the system's name, `target::OS_NAME`

[platform]
source   = "platform"                    # the folder of its parts, from this file's directory
```

The library asks a system for what it needs in parts: memory, files, the time. Each part is a file of `stdlib/platform`, whose trait says what the system has to do, and your folder has a file of the same name with a type that does it:

```text
platform/
    memory.cryo             needed: takes memory from the system and gives it back
    base.cryo               needed: what the system's error codes mean
    clock.cryo              the time and sleeping
    console.cryo            the standard streams
    environment.cryo        variables and the current directory
    files.cryo              files and directories
    locks.cryo              what threads wait on
    threads.cryo            threads; needs `locks`
    processes.cryo          other programs and their pipes; needs `files` and `clock`
    signals.cryo            what asks the program to end; needs `threads` and `clock`
    readiness.cryo          waiting for many things at once, for `async` code; needs `threads` and `clock`
    network.cryo            sockets; needs `readiness`
    certificates.cryo       whom the system trusts; needs `network`
    random.cryo             bytes that nobody can foresee, which a `HashMap` needs too
    libraries.cryo          libraries loaded while the program runs
    math.cryo               sines, powers and the like
    runtime/
        start.cryo          needed: where the system starts a program
        process.cryo        needed: ends the program, and writes what it failed of
        pages.cryo          needed: memory for the runtime
        arguments.cryo      needed: what the program was started with
```

This is the whole of `memory.cryo` for a system with two calls for it. The files of the library's parts are in the namespace `std::platform::system`, and name their type as the import in `stdlib/platform` does, here `Memory`:

```text
namespace std::platform::system::memory;

import std::platform::memory::{ PlatformMemory };
import std::platform::system::system_calls::{ SystemCall };

internal type struct Memory { }

implement trait PlatformMemory for struct Memory {
    static map_memory(size: u64) -> mut u8* { return SystemCall::take_pages(size); }
    static map_aligned_memory(size: u64, alignment: u64) -> mut u8* { return SystemCall::take_aligned_pages(size, alignment); }
    static unmap_memory(pointer: mut u8*, size: u64) -> void { SystemCall::give_pages_back(pointer, size); }
}
```

- The runtime's four files are in the namespace `CryoRt::platform::system`. What they do is in `runtime/platform/contracts.cryo`, and `runtime/platform/linux` is an example of it.
- A folder may have more files than these, such as the `system_calls.cryo` that the one above imports. The runtime is built apart from the library, so what both use stands in both folders.
- Start with the six files that are needed. A program can then use text, arrays and whatever else asks for memory alone, and each part you add gives it more. `cryo target show floe.target` says which parts the system has and which it lacks.
- A program that uses what the system has no part for is refused, and the error names the part and the file to write: an import is `E0512`, and a name such as `println` is explained the same way.
- The library leaves that out with the gate `![platform(files)]`, which holds where the system has the part. A package can use it, and `![not(platform(files))]`, to do without one. Windows and Linux have every part.
- `![custom]` holds for every such system, `target::OS` is `Os::Other` there, and no gate of another system holds.
- `based_on` says how values are passed in calls and what kind of file a program is. It has to be a target whose programs are ELF files.
- There is no C library: a program has none of `std::ffi::libc`'s functions. Cryo's linker links it alone, for one place in memory, and it ends at once when it panics (`panic = "abort"`).
- On a system with `threads` each thread has its own `![thread_local]` globals, which `std::platform::thread_storage` makes room for; `base.cryo` and `threads.cryo` call it. Without that part a program has one thread, and such a global is one like any other.
- `cryo test` cannot run the programs of another system, and says so.
- The traits follow what the library needs, so they can change from one release of Cryo to the next. The compiler then names each function that is missing.

`cryo target show` prints all that the target of the project in the working directory says, and `cryo target show <target>` what a name or a file says. What such a program defines itself is in [section 26.7](#267-freestanding-programs).

---

## 24. Command-Line Interface

Two programs sit side by side in an install's `bin/`. `cryo` is the one to run: it answers `init`, `add`, `remove`, `fetch`, `update`, `pkg`, `upgrade`, `version` and `help` itself, and hands every other command line, unchanged, to `cryoc`, the compiler, in its own directory; it ends with the compiler's exit status, and the compiler's output is its own. It never looks for `cryoc` anywhere else, and says so when it is missing. `cryoc` takes the same command lines, never opens a network connection, and refuses `init`, `add`, `remove`, `fetch`, `update`, `pkg` and `upgrade` by name, so a project whose dependencies are fetched builds with either program. Run `cryo` (or `cryo --help`) for a command overview, `cryo help <command>` for one command, and `cryo help <topic>` for the topics below.

### 24.1 Commands

| Command                  | Purpose                                                                                                             |
| ------------------------ | ------------------------------------------------------------------------------------------------------------------- |
| `cryo build [file\|dir]` | Build a single `.cryo` file, or the project whose cryoconfig lives in `dir` (default `.`).                          |
| `cryo run [dir] [-- args]` | Build the project and run the resulting executable. What follows `--` is the program's arguments, each given as it is written. What the build prints goes to the standard error, so the standard output is the program's alone. |
| `cryo test [pattern...]` | Build and run the project's `![test]` functions, and its compile-fail files and test projects; each pattern selects what contains it. |
| `cryo check <file>`      | Front-end + semantic analysis only; no codegen.                                                                     |
| `cryo interpret [file\|dir] [-- args]` | Analyse the file, or the project of the directory (default `.`), as `check` does, then run its `main` step by step without generating code, `async` functions and threads included, checking memory and ownership as it goes. Threads run by turns, in the same order every time, on a clock that skips the time they all wait unless something of the system's may end it. What follows `--` is the program's arguments. What a build panics for, it panics for (exit 101); C functions are called, those of the project's `[link]` libraries included, and may call back; files, sockets and other processes are the system's; what it does not run, such as inline assembly, is reported as not covered (exit 71) (`tools/CryoSmith/INTERPRETER.md`). |
| `cryo expand <file>`     | Print the file with each macro call filled in with the code it stands for, each `#if` with the code it chose and each `#for` with the code of every pass, as a program that does the same; every other line, comments included, is as it is written (below). |
| `cryo fmt [file\|dir ...]` | Lay out the files named and the `.cryo` files below the directories named (default `.`); `--check` changes nothing, lists the files that would change, and exits 1 if any would. |
| `cryo init [dir]`        | Scaffold a new project in `dir` (default `.`) without asking anything; `--library` for a library, `--name <name>` to name it. |
| `cryo demangle <sym>`    | Decode a mangled symbol to its source form.                                                                         |
| `cryo api-index write\|check <root> <file>` | Write, or check that `<file>` already holds, the one-line-per-declaration index of the standard library under `<root>`. |
| `cryo add <name> [requirement]` | Add a package of the registry to `[dependencies]` and fetch it (23.5).                                       |
| `cryo remove <name>`     | Take a dependency out of `[dependencies]` and out of the lock.                                                      |
| `cryo fetch`             | Fetch dependencies and write `cryoconfig.lock`.                                                                     |
| `cryo update`            | Move every git dependency to the commit its ref names now, and every registry package to the newest version accepted, and rewrite the lock. |
| `cryo pkg <sub>`         | Ask about packages: `search <query>` \| `info <name>` \| `tree` \| `outdated`. `tree` reads only the lock and the cache. Publish one (23.8): `login [token]` \| `logout` \| `pack [dir]` \| `publish [dir]` \| `yank <name> <version>` \| `deprecate <name> <message>` \| `owner <name>`. |
| `cryo vendor <sub>`      | Manage the per-machine registry of vendored C libraries: `<path>` \| `list` \| `remove <name>` \| `rebuild [name]`. |
| `cryo target list\|show [target]` | List the targets a program can be built for, or show all that one of them says: a name, a target file, or the project's own when none is given (23.9). |
| `cryo upgrade`           | Replace the install `cryo` runs from with the newest release of Cryo; `--check` says whether a newer one is out and changes nothing. |
| `cryo version`           | Print the version; `--verbose` adds the build details, of `cryo` and then of the compiler beside it, the SHA-256 of each one's file among them, `--triple` prints only the default target triple. |

Running `cryo <file.cryo>` with no command compiles that file directly.

**Upgrading.** `cryo upgrade` asks GitHub for the newest release, pre-releases aside, and when it is newer than this `cryo` runs that release's installer over the install: it downloads the archive, checks it against the SHA-256 published beside it, and replaces the install only once the new one is whole. When a step up to there fails, the install is as it was, and installing again completes a run that was stopped part way. The check that this machine links programs comes after, so when that fails the new version is in place. Programs of the install may be running. On Windows the files they run from stay in `<install>.old` until the next upgrade or the uninstall. An install the `.deb` or the Windows MSI made belongs to the package manager or to Windows, so the command changes nothing there and says how to upgrade it, with a failing exit status; a `cryo` built from source has no release to replace, and is refused. `cryo upgrade --check` exits 0 whether or not there is a newer release. No other command looks for a release or mentions one.

**Macros filled in.** `cryo expand <file>` prints the file with its macro calls filled in, as a program that builds in the file's place and does the same. It analyses the file as `cryo check` does, in the project whose cryoconfig is in a directory above it (on its own where there is none); a file below the project's `tests/` is analysed with the sources `cryo test` builds. The text goes to the standard output, laid out as `cryo fmt` lays a file out, and warnings and errors, with whatever code that runs while compiling prints, to the standard error; a file with errors is not printed, and neither is one that no file of the project imports.

Each call is replaced by the macro's expression where it is given no value and is one expression, and otherwise by a block that names each value the call gives, in the order the call is written, and then holds the macro's code. Where such a value borrows one that nothing names, that one is named before it: `show!(&greeting())` has `const given: String = greeting();` and then `const text: &String = &given;`. Code the call gives stands where the macro pastes it, a type parameter is written as the type the call gives it, and `#return` as `return`. An `#if` is replaced by the code it chose and a `#for` by the code of each pass, one after another, in the macro and in the file; a pass that declares something keeps its braces. A name that `$` inserts is written as that name, and a type as that type. A name the text has nothing for - the item of a `#for`, a parameter that takes code, a constant that holds code - is written as what each expression that reads it gave: `$field.name` in an f-string as the letters, `field.offset` as the number. A number has a suffix, `8i64`, only where nothing else says its type; one written in the file that changes nothing is left out too. A statement that only ran while compiling and read such a name, a constant that holds code, and an `#execute` or a `#f();` among declarations that declares nothing, are left out. A macro's declaration is printed as it is written.

What differs between the types a generic function is used with has no one text: an `#if`, a `#for` or an insertion that asks about them is printed as it is written, and so is a macro call whose code does. So is an attribute whose code asks about them, with those below it that give its target other contents or another body: it sees what was there before them. The same goes for code where `$` inserts a function or a method and its name alone may mean another: `value.$each()` calls the method that was found, and `value.level()` would call the type's own `level`. Where the code as written would mean something else in its new place, it is changed so that it does not:

- a variable of the macro that would hide one the pasted code uses is renamed, `value` to `value_2`, and the value a macro is called on, `this` in the macro, is `receiver`;
- a name of another module that the macro's own module can write short is written by its full path;
- a `break` or `continue` in the caller's code that leaves a loop of the macro as well sets a variable, `stopped` or `skipped`, which each loop it leaves then asks;
- parentheses are put around what an operator or a condition would otherwise read differently.

Two things a macro call can do are not to be had by writing its code out. A macro's code may name what is private to the macro's module, which the calling file may not: the text is then printed with a note on the standard error that says which of its lines do not build, and why. And a program that asks where it is, with `intrinsics::location()` or in a panic's message, is told the lines of the printed text.

**Source layout.** `cryo fmt`, and the language server's Format Document, decide where each line starts and nothing else inside a line, so columns lined up by hand stay lined up. A line that starts a statement, declaration, field, variant, match arm or list entry inside a `{ }` block - one whose `{` ends its line - is indented four spaces past the line that opened the block, and the block's `}` and an access label (`public:`) line up with that line. A `{` that ends a function's return type, `where` clause or `else` written on a line of its own belongs to the line that statement started on, and so does one that ends a wrapped parameter list or condition. What a macro is made of is laid out by the same rules: the braces of `#if`, `#for` and `#block` are a block, an `#else` starting a line lines up with its `#if`, and an `on target: #struct` on a line of its own belongs to the `macro ![name]` above it. Every other line continues the line above it and keeps its offset from the most recent line indented by that rule, which is how a wrapped argument list, a hand-aligned struct literal, or a block opened inside an expression (`= if (...) {`) keeps its shape while moving with its statement. A comment-only line indented past a line ending in a comment continues that comment, and comment-only lines directly above a `}` at its indentation stay with the `}`. The interior lines of a block comment move with its first line; the interior lines of a string literal, and the trailing spaces of a line a string continues past, are never changed. Trailing whitespace is removed, tabs that indent become spaces, blank lines at the start and end of the file are removed and a run of more than two becomes two, each line keeps its own terminator (`\n` or `\r\n`), and the file ends with one. A file that does not lex, or whose brackets do not balance, is left as it is and reported; before a result is written it is lexed again and must give the same tokens, comments compared without their whitespace.

**The version string.** `cryo -v`, `cryo version` and the banner `cryo` prints with no arguments give the release number, its pre-release label numbered by the count of commits in the history of the commit the compiler was built from, and after a `+` the build: the first eight hex digits of that commit, with `-dirty` when tracked files differed from it (`cryo version 1.0.0-alpha.4073+3f9c2a1b`). Pre-releases order the way the release number reads (`1.0.0-alpha.4073` comes before `1.0.0-alpha.4074`, and both before `1.0.0`); the build part identifies a binary and does not order it. A release (no label) carries no count, and neither does a label whose last dot-separated part is a number, which names one pre-release itself (`1.0.0-rc.1`, after every `1.0.0-alpha` and before `1.0.0`). The release number and the label are `VERSION` and `PRERELEASE` in `compiler/src/compiler/utils/build_stamp.cryo`; the count is recorded by `cryo stamp`, and a binary stamped by a `cryo stamp` that does not record it prints the label unnumbered. The language server reports the same version string as its `serverInfo.version`. Every release artifact is named by the version without its build part (`cryo-1.0.0-alpha.4073-linux-x86_64.tar.gz`), and is published from `main` as a pre-release while `PRERELEASE` is set.

The build part is not compiled in. Each program holds a reserved region that `cryo stamp <binary>` rewrites after linking, from the git checkout in the current directory, so stamping changes no code and nothing the compiler emits; `make cryo`, `make cryo-exe` and the release build stamp the programs they link. An unstamped binary, or one built outside a git checkout, prints `+unknown`. `cryo stamp` is not listed in `cryo help`; `cryo help stamp` describes it. `cryo version --verbose` prints, beneath the version line, the binary's path and size, the full commit, its date, the branch, `git describe`, whether the tree was dirty and the build profile (all from the stamp); then the same for `cryoc` under its own version line, with the LLVM version, the default target triple and the stdlib root a build would use. A compiler's build cache key reads the region as zeros, so restamping a compiler does not invalidate what it built. `cryo stamp` also records that key, the digest of the binary with its region read as zeros, and the binary's size, inside or outside a checkout; a build reads the recorded key instead of hashing the compiler while the binary still has that size, and hashes it otherwise.

### 24.2 Build flags

Accepted by `build` / `run` / `test` / `check` as noted; run `cryo help flags` or `cryo help <flag>` for detail. A flag with no `=` in this table takes no value, and one given with a value, `--release=true`, is refused.

| Flag                  | Effect                                                                                                                                  |
| --------------------- | --------------------------------------------------------------------------------------------------------------------------------------- |
| `--debug`             | Compiler logging on in every area, at `debug`: the same as `--log=debug`, and nothing more.                                             |
| `--log=SPEC`          | Compiler logging, by area and level (below); applied after `CRYO_LOG`, so it wins. `--log SPEC` is the same.                            |
| `--log-file=PATH`     | Append the compiler's log lines to `PATH` in place of stderr; `CRYO_LOG_FILE` is then not opened. `--log-file PATH` is the same.        |
| `--time-trace[=PATH]` | Write a trace event file of where the run spent its time when it ends (below). `CRYO_TIME_TRACE=PATH` is the same; the flag wins.      |
| `--ast`               | Dump the AST after parsing.                                                                                                             |
| `--emit-llvm`         | Emit LLVM IR (`.ll`) beside the object output, including a module that fails LLVM verification (the build still fails).                 |
| `--emit=hir`          | Write each module's HIR, every declaration and body with each name resolved and each sugar that needs no type written out, as text (`.hir`). |
| `--emit=declarations` | Write what each module declares as the declaration stages recorded it before any body is checked - each definition's type, fields, variants, signature and layout, and the trait implementations written in the module - as text (`.declarations`). |
| `--emit=types`        | Write the type the check gave each expression the program writes, by the body it is in and its place, as text (`.types`); `-` where it has none. |
| `--emit=thir`         | Write each module's THIR, its checked bodies with every name, type and conversion decided, as text (`.thir`) beside where its `.ll` goes. |
| `--emit=mir`          | Write each module's MIR, the same bodies as blocks of single steps, with every drop, check and panic path written, as text (`.mir`).     |
| `--build-dir=PATH`    | Override `[project] output_dir`.                                                                                                        |
| `--stdlib=PATH`       | Standard-library root for this run (highest priority; see section 24.3).                                                                |
| `--panic=STRATEGY`    | `unwind` (the default for a hosted build) or `abort`; overrides `[compiler] panic` (see Panic strategies in section 23.2).              |
| `--no-std`            | Build with `std::core` alone of the standard library, as `[compiler] no_std = true`.                                                    |
| `--no-core`           | Build without any of the standard library, as `[compiler] no_core = true`.                                                              |
| `--no-runtime`        | Freestanding build, as `[compiler] no_runtime = true`: no crt0 or libc, and the runtime's freestanding configuration is linked.         |
| `--target=TARGET`     | Build for another target: an LLVM triple, or the path of a target file (23.9). `x86_64-pc-windows-gnu` and `aarch64-pc-windows-gnu` link to a `.exe` via mingw-w64, and `x86_64-unknown-linux-musl` and `arm64-apple-macosx` are linked by Cryo alone; the others emit object files only, or link as a target file says; a target that no code can be made for is `E0647`. |
| `--opt-level=N`       | Optimization level `0`..`3`; overrides the profile and `[compiler] optimize`.                                                           |
| `-g`, `--debug-info`  | Emit DWARF debug info.                                                                                                                  |
| `--release`           | Build with the `release` profile (O2, no debug info, no overflow checks).                                                               |
| `--release-static`    | Link LLVM and the C++ runtime into a program for distribution, which then needs only the system's C library, with `[link.release-static]` in place of `[link.unix]` (Linux host only; implies `--release`). |
| `--dev`               | Build with the `debug` profile (O0 + DWARF + overflow checks), the default when nothing selects a profile.                              |
| `--profile=NAME`      | Build with a named profile (cache under `build/target/NAME/`).                                                                          |
| `--no-incremental`    | Force a full build: skip the up-to-date short-circuit and the manifest/fingerprint write.                                               |
| `--no-link`           | `cryo build` only: compile every module to its object and stop before the link, for any target. A library's archive is still made.     |
| `--locked`            | Verify the `cryoconfig.lock` vendor and native-library entries instead of re-recording them; error if one is missing or out of date.    |
| `-Werror`             | Report every warning as an error and fail the build on it; a stdlib archive the build has to make is built with it too.                 |
| `-Werror=W0017,...`   | Report the warnings named as errors and fail the build on them, in the build's own reports only (not a stdlib archive's build). A name that is not a warning code is refused, and the option given again adds to the names. `cryo check` takes both forms too. `cryo test` passes it to every test project's build; plain `-Werror` it does not, since a project may assert the warnings it reports. |
| `--apply-fixes`       | Make every machine-applicable suggestion the build reports in the project's own files (never the stdlib's or a vendor binding's), then build again once. Several missing imports of a file are added together, in the order of their text and each once; any other suggestion overlapping one already made, or a second import that brings in the same name, is left for the next build. |
| `-o`, `--output PATH` | Redirect output for single-file builds; the output kind is inferred from the extension (`.o`, `.s`, `.ll`, or an executable).           |

Test-only flags: `--suite=NAME`, `--ignored`, `--list`, `--exact`, `-q` / `--quiet`.

**Compiler logging.** The compiler logs what it does, for whoever is working on the compiler; it is off unless switched on, by `CRYO_LOG=SPEC` in the environment or `--log=SPEC` (or `--debug`, meaning `--log=debug`), or by `debug = true` in cryoconfig. `--debug` switches logging on and does nothing else: the AST is `--ast`'s and the IR `--emit-llvm`'s. The command line is applied after the environment, so a flag wins; `debug = true` sets `debug` only in the areas neither of them set, so `--log=off` or `CRYO_LOG=off` silences a project that asks for logging, and `debug = false` switches nothing off. A spec is a comma-separated list of items: an area, `driver`, which logs that area at `debug`; `area=level`; or a level alone, which sets every area. A later item overrides an earlier one, so `CRYO_LOG=expand,codegen` logs two areas and `--log=debug,parse=off` logs all but one. The areas are `driver`, `loader`, `lex`, `parse`, `resolve`, `types`, `expand`, `mir`, `drop`, `codegen`, `link`, `bindgen`, `deps`, `diag`, `lsp` and `time`; the levels, from least to most said, `off`, `error`, `warn`, `info`, `debug` and `trace`. An item naming neither is reported on stderr and the rest of the spec still applies. Lines go to stderr, or appended to the file `CRYO_LOG_FILE` or `--log-file` names, each as `[level area] file:line function: message`, the place being where in the compiler's source the line was written. The `time` area at `info` reports how long each stage of a build took, at its end. The language server takes no flags, so it reads `CRYO_LOG` and `CRYO_LOG_FILE` alone, and with them unset it logs nothing.

**The time trace.** `--time-trace` writes, when the run ends, a trace event file - the JSON form Perfetto (`ui.perfetto.dev`) and `chrome://tracing` open - holding one span for the command, one per stage of the build (module discovery and its namespace index, opening the stdlib archive, parsing, name resolution, lowering to HIR, type declaration and resolution, body checking, building the THIR and the MIR, code generation, the link), one per pass over each module with the module's file as its detail, and one each for every object's optimization and emission, on the thread that did it. `--time-trace=FILE` writes `FILE`; `--time-trace` alone writes `cryo-time-trace-<pid>.json` in the current directory, and a `PATH` naming a directory writes that name in it. `CRYO_TIME_TRACE=PATH` does the same as the flag, and reaches every compiler a build or `cryo test` starts, which is what a directory is for. A trace that cannot be written is reported on stderr and leaves the run's outcome alone. A child process the compiler starts (the stdlib archive's build) traces itself only through the environment.

### 24.3 Standard-library lookup

The compiler resolves the stdlib root from the first source that matches:

1. `--stdlib=PATH` - one-off override (this run only)
2. `$CRYO_STDLIB` - explicit stdlib pointer (environment)
3. `$CRYO_HOME/stdlib` - a directory that holds a `stdlib`; it is also where the cache and the registry tokens go, so it names no install, which an upgrade replaces
4. `<bindir>/../stdlib` - binary-relative auto-detection
5. `[project] stdlib_root` - project-pinned in cryoconfig (relative to the project root when not absolute)
6. `<project_root>/../stdlib` - in-tree fallback

Most installs need none of these: the binary-relative default (4) finds the stdlib shipped alongside `cryo`. Projects living outside the Cryo repo pin a specific stdlib with `[project] stdlib_root`.

The root found is used as its canonical absolute path - `..` and `.` resolved, and on Windows its separators written `/` - however the source spelled it, so every stdlib file has one spelling in diagnostics, panic locations, debug information and the language server.

---

## 25. Stability

Cryo is versioned `MAJOR.MINOR.PATCH`. This section says what version 1.0 promises
for the whole 1.x series, and what it does not. Where a promise and the compiler
disagree, the compiler is wrong, and a 1.x release fixes the compiler.

### 25.1 The language

**A program 1.0 accepts keeps compiling, with the same meaning, under every 1.x
compiler.** Its syntax is accepted, its names resolve to the same declarations,
its types are the same and it computes the same results. A 1.x release adds
syntax, directives, library items and checks beside what exists; it does not take
any of them away.

The promise has these limits, each stated here so that none of them surprises:

- **Bugs.** A program the specification refuses but the compiler accepted by
  mistake may be refused by the release that fixes the mistake; where it can, the
  refusal arrives first as a warning. A program whose behaviour the specification
  leaves undefined (a read through a dangling pointer, a data race) has no meaning
  to keep.
- **Memory safety.** Phases 2 to 4 of [section 15.5](#155-memory-safety)
  arrive in 1.x releases as warnings and become errors at 2.0. A 1.x release
  never turns a program 1.0 accepts into a refused one for those rules.
- **Warnings.** A 1.x release may add warnings, and may warn where it did not.
  A warning never stops a build that does not ask for it; a build with `-Werror`
  asks for it, and may stop.
- **Methods added to standard types.** A 1.x release may add methods to the
  standard library's types. A program that gives one of those types a method
  of the same name through its own trait still builds, and its method call
  `value.m(...)` then calls the type's new method, since a type's own method
  outranks a trait's ([section 12.4](#124-which-method-a-call-names)). Every
  such call warns (`W0019`), naming both; the trait-qualified call
  `Tr::m(&value, ...)` keeps the trait's.
- **String literals.** An unannotated string literal is a `string` in 1.0
  ([section 1.4](#14-literals)). A 1.x release may infer it as `Str` instead; a
  literal whose type is written or asked for keeps that type.
- **Reserved words.** The words reserved for future use (`yield`,
  `auto`, `unsigned`, `tuple`, `optional`; [section 1.2](#12-keywords) and
  [section 21](#21-reserved-syntax)) and the reserved forms of section 21 may
  gain a meaning in a 1.x release. No other word becomes a keyword before 2.0.

### 25.2 The standard library

The library's tiers are in [section 19.5](#195-stability): a Stable declaration
keeps its name, its signature and its behaviour through 1.x, a Preview one may
change shape, and an Unstable one may change in any release.

**The collections hand out references.** Every accessor and iterator of `Array`,
`Slice`, `Deque`, `HashMap`, `HashSet`, `BTreeMap`, `BTreeSet` and `BinaryHeap`
that gives access to an element without moving it (`first`, `last`, `front`,
`back`, `peek`, `get_reference`, `get_mutable`, `get_or_insert`,
`iterate_references`, `key_references`, `value_references`, `values_mutable`,
`entries`, `range`, the `index` and `index_mutable` behind `xs[i]`, and their
kin) returns a reference, `&T` or `mut &T`, and those signatures are Stable. The
operations whose purpose is a raw address (`as_pointer`, `as_mutable_pointer`)
keep returning pointers.

### 25.3 The tools

- **Commands and flags.** The commands of [section 24.1](#241-commands) and the
  flags of [section 24.2](#242-build-flags) keep their names and their meaning.
  A build that names no profile builds `debug`
  ([section 23.2](#232-compiler)), through every 1.x release.
- **Exit codes.** `cryo build`, `cryo check` and `cryo test` exit 0 when they
  succeed and non-zero when they do not; `cryo run` exits with its program's
  status, and a program exits 101 when it panics.
- **cryoconfig.** Every key of [section 23](#23-project-configuration-cryoconfig)
  keeps its meaning. A 1.x release may add keys and sections.
- **`cryoconfig.lock`.** A 1.x compiler builds from a lock any earlier 1.x
  compiler wrote. It may write a newer schema, which an older compiler warns
  about by number and then reads as far as it understands it. A 1.x compiler
  writes a newer schema only for a project that uses what the schema adds, so
  a project that still builds with an older compiler keeps a lock it reads.
- **Not promised:** the text of the compiler's messages (an error's code keeps
  its meaning; its wording, notes, help and suggestions may change), the layout
  `cryo fmt` writes, the build directory's layout below `target/`, the cache and
  archive formats, `cryo interpret` and anything else a section marks as
  experimental.

### 25.4 What 1.0 does not promise

- **No stable ABI.** The layout of a type, the way a function is called and the
  names a function's symbol is given may change in any release, patch releases
  included. Objects and archives built by different compiler versions are not
  linked together; a build rebuilds everything a different compiler built. Only
  `extern "C"` functions ([section 17](#17-foreign-function-interface)) and
  `![repr(C)]` types ([section 16.3.2](#1632-reprc)) keep the C platform's ABI.
- **Platform constants.** The numeric values of the constants in
  `std::ffi::libc` and `std::process::signal` are per-target and may differ
  between platforms.
- **Generated code.** Optimisation, compile times, the size of a program and
  the order of its symbols may change in any release.
- **Undocumented behaviour.** What this specification does not say is not
  promised, even where every 1.0 compiler happens to agree.

---

## 26. The Runtime

Every Cryo program links the Cryo runtime: a small library, written in Cryo, that
holds what a running program needs and the language does not define itself. It
starts the program and ends it, reports panics, holds the allocator of a program
built without the standard library, and on Windows reports a stack overflow. This
section describes what a program sees of it. The build options that choose its
configuration are in [section 23.2](#232-compiler).

Cryo runs on Linux, on x86-64 and ARM64, and on x86-64 Windows. Where the
systems differ, the
difference is stated where it applies and collected in
[section 26.8](#268-platform-notes).

### 26.1 Program Startup

A program starts at the `main` its entry file declares:

```cryo
import std::env;
import std::fmt::{ println };

function main() -> i32 {
    const arguments: Array<String> = env::args();
    println(f"{arguments.length()} arguments, the program's own path first:");
    for (argument in arguments.iterate_references()) {
        println(f"  {argument}");
    }
    return 0;
}
```

`main` takes no parameters and returns `i32` (or `int`, its alias) or nothing: a
`main` declared `-> void`, or with no return type, exits with 0 when it returns. It
may also be an [`async function main`](#188-async-function-main), under the same
rules. The command-line arguments are read through `std::env::args()`, an
`Array<String>` whose first element is the program as it was started, and the
environment through `std::env::var` and `std::env::vars`.

A synchronous `main` may instead take the C entry point's parameters,
`function main(argc: i32, argv: string*) -> i32`: the count and the strings of the
command line, the program first; `std::env` holds the same command line. Any other
`main` is refused with `E0365`: one with other parameters, one returning another
type, and a generic one.

Before `main` runs:

- **The arguments and the environment are captured.** On Linux they are the bytes
  the system passed. On Windows the runtime reads the command line itself, as
  UTF-16, splits it by the quoting rules of the Windows C runtime (a quoted
  argument may hold spaces; `\"` is a literal quote), and converts each argument
  to UTF-8, a lone surrogate becoming U+FFFD. The environment is converted the
  same way, and the per-drive working-directory entries Windows keeps in it
  (`=C:=C:\work`) are left out.
- **Module-level values are computed.** A global whose initializer is not a
  constant expression is computed once, before `main`
  ([section 3](#3-variables-and-constants)), the standard library's first. A
  panic there has no catch around it: it writes its report and the process exits
  with 101.
- **Crash reports are installed** (section 26.4) for the main thread.

### 26.2 Program Exit

The value `main` returns is the process's exit code:

```cryo
import std::env;
import std::fmt::{ println };

function main() -> i32 {
    if (env::args().length() > 2) {
        println("usage: greet [name]");
        return 2;
    }
    return 0;
}
```

On Linux the system keeps the low 8 bits of the code, so a parent sees 0 to 255
(`return 300;` is seen as 44, `return -1;` as 255). On Windows the parent sees the
whole 32-bit value.

When `main` returns, its locals are dropped as at any scope exit, and the runtime
then ends the process through the C library's `exit`: `atexit` handlers run, and
the C output streams are flushed, so everything `println` and `print` wrote
reaches its file or pipe. Module-level values are never dropped. Threads still
running end with the process, without unwinding.

```cryo
import std::fmt::{ println };

type struct Session { name: string; }

implement trait Drop for Session {
    drop(mut &this) -> void {
        println(f"closing {this.name}");
    }
}

const SHARED: Session = Session { name: "shared" };

function main() -> i32 {
    const session: Session = Session { name: "local" };
    println(f"using {session.name} and {SHARED.name}");
    return 0;   // prints "closing local"; SHARED is never dropped
}
```

`std::sys::exit(code)` ends the process at once, from anywhere: no destructor of a
live value runs. The output streams are flushed first, so what `println` wrote
reaches its file or pipe: on Windows it goes through the C library's `exit`, and on
Linux it flushes the C output streams and ends the process with the system's
`exit_group`, running no `atexit` handler. Returning from `main` loses nothing
either.

### 26.3 Panics

A panic - `panic`, a failed `unwrap`, `expect` or `assert`, `unreachable()`,
`todo()`, or a failed check the compiler inserts (an index out of bounds, a
division by zero, a `match` no arm takes) - writes a report to standard error:
a line that says where it was and why, then one for each call that led there.

```text
panicked at <file>:<line>:<column> in <function>: <message>
    called from <function> at <file>:<line>
```

```cryo
import std::fmt::{ println };

function main() -> i32 {
    const configured: Option<i32> = Option::None;
    println("reading the port");
    const port: i32 = configured.expect("no port configured");   // panics
    return port;
}
```

Built from `main.cryo`, this program prints `reading the port` on standard output
and, on standard error:

```text
panicked at main.cryo:6:23 in main::main: no port configured
```

The place is where the panic was asked for. A standard-library function that
panics because of what its caller passed - `unwrap`, `expect`, `assert`,
`unreachable`, `todo`, an index `xs[i]`, and every function that rejects an
argument out of its range - names the line of the call, not a line of its own
([section 4.5](#45-intrinsic-functions)). The column is left out where it is not
known, and `in <function>` where the place has no function. The report is written
straight to the standard-error descriptor, not through a buffer, in one write, so
two threads panicking at once do not interleave their reports; a first line longer
than 2047 bytes is cut short.

The calls start with the one of the function that the first line names, and go out
from there to `main`, or to where the thread was started:

```cryo
type struct Player {
    level: i32;

    load(&this, saved: Option<i32>) -> i32 { return this.level + saved.unwrap(); }   // panics
}

function open() -> i32 {
    const player: Player = Player { level: 1 };
    return player.load(Option::None);
}

function main() -> i32 {
    return open();
}
```

```text
panicked at main.cryo:4:66 in main::Player::load: called Option::unwrap() on a None value
    called from main::open at main.cryo:9
    called from main::main at main.cryo:13
```

- A closure has the name of the function it is written in, and so has an `async`
  function when it goes on after a wait: the one that awaits it comes next. The
  code of a macro is a call of its own, `called from macro <name>`, where it calls
  a function that panics.
- The functions of the standard library in between are shown. Those that panic for
  the program, such as `unwrap`, are not, and neither is what starts `main`.
- Of more than 64 calls, those nearest the panic and those the thread started with
  are shown, with `... 945 more calls ...` between them. A call that is made over
  and over has three lines, and `... 37 more of the same call ...` after them.
- A panic that `catch_unwind` stops writes nothing, so no calls either.
- The names come from the debug information in the program's own file, so a debug
  build always shows them, and a release build only with `-g`. There the calls of
  functions put in line are shown too, but the optimizer may leave a call out, or
  join two so that the line of neither is known. A program without debug
  information, or whose file is no longer where it was started from, writes the
  first line alone.
- A freestanding program writes the first line alone. `__cryo_backtrace()` gives
  the addresses there ([section 26.7](#267-freestanding-programs)).

A panic ends the process with **exit code 101**, on both systems, unless a catch
stops it. What happens between the report and the exit is the build's panic
strategy ([section 23.2](#232-compiler), Panic strategies):

- **`unwind`**, the default for a hosted build: the panic unwinds the stack and
  drops the locals of every frame it leaves. `catch_unwind` stops it and returns
  `Err(PanicInfo)`; a panic nothing stops reaches the catch the compiler wraps
  `main` in, which writes the report after the destructors have run and exits
  with 101.
- **`abort`**: the report is written and the process exits with 101 at once. No
  destructor runs, and `catch_unwind` does not compile.
- A freestanding build always aborts.

Under both strategies the process ends through the C library's `exit`, so the C
output streams are flushed and `atexit` handlers run.

```cryo
import std::fmt::{ println };
import std::core::panic_unwind::{ catch_unwind, PanicInfo };

type struct Lock { name: string; }

implement trait Drop for Lock {
    drop(mut &this) -> void {
        println(f"released {this.name}");
    }
}

function update() -> i32 {
    const held: Lock = Lock { name: "settings" };
    println(f"holding {held.name}");
    const missing: Option<i32> = Option::None;
    return missing.unwrap();   // unwinds: "released settings" is printed
}

function main() -> i32 {
    const outcome: Result<i32, PanicInfo> = catch_unwind(update);
    match (outcome) {
        Result::Ok(value) => { println(f"updated to {value}"); }
        Result::Err(info) => { println(f"update failed: {info.msg}"); }
    }
    return 0;
}
```

**Panics in spawned threads.** Under `unwind` a panic in a thread started with
`thread::spawn` ends that thread, not the process: the thread drops what its frames
hold, writes the report, and `join` returns `Err` with the panic's message and
place ([section 15.4](#154-the-send-and-sync-traits)). The other threads go on. Under `abort` a
panic on any thread ends the whole process with 101.

```cryo
import std::fmt::{ println };
import std::thread;

function main() -> i32 {
    const worker: thread::JoinHandle<i32> = thread::spawn(() -> i32 {
        const limit: Option<i32> = Option::None;
        return limit.unwrap();
    });
    match (worker.join()) {
        Result::Ok(value) => { println(f"worker returned {value}"); }
        Result::Err(info) => { println(f"worker panicked: {info.msg}"); }
    }
    return 0;
}
```

The process ends once: when panics on several threads reach their exit together,
the first ends the process and the others write their reports and wait for it.

**What a panic does not clean up.** Under `unwind`:

- Module-level values are not dropped, and a panic while they are computed,
  before `main`, drops nothing.
- A panic raised by a destructor while an unwind is running it is not unwound: both
  panics are reported, the second as `panicked again while unwinding, at ...`, and
  the process exits with 101 at once.
- Memory a raw pointer owns (`new` without a matching `delete`) is not freed; the
  system reclaims it with the process.

Under `abort`, nothing is dropped.

Running out of memory is not a panic. When the global allocator has no memory for
`new`, a boxed value or a collection's storage, it writes `out of memory allocating
<size> bytes` and ends the process with 101, without unwinding under either
strategy ([section 14.2](#142-heap-allocation)).

### 26.4 Stack Overflow and Crashes

A crash is a fault the program cannot recover from: running past the end of its
stack, or reading or writing memory it does not own (through a null or dangling
pointer, inside `unsafe`). A crash is not a panic: nothing unwinds and no
`catch_unwind` sees it.

```cryo
function count_up(reached: u64) -> u64 {
    return count_up(reached + 1) + 1;   // never ends: the thread runs out of stack
}
```

A crash is reported on standard error in the form of a panic's report: where the
program was, what it did, and the calls that led there
([section 26.3](#263-panics) says how those are found, and what a release build
shows of them).

```text
crashed at src/main.cryo:12 in main::Player::load: read through a null pointer
    called from main::main at src/main.cryo:31
```

- What it did is one of these: it read, wrote or called through a null pointer; it
  used memory that is not its own, or an address no memory can have; it met an
  instruction the processor does not have; code that is not Cryo's divided a whole
  number by zero, or used a part of a mapped file that the file does not have. An
  address below 64 KiB counts as a null pointer: it is a field of what the pointer
  should have led to.
- A crash in code that is not Cryo's, a function of the C library say, names the
  function that called it: `crashed in code called at src/main.cryo:12 in ...`.
- A thread that uses up its stack has a line of its own, and the calls after it:

```text
stack overflow: the thread used up its stack, most often through recursion that does not end
    in main::count_up at src/main.cryo:2
    called from main::count_up at src/main.cryo:2
    called from main::count_up at src/main.cryo:2
    ... 37 more of the same call ...
    ... 104053 more calls ...
    called from main::count_up at src/main.cryo:2
    called from main::count_up at src/main.cryo:2
    called from main::count_up at src/main.cryo:2
    ... 15 more of the same call ...
    called from main::main at src/main.cryo:6
```

- The report and the flush of what the program printed come first; then the system
  ends the program as it would have without them, so its status is the system's, and
  a debugger or a core dump finds it where it crashed.

**On Windows**, a stack overflow ends the process with `0xC00000FD` (3221225725;
PowerShell shows `-1073741571`) and an access to memory that is not the program's
with `0xC0000005` (3221225477, `-1073741819`). Each thread the program starts keeps
the last 48 KiB of its stack back for the report, so it has that much less for its
own frames.

**On Linux**, both end the process with the signal `SIGSEGV`; a shell shows status
139 (128 + 11), as does `cryo run`. Each thread the program starts has a second
stack for the report, 128 KiB of address space that takes no memory until then. A
signal that something else handles is left to it: a handler that the program
installs, or that was there when it started. One that another process sends is no
crash, and is not reported.

A thread that foreign code started reports its crashes as well, but may not have
the room to report that its stack is used up.

A freestanding program reports no crash on either system.

### 26.5 Memory

`new`, `delete`, a boxed enum variant and the storage of the standard library's
collections allocate through the global allocator:

- **With the standard library**, the global allocator is `std::alloc`'s
  `GlobalAllocator`, which takes memory from the C library's heap
  (`aligned_alloc`). `native_alloc = true` in the project's `[low_level]` section
  makes it take memory from the system's own mappings instead.
- **Without the standard library** (`no_std`), `new` and `delete` call the
  runtime's `__cryo_alloc(size: u64, align: u64)` and `__cryo_dealloc(pointer,
  size, align)`. A hosted build takes the memory from the C library's `malloc`; a
  freestanding one maps a region from the system for each allocation (`mmap` on
  Linux, `VirtualAlloc` on Windows).

Either way the global allocator never returns null to `new`: with no memory to
give, it writes `out of memory allocating <size> bytes` to standard error and ends
the process with 101. A program that wants to recover from running out allocates
through an `Allocator` (`GlobalAllocator::allocate`, `Box::try_new`), which returns
the error instead ([section 14.2](#142-heap-allocation)). A collection takes its
allocator as a type parameter, so an arena or a pool can serve one collection
without replacing the global allocator.

A program built without the standard library can supply the global allocator
itself: `__cryo_alloc` and `__cryo_dealloc` are weak, and a program that defines
them with `![no_mangle]` replaces the runtime's. Its `__cryo_alloc` must not return
null, since `new` stores into what it returns unchecked; with no memory to give it
reports that itself, or calls the runtime's `__cryo_out_of_memory(size: u64) ->
never`. A program built with the standard library cannot replace its
global allocator.

### 26.6 Exit Codes

| How the program ended                         | Linux                                  | Windows                                       |
| --------------------------------------------- | -------------------------------------- | --------------------------------------------- |
| `main` returned `n`                           | `n` modulo 256                         | `n`                                           |
| `std::sys::exit(n)`                           | `n` modulo 256                         | `n`                                           |
| A panic, a failed check, out of memory        | 101                                    | 101                                           |
| Stack overflow                                | signal `SIGSEGV` (139)                 | `0xC00000FD`                                  |
| Invalid memory access                         | signal `SIGSEGV` (139)                 | `0xC0000005`                                  |

A status in parentheses is what a shell and `cryo run` show for a signal. The
runtime defines no other code. `ExitStatus.shell_status()` in `std::process`
gives a child's status in the shell's form.

### 26.7 Freestanding Programs

The runtime is one library built in three configurations, each the first time a
program needs it:

| Configuration  | Chosen by                                 | Links beside                     |
| -------------- | ----------------------------------------- | -------------------------------- |
| hosted, unwind | the default; `panic = "unwind"`           | the C library                    |
| hosted, abort  | `panic = "abort"`                         | the C library                    |
| freestanding   | `no_runtime = true` (with `no_std = true`) | nothing (Linux `-static -nostdlib`; Windows `kernel32` and `ntdll` only) |

A freestanding program is built with both options in its cryoconfig, or with
`--no-std --no-runtime` on the command line:

```ini
# cryoconfig for the program below
[project]
project_name = "bare"

[[bin]]
name = "bare"
entry_point = "src/main.cryo"

[compiler]
no_std = true
no_runtime = true
```

```cryo
import std::core::fmt::error::{ FormatError };
import std::core::fmt::write::{ FormatWrite };

/// Where the program's text goes. A kernel writes to its screen or serial port.
type struct Screen {
    bytes: [u8; 64];
    length: i64;
}

implement trait FormatWrite for struct Screen {
    write_str(mut &this, source: Str) -> Result<(), FormatError> {
        for (byte in source.as_bytes()) {
            if (this.length == 64) { return Result::Err(FormatError::Sink); }
            this.bytes[this.length] = byte;
            this.length++;
        }
        return Result::Ok(());
    }
}

function report(screen: mut &Screen, frames: &[u64; 3]) -> Result<(), FormatError> {
    mut total: u64 = 0;
    for (frame in *frames) { total += frame; }
    screen.write(f"{total:>5} pages, first at {frames[0]:#x}")?;
    return Result::Ok(());
}

function main() -> i32 {
    mut screen: Screen = Screen { bytes: [0; 64], length: 0 };
    report(&screen, &[16, 32, 64]).expect("the text fits the screen");
    // "  112 pages, first at 0x10"
    return if (screen.length == 26) { 0 } else { 1 };
}
```

A freestanding program gets:

- `std::core` and its prelude ([section 23.2](#232-compiler)): loops, `?`, options
  and results, closures and iterators, deriving, texts and their conversions to and
  from numbers, formatting into a sink of the program's own, atomics and the
  arithmetic of floats, none of which allocates;
- the runtime's entry, `_start`, which captures the arguments, calls `main` and ends
  the process with its result through the system call itself;
- the arguments through `__cryo_argc() -> i64` and `__cryo_argv() -> i8**`,
  declared in an `extern "C"` block: the count, argument 0 included, and a vector of
  NUL-terminated strings ending in a null slot;
- `new` and `delete`, through the allocator of section 26.5;
- panics and failed checks, reported as in section 26.3 and ending the process with
  101 (always the abort strategy); a program that defines `__cryo_panic` itself
  handles both its own way (below);
- `__cryo_backtrace()`, which writes `stack backtrace:` and one raw return address
  per frame to standard error;
- `memcpy`, `memmove`, `memset`, `memcmp`, `strlen` and `memchr`, each of which the
  program may define itself, and on Windows the stack probe a large frame calls;
- division of `i128` and `u128`, their conversions to and from floats, and `%` of
  floats, which the processor has no instruction for.

A program that defines `__cryo_panic` with `![no_mangle]` replaces the runtime's.
Every panic and every failed check calls it, with the message and the place, and it
must not return:

```ini
# cryoconfig for the program below
[project]
project_name = "own-panic"

[[bin]]
name = "own-panic"
entry_point = "src/main.cryo"

[compiler]
no_std = true
no_runtime = true
```

```cryo
type struct Location { file: string; line: u32; column: u32; function: string; }

![no_mangle]
function __cryo_panic(message: string, location: Location*) -> never {
    // Write the message where this machine shows it, then stop.
    loop { }
}

function main() -> i32 { return 0; }
```

It does not get the rest of the standard library (no `println`, `String`, collections or
threads), the C library, unwinding or `catch_unwind`, the crash handling of section
26.4, or `std::env`. It writes output through the system itself: a `syscall` in
inline assembly on Linux ([section 6.12](#612-inline-assembly)), or an `extern "C"`
declaration of a `kernel32` function on Windows. A freestanding program runs no
code before `main`, so nothing could compute a module-level value whose initializer
is not a constant expression: such a global is refused (`E0648`). Initialize it with
a constant and assign the computed value at the start of `main`. An `Atomic` that
starts at zero is declared with no value, `mut ticks: Atomic<u64>;`, and any other
with a value made while compiling, `mut next: Atomic<u64> = #Atomic::<u64>::new(1);`.

**With no system.** A program for a target with no system ([section 23.9](#239-target-files)) has nothing that could
write a report, end a process or give out memory, so it has no entry of the runtime's, no
allocator and no `__cryo_backtrace`. It keeps the checks, the memory functions and the
arithmetic above, but for the arithmetic of floats, and defines what it uses of the rest:

- `__cryo_panic`, which every panic and every failed check calls, as above;
- `__cryo_alloc(size: u64, align: u64) -> mut u8*` and
  `__cryo_dealloc(pointer: u8*, size: u64, align: u64) -> void`, if it uses `new` and
  `delete`. The size given to `__cryo_dealloc` is 0 where the program says `delete`.

A program that lacks one it uses is refused when it is linked, and the error shows what
to write. A program the firmware starts defines the same ones.

The runtime itself is built this way. It never imports the standard library, in
any configuration (its cryoconfig sets `no_core`), so a hosted program's panic path
cannot pull the standard library in, and a freestanding program links without it.

### 26.8 Platform Notes

Cryo targets x86-64 Linux (ELF, linked against glibc by `cc`, or with musl
in it, or statically for a freestanding program), x86-64 Windows (`x86_64-pc-windows-gnu`, linked by the
mingw-w64 toolchain), ARM64 Linux (linked by `cc` there and by
`aarch64-linux-gnu-gcc` on x86-64 Linux), ARM64 Windows (linked by
`aarch64-w64-mingw32-clang`), ARM64 macOS (linked by Cryo itself), and x86-64 and ARM64 with no system at all
([section 23.9](#239-target-files)). Where the runtime's behaviour differs:

| Behaviour                              | Linux                                              | Windows                                                       |
| -------------------------------------- | -------------------------------------------------- | ------------------------------------------------------------- |
| Arguments and environment              | the bytes the system passed                        | read as UTF-16 and converted to UTF-8; hidden `=C:` entries left out |
| Exit code a parent sees                | the low 8 bits                                     | all 32 bits                                                   |
| Stack overflow                         | reported, output flushed, `SIGSEGV`                | reported, output flushed, `0xC00000FD`                        |
| Invalid memory access                  | reported, output flushed, `SIGSEGV`                | reported, output flushed, `0xC0000005`                        |
| `std::sys::exit`                       | output flushed, then `exit_group`                  | C library `exit`: output flushed                              |
| Room for the report of a used-up stack | a second stack of 128 KiB for each thread          | 48 KiB kept back of each thread's stack                       |

### 26.9 Debuggers

A debug build carries debug information, and so does a release build made with
`-g`. `gdb` and `lldb` read it, on Linux and on Windows: they stop at a line of
the source, step, and show the calls that led there and the variables of each.

```text
(gdb) break main.cryo:24
(gdb) run
Breakpoint 1, main::Point::moved (this=..., by=10) at src/main.cryo:24
(gdb) info locals
x = 13
y = 14
(gdb) print this.x
$1 = 3
```

- In a debug build every variable and argument of the program's own functions is
  there wherever the program stands, also in a generic function, a closure and an
  `async` function that goes on after a wait. One whose declaration is still to
  come has no value yet, and shows whatever its storage held before.
- An optimized build shows what is left. A variable the optimizer took away reads
  `<optimized out>`, as do most of those in the standard library's functions,
  which are kept fast in every build.
- A value is shown by its fields. Those of a tuple are `_0`, `_1` and so on. An
  enum has the field `variant`, and beside it what each variant would hold, by
  the variant's name.
- The code of a macro is a function that stands in line at the call.

**The library's types.** `debugger/cryo_values.py`, in the standard library's
folder, has both debuggers show a text as its text, an enum as the variant it is,
and a collection as what is in it. `cryo version --verbose` says where the
standard library is. In `gdb`:

```text
(gdb) source /usr/lib/cryo/stdlib/debugger/cryo_values.py
(gdb) info locals
name = "ada"
shape = Rectangle = {3, 5}
words = {"one", "two"}
ages = 1 in it = {["ada"] = 36}
```

In `lldb`:

```text
(lldb) command script import /usr/lib/cryo/stdlib/debugger/cryo_values.py
```

The line can go into `~/.gdbinit` or `~/.lldbinit`, which the debuggers read when
they start.
