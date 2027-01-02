import * as fs from 'fs';
import * as path from 'path';
import * as vscode from 'vscode';

/** One error or warning that a run of `cryo` printed. */
interface Printed {
    severity: vscode.DiagnosticSeverity;
    code: string;
    message: string;
}

/** What Problems names as the source of each. */
const SOURCE = 'cryo build';

const HEADLINE = /^(error|warning)\[([A-Z]\d+)\]: (.*)$/;
const PLACE = /^\s*--> (.+):(\d+):(\d+)$/;
const COLOURS = /\x1b\[[0-9;]*m/g;

/**
 * The errors and warnings of the builds run from the editor, in Problems.
 *
 * The language server shows its own for the files that are open. One it shows
 * already is left out here, and so is what was said of a file once its text
 * changes: from then on the server answers for it.
 */
export class BuildProblems {
    private readonly collection = vscode.languages.createDiagnosticCollection('cryo build');
    /** The files each project's last build said something of. */
    private readonly filesOf = new Map<string, Map<string, vscode.Diagnostic[]>>();
    /** What `collection` holds, by the file's address. */
    private readonly shown = new Map<string, vscode.Diagnostic[]>();

    constructor(context: vscode.ExtensionContext) {
        context.subscriptions.push(
            this.collection,
            vscode.workspace.onDidChangeTextDocument((event) => {
                if (event.contentChanges.length > 0) { this.forget(event.document.uri.fsPath); }
            }),
            // The server can come to say what a build said before it.
            vscode.languages.onDidChangeDiagnostics((event) => {
                if (event.uris.some((uri) => this.shown.has(uri.toString()))) { this.show(); }
            })
        );
    }

    /** Read the output of a build of the project in `directory`. What an
     *  earlier one said of it is taken away. */
    reader(directory: string): OutputReader {
        const project = comparable(directory);
        this.filesOf.delete(project);
        this.show();
        return new OutputReader(directory, (files) => {
            this.filesOf.set(project, files);
            this.show();
        });
    }

    private forget(file: string): void {
        let known = false;
        for (const files of this.filesOf.values()) {
            for (const named of [...files.keys()]) {
                if (comparable(named) === comparable(file)) { files.delete(named); known = true; }
            }
        }
        if (known) { this.show(); }
    }

    private show(): void {
        const all = new Map<string, vscode.Diagnostic[]>();
        for (const files of this.filesOf.values()) {
            for (const [file, problems] of files) { all.set(file, [...(all.get(file) ?? []), ...problems]); }
        }
        const wanted = new Set([...all.keys()].map((file) => vscode.Uri.file(file).toString()));
        for (const address of [...this.shown.keys()]) {
            if (!wanted.has(address)) { this.shown.delete(address); this.collection.delete(vscode.Uri.parse(address)); }
        }
        for (const [file, problems] of all) {
            const uri = vscode.Uri.file(file);
            const own = this.shown.get(uri.toString());
            const others = vscode.languages.getDiagnostics(uri).filter((other) => !problems.includes(other) && other.source !== SOURCE);
            const left = problems.filter((problem) => !others.some((other) => saysTheSame(other, problem)));
            // What is set is told to every listener, this one included.
            if (own !== undefined && own.length === left.length && own.every((problem, index) => problem === left[index])) { continue; }
            this.shown.set(uri.toString(), left);
            this.collection.set(uri, left);
        }
    }
}

/** Takes the text a build prints, in any pieces. */
export class OutputReader {
    private rest = '';
    private printed: Printed | undefined;
    private readonly files = new Map<string, vscode.Diagnostic[]>();

    constructor(private readonly directory: string, private readonly ended: (files: Map<string, vscode.Diagnostic[]>) => void) { }

    take(text: string): void {
        const lines = (this.rest + text).split(/\r?\n/);
        this.rest = lines.pop() ?? '';
        for (const line of lines) { this.line(line.replace(COLOURS, '')); }
    }

    end(): void {
        this.take('\n');
        this.ended(this.files);
    }

    private line(line: string): void {
        const headline = HEADLINE.exec(line);
        if (headline !== null) {
            this.printed = {
                severity: headline[1] === 'error' ? vscode.DiagnosticSeverity.Error : vscode.DiagnosticSeverity.Warning,
                code: headline[2],
                message: headline[3],
            };
            return;
        }
        // The first place after a headline is where it is; a later one is of a
        // note, and one with no headline before it is of something else.
        const place = PLACE.exec(line);
        if (place === null || this.printed === undefined) { return; }
        const file = path.resolve(this.directory, place[1]);
        const at = positionOf(file, Number(place[2]), Number(place[3]));
        const problem = new vscode.Diagnostic(new vscode.Range(at, at), this.printed.message, this.printed.severity);
        problem.code = this.printed.code;
        problem.source = SOURCE;
        this.printed = undefined;
        const problems = this.files.get(file) ?? [];
        // One file can be compiled in several programs of a build.
        if (!problems.some((other) => saysTheSame(other, problem))) { this.files.set(file, [...problems, problem]); }
    }
}

/** The editor's position of `column` in a line of `file`, both counted from
 *  one: a column is a byte, and a tab goes on to the next multiple of four. */
function positionOf(file: string, line: number, column: number): vscode.Position {
    let text = '';
    try {
        text = fs.readFileSync(file, 'utf8').split('\n')[line - 1] ?? '';
    } catch {
        return new vscode.Position(line - 1, column - 1);
    }
    let reached = 1;
    let units = 0;
    for (const character of text) {
        if (reached >= column) { break; }
        reached = character === '\t' ? Math.floor((reached - 1) / 4 + 1) * 4 + 1 : reached + Buffer.byteLength(character);
        units += character.length;
    }
    return new vscode.Position(line - 1, units);
}

function saysTheSame(one: vscode.Diagnostic, other: vscode.Diagnostic): boolean {
    return codeOf(one) === codeOf(other) && one.range.start.line === other.range.start.line;
}

function codeOf(problem: vscode.Diagnostic): string {
    return String(typeof problem.code === 'object' ? problem.code.value : problem.code);
}

/** `place` as it is compared: on Windows one path can be spelled in two ways. */
function comparable(place: string): string {
    return process.platform === 'win32' ? place.toLowerCase() : place;
}
