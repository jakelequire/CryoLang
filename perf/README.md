# perf: Cryo vs C, C++, Rust, Zig, Odin, D, Nim, Go, C#, Java, JavaScript, Lua, Python, Ruby

A benchmark suite for development. **It lives on the branch `perf-2.0` only and must
never reach `main`**: its commits touch nothing outside `perf/`, and the folder comes out
before that branch is merged anywhere that leads to `main`.

`.git/info/exclude` still lists `/perf/` in the checkout it was made in, so a new file here
needs `git add -f`. The toolchains (`perf/toolchains/`) and build output (`perf/build/`) are
never committed.

## Run it

```
python perf/bench.py
```

That builds and times every case in every language and configuration, one
at a time, and writes `perf/stats.txt` (two tables: runtime and compile
time). A copy of each report, plus the raw samples as JSON, goes to
`perf/history/` with a timestamp, so runs from different Cryo versions can
be compared later.

A full run takes a while, mostly the interpreter configurations (Cryo
`interpret`, `java -Xint`, `node --jitless`, CPython). Useful options:

| option | effect |
|---|---|
| `--cryo-only` | only Cryo's compiled configurations, compared with the baseline |
| `--baseline PATH` | print the change against an earlier run's results JSON |
| `--quick` | 3 runs and 1 timed build per config |
| `--check` | build and run everything once, check every language prints the same answer; no stats.txt |
| `--skip-slow` | leave out the interpreter configurations |
| `--cases fib,sort` | only these cases |
| `--langs cryo,rust` | only these languages |
| `--configs release,JIT` | only configs whose name contains one of these |
| `--runs N`, `--compile-runs N` | timed samples (default 5 runs, 3 builds) |
| `--cryo PATH` | the Cryo compiler to measure |
| `--output PATH` | write the report somewhere other than perf/stats.txt |

While working on Cryo's speed, `python perf/bench.py --cryo-only` is the run to use. It
builds and times Cryo's compiled configurations alone (a few minutes), prints each median
beside the baseline's (`history/results-20261224-131854.json`, or `--baseline PATH`), and
writes `perf/stats-cryo.txt`, not `stats.txt`. Add `--cases` to narrow it further.

Note that a filtered run still overwrites `perf/stats.txt` unless you pass
`--output`.

## Extra toolchains

`python perf/setup_toolchains.py` downloads Zig, Odin, D (LDC), Nim, .NET, Ruby, Bun,
PyPy and LuaJIT into `perf/toolchains/` (about 2.8 GB), checked against the published
hashes. Nothing is installed system-wide and PATH is not changed; delete the folder to
uninstall. A language whose toolchain is missing is skipped. C and C++ use the installed
gcc and clang.

## Where the compiler's own time goes

`python perf/flame.py capture --before <checkout>` times three builds (the compiler, the
compiler after an edit to one file, a small program) with the compiler of another checkout
and with this one's, taking turns. `python perf/flame.py draw` writes them as flame graphs
to `perf/flame/*.svg`, before above after on one time scale, with every stage's time in a
table, and the numbers to `perf/flame/stages.json`. Both checkouts need `make cryo` first.
The traces stay in `perf/build/flame/`, which is not committed.

## Which Cryo it measures

By default `compiler/build/cryo.exe` (the tree compiler from `make cryo`),
falling back to the pin `bin/cryo.exe`. Run `make cryo` first so the tree
compiler is current. The runner sets `CRYO_STDLIB` to the repo's `stdlib/`
and, on Windows, `CRYO_CC=gcc`, unless they are already set. The header of
stats.txt records the Cryo version, branch and commit.

The first Cryo build after a compiler change builds the stdlib archive
(several seconds); the warm-up build absorbs it, so it never lands in the
compile figures.

## Method

- Runtime is the wall-clock time of the whole process, startup included
  (the `startup` case shows that floor for each config). One warm-up run,
  then the median of 5. A config whose warm-up takes over 10 s gets 3
  timed runs.
- Compile time is the median of 3 builds after one warm-up build. Each
  build compiles a fresh copy of the source with a unique comment appended,
  so no compiler cache (Go's in particular) can skip the work; Go's cached
  standard library still counts as cached, as it would in real use.
- Every program prints a checksum. The report marks any config that
  disagrees with the known answer (`ANSWERS` in bench.py) as WRONG, so a miscompile shows up instead of
  a suspiciously fast time.
- The programs run in `perf/build/work/` (the file I/O case writes there).

## Configurations

| language | configs |
|---|---|
| Cryo | `--dev` (O0 + debug info + overflow checks), `--release` (O2), `--release --opt-level=3`, `cryo interpret` |
| Rust | `rustc -C opt-level=0 -g`, `rustc -C opt-level=3` (plain rustc, no cargo) |
| Go | `go build -gcflags=all=-N -l` (optimizations and inlining off), `go build` |
| Java | `javac`, then `java -Xint` (bytecode interpreter only) and `java` (tiered JIT) |
| JavaScript | `node --jitless` (Ignition interpreter only), `node` (JIT) |
| JavaScript | also `bun` |
| Python | CPython, PyPy |
| C, C++ | gcc `-O0 -g`, gcc `-O3`, clang `-O3` |
| Zig | Debug, ReleaseSafe, ReleaseFast |
| Odin | `-o:none -debug`, `-o:speed` |
| D | `ldc2 -O0 -g`, `ldc2 -O3 -release` |
| Nim | default debug, `-d:release` |
| C# | `dotnet build -c Release`, run by the JIT |
| Lua | LuaJIT, LuaJIT `-joff` (interpreter only) |
| Ruby | CRuby (this Windows build has no JIT) |

`cryo interpret` is a checking interpreter (it tracks every value's place
and reports leaks and bad reads), not a fast one, so expect it to be the
slowest row by far or to time out: it gets 60 s per run (`--interpret-timeout`), and a timeout shows as `> 60 s` in the table. Every other config gets 300 s.

## Cases

Each lives in `cases/<name>/` as one source file per language, written to do the same work with
each language's ordinary standard library.

| case | what it exercises |
|---|---|
| startup | print one line: process start + runtime init |
| fib | naive recursive fib(40): calls and recursion |
| mandelbrot | 1200x1200, 300 iterations: f64 arithmetic in tight loops |
| sieve | sieve of Eratosthenes to 50M: a byte array, indexed loops |
| binary_trees | 100 trees of depth 16 built and walked: small heap allocations |
| strings | append 5M integers to one string, split it and parse them back |
| hashmap | 5M increments over 1M i64 keys, then 1M lookups |
| sort | sort 8M pseudo-random i64 |
| file_io | 3 rounds: write a 2M-line file, read it back, parse every line |

The pseudo-random numbers are Park-Miller (`x * 48271 % 2147483647`), which
never overflows a 64-bit integer or a JavaScript double, so every language
gets the same sequence without wrapping arithmetic.

## Adding a case

1. Make `cases/<name>/` with a source file per language; each prints one line
   that depends on all the work done.
2. Add its answer to `ANSWERS`, the name to `CASE_ORDER` and a line to `CASE_INFO` in `bench.py`.
3. `python perf/bench.py --check --cases <name>` to confirm every language
   agrees.

## Adding a configuration

Add an entry to the language's `configs` list in `make_languages` in
`bench.py`. Mark interpreter-only configs `"slow": True` so `--skip-slow`
leaves them out.
