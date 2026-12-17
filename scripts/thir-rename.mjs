// One-off codemod: the typed tree the checked bodies become is THIR, not HIR.
// Moves compiler/src/compiler/hir to compiler/src/compiler/thir and the
// HIR text test project to thir_text_of_each_construct, renames each `.hir`
// expected file to `.thir`, and rewrites the spellings: the namespace
// `compiler::hir`, the types `Hir*`, the word HIR, the emitted form `hir`
// and the `.hir` extension.  Run from the repository root:
//   node scripts/thir-rename.mjs
import { execFileSync } from "node:child_process";
import { readFileSync, writeFileSync, readdirSync, statSync, existsSync } from "node:fs";
import { join, extname } from "node:path";

function git(...args) {
    execFileSync("git", args, { stdio: "inherit" });
}

function walk(directory, found) {
    for (const entry of readdirSync(directory)) {
        const path = join(directory, entry);
        if (statSync(path).isDirectory()) {
            if (entry === "build" || entry === ".bin") { continue; }
            walk(path, found);
        } else {
            found.push(path);
        }
    }
    return found;
}

git("mv", "compiler/src/compiler/hir", "compiler/src/compiler/thir");
git("mv", "tests/tests/projects/hir_text_of_each_construct",
          "tests/tests/projects/thir_text_of_each_construct");

const roots = ["compiler/src", "tests/tests/projects", "tools"];
const files = roots.flatMap((root) => walk(root, []));

for (const path of files) {
    if (extname(path) === ".hir") {
        git("mv", path, path.slice(0, -".hir".length) + ".thir");
    }
}

// Source: every spelling of the typed tree.
function rewriteSource(text) {
    return text
        .replace(/\bHir(\w*)/g, "Thir$1")
        .replace(/\bHIR\b/g, "THIR")
        .replace(/\bhir\b/g, "thir");
}

// A test's arguments and expectations: the emitted form and its extension.
function rewriteTestData(text) {
    return text
        .replace(/--emit=hir\b/g, "--emit=thir")
        .replace(/\.hir\b/g, ".thir")
        .replace(/\bhir_text_of_each_construct\b/g, "thir_text_of_each_construct")
        .replace(/\bHIR\b/g, "THIR");
}

const rewrites = [];
for (const path of walk("compiler/src", []).concat(walk("tests/tests/projects", []), walk("tools", []))) {
    const extension = extname(path);
    if (extension === ".cryo") {
        rewrites.push([path, rewriteSource]);
    } else if (extension === ".json" || path.endsWith("cryoconfig")) {
        rewrites.push([path, rewriteTestData]);
    }
}
rewrites.push(["tools/CryoSmith/INTERPRETER.md", rewriteSource]);
rewrites.push(["tests/fixtures/tool/transcript", rewriteTestData]);
rewrites.push(["docs/testing.md", rewriteTestData]);
rewrites.push(["tests/test-roster.txt", rewriteTestData]);

let changed = 0;
for (const [path, rewrite] of rewrites) {
    if (!existsSync(path)) { continue; }
    const before = readFileSync(path, "utf8");
    const after = rewrite(before);
    if (after !== before) {
        writeFileSync(path, after);
        changed += 1;
    }
}
console.log(`rewrote ${changed} files`);
