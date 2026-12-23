# Async internals

How `async`/`await` is implemented, and the decisions the implementation rests on. For the
*language surface* - what you write and what it means - see [section 18 of the language
reference](../../docs/cryo.md#18-asynchronous-programming). This document is for people changing the
lowering, the runtime, or anything they touch.

Every claim here describes the compiler as it stands. Where a decision could reasonably have gone
another way, the reason it did not is recorded, because those are the parts that get re-litigated.

## 1. The model

**Stackless, poll-driven state machines.** An `async function` is compiled into a generated struct
implementing `Future`; its body is split at every suspension point, values that must survive a
suspension become fields, and calling the function builds the struct instead of running the body.
There is no per-coroutine stack, no stack-switching trampoline, and no green threads. Threads stay
OS threads.

Three consequences fall out of that choice, and they are why it was made:

- **The unwinder is unchanged.** A panic inside an `async function` unwinds the native frame of
  whoever called `poll`. There is no coroutine stack to walk, so async surfaces panics through the
  existing `__cryo_panic` funnel.
- **No new thread-local machinery.** Task-local state is ordinary struct fields in the generated
  future.
- **`async` is a compile-time transformation.** The executor is an ordinary library
  (`stdlib/future/`), not part of the language.

## 2. Why there is no pinning type

A future that holds a pointer into its own fields dangles that pointer when it is moved. Two rules
deal with it, and neither needs a type. **A future may be moved until its first poll and not after**
(`E0459`): before that poll nothing in it has run and it is an ordinary movable struct, and from it on
a sub-future polled in place may have kept its own address. **A reference may not be held live across
a suspension** (`E0455`), since what it leads to may be gone when the future resumes.

This was not a preference. A pinning type that actually enforced anything would need lifetimes, a
borrow checker, and an `unsafe` with teeth - Cryo deliberately has none of the three, so such a type
written here would enforce nothing. The move checker is the language's one *enforced* ownership mechanism, so
routing the rule through it is the only soundly-enforced option available.

The cost is real and bounded: no reference a body binds may cross an await, though a reference it was
given may, since its caller answers for it, and so may a pointer to one of its own locals. The
owned-value rewrite is always available and is the idiom the standard library follows - see §5.

The rule is conservative on purpose. Adding lifetimes and an enforced pinning type later would relax
it without breaking existing code.

## 3. What the lowering guarantees

- **A body is built once and then split.** The body of an `async` function is lowered to MIR as any
  other is, with a `Suspend` where it starts and one in the loop of each `await`
  (`mir/build_awaits.cryo`). `Coroutine` (`mir/coroutine.cryo`) then writes three bodies from it: the
  function itself, which puts its arguments into the future; `poll`, which branches on the state to
  the block a suspension resumes at; and the release.
- **What is held lives in place.** `HeldLocals` (`mir/suspension.cryo`) finds what each suspension
  needs: every local that is live there, and every one whose address was taken, until its storage
  ends. Each is a field of the future from its declaration on, so its address is the future's own and
  holds still across polls. Locals that no suspension holds together share a field, a union of their
  types.
- **An address needs no repair.** The receiver of an `async` method, a slice of a local and a pointer
  to one are ordinary addresses: what they lead to does not move, since a future stays put from its
  first poll on (§2). What a temporary holds is another matter: a future that keeps a borrow of one
  past the statement that releases it is refused (`E0460`).
- **Drop timing is the synchronous one.** Releases are decided on the body before it is split
  (`mir/elaboration.cryo`), so a held value is released where its scope ends, as in a function that
  never suspends, and not when the future is dropped. Deferring a held socket's close to future-drop
  deadlocks real code. An awaited future is released as soon as it has yielded.
- **A future given up unwinds its body.** Each `Suspend` names a `cancel` block, which releases what a
  `return` there would, and the release branches to the one of the state it finds. A body that is
  running is in the finished state, so a panic leaves nothing to release twice; a finished future
  polled again gives `Pending`.

## 4. Runtime shape (`stdlib/future/`)

| Piece                                   | Notes                                                                                                                                                                                                                                                                                                                                                                   |
| --------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `Future` / `Poll` / `Context` / `Waker` | `Output` is an associated type - a future has exactly one result type, mirroring `Iterator::Item`. `Waker` is a manual vtable (`wake_fn` / `clone_fn` / `drop_fn` / `data`), sidestepping `dyn`.                                                                                                                                                                        |
| `Executor`                              | Worker pool, ready queue, per-task atomic run-state. Under `--panic=unwind`, the default, a `catch_unwind` boundary at each poll keeps one panicking task from taking down a worker; under `--panic=abort` the boundary is a plain call and a task panic aborts the process. **Async never *requires* unwind.**                                                          |
| `Reactor`                               | One readiness interface on both platforms: `epoll` on Linux, `\Device\Afd` + `IOCTL_AFD_POLL` + IOCP on Windows. Dedicated thread, one per `Executor`.                                                                                                                                                                                                                  |
| `BlockingPool`                          | For work no readiness reactor can drive - `getaddrinfo` has no non-blocking form, and a regular file is always "ready" to `epoll`. Starts at zero threads, grows on demand to a configurable ceiling (default 512). Job blocks are refcounted, not handshaken: releasing a stored waker can reclaim the task, drop the future, and release the same block re-entrantly. |
| `Sleep`, combinators                    | Deadline chain on the reactor. `join` / `try_join` / `select` / `timeout`, arity 2, nesting for higher arities.                                                                                                                                                                                                                                                         |

**Cancellation is a plain drop.** Releasing a `Select` loser or a `Timeout` victim is what disarms a
`Sleep` and releases an I/O registration. There is no cancellation protocol to implement in a future
beyond a correct `Drop`.

## 5. Invariants that bite

- **A future that needs a buffer owns it.** A future may outlive its caller, so a `u8*` into the
  caller's frame is written through a stale address. Async I/O futures take an `Array<u8>` by value
  and hand it back on completion. This is also what makes the TLS futures sound: OpenSSL requires a
  `WANT_READ`/`WANT_WRITE` retry to repeat the call with the *same* arguments.
- **A future's type waits for its body.** Its fields are what the body holds, so every `async` body is
  built before any other body, and until then nothing lays out the future's type or one that holds it.
- **`E0455` is about bindings, not addresses.** A reference the body binds may not be held at a
  suspension; the address of a local may, as may a slice of one handed to what is awaited.

## 6. Diagnostics

| Code    | Rejects                                                                                                                                                       |
| ------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `E0455` | A reference, or a closure that borrows, held by the body across a suspension. |
| `E0460` | A future kept past the statement that releases a temporary it borrows.          |
| `E0459` | Moving a future after it has been polled.                                                                                                                     |
| `E0364` | An `async` field.                                                                                                                                             |
| `E0365` | A generic `main` (`async` or not), one with parameters, or a return type that is neither `i32` nor `void`.                                                                           |
| `E0600` | A future that would contain itself. |

## 7. Known gaps

- **No async `fs` or `stdio`.** Neither fits a readiness reactor; both need the blocking pool or a
  second, completion-based backend.
- **No async-native synchronisation.** `sync::mpsc` and `Mutex` block the calling worker.

## 8. Testing async code

- **A transport double cannot catch an address bug.** A mock `AsyncTransport` passed all five
  WebSocket shapes while the real-socket pipelined test hung - the defect was a pointer into a
  carried value, which a mock has no way to exhibit. Async I/O changes need a test over a real
  loopback socket.
- **Timing tests must assert ratios, not absolutes.** The `process` concurrency test compares two
  children against one measured the same way (~1.01 concurrent vs ~1.99 serialized); an absolute
  bound encodes the speed of whatever ran it. Pair every ratio with a floor check so a command that
  failed to spawn cannot look concurrent.
- **The Windows AFD reactor is validated** - 30/30 runs, 0 failures, 0 hangs, on a real Windows host
  (2026-07-25). **Do not re-validate it under wine.** wine 9.0 cannot service `IOCTL_AFD_POLL`, so it
  hangs there for reasons that have nothing to do with the backend. That hang was once misread as a
  code defect.
- Assert numbers and drop counts, not just success. Several carrier bugs passed a
  did-it-return-`Ok` test and failed a count-the-drops one.
