import * as path from 'path';
import * as vscode from 'vscode';
import { LanguageClient } from 'vscode-languageclient/node';

/** Params of the server's `cryo/projectState` notification. */
export interface ProjectState {
    /** The project's `cryoconfig`, or the file that is a program by itself. */
    project: string;
    /** Which program of the `cryoconfig` it is; empty for the only one. */
    program?: string;
    /** The open files the analysis covers. */
    documents: string[];
    state: 'analysing' | 'ready' | 'failed' | 'excluded';
    /** How long the project's last analyses took. */
    milliseconds?: number;
    /** Why it failed or is excluded. */
    reason?: string;
    /** What to say of an excluded file, in a few words. */
    title?: string;
    /** The standard library, when that is what the server cannot read. */
    library?: string;
}

/** The last state the server sent of each project. */
export class ProjectStates {
    private readonly states = new Map<string, ProjectState>();

    /** Whether the server has sent any: one that sends errors first is from
     *  before it said how its analyses end. */
    get heard(): boolean { return this.states.size > 0; }

    clear(): void { this.states.clear(); }

    /** The state of the project `document` is in. */
    of(document: vscode.Uri | undefined): ProjectState | undefined {
        if (document === undefined) { return undefined; }
        const wanted = document.toString();
        let found: ProjectState | undefined;
        for (const state of this.states.values()) {
            // Of several programs that share the file, one that failed is
            // what the user has to know.
            if (state.documents.includes(wanted) && (found === undefined || RANK[state.state] > RANK[found.state])) {
                found = state;
            }
        }
        return found;
    }

    register(client: LanguageClient, changed: (state: ProjectState) => void): vscode.Disposable {
        return client.onNotification('cryo/projectState', (state: ProjectState) => {
            this.states.set(`${state.project}#${state.program ?? ''}`, state);
            changed(state);
        });
    }
}

const RANK: Record<ProjectState['state'], number> = { excluded: 0, ready: 1, analysing: 2, failed: 3 };

/** What to call a project: its directory's name, or its one file's. */
export function projectName(state: ProjectState): string {
    const file = vscode.Uri.parse(state.project).fsPath;
    return path.basename(file) === 'cryoconfig' ? path.basename(path.dirname(file)) : path.basename(file);
}
