# CryoSmith v2: plan

The work the CryoSmith audit recommended, in the order Jake chose:
diversity and execution coverage first, then new features. Each unit is
one commit (code, tests, docs, re-pinned corpus), proved on its own and
pushed to `cryosmith-v2` as soon as it is. Sizes are agent sessions.

Every unit that changes the generator raises `GENERATOR_VERSION`, re-pins
`tests/smith-corpus` (and, from S4, `tests/smith-corpus-swarm`) and says
in its commit why each pinned hash moved or did not.

Per unit: CryoSmith's self-tests with a check that fails under a mutation
of the new feature; `make check-fast`; a `-Werror` build; the smith gate
(`corpus-check --interpret`); the Linux arm where the unit can differ by
host; before/after diversity and execution-coverage figures from the S1
instruments over the same seeds.

## Decisions this plan builds on

| | decision |
|---|---|
| swarm | an opt-in `--swarm` flag; each seed draws its own feature subset, size, helper count and weight table; verify's 24 default seeds keep their text |
| gate | verify's `smith` gate checks the 24 default seeds only; the 24 swarm seeds are pinned by `make smith-corpus-pin` and swarm runs in the nightly farm (Jake, before the merge) |
| farm | nightly at 01:00 for 6 hours, `--interpret`, the pin as reference, the Linux arm; the runner and its configuration are in the tree, the scheduled task is registered by Jake |
| checksums | a generated `checksum(&this) -> u64` per type, identity checks around copies, moves, calls and container round trips, all still folded into the global hash; composite aggregates |
| floats | an exact subset: `+ - *` on small whole values, comparisons, casts; never formatted |

## Units

**Cut for v1.0 (Jake):** S8, S9, S10, S11, S12 and S14 are deferred to
after 1.0. Before the merge, only S13 (the `cryo fmt` oracle: done, as
smith-diff's `--format` configuration, on in the nightly farm) and the
farm's Linux arm (pointed at selfhost's cached Linux stage compiler:
done, `LinuxFromSelfhost` in the farm's configuration) remain. The exact-floats generator work (S8) was taken back out of the
branch and is parked as `.todo/0001-CryoSmith-exact-floats.patch`, which is
untracked. The interpreter's float support stays: it stands on its own.

| unit | contents | size | depends on |
|---|---|---|---|
| S1 | **Instruments.** `cryosmith measure`: each program's construct counts from the model and the pairwise cosine similarity over a seed range (median, 5th percentile, minimum), plus statement-kind mix and the share of `match` subjects that are written variants. `--probe-blocks`: every statement-level block (function bodies, `if`/`else`, loop bodies, `match` statement arms) sets a flag of its own on entry, and `main` prints `cryosmith-coverage <blocks entered> <blocks> <functions entered> <functions>` after the hash line; the hash must not move. `cryogate smith-coverage`: builds and runs probed programs and sums the line | 1 | - |
| S2 | **Swarm mode.** `--swarm`: a per-seed weight table (each dispatch's forms scaled by a factor from {1/4, 1, 4}, never to zero), a per-seed feature subset (keep probability drawn per seed), size and helper count, each drawn only where the command line does not give it; recorded in the header as `swarm`; CryoGate's header reader and reducer carry it | 1 | S1 |
| S3 | **Execution coverage.** `main` calls each helper several times with different arguments; `match` subjects drawn from variables rather than written variants; no zero-trip loops; fewer always-taken early returns. Floor: more than 60% of blocks entered over a seed range, measured by S1 | 1 | S1 |
| S4 | **Swarm corpus and gate.** `tests/smith-corpus-swarm` (seeds 1-24, `--swarm`), `make smith-corpus-pin` pins both; verify checks the default one only | 0.5 | S2 |
| S5 | **The farm runner.** A farm configuration (`--swarm`, `--interpret`, pin as reference, Linux arm, 6 hours) in the tree and a script the scheduled task runs; the one-line registration command documented for Jake | 0.5 | S4 |
| S6 | **Checksums.** A generated `checksum(&this) -> u64` for every struct, enum and owned struct; identity checks: a copy, a move, a pass by value and by reference, a return, a round trip through a generic function and a closure, each compared with the original's checksum; a failed check folds a marker into the hash | 1 to 2 | S3 |
| S7 | **Composite aggregates.** Fixed and dynamic arrays and maps of structs, enums and strings; structs holding arrays, strings and enums; strings and collections passed to and returned from functions; checksums and container round-trip identities over all of them | 2 | S6 |
| S8 | **Exact floats.** `f32`/`f64` values built from small whole numbers, `+ - *` kept exact, comparisons, casts to and from integers; never formatted, observed through an exact cast | 1 | S3 |
| S9 | **Recursion with fuel.** Self- and mutually-recursive helpers taking a fuel counter that bounds depth; the cost model charges the bound | 1 | S3 |
| S10 | **Control flow and patterns.** `loop` with a counted exit, `match` guards, integer and range patterns, loops carrying state beyond the counter | 1 to 2 | S3 |
| S11 | **chars, tuples, f-strings.** `char` values and comparisons, tuples as values and returns, f-strings of generated values observed by their bytes | 1 to 2 | S7 |
| S12 | **Multi-module output.** The same program printed across several modules with imports; the hash must not change | 1 to 2 | S3 |
| S13 | **`cryo fmt` oracle.** A smith-diff configuration that formats the program, rebuilds it and requires the same hash, and that formatting twice changes nothing | 1 | S1 |
| S14 | **The rest of the audit's medium items, as far as sensible:** live-object counter for owned values, more build configurations in the farm (`--opt-level=1`/`3`, `--panic=abort`), a per-function checksum trace mode | 1 to 2 | S5 |

Left out on purpose, as the audit advised: unsafe code and raw pointers.
Large items (operator traits, coverage-guided selection, async, language
server fuzzing, corpus splicing, structure-aware reduction) wait for Jake
after S14.

## Measurement

The audit's figures came from scripts that were deleted with its scratch
directory. S1's instruments replace them and are measured over the same
populations before any generator change, so every later before/after pair
comes from one instrument. Their numbers are not the audit's: they count
the model, not the text, so the two are compared by trend, not by value.
