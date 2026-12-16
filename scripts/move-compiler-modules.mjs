// Moves every module that sat directly in compiler/src/compiler into a folder
// and rewrites what names it: imports, whole paths in code and comments, and
// file paths in the documents.  Run once, from the repository's root.

import { execFileSync } from "node:child_process";
import { mkdirSync, readFileSync, writeFileSync } from "node:fs";

const folders = {
    driver: ["artifacts", "compilation_context", "compile_mode", "instance"],
    project: ["build_manifest", "prebuilt_cache", "prebuilt_runtime", "prebuilt_stdlib", "project_config", "toolchain"],
    modules: ["module_graph", "module_loader", "namespace_index_cache"],
    format: ["format"],
    resolver: ["const_table", "decl_index", "intrinsic_kind"],
    passes: ["link_names"],
};
const renamed = { format: "source_layout" };

const folderOf = {};
for (const [folder, modules] of Object.entries(folders)) {
    for (const module of modules) { folderOf[module] = folder; }
}
const moved = Object.keys(folderOf).join("|");
const git = (...words) => execFileSync("git", words, { encoding: "utf8" });

for (const [module, folder] of Object.entries(folderOf)) {
    mkdirSync(`compiler/src/compiler/${folder}`, { recursive: true });
    git("mv", `compiler/src/compiler/${module}.cryo`, `compiler/src/compiler/${folder}/${renamed[module] ?? module}.cryo`);
}

/** Items of `import compiler::{ ... };` that moved, taken out of it and put
 *  in an import of their folder, joined to one the file already has. */
function splitGroups(text) {
    const group = /^import compiler::\{([^}]*)\};/m;
    const match = text.match(group);
    if (match === null) { return text; }
    const items = match[1].split(",").map((item) => item.trim()).filter((item) => item.length > 0);
    const kept = items.filter((item) => folderOf[item] === undefined);
    const lines = [];
    if (kept.length === 1) { lines.push(`import compiler::${kept[0]};`); }
    if (kept.length > 1) { lines.push(`import compiler::{ ${kept.join(", ")} };`); }
    let rest = text.replace(group, "@@GROUP@@");
    for (const folder of Object.keys(folders)) {
        const here = items.filter((item) => folderOf[item] === folder);
        if (here.length === 0) { continue; }
        const existing = new RegExp(`^import compiler::${folder}::\\{([^}]*)\\};`, "m");
        const found = rest.match(existing);
        if (found === null) { lines.push(`import compiler::${folder}::{ ${here.join(", ")} };`); continue; }
        rest = rest.replace(existing, (whole) => whole.replace(/\{\s*/, (open) => `${open}${here.join(", ")}, `));
    }
    return rest.replace("@@GROUP@@", lines.join(text.includes("\r\n") ? "\r\n" : "\n"));
}

const files = git("ls-files", "compiler", "tools", "tests", "docs", "runtime", "Makefile").split("\n")
    .filter((file) => /(\.cryo|\.md|\.def|\.ts|Makefile)$/.test(file));
for (const file of files) {
    const before = readFileSync(file, "utf8");
    let text = before;
    if (file.endsWith(".cryo")) {
        text = splitGroups(text);
        text = text.replace(new RegExp(`(?<![\\w:])compiler::(${moved})\\b`, "g"),
            (_, module) => `compiler::${folderOf[module]}::${renamed[module] ?? module}`);
    }
    text = text.replace(new RegExp(`src/compiler/(${moved})\\.cryo`, "g"),
        (_, module) => `src/compiler/${folderOf[module]}/${renamed[module] ?? module}.cryo`);
    if (text !== before) {
        writeFileSync(file, text);
        console.log(file);
    }
}
