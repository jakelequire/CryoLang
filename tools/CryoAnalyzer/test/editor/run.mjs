// The extension in a VS Code of its own, with a language server and a `cryo` that are
// built: what `suite.cjs` checks there.
//
//     node test/editor/run.mjs [server]
//
// `server` is the `cryolsp` to run; without it, the one in the source tree's `bin`.  The
// `cryo` is the one that the extension finds for it.  VS Code is downloaded, unless
// `CRYO_VSCODE` names the program of an installed one.

import { cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, realpathSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { runTests } from "@vscode/test-electron";

const here = fileURLToPath(new URL(".", import.meta.url));
const extension = resolve(here, "../..");
const suffix = process.platform === "win32" ? ".exe" : "";
const server = resolve(process.argv[2] ?? join(extension, "../../bin", `cryolsp${suffix}`));
if (!existsSync(server)) {
    console.error(`there is no server at ${server}: build one with \`make lsp\``);
    process.exit(1);
}

const place = realpathSync(mkdtempSync(join(tmpdir(), "cryo-editor-")));
const project = join(place, "project");
const results = join(place, "results.txt");
cpSync(join(here, "project"), project, { recursive: true });
// A program of one file, in no project.
writeFileSync(join(place, "alone.cryo"), "function main() -> i32 { return 4; }\n");
mkdirSync(join(place, "user/User"), { recursive: true });
writeFileSync(join(place, "user/User/settings.json"), JSON.stringify({
    "cryo.languageServer.path": server,
    "chat.disableAIFeatures": true,
    "telemetry.telemetryLevel": "off",
    "update.mode": "none",
    "workbench.startupEditor": "none",
}));
writeFileSync(results, "");
// An editor that this runs in says so in the environment, and the one started would take
// itself for a part of it.
for (const name of Object.keys(process.env)) { if (/^(VSCODE|ELECTRON)_/.test(name)) { delete process.env[name]; } }

let code = 1;
try {
    code = await runTests({
        ...(process.env.CRYO_VSCODE ? { vscodeExecutablePath: process.env.CRYO_VSCODE } : {}),
        extensionDevelopmentPath: extension,
        extensionTestsPath: join(here, "suite.cjs"),
        extensionTestsEnv: { CRYO_EDITOR_TEST: place },
        launchArgs: [project, `--user-data-dir=${join(place, "user")}`, `--extensions-dir=${join(place, "extensions")}`,
            "--disable-workspace-trust", "--disable-gpu", "--skip-welcome"],
    });
} catch (error) {
    console.error(String(error));
}
const lines = readFileSync(results, "utf8").trimEnd().split("\n");
console.log(lines.join("\n"));
// The suite's last line says that it ran to its end.
const ended = /^editor: (\d+) passed, 0 failed$/.test(lines.at(-1));
try { rmSync(place, { recursive: true, force: true, maxRetries: 10, retryDelay: 300 }); } catch { /* the editor has not let go of it yet */ }
process.exit(code === 0 && ended ? 0 : 1);
