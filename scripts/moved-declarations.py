import os
import re
import sys

run = sys.argv[1]
repo = sys.argv[2]


def read(path):
    hashes = {}
    with open(path, encoding="utf-8") as handle:
        for line in handle:
            parts = line.rstrip("\n").split("  ", 1)
            if len(parts) == 2:
                hashes[parts[1]] = parts[0]
    return hashes


def snake(name):
    return re.sub(r"(?<!^)(?=[A-Z])", "_", name).lower()


by_namespace = {}
units = os.path.join(repo, "tests", "tests")
for directory, _, files in os.walk(units):
    for name in files:
        if not name.endswith(".cryo"):
            continue
        path = os.path.join(directory, name)
        with open(path, encoding="utf-8") as handle:
            for line in handle:
                if line.startswith("namespace "):
                    key = line[len("namespace "):].strip().rstrip(";").replace("::", "/")
                    by_namespace[key] = os.path.relpath(path, units).replace(os.sep, "/")
                    break

declarations = set()
unknown = []
for population in ("tests", "examples", "stdlib"):
    before = read(os.path.join(run, "baseline", "base." + population + ".sha256"))
    after = read(os.path.join(run, "tree." + population + ".sha256"))
    for path, digest in after.items():
        if path not in before or before[path] == digest:
            continue
        if population == "examples":
            declarations.add("moved:examples/" + path.split("/")[1])
            continue
        if population == "stdlib":
            module = path.split("/local/deps/", 1)[1][:-2]
            declarations.add("moved-archive:" + module.replace("/", "::"))
            continue
        if path.startswith("tests/tests/projects/"):
            declarations.add("moved:" + path.split("/")[3])
            continue
        tail = path.split("/host-windows/", 1)[1]
        if tail.startswith("std/deps/"):
            declarations.add("moved-instances:" + tail[len("std/deps/"):-2].replace("/", "::"))
            continue
        key = tail[len("local/deps/"):-2]
        if key in by_namespace:
            declarations.add(by_namespace[key])
            continue
        unknown.append(path)

reason = sys.argv[3]
lines = [line + " " + reason for line in sorted(declarations)]
if len(sys.argv) > 4 and not unknown:
    with open(sys.argv[4], "a", encoding="utf-8", newline="\n") as handle:
        for line in lines:
            handle.write(line + "\n")
print(len(lines), "declarations")
for path in unknown:
    print("UNKNOWN " + path)
