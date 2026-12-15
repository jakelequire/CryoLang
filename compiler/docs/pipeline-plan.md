# The typed pipeline: syntax tree, HIR, MIR, LLVM IR

This is the implementation plan for giving the compiler two intermediate
representations between the syntax tree and LLVM IR:

```
source -> syntax tree -> HIR -> MIR -> LLVM IR
```

- **HIR** (high-level intermediate representation): one typed, fully
  resolved, desugared tree per function body. Everything the checker decided
  is written in it explicitly. Nothing in it is looked up again.
- **MIR** (mid-level intermediate representation): one control-flow graph
  per function body, made of simple statements over places. Ownership,
  release points, unwinding and suspension are explicit in it. It is what is
  checked for ownership, optimized, interpreted and translated to LLVM IR.

The plan is not tied to a release number. It is written so that each
milestone leaves the compiler shippable, and so that the order of the
milestones does not depend on which release they land in.

It is a plan, not a specification. Where it settles a question it says why;
where a question is not settled it is listed under "Decisions needed" at the
end, and no milestone that depends on one should start before it is
answered.

## Contents

1. What the compiler does today
2. What is wrong with that, concretely
3. Goals, and what is out of scope
4. The target pipeline
5. HIR
6. MIR
7. Building MIR from HIR
8. Analyses on MIR
9. Generic code and instantiation
10. Closures and async on MIR
11. Optimizations on MIR
12. MIR to LLVM IR
13. Diagnostics
14. The interpreters
15. The language server and other tools
16. Incremental builds, memory and build time
17. Migration without regressions
18. Testing and gates
19. Milestones
20. What this unlocks
21. Risks
22. Decisions needed

---

## 1. What the compiler does today

There is no intermediate representation. One mutable syntax tree is parsed,
then annotated and rewritten in place by every later stage, and code
generation walks that tree to produce LLVM IR.

The driver (`compiler/src/compiler/instance.cryo`) runs each stage across
every module before the next stage starts:

| stage | what it does to the tree |
|---|---|
| lexing, parsing | builds the tree; desugars `\|>`, `<\|`, `??`, formatted strings, `for`-`in` and `T?` while parsing |
| configuration gating, validation, C header import | removes gated declarations; adds imported ones |
| import resolution, name declaration, name resolution | writes a resolution slot on every name and path |
| type declaration, template registration, default expansion, function signatures, type resolution, field type sync | fills the declaration index, the type arena and the generic registry |
| directive processing | applies `![...]` directives |
| body type check | writes a type on every expression; pins every call to its callee; records argument bindings, automatic references, conversions; replaces operators and indexing with calls that share the operand nodes; rewrites `?`; builds closure structures; lowers async functions to state machines |
| monomorphization | clones each generic declaration per instantiation, substitutes types through the clone, resolves the clone's calls again through pins left by the checker, prunes `static match` arms |
| per module: generic validation, move check, dead code, drop insertion, type lowering | checks ownership on the tree; writes release statements, drop flags and unwind cleanup schedules into the tree |
| reachable instances, IR generation, object emission, linking | walks the tree and emits LLVM IR; decides temporaries' lifetimes, drop glue, match dispatch, runtime checks and landing pads while doing it |

The sizes give the proportions: the checker is about 38,000 lines, code
generation 24,000, the passes 21,000 (the move check is 3,900 of them, drop
insertion 4,900, async lowering 8,500), monomorphization 6,600, the
reference interpreter 4,700, out of roughly 180,000.

Several layers under the tree are sound and are kept as they are:

- declaration and symbol identity (`DefId`, `DefTable`, `SymbolID`,
  `OverloadId`) and the resolution slot, which records a failed lookup as an
  answer so that nothing asks twice;
- the type arena (interned types behind `TypeRef`), the declaration index,
  the generic registry and the trait checker;
- the ABI classifier, the type mapper, symbol mangling and the LLVM
  wrappers;
- the constant evaluator and constant table;
- the per-module object cache keyed by bitcode, and the prebuilt stdlib and
  runtime archives;
- the diagnostics machinery, and the gates (`verify`, `selfhost-check`,
  CryoSmith, the census).

## 2. What is wrong with that, concretely

**The ownership rules are implemented three times, and a fourth time as a
check on the other three.** The move check decides what is moved. Drop
insertion decides, separately, where each value is released, and writes the
result into the tree as statements, flags and cleanup schedules. Code
generation decides, separately again, when a borrowed temporary is released
and which temporaries are live on each unwinding edge. The reference
interpreter keeps a fourth, deliberately independent account so the other
three can be tested against it. Each pair has to agree on every construct,
and a disagreement is a leak, a double release or a use after release.

**Ownership is checked on syntax, so the rules follow the shape of the
source.** The move check walks statements and has a special case for each
control-flow construct, with loops handled by re-walking. The language
reference therefore has rules that exist because of the implementation
(a field moved under a condition is refused even when every path moves it).
The planned loan and view checks, which need to know where a borrow is last
used, cannot be expressed this way at all.

**The tree means different things at different times.** A `BinaryExpr`
is an operator before the checker and a carrier for a hidden call
afterwards. A node is a template before monomorphization and a clone
afterwards. Every pass has to know which stages ran before it; the pass
registry tracks this with a set of provision bits that is nearly full.

**Generic code is compiled by copying syntax.** Each instantiation clones
the declaration, substitutes types through it and resolves its calls a
second time. The second resolution is steered by a growing set of pins the
checker leaves behind, because the clone must reach the same answer the
checker reached on the template. Memory and build time grow with the number
of instantiations times the size of the tree.

**Code generation makes language decisions.** Some programs are refused
only while LLVM IR is being emitted, so `cryo check` and the editor accept a
program `cryo build` refuses. Runtime checks, match dispatch and the order
of releases at a statement's end are all decided inside the emitter, where
they cannot be tested without building a program and running it.

**Features that need a simple program form are blocked.** Compile-time
execution needs something to execute. The loan and view phases of the
memory-safety work need a control-flow graph. Async lowering works on the
tree and has to refuse constructs it cannot rewrite (an `await` inside a
`static match` arm or an `unsafe` block, `break` out of a match arm in a
loop that awaits). Caching a checked module for the editor needs a form
that does not hold pointers into a mutable tree.

## 3. Goals, and what is out of scope

Goals:

1. Every function body goes through HIR and MIR on its way to LLVM IR.
   No construct takes another route, and the tree-walking code generator is
   deleted.
2. Ownership is decided once, on MIR: moves, release points, drop flags,
   unwind cleanup, temporaries. The move check, drop insertion and code
   generation's temporary tracking are replaced by one builder and one set
   of analyses.
3. Every error a program can be given is reported before LLVM IR exists, so
   `cryo check`, the editor and `cryo build` agree.
4. No program that compiles today stops compiling, and no program changes
   behaviour, except where a decision in section 22 says so.
5. The compiler is shippable after every milestone. The old path stays the
   default until the new one passes every gate the old one passes.
6. MIR has a text form that can be printed, read back and verified, so each
   stage can be tested on its own.

Out of scope for this plan, although the plan is what makes them possible
(section 20): the loan and view checks, compile-time execution, match
exhaustiveness, shipping MIR in archives, per-function incremental builds,
and parallel analysis. Each is a project of its own once MIR exists.

No change to the language is part of this plan. Where MIR makes it natural
to accept more programs than today, that is listed as a decision.

## 4. The target pipeline

```
discovery, lexing, parsing                      syntax tree (immutable after parsing, eventually)
configuration gating, validation
name declaration, name resolution               resolution slots
type declaration ... type resolution            declaration index, type arena, generic registry
directive processing
body type check                                 typed tree (the checker's decisions)
-------------------------------------------------------------------------------
HIR lowering                 per body           HIR
HIR checks                   per body           unsafe, match coverage, lints
MIR building                 per body           MIR, phase Built
MIR ownership analysis       per body           diagnostics; MIR, phase Checked
drop elaboration             per body           MIR, phase Elaborated
instance collection          whole program      the set of instances to emit
instantiation                per instance       concrete MIR
coroutine transform          per async body     MIR, phase Lowered
MIR optimization             per instance       MIR, phase Optimized
-------------------------------------------------------------------------------
LLVM IR generation           per module
object emission, linking
```

Three things about this shape are decisions, not details.

**The checker stays where it is, and stays on the tree, for now.** Name
resolution, type inference, overload and trait resolution keep their
current homes and their current output. HIR lowering reads what they
decided. Moving the checker's output from tree fields into side tables, and
making the tree immutable, is the last milestone and is separable (decision
7). Rewriting the checker is not part of this plan; doing it at the same
time as replacing everything downstream would leave nothing fixed to test
against.

**Types are resolved before HIR; trait methods on type parameters are
resolved at instantiation.** A call whose receiver is a concrete type names
its callee in HIR. A call through a bound (`T: Hash`, `value.hash()`)
names the trait's item and the receiver type, and is turned into a concrete
callee when the body is instantiated, by one function. That function
replaces the pins monomorphization uses today.

**Generic bodies are checked once, as MIR, and instantiated as MIR.**
Ownership analysis and drop elaboration run on the generic body. Whether a
type parameter has a destructor is not known there, so a release of a
value of parameter type stays a `Drop` terminator and becomes nothing, a
call, or glue at instantiation.

## 5. HIR

### What it is

A tree, one per function body (and one per constant initializer, global
initializer and default argument). It is built from the checked syntax tree
and never changed afterwards.

HIR differs from the syntax tree in four ways:

1. **It is typed from birth.** Every expression node carries its `TypeRef`.
   There is no state in which a node has no type.
2. **Every name is an identity.** A local is a `LocalId`. A function,
   constant, type or variant is a `DefId` with its type arguments. There
   are no strings to look up and no paths.
3. **Every implicit operation is a node.** An automatic reference or
   dereference, a numeric or pointer conversion, a conversion into a trait
   object, a copy out of a place, an operator that calls a method: each is
   written out. What the checker recorded as a flag on a node becomes a
   node.
4. **There is one form of each thing.** One loop form. One call form with
   its arguments in parameter order, defaults filled in. `?`, `??`, pipes,
   formatted strings, `for`-`in` and compound assignment do not exist in
   HIR; their expansions do.

Items are not in HIR. Structs, enums, traits, signatures and implement
blocks stay in the declaration index, the type arena and the generic
registry, which already describe them without the tree.

### Shape

The sketch below fixes the vocabulary. Field lists are indicative.

```cryo
type struct HirBody {
    owner: DefId;
    generics: GenericParameterList*;
    parameters: Array<HirParameter>;
    locals: Array<HirLocal>;
    captures: Array<HirCapture>;
    value: HirExpressionId;
    scopes: HirScopeTree;
    expressions: Array<HirExpression>;
    statements: Array<HirStatement>;
    patterns: Array<HirPattern>;
    source_map: HirSourceMap;
}

type struct HirExpression {
    kind: HirExpressionKind;
    type: TypeRef;
    span: Span;
    scope: HirScopeId;
}

type enum HirExpressionKind {
    Literal(HirLiteral);
    Local(LocalId);
    Constant(DefId, TypeArguments*);
    Function(DefId, TypeArguments*);
    TraitItem(TraitItemReference);
    Field(HirExpressionId, FieldIndex);
    Index(HirExpressionId, HirExpressionId);
    Dereference(HirExpressionId);
    Borrow(HirExpressionId, Mutability, BorrowOrigin);
    Copy(HirExpressionId);
    Call(HirCall);
    Builtin(HirBuiltinOperation);
    Convert(HirExpressionId, ConversionKind);
    Aggregate(HirAggregate);
    Closure(HirClosure);
    Assign(HirExpressionId, HirExpressionId);
    Block(HirBlock);
    If(HirExpressionId, HirExpressionId, HirExpressionId);
    Match(HirMatch);
    StaticMatch(HirStaticMatch);
    Loop(HirLoop);
    Break(HirLoopId, HirExpressionId);
    Continue(HirLoopId);
    Return(HirExpressionId);
    Await(HirExpressionId);
    Unsafe(HirBlock);
    InlineAssembly(HirInlineAssembly);
    Error;
}
```

Notes on the parts that are not obvious:

- **Arenas and ids, not pointers.** Nodes live in arrays owned by the body
  and refer to each other by index. A body can then be dropped, cached or
  handed to another thread as one value, and an id is stable for the body's
  life. This is also what lets the editor keep a body without keeping the
  tree.
- **`Builtin` versus `Call`.** `a + b` on two `i32` is a built-in operation
  with a checked or wrapping mode. `a + b` on a type that implements the
  operator is a `Call`. The checker already makes this distinction; HIR
  makes it visible.
- **`Borrow` records its origin**: written by the programmer, inserted for a
  method receiver, inserted for an argument. The diagnostics need it, and so
  does the rule for how long a borrowed temporary lives.
- **`Match` keeps its patterns as patterns.** Turning a match into tests
  and jumps is the MIR builder's job, so that coverage checking and the
  lints still see the match the programmer wrote.
- **`StaticMatch` stays unpruned in a generic body** and is pruned at
  instantiation. The checker has already checked every arm under its own
  narrowing.
- **The scope tree** records every lexical scope and every temporary scope
  (a statement, a condition, a match arm), each with the node that ends it.
  The MIR builder schedules releases from this tree, so the rules of the
  language reference about where a temporary dies are encoded once, here.
- **`Error`** stands for an expression the checker refused. A body
  containing one is never lowered to MIR, but it can still be shown to the
  editor.
- **The source map** takes a HIR node back to the syntax node it came from,
  and a syntax node to the HIR nodes made from it. Diagnostics, the editor
  and debug information use it.

### Lowering the syntax tree to HIR

A pass, `HirLowering`, run per body. It reads the checker's stamps and
writes HIR. In the finished pipeline it runs straight after the body type
check; until instantiation moves to MIR it runs after monomorphization, on
concrete bodies (section 17). It reports no errors a user can cause:
if the checker accepted a body, lowering it must succeed, and a failure is
a compiler defect reported as such.

What moves into it, and from where:

| construct | today | in the plan |
|---|---|---|
| operators and indexing that call methods | the checker attaches a hidden call sharing the operand nodes | lowering writes a `Call` |
| automatic reference, dereference, conversions | flags and wrapper nodes written by the checker | `Borrow`, `Dereference`, `Convert` nodes |
| `?` | rewritten in place by the checker | lowering writes the match and early return |
| named and default arguments | bindings recorded on the call | arguments placed in parameter order |
| closures | a structure and a call method synthesized as declarations | a `Closure` node with its capture list; the structure's type is still registered by the checker |
| `for`-`in`, `??`, pipes, formatted strings | desugared in the parser | first: read as already desugared; last milestone: the parser keeps them and lowering desugars them, so diagnostics and the editor see what was written |
| async functions | a state machine built on the tree | left as a body containing `Await` until MIR (section 10) |

The first version of lowering reads the tree as it is **before drop
insertion and before type lowering**. Nothing those two passes write is
read by the new pipeline.

### Checks that run on HIR

- **The unsafe check** (which operations need an `unsafe` block): a walk
  with one bit of state.
- **Match coverage**, when the language gets it: patterns are still
  patterns here.
- **The lints** that are about what the programmer wrote: unused variable,
  unused private function, unreachable code after a diverging statement.
  They stay tree-shaped on purpose so that the warnings a program gets do
  not change (decision 3).

## 6. MIR

### What it is

A control-flow graph per body. A body is a list of locals and a list of
basic blocks. A block is a list of statements followed by exactly one
terminator. Every operation that can transfer control, unwind or suspend is
a terminator.

```cryo
type struct MirBody {
    owner: InstanceOrTemplate;
    phase: MirPhase;
    locals: Array<MirLocal>;
    argument_count: u32;
    blocks: Array<MirBlock>;
    source_scopes: Array<MirSourceScope>;
    variable_debug_information: Array<MirVariableDebugInformation>;
    required_items: Array<MirRequiredItem>;
}

type struct MirLocal {
    type: TypeRef;
    mutability: Mutability;
    kind: MirLocalKind;
    span: Span;
}

type enum MirLocalKind {
    ReturnValue;
    Argument;
    Variable;
    Temporary;
    DropFlag;
}

type struct MirPlace {
    local: MirLocalId;
    projection: Array<MirProjection>;
}

type enum MirProjection {
    Field(FieldIndex, TypeRef);
    Downcast(VariantIndex);
    Dereference;
    Index(MirLocalId);
    ConstantIndex(u64);
}

type enum MirOperand {
    Copy(MirPlace);
    Move(MirPlace);
    Constant(MirConstant);
}

type enum MirRvalue {
    Use(MirOperand);
    Reference(Mutability, MirPlace);
    AddressOf(Mutability, MirPlace);
    Binary(MirBinaryOperation, MirOperand, MirOperand);
    CheckedBinary(MirBinaryOperation, MirOperand, MirOperand);
    Unary(MirUnaryOperation, MirOperand);
    Convert(ConversionKind, MirOperand, TypeRef);
    Discriminant(MirPlace);
    Length(MirPlace);
    Aggregate(MirAggregateKind, Array<MirOperand>);
    SizeOf(TypeRef);
    AlignOf(TypeRef);
}

type enum MirStatementKind {
    Assign(MirPlace, MirRvalue);
    SetDiscriminant(MirPlace, VariantIndex);
    StorageLive(MirLocalId);
    StorageDead(MirLocalId);
    Nop;
}

type enum MirTerminatorKind {
    Goto(MirBlockId);
    SwitchInteger(MirOperand, MirSwitchTargets);
    Return;
    Unreachable;
    Call(MirCall);
    Drop(MirPlace, MirBlockId, MirUnwindAction);
    Assert(MirOperand, bool, MirAssertMessage, MirBlockId, MirUnwindAction);
    TypeSwitch(TypeRef, MirTypeSwitchTargets);
    Suspend(MirSuspend);
    InlineAssembly(MirInlineAssembly);
    UnwindResume;
    Abort(MirAbortReason);
}

type enum MirUnwindAction {
    Continue;
    Cleanup(MirBlockId);
    Unreachable;
    Terminate;
}
```

Notes:

- **A place is a local plus a path.** This is the unit ownership is tracked
  in: `pair.first` can be moved while `pair.second` stays owned, and the
  analysis sees two paths under one local.
- **`Copy` and `Move` are different operands.** The builder writes `Move`
  for a value of a type that is not copyable. After that, no analysis needs
  to ask whether a use moves.
- **`Drop` is a terminator** because releasing a value runs user code that
  may unwind. Before drop elaboration a `Drop` means "release this place if
  it is still owned here". After it, a `Drop` is unconditional.
- **`Assert` carries the runtime checks**: bounds, overflow, division by
  zero, division overflow, shift amount, and the no-arm-matched case of a
  match. The check exists in MIR, so an optimization can remove a proven
  one and the interpreter performs the same checks as the compiled program.
- **`CheckedBinary`** yields the result and an overflow flag; the builder
  follows it with an `Assert`. Wrapping arithmetic is a plain `Binary`.
- **`TypeSwitch`** is `static match` in a generic body. It exists only
  before instantiation, which replaces it with a `Goto`.
- **`Suspend`** is `await`. It exists only before the coroutine transform.
- **`MirCall`** holds the callee (a concrete function, a trait item to be
  resolved at instantiation, or a function value in an operand), the
  arguments, the destination place, the block to continue in, and the
  unwind action.
- **Source scopes** carry the lexical nesting and the inlining history, for
  debug information.
- **`required_items`** lists what the body needs to exist: the functions
  it calls with their type arguments, the drop glue it needs, the constants
  it mentions. The instance collector reads this list and never walks the
  body.

### Phases

A body's phase says which constructs it may contain. The verifier checks
the phase's rules, so a pass that runs at the wrong time fails immediately
and visibly.

| phase | set by | what it guarantees |
|---|---|---|
| `Built` | the builder | types are consistent; every block ends in one terminator; conditional `Drop`s and scheduled releases are present |
| `Checked` | ownership analysis | no use of a moved or uninitialized place is reachable |
| `Elaborated` | drop elaboration | every `Drop` is unconditional; drop flags are ordinary locals; every unwind edge has its cleanup |
| `Concrete` | instantiation | no type parameter, no trait item reference, no `TypeSwitch` |
| `Lowered` | the coroutine transform | no `Suspend` |
| `Optimized` | the optimization pipeline | same rules as `Lowered` |

### The verifier

A pass that checks a body against its phase: operand and place types agree
with statement types, every block is reachable or is cleanup, a cleanup
block never jumps to a normal block, a local is used only between its
`StorageLive` and `StorageDead`, a `Call`'s arguments match the callee's
signature. It runs after every pass in a debug build of the compiler and in
the test suite, and after the builder always. A verifier failure is an
internal compiler error naming the pass that ran last.

### The text form

MIR prints to text and parses back. `cryo build --emit=mir` writes it;
tests read it. The text form is what makes each pass testable alone: a test
is a MIR file, a pass name and the expected MIR. Printing must be
deterministic and must not contain session-local identities (a `DefId`
prints as its qualified name, a type as its spelling), because those
numbers depend on the order the file system lists directories in.

## 7. Building MIR from HIR

The builder walks one HIR body and emits blocks. It is where most of the
language's evaluation rules are written down, so it is the part of this
plan with the most detail to get right.

### Expressions

Each HIR expression is lowered in one of three ways depending on where it
appears: as a place (something assignable or borrowable), as an operand
(a value to read once), or into a destination (a place the result must be
written to). Lowering into a destination is what avoids copying aggregates
through temporaries: a struct literal assigned to a local writes its fields
straight into the local.

Evaluation order is fixed by the builder and is the order the language
reference states: operands left to right, the receiver before the
arguments, arguments in the order written (not parameter order, when named
arguments reorder them).

### Scopes and releases

The builder keeps a stack of scopes taken from the HIR scope tree. Each
scope holds the releases scheduled in it. Leaving a scope by any edge
(falling out, `break`, `continue`, `return`, `?`, unwinding) emits the
releases of every scope being left, innermost first, each scope's in
reverse order of creation.

The four release points of the language reference map onto this directly:

1. **End of scope**: a variable's release is scheduled in its scope when it
   is declared.
2. **Assignment over a live value**: the builder emits the evaluation of
   the right-hand side, the releases of the statement's temporaries, the
   store, then the release of the displaced value; when the destination's
   type has no destructor, a plain store.
3. **A discarded result**: an expression statement's value is a temporary
   in the statement's scope.
4. **A borrowed temporary**: a temporary that is borrowed is scheduled in
   its temporary scope, which is the enclosing statement, or the condition,
   or the match arm; a `for` loop's iterable and a `match` statement's
   subject are scheduled in the scope of the whole statement.

All releases are emitted as conditional `Drop`s. The builder does not know
and does not ask whether a place has been moved out of; that is the
analysis's question (section 8).

### Unwinding

Every `Call`, `Drop` and `Assert` that can unwind gets an unwind action.
The builder constructs cleanup blocks lazily: one chain per scope, releasing
what that scope holds and continuing to the enclosing scope's chain, ending
in `UnwindResume`. Chains are shared between all the edges that leave from
the same point in the scope stack. Under the abort panic strategy, no
cleanup blocks are built and every unwind action is `Unreachable`.

A value that is partly constructed when a call unwinds (the first two
fields of a struct literal, the earlier arguments of a call) is covered the
same way: each completed operand is a temporary with a scheduled release
until the aggregate or the call takes ownership of it.

### Matches

The builder compiles a match in two steps: test the subject against the
patterns to choose an arm, then bind the arm's variables and run its body.
The decision procedure tests discriminants and constants and never moves
out of the subject; bindings happen only in the chosen arm. A guard is
evaluated with the bindings available by reference, and a failed guard
falls through to the next candidate.

Bindings made by pattern own what they bind and are scheduled for release
in the arm's scope, like any variable.

### Loops, breaks and labels

HIR has one loop form with an optional result. The builder creates a header
block, a body, and an exit block, and `break` with a value writes the
loop's destination before jumping. `while` and `for` have already been
turned into this form with their conditions inside the body.

### Constants and globals

A constant's or global's initializer is a body like any other. A global
whose initializer is not a constant gets a MIR body that runs at program
start. Whether an initializer is constant is decided here, before LLVM IR
exists, which is what moves the refusals of a computed thread-local and of
a computed global in a freestanding program out of code generation.

## 8. Analyses on MIR

Each analysis is a dataflow problem over the graph, solved to a fixed point
with a shared framework (a lattice, a transfer function per statement and
terminator, forward or backward). Loops need no special handling: the
fixed point is the handling.

### Move paths and initialization

The set of places the body moves from, moves into or releases forms a tree
of *move paths* (`pair`, `pair.first`, `pair.second`). Two forward
analyses compute, at every point, which move paths are **definitely
initialized** and which are **possibly initialized**.

From those two facts:

- a use of a place that is not definitely initialized is **use after move**
  or **use before initialization**, reported at the use with the move's
  location as a note;
- a move out of a place that cannot be moved from (behind a reference, out
  of an indexed element, out of a type with a destructor's field) is
  refused at the move;
- an assignment to a field of a moved value, a move in a loop of a value
  declared outside it, and a move captured by a closure that is called more
  than once all fall out of the same facts with no rule of their own.

These reproduce the diagnostics the tree move check reports today
(section 13 lists the codes). Where today's check refuses a program for a
reason that is about syntax, not about paths, the MIR analysis would accept
it; section 22, decision 1, is about exactly those.

### Drop elaboration

For each conditional `Drop`, using the same two facts:

- the place is definitely initialized: the `Drop` becomes unconditional;
- the place is definitely not initialized: the `Drop` is removed;
- the place is possibly initialized: a drop flag local is created, set
  where the place is initialized and cleared where it is moved from, and
  the `Drop` is guarded by a `SwitchInteger` on the flag;
- part of the place is moved and part is not: the `Drop` is opened into
  drops of the fields that remain, in the order the language reference
  gives for a struct's fields. An enum is opened per variant under a
  discriminant test.

This replaces drop insertion's flag variables, its per-branch flag writes
and its unwind cleanup schedules, and code generation's liveness flags for
temporaries. There is one mechanism, and it covers normal exits and unwind
edges in the same way because both are just edges.

### References that escape, and temporaries

The checks the tree move check makes about references today move here:
returning a reference to a local, storing one where it outlives its
referent, a closure that borrows a local and escapes, a borrow of a
temporary that is used after the temporary is released. On MIR these are
questions about which local a reference points into and whether that
local's `StorageDead` can be reached before the reference's last use.

They are built so that the loan and view phases of the memory-safety work
extend them: the same facts (which place a reference was derived from, and
where the reference is live) are what a loan check needs. This plan
delivers today's checks on that foundation and stops there.

### Other analyses

- **Liveness** of locals (backward), used by the coroutine transform, by
  storage marker placement and by the optimizer.
- **Reachability**: blocks no edge reaches are removed after building.
  Whether this also drives the unreachable-code warning is decision 3.
- **Constant evaluation of `Assert` conditions**: an index that is a
  constant out of bounds, a division by a constant zero, are reported at
  compile time as today.

## 9. Generic code and instantiation

### Today

Monomorphization clones the declaration's syntax for each set of type
arguments, substitutes, and resolves the clone's calls again. A separate
pass then works out which instances are reachable.

### The plan

A generic function has one MIR body, in which types may mention type
parameters. It is built, checked and elaborated once. An **instance** is a
`DefId` plus type arguments. Instantiating a body is a walk over its MIR
that:

1. substitutes the type arguments into every `TypeRef` (the type arena
   already does substitution);
2. resolves every trait item reference to a concrete function, by asking
   the trait checker which implementation the now-concrete receiver type
   has. This is one function, `resolve_instance`, and it is the only place
   in the compiler that answers that question after the checker;
3. replaces every `TypeSwitch` with a jump to the arm the concrete type
   selects;
4. resolves every `Drop` of a now-concrete type: removed when the type has
   no destructor and no field that needs releasing, otherwise a call to the
   type's drop glue;
5. evaluates `SizeOf`, `AlignOf` and associated constants.

**The instance collector** starts from the roots (the entry point, exported
functions, test functions, everything with external linkage in a library)
and follows each body's `required_items`, instantiating on demand, until
nothing new appears. It replaces the monomorphizer, the syntax cloner and
substituter, the call specializer and its pins, the routing of
specializations, and the reachable-instances pass.

Two things are kept exactly:

- **Which module owns an instance.** An instance is emitted in the module
  that owns its template, as today, so the object cache and the prebuilt
  archives keep working and the set of objects a program links does not
  change shape.
- **Mangled names.** An instance has the name the mangling specification
  gives it today.

**Drop glue** becomes MIR too: the builder can produce, for any type, a
body that calls the user's `drop` and then releases the fields. Glue is
then an instance like any other, collected and emitted on demand, and no
longer written by hand in the emitter.

A polymorphic recursion that never terminates (a function instantiating
itself at an ever larger type) must be stopped by a depth limit with a
diagnostic, as it is today.

## 10. Closures and async on MIR

### Closures

A closure is a HIR node with a capture list: each capture is a local and a
mode (by reference, by mutable reference, by move). The closure's body is a
body of its own whose first parameter is the closure's environment. The
checker still creates the environment's type, because types must exist
before bodies are checked. In MIR, creating a closure is an `Aggregate` of
the captures, and calling one is a `Call`.

What goes away is the synthesis of closure structures and call methods as
*declarations* in the tree, and with it the need for the move check to have
its own rules for captures: a by-move capture is a `Move` operand in the
`Aggregate`, and the analysis already understands it.

### Async

An async function's body is built as ordinary MIR with `Suspend`
terminators where it awaits. The **coroutine transform** then:

1. computes which locals are live across some `Suspend` (the liveness
   analysis);
2. lays those locals out as fields of the future's state, one variant per
   suspension point, so that locals that are never live at the same time
   can share storage;
3. rewrites the body into a `poll` function: a `SwitchInteger` on the
   state at entry, each `Suspend` becoming "store the state, return
   pending" with the resumption block as a switch target;
4. builds the future's drop glue: a switch on the state releasing what is
   live in that state.

Because it works on a graph, none of the constructs the tree-based lowering
refuses need refusing: an `await` in a `static match` arm, in an `unsafe`
block, or with a `break` crossing it are all just edges.

**The hard part is ordering.** The future's type has to exist when the
checker types the caller, but its layout is known only after the body's
MIR is built and analysed. The plan is for the checker to see the future as
an opaque type with a known name and trait implementations but no layout,
and for layout queries on it to trigger the transform on demand. A cycle
(an async function whose future contains itself by value) is refused with a
diagnostic, as recursion without indirection is for structs. This needs a
design note of its own before the milestone starts (decision 4), and it is
why async moves late.

Until that milestone, async functions keep being lowered on the tree by the
existing pass, and the state machine it produces goes through HIR and MIR
as ordinary code.

## 11. Optimizations on MIR

LLVM stays the optimizer for machine-level work. MIR optimizations exist
for what LLVM cannot see or sees too late: generic code before it is
copied, release points, and the size of what is handed to LLVM at all.

Every pass is a function from a body to a body, can be switched off by
name, is followed by the verifier in a debug build, and has tests in the
text form. They come in three tiers, and each tier is a separate piece of
work that can ship or not.

**Tier 1, always on, including unoptimized builds.** Cleanup, not
optimization: remove unreachable blocks, merge a block into its only
predecessor, remove `Nop`s and storage markers for locals that were
removed, remove a drop flag that is never read. These make every later
stage's input smaller and are needed for the LLVM IR of an unoptimized
build to be no worse than today's.

**Tier 2, optimized builds.** Local and cheap: constant propagation and
folding (including through `Assert`), copy propagation, removal of a
temporary that only forwards a value into its destination, removal of a
release for a place proven moved, simplification of a `SwitchInteger` on a
known discriminant, removal of an `Assert` whose condition is proven.

**Tier 3, optimized builds, later.** Inlining of small functions on MIR
(before instantiation where possible, so the inlined body is copied once
per instance of the caller, not optimized once per instance), resolving a
call through a trait object when the concrete type is known, and removing
a bounds check dominated by an identical one.

Each pass must hold two properties that are tested, not assumed: the
program's output does not change (the MIR interpreter runs the body before
and after), and the release order a program can observe does not change.
A pass that reorders a release past an observable operation is a defect.

Build-time budget: with tier 1 only, the pipeline should cost less than
the tree passes it replaces. That is measured, per milestone, on the
compiler's own build (section 16).

## 12. MIR to LLVM IR

A new emitter that reads concrete MIR and produces LLVM IR, one function
per body. It is far smaller than the tree-walking one, because the
decisions are already made:

| the tree emitter decides | the MIR emitter reads |
|---|---|
| when a temporary is released, on which paths | `Drop` terminators |
| which landing pads exist and what they clean up | cleanup blocks and unwind actions |
| how a match dispatches | `SwitchInteger` |
| where runtime checks go | `Assert` |
| drop glue for each type | glue bodies |
| which hidden call an operator means | `Call` |

What is kept from the current code generator, unchanged or adapted to take
operands in place of syntax nodes: the LLVM wrappers, the type mapping to
LLVM types, the ABI classifier and the lowering of arguments and returns
through it, symbol resolution and mangling, the declaration of functions,
globals and constants, the intrinsic emitter, debug information emission,
and the whole of object emission and linking.

Lowering rules worth stating:

- A local whose address is never taken and that is assigned on every path
  before use becomes an LLVM value with no stack slot; other locals get a
  slot in the entry block. This keeps unoptimized IR readable and small.
- A `Call` with `Cleanup` is an `invoke` to a landing pad that jumps to the
  cleanup block; with `Continue` it is a plain call. The personality
  function is unchanged.
- `StorageLive` and `StorageDead` become lifetime markers.
- `Assert` becomes a conditional branch to a cold block that calls the
  runtime's panic entry for that message, as today.
- Source scopes become debug scopes; each statement and terminator carries
  its span.

**Determinism.** The emitter must produce the same bytes from the same
MIR, whatever order bodies were built in, because the object cache and the
`verify` gate compare bytes. Bodies are emitted in a stable order (by
mangled name within a module).

## 13. Diagnostics

**Wording, codes and spans do not change** unless a decision in section 22
says so. The measure is the compile-fail suite: every file must report the
same codes on the same lines under the new pipeline.

Where each diagnostic comes from afterwards:

| today's source | codes | afterwards |
|---|---|---|
| the tree move check | E0219, E0452, E0453, E0455, E0457, E0459, E0460, E0463 | MIR initialization analysis and the reference checks |
| closure synthesis | E0455, E0457, E0458 | the same MIR checks; E0458 stays in the checker |
| async lowering | E0233, E0306, E0455, E0600, E0900 | the refusals of constructs disappear with the coroutine transform; the rest move to the checker or the MIR checks |
| dead code | W0001, W0002, W0009 | HIR lints (decision 3) |
| type lowering | E0236, E0237, E0646, E0648 | the checker, or HIR lowering where the question is about a body |
| monomorphization | E0306, E0323, E0645, E0900, E0910 | instantiation, reported with the chain of instantiations that led there |
| code generation | E0621, E0622, E0638 and the internal-error codes | every one a program can reach moves to the checker, HIR lowering or MIR building; what remains in the emitter is internal errors only |

Three properties the new pipeline must hold:

1. **Spans come from the source map.** A MIR statement's span is the span
   of the HIR node it was built from, which is the span of the syntax node.
   A diagnostic about a compiler-written operation (an inserted borrow, a
   scheduled release) points at the code that caused it and says what was
   inserted.
2. **One error per cause.** A body the checker refused is not lowered, so
   the MIR analyses never report a consequence of a type error. Within the
   analysis, a place reported as moved is treated as initialized
   afterwards, so one mistake gives one error.
3. **Errors in generic code are reported once, on the template**, by the
   analysis of the generic body. Instantiation reports only what cannot be
   known before it (a `static match` with no arm for the type, a size that
   overflows, runaway recursion).

After the last milestone that touches code generation, a rule becomes
checkable and is added as a gate: **no user-facing diagnostic is emitted
from the LLVM emitter.**

## 14. The interpreters

The reference interpreter (`cryo interpret`) walks the typed tree after
monomorphization and keeps its own account of moves and releases. It is
the oracle CryoSmith compares compiled programs against, and its value is
that it shares no ownership code with the compiler.

The plan keeps that property and adds a second interpreter:

- **The reference interpreter moves to HIR** when monomorphization moves to
  MIR (it can no longer be handed cloned syntax). It interprets generic HIR
  with a type environment. It still computes moves and releases itself,
  from the language reference's rules, sharing nothing with the MIR
  builder. Its role does not change.
- **A MIR interpreter** is new. It executes MIR at any phase: before
  elaboration it tracks at run time which places are initialized and
  performs conditional `Drop`s accordingly; after elaboration it simply
  executes. It has three jobs:
  1. checking each MIR pass (run a body before and after, compare outputs
     and the trace of releases);
  2. a third voice for CryoSmith: reference interpreter, MIR interpreter,
     unoptimized build, optimized build must print the same hash;
  3. the engine compile-time execution will be built on (out of scope
     here, but the interpreter is written with a memory model that can
     serve it: allocations with identity, typed access, defined behaviour
     on every error).

**The release trace** is the specific tool for this migration. Both
pipelines, and both interpreters, can emit the sequence of releases a run
performs (type and source location of each). During the migration, the
traces of the tree pipeline and the MIR pipeline are compared on every
test program. A difference in the trace is a difference in observable
behaviour, found without waiting for a program to crash.

## 15. The language server and other tools

The language server reads the checker's stamps off the tree: types, the
resolution slot of the name under the cursor, the pinned callee of a call.
The formatter reads the syntax tree only. The documentation and coverage
tools read declarations.

None of that changes until the last milestone, because the checker keeps
writing to the tree until then. What changes earlier:

- **An analysis interface** is introduced in the first milestone: the
  questions the language server asks (the type at a position, the
  declaration a name refers to, the callee of a call, the members of a
  type) become functions on one type, and the language server's handlers
  call those and stop reading tree fields directly. The functions read the
  tree today and the side tables later; the handlers do not change twice.
- **Ownership diagnostics in the editor** come from MIR once the analysis
  moves there, so the editor builds HIR and MIR for the bodies of the file
  being edited. This must fit the latency the editor has today
  (decision 6); bodies are independent, so only the edited body needs
  rebuilding.
- **Caching a checked module**, which the roadmap says waits for this work,
  becomes possible once bodies are arenas with ids and no pointers into the
  tree.

## 16. Incremental builds, memory and build time

**Incremental builds keep working the way they do now.** Every module is
analysed and has LLVM IR generated in every build; the cache skips the
backend for a module whose bitcode is unchanged. MIR changes nothing about
that contract. Because the key is the bitcode, the emitter's determinism
(section 12) is the requirement.

Finer-grained reuse (skipping MIR building for a body whose HIR did not
change) is not part of this plan. It would need identities that are stable
across compiler runs, and declaration and type identities today are
assigned in the order files are discovered. The plan avoids making that
worse: nothing in HIR or MIR's text form, and nothing a pass sorts by, may
depend on a session-local number.

**Memory.** Two representations more than today sounds like more memory;
the target is less, because:

- a body's HIR is freed once its MIR is built and its HIR checks have run
  (the editor keeps what it needs);
- a generic body's MIR exists once; today each instantiation holds a clone
  of the syntax;
- a concrete instance's MIR is freed once its LLVM IR is emitted.

**Build time.** The compiler's own build and the unit suite's build are
measured at every milestone, with the stage timings the compiler already
prints. The budget is that no milestone makes either more than 5% slower
than the one before without a stated reason, and that the pipeline after
the old code is deleted is no slower than today.

## 17. Migration without regressions

The constraint is that the compiler compiles itself, ships as a production
tool, and is judged by gates that compare object bytes. A switch of code
generator moves every object the compiler produces. The migration is
shaped around making that one large move provable.

### Both pipelines live side by side until the new one is proven

The new pipeline is selected by a build option, `--pipeline=mir`. The
default stays the tree pipeline. The option is a development switch, not a
documented feature, and it is deleted at the flip.

The two pipelines share everything up to and including the body type
check. They diverge after it:

```
                    +-- tree: monomorphize, move check, drop insertion, tree emitter
checked tree -------+
                    +-- mir:  HIR, MIR, analyses, elaboration, MIR emitter
```

Until the instantiation milestone, the MIR pipeline takes its bodies after
monomorphization, like the tree pipeline does: it lowers the cloned,
concrete bodies. That is deliberate. It means the first complete MIR
pipeline changes only what happens after monomorphization, and
instantiation on MIR is a later, separate change with its own proof.

### No silent fallback

A function is either compiled entirely by the MIR pipeline or the build
fails. During the milestone that builds the MIR emitter, constructs are
brought up one at a time, and the measure of progress is a count: how many
functions of the compiler, the stdlib and the test suite the MIR pipeline
cannot yet compile, by construct. The count is recorded, may only go down,
and must be zero before the flip. It is a development measurement, not a
runtime mechanism: a build under `--pipeline=mir` that meets a construct it
does not handle stops with an internal error naming it.

This is the one place the plan could have used a per-function fallback to
the tree emitter, and it does not. A fallback would let the new pipeline
look finished while the hardest constructs still ran through the old one.

### Shadow mode for diagnostics

Before the MIR ownership analysis is allowed to report anything, it runs
alongside the tree move check and its findings are compared: for every
body, the set of (code, file, line) each produced. The comparison runs over
the compile-fail suite, the compiler, the stdlib, the examples and the
CryoSmith corpus. Every difference is one of:

- a defect in the new analysis (fix it);
- a defect in the old check that the new analysis does not have (record it;
  it becomes a declared behaviour change at the flip);
- a program the new analysis accepts because its rule is about paths, not
  syntax (decision 1 rules on each kind).

Only when the list of differences is empty or every entry is decided does
the MIR analysis become the one that reports.

### The flip

One commit changes the default to the MIR pipeline. Before it:

- the full census passes under `--pipeline=mir`, at both optimization
  levels;
- every example's output matches its golden;
- the CryoSmith corpus agrees across both interpreters and both levels;
- the compiler built by the MIR pipeline builds itself to a fixed point on
  both operating systems;
- the release traces of both pipelines match on every test program;
- the language server and the other tools build and pass their checks;
- build time and memory are within budget.

The flip moves every object. `verify`'s comparison against a baseline has
nothing to say about a change like that except "everything moved", so the
flip needs its own form of declaration (decision 2). The evidence that the
move is safe is the list above, not the object comparison.

After the flip, in following commits: the tree emitter, drop insertion, the
tree move check and code generation's temporary tracking are deleted, the
option is removed, and the pin is rebuilt.

### What each milestone must not do

- Change what the default pipeline produces, before the flip. Every
  milestone before it is verified with `--require-identical` against the
  previous tip, and that check is meaningful because the default has not
  changed.
- Leave a construct handled by both a new and an old mechanism with a
  choice between them at run time.
- Delete an old mechanism before the gate that proves its replacement is
  running.

## 18. Testing and gates

New test kinds, each added in the milestone that introduces what it tests:

| what | form | proves |
|---|---|---|
| HIR lowering | a source file and the expected HIR text | each desugaring, each implicit operation made explicit |
| MIR building | a source file and the expected MIR text | evaluation order, scopes, releases, unwind edges |
| a MIR pass | a MIR text file, a pass name, the expected MIR text | the pass alone, on input written by hand |
| the verifier | MIR text files that must be refused, each with the reason | that the verifier can refuse; one file per rule |
| text round trip | print, parse, print: the two prints are equal | the text form loses nothing |
| ownership diagnostics | the existing compile-fail files, unchanged | codes and lines did not move |
| release traces | every runnable test, both pipelines | observable release order did not change |
| the MIR interpreter | the CryoSmith corpus, a third voice | the interpreter, and through it every pass |
| pass equivalence | each optimization, interpreter output before and after | a pass does not change behaviour |

Existing gates and what they mean during the migration:

- `make verify ... --require-identical` proves the default pipeline did not
  move, for every milestone before the flip.
- A second run of the census under `--pipeline=mir` becomes a gate of its
  own once the MIR emitter compiles everything. It is part of `verify` from
  then until the flip.
- `selfhost-check` gains a run with the MIR pipeline before the flip.
- The roster records the new test files as it does any others.

Each new gate is shown refusing something before it is trusted: a planted
defect that the gate without the new check accepts and the gate with it
refuses. For the verifier this is the refused-MIR files; for the release
trace it is a release deliberately moved by one statement.

Generators (the expected-text files are produced by the compiler) follow
the existing rule: an expected file is regenerated only with a stated
reason, and the tool that regenerates it is in the tree.

## 19. Milestones

Each milestone ends with the compiler shippable and the default pipeline
unchanged, until milestone 6. Sizes are in relative terms only; the
order is what matters.

### Milestone 0: groundwork

- The analysis interface for the language server and tools (section 15);
  handlers moved onto it.
- Function and body records the pipeline needs added to the declaration
  index (a way to enumerate every body with its owner, without walking the
  tree).
- The pass registry's provision set widened beyond its current limit, and
  the per-body pass kind added (a pass that takes a body, not a module).
- `--pipeline` and `--emit=hir|mir` accepted by the driver, doing nothing
  yet.
- Baselines recorded: build time, peak memory, object sizes, for the
  compiler and the unit suite.
- The refusals that live only in code generation and can move to the
  checker today are moved.  The computed thread-local and freestanding
  global initializers (E0646, E0648) are already refused by type lowering.

Exit: `verify --require-identical` passes; the language server builds
against the interface.

### Milestone 1: HIR

- The data structures, arenas and ids.
- `HirLowering` for every construct, reading the checked tree after
  monomorphization.
- The HIR text printer and `--emit=hir`.
- The source map.
- HIR text tests for every construct.

Exit: every body in the compiler, the stdlib, the examples and the test
suite lowers to HIR; the count of bodies that fail to lower is zero.

### Milestone 2: MIR, the builder, the verifier, the text form

- The data structures and phases.
- The builder for every HIR construct, including scopes, releases, unwind
  edges and matches.
- The verifier, with its refused-MIR tests.
- The text printer and parser, with the round-trip test.
- Tier 1 cleanup passes.

Exit: every body builds to MIR that verifies; round trip holds over the
whole population.

### Milestone 3: the MIR interpreter and release traces

- The interpreter for `Built` MIR (tracking initialization at run time).
- Release traces from the tree pipeline, the reference interpreter and the
  MIR interpreter.
- CryoSmith's corpus run through the MIR interpreter.

Exit: the MIR interpreter agrees with the reference interpreter and with
compiled programs on the corpus and on every runnable test it can execute;
traces match.

This milestone comes before the analyses on purpose: it tests the builder,
which is the largest single piece of new logic, against an independent
oracle before anything is built on top of it.

### Milestone 4: ownership on MIR

- The dataflow framework; move paths; the two initialization analyses.
- The diagnostics, run in shadow mode against the tree move check.
- The reference and temporary checks.
- Drop elaboration, and the interpreter extended to `Elaborated` MIR.
- Drop glue as MIR bodies.

Exit: the shadow comparison is empty or every difference is decided;
elaborated MIR executes with the same output and release trace as
unelaborated MIR over the whole population.

### Milestone 5: MIR to LLVM IR

- The emitter, brought up construct by construct against the count of
  functions it cannot yet compile.
- Debug information.
- The census under `--pipeline=mir` as a gate.

Exit: the count is zero; the census, the examples' goldens, CryoSmith and
the self-hosting fixed point all pass under `--pipeline=mir` on both
operating systems; build time and memory within budget.

### Milestone 6: the flip

- The default changes. The moved objects are declared in the form decision
  2 settles.
- The tree emitter, drop insertion, the tree move check and the emitter's
  temporary tracking are deleted. `--pipeline` is deleted.
- The MIR ownership analysis is the one that reports.
- The pin is rebuilt.
- The gate "no user-facing diagnostic from the LLVM emitter" is added.

Exit: every gate passes with one pipeline in the tree.

### Milestone 7: instantiation on MIR

- HIR lowering and MIR building move before monomorphization and run on
  generic bodies.
- Trait item references and `resolve_instance`; `TypeSwitch`.
- The instance collector.
- The reference interpreter ported to HIR.
- The monomorphizer, the syntax cloner and substituter, the call
  specializer and its pins, and the reachable-instances pass are deleted.

Exit: the same set of instances is emitted, with the same names, in the
same modules, as before the milestone (compared as a set); objects are
identical or each move is declared with its reason; memory is lower.

### Milestone 8: closures and async on MIR

- The design note for the future type's ordering (decision 4), agreed
  first.
- Closures as HIR nodes; the synthesis of closure declarations deleted.
- `Suspend`, the liveness analysis, the coroutine transform; the tree async
  lowering deleted.
- The constructs the tree lowering refused become accepted (a language
  change to record in the reference, and a decision to confirm).

Exit: every async test passes; the futures' sizes are no larger than
before.

### Milestone 9: MIR optimizations

- Tier 2, pass by pass, each with tests and the equivalence check.
- Tier 3 if the measurements justify it.

Exit: no change in program output anywhere; measured improvement in build
time or generated code for each pass kept; a pass that improves nothing is
not kept.

### Milestone 10: the tree becomes immutable

- The checker writes its results to side tables keyed by node id; the
  analysis interface reads them.
- The parser stops desugaring; HIR lowering does it.
- The syntax tree is not written to after parsing.
- The compiler library's layering follows: syntax, analysis, HIR, MIR and
  code generation as layers that depend only downwards.

Exit: no pass after parsing holds a mutable reference to the tree.

Milestones 7, 8 and 9 do not depend on each other and can be done in any
order after 6. Milestone 10 can be done at any point after 6, or not at all
(decision 7).

## 20. What this unlocks

Not part of this plan; listed so that the design above can be checked
against what it has to support.

- **Loans and views** (the later phases of the memory-safety work): a
  dataflow analysis on MIR over the reference facts of section 8.
- **Compile-time execution**: the MIR interpreter, with a boundary for what
  a compile-time body may do.
- **Match exhaustiveness and unreachable arms**: on HIR patterns.
- **Releasing values bound by patterns**, **owning trait objects** and
  **closures that escape**: each is a matter of the builder scheduling a
  release, with nothing else to change.
- **MIR in archives**: a library ships the MIR of its generic and inlinable
  functions, so a program instantiates them without the library's source
  being analysed again. Needs identities that survive a compiler run.
- **Per-body incremental builds** and **parallel analysis**: bodies are
  independent values.

## 21. Risks

**The builder gets a release point subtly wrong.** It is the single
largest piece of new logic and it replaces three implementations that have
been corrected against each other for a long time. Mitigation: the
reference interpreter as an independent oracle, release traces on every
test, and milestone 3 placed before anything depends on the builder.

**The flip is too large to verify by the usual means.** Every object
moves. Mitigation: the flip changes a default and nothing else; all the
evidence is gathered before it, under the option; the old pipeline is
deleted in later commits so the flip itself can be reverted.

**The compiler becomes slower or larger.** Mitigation: budgets measured
per milestone; freeing HIR and MIR as soon as they are consumed; tier 1
cleanup always on.

**The async ordering problem has no clean answer.** A type whose layout
depends on analysing a body is new to the type system. Mitigation: it is
isolated in one milestone that nothing else depends on, and the tree
lowering keeps working until it is replaced.

**The migration stalls with two pipelines in the tree.** That is the worst
outcome: twice the code, and every fix made twice. Mitigation: milestones 1
to 6 are one project and should be scheduled as one; nothing else that
touches ownership or code generation should be started while they are in
flight.

**Diagnostics drift.** A span or wording changes because it is now derived
differently. Mitigation: the compile-fail suite compared by code and line
in shadow mode, before the new analysis reports.

**The bootstrap.** The compiler is built by a pinned earlier build of
itself. HIR and MIR are compiler-internal data, so no new language feature
is needed to write them, and no two-step pin rebuild is expected. If the
implementation wants a language feature the pin lacks, that feature lands
and is pinned first, separately.

## 22. Decisions needed

Each is a question with options and a recommendation. None is decided by
this document.

**1. Programs the path-based analysis would accept and today's check
refuses.** Today some refusals follow the syntax: for example, a field
moved inside a condition is refused even when both branches move it. On
MIR the natural rule is "is this path definitely initialized here", which
accepts those programs.

- A. Keep today's rules exactly: the MIR analysis is followed by the
  syntactic refusals, re-implemented on HIR.
- B. Adopt the path-based rules everywhere they are sound, and record each
  newly accepted kind of program in the language reference.
- C. Keep today's rules at the flip (so the flip changes nothing a user can
  see), then relax them one kind at a time afterwards, each as its own
  change.

Recommendation: C. The flip should change no behaviour, and each
relaxation then gets its own review and its own tests. The shadow
comparison in milestone 4 produces the exact list to rule on.

**2. How the flip is declared to `verify`.** Every object moves at once.

- A. A one-off form of declaration for a whole population ("every object,
  for this reason"), added to the gate and used for this commit.
- B. Declare every object individually by generated list.
- C. Exempt the flip commit from the object comparison and rely on the
  evidence listed in section 17.

Recommendation: A. It keeps the rule that every move is declared with a
reason, and it is honest about the size of the move. B is the same
statement in a longer form. C sets a precedent for skipping the gate.

**3. Lints.** The unreachable-code and unused warnings can stay
tree-shaped on HIR, or be derived from the control-flow graph, which would
find more (code after an infinite loop, a variable assigned but never read
on any path).

- A. Exact parity: HIR lints that report what today's do.
- B. Parity at the flip; graph-based lints later as new warnings.
- C. Switch to graph-based lints at the flip.

Recommendation: B. New warnings fail builds that use `-Werror`, so they
should arrive on their own, announced.

**4. The async future's type.** Described in section 10: the type must
exist before its layout can be known.

- A. An opaque type whose layout is computed on demand by running the
  transform, with cycles refused.
- B. Keep the tree-based async lowering permanently and feed its output
  through HIR and MIR.
- C. Decide after a prototype in milestone 8.

Recommendation: A as the direction, confirmed by a short design note and a
prototype before the milestone is scheduled. B keeps 8,500 lines and the
refusals they need.

**5. Where this plan lives.** It is in `compiler/docs/` next to the public
roadmap. The repository's practice is that public documents state plain
items and working detail stays in the local ledger.

- A. Keep it tracked here while the work is planned and in flight; delete
  it when the last milestone lands and the specifications describe the
  result.
- B. Move it to the local ledger and keep only the roadmap's line public.

Recommendation: A. The plan needs to be visible to anyone picking up a
milestone, and it has a clear deletion point.

**6. The editor's latency budget.** Ownership diagnostics will come from
MIR, so the editor builds MIR for edited bodies.

- A. Ownership diagnostics on every keystroke, like type errors, with a
  measured budget that gates the milestone.
- B. Ownership diagnostics on save only.

Recommendation: A, with the budget set from a measurement of today's
response time in milestone 0. Building one body's MIR should be far below
the cost of checking the module.

**7. Whether milestone 10 is part of this project.** Making the tree
immutable and moving the checker's output to side tables is the largest
change to existing code in the plan, and nothing in milestones 1 to 9
needs it.

- A. In scope, last.
- B. Out of scope; a separate project scheduled on its own merits.

Recommendation: B. The pipeline is complete without it. It is worth doing
for the editor and for parallelism, and should be justified by those.

**8. Scheduling.** Not a design question, but the plan depends on it:
milestones 1 to 6 leave two pipelines in the tree until the last of them
lands. They should be scheduled as one continuous project in one release
cycle, with 7 to 9 free to land in later ones.
