// One-off codemod: the syntax dumper writes into a buffer instead of
// stdout.  Every `fmt::printf(ARGS)` becomes `this.put(fmt::format(ARGS))`,
// and every method of the dumper taking `&this` takes `mut &this`.
// Usage: node dumper-codemod.mjs <in> <out>
import fs from 'fs';

const [input, output] = process.argv.slice(2);
let s = fs.readFileSync(input, 'utf8');
let out = '';
let i = 0;
let count = 0;
const needle = 'fmt::printf(';
while (true) {
    const at = s.indexOf(needle, i);
    if (at < 0) { out += s.slice(i); break; }
    out += s.slice(i, at) + 'this.put(fmt::format(';
    let j = at + needle.length;
    let depth = 1;
    let inString = false;
    while (depth > 0) {
        const c = s[j];
        if (inString) {
            if (c === '\\') { j += 2; continue; }
            if (c === '"') inString = false;
        } else if (c === '"') {
            inString = true;
        } else if (c === '(') {
            depth++;
        } else if (c === ')') {
            depth--;
        }
        j++;
        if (j > s.length) throw new Error('unbalanced at ' + at);
    }
    // s[j-1] is the closing paren of printf.
    out += s.slice(at + needle.length, j - 1) + '))';
    i = j;
    count++;
}
out = out.replace(/\(&this(?=[,)])/g, '(mut &this');
fs.writeFileSync(output, out);
console.log(`${count} calls rewritten`);
