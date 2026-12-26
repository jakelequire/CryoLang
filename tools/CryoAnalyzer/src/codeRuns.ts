import * as path from 'path';
import * as vscode from 'vscode';
import { LanguageClient } from 'vscode-languageclient/node';

/**
 * Whether the code a project runs while it is compiled may run when a file is
 * saved.
 *
 * The user is asked once for each folder, the first time a project in it has
 * such code. The answer is kept in the editor's own storage on this computer
 * and never in the project: a project someone downloads could otherwise bring
 * its own permission.
 */

const ANSWERS_KEY = 'cryo.codeRuns.answers';

const RUN = 'Run on Save';
const DO_NOT_RUN = 'Don\'t Run';

/** What the server is told of one folder (`cryo/runCode`). */
export interface RunAnswer {
    folder: string;
    allowed: boolean;
}

/** Params of the server's `cryo/asksToRunCode` notification. */
interface AsksToRunCodeParams {
    /** The directory of the project that has code to run. */
    project: string;
}

/** Every answer the user has given, for `initialize` to bring. */
export function storedAnswers(context: vscode.ExtensionContext): RunAnswer[] {
    const answers = context.globalState.get<Record<string, boolean>>(ANSWERS_KEY, {});
    return Object.entries(answers).map(([folder, allowed]) => ({ folder, allowed }));
}

/**
 * Ask the user when the server says a project has code to run and nothing
 * says whether it may. Closing the message answers nothing: the server asks
 * again the next time it starts.
 */
export function registerCodeRuns(
    client: LanguageClient,
    context: vscode.ExtensionContext
): vscode.Disposable {
    return client.onNotification('cryo/asksToRunCode', async (params: AsksToRunCodeParams) => {
        const folder = folderOf(vscode.Uri.parse(params.project));
        const picked = await vscode.window.showInformationMessage(
            `"${path.basename(folder.fsPath)}" has code that runs while it is compiled. ` +
            'Run it each time you save, to show its errors here? Only allow this for a project you trust.',
            RUN,
            DO_NOT_RUN
        );
        if (picked !== undefined) {
            await answer(client, context, folder, picked === RUN);
        }
    });
}

/** `cryo.chooseCodeRuns`: give the answer for a folder, or change it. */
export async function chooseCodeRuns(
    client: LanguageClient | undefined,
    context: vscode.ExtensionContext
): Promise<void> {
    const file = vscode.window.activeTextEditor?.document.uri;
    const folder = file ? vscode.workspace.getWorkspaceFolder(file)?.uri : undefined;
    const chosen = folder ?? (await vscode.window.showWorkspaceFolderPick())?.uri;
    if (!chosen) {
        return;
    }
    const stored = context.globalState.get<Record<string, boolean>>(ANSWERS_KEY, {})[chosen.toString()];
    const now = stored === undefined ? 'not chosen yet' : stored ? 'it runs on save' : 'it does not run';
    const picked = await vscode.window.showQuickPick([RUN, DO_NOT_RUN], {
        placeHolder: `Code that runs while "${path.basename(chosen.fsPath)}" is compiled (now: ${now})`,
    });
    if (picked !== undefined) {
        await answer(client, context, chosen, picked === RUN);
    }
}

async function answer(
    client: LanguageClient | undefined,
    context: vscode.ExtensionContext,
    folder: vscode.Uri,
    allowed: boolean
): Promise<void> {
    const answers = context.globalState.get<Record<string, boolean>>(ANSWERS_KEY, {});
    await context.globalState.update(ANSWERS_KEY, { ...answers, [folder.toString()]: allowed });
    if (client?.isRunning()) {
        await client.sendNotification('cryo/runCode', { folder: folder.toString(), allowed });
    }
}

/** The folder open in the editor that holds `project`, or `project` itself. */
function folderOf(project: vscode.Uri): vscode.Uri {
    return vscode.workspace.getWorkspaceFolder(project)?.uri ?? project;
}
