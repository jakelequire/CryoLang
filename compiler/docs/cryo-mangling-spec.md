# Cryo Name Mangling Specification

**Version:** 1.0.0
**Status:** Normative.
**Implementation:** `compiler/src/compiler/types/mangled_name.cryo` (encoder),
`compiler/src/compiler/names/demangler.cryo` (decoder).

---

## 1. Scope

This document specifies how Cryo encodes a fully-qualified, post-monomorphization
symbol into a single linker identifier. Encoding is deterministic: identical input
produces identical output within a spec version, independent of compilation order.

The scheme has one hard constraint that governs every character choice:

> Every mangled symbol is a legal **LLVM unquoted identifier**, matching
> `^[-a-zA-Z$._][-a-zA-Z$._0-9]*$`.

Consequences:

- Separators are drawn only from `A-Z a-z 0-9 $ . _ -`.
- `$` is reserved for structural markers and never appears in an identifier body.
- Symbols appear verbatim in IR, `nm`, `objdump`, and linker diagnostics - no
  `@"..."` quoting is ever required.

Symbols declared `extern "C"` are **not** mangled: the source name passes through to
the linker verbatim. Any input that does not begin with `C$` is, by definition,
unmangled, and the decoder returns it as such rather than failing.

---

## 2. Grammar

```ebnf
MangledName = "C$" ( TraitImpl | Tagged | Plain ) ;

TraitImpl   = "tr$" Path "$f" Path Signature ;                 (* trait-impl method *)

Tagged      = "op" "$" Path Signature                          (* operator *)
            | ( "ti" | "mi" ) "$" Path ;                       (* type-info / module-init *)

Plain       = Path [ Signature ] [ Overload ] ;                (* functions, methods, data symbols *)

Path        = Segment { "." Segment } [ "-" Segment ] ;        (* "." namespaces, "-" type member *)
Segment     = Ident [ "$L" TypeList "$G" ] ;                   (* optional generic argument list *)
Ident       = Length Bytes ;                                   (* Length-prefixed, see section 5 *)
Length      = Digit { Digit } ;                                (* decimal UTF-8 byte count *)

Signature   = "$F" ParamList "$R" Type ;
ParamList   = "v" | Param { "_" Param } [ "$V" ] ;             (* "v" = empty; "$V" = variadic tail *)
Param       = "$s" | "$m" | Type ;                            (* "$s"/"$m" only as the first param *)

TypeList    = Type { "_" Type } ;
Type        = Prim
            | "P" Type                                         (* pointer    *)
            | "R" Type                                         (* reference  *)
            | "A$L" Length "$G" Type                           (* fixed array *)
            | "K" Prim ( "$L" | "$Ln" ) Length "$G"            (* a constant, as a type argument *)
            | "F$L" ParamList "$G" Type                        (* function   *)
            | "N$L" Path [ "$L" TypeList "$G" ] "$G" ;         (* named [generic] type *)

Overload    = "$O" Length ;
Digit       = "0" ... "9" ;
```

The grammar is unambiguous with two-character lookahead at `$`-marker positions: a
path `Segment` always begins with a decimal digit (its length prefix), whereas every
structural marker and kind code begins with `$` or a letter, so the decoder never
backtracks.

---

## 3. Token Alphabet

| Token  | Role                                                        |
|--------|-------------------------------------------------------------|
| `C$`   | Cryo-symbol prefix; begins every mangled name               |
| `.`    | Namespace / path-segment separator                          |
| `-`    | Type-member separator (a method's owning type from its name)|
| `$L`   | Generic / named-type argument-list open                     |
| `$G`   | Generic / named-type argument-list close                    |
| `_`    | Separator inside an argument list or parameter list         |
| `$F`   | Parameter-list start                                         |
| `$R`   | Return-type marker                                           |
| `$s`   | Receiver `&this` (immutable), first parameter only          |
| `$m`   | Receiver `mut &this` (mutable), first parameter only        |
| `$f`   | Trait-`for` separator (between trait path and impl path)    |
| `$V`   | Variadic marker; trailing, after the last fixed parameter   |
| `$O`   | Overload / index suffix, followed by decimal digits         |

Type-position prefixes (a single leading letter, never preceded by `$`):

| Prefix | Role                                   |
|--------|----------------------------------------|
| `P`    | Pointer - `P` + pointee                |
| `R`    | Reference - `R` + referent             |
| `A`    | Fixed array - `A$L` len `$G` + element |
| `N`    | Named type - `N$L` Path [args] `$G`    |
| `F`    | Function type - `F$L` params `$G` ret  |
| `K`    | Constant argument - `K` type `$L` value `$G` |

The structural return marker `$R` is always preceded by `$`; the reference prefix `R`
never is. They are not confusable.

---

## 4. Kind Tags

A kind tag is a two-letter code placed immediately after `C$` and followed by `$`
(yielding, e.g., `C$ct$...`). It marks symbols that are not plain functions. The
trailing `$` separates the tag from the path, whose first segment always begins with
a digit.

| Tag    | Symbol                  | Shape                        |
|--------|-------------------------|------------------------------|
| `op`   | Operator overload       | `C$op$` Path Signature       |
| `tr`   | Trait-impl method       | `C$tr$` Trait `$f` Path Signature |
| `ti`   | Type info / RTTI        | `C$ti$` Path                 |
| `mi`   | Module initializer      | `C$mi$` Path                 |
| `vt`   | Trait-object table      | `C$vt$` Trait `$f` Path      |
| `vf`   | Table of a called value | `C$vf$` Type                 |

A trait-object table's symbol is the trait-impl method's without the member and
signature: the trait's path with its arguments, then `$f` and the implementing
type's path. `virtual &Shape` over a `Circle` names
`C$vt$4Main.5Shape$f4Main.6Circle`, demangled `<vtable for Main::Shape for
Main::Circle>`; two traits' tables for one type differ by the trait.  The
function a table's first word points at, releasing the value, is internal to
the table's module and named `__cryo.release.` followed by the table's symbol;
it is no mangled symbol, and no other module links against it.

The table of an object of a function type, `virtual (i32) -> i32`, is named after
the type of the value behind it alone, which says what the value is called as: a
closure's, or a function type for a named function and a lambda that captures
nothing. `C$vf$F$Li$Gi` is demangled `<vtable for the call of fn(int) -> int>`. The
function such a table holds for a function type calls the function the value's
address leads to; it is internal to the table's module and named `__cryo.table.`
followed by the table's symbol.

An object that requires `Send` or `Sync` has the table of the object that does
not. In a type it has the argument `N$L4Send$G`, then `N$L4Sync$G`, for each of
the two it requires before its trait: `virtual &Shape` is
`N$L10VirtualRef$LN$L4Main.5Shape$G$G$G`, and the one that requires `Send` too is
`N$L10VirtualRef$LN$L4Send$G_N$L4Main.5Shape$G$G$G`.

A type with no `Drop` implementation of its own that owns something through
its fields, variant payloads or elements is released by its drop glue: a
function of the value's address, defined once in each module that releases a
value of the type and called from every such release. It is internal to that
module and named `__cryo.drop.` followed by a number the module assigns in the
order it first releases each type; like the release function above, it is no
mangled symbol, and no other module links against it.

A trait's default that an object's table cannot hold (`map`, `filter`, `take` of
`Iterator`), compiled for an object a bound is met by, is a plain method and
carries no tag. Its path is the trait's, then one segment that is the object
type's encoding (§8) prefixed by its length, then `-` and the method's leaf, then
its signature: `map` for a `virtual mut &Iterator<i32>` is
`C$3std.4core.4iter.8Iterator.58$N$L13VirtualMutRef$LN$L3std.4core.4iter.8Iterator$G_i$G$G-3map$F...`.
The path names neither the module that asked for it nor the value behind the
object, so one symbol serves every call at that object type, and two traits or
two object types give two symbols.

The tags `ct` and `dt` are reserved and not emitted.

Plain functions, methods, global variables, and named-type symbols carry no kind tag.
A closure carries none either: it is a synthesized type with a `__call__` method
(§11).

---

## 5. Paths and Identifiers

A path is a chain of length-prefixed identifiers joined by `.` for namespace nesting,
with an optional final `-` segment naming a member of the preceding type:

```
Math::Vector::Vec2          ->  4Math.6Vector.4Vec2
Rect.area  (method)         ->  4Rect-4area
```

Each identifier is encoded as its **UTF-8 byte length** in decimal followed by the raw
bytes (`<length><bytes>`). Lengths count bytes, not code points, so Unicode identifiers
require no escaping: `café` (5 bytes) -> `5café`. Length-prefixing also makes embedded
`_` unambiguous, so identifiers need no escape rules of their own.

An attribute that a program declares has a name space of its own, so the type of what it
holds is named as it is written, marks included: `![range]` in `Game::Rules` ->
`4Game.5Rules.8![range]`. A type `range` beside it is `5range`.

---

## 6. Generic Argument Lists

Generic arguments are written `$L` Type {`_` Type} `$G` and attach to the segment they
specialize:

```
Pair<int>                   ->  4Pair$Li$G           (in a type encoding, §8)
Pair<int>::new              ->  104Pair$Li$G-3new    (as a path segment)
Math::Vec2<int>             ->  4Math.4Vec2$Li$G     (in a type encoding)
```

Each distinct monomorphization therefore produces a distinct symbol.

A specialization's identifier - the leaf with its argument list, `4Pair$Li$G` -
is the name the compiler declares the monomorphized item under, and as a PATH
SEGMENT (§5) it is length-prefixed like any other identifier: `Pair<int>::new`
is `104Pair$Li$G-3new`, `identity<int>` is `148identity$Li$G`, and the length
counts the whole identifier, `$L…$G` included.  A generic method's instance
names its member segment the same way, with the method's own arguments:
`S.pick<int>` is `1S-104pick$Li$G`, and `Pair<long>::make<int>` is
`104Pair$Ll$G-104make$Li$G`.  Inside a type encoding (§8)
the leaf-generics form is written directly, `N$L4Pair$Li$G$G`, because there
the argument list belongs to the type reference rather than to a declared
identifier.  So one specialization is spelled two ways: `137NonNull$Lh$G` as
the owner of its own methods, `N$L3std.4core.3ptr.7NonNull$Lh$G$G` as a
parameter or return type.

---

## 7. Signatures

Function-like symbols carry a signature: `$F` ParamList `$R` ReturnType. Data symbols
(type info, module initializers, globals, named-type labels) omit it entirely.

- An empty parameter list is the literal `v`.
- A non-static method encodes its receiver as the first parameter: `$s` for `&this`,
  `$m` for `mut &this`. These markers are valid only in first position; a reference in
  any other position uses the `R` prefix.
- Remaining parameters are encoded types joined by `_`.
- A variadic function appends `$V` after its last fixed parameter (at least one fixed
  parameter is required before `$V`).

```
noop() -> void                      ->  C$4noop$Fv$Rv
Rect.scale(mut &this, int) -> void  ->  C$4Rect-5scale$F$m_i$Rv
printf(string, ...) -> int          ->  C$6printf$FS$V$Ri
```

---

## 8. Type Encoding

### 8.1 Primitive codes

| Type        | Code | | Type      | Code |
|-------------|------|-|-----------|------|
| `i8`        | `a`  | | `u8`      | `h`  |
| `i16`       | `s`  | | `u16`     | `t`  |
| `i32` / `int` | `i` | | `u32`     | `j`  |
| `i64`       | `l`  | | `u64`     | `m`  |
| `f32`       | `f`  | | `f64`     | `d`  |
| `boolean`   | `b`  | | `char`    | `c`  |
| `string`    | `S`  | | `void`    | `v`  |
| `()` unit   | `u`  | |           |      |

Codes are single lowercase letters except `S` (string), uppercased to avoid clashing
with `s` (`i16`). Additional rules:

- `int` is pinned to 32 bits and collapses to `i32`'s code `i`.
- `i128` and `u128` collapse to the 64-bit codes `l` and `m` respectively.
- `never` has no dedicated code and maps to `v`.

### 8.2 Composite types

| Cryo type            | Encoding                                | Example                          |
|----------------------|-----------------------------------------|----------------------------------|
| Pointer `T*`         | `P` + `T`                               | `int*` -> `Pi`                    |
| Reference `&T`       | `R` + `T`                               | `&Vec2` -> `RN$L4Vec2$G`          |
| Array, fixed `[T; N]`| `A$L` N `$G` + element                  | `[int; 8]` -> `A$L8$Gi`           |
| Named type           | `N$L` Path `$G`                         | `Math::Vec2` -> `N$L4Math.4Vec2$G`|
| Generic instance     | `N$L` Path `$L` args `$G$G`             | `Pair<int>` -> `N$L4Pair$Li$G$G`  |
| Optional `T?`        | `N$L8Optional$L` T `$G$G`               | `int?` -> `N$L8Optional$Li$G$G`   |
| Constant argument `N`| `K` type `$L` value `$G`                | `Grid<4>` -> `N$L4Grid$LKl$L4$G$G$G` |
| Tuple `(T0, T1, ...)`  | `N$L5Tuple$L` T0 `_` T1 ... `$G$G`        | `(i32, i32)` -> `N$L5Tuple$Li_i$G$G` |
| Volatile place `volatile T` | `N$L8Volatile$L` T `$G$G`        | `volatile u32*` -> `PN$L8Volatile$Lj$G$G` |
| Function `fn(...)->R`  | `F$L` params `$G` R                     | `fn(int,int)->int` -> `F$Li_i$Gi` |
| Trait object `virtual &Tr<A>` | `N$L10VirtualRef$L` Tr `_` A ... `$G$G` | `virtual &Shape` -> `N$L10VirtualRef$LN$L5Shape$G$G$G` |
| Trait object `virtual mut &Tr` | `N$L13VirtualMutRef$L` Tr ... `$G$G` | `virtual mut &Shape` -> `N$L13VirtualMutRef$LN$L5Shape$G$G$G` |
| Trait object `virtual Tr*` | `N$L10VirtualPtr$L` Tr ... `$G$G`      | `virtual Shape*` -> `N$L10VirtualPtr$LN$L5Shape$G$G$G` |
| Value behind a trait object `virtual Tr` | `N$L7Virtual$L` Tr ... `$G$G` | `virtual Shape` -> `N$L7Virtual$LN$L5Shape$G$G$G` |

Notes:

- A dynamic array `[T]` is the generic instance `Array<T>` with the default
  allocator and is encoded as that instance:
  `[int]` -> `N$L3std.11collections.5array.5Array$Li_N$L3std.5alloc.9allocator.15GlobalAllocator$G$G$G`.
- A fixed array's length
  is part of the mangling, so `[int; 4]` and `[int; 8]` are distinct symbols.
  The length is written before the element, so a nested fixed array writes its
  outer length first: `[[u64; 2]; 3]` -> `A$L3$GA$L2$Gm`.
- A constant given to a constant parameter (`const N: i64`) is an argument like a
  type: the code of its type, then its value in decimal digits. A value below
  zero has an `n` before its magnitude, `Offset<-1>` -> `N$L6Offset$LKl$Ln1$G$G$G`.
  A `boolean` is 0 or 1 and a `char` the number of its character.
- `Optional`, tuples and volatile places are encoded as named generics over the
  reserved names `Optional`, `Tuple` and `Volatile`, so distinct element shapes never share a symbol.
  A trait object is encoded the same way, over one reserved name per form,
  whose first argument is the trait and the rest the trait's arguments in
  the order the object writes them.
- A generic parameter that survives to mangling (a resolution leak) is encoded as a
  named type over its parameter name, making the leak visible in IR rather than
  silently colliding.

---

## 9. Operator Codes

For `op` symbols the member name is replaced by a canonical code:

| Operator | Code  | | Operator   | Code   |
|----------|-------|-|------------|--------|
| `+`      | `add` | | `==`       | `eq`   |
| `-`      | `sub` | | `!=`       | `ne`   |
| `*`      | `mul` | | `<`        | `lt`   |
| `/`      | `div` | | `<=`       | `le`   |
| `%`      | `mod` | | `>`        | `gt`   |
| `&`      | `band`| | `>=`       | `ge`   |
| `\|`     | `bor` | | `&&`       | `land` |
| `^`      | `xor` | | `\|\|`     | `lor`  |
| `<<`     | `shl` | | `!`        | `lnot` |
| `>>`     | `shr` | | `[]`       | `idx`  |
| `()`     | `call`| | unary `-`  | `neg`  |

---

## 10. Overload Suffix

`$O` followed by a decimal index disambiguates symbols that would otherwise collide.
It is available to distinguish function overloads whose signatures alone do not (e.g.
overloads differing only in return type); the decoder accepts it, and no encoder
emits it today.

```
C$3foo$Fi$Ri          first foo
C$3foo$Fi$RS$O1       second foo, index 1
```

---

## 11. Data Symbols

Data symbols carry no signature. Their forms:

| Symbol                     | Encoding                          | Example                       |
|----------------------------|-----------------------------------|-------------------------------|
| Type info                  | `C$ti$` Path                      | `C$ti$6Animal`                |
| Module initializer         | `C$mi$` Path                      | `C$mi$4Math.6Vector`          |
| Global / constant          | `C$` Path                         | `Math::PI` -> `C$4Math.2PI`    |
| A type's constant          | `C$` Path with a `-` member       | `Geom::Point::ORIGIN` -> `C$4Geom.5Point-6ORIGIN`; `i32::MAX` -> `C$3i32-3MAX` |
| Named-type (LLVM type name)| `C$` Path                         | `Math::Vec2` -> `C$4Math.4Vec2`|
| Generic-instance label     | `C$` Path-with-leaf-generics      | `Pair<int>` -> `C$4Pair$Li$G`  |

A root-namespace global with no enclosing namespace takes the bare `C$<name>` form
(e.g. `C$3foo`). Module initializers are linked into a global init list run before
`main`.

A closure has no data symbol of its own.  It is lowered to a synthesized type
`<namespace>::__Closure_<N>` (its lambda the Nth written in the module, from 0,
whether or not those before it capture anything) whose body is
its `__call__` method, and both mangle as any type and method do:
`C$4Main.11__Closure_0-8__call__$F$s_i$Ri`.  A generic function called with a
closure argument is specialized over the closure TYPE like any other argument:
`apply<Main::__Closure_0>` is `C$4Main.345apply$LN$L4Main.11__Closure_0$G$G$F…`.
The name says only where the lambda is written, so a program and the library
archive it links give one closure one name whichever bodies each checks.  One
lambda makes a closure type each time its body is checked: in a form of a
function given closures the number is followed by `_` and a letter for each
parameter (`d` as declared, `c` a closure that is `Copy`, `o` one that is not),
and each check after the first, as an arm of a `static match` has, adds `_1`,
`_2`, and so on.

---

## 12. Examples

| Source                                              | Mangled |
|-----------------------------------------------------|---------|
| `Hello::main() -> int`                              | `C$5Hello.4main$Fv$Ri` |
| `Util::add(a: int, b: int) -> int`                  | `C$4Util.3add$Fi_i$Ri` |
| `Rect.area(&this) -> int`                           | `C$4Rect-4area$F$s$Ri` |
| `Rect::new(w: int, h: int) -> Rect`                 | `C$4Rect-3new$Fi_i$RN$L4Rect$G` |
| `Pair<int>::new(int, int) -> Pair<int>`             | `C$104Pair$Li$G-3new$Fi_i$RN$L4Pair$Li$G$G` |
| `Math::Vector::Vec2.dot(&this, Vec2) -> f64`        | `C$4Math.6Vector.4Vec2-3dot$F$s_N$L4Math.6Vector.4Vec2$G$Rd` |
| `identity<int>(x: int) -> int`                      | `C$148identity$Li$G$Fi$Ri` |
| `Main::apply<Main::__Closure_0>(f, x: int) -> int`  | `C$4Main.345apply$LN$L4Main.11__Closure_0$G$G$FN$L4Main.11__Closure_0$G_i$Ri` |
| closure `(n: int) -> int { … }` in `Main`, its call | `C$4Main.11__Closure_0-8__call__$F$s_i$Ri` |
| `write(buf: int*, len: int) -> int`                 | `C$5write$FPi_i$Ri` |
| `Dog::Dog(name: string)`                            | `C$ct$3Dog-3Dog$FS$Rv` |
| `Dog::~Dog(&this)`                                  | `C$dt$3Dog-3Dog$F$s$Rv` |
| `Vec3 + Vec3 -> Vec3` (operator)                    | `C$op$4Vec3-3add$F$s_N$L4Vec3$G$RN$L4Vec3$G` |
| `impl Display for Dog { fmt(&this) -> void }`       | `C$tr$7Display$f3Dog-3fmt$F$s$Rv` |
| `impl Conv<int> for S { conv(&this) -> int }`       | `C$tr$4Conv$Li$G$f1S-4conv$F$s$Ri` |
| `extern "C" puts(string) -> int`                    | `puts` (unmangled) |

---

## 13. Stability Guarantees

Within a single spec version:

- Changing a function's parameters or return type changes its mangled name.
- Adding, removing, or changing generic arguments changes the mangled name.
- Renaming a namespace, type, or member changes the mangled name.
- Reordering items within a file does not change any mangled name.
- Identical input always produces identical output, independent of compilation order
  or compiler build.

`extern "C"` symbols are exempt: their linker name is the source name and is fixed by
the foreign ABI, not by this scheme.

---

## 14. LLVM Disambiguator Suffix

LLVM may append `.` followed by a decimal integer to a symbol name when it resolves a
collision at module-link time. A correctly mangled Cryo symbol never collides, so this
suffix should not appear in practice. The decoder nonetheless tolerates an optional
trailing `.<decimal>`, exposing it separately rather than rejecting the input, so it
remains robust against partially linked IR dumps.
