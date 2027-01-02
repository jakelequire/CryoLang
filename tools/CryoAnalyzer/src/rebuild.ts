import * as vscode from 'vscode';
import { isCheckout } from './serverFile';

const TASK_NAME = 'Rebuild the language server';
export const REBUILD = 'Rebuild the Language Server';

/** The source tree to build a server in: the running server's own, or an open
 *  folder that is one. */
export function rebuildableCheckout(ofServer: string | undefined): string | undefined {
    return ofServer ?? vscode.workspace.workspaceFolders
        ?.map((folder) => folder.uri.fsPath)
        .find((folder) => isCheckout(folder));
}

/**
 * Build a server from the source tree `checkout` in a terminal the user sees,
 * and tell whether it was built. `make lsp` puts it in place only once it
 * answers, so a failure leaves the server there is.
 */
export async function rebuildServer(checkout: string): Promise<boolean> {
    if (vscode.tasks.taskExecutions.some((running) => running.task.name === TASK_NAME)) {
        vscode.window.showInformationMessage('The language server is already being built.');
        return false;
    }
    const task = new vscode.Task(
        { type: 'shell' },
        vscode.TaskScope.Workspace,
        TASK_NAME,
        'Cryo',
        new vscode.ShellExecution('make lsp', { cwd: checkout }),
        []
    );
    task.presentationOptions = { reveal: vscode.TaskRevealKind.Always, focus: false, clear: true };

    let execution: vscode.TaskExecution | undefined;
    const ended = new Promise<number | undefined>((resolve) => {
        const listener = vscode.tasks.onDidEndTaskProcess((event) => {
            if (event.execution !== execution && event.execution.task.name !== TASK_NAME) { return; }
            listener.dispose();
            resolve(event.exitCode);
        });
    });
    execution = await vscode.tasks.executeTask(task);
    if (await ended === 0) { return true; }
    vscode.window.showErrorMessage(
        'The language server was not built; the terminal says why. The one that runs stays as it is.'
    );
    return false;
}
