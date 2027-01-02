# ABI Lowering - As-Built

This document describes how Cryo lowers function signatures and call sites
to LLVM IR, as actually implemented in the compiler.

Conventions: **SysV x86-64, Win64 (Microsoft x64), AAPCS64 (ARM64) and what
Windows and Apple make of it on ARM64**.
`AbiKind::of` picks between them from the target, and `classify_param` /
`classify_return` dispatch to the matching rules; nothing in the rest of codegen
knows what platform it is generating for. Sections 1-5 describe the SysV path,
the most elaborate of them; section 2a says where Microsoft x64 differs, section
2b where ARM64 does, and sections 2c and 2d what is different there on Windows and
on macOS. A target whose processor has no convention here is refused (`E0647`).

## 1. Seam architecture

The single source of truth for "how does this parameter / return value
cross the function-call boundary" is `AbiClassifier`, defined in
`compiler/src/compiler/codegen/abi.cryo`.

```
            +-----------------------------------------+
            |  CodegenContext::abi  (AbiClassifier)   |
            |   - type_mapper: TypeMapper*            |
            |   - sret_kind, byval_kind (cached IDs)  |
            +---------------+-------------------------+
                            | back-pointer
       +--------------------+--------------------+----------------+
       v                    v                    v                v
DeclarationEmitter      ExprOps          SymbolResolver    CallEmitter
(declare_function,   (codegen_call,   (build_function_   (post-call
 declare_method,      codegen_return,   ltype for cross-   coercion at
 prologues)           coercion paths)   module externs)    call sites)
```

Every site that needs to know "how is this value laid out at the LLVM
boundary?" routes through `AbiClassifier`. Codegen never inspects Cryo
types directly to make that decision.

### Plan types

`ParamPlan` describes a single parameter or return value:

```cryo
type struct ParamPlan {
    cryo_type:  TypeRef;     // original source type
    cls:        ArgClass;    // Direct | DirectPair | Indirect | Ignore
    llvm_slots: [LType];     // 0, 1, or 2 LLVM-level slots
    attr:       AbiAttr;     // None | ByVal | SRet | OnSixteen
    pointee_ty: LType;       // for Indirect: the pointee type
                             // for Direct-with-coercion: the source type
}
```

`SignaturePlan` collects the return plan and per-parameter plans plus
the assembled LLVM function type:

```cryo
type struct SignaturePlan {
    return_plan:  ParamPlan;
    param_plans:  [ParamPlan];
    llvm_fn_type: LType;
    sret_slot:    boolean;  // true => LLVM param 0 is the result pointer
    is_variadic:  boolean;
}
```

## 2. Classification rules (SysV x86-64)

Driven by the aggregate's `size_bytes()` after unwrapping `TypeAlias`
and `InstantiatedType` to the concrete kind. Aggregate kinds are
`Struct`, `Enum`, `Tuple`, `Optional` and `Object`. Primitive scalars
(`Int`, `Float`, `Pointer`, `Reference`, ...) and `Array`/`String`/etc.
are always Direct.

A trait object (`Object`, every form) lowers to `{ ptr, ptr }`: the
value's address, then its table's.  It is a 16-byte aggregate of two
INTEGER eightbytes, so on SysV it travels as a `DirectPair` in two GP
registers, and on Win64 (above 8 bytes) indirectly, through a pointer to
a caller-made copy.

The value behind an object (`VirtualValue`, `virtual Shape` with no mark)
has no layout and is never passed: it is only reached through its address.
A pointer or a reference to it is the object, so the `T*` of a
`Box<virtual Shape>` is the two words above.  Its size, its alignment and
its release are read from the table: `size_of_value` and
`alignment_of_value` load words 1 and 2, and a release calls word 0 where
that is not null.

A reference to the slice item (`&Slice<T>`, `mut &Slice<T>`) lowers to
the slice itself, `{ ptr, i64 }`: the elements' address, then their count.
It is classified as the slice's struct is - a 16-byte aggregate of two
INTEGER eightbytes - and travels that way: a `DirectPair` on SysV, a
pointer to a caller-made copy on Win64.  A slice is only borrowed, so this
is the one way a slice crosses a call.
A `&this` method of the slice takes its receiver the same way; the
prologue binds `this` to the slot holding the received words, as for a
by-value `this`.

The table an object points at is a constant array of pointer-sized
words, emitted once, in the module holding the implementation, as
`C$vt$<trait>$f<type>` with external linkage.  Its first three words are
reserved: a function of the value's address releasing the value in full
- its type's `Drop` implementation's `drop`, then every field it owns, as
its scope's exit would - or null for a type that owns nothing; the type's
size; and its alignment.  The release function is internal to the
implementation's module, named after the table, `__cryo.release.` then
the table's symbol.  Then come the methods' words, a trait at a time:
each supertrait's own methods first, laid out by this same rule in the
order the supertraits are written, then the trait's own, each trait in
declaration order and a trait reached twice only the first time, so a
subtrait's table begins with its first supertrait's whole table.  Each
word is the function of the type's implementation of the declaring
trait, which may be in another module, or that implementation's copy of
the trait's default, and null for a method that cannot be called through
an object.  A `null` `virtual T*` has both words null.

The table behind an object of a function type, `virtual (i32) -> i32`, is
`C$vf$<type>`, with the same first three words and then one more: a
function that takes the value's address and then what the function type
does.  For a closure it is the closure's own call, which takes the
address of what the closure keeps.  For a function pointer it is a
function internal to the table's module, `__cryo.table.` then the
table's symbol, that calls the function at the address.  An object that
requires `Send` or `Sync` as well has the same table and words as one
that does not.

For `type trait Named { name(&this) -> string; }` and
`type trait Shape : Named { area(&this) -> i32; scale(mut &this, by: i32) -> void; }`,
the table behind a `virtual &Shape` holding a `Circle` is:

| word | holds                                                          |
|------|----------------------------------------------------------------|
| 0    | release function for a `Circle`, or null if it owns nothing    |
| 1    | size of `Circle` in bytes                                      |
| 2    | alignment of `Circle` in bytes                                 |
| 3    | `name` of `Circle`'s implementation of `Named`                 |
| 4    | `area` of `Circle`'s implementation of `Shape`                 |
| 5    | `scale` of `Circle`'s implementation of `Shape`                |

A `virtual &Named` over the same value points at a different table, the
one named for `Named`, whose words 0 to 3 are the same.

A call through an object loads the word at three plus the method's
position in that layout and calls it with the object's first word, the value's address,
as the receiver, then the call's own arguments.  The call is classified
from the trait method's declared signature, whose receiver is a pointer
whatever the implementing type, so it passes and returns exactly as a
direct call of the implementation's function does: the same sret slot,
byval copies and register pairs.

### Returns

| Source kind         | Size      | Plan                                                                          |
|---------------------|-----------|-------------------------------------------------------------------------------|
| `void` / `Unit`     | -         | `Ignore` (LLVM `void`, no slot)                                               |
| Scalar / primitive  | -         | `Direct` (one LLVM slot = source type)                                        |
| Aggregate           | 0 / inv.  | falls back to `Direct` (whatever `map_type` says)                             |
| Aggregate           | 1-8       | `Direct` with coercion - one register-sized slot (slot type per the eightbyte rules below) |
| Aggregate           | 9-16      | `DirectPair` - two register-sized slots, wrapped in `{lo, hi}` literal struct |
| Aggregate           | > 16      | `Indirect` with `SRet` - hidden first `ptr sret(%T)` parameter, LLVM returns `void` |

### Parameters

The parameter classifier is unified: `classify_param` applies the same
rules for **both** Cryo-internal and `extern "C"` callees, so the table
below is the single rule for parameters.
`classify_param_extern_c` / `classify_return_extern_c` /
`classify_signature_extern_c` survive only as thin aliases that delegate
to the unified classifiers.

| Source kind         | Size      | Plan                                                                          |
|---------------------|-----------|-------------------------------------------------------------------------------|
| Scalar / primitive  | -         | `Direct` (one LLVM slot = source type)                                        |
| Aggregate           | 1-8       | `Direct` with coercion - one register-sized slot (slot type per the eightbyte rules below) |
| Aggregate           | 9-16      | `DirectPair` - two register-sized slots                                       |
| Aggregate           | > 16      | `Indirect` with `ByVal` - single `ptr byval(%T)` slot                         |

The prologue (`codegen_function_prologue` and `codegen_method_prologue`)
and `declare_method`'s LLVM slot assembly consume these plans
symmetrically: they query `classify_param` per source param, walk LLVM
slot indices by `plan.llvm_slots.length` (so a DirectPair param advances
the index by two), and reconstruct the source struct from `(lo, hi)`
slots via store-at-+0 / store-at-+8.

Because a source parameter can now contribute more than one LLVM slot,
per-parameter attribute attachment (`byval(%T)`) computes the parameter's
starting LLVM slot via `llvm_slot_index_of_param` (which accounts for the
hidden sret slot and earlier DirectPair expansions) rather than the raw
source ordinal - attaching at the ordinal would land the attribute on an
incompatible slot once any earlier parameter is a DirectPair.

The call site recovers a coerced aggregate's size from the **lowered LLVM
type** (`agg_register_size`), not the Cryo `size_bytes()`. This is
load-bearing: an argument can carry an unresolved `InstantiatedType`
whose `size_bytes()` is 0 even though `map_type` lowers it to a correct
16-byte struct, and a `string` literal can be implicitly coerced to a
`Str` parameter as a bare `i8*`. Reading the size off the value/lowered
type (with a slot-budget fallback when the source carries no struct size)
keeps the call site's slot count in agreement with the callee.

## 2a. Classification rules (Win64 / Microsoft x64)

Win64 aggregate classification is markedly simpler than SysV, and lives in
`classify_win64_param` / `classify_win64_return`. For an aggregate of size `sz`:

| `sz` | Class | Lowering |
|---|---|---|
| 1, 2, 4, 8 | Direct | coerced to an integer of that exact size (`i8`/`i16`/`i32`/`i64`), passed in one GP register |
| 3, 5, 6, 7, > 8 | Indirect | caller spills to its own stack and passes a pointer — `byval` for params, `sret` for returns (hidden pointer in RCX) |
| 0 | Direct | falls through to the plain-Direct path, identical to SysV |

Two consequences worth internalising, because they are where SysV intuition
misleads:

- **There is no SSE, HFA, or DirectPair branch.** Win64 passes *every* aggregate
  in GP registers, float-bearing or not — an 8-byte `struct { double x; }` rides
  through RAX, not XMM0.
- **Size alone decides.** Field types never affect the classification, so the
  eightbyte machinery in section 3 is SysV-only.

Reference: [x64 calling convention — Parameter Passing](https://learn.microsoft.com/en-us/cpp/build/x64-calling-convention).

## 2b. Classification rules (ARM64 / AAPCS64)

`classify_aapcs64` handles arguments and results alike:

| Aggregate | Class | Lowering |
|---|---|---|
| one to four floats of one kind and nothing else, at any depth of structs, arrays and unions | Direct | `[N x float]` or `[N x double]`: one float register each |
| 1-8 bytes | Direct | an integer of exactly that size, in one general register |
| 9-16 bytes | Direct | `[2 x i64]`: two general registers, whole |
| 9-16 bytes, a member on a boundary of 16 | Direct | `i128`: two general registers, the first of even number |
| > 16 bytes | Indirect | a result through `sret`, in `x8`; an argument as the address of a copy the caller makes |
| 0 | Direct | as `map_type` has it, no register |

- **One slot, never two.** An argument is in registers as a whole or on the
  stack as a whole. LLVM keeps the parts of an array together; two slots would be
  split between the last register and the stack.
- **No `byval`.** That attribute would put the copy itself among the arguments on
  the stack. The address is an ordinary argument, so `BodyEmitter::spread` makes
  the copy: the callee owns it and may write to it.
- **The boundary of members, not of the type.** What a struct declares for itself
  with `![align(N)]` does not change how it travels. A member that declares it
  does, and floats with such a member carry `alignstack(16)` (`AbiAttr::OnSixteen`),
  since their own type asks for 8 only.
- A slot of 9-15 bytes is wider than the value, so it is filled and emptied by way
  of a temporary of its own size.
- Variable arguments follow the same rules, in registers too.

## 2c. Classification rules (ARM64 Windows)

`AbiKind::WindowsAapcs64` goes through `classify_aapcs64` too. These are the
differences:

- **A variadic function has nothing in float registers**, neither the arguments
  it names nor those past them. `classify_signature` is told (`is_variadic`), and
  an aggregate of floats then goes as any other of its size. A float by itself is
  given to LLVM as it is, and LLVM puts it in a general register. Results are as in
  every other function.
- **The boundary of the type counts.** A struct that declares `![align(16)]` for
  itself is an `i128`, as one with such a member is. Floats never carry
  `alignstack(16)`.
- **The arguments past the named ones lie one after another**, the first 64 bytes
  in the general registers and the rest on the stack, where the callee reads them
  all as one piece of memory. So one of 9-16 bytes may be split between the last
  register and the stack, and `BodyEmitter::spread_extra` gives LLVM its two words
  as two arguments. Clang 20 to 22 does not: it skips the last register, and its
  own callee then reads the wrong bytes.

Reference: [Overview of ARM64 ABI conventions](https://learn.microsoft.com/en-us/cpp/build/arm64-windows-abi-conventions).

## 2d. Classification rules (ARM64 macOS)

`AbiKind::AppleAapcs64` goes through `classify_aapcs64` as well. These are the
differences:

- **Numbers of less than 32 bits fill the register.** Who passes one, or returns
  one, extends it by its sign, and the other side relies on that. So a parameter
  and a result of such a type carry `signext` or `zeroext`, on the function and on
  every call of it.
- **A struct of less than 8 bytes is passed as an `i64`**, and returned in a
  number of its own size. An enum without payloads is the number it is stored as.
- **The boundary of the type counts**, as on Windows: a struct that declares
  `![align(16)]` for itself is an `i128`. Floats never carry `alignstack(16)`.
- **Every argument past the named ones is on the stack**, each in slots of 8
  bytes, or of 16 for an `i128`. LLVM does that by itself for a function declared
  with `...`, so a C function with variable arguments may not be declared without.
  `va_arg` is LLVM's instruction.
- **Every function that calls another keeps its frame pointer**
  (`"frame-pointer"="non-leaf"`), which `LModule::keep_frame_pointers` adds.

Clang 20 puts an aligned struct of two `double`s past the named arguments in slots
of 8 bytes, and its `va_arg` looks for it at the next boundary of 16. Cryo passes it
as Clang does.

Reference: [Writing ARM64 code for Apple platforms](https://developer.apple.com/documentation/xcode/writing-arm64-code-for-apple-platforms).

## 3. Eightbyte slot classification

For each <= 8 byte half of an aggregate ("eightbyte bucket"),
`AbiClassifier::eightbyte_slot_type` picks the LLVM type that occupies
the slot:

1. Walk the struct fields whose offset falls in `[start, end)`.
2. **One float-class field that fully covers the bucket**: emit `double`
   (for F64) or `float` (for F32) - SSE class.
3. **Two F32 fields packing into one 8-byte eightbyte**: emit
   `<2 x float>` via `LLVMVectorType` - multi-float SSE.
4. **Anything else** (mixed int/ptr, multiple non-float fields, F32+F64
   sharing a bucket, ...): emit the integer exactly `bucket_size` bytes
   wide (`i8`, `i16`, `i24`, `i32`, `i40`, `i48`, `i56`, `i64`) -
   INTEGER class. A 3-byte struct travels as `i24`, an 11-byte one as
   `{i64, i24}`; LLVM widens the odd width to the register.

The width is exact because every coercion in section 5 stores one of
the two types and loads the other through the same slot: an integer
wider than the bytes it carries would store past the aggregate's
storage in the callee's prologue and load bytes the caller never wrote.

This matches what clang emits for the same source layouts. The
multi-float SSE branch in particular is required for C interop with
functions returning `{float, float}` - the SysV ABI rides those in a
single XMM register packed as `<2 x float>`, not in two scalar slots
or `i64`.

## 4. Attribute attachment

`sret(%T)` and `byval(%T)` are type-carrying attributes since LLVM 15
made opaque pointers mandatory. `AbiClassifier` caches the named-attribute
kind IDs (`LLVMGetEnumAttributeKindForName`) once per process and exposes:

- `apply_sret_attribute(fn_val, pointee_ty)` - attach to LLVM param slot 0
- `apply_sret_call_attribute(call_val, pointee_ty)` - call-site mirror
- `slot_attribute(plan)` - what a parameter's slot carries: `byval(%T)`, `alignstack(16)`, `signext`, `zeroext` or nothing
- `result_attribute(plan)` - what the result carries: `signext`, `zeroext` or nothing
- `apply_signature_attributes(fn_val, plan)` - all of a function's, from its `SignaturePlan`
- `apply_byval_call_attribute(call_val, llvm_idx, pointee_ty)` - `byval(%T)` on one call
- `apply_call_site_attrs_from_plan(call_val, plan*)` - bulk apply from a `SignaturePlan`, for function-pointer call sites where attribute queries don't work

Function-side and call-site attributes are **independent in LLVM** and
must both be set for the verifier and optimizer to treat the slot
correctly. Direct calls to named functions use the attribute-query
path (`sret_pointee_of`, `byval_pointee_of_param`, both gated by
`LLVMIsAFunction`); function-pointer calls use the plan-driven
`apply_call_site_attrs_from_plan` helper.

## 5. Coercion semantics

When the LLVM-level call/return signature uses a different shape than
the Cryo source-level type, the two sides need explicit reshape:

### Post-call coercion (caller)

`call_emitter.cryo` after `codegen_call`. When the call result is a
literal struct (DirectPair shape) or a register-shaped scalar/vector
and the AST node's resolved type is a struct, the result is spilled to
a stack temp typed as the *call result* and reloaded at the source
struct's LLVM type. Both shapes describe the same source-level value
byte-for-byte, so the round-trip is correct.

Detection uses `LTypeKind` to dispatch into shape-aware branches and
raw `void* != void*` to catch named-vs-literal struct identity
mismatches in the equal-kinds case.

### Arg-pass coercion (caller, per arg)

`codegen_call_direct` in `expr_ops.cryo`. For each call argument, if
the LLVM-actual and LLVM-expected types disagree:

- `Integer | Float | Double | Vector` expected, `Struct` actual:
  <= 8 byte aggregate param - spill struct, reload as scalar/vector.
- `Integer | Float | Double | Vector` expected, `Pointer` actual where
  the arg is an <= 8 byte aggregate by *address* (an lvalue, or a `T*` /
  `&T` to the aggregate, detected via `agg_register_size`): load the
  register through the pointer. This takes priority over the generic
  `Integer <- Pointer` `ptrtoint` below - `ptrtoint`-ing the address
  would pass the pointer where the callee expects the aggregate's bytes
  (e.g. an 8-byte `LBuilder` reached through `this.builder: LBuilder*`).
- `Struct` expected, `Integer | Float | Double | Vector` actual:
  the arg came from a register-shaped aggregate return; reshape into
  the named struct.
- `Struct` actual+expected, actual is literal: the arg came from a
  DirectPair return whose `{lo, hi}` shape doesn't match the receiving
  param's named struct; reshape.
- Various `Integer <-> Pointer`, `Struct <-> Pointer` cases for receiver /
  reference plumbing (pre-existing, not ABI-driven).

DirectPair param expansion (a single source aggregate expanding into two
LLVM register slots) is handled by `codegen_call_direct_dp_expand`,
dispatched from `codegen_call_direct` when `expected_count > n`. It
handles all three argument shapes - struct value (spill to temp), lvalue
address, and pointer/reference to the aggregate - loading `lo` at +0 and
`hi` at +8, with a slot-budget fallback for sources that carry no struct
size (e.g. a `string` literal coerced to a `Str` parameter).

### Defining-side coercion (callee)

`codegen_return` in `expr_ops.cryo`. When the function's LLVM return
type is register-shaped (scalar/vector for <= 8 byte returns, literal
`{lo, hi}` struct for DirectPair returns) but the source return value
is a struct, spill the struct and reload as the declared return
type before `ret`. Inverse of the post-call coercion.

`codegen_return` runs before the void-fallback so sret-returning
functions take their dedicated branch first (`store value through
sret slot; ret void`).

## 6. va_list

`va_list` is per-ABI, behind two `AbiClassifier` seams.

`va_list_alloca_type()` gives the storage the variadic prologue allocates:

| Target | Alloca type | What it holds |
|---|---|---|
| SysV x86-64 | `[24 x i8]` | `__va_list_tag[1]` — gp_offset, fp_offset, overflow_arg_area*, reg_save_area* |
| Win64, ARM64 Windows, ARM64 macOS | `i8*` | a single `char*` pointing at the next variadic argument |
| ARM64 | `[4 x i64]` | `__stack`, `__gr_top`, `__vr_top`, and the two `i32` offsets `__gr_offs` and `__vr_offs` |

The sizes are exactly what `@llvm.va_start.p0` expects to initialize, so the
backend writes the right number of bytes per target — no over-allocation.

`forward_va_list()` handles passing a `va_list` **by value** to a C consumer
(`vsnprintf`, `vfprintf`, …). The ABIs differ in a way that is easy to get
wrong:

- **SysV**: `va_list` is `__va_list_tag[1]`, which decays to `__va_list_tag*`.
  Forwarding the alloca pointer directly is correct.
- **Win64, ARM64 Windows, ARM64 macOS**: `va_list` is `char*`. The alloca *holds* that pointer, so it must be
  **loaded** before forwarding. Passing the alloca address would hand the callee
  a `char**` and crash on the first variadic read.
- **ARM64**: `va_list` is a struct of 32 bytes, so it travels as any larger than
  16: the address of a copy.

`@llvm.va_start` / `va_end` always take the alloca address itself and so bypass
this seam on every target.

Inside Cryo code a `va_list` is always the alloca's address: the `args`
bucket, `VaArgs::as_pointer()`, and a `va_list` parameter of a Cryo function,
which is passed that address as it is.  Only a call to a foreign function
(one with no body: an `extern` binding) goes through `forward_va_list`, so a
`va_list` handed through any number of Cryo functions reaches the C consumer
in its by-value form exactly once.

## 7. Adding a further target

`AbiKind` is selected per-process by `AbiKind::of(target)`, and every ABI-shaped
decision routes through a `match` on it. Adding a convention means extending those
matches, not restructuring the seam:

1. Add the `AbiKind` variant and its arm in `AbiKind::of`, and have
   `LTargetMachine` start the processor's LLVM backend where it is a new one.
2. Add its classifier, and dispatch to it from `classify_param` and
   `classify_return`.
3. Add its arms to `va_list_alloca_type()`, `forward_va_list()` and
   `IntrinsicEmitter::emit_va_arg`.
4. Compare every shape of argument and result with a C compiler's, in both
   directions, in registers and on the stack: a mistake is a wrong number, not a
   crash.

Nothing in `DeclarationEmitter`, `ExprOps`, `SymbolResolver`, or the
visit-side emitters needs to know about the target - they all already
go through `this.abi.X` for every ABI-shaped decision.
