# Cryo

A self-hosted compiler and language. `bin/cryo` (the pin) builds everything;
the compiler is written in Cryo, in `compiler/src`, and the standard library
is in `stdlib`. LLVM 20 backend, Linux + Windows.

## Before writing a helper: grep the API index

```bash
grep -i "split" docs/stdlib-api.txt
```

`docs/stdlib-api.txt` is a generated one-line-per-symbol index of the whole
standard library, every namespace and declaration. Most utility
operations already exist. **A near-duplicate is worse than an imperfect call**,
because from then on there are two of them and they drift.

Regenerate with `make api-index` after adding public API; `make
api-index-check` fails if it is stale.

## Commands

```bash
make cryo                # build the self-hosted compiler (compiler/build/cryo)
make test                # unit + compile-fail + project suites
make test-census         # the same run, with the suite COUNTS and unit/project NAMES asserted
make verify              # build once; census, examples, lsp, cross, incr, relink, abi, smith
                         # (CryoSmith's pinned corpus, tests/smith-corpus; the swarm
                         # corpus is the nightly farm's, checked only when pinned), deps (the
                         # dependency flow against a local git repository), check-fast
                         # CONCURRENTLY (ARGS="--sequential": one at a time, for a host short
                         # of memory), objects hashed (tests, examples, stdlib archives,
                         # runtime archive members); ARGS="--baseline HEAD --require-identical"
                         # proves a change moved no compiled output (baseline = REV's
                         # compiler/src AND runtime/, the rest from the tree; built in .verify/, cached;
                         # its results recorded per program in .verify/programs, so a new test
                         # re-runs only itself - the programs missing a record run in ONE census,
                         # a pattern each; the tree's census records there too, under the
                         # tree compiler's identity, so a later baseline built to the same
                         # compiler runs none of its census); the tree's gates are replayed from
                         # .verify/tree-runs only when EVERY input matches a passing run's: the
                         # compiler's bytes, every file git lists, bin/ and tests/helpers/,
                         # .toolchains, the C drivers, PATH, the gates and the target;
                         # a change that makes a refused program compile DECLARES its project in
                         # tests/started-compiling (refused before, builds now); one that corrects
                         # a program the baseline built, in tests/started-passing; with a
                         # baseline it also FAILS on a unit-suite build warning the baseline's
                         # build did not print (code, file, line, compared as sets);
                         # ARGS="--baseline REV --baseline-stdlib": the baseline compiler and
                         # its programs built against REV's OWN stdlib, so a stdlib change's
                         # moved objects show (below, "stdlib-only change")
make smith-corpus-pin    # re-pin tests/smith-corpus and tests/smith-corpus-swarm (verify's
                         # `smith` gate checks the first; seeds 1-24, each
                         # with the hash its program prints built at both levels and
                         # interpreted; a seed `cryo interpret` does not cover fails
                         # the gate and the pin) after a CryoSmith generator
                         # version change; verify refuses a cryosmith of another version
make roster-check        # every unit test, project and negative file against the roster
                         # golden (tests/test-roster.txt); its OK line prints the current counts
make check-fast          # cryogate's and cryosmith's self-tests
                         # + pin integrity; builds only cryogate, its unit tests and
                         # cryosmith, with the pin. Run before committing.
make lsp-check           # compile tools/CryoLSP with the compiler under test
make runtime-abi-check   # runtime/abi/lang_items.def against every built runtime link set
                         # (both kinds, both panic strategies) and the `__cryo_` names
                         # compiler/src and stdlib/ spell; a verify gate (`abi`)
make warnings-check      # compiler/ + stdlib archive built with -Werror by the compiler
                         # under test, the stdlib for both OSes and both panic strategies;
                         # DELETES the host's prebuilt stdlib archives first
make cross-check         # runtime/stdlib/compiler/LSP/cryogate/cryosmith for the OTHER OS, objects only, ~80s;
                         # `cryo build --no-link`, so from either host
make vendor-check        # every constant shape survives `cryo vendor`
make deps-flow           # init a library and a program, fetch, run, test, update and build
                         # offline against a local git repository, scratch cache (needs git);
                         # a verify gate (`deps`)
make api-index-check     # docs/stdlib-api.txt is not stale
make doc-coverage-check  # the stdlib's undocumented public declarations are EXACTLY
                         # docs/doc-coverage.txt: a new undocumented one fails, and so
                         # does a listed one now documented (`make doc-coverage-update`);
                         # tools/CryoDocCoverage, built by the compiler under test, runs
                         # its own self-test first
make verify-pin          # both pins match their sidecars (sha256 and stamped commit) AND
                         # each other
make verify-freestanding # the runtime's freestanding configuration, built by the compiler
                         # under test, linked and run
make examples            # smoke-build every examples/ project (refuses a sweep below
                         # the shipped count, `cryogate examples`' --min)
make examples-golden     # build them AND run each with an expected.out, compare its
                         # output (`cryogate examples --run`, both hosts, heavy)
make incremental-check   # incremental build == clean build, per module
make incremental-instance-check  # an edit asking a cached module for a new generic
                         # instance still links (a verify gate: `incr`)
make incremental-runtime-check   # a program is linked again when its runtime is rebuilt
                         # with nothing else changed (a verify gate: `relink`)
make selfhost-check      # byte-identity fixed point, BOTH OS (arms run concurrently), ~2.5 min
make help                # every target, and every side effect beyond its named output
```

Every target that runs the compiler under test (`test`, `test-census`,
`examples`, `lsp-check`, `verify`, ...) rebuilds `compiler/build/cryo` first
when any `.cryo` under `compiler/src` or `stdlib` (or the compiler's
cryoconfig and C headers, the runtime sources, the pin, `.git/index`) is newer
than it, so a manual `make cryo` before them is not needed; `make cryo` is the
same check, and with nothing changed it launches no compiler. That is a timestamp check: after a
branch switch, see the landmine below. `scripts/README.md` says what each
script does and who calls it.

### CI fires on `main` only, so on a branch the enforcement is LOCAL

That is deliberate - the commit rate here would otherwise spend real money on
Actions minutes - and it has a consequence worth stating: **everything in
`.github/` is a merge gate, not a branch gate.** Between now and the merge, the
only things that run are what a person or an agent runs.

So:

- **`make check-fast`** before committing: cryogate's (verify's and
  selfhost's judges among them) and cryosmith's self-tests and pin integrity (`cryogate verify-pin`). It builds only
  cryogate, its unit tests and cryosmith, with the pin, so it is no evidence about the compiler;
  `make verify` is.
- **No commit hook runs.** Nothing refuses a commit; the gates above are
  what a person or an agent runs.

### One verify per session, at the end

A unit that changes the compiler, the stdlib, the runtime or CryoGate is
proved on its own, then committed **locally**:

- its own tests, with the pin as their control (the pin fails them, or
  prints the old answer) and a mutation they refuse;
- `make check-fast`, and a `-Werror` build of `compiler/` by the compiler
  under test;
- the objects it moves declared in **its own commit**, each with the
  reason: `moved:`, `moved-instances:`, `moved-synthesized:`, `moved-archive:`,
  `moved-runtime:`.

Then **one** `make verify ARGS="--baseline <last pushed tip>
--require-identical"` at the end of the session covers every local
commit, and **nothing is pushed until it passes**. Run one mid-session too
once more than about four compiler units have piled up, so a failure still
has few suspects. When it fails, find the culprit by re-running it with
`--baseline` set to each local commit in turn; the handoff records what
the bisect cost.

### What a green gate does NOT tell you

Most of these were, at some point, reporting success for work they had
not done. The remaining limits are here so nobody rediscovers them:

- **An incremental build reports every warning, and "up to date" means
  there were none.** Every module is analysed and has its IR generated in
  every build; the cache skips only the backend of a module whose bitcode is
  unchanged, so warnings never depend on what was cached. A build that
  reported warnings records no whole-build fingerprint, so the next one
  analyses again rather than printing "is up to date". Compare two builds'
  warnings as SETS (code, file, line) all the same: a total hides one
  warning traded for another.
- **`make test` passes on an exit code.** A suite that ran nothing prints no
  header, no summary and no explanation, and exits 0 with `OVERALL PASS`.
  Use `make test-census` wherever the run is being taken as evidence; it
  reconciles what ran against the roster golden. `make test` stays for the
  working loop, where a pattern filter is the point.
- **`cryo test --list` names, it does not pin** - it lists the unit tests,
  the compile-fail files and the projects a run would take, but not what
  each checks, so `roster-check` reads the compile-fail files and projects
  from the filesystem itself. Adding a project or a negative file
  means re-pinning the golden (`--merge` when ADDING; `--update` only when
  deliberately REMOVING). `--update` no longer deletes the other host's
  OS-gated entries - it keeps a golden entry whose test is still
  `![target]`-gated elsewhere in the SOURCE, and drops one whose test is
  actually gone.
- **`outcome: "collect"` passes on its exit code alone.** `project_outcome`
  (`compiler/src/CLI/commands.cryo`) judges a `collect` project's `cryo test`
  exit as it judges a build's: `expect.exit_code` (default 0), or with
  `fails` any non-zero exit; its output and file assertions run against
  that `cryo test` output. What it does add is the child's own
  unit-test count on the verdict (`ok (12 tests)`), and `make test-census`
  refuses a passing `collect` project that ran none - a broken `![test]`
  discovery exits 0 too. `make test` does not check the count. The roster
  golden marks these projects `outcome=collect`.
- **A compile-fail file with no `//~` annotation asserts a code and nothing
  else** - not the line, not the symbol, not the absence of a cascade. Write
  the annotations; `cryogate annotate-negative --cryo <compiler>` generates
  them from a real run and refuses to keep one that does not verify.
- **A diagnostic emitted with no `-->` span cannot be pinned to anything.**
  E0236 is one; its negative test can assert the code alone.
- **`doc-coverage-check` does not count the functions of an `extern`
  block** (libc, the OS calls): they bind a foreign interface whose
  documentation is the platform's, so an undocumented binding passes. It
  counts by name, so a declaration written once per target reads
  documented only when every copy is. It reads only that a doc comment is there, not
  what it says.
- **`selfhost-check` proves stability, not correctness.** Stage 3 builds
  stage 4, so a miscompile that reproduces itself is invisible to it.
- **`make lsp-check` builds with the stage-2 compiler**, which is what makes
  it a gate; `make lsp` builds with the pin and certifies nothing about the
  compiler being built.
- **`incremental-check` compares the program only where the link
  reproduces.** It compares every object of each incremental build with a
  clean build's, and the linked program too when two clean builds of
  unchanged source link the same bytes. A Windows PE carries a link
  timestamp, so on that host the programs are not compared, and the verdict
  line says so: a defect that shows only at the link (a stale archive linked)
  is not seen there.
- **The release smoke runs the STAGED tree, and the Windows one under
  wine.** `cryogate release-smoke` compiles and runs a hello-world with
  the staged tree before it is zipped, not with the archive itself; the
  verify job exercises a different binary by a different link (`make cryo`
  is not `--release-static`).  The Windows tree is smoked under wine with
  llvm-mingw's `clang.exe` driving the link, not on a Windows host with the
  mingw `gcc` an installed `cryo.exe` finds there.  The release workflow's
  `install` job installs the packed Linux tarball and the .deb and uses
  them; the Windows zip is installed and used on a Windows host only by
  `make install-check ARCHIVE=<zip>`, run by hand.
- **A tag off `main` gets `release.yml`'s verify job and nothing else** - CI
  fires only on `main` or a manual dispatch. That job is the last gate before
  a published artifact; keep it in step with what the archive ships.
- **A Windows `make verify` baseline from before the `cxx` requirement stopped
  probing through the shell still leaks `The system cannot find the path
  specified.`** onto the last compile-fail file's line, which moves that
  file's verdict to the next line where verify cannot name it. The tree's own
  runner no longer prints it; a baseline that old does.
- **A baseline compiler that refuses the tree's stdlib proves nothing.**
  verify builds REV's `compiler/src` and `runtime/` but compiles every
  program, the baseline's included, against the TREE's stdlib. When that
  stdlib uses something REV's compiler refuses - a language item it does
  not name (E0152) - every baseline build fails and the object comparison
  has nothing to compare. Verify instead against a synthetic baseline: REV
  with only the compiler files the refusal needs taken from the commit that
  added them, kept to what the stdlib must have (a name table, not
  behaviour), since what a borrowed file changes is invisible to the
  comparison:

  ```bash
  export GIT_INDEX_FILE=<scratch>/index
  git read-tree REV
  git update-index --cacheinfo 100644,$(git rev-parse FIX:<path>),<path>
  tree=$(git write-tree); unset GIT_INDEX_FILE
  git update-ref refs/scratch/verify-base $(git commit-tree $tree -p REV -m "REV with FIX's <path>")
  make verify ARGS="--baseline refs/scratch/verify-base --require-identical"
  git update-ref -d refs/scratch/verify-base
  ```

  The baseline's cache key is its trees, so a synthetic commit rebuilt
  later from the same files reuses the compiler already built.
- **A pin stricter than the baseline's source builds no baseline.** verify
  builds REV's `compiler/src` with the pin, so after a repin whose pin
  refuses a line REV wrote, the run fails at the baseline build.  Verify
  against REV plus only the smallest edits the new pin requires, each kept
  to the refused line: docs/testing.md ("Declaring what a change moves")
  has the recipe.
- **A stdlib-only change moves nothing verify compares by default** - both
  sides build against the tree's stdlib.  `make verify ARGS="--baseline REV
  --baseline-stdlib --require-identical"` builds the baseline compiler AND
  its programs against REV's own stdlib (a home of its own in
  `.verify/baseline/`, the stdlib copied into it), so each object the change
  moves shows, in the archives and in the programs, and is declared as any
  other (`moved-archive:<module>`, `moved:<project>`,
  `moved-instances:<module>`).  This replaces building the stdlib before
  and after at one path and hashing the objects by hand.  The moves are
  declared for that run: the default run cannot show them, and while the
  tree's stdlib differs from REV's it leaves the declared moves out
  unjudged, so one stdlib change passes both runs with
  `--require-identical`.  The cost: a tree test that uses stdlib API REV
  lacks fails the baseline (a unit test stops the whole unit build), and the
  run fails saying so - run the default mode, or the option against a REV
  that has the API (the commit that added it).  A project that the stdlib
  change alone makes pass is declared `stdlib:<project>` in
  tests/started-passing: only this run judges it, requiring the baseline to
  fail it.  A record made against REV's stdlib is keyed by that
  stdlib's origin and text and is never read by a default run, nor the
  reverse.

Read the log's **own summary line**, not a chained exit code — `make test;
echo $?; tail log` reports `tail`'s status.

Never edit sources while `make test` or `selfhost-check` is running; both
rebuild from `$(CRYO_SOURCES)`, and a mid-run edit reads as a broken fixed
point. Docs and `scripts/` are safe.

### Long jobs: background them, then poll INSIDE the same tool call

An agent does not wake when a backgrounded job finishes. A job launched
with the turn ended is a job whose result nobody reads; this has cost
seven sessions. The shape that works:

```bash
mkdir -p .verify; rm -f .verify/run.out
(make verify ARGS="--baseline HEAD" > .verify/run.out 2>&1; echo "JOB_EXIT $?" >> .verify/run.out) &
for i in $(seq 1 19); do
  grep -q JOB_EXIT .verify/run.out && break
  sleep 30
done; grep -a "^verify\|^  [a-z]\|JOB_EXIT" .verify/run.out
```

- Launch detached, then **poll in a bounded loop in the same call** (under
  the tool's ten-minute limit); chain another bounded loop if it is not
  done. Never end the turn waiting.
- The done marker is written by the wrapper **whatever the job's exit**, so
  a job that dies in its first ten seconds ends the loop at once instead of
  after ten minutes of waiting on a corpse. Delete the log before
  relaunching: a stale marker in a reused log ends the loop immediately.
- Read the job's OWN summary line at the end, not the loop's exit code.
- A bare `python -` (or `python - <<EOF`) with nothing on stdin hangs the
  call until the timeout backgrounds it. Every script goes in a file.

## Specs — normative, and they win

| document | governs |
|---|---|
| `docs/cryo.md` | the language |
| `compiler/docs/resolution-rules.md` | the five rules resolution is done by, and the doors - the only functions a spelling may be looked up through; its appendix holds the rulings |
| `compiler/docs/roadmap.md` | the work planned for after the merge, and the open questions |
| `compiler/docs/cryo-mangling-spec.md` | symbol mangling |
| `compiler/docs/abi.md` | calling convention, layout |
| `docs/grammar.md` | syntax |
| `docs/testing.md` | how to add tests |

Where the code disagrees with a spec, **the code is the defect**. Where a spec
has an open-questions section, an unanswered question is not yours to decide —
ask.

---

# How to work here

## Green is not the goal

**A red build with a correct diagnosis is a better outcome than a green build
with a workaround.** If you cannot fix something properly, leave it failing,
write down what you know, and stop. That is a successful session.

You are not scored on whether the suite passes. You are scored on whether what
you wrote down is true.

## When the build breaks or tests fail

Follow this in order. Do not skip to step 5.

1. **STOP.** Do not modify a test, assertion, golden file, or tripwire to get
   back to green. Weakening an assertion is a **finding**, not a fix. If an
   assertion looks wrong, say so and leave it.

2. **Check your instruments before your code.** A missing or half-built
   artifact reads exactly like a regression:
   - A runtime archive left half-built by a killed build? It opens only once
     its manifest is there, so a directory under `runtime/.bin/<triple>/`
     without `runtime.manifest` is rebuilt, not linked; deleting
     `runtime/.bin` is always safe.
   - Anything rebuilding in another process right now? Wait for it.
   - Did you edit a source file while a long build was running? That reads as
     a broken fixed point. Re-run before believing it.

3. **Record the failure verbatim** — the log's own summary line, not the exit
   code of a chained command.

4. **Does it reproduce with your change reverted?** Stash and re-run. If it
   fails both ways it is pre-existing: say so, and continue with your task.

5. **Form ONE hypothesis and instrument it before acting.** A code comment is
   a hypothesis, not evidence. A counter that says "how much" cannot tell you
   "which one" — if you need to know which, emit a line at the event.

6. **After three failed hypotheses: stop.** Leave it red. Write down what you
   ruled out, how you ruled it out, and what you would try next.

## Before you change anything: predict the measurement

Write down, before editing:

- which corpus entry or test fails now and must pass after,
- which counter or number should move, in which direction, and roughly how much,
- what result would mean you were wrong.

Then check it afterwards. A change that produces the right outcome for the
wrong reason is indistinguishable from a correct one unless you said in advance
what the right reason looks like. If a number moves and you did not predict it,
that is a finding to explain, not a bonus.

## A gate is not fixed until a mutation that used to pass now fails

Touching a gate - adding one, widening one, tightening an assertion - is not
done when the gate passes. **Break something the old gate accepted, and show
the new one refusing it.** Then restore.

State it as a pair, because only the pair is evidence:

- the OLD gate over the broken tree, reporting OK,
- the NEW gate over the same broken tree, reporting the failure.

Without the first half you have shown that a gate fails on a broken tree,
which was never in doubt. Without the second you have shown nothing at all.
Both halves go in the session's report and handoff, named concretely: *"the
old gate printed `OK (N tests)` over a tree with a project's marker deleted"*
is checkable; *"now catches missing markers"* is a claim. They do not go in
the commit message, which says what the gate now refuses and why.

This is the same discipline as predicting the measurement, applied to the
instrument rather than to the code, and it is the only way to tell a gate that
covers more from a gate that merely runs more. Every hole in this suite that
was ever found was found by tripping over it - which is what a gate reporting
green over real breakage looks like from the outside.

**Run a control on the instrument too.** Before believing a count, put a case
you KNOW should appear through the same grep, regex or parser. Before believing
a checker you wrote, run it over the population that is already known to pass -
if it disagrees there, it is the instrument that is wrong. `grep -P` errors in
Git Bash and reports nothing, which reads exactly like a clean sweep.

**A guard that runs on every commit needs a test that proves it can refuse.**
Not a mutation done once by hand - a committed test, because the failure mode
is silence. A hook is installed, looks installed, and stops guarding: the
commit-msg guard was inert on every commit here because its shim picked its
interpreter with `command -v python3`, which on Windows resolves to an App
Execution Alias that prints "Python was not found" and exits 49. Before that,
one of its three rules had never fired at all, because a revspec was built as
`::path` and the staged side always read as empty. Both looked correct in the
source; the self-test found both. Choose an interpreter by RUNNING it, and
drive every rule through a throwaway repository in both directions - the case
it must refuse and the case it must let through.

## A brief does not override this file

Where a task brief and a standing rule here disagree, **the standing rule wins**,
and the conflict gets raised rather than resolved silently in the brief's favour.
A brief is written by someone who may not have this file in front of them; these
rules were written by someone who did, and who had already paid for them.

This has gone wrong twice: an exception to the commit-granularity rule, and a
side branch created because red work seemed to need somewhere to go. Both were
instructed, both contradicted something written here, and neither was flagged.
The cost is not the mistake, it is that the rule looked negotiable afterwards.

Raising it is cheap - one sentence naming the rule and the conflict - and the
answer may well be "do it anyway", which is a decision rather than a drift.

## Ask instead of assuming

**Ask in plain text, in the report or in `HANDOFF.md`.** An in-session question
dialog does not reach Jake - he works from the orchestrator's summaries, usually
on a phone and away from the Code tab - so a question raised there is the same
as a question not asked, except that it may hand you an answer you then
attribute to him. That has happened: a gate re-pin was asked for through the
dialog, answered, recorded as his ruling in the ledger and the commit message,
and committed on, before he had seen the question.

Do not guess on any of these:

- A design question a spec leaves open. If its open-questions section does not
  answer it, it is not yours to decide.
- A new error code, diagnostic wording, or public API name.
- Deleting or relaxing an existing test, gate, golden, or lint.
- Anything that changes what an existing program compiles to, when that was not
  the stated task.
- Whether a defect you found is in scope for this session.

Being blocked on a question is cheap. Building on a wrong assumption is not.

## House rules

**Fix the root, don't route around it.** Rewriting compiler source is preferred
over making the compiler work around itself, even when the proper fix is
harder. A change that makes a defect unobservable while leaving its cause in
place is a failure, not a fix.

**One question, one answering path.** If a lookup fails, do not try a second
strategy. `if (a) { … } else { try_another_way() }` for the *same* question is
how this codebase grew a nine-step resolution cascade. Fallback chains are the
single most common defect class here.

**No special-casing by name.** A branch that mentions a specific module, type,
or symbol is a workaround until proven otherwise.

**No `xfail` / expect-fail / skip.** It was removed once and its re-addition
refused: a failing test beats a patchy green wearing a mask.

**Never edit a golden to match new output** without stating why the output
changed. A golden updated silently converts a behavior change into a
non-event.

**A comment is a hypothesis, not evidence.** Several comments in this tree say
a path is unreachable while it answers thousands of times. Instrument before
believing one, and before reverting on one.

**Comments describe the logic, not the project narrative.** Keep the
*invariant* and the *failure mode*; drop the label and the story. Specifically,
do not write:

- **Plan or spec coordinates** — `per spec §4.4`, `D1 §2.4`, `Batch A`,
  `phase 3`. Plans are deleted once the feature ships, and even a living spec
  renumbers its sections, so the pointer rots while looking authoritative.
  Name the rule instead of its coordinate: *"an inner tier shadows the outer
  one"* survives; *"§4 rule 1"* does not.
- **Dated stamps** — `audited 2026-…`, `LANDED 2026-…`, `fixed 2026-…`. Git
  knows when. A date in a comment only tells a future reader how long it has
  been since anyone checked.
- **Migration framing** — "this used to be X", "before the refactor", "the old
  behaviour was". The reader needs what the code does now and what breaks if
  it changes; the previous design is in the history.
- **A measurement as the justification** — `5 of 17 on examples/09-json-config`.
  The number is stale next week. State the mechanism it demonstrated: *"a trait
  default's body lives in the trait's file while the owner is the implementing
  type."*

Write the reason it cannot be otherwise, not the reason someone changed it. If
a decision genuinely needs its evidence recorded, that belongs in the spec or
the commit message, not at the call site.

**Describe Cryo on its own terms.** Never reference Rust, or any other
language, in code comments, commit messages, docs, error messages or test
names - no "as in Rust", "rustc-style", "like C++'s", "Cargo-style". State what
Cryo does and why, so the point stands without the reader knowing another
language, and so the text does not go wrong when Cryo's rule and the other
language's diverge. Naming C where it is the actual interface - the C ABI, an
`extern "C"` declaration, a C header, libc - is a fact about the boundary, not
a comparison, and stays. The same holds for any other language's construct
named where it actually crosses a language boundary - "a C++ throw" for a
foreign exception unwinding into Cryo code - since that names what arrives,
not what Cryo resembles.

**Commit a generator with what it generated.** Work that exists only as a diff,
produced by tooling that exists only in a scratch directory, is not reproducible
however mechanical it looks - and "it was script-generated" is exactly the
reasoning that makes deleting it feel safe. A 6,587-edit migration once had its
generator and its whole input population living in a session temp dir while the
edits lived on one branch; the branch diff was the only copy of either. If a
change was produced by a script, the script lands in the same commit.
A one-off codemod is then deleted in the very next commit: the commit that
ran it holds it, and that is where anyone reproducing the change looks. Only a
generator that is re-run (an index, a golden) stays in the tree.

**Measure before you conclude.** `nm`/`strace`/a counter beats an
intent-audit. Assumptions in this project have an unusually high rate of
turning out backwards — usually attributing a defect to the subsystem already
in view rather than the one actually responsible.

**A zero needs a control.** Before reading anything into a count of 0, ask what
would have to be true for it to be zero for an uninteresting reason. Several
honest zeros here were measured over the wrong population entirely.

---

## Retention: nothing temporary outlives its work

Scratch once reached 150 GB inside and beside this repo, most of it nobody
could name. These rules keep that from coming back.

- **Everything temporary has a deletion point, stated when it is made.**
  Debug scripts, probes, scratch builds, logs, instrumented compilers and
  codemods all count. Write the deletion point down with the thing ("delete
  when unit 2 lands"), not afterwards.
- **Scratch lives outside the repo, or in `.scratch/`** - the one ignored
  in-tree scratch location. Never anywhere else in the tree: not beside a
  test project, not in `examples/`, not in `stdlib/`.
- **Scratch is deleted when the work ends.** At the end of a session, delete
  your scratch. Copy anything worth keeping (a repro, a measurement) into a
  bug file, a test, or a commit message first.
- **A one-off codemod is deleted in the very next commit.** The commit that
  ran it carries it (see "Commit a generator with what it generated").
- **No dead code or dead scripts.** A function, target, script or file
  nothing calls is deleted in the change that orphans it, not left for
  later.
- **Build outputs are regenerable or they are removed.** Every directory a
  target writes is gitignored and removed by `make clean`. A target that
  writes somewhere new adds that path to both, in the same commit.

### The bug log: `.bug-report/`

Known open bugs live in `.bug-report/` at the repo root - gitignored, local
to the checkout, one markdown file per bug, named `NNNN-short-name.md`
(`0001-generic-class-allocate-link-error.md`) and numbered in order. Each
file has a title, a plain description, a minimal repro where one exists, what
is known about the cause, a severity (silent miscompile / crash / wrong
error / missing check / cosmetic / infrastructure) and where it came from.

- A bug found and not fixed gets a file, with its repro in the file - not
  only in a scratch directory that is about to be deleted.
- **A bug's file is deleted when its fix lands.**
- Features and plans go in `compiler/docs/roadmap.md`, not here.

---

## Conventions

- Bare integer literals: `1`, not `1u32` — including in synthesized code.
- A struct's or union's own methods, static and instance, go inline in its
  body: `type struct Foo { bar: int; static new() -> Foo { … } }`, not a
  separate `implement struct Foo { … }`.  `implement` blocks are for
  implementing a trait, for an enum's methods (an enum body holds only
  variants), and where the language requires one.  A type whose methods are
  split across files (`Parser`) uses `implement struct` blocks in the other
  files; the ones in its own file are inline.  A bound only some methods
  need is a `where` on those methods, which works inline on a generic struct.
- Names are written out in full, not abbreviated: `ExpressionNode`, not
  `Expr`; `declaration`, not `decl`, in new names.  It is the same reason the
  keyword is `implement` and not a shortening of it.
- No parallel/mirrored module structures; extend the module that exists.
- Commit messages are plain, with no trailers. That includes `Co-Authored-By:`,
  which some agent harnesses append automatically - turn it off at the source
  rather than editing it out per commit: `includeCoAuthoredBy: false` in
  `.claude/settings.json`. **`.claude/` is gitignored**, so that file is
  per-checkout and a fresh clone does NOT inherit it - set it again there. This
  line is the part that travels.
- A commit message says what changed and why, in plain terms. It does not
  cite internal bookkeeping: no ruling numbers ("Rulings 149-158"), old
  ledger entries ("8.540"), session numbers, `HANDOFF.md` sections, audit files or
  store/slice labels. Those are dead references within months; state the
  behaviour or rule itself instead. Nor does it carry proof: no measured
  figures, no gate before/after checks - those belong in the report.
- Cryo has no `else if` in an if-**expression**; statements are fine.
- Basic `grep` has no `\t` — use `grep -P` for tab-separated audit streams.

## Commits

**A change's docs commit with its code.** A ruling recorded in
`compiler/docs/resolution-rules.md`, a rule written into `docs/cryo.md`, an item moved
in `compiler/docs/roadmap.md` - each lands in the commit that builds it. A doc change
that lands apart from its code turns a behaviour change into two half-records:
the commit says what moved without saying why, and the doc claims a behaviour
with no diff to check it against.

- **Bundle to complete-work boundaries.** Prefer fewer, larger commits. A
  commit is one finished thing - the code, its tests, its goldens and its
  docs - not one file's worth of edits.
- **The same goes for goldens.** A re-pinned `test-roster.txt` rides with
  the change that moved the number, and the message says why it moved.
- Write the docs **before** the last gate pass, so they are staged with the
  code rather than appended after it. If a doc change belongs to a change
  already committed, fold it into the next commit touching the same area.

## Environment landmines

- **Every program links the runtime from
  `runtime/.bin/<triple>/<configuration>/<key>/libcryort.a`**, built on first
  use by the compiler that links it, like the stdlib archive: one project,
  three configurations (freestanding, hosted-abort, hosted-unwind), the key
  the compiler's bytes, the runtime sources, the target and the configuration.
  So the TREE compiler builds the tree runtime, and a codegen change can move
  runtime members in verify (declare them `moved-runtime:<configuration>/<member>`).
  A runtime program's build reports no runtime warning; `cryo build runtime
  --panic=unwind` (or `--panic=abort`, `--no-runtime`) does.
- **`make selfhost-check`'s Linux arm runs inside WSL** from a copy of
  the sources it reads, in `~/.cache/cryo-selfhost/<checkout>/` on WSL's own
  filesystem, refused unless the copy's digest matches the working tree's; the
  arm's stage logs stay there, and its output is in
  `build-logs/selfhost-check/linux-arm.log`.  On a Linux host the check still
  deletes `compiler/build` and `stdlib/.bin`: run `make cryo` after it.
- **Every program links the stdlib from `stdlib/.bin/<triple>/prebuilt/<key>/`**
  - the pin building the compiler too; there is no `make stdlib` - an archive
  the compiler builds on first use by running the stdlib's own build with
  itself; the key is the compiler's bytes, every stdlib source, the target
  and the code-shaping options, so a compiler rebuild or a stdlib edit means
  one ~8 s archive build on the next program build. Where the stdlib lives is
  NOT in the key: programs name stdlib files `stdlib/<path below the root>`
  in panics and debug info, so an archive is the same bytes from any copy of
  the stdlib, and a release ships the default profiles' archives built. Each use rewrites the archive's `last-use`; a build that
  makes a new one removes those beyond the six used most recently, never one
  used within the hour (a concurrent build may be about to link it). The
  archive is built in place under `<key>.lock` and opens only once its
  manifest, renamed into place last, is there. The archive's build is the
  only build that analyses the stdlib's own bodies, and a program's build
  does not show its warnings: a stdlib warning is printed by the stdlib's
  own build (`cryo build stdlib`) and by nothing else, and fails a
  `-Werror` build that makes an archive. `make warnings-check` is the
  clean-build warning gate: it removes `stdlib/.bin/<triple>/prebuilt`
  and builds compiler/ with `-Werror`, which the archive's build inherits
  (an archive already built is linked as it is - `-Werror` is not in its
  key - so a check that does not remove them proves nothing about the
  stdlib), then builds the stdlib on its own with `--panic=abort
  -Werror`, since the compiler's archive unwinds and config gating keeps
  a different set of declarations under each strategy, and then for the
  other OS's triple under both (`--target`, objects only), since gating
  removes that OS's half from every host build. A warning is only what
  the lints report: an unused function is W0002 only when it is
  `private`, so a planted control must be. Its stdlib modules'
  objects hold only the generic instances the archive lacks, and one left
  with nothing writes no object. verify hashes the archives as a third population (`stdlib`); a
  baseline compiler that links none leaves that population empty and its
  stdlib modules' objects count as "replaced by the archive".
- A scratch project outside the repo cannot find the stdlib — set
  `CRYO_STDLIB`. `compiler/build/cryo` cannot find it from another directory;
  `bin/cryo` can.
- `.gitignore` has a repo-wide `*.txt`. A new golden or generated `.txt` needs
  an explicit `!` negation or it is never committed and CI fails on a fresh
  clone.
- Copy the compiler out of the build tree before running it as an instrument,
  or it hits `ETXTBSY` overwriting itself.
- **Build artifacts do not switch branches with you.** `runtime/.bin/<triple>/`
  and `compiler/build/` are gitignored, so they survive a `git checkout` and
  still hold whatever the *other* branch's sources produced; `make cryo`
  rebuilds them by timestamp, which a checkout does not always move. After
  switching branches, `rm -rf compiler/build` and run `make cryo` before
  believing any result. (A stdlib archive is keyed by its sources and the
  compiler's bytes, so a stale one is never linked.) A branch from before the
  pin linked archives still needs its own `make stdlib`.
- Module discovery is **import-driven**: a file nothing imports is never
  compiled, so a test project can silently exercise nothing.
- **The project COUNT is the evidence, not the word PASS.** `cryo test` echoes
  only FAILING projects, so a passing one prints nothing at all — and a project
  that never ran also prints nothing. The two are indistinguishable except by
  `projects: N passed` moving. After adding a project, check N went up.
- **A test project needs a `test.json`** (`{"outcome": "collect"}`) beside its
  `cryoconfig`: every directory under `tests/projects/` is a project, and one
  with no marker fails the run (`no test.json says how the project is
  checked`).
- cryoconfig keys are `project_name` / `entry_point` / `source_dir`.

## Enforcement (maintainer setup — not yet wired)

The rules above are honored by discipline, which is what gets violated under
deadline. To make them
harness-enforced, add to `.claude/settings.json`:

- **`PreToolUse`** on `Edit|Write` → `scripts/guard-edit.py`, exiting non-zero
  to block an edit that introduces `xfail`/`expect_fail`/a skip status under
  `tests/`, modifies a committed golden without an explicit override in the
  environment, or weakens an assertion in a file whose header declares a flip
  protocol.
- **`Stop`** → `make roster-check api-index-check`, so a session
  cannot be declared done while a ratchet is red.

`scripts/guard-edit.py` does not exist yet.
