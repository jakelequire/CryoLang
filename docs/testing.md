# Testing in Cryo

Cryo ships a built-in unit-test framework (`std::test`) and a first-class
`cryo test` runner. There are no external harnesses, no shell glue, and no
third-party dependencies - the compiler discovers tests, synthesizes a test
`main`, and the runner executes each test in an isolated child process.

This document is the canonical reference for the test surface. The framework
source lives in `stdlib/test/` (`error`, `descriptor`, `assert`, `runner`).

---

## 1. Quick start

Tests live in files under a project's `tests/` directory (a sibling of `src/`).
Every test file's `namespace` declaration carries `![config(testing)]`, and
every test function carries `![test]`:

```cryo
![config(testing)]
namespace MyApp::Tests::Math;

import std::test::*;

![test]
function add_works() -> Result<(), TestError> {
    expect_equal(2 + 2, 4)?;
    return Result::Ok(());
}
```

Run the suite from the project root:

```
cryo test
```

The compiler suppresses the project's real `main` during a test build and
synthesizes a runner main that drives every discovered `![test]` function
through `std::test::runner::run_all`.

`std::test` is **not** in the prelude - test files import what they need
explicitly (`import std::test::*;`).

---

## 2. Writing tests

### Test functions

A test is a `![test]` function returning `Result<(), TestError>`:

- return `Result::Ok(())` to pass;
- return `Result::Err(e)` (or panic) to fail.

It takes no parameters and no type parameters. The runner could not call a
function of another shape, or could not tell whether it passed, so one is
refused where it is written (`E0151`).

A test may be `async` (with `import std::future;`). The runner waits for it to
finish, on an `Executor` of its own with timers and I/O, and the test passes or
fails by what it returns:

```cryo
![config(testing)]
namespace MyApp::Tests::Waiting;

import std::future;
import std::future::timer::{ Sleep };
import std::test::*;
import std::time::{ Duration };

async function doubled(value: i32) -> i32 {
    await Sleep::new(Duration::from_milliseconds(1));
    return value * 2;
}

![test]
async function doubles_after_a_wait() -> Result<(), TestError> {
    return expect_equal(await doubled(21), 42);
}
```

### Assertions (`std::test::assert`)

| Helper | Checks |
| --- | --- |
| `expect(cond, msg)` | `cond` is true |
| `expect_true(cond, msg)` / `expect_false(cond, msg)` | boolean |
| `expect_equal(a, b)` / `expect_not_equal(a, b)` | equality |
| `expect_close_f64(a, b, eps)` | float within tolerance |
| `check!(condition)` | any condition; a failure shows its code and, for a comparison, both sides |
| `expect_some(&opt, msg)` / `expect_none(&opt, msg)` | `Option` shape |
| `expect_ok(&res, msg)` / `expect_error(&res, msg)` | `Result` shape |
| `bail(msg)` / `bail_other(msg)` | fail immediately |

Each assertion returns a `Result<(), TestError>`; propagate failures with the
`?` operator (`expect_equal(x, y)?;`, `check!(x < y)?;`) or by matching and returning `Err`.

### Annotations

- `![ignore]` - the test is skipped unless `cryo test --ignored` is passed.
- `![should_panic]` - the test passes **only** if its body panics or returns
  `Err`; a clean `Ok` exit is reported as a failure.
- `![test_child]` - not a test: a function a test starts as a child process
  by name (see "Test children" below).

```cryo
![config(testing)]
namespace MyApp::Tests::Panics;

import std::core::intrinsics;
import std::test::*;

![test]
![should_panic]
function rejects_out_of_range() -> Result<(), TestError> {
    intrinsics::panic("expected", intrinsics::location());
    return Result::Ok(());
}
```

### Test children

Some tests need a real child process: one in its own process group that
receives an interrupt, or one whose exit status or output is the thing under
test. Mark a function in the test file `![test_child]` instead of `![test]`.
It has a test's shape, `() -> Result<(), TestError>`, `async` or not, but the runner never
runs it as a test and `--list` does not show it. A test starts it by its
fully-qualified name with `TestChild::command` (`std::test::test_child`),
which returns a `Command` that runs this test binary as that test child
(`--test-runner-role=<name>`); the test configures it and spawns it like any
other command.

The child runs that one function and exits 0 when it returns `Ok`, 1 when it
returns `Err` (the error's message on stderr), and through the panic's own
exit when it panics. The per-test timeout applies to the child as well. A
name no test child has makes the child print an error and exit 2.

```cryo
![config(testing)]
namespace MyApp::Tests::TestChildren;

import std::fmt;
import std::process::command::{ Command, Output };
import std::test::*;

![test_child]
function prints_ready() -> Result<(), TestError> {
    fmt::print("ready");
    return Result::Ok(());
}

![test]
function a_test_child_runs_by_name_and_exits_zero() -> Result<(), TestError> {
    const command: Command = TestChild::command(Str::new("MyApp::Tests::TestChildren::prints_ready"))?;
    const output: Output = command.output()?;
    return expect_equal(output.status().exit_code(), Option::Some(0));
}
```

### Fixtures (`std::test::fixture`)

A **fixture** is a resource a test sets up and tears down - a temp directory, a
seeded RNG, a probe allocator, a socket. The `Fixture` trait standardizes the
setup half; the value's `Drop` impl is the teardown:

```cryo
import std::test::error::{ TestError };

type trait Fixture {
    static setup() -> Result<This, TestError>;
}
```

Cryo runs drop glue on **every** scope exit - the success path and the
early-return paths that `?` and `return Err(...)` take - so a fixture bound as a
local is torn down on success *and* on assertion failure, with no per-test
cleanup code. A panic is covered too under `--panic=unwind`, the hosted
default: it unwinds the test's frames, running each local's `Drop`, before the
test is reported failed. An abort - a panic under `--panic=abort`, a crash, a
test killed for its time limit - is the one path `Drop` cannot cover; there the
OS reclaims everything.

```cryo
![config(testing)]
namespace MyApp::Tests::Files;

import std::fs::file::{ File };
import std::fs::temporary::{ TemporaryDirectory };
import std::test::*;

type struct Workspace {
    directory: TemporaryDirectory;
}

implement trait Fixture for struct Workspace {
    static setup() -> Result<Workspace, TestError> {
        const directory: TemporaryDirectory = TemporaryDirectory::create()?;
        return Result::Ok(Workspace { directory: directory });
    }
}

![test]
function writes_then_reads() -> Result<(), TestError> {
    const workspace: Workspace = Workspace::setup()?;
    // The directory is removed on every path below, the failing `?` included.
    File::write_text(workspace.directory.path().join("note.txt").as_path(), "hi")?;
    const text: String = File::read_text(workspace.directory.path().join("note.txt").as_path())?;
    return expect_equal(text.as_str(), Str::new("hi"));
}
```

`Workspace` needs no `Drop` of its own: dropping it drops its
`TemporaryDirectory`, whose `Drop` removes the directory. This is plain RAII, so
the body calls `expect_*` directly. There is no combinator that hands a fixture
to a closure; the trait names the convention.

> The `Fixture` *trait* (a code-level setup/teardown concept) is unrelated to the
> repo's `tests/fixtures/` directory, which holds static **test-data assets**
> (TLS certs, golden files).

### Parametrized (data-driven) tests (`std::test::table`)

To run one body over a table of cases, loop over a const array and wrap a
per-row failure with `prefix_case(index, e)` so the message names the offending
row (`case [2]: ...`):

```cryo
![config(testing)]
namespace MyApp::Tests::Doubling;

import std::test::*;

type struct Case { input: i32; want: i32; }

![test]
function doubling_table() -> Result<(), TestError> {
    const cases: [Case] = [
        Case { input: 1, want: 2 },
        Case { input: 2, want: 4 },
        Case { input: 3, want: 6 },
    ];
    mut i: i64 = 0;
    while (i < cases.length()) {
        const c: &Case = &cases[i];
        match (expect_equal(c.input * 2, c.want)) {
            Result::Ok(_)  => { }
            Result::Err(e) => { return Result::Err(prefix_case(i as u64, e)); }
        }
        i = i + 1;
    }
    return Result::Ok(());
}
```

Use `prefix_named_case(label, e)` instead when the rows carry their own names
(`case [empty input]: ...`). All cases share one process and one pass/fail line:
the index prefix identifies *which* row failed, but a row that aborts takes the
group down and the group shares one timeout. For cases that must be isolated,
give each its own `![test]` function, or use a separate multi-module project
(section 7).

---

## 3. Isolation model

Each test runs in **its own child process** - `fork` on POSIX, a
`CreateProcessA` re-exec on Windows. A panic, abort, or crash in one test
cannot corrupt or take down any other. The runner catches no panic in its own
process - `catch_unwind` does not compile under `--panic=abort` - so a test is
isolated by its process under either strategy. A panicking test reports
`panicked at ...` and exits 101, which fails it, on Windows as elsewhere; under
`--panic=unwind` its destructors run first.

A per-test wall-clock watchdog (default 60 s) kills a hung test and reports it
as a timeout rather than letting the whole run stall.

---

## 4. Running tests

```
cryo test [PATTERN...] [FLAGS]
```

Each `PATTERN` is a substring filter, and every suite reads the same ones: a
unit test runs when its fully-qualified name contains any of them, a
compile-fail file when its file name does, a project when its directory's
name does. With none, everything runs. `cryo test Parser E0301 json_config`
runs the parser's unit tests, the compile-fail files for E0301 and the
`json_config` project in one run, with one build of the unit suite.
Patterns that select nothing in any suite the run reads fail it, so a
misspelt one is not a green run of nothing: `cryo test Parsr` prints
``error: no unit test, compile-fail file or project matches `Parsr` `` and
exits 1. A unit test's name is its namespace path and function name
(`TextConversions::...`), not its file's name.

| Flag | Effect |
| --- | --- |
| `--suite=unit\|compile-fail\|projects` | Run one suite alone; without it all three run, in that order |
| `--list` | List what the run would take without running it: matching unit tests (`<name>: test`), compile-fail files (`<file>: compile-fail`) and projects (`<directory>: project`), of the suites `--suite` selects |
| `--ignored` | Run only the `![ignore]`-marked tests |
| `--exact` | A unit test's name must be one `PATTERN`, whole, not contain one |
| `-q`, `--quiet` | Terse output |
| `--timeout=N` | Per-test wall-clock limit in seconds (default 60; `0` disables) |
| `--format=plain\|pretty\|compact` | Output layout |
| `--color=auto\|always\|never` | ANSI color control |
| `--jobs=N` | How many tests run at once (`0`, the default, is one per processor) |
| `--nocapture` | Let each test write straight to the terminal instead of capturing its output |
| `--show-output` | Replay the captured output of passing tests too, not only failing ones |

Environment overrides (useful in CI): `CRYO_TEST_TIMEOUT`, `CRYO_TEST_FORMAT`,
`CRYO_TEST_COLOR`, `CRYO_TEST_JOBS`, `CRYO_TEST_NOCAPTURE`.

A built test binary takes the same flags, and `-j N` for `--jobs`. A flag it
does not know is an error: it prints the flag and its usage to stderr and exits
with code 2 before running anything. Given patterns that no test's name
matches, it exits with code 3 (`std::test::runner::NO_TEST_MATCHES_EXIT_CODE`),
which `cryo test` reads as a unit suite that selected nothing rather than one
that failed.

`cryo test` hands every option the compiler declares no flag for to the test
binary as written - `cryo test --no-capture` reaches the runner's
`--no-capture` - so the runner, not the compiler, judges it. Every other
command refuses an option the compiler does not declare.

---

## 5. Project layout

A test project is an ordinary Cryo project whose `cryoconfig` opts into the
test surface. Test files live under `tests/`; `src/main.cryo` is a placeholder
that `cryo test` suppresses.

```
my-project/
+-- cryoconfig
+-- src/
|   +-- main.cryo          # real entry point (suppressed under `cryo test`)
+-- tests/
    +-- math.cryo          # ![config(testing)] + ![test] functions
    +-- negative/          # optional compile-fail tests (see section 6)
    +-- projects/          # optional multi-module test projects (see section 7)
```

An optional `[test]` section in `cryoconfig` sets defaults:

```toml
[test]
format = "pretty"          # plain | pretty | compact
color  = "auto"            # auto | always | never
```

End-user projects with no `[test]` section get the one-line-per-test `plain`
default; override per run with `--format` / `--color` or the `CRYO_TEST_*`
environment variables.

---

## 6. Compile-fail (negative) tests

Negative tests assert that the compiler **rejects** a program with a specific
diagnostic. They are not `![test]` functions - they are standalone files under
`tests/negative/`, each carrying `![config(negative, <CODE>)]` (plus the usual
`![config(testing)]`):

```cryo
![config(testing)]
![config(negative, E0214)]
namespace MyApp::Tests::Negative::E0214;

function cf_takes_int(x: i32) -> void {}
function main() -> int {
    cf_takes_int("bad");        // string where an i32 is expected
    return 0;
}
```

`cryo test` skips this directory when building the shared test binary (the
files are intentionally malformed), then compiles each file on its own via
`cryo check <file>` and asserts the build fails with the declared code.
Results appear in the normal `cryo test` output under `compile-fail result:`.

A case fails the suite - honestly, as a red test - if the file compiles
cleanly or emits a different code.  Each check runs under the same limits
as a project's commands (below): 300 seconds and 2048 MiB.  A check that
reaches one is stopped and fails its file alone.  A check whose output lacks
the code names how it exited, so a crash is told from a check that found
nothing:

```
test (negative) E0452_x.cryo ... FAILED (expected error[E0452]; `cryo check` exited 0)
``` Name each file after the code it asserts
(`E0214_free_function.cryo`) and use collision-proof identifiers (e.g. a `cf_`
prefix) so a snippet can't shadow a stdlib symbol.

A `//~ ERROR[<CODE>] <message>` comment (`//~^` for the line above) pins a
diagnostic to its line, and every diagnostic in the file must be pinned. When
several diagnostics share one cause and one fix - every change a method makes
through its `&this` receiver - the compiler prints them as one report with an
`-->` arrow per place, stacked under the header. Each place is still a
diagnostic of the report's code at its own line, carrying the report's
headline, and each needs its own `//~`. The language server names the report
in each place's related information, `diag-<ten hex digits>`, hashed from its
code, headline, file name and first place, so the places of one report read
as one; the compiler's output prints no name.

A `//~|` line below an annotation goes on with it: `//~| <text>` is a text the
same diagnostic says below its headline, in a label, a note or its help, and
`//~| ERROR[<CODE>] <message>` is one more diagnostic of the same line. An
annotation written any other way fails the file, since it would check nothing.

A warning is pinned with `//~ WARN[<CODE>]` (`WARNING` reads the same). The
declared code must appear at the severity the compiler reports it at, and that
severity is chosen where the code is emitted, not by its letter: E0153 (an
unknown directive) is a warning. So when a `//~` names the declared code, its
severity is the one the declared code must be reported at; a file with no such
annotation is held to the letter, `W....` as `warning[W....]` and every other
code as `error[....]`, and an error reported as a warning fails it.

---

## 7. Multi-module test projects

A single `![test]` file is one compilation unit. When you need to test something
that spans **several cooperating modules** - FFI/C-interop with real link
config, the module system itself (cross-module imports, visibility), or a
realistic end-to-end program - write a **multi-module test project**: a real
Cryo package living under `tests/projects/<name>/`, built through the normal
package pipeline.

```
tests/projects/
+-- my_feature/
    +-- cryoconfig        # the BUILD config (link libs, C sources, deps, ...)
    +-- test.json         # the TEST-HARNESS metadata (how to check the project)
    +-- src/
        +-- main.cryo
        +-- lib.cryo
```

Every directory under `tests/projects/` is a project, and its **`test.json`**
says how it is checked: a directory without one fails the run (`no test.json
says how the project is checked`), so a project that forgot its marker never
passes as a run of nothing. `cryo test` discovers each project and drives this very compiler as a
subprocess to check it against its declared **outcome**. Projects report under a
`projects` section in the normal `cryo test` output, and a project failure fails
the overall run (non-zero exit).

The two config files have distinct jobs - `cryoconfig` is the build (exactly as
for any package: `[link]`, `[dependencies]`, target type), and `test.json` is
*only* test-harness metadata:

| `test.json` field | Meaning |
| --- | --- |
| `"outcome"` | `"collect"` (default) / `"build"` / `"compile_fail"` / `"run"` / `"interpret"` / `"command"` |
| `"command"` | the compiler command a `"command"` project runs, verb first (below) |
| `"ignore"` | `true` skips the project (reported as ignored) |
| `"expect"` | per-outcome assertions (below) |
| `"steps"` | commands of the compiler, and files the runner writes, before the outcome's own command (below) |
| `"time_limit"` | the seconds each command the project runs (a step, the outcome's own command) may take; default 300 |
| `"memory_limit"` | the MiB each of those commands may hold; default 2048, which a project that builds the compiler as a library needs more than |

The runner starts each command itself, with no shell between, and watches
it.  A command past its project's time limit or its memory limit is stopped with every process it started.  The project then fails,
whatever it expects:

```
test (project) p ... FAILED (stopped after 30 s, its time limit)
test (project) q ... FAILED (stopped holding more than 2048 MiB, its memory limit)
```

Without these limits, a build or program that never ends would hold the
whole run open with no verdict, and one whose memory grows without end
would exhaust the machine for every other job.  The memory read is the
command's own, as `Child.memory_bytes` gives it; a program that `cryo run`
starts is held to the time limit only.

A key written with a value of the wrong shape - `stdout_contains` as a list,
`output_contains` as one string, `exit_code` as text, an `outcome` that
names none of the six - makes the `test.json` malformed, and so does any other
case below that says so. A malformed project fails, and its line names the
key and the form it takes:

```
test (project) p ... FAILED (malformed test.json: "output_contains" is a list of strings, as in "output_contains": ["text"])
```

A name that nothing reads does the same, a misspelled assertion above all, and
its line lists the names that stand there:

```
test (project) q ... FAILED (malformed test.json: a step takes no "txt", only write, text, fails)
```

Read as absent, such a key would drop the assertion it spells and pass the
project whatever it does.

`make test-census` runs the suite with `-Werror=W0017`, which `cryo test`
hands to every project's build too: a unit test or a project that discards a
`![must_use]` result fails to build there, and `make examples` holds every
example to the same.  A project that wants to show the warning asserts it
from a compile-fail file instead, which is checked without the flag.

A project's build output is echoed only when the project fails, so the runner
lists each warning its build reported under the project's line, passing or
not, as `    warning <code> <file>:<line>` (a warning with no span has no
place and is not listed).  The projects summary counts them in a `warnings`
row, printed whatever the count.

### Outcomes

- **`collect`** - build the package and run *its own* `![test]` functions
  (its `tests/` dir, discovered exactly as for a top-level project). The project
  passes if all of them pass. This is the common case: a multi-module package
  whose tests exercise cross-module behavior. Its line reports how many tests
  its run reported (`ok (12 tests)`), and `make test-census` refuses a
  passing `collect` project that ran none. The output assertions below
  (`output_contains`, `stderr_contains`, `file`, ...) read that `cryo test`
  run, so a project can assert what reaches its stdout. The run's exit is
  judged as a `build` or `run` project's is: it must be `exit_code` (0 when
  unwritten), or with `fails` any non-zero exit.

  ```json
  { "outcome": "collect" }
  ```

- **`build`** - the package must compile (`cryo build` succeeds); nothing is
  run. Useful when compiling and linking is itself the assertion.

  ```json
  { "outcome": "build" }
  ```

- **`compile_fail`** - the package must **fail** to compile. `cryo build` is run
  and the build must fail emitting `expect.diagnostic`. This is the
  project-granularity lift of the file-level `![config(negative, E0xxx)]`
  mechanism (section 6) - useful for negative tests of imports/visibility/resolution
  that need more than one module.

  ```json
  { "outcome": "compile_fail", "expect": { "diagnostic": "E0200" } }
  ```

- **`run`** - build *and run* the package's binary; assert the process exit code
  (and, optionally, that its combined output contains a substring). The
  realistic-integration case.

  ```json
  { "outcome": "run", "expect": { "exit_code": 0, "stdout_contains": "ready" } }
  ```

- **`interpret`** - run what `arguments` names, a file or `.` for the
  project itself, with `cryo interpret`
  (tools/CryoSmith/INTERPRETER.md); the assertions judge the interpreter's
  exit and its streams, as `run`'s judge the program's.  The interpreter's
  own tests are these: what a program prints when interpreted, and the
  line and exit code of each ending it reports (a violation, a construct
  not covered, a panic).  `arguments` carries the interpreter's options
  too, before the file: `--mir-phase=built` runs the program from its MIR
  as it is first built, and `--mir-phase=optimized` as a build generates
  code from it.

  ```json
  { "outcome": "interpret", "arguments": ["main.cryo"], "expect": { "exit_code": 70 } }
  ```

- **`command`** - run the compiler command `command` names (a list of
  arguments, its verb first, as a step is written) and judge it by `expect`
  as a build is judged: its exit, its streams and the file it writes. It gets
  the suite's `--stdlib` and none of the build's flags. For a test of a
  command other than `build`, `run` and `test`, above all one that must
  refuse: a step must exit 0, so only the judged command can be expected to
  fail. `command` is written exactly when the outcome is `command`; anything
  else makes the file malformed.

  ```json
  {
    "outcome": "command",
    "steps": [["init", "build/twice", "--library", "--name=first"]],
    "command": ["init", "build/twice", "--name=second"],
    "expect": { "fails": true, "stderr_contains": ["already exists"] }
  }
  ```

A project whose report carries a machine-applicable suggestion proves the
fix with `applied`: besides its own outcome, a copy of the project (outside
the tree, without its `build/`) is run with `cryo run --apply-fixes`, which
must make at least one fix, build the fixed source and exit with
`applied.exit_code` (default 0). The project passes only if both hold, so a
fix the compiler calls machine-applicable is shown to compile once made,
with no second copy of the program written by hand:

```json
{
  "outcome": "compile_fail",
  "expect": { "diagnostic": "E0101" },
  "applied": { "exit_code": 0 }
}
```

The roster golden records the `applied` exit code on the project's line
(`applied=0`), so dropping the field from a `test.json` is a roster change.

A project whose sources call macros proves what `cryo expand` prints of them
with `"expanded": true`. Besides its own run, a copy of the project (outside
the tree, without its `build/`) is made in which every file below `src/` and
`tests/` is what `cryo expand` prints of it, and the copy is held to the same
outcome and the same `expect`. A printed file that does not build, or that does
something else, fails the project:

```
test (project) p ... FAILED (with its macro calls filled in: expected exit 0, got 1)
```

A project cannot say so when its macros name what is private to another
module, when a file of it is imported by none, or when it checks the lines its
code is on. The roster golden records it on the project's line (`expanded=1`).

A project that tests what a SECOND build does - an incremental build after
an edit, or after a change of input - says so with `rebuild`. The runner
copies the project (outside the tree, without its `build/`), builds the copy
once (`cryo build`, or the project's own `cryo test` for a collect
fixture), which must exit 0; then overwrites each `replace` entry's `file`
in the copy with the project's own `with` file, and runs the project's
outcome again in the same copy, so the second build finds the first one's
build directory. `rebuild.arguments`, when given, replace the project's
`arguments` for the second run. `expect` judges the second run only. A
`rebuild` that replaces nothing and changes no argument, or a replacement
missing `file` or `with`, makes the `test.json` malformed. A `with` file
outside `src/` is never compiled by the first build, since module discovery
is import-driven:

```json
{
  "outcome": "run",
  "rebuild": {
    "replace": [ { "file": "src/value.cryo", "with": "edits/value.cryo" } ]
  },
  "expect": { "exit_code": 2, "output_contains": ["reusing 1 cached object(s)"] }
}
```

The roster golden records the number of replaced files on the project's
line (`rebuild=1`).

A project can also drive the compiler itself, for a test of what `cryo`
writes rather than what the program does. `environment` sets variables for
that one command (`"NAME=value"` entries; `CRYO_STDLIB` is the standard library
the project is built with, unless one says otherwise), `arguments` adds to its command
line after the outcome's own verb, and the compiler's stdout and stderr are
kept apart, so `expect` can say which stream a line belongs on:

- `stderr_contains` / `stderr_excludes` - substrings of stderr alone
  (`output_contains` / `output_excludes` read both streams together);
- `output_in_order` - substrings of both streams together, each after the
  one before it: the order things are printed in, which a contains list
  cannot say;
- `stdout_matches` - a committed file of the project that the whole of stdout
  must equal, line by line, whichever way the lines end. The first line that is
  not the same is reported. In a `run` project that is what the program writes
  and nothing else: what the build prints goes to stderr;
- `stdout_line_prefixes` / `stderr_line_prefixes` - every non-empty line of
  that stream must start with one of these, so a line nobody expected fails
  the project whatever it says;
- `file`, with `file_contains` / `file_excludes` - a file the command writes,
  relative to the project; it is removed before the command runs and after
  it is read, so what is checked is always this run's;
- `directory`, with `directory_matches` - a directory the command writes,
  and a committed directory of the project it must equal: the same files
  below it, each with the same text. A difference is reported as the first
  file or line that is not the same. The written directory is removed as
  `file` is.

A program whose output is more than a line or two is tested against a file:

```json
{ "outcome": "run", "expect": { "exit_code": 0, "stdout_matches": "expected.txt" } }
```

```
test (project) report ... FAILED (stdout:2 is "total 41", expected "total 42" (expected.txt))
```

A `run` project gives its program arguments after `--`, as the command line
does: `"arguments": ["--", "--verbose", "notes.txt"]`.

The compiler's own forms of a program are tested this way: a project built
with `--emit=hir`, `--emit=declarations`, `--emit=types`, `--emit=thir` or `--emit=mir` is compared with the text it must give.
Such a project names a `--target`, so that its text is the same on every
host, and `cryogate expected-files --cryo <compiler> [--only NAME]` writes
its expected directory again from what the compiler gives now, and the file
`stdout_matches` names of a project that is run; read the difference before
committing it.

```json
{
  "outcome": "build",
  "arguments": ["--emit=thir", "--target=x86_64-unknown-linux-gnu"],
  "expect": {
    "directory": "build/target/debug/x86_64-unknown-linux-gnu/local/ir",
    "directory_matches": "expected"
  }
}
```

`steps` runs other commands of the same compiler first, in order, in the
project's directory: each is a list of arguments, its verb first, and each
gets the suite's `--stdlib`. A step runs only once the one before it
succeeded, and the project's own command only once every step has; a failing step
fails the project and its output is shown. A project with steps starts from
no `build/` folder, so a step that writes there (`cryo init build/lib ...`)
leaves only this run's files for the build and the `file` assertions to
read:

```json
{
  "outcome": "run",
  "steps": [["init", "build/tally", "--library", "--name=tally-lib"]],
  "expect": { "exit_code": 0 }
}
```

`git_fixtures` gives a project git repositories with no network. Each
fixture names a repository, a directory of the project (`from`) and its
commits in order; each commit holds exactly the files of one directory below
`from` (`tree`) and carries a tag, and the commits follow one another on the
branch `main`, the repository's default. The project then runs in a copy of
itself outside the tree: the runner builds each repository there with a
fixed author and date and no user or system git configuration, so a
commit's id is the same on every host and a test may write it in a `rev`,
writes its
`file://` URL wherever a cryoconfig of the copy says `{fixture:<name>}` (a
fixture's own commits included, so one fixture package can depend on
another), and sets `CRYO_HOME` to a cache of the copy's own. A step then
fetches (`["fetch"]`) before the outcome builds. Such a project
`requires: ["git"]`, which holds when `git` is on `PATH` (`"gdb"` is
the same for a project that starts that debugger):

```json
{
  "outcome": "run",
  "requires": ["git"],
  "git_fixtures": [
    { "name": "greeter", "from": "fixtures/greeter",
      "commits": [ { "tree": "v1.0.0", "tag": "v1.0.0" },
                   { "tree": "v1.1.0", "tag": "v1.1.0" } ] }
  ],
  "steps": [["fetch"]],
  "expect": { "exit_code": 0 }
}
```

A step can also be a file the runner writes itself, between two commands:
`{"write": <path>, "text": <text>}`, the path relative to the project
unless absolute, its missing parent directories made first. With
`"fails": true` the write must be refused instead, and the step fails if it
is not. In a project with git fixtures, `{cache:<fixture>@<tag>}` in a
step's arguments or in a write's path stands for the directory the copy's
package cache extracts that commit of that fixture to, so a project can
change the cache between a fetch and a build:

```json
"steps": [
  ["fetch"],
  { "write": "{cache:greeter@v1}/src/lib.cryo", "text": "...", "fails": true },
  { "write": "{cache:greeter@v1}/src/extra.cryo", "text": "namespace Greeting;\n" }
]
```

A `.cryo` file named in `arguments` makes a `build` project a single-file
build of that file (the directory then needs no `cryoconfig`), so the flags
a single-file build takes are tested the same way:
`"arguments": ["main.cryo", "--dev"]`.

```json
{
  "outcome": "build",
  "arguments": ["--log", "driver", "--log-file", "compiler.log"],
  "expect": {
    "stderr_excludes": ["[debug "],
    "file": "compiler.log",
    "file_contains": ["[debug driver] "]
  }
}
```

Each project is built and run as its own process tree, so a crash in one project
can't take down the suite - the same isolation guarantee fork-per-test gives
individual tests (section 3). The `PATTERN` argument to `cryo test` filters projects by
directory name just as it filters tests by name.

> Why JSON rather than the INI `cryoconfig` format? `test.json` is read by the
> standard library's own `std::encoding::json` parser, and keeping test metadata in a
> separate file leaves `cryoconfig` to mean exactly what it means for every
> other package - the build.

---

## 8. The repository's own suite

This repo's end-to-end suite lives in `tests/` and exercises the language, the
compiler, and the standard library. Drive it through the top-level `Makefile`:

```
make test                  # build the stage-2 compiler if needed, then `cryo test`
make test-list             # enumerate discovered tests without running them
make test ARGS="--ignored some_filter"
```

`make examples` is a companion smoke gate that compiles every `examples/*/`
project with the freshly built compiler. Both `make test` and `make examples`
run in CI on every push and pull request to `main`.

### The compiler's layers

`make layers-check` (`cryogate layers`) reads `compiler/src`, `stdlib` and `runtime`,
runs no compiler, and is part of `make check-fast`. The compiler's directories stand
in layers, listed in `tools/CryoGate/src/layers/rules.cryo`: the source text
first, then syntax, names, HIR, the type check, THIR, MIR, the interpreter,
code generation, linking, the driver and the command line. It refuses

- a file that names a directory of a later layer: move what it needs down to
  the first stage that makes it, or hand it in from above;
- a file outside `AST`, `parser`, `bindgen` and `passes` that takes a syntax
  tree node mutably: nothing writes the tree once it is expanded;
- a file of `codegen` that reports an error of the program: a stage before it
  refuses the program, and the emitter reports only the compiler's own faults,
  with `ice_at`;
- a directory no layer holds: add it to the list, in the layer it belongs to;
- a file of `stdlib` that has a part for one system, `![windows]`,
  `![target(unix)]` and the like, outside `platform`, `sys`, `ffi` and
  `core/target.cryo`: put what the systems differ in behind a contract in
  `stdlib/platform`, where each system fulfils it in a file of its own;
- a file of `runtime` that has one outside `runtime/platform`, but for a
  `module` line, which leaves a whole file out for a target with no system.

It reads what a file spells. A call of a function that itself reports an
error, declared in an earlier layer, is not seen.

### Declaring what a change moves

`make verify` runs its gates concurrently; `ARGS="--sequential"` runs them
one after another, for a host whose memory cannot hold them all at once.
The gates and their verdicts are the same either way.

`make verify ARGS="--baseline REV --require-identical"` compares every
compiled object against the compiler built from `REV`, and fails on any
program whose verdict or objects differ unless the change declares it.  A
change declares a program, one line each with its reason, in one of two files
the comparison reads:

- `tests/started-compiling` - a project the baseline refuses with a
  diagnostic and the change builds.
- `tests/started-passing` - a program the baseline's census fails and the
  change corrects: a project by its directory name, a compile-fail file as
  `negative/<file>.cryo`, an example as `examples/<name>`, a unit-test file by
  its path under `tests/tests` (its object must move), or `archive:<path>` for
  a unit-test file the baseline fails through the stdlib archive.
- `stdlib:<project>` in `tests/started-passing` - a project a standard-library
  change alone makes pass.  The default run builds both compilers' programs
  against this tree's stdlib, so both pass it there and its verdict is not
  judged; a run against the baseline's own stdlib (below) requires the
  baseline's census to fail it.  Its objects are left out of the comparison
  in both runs, as a declared project's are.  It cannot be declared in
  `tests/started-compiling`.  The line names no host and is judged on every
  host the run is made on, so a project whose stdlib fix is gated to one OS
  fails that run on the others, where the baseline's stdlib already passed
  it.
  `stdlib:negative/<file>.cryo` says the same of a compile-fail file, such as
  one whose errors name what the change renames in the library.
- `moved:<project>` in `tests/started-passing` - a project both compilers
  build and pass whose objects the change moves on purpose (a codegen
  correction no assertion of the project observes).  The baseline's census
  must pass it, its objects are left out of the comparison, and at least one
  of them must have moved; a declared project whose objects are all
  unchanged fails, and so does any object that moved in a project nothing
  declares.  A project whose `test.json` expects a refusal
  (`"outcome": "compile_fail"`) may instead have objects in the baseline's
  run alone: a refusal moved before code generation writes none of the
  objects the baseline's refusal, made while generating code, left behind.
  A refused project with objects in neither run, or in the tree's alone,
  still fails.  `moved:examples/<name>` says the same of an example both
  compilers build, judged in the examples' comparison.
- `moved-archive:<module>` in `tests/started-passing` - a standard-library
  module, written by its full name (`moved-archive:std::time::clock`), whose
  objects in the stdlib archives the change moves on purpose: a compiler
  change that alters what the library's own source compiles to.  The
  module's object in every archive both runs built is left out of the
  archive comparison, and at least one of them must have moved; a declared
  module whose archive objects are all unchanged fails.  A module that the
  tree no longer has is one the change deletes: its objects must be in the
  baseline's archives and in none of the tree's.  An edit of the library's
  SOURCE moves nothing there in the default run, which builds this tree's
  stdlib with both compilers; a run against the baseline's own stdlib (below)
  shows what it moves.
- `added-archive:<module>` in `tests/started-passing` - a module the change
  adds to the standard library, by its full name
  (`added-archive:std::target`).  Its objects are in the tree's archives
  alone and are left out of the archive comparison, and the unit suite's own
  object of it, the generic instances of it that the unit tests use, is left
  out of the tests' comparison.  The line fails when the
  baseline's archives hold the module too, when none of the tree's does, and
  when it names no module of the standard library; an added module that no
  line declares fails as an object only one run has.  Only a run against the
  baseline's own stdlib (below) judges it: in the default run both sides
  build the module.  A module above others in `lib.cryo` can move objects of
  those below it, which `moved-archive:` declares.
- `moved-instances:<module>` in `tests/started-passing` - a standard-library
  module, by its full name, whose object in the unit suite's own build the
  change moves on purpose.  That object holds the generic instances of the
  module the unit tests use and no archive holds, so a compiler change to how
  generic code compiles moves it whether or not it moves the module's archive
  objects.  The unit suite's object of the module is left out of the tests'
  comparison and must have moved; a declared module the unit suite built no
  object of, or whose object is unchanged, fails.  A project's object of the
  same module is the project's, declared with `moved:<project>`.
- `moved-synthesized:<file>.o` in `tests/started-passing` - an object the
  compiler synthesizes into every test build, written by its file name
  (`moved-synthesized:__cryo_test_main.o`), that the change moves in all of
  them: a change to the test `main` `cryo test` generates moves the unit
  suite's and every project's at once.  Every object of that file name in the
  tests is left out of their comparison, and each must be in both runs and
  must have moved; one that is unchanged, or in one run only, fails.  The
  synthesized objects are judged before a `moved:<project>` line, so such a
  line needs another of its project's objects to have moved.
- `moved-everything:<population>` in `tests/started-passing` - every object
  of one population (`tests`, `examples`, `stdlib` or `runtime`), for a
  change to how all code is generated.  The population's objects are left out
  of the comparison whole, no line about a part of it is judged, and more of
  the objects both runs built must have moved than not.  Such a change proves
  itself by what the programs do: their verdicts are compared as always.
- `moved-runtime:<configuration>/<member>` in `tests/started-passing` - a
  member of the runtime archive of one configuration (`freestanding`,
  `hosted-abort` or `hosted-unwind`), written by the configuration and the
  member's file name (`moved-runtime:hosted-unwind/Unwind.o`), that the change
  moves on purpose: a runtime source edit, or a compiler change that alters
  what the runtime compiles to.  Each compiler builds the runtime it links -
  the baseline's from the baseline's `runtime/`, the tree's from the tree's -
  so a runtime edit moves its members, and so can a codegen change.  The
  member is left out of the runtime comparison and must have moved, or be in
  the tree's archive alone - a member the change adds; a declared member that
  is unchanged fails, and so does a name that matches no member of the tree's
  archive, and any member that moved in an archive nothing declares.  Members
  are compared by name, not by their place in the archive, so a member added
  ahead of another does not move that one.  Every configuration compiles every module, so a change to
  one declares its member once per configuration whose archive it moved in.
  Against a baseline whose runtime is laid out as one archive per tier, the
  runtime population is reported as not compared: no member pairs with one.
  The baseline's members are recorded as its stdlib archives are, under a
  key of the baseline compiler and the runtime sources, so a baseline whose
  every program is replayed from its record compares the runtime those
  programs linked without building it; a run that builds programs lists
  the runtime again and merges it into the record.
- `removed-runtime:<configuration>/<member>` in `tests/started-passing` - a
  member that the change takes out of one configuration's runtime archive
  (`removed-runtime:freestanding/Dwarf.o`).  It must be in the baseline's
  archive, once, and not in the tree's.

`ARGS="--baseline REV --baseline-stdlib --require-identical"` builds the
baseline compiler and its programs against REV's own stdlib instead, in a
home of its own in `.verify/baseline/`, so each object an edit of the stdlib
moves shows, in the archives and in the programs, and is declared as above.
Such a change declares those moves once, for that run.  The default run
cannot show them, its two sides building one stdlib, so while the tree's
stdlib differs from REV's it leaves the declared unit-test files', modules',
projects' and examples' objects out without requiring them to have moved (`declared moved
... left out, not judged`), and asks no archive object to have moved for an
`archive:` file; a run against REV's own stdlib judges every declaration.  A stdlib change therefore passes both runs with
`--require-identical`, and an undeclared move fails either.  The programs
are this tree's tests, so one using API that REV's stdlib lacks fails the
baseline - a unit test stops the whole unit build - and the run fails naming
the refusal and the census log, and showing the two runs that can judge such
a change: the default one, or `--baseline-stdlib` against a commit whose
stdlib has that API.

verify builds the baseline compiler from REV's `compiler/src`, the C header it
imports (`compiler/llvm_bindings.h`) and REV's `runtime/`, with the pin
in `bin/`.  A pin stricter than REV's source - one that refuses a line REV
wrote, as a pin that checks variant arguments refuses a read-only local
passed where `mut` is wanted - builds no baseline, and the run fails at the
baseline build.  Verify then against a synthetic baseline: REV with only the
edits the new pin requires, each the smallest that makes the refused line
compile (a `mut` added, never a behaviour changed), so the two compilers
still differ by the change alone.  Find the edits by building REV's
compiler with the pin, outside the tree:

```bash
mkdir -p <scratch>/base && git archive REV compiler runtime stdlib | tar -x -C <scratch>/base
cd <scratch>/base/compiler && <tree>/bin/cryo build . --build-dir=<scratch>/base-build
```

Edit only the lines it refuses, in that copy, and build again until it
builds.  Then make the synthetic commit from REV's tree with each edited
file's blob put in place, and verify against it:

```bash
export GIT_INDEX_FILE=<scratch>/index
git read-tree REV
git update-index --cacheinfo 100644,$(git hash-object -w <scratch>/base/<path>),<path>   # each edited file
tree=$(git write-tree); unset GIT_INDEX_FILE
git update-ref refs/scratch/verify-base $(git commit-tree $tree -p REV -m "REV, built by the new pin")
make verify ARGS="--baseline refs/scratch/verify-base --require-identical"
git update-ref -d refs/scratch/verify-base
```

The edits are part of the baseline's compiler, so an edit that changed what
that compiler emits would hide or invent a move: keep each to the line the
pin refuses, and list them in the run's report.  The baseline's cache key is
its trees, so the same edits made again reuse the compiler already built.

A baseline compiler lives in its home with the libraries it loads (on
Windows `LLVM-C.dll` and `libclang.dll`, linked from `bin/`), and everything
it runs is given a PATH holding no directory with either, so it loads its
own and no other build's.  verify starts it once (`cryo version`) before its
programs run; a home missing a library fails the run, naming the library
and showing the command that has the next run build the home again.

A line stays once committed: against a later baseline it is inert.
Rewriting a line into another form with its reason kept declares nothing
again.

A baseline run also fails on a NEW warning.  The warnings the unit suite's
build prints in the census are compared with the baseline's as sets of code,
file and line, so one warning traded for another fails as surely as one
added; a warning the change removes passes.  There is no declaration for a
new warning: a change that introduces one fixes it.  Each project's own build
warnings, which the runner lists under its line (see the projects suite
above), are compared the same way, project by project, and a warning only the
tree's build of a project reports fails the run; a project declared in
`tests/started-compiling` or `tests/started-passing` is left out, since the
change is declared to alter its build.  A baseline whose runner predates that
listing has none to compare against - its projects summary has no `warnings`
row, which is how "none listed" is told from "no warnings" - so its run prints
`project build warnings  not compared` instead.

## 9. The `cryo` tool's answers

`make tool-check` (`cryogate tool`) builds `tools/CryoTool` with the compiler
under test, refuses a tool binary that loads LLVM or libclang, and one that
starts itself where a copy of it stands in the compiler's place, and then runs
the command lines of `tests/fixtures/tool/transcript` through it, each in a
fresh copy of the projects beside the transcript. Every answer - the exit
status and each line printed - must be the one recorded. Paths, version
strings and the module counts of a build's `Building` line are written as
`<work>`, `<stdlib>`, `<version>` and `<n>`, so a record holds on any host.

The answers were first recorded from the 1.0.0 release, in which one binary
ran every command, so the gate proves that splitting the tool from the
compiler changed none of them. A command line is added to the transcript with
its `$` line alone, and `make tool-check ARGS=--record` writes what the tool
answers now; the diff is then the change to review. `--against <cryo>`
answers with another installation's `cryo` instead of the one just built.

### Dependencies and the registry

Two gates run the `cryo` just built as a user would, each with a scratch
package cache and nothing fetched over a network:

- `make deps-flow` (`cryogate deps-flow`) makes a library and a program with
  `cryo init` and takes a dependency from a git repository on this machine
  through fetch, run, test, update and an offline build.
- `make registry-flow` (`cryogate registry-flow`) starts a package registry on
  this machine, publishes packages to it, one of them with a C library, and
  takes a program through `cryo add`, `fetch`, `update`, `remove`, every
  `cryo pkg` command and an offline build. It also publishes an archive whose
  bytes are not the listed ones, and replaces a published one, and both must be
  refused. Then it makes a library, signs in, publishes it with `cryo pkg
  publish`, builds a program with what was uploaded, and checks what `yank`,
  `deprecate` and `owner` asked of the registry.

Each file's header in `tools/CryoGate/src/gates/` lists its steps. Both are
gates of `make verify`.

## 10. The language server's tests

`make lsp-check` (`cryogate lsp`) builds `tools/CryoLSP` with the compiler
under test and then drives the binary it linked through its behavioural
checks, over stdio, the way an editor does. The gate passes only when no check
fails and at least `--min-checks` pass; a run that lost its fixtures is a
refusal. `cryogate lsp-smoke [<server>] [--fixture NAME]` runs the checks
alone against a server already built.

A fixture is a directory under `tools/CryoLSP/tests/fixtures/`: a real
project (a `cryoconfig` and its sources) that compiles, so the expected
answers are what the program actually binds, plus a `checks.json`. Each
fixture runs in its own server process. Build a fixture with the compiler
before relying on it; the gate does not compile it to a binary.

Positions are named by markers, not by line and column:

- `/*@name*/` written immediately before a token names the token's first
  character.
- `/*^name*/` names the position where the comment starts, which is where a
  completion cursor sits (`wb./*^after_dot*/`).

A check refers to a marker as `file@name`. A missing marker fails the run, so
editing a fixture cannot quietly move a check onto another token. A reference may add `+N` columns
(`src/main.cryo@fstr+5`), for a position inside a string, where no comment
can sit.

`checks.json` names the documents opened, in order, and the checks:

```
{
  "open":   ["src/main.cryo", ...],
  "moves_files": false,      the editor cannot rename files; left out, it can
  "commands": false,         the editor has none of the commands that the server's
                             lenses and actions name; left out, it has them
  "checks": [
    {"name": "...", "method": "definition", "at": "src/main.cryo@marker",
     "expect": "src/b.cryo@marker" | null},
    {"name": "...", "method": "hover" | "expandHover", "at": "...",
     "contains": ["..."], "excludes": ["..."]}       or "expect": null
    {"name": "...", "method": "completion", "at": "...",
     "includes": ["..."], "excludes": ["..."]},
    {"name": "...", "method": "diagnostics", "file": "src/main.cryo",
     "expect": [{"code": "W0001", "at": "src/main.cryo@marker",
                 "message": "part of the text",
                 "related": [{"at": "src/b.cryo@marker", "message": "part of the text"}]}]},
    {"name": "...", "method": "references" | "documentHighlight",
     "at": "...", "declaration": true, "expect": ["src/b.cryo@marker", ...]},
    {"name": "...", "method": "typeDefinition" | "implementation", "at": "...",
     "expect": ["src/b.cryo@marker", ...]},
    {"name": "...", "method": "documentSymbol", "file": "src/b.cryo",
     "includes": ["Item", "Item/get"], "excludes": ["..."]},
    {"name": "...", "method": "workspaceSymbol", "query": "...",
     "includes": ["..."], "excludes": ["..."]},
    {"name": "...", "method": "semanticTokens", "file": "src/main.cryo",
     "expect": {"src/main.cryo@marker": "variable.readonly", "...": null}},
    {"name": "...", "method": "inlayHints", "file": "src/main.cryo",
     "expect": {"src/main.cryo@marker+4": ": i32", "...": null},
     "places": {"src/main.cryo@marker+4": {"Cell": "src/b.cryo@Cell", "i32": null}}},
    {"name": "...", "method": "signatureHelp", "at": "...", "contains": [...],
     "excludes": [...], "active": 1, "param": "b: i32", "count": 2}  or "expect": null
    {"name": "...", "method": "prepareRename", "at": "...",
     "expect": "src/main.cryo@marker", "placeholder": "name"},
    {"name": "...", "method": "rename", "at": "...", "new_name": "...",
     "old": "name", "expect": ["src/main.cryo@marker", ...],
     "also": [{"old": "...", "new_name": "...", "expect": [...]}, ...],
     "moves": {"src/old.cryo": "src/new.cryo", ...}, "still_compiles": true,
     "warns": "part of the warning shown with it"},
    {"name": "...", "method": "rename" | "prepareRename", "at": "...",
     "new_name": "...", "refused": "part of the reason"},
    {"name": "...", "method": "codeAction", "at": "...", "code": "W0001",
     "old": "x", "new_text": "_x", "fix_at": "...", "fix_old": ""},
    {"name": "...", "method": "filledCall", "at": "...",
     "content": "the whole text shown" | "message": "part of why there is none",
     "offered": "the title of the action offered there"},
    {"name": "...", "method": "formatting", "file": "src/main.cryo",
     "expect": "the whole laid-out text" | null},
    {"name": "...", "method": "rangeFormatting", "from": "src/b.cryo@marker",
     "to": "src/b.cryo@marker", "expect": "the whole text then" | null},
    {"name": "...", "method": "incomingCalls" | "outgoingCalls", "at": "...",
     "expect": [{"name": "sum", "at": "src/b.cryo@marker",
                 "calls": ["src/main.cryo@marker", ...]}, ...] | null},
    {"name": "...", "method": "codeLens", "file": "src/main.cryo",
     "expect": [{"at": "src/main.cryo@marker", "title": "Run", "command": "cryo.runProgram",
                 "arguments": ["./", "./build/name"]}, ...]},
    {"name": "...", "method": "foldingRange", "file": "src/main.cryo",
     "expect": ["5-10 imports", "13-15", ...]},
    {"name": "...", "method": "selectionRange", "at": "...",
     "expect": ["the smallest text selected", "the next", ...]}
  ]
}
```

- A diagnostic's `message` is optional; `"code": null` is one with no code,
  the server's own notice of a file not analysed.
- A references, highlight, type definition, implementation or rename check compares the set of starts with the
  markers'; every rename edit must replace exactly `old`'s width with
  `new_name`, and a refusal passes only on an error reply holding `refused`.
  `also` names the places that get another text, a `module` line in lower case
  for one, and `moves` every file and folder that gets another name, which must
  come after the edits.
- A rename check with `"still_compiles": true` makes the expected edits in the
  open documents too, and fails where the program then has an error or a
  warning. The documents are put back.
- A symbol check names a nested symbol by its path, `Parent/child`, and a
  document symbol check also fails on a symbol whose `selectionRange` is not
  inside its `range` (an editor refuses the whole answer otherwise).
- A call check names each function at the other end of a call, where its name is
  written, and each call of it; `null` says that the position is of no function.
- A lens check names every lens of the file; what one without `arguments` passes is
  not compared. An argument that begins with `./` is a
  path below the fixture; a program's is written without `.exe`.
- A folding check lists the first and the last line of every fold of the file,
  counted from 1, with its kind where it has one. A selection check lists the text of each range
  around the position, but for the whole document, which must come last.
- A semantic-tokens check names, per position, the token that must start
  there - its type, then modifiers it must carry (it may carry more) - or
  `null` for none; an inlay-hints check names the hint's label there, and in
  `places` where a part of the label leads, or `null` for nowhere.
- A signature check reads the active signature's label, the active
  parameter's index, that parameter's label as its offsets cut it, and
  `count`, how many signatures (every overload) the answer offers.
- A code-action check waits for a diagnostic of `code` underlining `old` at
  `at`, asks for its actions, and passes when one quickfix replaces exactly
  `old`'s width there with `new_text`; a fix that edits elsewhere names that
  place with `fix_at` and the text it replaces there with `fix_old`.
- A formatting check passes on one edit replacing the whole of the file's
  text with `expect`, or with `null` on no edit at all.
- A completion check may carry `"details": {"label": "text"}` (the item's
  detail holds the text) and `"documentation"` likewise, `"imported":
  [{"label", "from", "writes", "at"}]` (the item is offered from that module
  with one change beside the name, that text at that marker),
  `"not_imported": ["label"]` (offered with no such change), `"cut_short":
  true` (the list says that more is to come), `"documented": true` (every keyword offered has a
  documentation, and one is offered) and `"trigger": ":"` (sent as the editor
  sends one the typed character triggered).
- Any check may carry `"edit": {"file", "from", "to"}`: the document is
  changed by replacing the first `from` with `to`, the check runs against the
  changed text and its markers, and the document is changed back. The server
  is told what changed, as an editor tells it, not the whole text; with
  `"save": true` each change is followed by a save.
- A position check may carry `"quiet_stderr": true`: it then also fails when
  the server writes to its error stream while answering.
- A fixture may name vendored libraries, `"vendor": {"Widgets":
  "bindings/Widgets.cryo"}`: each is registered, with that file as its
  bindings, in a registry under a temporary `CRYO_HOME`, and the fixture runs
  from a copy; a check naming the bindings file means the copy an analysis
  writes into the build folder.

The protocol checks - the lifecycle, the error replies, requests behind an
analysis, a file outside any project, a jump into the standard library - are
written in `tools/CryoGate/src/lsp/run/smoke.cryo`, and those of a project
beyond its open files - its other files, files in no build here, a library in
the open folder, its `cryoconfig` - in `project_files.cryo` beside it.

Adding a check: write the marker, add the check, run
`cryogate lsp-smoke <server> --fixture <name>`, and show the check failing on
the server from before the change. Raise `--min-checks`' default in
`tools/CryoGate/src/gates/lsp.cryo` to the new passing count in the same
commit.

`make extension-check` tests the VS Code extension, `tools/CryoAnalyzer`: the
colours its grammars give names (`test/grammar.mjs`), that it offers the
sections and keys of a `cryoconfig` that the compiler reads and no others
(`test/cryoconfig.mjs`), and the extension itself in a VS Code with settings of
its own (`test/editor/suite.cjs`, over the small project beside it), with the
`bin/cryolsp` that `make lsp` built. That VS Code is downloaded, unless
`CRYO_VSCODE` names the program of an installed one. A key added to
`compiler/src/compiler/project/project_config.cryo` is added to
`tools/CryoAnalyzer/language/cryoconfig-keys.json` in the same commit.

The fixtures are small. `make lsp-repository-check` (`cryogate
lsp-repository`) opens the files of this repository instead, about 1450 of
them, in one server, and compares what it finds with
`tests/lsp-repository.txt`, which has the facts of each system on lines that
begin with its name:

- each file that is not answered as part of a program: `excluded` from every
  build on that system, read `alone` because nothing that is built imports it,
  `failed` or `silent`. A file that is missing from the record, or that is
  recorded and is answered now, fails the run;
- how many of 100 names spread over the files a hover answers, which may fall
  by 2;
- the seconds the run took and the most memory the server held, which may grow
  by half.

It also types a mistake into a file of the standard library while a file of
the compiler is open, which has to be shown there, and saves one file 200
times, which has to leave the server no more than a third larger than 10
saves do. Run it on an idle host after a change to the server or to what an
analysis costs; no other gate runs it. When a difference is right - a new file
for another system, say - write the record again with `ARGS=--record`, and say
in the commit why it changed.
