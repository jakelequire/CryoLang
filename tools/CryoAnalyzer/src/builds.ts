import { ChildProcess, spawn } from 'child_process';
import * as path from 'path';
import * as vscode from 'vscode';
import { BuildProblems } from './buildProblems';
import { projectAbove } from './cryoPrograms';

const TYPE = 'cryo';
const COMMANDS = ['build', 'test', 'check'] as const;
type Command = typeof COMMANDS[number];

/** A `cryo` task, as `tasks.json` has it. */
interface CryoTask extends vscode.TaskDefinition {
    command: Command;
    /** The directory of the project; the open folder without one. */
    project?: string;
    /** The file that `check` checks, or the one that `build` builds on its own. */
    file?: string;
    /** More of the command line. */
    arguments?: string[];
}

/**
 * `cryo build`, `cryo test` and `cryo check` as tasks, whose errors land in
 * Problems, and the commands behind "Run" and "Run test".
 */
export function registerBuilds(context: vscode.ExtensionContext, cryo: () => string): void {
    const problems = new BuildProblems(context);
    const made = (definition: CryoTask, folder: vscode.WorkspaceFolder | undefined, name: string): vscode.Task => {
        const task = new vscode.Task(
            definition,
            folder ?? vscode.TaskScope.Workspace,
            name,
            'cryo',
            // The definition comes with its variables (`${file}`) filled in.
            new vscode.CustomExecution(async (filled) => new BuildTerminal(cryo(), filled as CryoTask, folder, problems)),
            []
        );
        task.group = definition.command === 'build' ? vscode.TaskGroup.Build
            : definition.command === 'test' ? vscode.TaskGroup.Test
            : undefined;
        task.presentationOptions = { clear: true, focus: false, showReuseMessage: false };
        return task;
    };

    context.subscriptions.push(
        vscode.tasks.registerTaskProvider(TYPE, {
            provideTasks: () => offeredTasks().map(({ definition, folder, name }) => made(definition, folder, name)),
            resolveTask: (task) => {
                const definition = task.definition as CryoTask;
                if (!COMMANDS.includes(definition.command)) { return undefined; }
                const folder = typeof task.scope === 'object' ? task.scope : vscode.workspace.workspaceFolders?.[0];
                return made(definition, folder, task.name);
            },
        }),
        vscode.commands.registerCommand('cryo.runTest', async (project: string, name: string, isIgnored: boolean) => {
            await vscode.workspace.saveAll(false);
            const chosen = ['--suite=unit', '--exact', name, ...(isIgnored ? ['--ignored'] : [])];
            const definition: CryoTask = { type: TYPE, command: 'test', project, arguments: chosen };
            await vscode.tasks.executeTask(made(definition, folderOf(project), `test ${name}`));
        }),
        vscode.commands.registerCommand('cryo.runProgram', async (built: string, executable: string) => {
            await vscode.workspace.saveAll(false);
            const isFile = built.endsWith('.cryo');
            const directory = isFile ? path.dirname(built) : built;
            const name = path.basename(executable, '.exe');
            const definition: CryoTask = { type: TYPE, command: 'build', project: directory, ...(isFile ? { file: built } : {}) };
            if (await exitCodeOf(made(definition, folderOf(directory), `build ${name}`)) !== 0) { return; }
            // In a terminal of its own, where it can read what is typed.
            const run = new vscode.Task(
                { type: 'process' },
                folderOf(directory) ?? vscode.TaskScope.Workspace,
                `run ${name}`,
                'cryo',
                new vscode.ProcessExecution(path.resolve(directory, executable), [], { cwd: directory }),
                []
            );
            run.presentationOptions = { clear: true, focus: true, showReuseMessage: false };
            await vscode.tasks.executeTask(run);
        })
    );
}

/** The tasks of the open file's project and of each open folder that is one. */
function offeredTasks(): { definition: CryoTask; folder: vscode.WorkspaceFolder | undefined; name: string }[] {
    const open = vscode.window.activeTextEditor?.document.uri;
    const file = open?.scheme === 'file' ? open.fsPath : undefined;
    const roots = (vscode.workspace.workspaceFolders ?? []).map((folder) => folder.uri.fsPath);
    const directories = new Set<string>();
    for (const start of [...(file === undefined ? [] : [path.dirname(file)]), ...roots]) {
        const directory = projectAbove(start);
        if (directory !== undefined) { directories.add(directory); }
    }
    const offered = [];
    for (const directory of directories) {
        const folder = folderOf(directory);
        const below = folder === undefined ? directory : path.relative(folder.uri.fsPath, directory).split(path.sep).join('/');
        const place = below === '' ? {} : { project: below };
        const named = below === '' ? '' : ` ${below}`;
        for (const command of ['build', 'test'] as const) {
            offered.push({ definition: { type: TYPE, command, ...place }, folder, name: `${command}${named}` });
        }
    }
    if (file?.endsWith('.cryo')) {
        offered.push({
            definition: { type: TYPE, command: 'check' as const, file: '${file}' },
            folder: folderOf(file),
            name: 'check the open file',
        });
    }
    return offered;
}

function folderOf(place: string): vscode.WorkspaceFolder | undefined {
    return vscode.workspace.getWorkspaceFolder(vscode.Uri.file(place));
}

/** Run `task` and give its exit code. */
async function exitCodeOf(task: vscode.Task): Promise<number | undefined> {
    let execution: vscode.TaskExecution | undefined;
    const early: vscode.TaskProcessEndEvent[] = [];
    return new Promise((resolve, reject) => {
        const settle = (event: vscode.TaskProcessEndEvent): void => {
            if (execution === undefined) { early.push(event); return; }
            if (event.execution !== execution) { return; }
            listener.dispose();
            resolve(event.exitCode);
        };
        const listener = vscode.tasks.onDidEndTaskProcess(settle);
        vscode.tasks.executeTask(task).then((started) => {
            execution = started;
            early.forEach(settle);
        }, (error) => {
            listener.dispose();
            reject(error);
        });
    });
}

/** The terminal of one run of `cryo`: it shows the output as it comes, and
 *  reads the errors in it. */
class BuildTerminal implements vscode.Pseudoterminal {
    private readonly written = new vscode.EventEmitter<string>();
    private readonly ended = new vscode.EventEmitter<number>();
    readonly onDidWrite = this.written.event;
    readonly onDidClose = this.ended.event;
    private running: ChildProcess | undefined;

    constructor(
        private readonly cryo: string,
        private readonly task: CryoTask,
        private readonly folder: vscode.WorkspaceFolder | undefined,
        private readonly problems: BuildProblems
    ) { }

    open(): void {
        const root = this.folder?.uri.fsPath ?? process.cwd();
        const file = this.task.file === undefined ? undefined : path.resolve(root, this.task.file);
        const directory = this.task.project !== undefined ? path.resolve(root, this.task.project)
            : file !== undefined ? projectAbove(path.dirname(file)) ?? path.dirname(file)
            : root;
        // Named from the directory it runs in, a file is printed that way too.
        const line = [
            this.task.command,
            ...(file === undefined ? [] : [path.relative(directory, file)]),
            ...(this.task.command === 'test' ? ['--color=always'] : []),
            ...(this.task.arguments ?? []),
        ];
        this.write(`\x1b[1m> cryo ${line.join(' ')}\x1b[0m  (${directory})\n\n`);

        const reader = this.problems.reader(directory);
        const running = this.running = spawn(this.cryo, line, {
            cwd: directory,
            env: { ...process.env, FORCE_COLOR: '1' },
            stdio: ['ignore', 'pipe', 'pipe'],
            // A group of its own, which can be stopped whole.
            detached: process.platform !== 'win32',
            windowsHide: true,
        });
        for (const stream of [running.stdout, running.stderr]) {
            stream.setEncoding('utf8');
            stream.on('data', (text: string) => { this.write(text); reader.take(text); });
        }
        running.on('error', (error) => {
            this.write(`\x1b[31m${this.cryo} could not be started: ${error.message}\x1b[0m\n`);
            this.finish(127, reader);
        });
        running.on('close', (code) => this.finish(code ?? 1, reader));
    }

    /** The user closed the terminal or ended the task. */
    close(): void { this.stop(); }

    handleInput(typed: string): void {
        if (typed === '\x03') { this.stop(); }
    }

    private write(text: string): void { this.written.fire(text.replace(/\r?\n/g, '\r\n')); }

    private finish(code: number, reader: { end(): void }): void {
        if (this.running === undefined) { return; }
        this.running = undefined;
        reader.end();
        this.ended.fire(code);
    }

    /** Stop `cryo` and what it started: a test that does not end is a process
     *  of its own. */
    private stop(): void {
        const id = this.running?.pid;
        if (id === undefined) { return; }
        if (process.platform === 'win32') {
            spawn('taskkill', ['/pid', String(id), '/t', '/f'], { stdio: 'ignore', windowsHide: true });
        } else {
            try { process.kill(-id, 'SIGKILL'); } catch { /* it has ended */ }
        }
    }
}
