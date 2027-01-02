// Runs in the VS Code that `run.mjs` starts, with a copy of `project` open.

const { execFileSync } = require("child_process");
const fs = require("fs");
const path = require("path");
const vscode = require("vscode");

const PLACE = process.env.CRYO_EDITOR_TEST;
const PROJECT = path.join(PLACE, "project");
const WAIT_MS = 60000;

let passed = 0;
let failed = 0;
function say(line) { fs.appendFileSync(path.join(PLACE, "results.txt"), `${line}\n`); }
function check(name, isSo, detail) {
    if (isSo) { passed++; } else { failed++; }
    say(`${isSo ? "ok  " : "FAIL"} ${name}${isSo ? "" : `  -- ${JSON.stringify(detail)}`}`);
}

/** What `ask` gives once `isSo` holds of it, or the last answer when the time is up. */
async function once(ask, isSo) {
    const end = Date.now() + WAIT_MS;
    while (true) {
        const answer = await ask();
        if (isSo(answer) || Date.now() > end) { return answer; }
        await new Promise((resolve) => setTimeout(resolve, 200));
    }
}

const at = (file) => path.join(PROJECT, file);
const open = async (file) => {
    const document = await vscode.workspace.openTextDocument(at(file));
    await vscode.window.showTextDocument(document);
    return document;
};
const lensesOf = async (document, title) => {
    const found = await once(
        async () => (await vscode.commands.executeCommand("vscode.executeCodeLensProvider", document.uri, 100) ?? [])
            .filter((lens) => lens.command?.title === title),
        (lenses) => lenses.length > 0);
    return found;
};
/** Every problem of `file` as `line code source`, lines counted from one. */
const problemsOf = (file) => vscode.languages.getDiagnostics(vscode.Uri.file(at(file)))
    .map((one) => `${one.range.start.line + 1}:${one.range.start.character + 1} ${typeof one.code === "object" ? one.code.value : one.code}`);

/** Do `start`, and give the name and the exit code of each task until one is called `last`. */
async function tasksOf(start, last) {
    const ended = [];
    const listener = vscode.tasks.onDidEndTaskProcess((event) => ended.push(`${event.execution.task.name}: ${event.exitCode}`));
    await start();
    await once(() => ended, (all) => all.some((one) => one.startsWith(`${last}: `)));
    listener.dispose();
    return ended;
}
/** Wait until the server has analysed `document`: it answers with a lens then. */
const serverSays = (document) => lensesOf(document, "Run test");
const run = (lens) => () => vscode.commands.executeCommand(lens.command.command, ...lens.command.arguments);
async function runTask(name) {
    const offered = await vscode.tasks.fetchTasks({ type: "cryo" });
    const task = offered.find((one) => one.name === name);
    if (task === undefined) { return offered.map((one) => one.name); }
    return tasksOf(() => vscode.tasks.executeTask(task), name);
}
/** Whether the program of the project's tests runs. */
function testsRun() {
    try {
        return process.platform === "win32"
            ? execFileSync("tasklist", ["/fi", "imagename eq counts-test.exe", "/nh"], { encoding: "utf8" }).includes("counts-test.exe")
            : execFileSync("pgrep", ["-f", "counts-test"], { encoding: "utf8" }).trim() !== "";
    } catch {
        return false;
    }
}
const same = (one, other) => JSON.stringify(one) === JSON.stringify(other);
function checkSame(name, got, want) { check(name, same(got, want), { got, want }); }

async function all() {
    // The buttons.
    const main = await open("src/main.cryo");
    const programs = await lensesOf(main, "Run");
    checkSame("one program can be run", programs.map((lens) => lens.range.start.line), [4]);
    if (programs.length === 1) {
        checkSame("it is built, and then run to its end", await tasksOf(run(programs[0]), "run counts"), ["build counts: 0", "run counts: 3"]);
    }
    const tests = await lensesOf(await open("tests/sums.cryo"), "Run test");
    checkSame("each test can be run", tests.length, 3);
    if (tests.length === 3) {
        const names = ["adds_two", "adds_wrongly", "adds_later"].map((name) => `test Tests::sums::${name}`);
        checkSame("a test that passes", await tasksOf(run(tests[0]), names[0]), [`${names[0]}: 0`]);
        checkSame("one that fails", await tasksOf(run(tests[1]), names[1]), [`${names[1]}: 1`]);
        checkSame("an ignored one is run when it is asked for", await tasksOf(run(tests[2]), names[2]), [`${names[2]}: 0`]);
    }

    const alone = await lensesOf(await open("../alone.cryo"), "Run");
    checkSame("a file in no project is a program too", alone.length, 1);
    if (alone.length === 1) {
        checkSame("and is run", await tasksOf(run(alone[0]), "run alone"), ["build alone: 0", "run alone: 4"]);
    }
    fs.writeFileSync(at("tests/waits.cryo"), `![config(testing)]
namespace Tests::waits;

import std::core::result::{ Result };
import std::test::error::{ TestError };
import std::time::{ Duration };
import std::time::clock::{ sleep };

![test]
function waits() -> Result<(), TestError> {
    sleep(Duration::from_seconds(50));
    return Result::Ok(());
}
`);
    const [waits] = await lensesOf(await open("tests/waits.cryo"), "Run test");
    if (waits !== undefined) { await run(waits)(); }
    const didRun = await once(testsRun, (is) => is);
    check("a test that takes long runs", didRun, "it does not run");
    vscode.tasks.taskExecutions.forEach((running) => running.terminate());
    const stopping = Date.now();
    await once(testsRun, (is) => !is);
    check("and is stopped with its task", didRun && !testsRun() && Date.now() - stopping < 20000, Date.now() - stopping);
    fs.rmSync(at("tests/waits.cryo"));

    // The tasks, and what they say of files that are not open.
    await open("src/main.cryo");
    checkSame("the project's tasks are offered", (await vscode.tasks.fetchTasks({ type: "cryo" })).map((task) => task.name).sort(),
        ["build", "check the open file", "test"]);
    const sums = fs.readFileSync(at("src/sums.cryo"), "utf8");
    fs.writeFileSync(at("src/sums.cryo"), sums.replace("return a + b;", "const kept: string = \"\u00fc\u00fc\"; return later;"));
    checkSame("a build that fails", await runTask("build"), ["build: 1"]);
    checkSame("its error is in Problems, in its file", await once(() => problemsOf("src/sums.cryo"), (found) => found.length > 0), ["4:39 E0201"]);
    fs.writeFileSync(at("src/sums.cryo"), sums);
    checkSame("the check of a file", await runTask("check the open file"), ["check the open file: 0"]);
    checkSame("takes away what the build said", await once(() => problemsOf("src/sums.cryo"), (found) => found.length === 0), []);
    fs.writeFileSync(at("tests/more.cryo"), fs.readFileSync(at("tests/sums.cryo"), "utf8").replace("Tests::sums", "Tests::more").replace("== 3", "== three"));
    checkSame("tests that do not build", await runTask("test"), ["test: 1"]);
    checkSame("and their error", await once(() => problemsOf("tests/more.cryo"), (found) => found.length > 0), ["12:32 E0201"]);
    const more = await open("tests/more.cryo");
    await serverSays(more);
    const sources = () => vscode.languages.getDiagnostics(more.uri).map((one) => one.source);
    const said = await once(sources, (found) => found.length === 1 && found[0] !== "cryo build");
    check("once the file is open, the server says it, and the build's goes", said.length === 1 && said[0] !== "cryo build", said);
    const edit = new vscode.WorkspaceEdit();
    edit.replace(more.uri, new vscode.Range(11, 31, 11, 36), "3");
    await vscode.workspace.applyEdit(edit);
    checkSame("it goes once it is put right", await once(() => problemsOf("tests/more.cryo"), (found) => found.length === 0), []);

    // `cryoconfig`.
    const config = await open("cryoconfig");
    checkSame("a cryoconfig has a language of its own", config.languageId, "cryoconfig");
    const offeredAt = async (line, character) => (await vscode.commands.executeCommand("vscode.executeCompletionItemProvider", config.uri, new vscode.Position(line, character))).items
        .filter((item) => item.kind !== vscode.CompletionItemKind.Text).map((item) => typeof item.label === "string" ? item.label : item.label.label);
    const names = await offeredAt(config.lineCount - 1, 0);
    check("its section's keys are offered but for those it has", names.includes("source_paths") && !names.includes("output_dir") && names.includes("[compiler]"), names);
    checkSame("a key's values", await offeredAt(3, 16), ["executable", "library", "stdlib"]);
    const hovers = await vscode.commands.executeCommand("vscode.executeHoverProvider", config.uri, new vscode.Position(4, 2));
    check("a key says what it is for", hovers.length === 1 && hovers[0].contents[0].value.includes("`main`"), hovers);

    // The settings.
    const log = path.join(PLACE, "server.log");
    await vscode.workspace.getConfiguration("cryo.languageServer").update("logFile", log, vscode.ConfigurationTarget.Global);
    await vscode.workspace.getConfiguration("cryo.languageServer").update("debug", true, vscode.ConfigurationTarget.Global);
    check("a setting holds without a restart by hand", await once(() => fs.existsSync(log) && fs.statSync(log).size > 0, (is) => is), "no log");
}

exports.run = async () => {
    try {
        await all();
    } catch (error) {
        check("the suite runs to its end", false, String(error?.stack ?? error));
    }
    say(`editor: ${passed} passed, ${failed} failed`);
};
