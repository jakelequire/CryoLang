"""Import through the module file: one-off rewrite of the compiler's imports.

A name a file of compiler/src or tools/ imports from a file below a directory
(`import compiler::types::arena::{ TypeArena };`) is exported by the
directory's module file and imported from the directory, one import a
directory (`import compiler::types::{ TypeArena, TypeRef };`).  A name of the
compiler a file imports and never spells is dropped first, so no directory
exports it for that.

Left as they are: an import of a module itself (`import compiler::diag;`),
and a name two files of one directory declare, or that the module file
declares beside one of them, which the directory could not tell apart.

    python scripts/import-through-modules.py [--write]
"""
import collections
import glob
import re
import sys

WRITE = "--write" in sys.argv
WIDTH = 160
LIBRARY = "compiler/src/compiler/"
IMPORT = re.compile(r"(?m)^import ([\w:]+)::\{([^}]*)\};\n")
EXPORT = re.compile(r"(?m)^export ([\w:]+)::\{([^}]*)\};\n")
DECLARED = re.compile(r"(?m)^(?:public |internal |private )?(?:type (?:struct|enum|union|trait|alias)|trait|type|const|function) (\w+)")


def read(path):
    data = open(path, "rb").read().decode("utf-8")
    return data.replace("\r\n", "\n"), "\r\n" in data


def names_of(text):
    text = re.sub(r"//[^\n]*", "", text)
    return [name.strip() for name in text.split(",") if name.strip()]


def written(keyword, path, names):
    """The declaration, on one line where it fits and wrapped where it does not."""
    names = sorted(set(names), key=lambda name: (name.lower(), name))
    line = f"{keyword} {path}::{{ {', '.join(names)} }};\n"
    if len(line) <= WIDTH + 1:
        return line
    lines, current = [], "   "
    for name in names:
        if len(current) + len(name) + 2 > WIDTH:
            lines.append(current)
            current = "   "
        current += f" {name},"
    return f"{keyword} {path}::{{\n" + "\n".join(lines + [current]) + "\n};\n"


files = [path.replace("\\", "/") for root in ("compiler/src", "tools") for path in glob.glob(root + "/**/*.cryo", recursive=True)
         if "/build/" not in path.replace("\\", "/")]
text, crlf, home = {}, {}, {}
for path in files:
    text[path], crlf[path] = read(path)
    if path.startswith(LIBRARY):
        home[re.search(r"(?m)^namespace ([\w:]+);", text[path])[1]] = path

module_files = {space: path for space, path in home.items() if path.endswith("_module.cryo")}
declares = {space: set(DECLARED.findall(text[path])) for space, path in home.items()}


def directory_of(space):
    """The directory whose module file can offer a name of `space`."""
    if space not in home or space in module_files:
        return None
    above = space.rsplit("::", 1)[0]
    return above if above in module_files else None


def spelled(source):
    """The words of `source`'s code outside its imports and exports, and those it spells a path through."""
    code = re.sub(r"(?m)^\s*//.*$|(?<=[;{},)]) *//.*$", "", source)
    code = re.sub(r"(?m)^(?:import|export) [^;]*;", "", code)
    return set(re.findall(r"\w+", code)), set(re.findall(r"(\w+)::", code))


def is_module(space, name):
    return f"{space}::{name}" in home


def pruned(source):
    """`source` without the names of the compiler it imports and never spells."""
    words, through = spelled(source)
    listed = {name for match in IMPORT.finditer(source) for name in names_of(match[2])}
    own = set(DECLARED.findall(source))

    def names(match):
        if match[1].split("::")[0] != "compiler":
            return match[0]
        held = names_of(match[2])
        keep = [name for name in held if name in (through if is_module(match[1], name) else words)]
        # A module in the list lets its names be spelled bare; each spelled
        # so is imported by its own name.
        for name in held:
            if is_module(match[1], name):
                bare = (declares[f"{match[1]}::{name}"] & words) - listed - own
                keep += [f"{name}::{item}" for item in sorted(bare)]
        if keep == held:
            return match[0]
        out = ""
        for module in [""] + [name for name in held if is_module(match[1], name)]:
            some = [name.split("::")[-1] for name in keep if name.rpartition("::")[0] == module]
            if some:
                out += written("import", f"{match[1]}::{module}" if module else match[1], some)
                listed.update(some)
        return out

    def module(match):
        return match[0] if match[1].rsplit("::", 1)[1] in through or match[1] in METHODS else ""

    return re.sub(r"(?m)^import (compiler::[\w:]+);\n", module, IMPORT.sub(names, source))


# Modules imported for the methods they add to a type of another file.
METHODS = set()

original = dict(text)
for path in files:
    text[path] = pruned(text[path])


def source_of(space, name):
    """The file declaring `name`, through the exports of the files between."""
    for match in EXPORT.finditer(text[home[space]]):
        if name in names_of(match[2]) and match[1] in home:
            return source_of(match[1], name)
    return space


# What each directory is asked for, and from which of its files.
offered = collections.defaultdict(lambda: collections.defaultdict(set))
for space, path in module_files.items():
    for match in EXPORT.finditer(text[path]):
        for name in names_of(match[2]):
            offered[space][name].add(match[1])
for path in files:
    for match in IMPORT.finditer(text[path]):
        directory = directory_of(match[1])
        if directory:
            for name in names_of(match[2]):
                assert " as " not in name, (path, name)
                offered[directory][name].add(source_of(match[1], name))
shared = {(space, name) for space, asked in offered.items() for name, sources in asked.items()
          if len(sources) > 1 or name in declares[space]}
for space, name in sorted(shared):
    print("left:", space, name, sorted(offered[space][name]))

before = after = 0
for path in files:
    old = text[path]
    wanted = collections.defaultdict(list)
    for match in IMPORT.finditer(old):
        before += 1
        directory = directory_of(match[1])
        if match[1] in module_files:
            wanted[match[1]] += names_of(match[2])
        elif directory and module_files[directory] != path:
            wanted[directory] += [name for name in names_of(match[2]) if (directory, name) not in shared]
            # What the file spells through the module itself (`clang::TK_Void`)
            # it still names, as one more name of the directory.
            module = match[1].rsplit("::", 1)[1]
            if re.search(r"(?m)^(?!import |///).*(?<![:\w])" + module + "::", old) and f"import {match[1]};" not in old:
                wanted[directory].append(module)
    placed = set()

    def rewrite(match):
        source, names = match[1], names_of(match[2])
        directory = source if source in module_files else directory_of(source)
        if not directory:
            return match[0]
        if module_files[directory] == path:
            # Its own `export` gives a module file the name already.
            stay = [name for name in names if (directory, name) in shared]
            return written("import", source, stay) if stay else ""
        stay = [name for name in names if (directory, name) in shared] if source != directory else []
        out = ""
        if directory not in placed and wanted[directory]:
            placed.add(directory)
            out = written("import", directory, wanted[directory])
        return out + (written("import", source, stay) if stay else "")

    new = IMPORT.sub(rewrite, old)
    if path not in module_files.values():
        # The directory offers what a file of it passed on.
        new = EXPORT.sub(lambda match: match[0] if not directory_of(match[1]) else "", new)
    else:
        space = next(space for space, held in module_files.items() if held == path)
        sources = collections.defaultdict(set)
        for name, held in offered[space].items():
            if (space, name) not in shared:
                sources[next(iter(held))].add(name)
        if sources:
            block = "".join(written("export", source, sources[source]) for source in sorted(sources))
            first = EXPORT.search(new)
            if first:
                new = new[:first.start()] + "\0\n" + new[first.start():]
                new = EXPORT.sub("", new).replace("\0\n", block)
            else:
                # Below the last submodule, which is the last `module` line or
                # the end of the `module { ... }` list.
                last = [m.end() for m in re.finditer(r"(?m)^(?:public )?module (?:\w+;|\{[^}]*\})\n", new)][-1]
                new = new[:last] + "\n" + block + new[last:]
    after += len(IMPORT.findall(new))
    if new != original[path] and WRITE:
        open(path, "wb").write((new.replace("\n", "\r\n") if crlf[path] else new).encode("utf-8"))
print(f"{before} imports of names before, {after} after; {len(files)} files read, {'written' if WRITE else 'not written'}")
