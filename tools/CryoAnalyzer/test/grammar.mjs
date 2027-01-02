// The scope that the grammar alone gives each name, which is how the code in a hover is
// coloured: the server's colours are asked for in files only.
//
//     node test/grammar.mjs

import { readFileSync } from "node:fs";
import { createHighlighterCore } from "shiki/core";
import { createOnigurumaEngine } from "shiki/engine/oniguruma";

const DECLARED = "entity.name.function";
const CALLED = "entity.name.function.call";
const TYPE = "entity.name.type";
const WORD = "keyword.declaration";
const MODIFIER = "storage.modifier";
const FLOW = "keyword.control.flow";
const NAME = "variable.other";

// Each line, and the scope wanted of names in it.  A name that stands there more than once
// is looked at where it stands first.
const WANTED = [
    ["public function plain(count: u64) -> void", { public: WORD, function: WORD, plain: DECLARED, count: NAME, u64: TYPE }],
    ["public function copy_overlapping<T>(from_: mut T*) -> void", { function: WORD, copy_overlapping: DECLARED, T: TYPE, mut: MODIFIER }],
    ["async function load<T>(path: T) -> i32", { async: MODIFIER, function: WORD, load: DECLARED }],
    ["intrinsic function read<T>(at: T*) -> T", { intrinsic: WORD, function: WORD, read: DECLARED }],
    ["extern function exit(code: int) -> void;", { extern: WORD, exit: DECLARED }],
    ["function with<T>(value: T) -> T", { with: DECLARED }],
    ["static with<T>(value: T) -> This", { static: MODIFIER, with: DECLARED, This: TYPE }],
    ["static default() -> This", { static: MODIFIER, default: DECLARED }],
    ["private match<T>(&this, value: T) -> T", { private: WORD, match: DECLARED, this: "variable.language.this" }],
    ["public static make(value: i32) -> This", { public: WORD, static: MODIFIER, make: DECLARED }],
    ["for_each<F>(mut &this, visit: F) -> void where F: (T) -> void {", { for_each: DECLARED, where: FLOW, mut: MODIFIER }],
    ["pairs<A, B<C>>(this) -> void;", { pairs: DECLARED, this: "variable.language.this" }],
    ["public Array.push<T>(mut &this, value: T) -> void", { Array: TYPE, push: DECLARED }],
    ["trait Iterator.chain<J>(this, other: J) -> implement Iterator<This::Item>", { trait: WORD, Iterator: TYPE, chain: DECLARED, implement: WORD, other: NAME }],
    ["take(this, count: i64)", { take: DECLARED, this: "variable.language.this" }],
    ["const a = largest::<f64>(1.0);", { const: MODIFIER, a: NAME, largest: CALLED }],
    ["mem::copy::<mut Node<K, V>*>(a, b);", { mem: NAME, copy: CALLED, Node: TYPE }],
    ["const a = core::default::NAME;", { default: "variable.other.member" }],
    ["const a = String::from(text);", { String: TYPE, from: CALLED }],
    ["const a = value.match(text);", { value: NAME, match: CALLED }],
    ["for (i in 0..match (n) { _ => { 1 } }) { }", { for: FLOW, in: FLOW, match: FLOW }],
    ["static match (T) {", { static: MODIFIER, match: FLOW }],
    ["if (a < b && c > (d)) { return (a); }", { if: FLOW, a: NAME, c: NAME, return: FLOW }],
    ["with_allocator(pool) {", { with_allocator: FLOW, pool: NAME }],
    ["#for (field in fields_of(T)) { }", { "#for": "keyword.control.directive", field: NAME, fields_of: MODIFIER }],
    ["#const n = variants_of(Color).length();", { variants_of: MODIFIER, length: CALLED }],
    ["#methods_of(T)", { "#": "keyword.control.directive", methods_of: MODIFIER }],
    ["for (each in functions_with(![command])) { }", { functions_with: MODIFIER }],
    ["for (each in types_with(![saved])) { }", { types_with: MODIFIER }],
    ["for (each in constants_with(![setting])) { }", { constants_with: MODIFIER }],
    ["function fields_of(line: string) -> i32", { fields_of: DECLARED }],
    ["const a = parser.fields_of(line) + fields_of_line(line);", { fields_of: CALLED, fields_of_line: CALLED }],
    ["#build_table(3)", { "#": "keyword.control.directive", build_table: CALLED }],
];

const grammar = JSON.parse(readFileSync(new URL("../syntaxes/cryo.tmGrammar.json", import.meta.url), "utf8"));
const highlighter = await createHighlighterCore({
    langs: [{ ...grammar, name: "cryo" }],
    themes: [{ name: "plain", type: "dark", settings: [{ settings: { foreground: "#ffffff", background: "#000000" } }] }],
    engine: createOnigurumaEngine(import("shiki/wasm")),
});

/** The innermost scope of each character of `line`. */
function scopesOf(line) {
    const [tokens] = highlighter.codeToTokensBase(line, { lang: "cryo", theme: "plain", includeExplanation: "scopeName" });
    return tokens.flatMap((token) => token.explanation).flatMap((part) =>
        Array.from(part.content, () => part.scopes[part.scopes.length - 1].scopeName.replace(/\.cryo$/, "")));
}

let failed = 0;
let checked = 0;
for (const [line, names] of WANTED) {
    const scopes = scopesOf(line);
    for (const [name, wanted] of Object.entries(names)) {
        const at = line.search(new RegExp(`(?<![A-Za-z0-9_])${name}(?![A-Za-z0-9_])|^${name}`));
        checked++;
        if (at >= 0 && scopes[at] === wanted) { continue; }
        failed++;
        console.error(`${line}\n    ${name}: ${at < 0 ? "not in the line" : scopes[at]}, want ${wanted}`);
    }
}
console.log(`grammar: ${checked - failed} of ${checked} names have the scope wanted`);
process.exit(failed === 0 ? 0 : 1);
