"""Cryo benchmark suite: build and time every case in every language and configuration.

Usage (from anywhere):
    python perf/bench.py                 # everything, writes perf/stats.txt
    python perf/bench.py --cryo-only     # Cryo's compiled configs, against the baseline
    python perf/bench.py --quick         # fewer runs, for a fast look
    python perf/bench.py --check         # build + run each once, verify outputs, no timing
    python perf/bench.py --cases fib,sort --langs cryo,rust

Everything runs sequentially: one build or one program at a time.
"""

import argparse
import datetime
import json
import os
import platform
import shutil
import signal
import statistics
import subprocess
import sys
import time
from collections import Counter

PERF = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(PERF)
CASES_DIR = os.path.join(PERF, "cases")
BUILD = os.path.join(PERF, "build")
# PERF_WORK gives concurrent --check runs a directory each: the file I/O case writes there.
WORK = os.environ.get("PERF_WORK") or os.path.join(BUILD, "work")
HISTORY = os.path.join(PERF, "history")
# What --cryo-only compares with: the last full run before the performance work.
BASELINE = os.path.join(HISTORY, "results-20261224-131854.json")
EXE = ".exe" if os.name == "nt" else ""

CASE_ORDER = ["startup", "fib", "mandelbrot", "sieve", "binary_trees",
              "strings", "hashmap", "sort", "file_io"]

CASE_INFO = {
    "startup": "print one line: process start + runtime init",
    "fib": "naive recursive fib(40): calls, recursion",
    "mandelbrot": "1200x1200, 300 iterations: f64 arithmetic in tight loops",
    "sieve": "sieve of Eratosthenes to 50M: byte array, bounds-checked indexing",
    "binary_trees": "100 trees of depth 16 built and walked: small heap allocations",
    "strings": "append 5M integers to one string, split and parse back",
    "hashmap": "5M increments over 1M i64 keys, then 1M lookups",
    "sort": "sort 8M pseudo-random i64",
    "file_io": "3 rounds: write a 2M-line file, read it back, parse every line",
}


def find_cryo(explicit):
    if explicit:
        return os.path.abspath(explicit)
    for candidate in (os.path.join(REPO, "compiler", "build", "cryo" + EXE),
                      os.path.join(REPO, "bin", "cryo" + EXE)):
        if os.path.isfile(candidate):
            return candidate
    return None


def cryo_env():
    env = dict(os.environ)
    env.setdefault("CRYO_STDLIB", os.path.join(REPO, "stdlib"))
    if os.name == "nt":
        env.setdefault("CRYO_CC", "gcc")
    return env


# ---------------------------------------------------------------------------
# Languages and configurations
#
# A config is a dict:
#   name      shown in the tables
#   source    file name inside cases/<case>/
#   compile   function(src, outdir) -> argv, or None for no compile step
#   run       function(src, outdir) -> argv
#   artifact  function(outdir) -> path whose size is reported, or None
# ---------------------------------------------------------------------------

TOOLCHAINS = os.path.join(PERF, "toolchains")
TOOL_HOME = os.path.join(TOOLCHAINS, "home")


def extra(*parts):
    """A toolchain setup_toolchains.py installed, or None."""
    path = os.path.join(TOOLCHAINS, *parts)
    return path if os.path.isfile(path) else None


def tool_env(**values):
    return dict(os.environ, **values)


def make_languages(cryo):
    langs = {}

    def cryo_build(flags):
        return lambda src, out: [cryo, "build", src, "-o", os.path.join(out, "main" + EXE)] + flags

    native_run = lambda src, out: [os.path.join(out, "main" + EXE)]
    native_artifact = lambda out: os.path.join(out, "main" + EXE)

    langs["cryo"] = {
        "tool": cryo,
        "env": cryo_env(),
        "configs": [
            {"name": "dev (O0)", "source": "main.cryo", "compile": cryo_build(["--dev"]),
             "run": native_run, "artifact": native_artifact},
            {"name": "release (O2)", "source": "main.cryo", "compile": cryo_build(["--release"]),
             "run": native_run, "artifact": native_artifact},
            {"name": "release O3", "source": "main.cryo",
             "compile": cryo_build(["--release", "--opt-level=3"]),
             "run": native_run, "artifact": native_artifact},
            {"name": "interpret", "source": "main.cryo", "compile": None,
             "run": lambda src, out: [cryo, "interpret", src, "--step-limit=1000000000000"],
             "artifact": None, "slow": True, "timeout_option": "interpret_timeout"},
        ],
    }

    rustc = shutil.which("rustc")
    langs["rust"] = {
        "tool": rustc,
        "configs": [
            {"name": "debug (O0)", "source": "main.rs",
             "compile": lambda src, out: [rustc, "-C", "opt-level=0", "-g", "-o",
                                          os.path.join(out, "main" + EXE), src],
             "run": native_run, "artifact": native_artifact},
            {"name": "release (O3)", "source": "main.rs",
             "compile": lambda src, out: [rustc, "-C", "opt-level=3", "-o",
                                          os.path.join(out, "main" + EXE), src],
             "run": native_run, "artifact": native_artifact},
        ],
    }

    go = shutil.which("go")
    langs["go"] = {
        "tool": go,
        "configs": [
            {"name": "debug (-N -l)", "source": "main.go",
             "compile": lambda src, out: [go, "build", "-gcflags=all=-N -l", "-o",
                                          os.path.join(out, "main" + EXE), src],
             "run": native_run, "artifact": native_artifact},
            {"name": "default", "source": "main.go",
             "compile": lambda src, out: [go, "build", "-o", os.path.join(out, "main" + EXE), src],
             "run": native_run, "artifact": native_artifact},
        ],
    }

    javac = shutil.which("javac")
    java = shutil.which("java")
    javac_compile = lambda src, out: [javac, "-d", out, src]
    class_artifact = lambda out: out
    langs["java"] = {
        "tool": java if javac else None,
        "configs": [
            {"name": "interpreter (-Xint)", "source": "Main.java", "compile": javac_compile,
             "run": lambda src, out: [java, "-Xint", "-cp", out, "Main"],
             "artifact": class_artifact, "slow": True},
            {"name": "JIT (default)", "source": "Main.java", "compile": javac_compile,
             "run": lambda src, out: [java, "-cp", out, "Main"], "artifact": class_artifact},
        ],
    }

    node = shutil.which("node")
    bun = extra("bun", "bun-windows-x64", "bun.exe")
    langs["javascript"] = {
        "tool": node,
        "configs": [
            {"name": "bun (JIT)", "source": "main.js", "compile": None, "tool": bun,
             "run": lambda src, out: [bun, src], "artifact": None},
            {"name": "node --jitless", "source": "main.js", "compile": None,
             "run": lambda src, out: [node, "--jitless", src], "artifact": None, "slow": True},
            {"name": "node (JIT)", "source": "main.js", "compile": None,
             "run": lambda src, out: [node, src], "artifact": None},
        ],
    }

    python = sys.executable
    pypy = extra("pypy", "pypy3.12-v8.1.1-win64", "pypy.exe")
    langs["python"] = {
        "tool": python,
        "configs": [
            {"name": "PyPy (JIT)", "source": "main.py", "compile": None, "tool": pypy,
             "run": lambda src, out: [pypy, src], "artifact": None},
            {"name": "CPython", "source": "main.py", "compile": None,
             "run": lambda src, out: [python, src], "artifact": None, "slow": True},
        ],
    }

    def native(name, source, compile):
        return {"name": name, "source": source, "compile": compile,
                "run": native_run, "artifact": native_artifact}

    # C and C++: the installed gcc and clang.
    gcc, gxx = shutil.which("gcc"), shutil.which("g++")
    clang, clangxx = shutil.which("clang"), shutil.which("clang++")

    def cc(driver, flags):
        return lambda src, out: [driver] + flags + ["-o", os.path.join(out, "main" + EXE), src]

    langs["c"] = {"tool": gcc, "configs": [
        native("gcc debug (O0)", "main.c", cc(gcc, ["-O0", "-g"])),
        native("gcc O3", "main.c", cc(gcc, ["-O3"])),
        dict(native("clang O3", "main.c", cc(clang, ["-O3"])), tool=clang)]}
    langs["cpp"] = {"tool": gxx, "configs": [
        native("gcc debug (O0)", "main.cpp", cc(gxx, ["-std=c++20", "-O0", "-g"])),
        native("gcc O3", "main.cpp", cc(gxx, ["-std=c++20", "-O3"])),
        dict(native("clang O3", "main.cpp", cc(clangxx, ["-std=c++20", "-O3"])), tool=clangxx)]}

    # C#: a project file is written beside each source copy before the timed build. No build
    # server and no reused nodes, so nothing keeps running and every build is a cold one.
    dotnet = extra("dotnet", "dotnet.exe")

    def write_csproj(src, out):
        with open(os.path.join(os.path.dirname(src), "main.csproj"), "w", encoding="utf-8") as handle:
            handle.write('<Project Sdk="Microsoft.NET.Sdk"><PropertyGroup>'
                         "<OutputType>Exe</OutputType><TargetFramework>net10.0</TargetFramework>"
                         "<UseAppHost>false</UseAppHost><InvariantGlobalization>true</InvariantGlobalization>"
                         "</PropertyGroup></Project>")

    langs["csharp"] = {"tool": dotnet, "env": tool_env(
        DOTNET_ROOT=os.path.dirname(dotnet or ""), DOTNET_CLI_TELEMETRY_OPTOUT="1", DOTNET_NOLOGO="1",
        DOTNET_CLI_HOME=TOOL_HOME, NUGET_PACKAGES=os.path.join(TOOL_HOME, "nuget"),
        DOTNET_SKIP_FIRST_TIME_EXPERIENCE="1", DOTNET_GENERATE_ASPNET_CERTIFICATE="false",
        DOTNET_ADD_GLOBAL_TOOLS_TO_PATH="false"),
        "configs": [
        {"name": "release (JIT)", "source": "main.cs", "prepare": write_csproj,
         "compile": lambda src, out: [dotnet, "build", os.path.join(os.path.dirname(src), "main.csproj"),
                                      "-c", "Release", "-o", os.path.join(out, "bin"), "-v", "q",
                                      "-nodeReuse:false", "-p:UseSharedCompilation=false"],
         "run": lambda src, out: [dotnet, os.path.join(out, "bin", "main.dll")],
         "artifact": lambda out: os.path.join(out, "bin", "main.dll")}]}

    zig = extra("zig", "zig-x86_64-windows-0.17.1", "zig.exe")

    def zig_build(mode):
        return lambda src, out: [zig, "build-exe", src, "-O", mode,
                                 "-femit-bin=" + os.path.join(out, "main" + EXE)]

    langs["zig"] = {"tool": zig, "env": tool_env(
        ZIG_GLOBAL_CACHE_DIR=os.path.join(TOOL_HOME, "zig"),
        ZIG_LOCAL_CACHE_DIR=os.path.join(TOOL_HOME, "zig-local")), "configs": [
        native("Debug", "main.zig", zig_build("Debug")),
        native("ReleaseSafe", "main.zig", zig_build("ReleaseSafe")),
        native("ReleaseFast", "main.zig", zig_build("ReleaseFast"))]}

    ldc = extra("ldc", "ldc2-1.43.0-windows-x64", "bin", "ldc2.exe")

    def ldc_build(flags):
        return lambda src, out: [ldc] + flags + ["-od=" + out, "-of=" + os.path.join(out, "main" + EXE), src]

    langs["d"] = {"tool": ldc, "configs": [
        native("debug (O0)", "main.d", ldc_build(["-O0", "-g"])),
        native("release (O3)", "main.d", ldc_build(["-O3", "-release"]))]}

    nim = extra("nim", "nim-2.4.4", "bin", "nim.exe")

    def nim_build(flags):
        return lambda src, out: [nim, "c", "--hints:off", "--nimcache:" + os.path.join(os.path.dirname(src), "nimcache"),
                                 "-o:" + os.path.join(out, "main" + EXE)] + flags + [src]

    langs["nim"] = {"tool": nim, "configs": [
        native("debug", "main.nim", nim_build(["--forceBuild:on"])),
        native("release", "main.nim", nim_build(["--forceBuild:on", "-d:release"]))]}

    odin = extra("odin", "dist", "odin.exe")

    def odin_build(flags):
        return lambda src, out: [odin, "build", src, "-file", "-out:" + os.path.join(out, "main" + EXE)] + flags

    langs["odin"] = {"tool": odin, "configs": [
        native("debug (none)", "main.odin", odin_build(["-o:none", "-debug"])),
        native("release (speed)", "main.odin", odin_build(["-o:speed"]))]}

    ruby = extra("ruby", "rubyinstaller-4.0.10-1-x64", "bin", "ruby.exe")
    langs["ruby"] = {"tool": ruby, "configs": [
        {"name": "CRuby", "source": "main.rb", "compile": None,
         "run": lambda src, out: [ruby, src], "artifact": None, "slow": True}]}

    luajit = extra("luajit", "src", "luajit.exe")
    langs["lua"] = {"tool": luajit, "configs": [
        {"name": "LuaJIT", "source": "main.lua", "compile": None,
         "run": lambda src, out: [luajit, src], "artifact": None},
        {"name": "LuaJIT -joff", "source": "main.lua", "compile": None,
         "run": lambda src, out: [luajit, "-joff", src], "artifact": None, "slow": True}]}

    for lang in langs.values():
        lang["configs"] = [c for c in lang["configs"] if c.get("tool", True)]
    return langs


LANG_ORDER = ["cryo", "c", "cpp", "rust", "zig", "odin", "d", "nim", "go", "csharp", "java",
              "javascript", "lua", "python", "ruby"]


# ---------------------------------------------------------------------------
# Environment description
# ---------------------------------------------------------------------------

def capture(argv, env=None):
    try:
        result = subprocess.run(argv, capture_output=True, text=True, timeout=60, env=env)
        text = (result.stdout + result.stderr).strip()
        return text
    except (OSError, subprocess.TimeoutExpired) as error:
        return f"unavailable ({error})"


def first_line(text):
    return text.splitlines()[0].strip() if text else "?"


def machine_info():
    info = {"os": f"{platform.system()} {platform.release()} ({platform.version()})",
            "cpu": platform.processor() or "?",
            "logical_cpus": str(os.cpu_count())}
    if os.name == "nt":
        cpu = capture(["powershell", "-NoProfile", "-Command",
                       "(Get-CimInstance Win32_Processor | Select-Object -First 1).Name"])
        if cpu and not cpu.startswith("unavailable"):
            info["cpu"] = first_line(cpu)
        memory = capture(["powershell", "-NoProfile", "-Command",
                          "[math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB, 1)"])
        if memory and not memory.startswith("unavailable"):
            info["memory"] = first_line(memory) + " GB"
    else:
        try:
            with open("/proc/cpuinfo") as handle:
                for line in handle:
                    if line.startswith("model name"):
                        info["cpu"] = line.split(":", 1)[1].strip()
                        break
        except OSError:
            pass
    return info


def toolchain_info(langs):
    versions = {}
    cryo = langs["cryo"]["tool"]
    if cryo:
        versions["cryo"] = first_line(capture([cryo, "version"], env=cryo_env())) + f"  [{cryo}]"
        cc = cryo_env().get("CRYO_CC")
        if cc and shutil.which(cc):
            versions["cryo linker (CRYO_CC)"] = first_line(capture([cc, "--version"]))
    head = capture(["git", "-C", REPO, "rev-parse", "--short", "HEAD"])
    branch = capture(["git", "-C", REPO, "rev-parse", "--abbrev-ref", "HEAD"])
    dirty = capture(["git", "-C", REPO, "status", "--porcelain", "--untracked-files=no"])
    versions["cryo repo"] = f"{first_line(branch)} @ {first_line(head)}" + (" (dirty)" if dirty else "")
    if langs["rust"]["tool"]:
        host = [line for line in capture(["rustc", "-vV"]).splitlines() if line.startswith("host:")]
        versions["rust"] = first_line(capture(["rustc", "--version"])) + (f"  [{host[0]}]" if host else "")
    if langs["go"]["tool"]:
        versions["go"] = first_line(capture(["go", "version"]))
    if langs["java"]["tool"]:
        java_lines = capture(["java", "-version"]).splitlines()
        versions["java"] = " / ".join(line.strip() for line in java_lines[:3])
        versions["javac"] = first_line(capture(["javac", "-version"]))
    if langs["javascript"]["tool"]:
        versions["node"] = first_line(capture(["node", "--version"]))
    for name, flags in (("c", ["--version"]), ("zig", ["version"]), ("odin", ["version"]),
                        ("d", ["--version"]), ("nim", ["--version"]), ("csharp", ["--version"]),
                        ("ruby", ["--version"]), ("lua", ["-v"])):
        if langs[name]["tool"]:
            versions[name] = first_line(capture([langs[name]["tool"]] + flags, env=langs[name].get("env")))
    if shutil.which("clang"):
        versions["clang"] = first_line(capture(["clang", "--version"]))
    for name, tool in (("bun", extra("bun", "bun-windows-x64", "bun.exe")),
                       ("pypy", extra("pypy", "pypy3.12-v8.1.1-win64", "pypy.exe"))):
        if tool:
            versions[name] = " / ".join(capture([tool, "--version"]).splitlines())
    versions["python"] = first_line(capture([sys.executable, "--version"])) + f"  [{sys.executable}]"
    return versions


# ---------------------------------------------------------------------------
# Measurement
# ---------------------------------------------------------------------------

class Failure(Exception):
    def __init__(self, message, timeout=None):
        super().__init__(message)
        self.timeout = timeout


def kill_tree(process):
    """End a process and what it started: `cryo` launches `cryoc`, which would otherwise
    keep running, holding the output pipes open, after its launcher is killed."""
    if os.name == "nt":
        subprocess.run(["taskkill", "/T", "/F", "/PID", str(process.pid)], capture_output=True)
    else:
        os.killpg(process.pid, signal.SIGKILL)
    process.kill()


def timed(argv, cwd, env, timeout):
    start = time.perf_counter()
    try:
        process = subprocess.Popen(argv, cwd=cwd, env=env, stdout=subprocess.PIPE,
                                   stderr=subprocess.PIPE, text=True,
                                   start_new_session=os.name != "nt")
    except OSError as error:
        raise Failure(f"could not start: {error}")
    with process:
        try:
            stdout, stderr = process.communicate(timeout=timeout)
        except subprocess.TimeoutExpired:
            kill_tree(process)
            process.communicate()
            raise Failure(f"timeout after {timeout:g}s", timeout=timeout)
        except BaseException:
            kill_tree(process)
            raise
    elapsed = (time.perf_counter() - start) * 1000.0
    if process.returncode != 0:
        detail = (stdout + stderr).strip().splitlines()
        tail = " | ".join(detail[-4:]) if detail else ""
        raise Failure(f"exit {process.returncode}: {tail}")
    return elapsed, stdout.strip()


def with_nonce(source_path, destination, nonce):
    """Copy a source, appending a comment line so no compiler cache can skip the build."""
    with open(source_path, "r", encoding="utf-8", newline="") as handle:
        text = handle.read()
    extension = os.path.splitext(source_path)[1]
    marker = {".py": "#", ".rb": "#", ".nim": "#", ".lua": "--"}.get(extension, "//")
    with open(destination, "w", encoding="utf-8", newline="") as handle:
        handle.write(text.rstrip("\n") + f"\n{marker} bench nonce {nonce}\n")


def size_of(path):
    if path is None or not os.path.exists(path):
        return None
    if os.path.isfile(path):
        return os.path.getsize(path)
    total = 0
    for root, _, files in os.walk(path):
        for name in files:
            if name.endswith((".class", EXE)) or not EXE:
                total += os.path.getsize(os.path.join(root, name))
    return total


def summarize(samples):
    return {"median": statistics.median(samples), "min": min(samples), "max": max(samples),
            "runs": len(samples), "samples": samples}


def log(message):
    print(message, flush=True)


def bench_one(case, lang_name, lang, config, args):
    record = {"case": case, "lang": lang_name, "config": config["name"]}
    source = os.path.join(CASES_DIR, case, config["source"])
    if not os.path.isfile(source):
        record["error"] = f"no {config['source']}"
        return record
    env = lang.get("env")
    slug = config["name"].replace(" ", "_").replace("(", "").replace(")", "").replace("-", "")
    outdir = os.path.join(BUILD, case, f"{lang_name}-{slug}")
    shutil.rmtree(outdir, ignore_errors=True)
    os.makedirs(outdir, exist_ok=True)
    os.makedirs(WORK, exist_ok=True)

    # Compile: one warm-up build, then timed builds of a fresh copy each time.
    run_source = source
    if config["compile"] is not None:
        compile_samples = []
        builds = (0 if args.check else 1) + (1 if args.check else args.compile_runs)
        for index in range(builds):
            src_dir = os.path.join(outdir, f"src{index}")
            os.makedirs(src_dir, exist_ok=True)
            copy = os.path.join(src_dir, config["source"])
            with_nonce(source, copy, f"{time.time_ns()}-{index}")
            if config.get("prepare"):
                config["prepare"](copy, outdir)
            try:
                elapsed, _ = timed(config["compile"](copy, outdir), outdir, env, args.compile_timeout)
            except Failure as error:
                record["error"] = f"compile failed: {error}"
                return record
            if index > 0 or args.check:
                compile_samples.append(elapsed)
            run_source = copy
        record["compile"] = summarize(compile_samples)
        record["size"] = size_of(config["artifact"](outdir)) if config["artifact"] else None
    else:
        # The interpreted configurations run the pristine source; copy it so a stray
        # cache file never lands in cases/.
        copy = os.path.join(outdir, config["source"])
        shutil.copyfile(source, copy)
        run_source = copy

    argv = config["run"](run_source, outdir)
    timeout = args.slow_timeout if config.get("slow") else args.timeout
    if config.get("timeout_option"):
        timeout = getattr(args, config["timeout_option"])
    try:
        first, output = timed(argv, WORK, env, timeout)
    except Failure as error:
        if error.timeout is not None:
            record["timeout"] = error.timeout
        record["error"] = f"run failed: {error}"
        return record
    record["output"] = output
    if args.check:
        record["runtime"] = summarize([first])
        return record
    runs = args.runs
    if first > args.slow_threshold * 1000.0:
        runs = min(runs, args.slow_runs)
    samples = []
    for _ in range(runs):
        try:
            elapsed, again = timed(argv, WORK, env, timeout)
        except Failure as error:
            record["error"] = f"run failed: {error}"
            return record
        if again != output:
            record["error"] = "output changed between runs"
            return record
        samples.append(elapsed)
    record["runtime"] = summarize(samples)
    return record


# ---------------------------------------------------------------------------
# Report
# ---------------------------------------------------------------------------

def fmt_ms(value):
    if value is None:
        return "-"
    if value >= 10000:
        return f"{value / 1000.0:.1f} s"
    if value >= 100:
        return f"{value:.0f}"
    return f"{value:.1f}"


def fmt_size(value):
    if value is None:
        return "-"
    if value >= 1024 * 1024:
        return f"{value / (1024 * 1024):.2f} MB"
    return f"{value / 1024:.1f} KB"


def table(headers, rows, align):
    widths = [len(h) for h in headers]
    for row in rows:
        if row is None:
            continue
        for i, cell in enumerate(row):
            widths[i] = max(widths[i], len(cell))

    def line(cells):
        out = []
        for i, cell in enumerate(cells):
            out.append(cell.rjust(widths[i]) if align[i] == "r" else cell.ljust(widths[i]))
        return "| " + " | ".join(out) + " |"

    rule = "+-" + "-+-".join("-" * w for w in widths) + "-+"
    lines = [rule, line(headers), rule.replace("-", "=")]
    for row in rows:
        lines.append(rule if row is None else line(row))
    lines.append(rule)
    return "\n".join(lines)


# The answer every program must print; a new case without one falls back to the majority.
ANSWERS = {
    "startup": "hello",
    "fib": "102334155",
    "mandelbrot": "364844",
    "sieve": "3001134",
    "binary_trees": "13107100",
    "strings": "38888889 5000000 12499997500000",
    "hashmap": "993454 2501403847989",
    "sort": "527 2147481963 8590601993994",
    "file_io": "6000003000000",
}


def consensus(records):
    expected = {}
    for case in {r["case"] for r in records}:
        if case in ANSWERS:
            expected[case] = ANSWERS[case]
            continue
        outputs = Counter(r["output"] for r in records if r["case"] == case and "output" in r)
        if outputs:
            expected[case] = outputs.most_common(1)[0][0]
    return expected


def render(records, meta, args):
    expected = consensus(records)
    cases = [c for c in CASE_ORDER if any(r["case"] == c for r in records)]
    out = []
    out.append("Cryo benchmark suite")
    out.append("=" * 20)
    out.append("")
    out.append(f"Date:      {meta['date']}")
    for key, value in meta["machine"].items():
        out.append(f"{key + ':':<10} {value}")
    out.append("")
    out.append("Toolchains:")
    for key, value in meta["toolchains"].items():
        out.append(f"  {key + ':':<22} {value}")
    out.append("")
    out.append(f"Method: wall-clock time of each process (startup included), median of {args.runs} timed "
               f"runs after 1 warm-up run (configs slower than {args.slow_threshold:g}s per run take "
               f"{args.slow_runs}). Compile: median of {args.compile_runs} builds after 1 warm-up "
               "build, each of a fresh copy of the source so no build cache can skip it. "
               "Runs are sequential.")
    out.append("'x best' = this median / the fastest median for the case. 'ok' = the program printed "
               "the known answer for the case; 'WRONG' marks a disagreement.")
    out.append("")
    out.append("Cases:")
    for case in cases:
        out.append(f"  {case:<13} {CASE_INFO.get(case, '')}")
    out.append("")

    # Runtime table
    rows = []
    for case in cases:
        group = [r for r in records if r["case"] == case]
        timed_group = [r for r in group if "runtime" in r]
        best = min((r["runtime"]["median"] for r in timed_group), default=None)
        group.sort(key=lambda r: r["runtime"]["median"] if "runtime" in r else float("inf"))
        if rows:
            rows.append(None)
        for r in group:
            if "runtime" in r:
                rt = r["runtime"]
                ok = "ok" if r.get("output") == expected.get(case) else "WRONG"
                rows.append([case, r["lang"], r["config"], fmt_ms(rt["median"]), fmt_ms(rt["min"]),
                             fmt_ms(rt["max"]), str(rt["runs"]),
                             f"{rt['median'] / best:.2f}x" if best else "-", ok])
            elif "timeout" in r:
                rows.append([case, r["lang"], r["config"], f"> {r['timeout']:g} s", "-", "-", "0",
                             "-", "timeout"])
            else:
                rows.append([case, r["lang"], r["config"], "-", "-", "-", "0", "-",
                             "FAILED"])
    out.append("RUNTIME (milliseconds, lower is better)")
    out.append(table(["case", "language", "config", "median", "min", "max", "runs", "x best", "output"],
                     rows, "lllrrrrrl"))
    out.append("")

    # Compile table
    rows = []
    for case in cases:
        group = [r for r in records if r["case"] == case and ("compile" in r or (
            "error" in r and r["error"].startswith("compile")))]
        group.sort(key=lambda r: r["compile"]["median"] if "compile" in r else float("inf"))
        best = min((r["compile"]["median"] for r in group if "compile" in r), default=None)
        if rows and group:
            rows.append(None)
        for r in group:
            if "compile" in r:
                ct = r["compile"]
                rows.append([case, r["lang"], r["config"], fmt_ms(ct["median"]), fmt_ms(ct["min"]),
                             fmt_ms(ct["max"]), str(ct["runs"]),
                             f"{ct['median'] / best:.2f}x" if best else "-", fmt_size(r.get("size"))])
            else:
                rows.append([case, r["lang"], r["config"], "-", "-", "-", "0", "-", "FAILED"])
    out.append("COMPILE TIME (milliseconds, lower is better; interpreted/JIT-only configs have no row)")
    out.append(table(["case", "language", "config", "median", "min", "max", "builds", "x best",
                      "output size"], rows, "lllrrrrrr"))
    out.append("")
    out.append("C#'s compile time is a cold `dotnet build` with no build server, restore included. "
               "C has no hash map in its standard library, so its hashmap case carries a small one. "
               "Java's compile time is javac to .class files and its size is the .class files; "
               "the JIT compiles again at run time, inside the runtime figure.")

    problems = [r for r in records if "error" in r]
    wrong = [r for r in records if "output" in r and r["output"] != expected.get(r["case"])]
    if problems or wrong or meta.get("missing"):
        out.append("")
        out.append("Notes:")
        for name in meta.get("missing", []):
            out.append(f"  - {name}: toolchain not found, skipped")
        for r in problems:
            out.append(f"  - {r['case']} / {r['lang']} / {r['config']}: {r['error']}")
        for r in wrong:
            out.append(f"  - {r['case']} / {r['lang']} / {r['config']}: printed {r['output']!r}, "
                       f"expected {expected.get(r['case'])!r}")
    out.append("")
    out.append("Expected outputs: " + "; ".join(f"{c} = {expected[c]}" for c in cases if c in expected))
    return "\n".join(out) + "\n"


# ---------------------------------------------------------------------------

def against_baseline(records, path):
    """Each median beside the one the run at `path` measured for the same program."""
    with open(path, encoding="utf-8") as handle:
        before = {(r["case"], r["lang"], r["config"]): r for r in json.load(handle)["records"]}
    rows = []
    for record in records:
        old = before.get((record["case"], record["lang"], record["config"]))
        if old is None or "runtime" not in record or "runtime" not in old:
            continue
        cells = [record["case"], record["lang"], record["config"]]
        for field in ("runtime", "compile"):
            if field in record and field in old:
                was, now = old[field]["median"], record[field]["median"]
                cells += [fmt_ms(was), fmt_ms(now), f"{(now / was - 1) * 100:+.0f}%"]
            else:
                cells += ["-", "-", "-"]
        rows.append(cells)
    return (f"AGAINST {os.path.basename(path)} (milliseconds)\n"
            + table(["case", "language", "config", "run before", "now", "change",
                     "compile before", "now", "change"], rows, "lllrrrrrr") + "\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--cases", help="comma-separated case names (default: all)")
    parser.add_argument("--langs", help="comma-separated languages: " + ",".join(LANG_ORDER))
    parser.add_argument("--configs", help="comma-separated substrings; keep configs whose name contains one")
    parser.add_argument("--skip-slow", action="store_true",
                        help="skip the interpreter-only configs (Cryo interpret, java -Xint, node --jitless, CPython)")
    parser.add_argument("--runs", type=int, default=5, help="timed runs per config (default 5)")
    parser.add_argument("--compile-runs", type=int, default=3, help="timed builds per config (default 3)")
    parser.add_argument("--slow-threshold", type=float, default=10.0,
                        help="seconds; a warm-up run slower than this takes --slow-runs runs (default 10)")
    parser.add_argument("--slow-runs", type=int, default=3)
    parser.add_argument("--timeout", type=float, default=300.0, help="seconds per run (default 300)")
    parser.add_argument("--slow-timeout", type=float, default=300.0,
                        help="seconds per run of an interpreter config (default 300)")
    parser.add_argument("--interpret-timeout", type=float, default=60.0,
                        help="seconds per run of `cryo interpret`, a checking interpreter far slower "
                             "than the rest (default 60); a timeout is reported as '> N s'")
    parser.add_argument("--compile-timeout", type=float, default=600.0)
    parser.add_argument("--quick", action="store_true", help="--runs 3 --compile-runs 1")
    parser.add_argument("--check", action="store_true",
                        help="build and run everything once, report outputs; no stats.txt")
    parser.add_argument("--cryo", help="cryo compiler to measure (default: compiler/build/cryo, else bin/cryo)")
    parser.add_argument("--cryo-only", action="store_true",
                        help="only Cryo's compiled configs, compared with --baseline; "
                             "writes stats-cryo.txt and leaves stats.txt alone")
    parser.add_argument("--baseline", help="results JSON of an earlier run to compare with "
                                           "(--cryo-only: the run before the performance work)")
    parser.add_argument("--output", help="the report's path (default: perf/stats.txt)")
    args = parser.parse_args()
    if args.cryo_only:
        if args.langs:
            parser.error("--cryo-only and --langs exclude each other")
        args.langs, args.skip_slow = "cryo", True
        args.baseline = args.baseline or BASELINE
    if args.output is None:
        args.output = os.path.join(PERF, "stats-cryo.txt" if args.cryo_only else "stats.txt")
    if args.quick:
        args.runs, args.compile_runs = 3, 1

    langs = make_languages(find_cryo(args.cryo))
    wanted_langs = args.langs.split(",") if args.langs else LANG_ORDER
    wanted_cases = args.cases.split(",") if args.cases else CASE_ORDER
    for name in wanted_langs:
        if name not in langs:
            parser.error(f"unknown language {name}")
    for name in wanted_cases:
        if name not in CASE_ORDER:
            parser.error(f"unknown case {name}")

    missing = [name for name in wanted_langs if not langs[name]["tool"]]
    for name in missing:
        log(f"!! {name}: toolchain not found, skipping")

    meta = {"date": datetime.datetime.now().astimezone().strftime("%Y-%m-%d %H:%M:%S %Z"),
            "machine": machine_info(), "toolchains": toolchain_info(langs), "missing": missing}
    for key, value in meta["toolchains"].items():
        log(f"   {key}: {value}")

    jobs = []
    for case in wanted_cases:
        for name in wanted_langs:
            if name in missing:
                continue
            for config in langs[name]["configs"]:
                if args.skip_slow and config.get("slow"):
                    continue
                if args.configs and not any(s in config["name"] for s in args.configs.split(",")):
                    continue
                jobs.append((case, name, config))

    records = []
    started = time.perf_counter()
    for index, (case, name, config) in enumerate(jobs, 1):
        log(f"[{index}/{len(jobs)}] {case} / {name} / {config['name']} ...")
        record = bench_one(case, name, langs[name], config, args)
        records.append(record)
        if "error" in record:
            log(f"      FAILED: {record['error']}")
        else:
            parts = []
            if "compile" in record:
                parts.append(f"compile {fmt_ms(record['compile']['median'])} ms")
            parts.append(f"run {fmt_ms(record['runtime']['median'])} ms")
            parts.append(f"-> {record['output']}")
            log("      " + ", ".join(parts))
    log(f"done in {time.perf_counter() - started:.0f}s")

    shutil.rmtree(WORK, ignore_errors=True)
    if args.check:
        expected = consensus(records)
        bad = [r for r in records if "error" in r or r.get("output") != expected.get(r["case"])]
        for r in bad:
            log(f"MISMATCH/FAIL {r['case']} / {r['lang']} / {r['config']}: "
                f"{r.get('error') or r.get('output')}")
        log("check: " + ("OK" if not bad else f"{len(bad)} problem(s)"))
        return 1 if bad else 0

    report = render(records, meta, args)
    if args.baseline:
        compared = against_baseline(records, args.baseline)
        report = compared + "\n" + report
        log(compared)
    with open(args.output, "w", encoding="utf-8", newline="\n") as handle:
        handle.write(report)
    os.makedirs(HISTORY, exist_ok=True)
    stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
    shutil.copyfile(args.output, os.path.join(HISTORY, f"stats-{stamp}.txt"))
    with open(os.path.join(HISTORY, f"results-{stamp}.json"), "w", encoding="utf-8") as handle:
        json.dump({"meta": meta, "records": records}, handle, indent=1)
    log(f"wrote {args.output} (and a copy in {HISTORY})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
