// That the editor offers the keys of a `cryoconfig` that the compiler reads, each in its
// section, and no others.
//
//     node test/cryoconfig.mjs

import { readFileSync } from "node:fs";

const offered = JSON.parse(readFileSync(new URL("../language/cryoconfig-keys.json", import.meta.url), "utf8"));
const reader = readFileSync(new URL("../../../compiler/src/compiler/project/project_config.cryo", import.meta.url), "utf8");

// The sections whose name the compiler has in a variable, in the order it reads them.
const NAMED_BY_THE_PROJECT = ["[vendor.<name>]", "[link.<target>]", "[profile.<name>]", "[native.<name>.bundled]", "[native.<name>]"];
// Sections with no keys of the compiler's: each line of the one is a library's name, and
// the other is the registry's.
const WITHOUT_KEYS = ["[dependencies]", "[package]"];
// For the compiler's own tests.
const NOT_OFFERED = ["test_plant_unanswered_name"];

const problems = [];
const read = new Map();
// Each section's keys are the arms of one `match (key)`, which ends by reporting any other.
const ends = [...reader.matchAll(/^.*_ => \{ ProjectConfig::report_unknown_key\(("([^"]+)"|\w+), key, reports\); \}/gm)];
const unnamed = [...NAMED_BY_THE_PROJECT];
for (const end of ends) {
    const start = reader.lastIndexOf("match (key) {", end.index);
    const arms = [...reader.slice(start, end.index).matchAll(/^( *)"(\w+)"\s*=> \{(\s*config\.error_count \+= ProjectConfig::report_removed_key)?/gm)];
    const depth = Math.min(...arms.map((arm) => arm[1].length));
    const keys = arms.filter((arm) => arm[1].length === depth && arm[3] === undefined).map((arm) => arm[2]);
    const body = reader.slice(start, end.index);
    const header = end[2] === undefined ? unnamed.shift()
        : /config\.(libs|bins)\[/.test(body) ? `[[${end[2]}]]`
        : `[${end[2]}]`;
    read.set(header, keys.filter((key) => !NOT_OFFERED.includes(key)));
}
if (unnamed.length > 0) { problems.push(`the compiler reads no section where ${unnamed.join(", ")} was expected`); }

for (const [header, keys] of read) {
    const known = Object.keys(offered[header]?.keys ?? {});
    for (const key of keys) { if (!known.includes(key)) { problems.push(`${header} ${key}: the compiler reads it, and it is not offered`); } }
    for (const key of known) { if (!keys.includes(key)) { problems.push(`${header} ${key}: offered, and the compiler does not read it`); } }
}
for (const header of Object.keys(offered)) {
    if (!read.has(header) && !WITHOUT_KEYS.includes(header)) { problems.push(`${header}: offered, and the compiler does not read it`); }
}

problems.forEach((problem) => console.error(problem));
console.log(`cryoconfig: ${read.size} sections, ${[...read.values()].flat().length} keys, ${problems.length} wrong`);
process.exit(problems.length === 0 && read.size > 0 ? 0 : 1);
