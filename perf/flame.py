#!/usr/bin/env python3
"""Draw where two versions of the Cryo compiler spend a build's time, as SVG flame graphs.

  python perf/flame.py capture --before <checkout> [--after <checkout>] [--rounds N]
  python perf/flame.py draw

`capture` times three builds with both compilers, taking turns, and keeps every time
trace (`cryo build --time-trace`) under perf/build/flame/. Each checkout holds a built
compiler (`make cryo`) and is used with its own standard library and runtime. Both
compilers build the SAME source: the compiler of the `--before` checkout, whose
time_trace.cryo is edited and restored for the "one file edited" build.

`draw` writes perf/flame/<build>.svg and perf/flame/stages.json from the kept traces.
"""

import argparse
import datetime
import html
import json
import os
import shutil
import statistics
import subprocess
import sys
import time

PERF = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(PERF)
TRACES = os.path.join(PERF, "build", "flame")
OUTPUT = os.path.join(PERF, "flame")
EXE = ".exe" if os.name == "nt" else ""
SIDES = ["before", "after"]

BUILDS = {
    "compiler": "The compiler building itself: every file, optimized",
    "edit": "The compiler after an edit to one file, optimized",
    "small": "A small program (perf/cases/strings), optimized",
}

# Phase, its color slot, and the compiler's stages in it with the words a reader sees.
PHASES = [
    ("Read source", 1, [
        ("resolve dependencies", "Resolve dependencies"),
        ("discover modules", "Find modules"),
        ("module graph", "Order modules"),
        ("open the stdlib archive", "Open library archive"),
        ("open the runtime archive", "Open runtime archive"),
        ("build fingerprint", "Check if up to date"),
        ("parse", "Parse")]),
    ("Names and HIR", 2, [
        ("resolve names", "Resolve names"),
        ("lower to HIR", "Lower to HIR")]),
    ("Check", 3, [
        ("declare types from HIR", "Declare types"),
        ("register templates from HIR", "Register generics"),
        ("resolve aliases and traits from HIR", "Resolve aliases and traits"),
        ("declare futures from HIR", "Declare futures"),
        ("record implementation heads from HIR", "Record implementations"),
        ("resolve signatures from HIR", "Resolve signatures"),
        ("record types' contents from HIR", "Record type contents"),
        ("check declarations from HIR", "Check declarations"),
        ("apply directives from HIR", "Apply directives"),
        ("check bodies on HIR", "Check bodies")]),
    ("THIR and MIR", 4, [
        ("build THIR from HIR", "Build THIR"),
        ("lay out types from HIR", "Lay out types"),
        ("build MIR from HIR", "Build MIR"),
        ("lint bodies on HIR", "Lint bodies")]),
    ("Generate code", 5, [("generate and emit code", "Generate, optimize, write objects")]),
    ("Link", 6, [("link", "Link")]),
]
STAGE = {name: (label, slot) for _, slot, stages in PHASES for name, label in stages}
# Stages recorded inside another that end or begin it: shown beside it, not under it.
NESTED_OUT = {"lower to HIR": "resolve names", "lint bodies on HIR": "build MIR from HIR"}
WORK = {"IRGeneration": ("Generate IR", "w1"), "verify and key": ("Verify IR", "w1"),
        "optimize": ("Optimize (LLVM)", "w2"), "emit object": ("Write objects (LLVM)", "w3")}
PASSES = {"NameResolution": "Name resolution", "NameDeclaration": "Name declaration",
          "CHeaderImport": "C headers", "ConfigGating": "Config gating",
          "ASTValidation": "Syntax checks", "ImportResolution": "Imports",
          "AutoImport": "Prelude imports", "scan imports": "Scan imports",
          "index namespaces": "Index namespaces"}


# ---------------------------------------------------------------------------
# Capture
# ---------------------------------------------------------------------------

def compiler_of(home):
    return os.path.join(home, "compiler", "build", "cryo" + EXE)


def build(home, side, workload, source_home, trace):
    """One build; answers its wall-clock milliseconds."""
    out = os.path.join(TRACES, "out", f"{workload}-{side}")
    if workload != "edit":
        shutil.rmtree(out, ignore_errors=True)
    os.makedirs(out, exist_ok=True)
    env = dict(os.environ, CRYO_STDLIB=os.path.join(home, "stdlib"),
               CRYO_RUNTIME=os.path.join(home, "runtime"))
    if os.name == "nt":
        env.setdefault("CRYO_CC", "gcc")
    argv = [compiler_of(home), "build"]
    if workload == "small":
        argv += [os.path.join(PERF, "cases", "strings", "main.cryo"), "--release",
                 "-o", os.path.join(out, "small" + EXE)]
        cwd = out
    else:
        argv += [f"--build-dir={out}"] + (["--no-incremental"] if workload == "compiler" else [])
        cwd = os.path.join(source_home, "compiler")
    if trace:
        argv.append(f"--time-trace={trace}")
    start = time.perf_counter()
    done = subprocess.run(argv, cwd=cwd, env=env, capture_output=True, text=True,
                          encoding="utf-8", errors="replace")
    elapsed = (time.perf_counter() - start) * 1000
    if done.returncode != 0:
        sys.exit(f"{side} {workload}: exit {done.returncode}\n{done.stdout[-3000:]}\n{done.stderr[-3000:]}")
    return elapsed


def capture(args):
    homes = {"before": os.path.abspath(args.before), "after": os.path.abspath(args.after)}
    source_home = homes["before"]
    edited = os.path.join(source_home, "compiler", "src", "compiler", "utils", "time_trace.cryo")
    with open(edited, "rb") as handle:
        kept = handle.read()
    shutil.rmtree(TRACES, ignore_errors=True)
    os.makedirs(TRACES)
    meta = {"date": datetime.datetime.now().astimezone().strftime("%Y-%m-%d %H:%M"),
            "cpus": os.cpu_count(), "wall": {}, "versions": {
                side: subprocess.run([compiler_of(homes[side]), "version"], capture_output=True,
                                     text=True).stdout.strip() for side in SIDES}}
    try:
        for workload in args.builds.split(","):
            wall = meta["wall"][workload] = {side: [] for side in SIDES}
            for index in range(-1, args.rounds):   # round -1 warms the caches and is not kept
                if workload == "edit":
                    with open(edited, "wb") as handle:
                        handle.write(b"\n" * (index + 1) + kept)
                for side in (SIDES if index % 2 == 0 else SIDES[::-1]):
                    trace = os.path.join(TRACES, f"{workload}-{side}-{index}.json").replace("\\", "/")
                    elapsed = build(homes[side], side, workload, source_home, trace if index >= 0 else None)
                    print(f"{workload:9} {side:7} round {index:2}: {elapsed:7.0f} ms", flush=True)
                    if index >= 0:
                        wall[side].append(elapsed)
    finally:
        with open(edited, "wb") as handle:
            handle.write(kept)
        shutil.rmtree(os.path.join(TRACES, "out"), ignore_errors=True)
    with open(os.path.join(TRACES, "meta.json"), "w", encoding="utf-8") as handle:
        json.dump(meta, handle, indent=1)


# ---------------------------------------------------------------------------
# Reading a trace
# ---------------------------------------------------------------------------

class Trace:
    """A build's spans, in milliseconds from its start."""

    def __init__(self, path):
        with open(path, encoding="utf-8") as handle:
            events = json.load(handle)["traceEvents"]
        spans = [e for e in events if e.get("ph") == "X"]
        command = next(e for e in spans if e["cat"] == "command")
        origin = command["ts"]
        self.total = command["dur"] / 1000
        self.stages = {}
        self.inner = {}      # stage -> {name: ms} for what the main thread did inside it
        self.workers = {}    # thread -> [(start, end, name)]
        mains = []
        for e in spans:
            at, length = (e["ts"] - origin) / 1000, e["dur"] / 1000
            if e["cat"] == "stage" and e["name"] in STAGE:
                self.stages[e["name"]] = [at, at + length]
            elif e["tid"] > 0:
                self.workers.setdefault(e["tid"], []).append((at, at + length, e["name"]))
            elif e["cat"] != "command":
                mains.append((at, at + length, e["name"]))
        for name, outer in NESTED_OUT.items():   # cut the outer stage where the inner one begins
            if name in self.stages and outer in self.stages:
                inner, whole = self.stages[name], self.stages[outer]
                if whole[0] <= inner[0] < whole[1]:
                    tail = whole[1] - inner[1]
                    whole[1] = inner[0]
                    inner[1] += max(tail, 0)
        for start, end, name in mains:
            middle = (start + end) / 2
            for stage, (low, high) in self.stages.items():
                if low <= middle <= high:
                    inside = self.inner.setdefault(stage, {})
                    inside[name] = inside.get(name, 0) + end - start
                    break

    def length(self, stage):
        low, high = self.stages.get(stage, (0, 0))
        return high - low


# ---------------------------------------------------------------------------
# Drawing
# ---------------------------------------------------------------------------

LIGHT = {"surface": "#ffffff", "ink": "#191919", "soft": "#666666", "line": "#e3e3e3", "root": "#d9d9d9",
         1: "#257de0", 2: "#f47230", 3: "#00b894", 4: "#f2a600", 5: "#ee7fac", 6: "#008a17",
         "w1": "#6a4ce2", "w2": "#ee7fac", "w3": "#a8c4ea"}
DARK = {"surface": "#191919", "ink": "#efefef", "soft": "#9c9c9c", "line": "#383838", "root": "#4a4a4a",
        1: "#338ced", 2: "#e76624", 3: "#00a888", 4: "#d28e05", 5: "#e24d8b", 6: "#0aac23",
        "w1": "#9887ef", "w2": "#e24d8b", "w3": "#5c7da8"}
INSIDE = {1: "#ffffff", 2: "#191919", 3: "#191919", 4: "#191919", 5: "#191919", 6: "#ffffff"}

WIDTH, LEFT, RIGHT = 1400, 24, 24
ROW, GAP = 26, 2


def style():
    def rules(colors):
        out = [f".bg{{fill:{colors['surface']}}} .ink{{fill:{colors['ink']}}} .soft{{fill:{colors['soft']}}}",
               f".root{{fill:{colors['root']}}} .rule{{stroke:{colors['line']}}}"]
        out += [f".c{slot}{{fill:{colors[slot]}}}" for slot in range(1, 7)]
        out += [f".{key}{{fill:{colors[key]}}}" for key in ("w1", "w2", "w3")]
        return "\n".join(out)
    return ("<style>text{font-family:system-ui,'Segoe UI',sans-serif;font-size:13px}"
            ".title{font-size:20px;font-weight:600}.head{font-size:15px;font-weight:600}"
            ".num{text-anchor:end;font-variant-numeric:tabular-nums}.kid{opacity:.62}"
            "rect:hover{opacity:.8}\n" + rules(LIGHT)
            + "\n@media (prefers-color-scheme:dark){" + rules(DARK) + "}</style>")


def ms(value):
    return f"{value / 1000:.2f} s" if value >= 1000 else (f"{value:.0f} ms" if value >= 10 else f"{value:.1f} ms")


class Svg:
    def __init__(self):
        self.parts = []

    def text(self, x, y, words, css="ink", **more):
        extra = "".join(f' {key}="{value}"' for key, value in more.items())
        self.parts.append(f'<text x="{x:.1f}" y="{y:.1f}" class="{css}"{extra}>{html.escape(words)}</text>')

    def bar(self, x, y, width, height, css, tip, label=None, ink=None):
        """A block with a tooltip; its label only when it fits."""
        shown = max(width - (GAP if width > 6 else 0), 0.4)
        self.parts.append(f'<rect x="{x:.2f}" y="{y:.1f}" width="{shown:.2f}" height="{height}" rx="{2 if shown > 8 else 0}" '
                          f'class="{css}"><title>{html.escape(tip)}</title></rect>')
        for words in label or []:
            if len(words) * 7.2 + 12 <= shown:
                color = f'style="fill:{ink}"' if ink else 'class="ink"'
                self.parts.append(f'<text x="{x + 6:.1f}" y="{y + height / 2 + 4.5:.1f}" {color} pointer-events="none">'
                                  f'{html.escape(words)}</text>')
                break

    def line(self, x1, y1, x2, y2):
        self.parts.append(f'<line x1="{x1:.1f}" y1="{y1:.1f}" x2="{x2:.1f}" y2="{y2:.1f}" class="rule"/>')


def panel(svg, top, heading, trace, scale):
    """The flame of one build; answers where it ends."""
    x = lambda at: LEFT + at * scale
    svg.text(LEFT, top, heading, "ink head")
    y = top + 12
    whole = ms(trace.total)
    svg.bar(LEFT, y, trace.total * scale, ROW, "root", f"Whole build: {whole}", [f"Whole build  {whole}"])
    y += ROW + GAP
    for phase, slot, stages in PHASES:
        present = [trace.stages[name] for name, _ in stages if name in trace.stages]
        if not present:
            continue
        low, high = min(s[0] for s in present), max(s[1] for s in present)
        spent = sum(trace.length(name) for name, _ in stages)
        share = f"{spent / trace.total * 100:.0f}%"
        svg.bar(x(low), y, (high - low) * scale, ROW, f"c{slot}", f"{phase}: {ms(spent)}, {share} of the build",
                [f"{phase}  {ms(spent)}", phase, phase.split()[0]], INSIDE[slot])
        for name, label in stages:
            if name not in trace.stages:
                continue
            start, spent_here = trace.stages[name][0], trace.length(name)
            svg.bar(x(start), y + ROW + GAP, spent_here * scale, ROW, f"c{slot}", f"{label}: {ms(spent_here)}",
                    [f"{label}  {ms(spent_here)}", label], INSIDE[slot])
            at = start
            for inner, inner_ms in sorted(trace.inner.get(name, {}).items(), key=lambda item: -item[1]):
                words = WORK[inner][0] if inner in WORK else PASSES.get(inner, inner)
                svg.bar(x(at), y + 2 * (ROW + GAP), inner_ms * scale, ROW, f"c{slot} kid",
                        f"{label}, {words}: {ms(inner_ms)} in all", [f"{words}  {ms(inner_ms)}", words])
                at += inner_ms
    y += 3 * (ROW + GAP)
    if trace.workers:
        low = trace.stages["generate and emit code"][0]
        busy = {}
        for spans in trace.workers.values():
            for start, end, name in spans:
                key = WORK[name][1]
                busy[key] = busy.get(key, 0) + end - start
        lane = 9
        words = f"What each of the {len(trace.workers)} threads was doing"
        roomy = x(low) - LEFT > 320
        if not roomy:
            y += 16
            svg.text(x(low), y - 5, words, "soft")
        for index, thread in enumerate(sorted(trace.workers)):
            lane_y = y + index * (lane + 1)
            merged = []
            for start, end, name in sorted(trace.workers[thread]):
                key = WORK[name][1]
                if merged and merged[-1][2] == key and start - merged[-1][1] < 0.5 / scale:
                    merged[-1][1] = end
                else:
                    merged.append([start, end, key])
            for start, end, key in merged:
                label = {"w1": "Generate and verify IR", "w2": "Optimize (LLVM)", "w3": "Write objects (LLVM)"}[key]
                svg.parts.append(f'<rect x="{x(start):.2f}" y="{lane_y}" width="{max((end - start) * scale, .3):.2f}" '
                                 f'height="{lane}" class="{key}"><title>Thread {index + 1}, {label}: {ms(end - start)}'
                                 f'</title></rect>')
        if roomy:
            svg.text(x(low) - 10, y + 12, words, "soft num")
        y += len(trace.workers) * (lane + 1)
    return y


def legend(svg, y):
    x = LEFT
    entries = [(f"c{slot}", phase) for phase, slot, _ in PHASES]
    entries += [("w1", "thread: generate and verify IR"), ("w2", "thread: optimize"), ("w3", "thread: write objects")]
    for css, words in entries:
        svg.parts.append(f'<rect x="{x}" y="{y - 11}" width="12" height="12" rx="2" class="{css}"/>')
        svg.text(x + 17, y, words, "soft")
        x += 17 + len(words) * 6.9 + 18


def axis(svg, y, longest, scale):
    step = next(s for s in (50, 100, 200, 500, 1000, 2000, 5000) if longest / s <= 14)
    svg.line(LEFT, y, WIDTH - RIGHT, y)
    at = 0
    while at <= longest:
        svg.line(LEFT + at * scale, y, LEFT + at * scale, y + 5)
        anchor = "start" if at == 0 else "middle"
        svg.text(LEFT + at * scale, y + 19, f"{at / 1000:g} s" if step >= 500 else f"{at} ms", "soft", **{"text-anchor": anchor})
        at += step


def change(before, after):
    if before < 1 and after < 1:
        return "-"
    return f"{(after / before - 1) * 100:+.0f}%" if before >= 0.05 else "new"


def draw_one(workload, meta):
    traces, middles, wall = {}, {}, {}
    for side in SIDES:
        rounds = len(meta["wall"][workload][side])
        traces[side] = [Trace(os.path.join(TRACES, f"{workload}-{side}-{i}.json")) for i in range(rounds)]
        ordered = sorted(traces[side], key=lambda t: t.total)
        middles[side] = ordered[(len(ordered) - 1) // 2]
        wall[side] = statistics.median(meta["wall"][workload][side])
    median = lambda side, name: statistics.median(t.length(name) for t in traces[side])
    longest = max(middles[side].total for side in SIDES)
    scale = (WIDTH - LEFT - RIGHT) / longest

    svg = Svg()
    svg.text(LEFT, 34, BUILDS[workload], "ink title")
    rounds = len(traces["before"])
    svg.text(LEFT, 56, f"Width is time, on one scale for both. The build drawn is the middle one of {rounds}; "
                       "hover a block for its time.", "soft")
    legend(svg, 80)
    y = 116
    for side in SIDES:
        total = statistics.median(t.total for t in traces[side])
        y = panel(svg, y, f"{side.capitalize()}: {meta['versions'][side].replace('cryo version ', '')}, "
                          f"middle time {ms(total)}", middles[side], scale) + 34
    axis(svg, y - 20, longest, scale)

    y += 36
    svg.text(LEFT, y, f"Every stage, middle of {rounds} builds", "ink head")
    columns = [330, 440, 540]
    half = (WIDTH - LEFT - RIGHT) / 2 + 10
    rows = []
    stages = {}
    for phase, slot, names in PHASES:
        cells = [statistics.median(sum(t.length(n) for n, _ in names) for t in traces[side]) for side in SIDES]
        stages[phase] = dict(zip(SIDES, cells))
        rows.append((phase, slot, cells, True))
        if len(names) > 1:
            for name, label in names:
                cells = [median(side, name) for side in SIDES]
                stages[label] = dict(zip(SIDES, cells))
                rows.append((label, slot, cells, False))
    totals = [statistics.median(t.total for t in traces[side]) for side in SIDES]
    rows.append(("Whole build", None, totals, True))
    split = next(i for i, row in enumerate(rows) if row[0] == "Check") + 0
    blocks = [rows[:split] + rows[-1:], rows[split:-1]]
    blocks = [rows[:split] + [r for r in rows if r[0] in ("Generate code", "Link", "Whole build")
                              or r[1] == 4], [r for r in rows if r[1] == 3]]
    top, lowest = y + 22, y
    for block, x0 in zip(blocks, (LEFT, LEFT + half)):
        for right, words in zip(columns, ("before", "after", "change")):
            svg.text(x0 + right, top, words, "soft num")
        at = top + 8
        for label, slot, cells, strong in block:
            svg.line(x0, at, x0 + columns[-1], at)
            at += 21
            weight = {"font-weight": "600"} if strong else {}
            if slot and strong:
                svg.parts.append(f'<rect x="{x0}" y="{at - 14.5}" width="12" height="12" rx="2" class="c{slot}"/>')
            svg.text(x0 + (18 if slot else 0), at - 4, label, "ink", **weight)
            for right, words in zip(columns, (ms(cells[0]), ms(cells[1]), change(*cells))):
                svg.text(x0 + right, at - 4, words, "ink num", **weight)
        lowest = max(lowest, at)
    height = lowest + 24
    text = (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {WIDTH} {height:.0f}" width="{WIDTH}" '
            f'height="{height:.0f}">{style()}<rect class="bg" width="100%" height="100%" pointer-events="none"/>'
            + "\n".join(svg.parts) + "</svg>\n")
    os.makedirs(OUTPUT, exist_ok=True)
    with open(os.path.join(OUTPUT, workload + ".svg"), "w", encoding="utf-8", newline="\n") as handle:
        handle.write(text)
    return {"wall": wall, "total": dict(zip(SIDES, totals)), "stages": stages,
            "samples": {side: meta["wall"][workload][side] for side in SIDES}}


def draw(_):
    with open(os.path.join(TRACES, "meta.json"), encoding="utf-8") as handle:
        meta = json.load(handle)
    summary = {"date": meta["date"], "versions": meta["versions"], "builds": {}}
    for workload in meta["wall"]:
        summary["builds"][workload] = result = draw_one(workload, meta)
        print(f"{workload:9} before {result['wall']['before']:.0f} ms, after {result['wall']['after']:.0f} ms")
    with open(os.path.join(OUTPUT, "stages.json"), "w", encoding="utf-8", newline="\n") as handle:
        json.dump(summary, handle, indent=1)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(required=True)
    taking = commands.add_parser("capture")
    taking.add_argument("--before", required=True)
    taking.add_argument("--after", default=REPO)
    taking.add_argument("--rounds", type=int, default=5)
    taking.add_argument("--builds", default=",".join(BUILDS))
    taking.set_defaults(go=capture)
    commands.add_parser("draw").set_defaults(go=draw)
    args = parser.parse_args()
    args.go(args)


if __name__ == "__main__":
    main()
