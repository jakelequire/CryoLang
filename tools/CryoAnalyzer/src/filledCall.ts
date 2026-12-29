import * as vscode from 'vscode';
import { LanguageClient } from 'vscode-languageclient/node';

/**
 * Shows what a macro call becomes: the code the compiler puts in its place,
 * read-only, beside the file. The server has the answer (`cryo/filledCall`),
 * and offers the command on a macro's name.
 */

const SCHEME = 'cryo-filled-call';

/** Where the call is, as the server's code action passes it. */
interface CallPosition {
    textDocument: { uri: string };
    position: { line: number; character: number };
}

/** What the server answers: the text, or why there is none. */
interface FilledCall {
    title?: string;
    content?: string;
    message?: string;
}

/** The text of each document shown, by its URI, until it is closed. */
class FilledCalls implements vscode.TextDocumentContentProvider {
    private readonly texts = new Map<string, string>();
    private readonly changed = new vscode.EventEmitter<vscode.Uri>();
    readonly onDidChange = this.changed.event;

    provideTextDocumentContent(uri: vscode.Uri): string {
        return this.texts.get(uri.toString()) ?? '';
    }

    /** Give the document at `uri` `text`, whether or not it is open. */
    set(uri: vscode.Uri, text: string): void {
        this.texts.set(uri.toString(), text);
        this.changed.fire(uri);
    }

    forget(uri: vscode.Uri): void {
        this.texts.delete(uri.toString());
    }
}

/** Register the documents and `cryo.showFilledCall`. */
export function registerFilledCalls(
    context: vscode.ExtensionContext,
    getClient: () => LanguageClient | undefined
): void {
    const shown = new FilledCalls();
    context.subscriptions.push(
        vscode.workspace.registerTextDocumentContentProvider(SCHEME, shown),
        vscode.workspace.onDidCloseTextDocument((document) => {
            if (document.uri.scheme === SCHEME) {
                shown.forget(document.uri);
            }
        }),
        vscode.commands.registerCommand('cryo.showFilledCall', async (at?: CallPosition) => {
            const asked = at ?? positionOfCursor();
            const client = getClient();
            if (!asked) {
                return;
            }
            if (!client?.isRunning()) {
                void vscode.window.showWarningMessage('The Cryo language server is not running.');
                return;
            }
            await show(client, shown, asked);
        })
    );
}

/** Ask about the call at `asked`, and open what it becomes or say why not. */
async function show(client: LanguageClient, shown: FilledCalls, asked: CallPosition): Promise<void> {
    let answer: FilledCall;
    try {
        answer = await vscode.window.withProgress(
            { location: vscode.ProgressLocation.Window, title: 'Filling in the macro call' },
            () => client.sendRequest<FilledCall>('cryo/filledCall', asked)
        );
    } catch (error) {
        const reason = error instanceof Error ? error.message : String(error);
        void vscode.window.showErrorMessage(`The language server did not answer: ${reason}`);
        return;
    }
    if (answer.content === undefined) {
        void vscode.window.showInformationMessage(answer.message ?? 'The language server gave no answer.');
        return;
    }
    // The name of the tab; the file in the query keeps those of two files
    // apart.
    const uri = vscode.Uri.from({
        scheme: SCHEME,
        path: `/${answer.title ?? 'macro call'}`,
        query: asked.textDocument.uri,
    });
    shown.set(uri, answer.content);
    const document = await vscode.workspace.openTextDocument(uri);
    await vscode.languages.setTextDocumentLanguage(document, 'cryo');
    await vscode.window.showTextDocument(document, {
        viewColumn: vscode.ViewColumn.Beside,
        preserveFocus: true,
        preview: true,
    });
}

/** Where the cursor is, when it is in a Cryo file. */
function positionOfCursor(): CallPosition | undefined {
    const editor = vscode.window.activeTextEditor;
    if (!editor || editor.document.languageId !== 'cryo' || editor.document.uri.scheme !== 'file') {
        return undefined;
    }
    const { line, character } = editor.selection.active;
    return { textDocument: { uri: editor.document.uri.toString() }, position: { line, character } };
}
