// One-off codemod: every struct literal of a written type that carries
// a NodeId takes `id: NodeNumbering::take()` as its first field, and its
// file imports NodeNumbering.  Run from the repository root:
//   node scripts/codemod-annotation-id.mjs
// Deleted in the commit after the one that ran it.
import fs from "node:fs";
import path from "node:path";

const kinds = ["GenericAnnotation", "ObjectAnnotation", "ProjectionAnnotation"];
const roots = ["compiler/src", "tools"];
const importLine = "import compiler::ast::node_id::{ NodeNumbering };";

function files(dir) {
    const out = [];
    for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
        const p = path.join(dir, entry.name);
        if (entry.isDirectory()) {
            if (entry.name === "build" || entry.name.startsWith(".")) continue;
            out.push(...files(p));
        } else if (entry.name.endsWith(".cryo")) {
            out.push(p);
        }
    }
    return out;
}

const literal = new RegExp(`(\\b(?:${kinds.join("|")}) \\{)([ \\t]*)(\\r?\\n)?`, "g");
let total = 0;
for (const root of roots) {
    for (const file of files(root)) {
        const text = fs.readFileSync(file, "utf8");
        let count = 0;
        const edited = text.replace(literal, (match, head, space, newline, offset) => {
            const lineStart = text.lastIndexOf("\n", offset) + 1;
            const line = text.slice(lineStart, offset);
            if (/type struct\s*$/.test(line) || /for struct\s*$/.test(line) || /->\s*$/.test(line)) return match;
            count++;
            if (newline) {
                const next = text.slice(offset + match.length).match(/^[ \t]*/)[0];
                return `${head}${newline}${next}id: NodeNumbering::take(),${newline}`;
            }
            return `${head} id: NodeNumbering::take(),${space}`;
        });
        if (count === 0) continue;
        let result = edited;
        if (!/node_id::\{[^}]*\bNodeNumbering\b/.test(result)) {
            const lines = result.split("\n");
            let last = -1;
            for (let i = 0; i < lines.length; i++) if (lines[i].startsWith("import ")) last = i;
            if (last < 0) throw new Error(`${file}: no import line to follow`);
            let end = last;
            while (!lines[end].includes(";")) end++;
            lines.splice(end + 1, 0, importLine);
            result = lines.join("\n");
        }
        fs.writeFileSync(file, result);
        console.log(`${file}: ${count}`);
        total += count;
    }
}
console.log(`total ${total}`);
