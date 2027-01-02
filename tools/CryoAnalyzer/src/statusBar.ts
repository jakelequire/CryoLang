import * as vscode from 'vscode';
import { ProjectState, ProjectStates, projectName } from './projectState';
import { ServerFile } from './serverFile';

export type ServerStatus = 'starting' | 'ready' | 'error' | 'disabled' | 'stopped';

let statusBarItem: vscode.StatusBarItem | undefined;
let status: ServerStatus = 'stopped';
let server: { file: ServerFile; version: string | undefined } | undefined;
let projects: ProjectStates | undefined;

export function createStatusBar(context: vscode.ExtensionContext, states: ProjectStates): void {
    projects = states;
    statusBarItem = vscode.window.createStatusBarItem(
        vscode.StatusBarAlignment.Right,
        100
    );
    statusBarItem.command = 'cryo.showOutputChannel';
    context.subscriptions.push(
        statusBarItem,
        vscode.window.onDidChangeActiveTextEditor(() => refreshStatus())
    );
    refreshStatus();
    statusBarItem.show();
}

export function updateStatus(next: ServerStatus): void {
    status = next;
    refreshStatus();
}

/** Say which server runs, in the tooltip. */
export function showServer(file: ServerFile | undefined, version?: string): void {
    server = file === undefined ? undefined : { file, version };
    refreshStatus();
}

/** Show the server's state and, while it runs, that of the active file's
 *  project. */
export function refreshStatus(): void {
    if (!statusBarItem) { return; }
    const project = status === 'ready'
        ? projects?.of(vscode.window.activeTextEditor?.document.uri)
        : undefined;
    const shown = project === undefined ? ofServer(status) : ofProject(project);
    statusBarItem.text = `$(${shown.icon}) ${shown.title ?? 'CryoLSP'}`;
    statusBarItem.backgroundColor = shown.background === undefined
        ? undefined
        : new vscode.ThemeColor(`statusBarItem.${shown.background}Background`);
    statusBarItem.tooltip = tooltip(shown.says);
}

interface Shown {
    icon: string;
    /** What the item reads, in place of the server's name. */
    title?: string;
    says: string;
    background?: 'error' | 'warning';
}

function ofServer(state: ServerStatus): Shown {
    switch (state) {
        case 'starting': return { icon: 'sync~spin', says: 'Starting' };
        case 'ready':    return { icon: 'check', says: 'Ready' };
        case 'error':    return { icon: 'error', says: 'Not running: the output says why', background: 'error' };
        case 'disabled': return { icon: 'circle-slash', says: 'Disabled in the settings' };
        case 'stopped':  return { icon: 'debug-stop', says: 'Stopped' };
    }
}

function ofProject(project: ProjectState): Shown {
    const name = projectName(project);
    switch (project.state) {
        case 'analysing':
            return { icon: 'sync~spin', says: `Analysing ${name}` };
        case 'ready':
            return {
                icon: 'check',
                says: project.milliseconds === undefined
                    ? `${name} is analysed`
                    : `${name} is analysed, in ${(project.milliseconds / 1000).toFixed(1)} s`,
            };
        case 'failed':
            return {
                icon: 'warning',
                says: `${name} could not be analysed: ${project.reason ?? 'the output says why'}`,
                background: 'warning',
            };
        case 'excluded':
            return {
                icon: 'circle-slash',
                title: project.title,
                says: `${project.title}: ${project.reason}`,
            };
    }
}

function tooltip(says: string): vscode.MarkdownString {
    const text = new vscode.MarkdownString();
    text.appendText(says);
    const commands = ['cryo.showOutputChannel', 'cryo.restartLanguageServer'];
    let links = '[Output](command:cryo.showOutputChannel) · [Restart](command:cryo.restartLanguageServer)';
    if (server !== undefined) {
        const built = new Date(server.file.changed).toLocaleString();
        text.appendMarkdown('\n\n');
        text.appendText(`${server.version ?? 'A server that does not say its version'}, built ${built}`);
        text.appendMarkdown('\n\n');
        text.appendText(server.file.built);
        if (server.file.checkout !== undefined) {
            commands.push('cryo.rebuildLanguageServer');
            links += ' · [Rebuild](command:cryo.rebuildLanguageServer)';
        }
    }
    text.appendMarkdown(`\n\n${links}`);
    text.isTrusted = { enabledCommands: commands };
    return text;
}

export function disposeStatusBar(): void {
    statusBarItem?.dispose();
    statusBarItem = undefined;
}
