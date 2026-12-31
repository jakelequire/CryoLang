import * as vscode from 'vscode';
import * as path from 'path';
import {
    LanguageClient,
    LanguageClientOptions,
    ServerOptions,
    TransportKind,
    ErrorAction,
    CloseAction,
    State,
} from 'vscode-languageclient/node';

import { getConfig, resolveServerPath } from './config';
import { createStatusBar, updateStatus, disposeStatusBar } from './statusBar';
import { registerCommands } from './commands';
import { chooseCodeRuns, registerCodeRuns, storedAnswers } from './codeRuns';
import { registerDiagnosticView } from './diagnosticView';
import { registerFilledCalls } from './filledCall';
import { extendMarkdownIt, initHighlighter } from './markdownPreview';
import { initInactiveRegions, registerInactiveRegions } from './inactiveRegions';

let client: LanguageClient | undefined;
let outputChannel: vscode.OutputChannel;

// Hover verbosity: when true, struct type hovers additionally list the
// type's method signatures.  VS Code's native Hover Verbosity API is still a
// proposed API (unavailable to a normally-installed extension), so we emulate
// it with a keybinding.  The trick that makes "mouse-hover a struct, press the
// key, expand in place" work is `lastHoverPosition`: the hover middleware runs
// on EVERY hover (including mouse hovers), so we record what the pointer is
// over; the `cryo.toggleHoverMethods` command then moves the caret there and
// re-shows the hover (VS Code can only re-show a hover at the caret, not at the
// mouse).  The flag is global (a "verbosity level"), matching how the native
// feature persists across hovers.
let hoverMethodsExpanded = false;
let lastHoverPosition: { uri: string; line: number; character: number } | undefined;

// The keybinding bound to `cryo.toggleHoverMethods` in package.json; surfaced
// in the hover hint so the affordance is discoverable.  Keep in sync with the
// package.json contribution.
const TOGGLE_HINT_KEY = 'Shift+Alt+M';

/** True when a hover's markdown looks like a struct type declaration -
 *  i.e. the only kind the "expand methods" toggle is meaningful for. */
function isTypeHover(hover: vscode.Hover | null | undefined): boolean {
    if (!hover || !hover.contents) { return false; }
    return hover.contents.some((c) => {
        const v = typeof c === 'string' ? c : (c as vscode.MarkdownString).value;
        return v.includes('type struct ');
    });
}

/** Append a discoverability hint to a type hover telling the user which key
 *  toggles the method listing.  Not a clickable link - the keybinding is the
 *  intended trigger.  Non-type hovers are returned untouched. */
function appendMethodsHint(
    hover: vscode.Hover | null | undefined,
    expanded: boolean
): vscode.Hover | null | undefined {
    if (!isTypeHover(hover)) { return hover; }
    const md = new vscode.MarkdownString(
        expanded
            ? `$(chevron-down) _${TOGGLE_HINT_KEY} to hide methods_`
            : `$(chevron-right) _${TOGGLE_HINT_KEY} to show methods_`
    );
    md.supportThemeIcons = true;
    hover!.contents.push(md);
    return hover;
}

// Restart tracking
const MAX_RESTARTS = 3;
const RESTART_WINDOW_MS = 60_000; // 1 minute
let restartTimestamps: number[] = [];
let restartInProgress = false;

export async function activate(
    context: vscode.ExtensionContext
): Promise<{ extendMarkdownIt: typeof extendMarkdownIt }> {
    outputChannel = vscode.window.createOutputChannel('CryoLSP');
    context.subscriptions.push(outputChannel);

    const statusBar = createStatusBar();
    context.subscriptions.push(statusBar);

    // Register commands
    registerCommands(
        context,
        outputChannel,
        async () => {
            // Manual restart: reset retry tracking
            restartTimestamps = [];
            restartInProgress = false;
            await stopClient();
            await startClient(context);
        },
        async () => {
            await stopClient();
            updateStatus('stopped');
        }
    );

    // Diagnostic view: register the `cryo-diagnostic:` content
    // provider and the `cryo.openRenderedDiagnostic` command once.
    // Both grab the LanguageClient lazily so they survive server
    // restarts without a re-registration step.
    registerDiagnosticView(context, () => client, outputChannel);
    registerFilledCalls(context, () => client);

    context.subscriptions.push(
        vscode.commands.registerCommand('cryo.chooseCodeRuns', () => chooseCodeRuns(client, context))
    );

    // Inactive-region dimming: create the fade decoration + keep newly-visible
    // editors painted. The per-client notification subscription is set up in
    // `startClient` (it needs the running client).
    initInactiveRegions(context);

    // Hover-verbosity toggle: flip the expand flag and re-show the hover the
    // user is pointing at.  `editor.action.showHover` renders at the caret, not
    // the mouse, so we move the caret onto the last-hovered token first (the
    // middleware recorded it in `lastHoverPosition`).  The editor keeps
    // keyboard focus during a mouse hover, so pressing the key while hovering
    // fires this command.  Registered here in `activate` (once), not in
    // `startClient`, so a server restart doesn't re-register it and throw
    // "command 'cryo.toggleHoverMethods' already exists".  It touches only
    // module-level state and VS Code APIs, so it needs no `client` reference.
    context.subscriptions.push(
        vscode.commands.registerCommand('cryo.toggleHoverMethods', async () => {
            hoverMethodsExpanded = !hoverMethodsExpanded;
            const target = lastHoverPosition;
            if (target) {
                const editor =
                    vscode.window.activeTextEditor &&
                    vscode.window.activeTextEditor.document.uri.toString() ===
                        target.uri
                        ? vscode.window.activeTextEditor
                        : vscode.window.visibleTextEditors.find(
                              (e) => e.document.uri.toString() === target.uri
                          );
                if (editor) {
                    const pos = new vscode.Position(
                        target.line,
                        target.character
                    );
                    editor.selection = new vscode.Selection(pos, pos);
                }
            }
            await vscode.commands.executeCommand('editor.action.showHover');
        })
    );

    // Build the Shiki highlighter for the Markdown preview before returning, so
    // it's ready when VS Code renders. Non-fatal: on failure the markdown-it
    // hook falls back to VS Code's default highlighting.
    try {
        await initHighlighter();
    } catch (err) {
        outputChannel.appendLine(`Markdown preview highlighter unavailable: ${err}`);
    }

    // Start the language server
    await startClient(context);

    // Expose the Markdown-preview highlighter. VS Code calls extendMarkdownIt
    // on the preview's markdown-it instance (gated by the
    // `markdown.markdownItPlugins` contribution in package.json).
    return { extendMarkdownIt };
}

async function startClient(context: vscode.ExtensionContext): Promise<void> {
    const config = getConfig();

    if (!config.enabled) {
        outputChannel.appendLine('CryoLSP is disabled in settings');
        updateStatus('disabled');
        return;
    }

    const serverPath = resolveServerPath(context.extensionPath, outputChannel);
    if (!serverPath) {
        const hint =
            'CryoLSP binary not found. Build with "cryo build" inside ' +
            'tools/CryoLSP, then either set $CRYO_HOME to the install root, ' +
            'put cryolsp on $PATH, or set cryo.languageServer.path.';
        outputChannel.appendLine(hint);
        vscode.window.showWarningMessage(hint);
        updateStatus('error');
        return;
    }

    outputChannel.appendLine(`Starting CryoLSP: ${serverPath}`);
    updateStatus('starting');

    // The server's logging flags: `--debug` logs every area at debug level
    // to its error stream, which is this extension's output channel, or to
    // the file `--log-file` names.
    const args: string[] = [];
    if (config.debug) {
        args.push('--debug');
    }
    if (config.logFile) {
        args.push('--log-file', config.logFile);
    }

    const serverOptions: ServerOptions = {
        run: {
            command: serverPath,
            args: args,
            transport: TransportKind.stdio,
        },
        debug: {
            command: serverPath,
            args: [...args, '--debug'],
            transport: TransportKind.stdio,
        },
    };

    // Build client options
    const clientOptions: LanguageClientOptions = {
        documentSelector: [{ scheme: 'file', language: 'cryo' }],
        initializationOptions: {
            ...(config.analyseWhileTypingLimit === null
                ? {}
                : { analyseWhileTypingLimit: config.analyseWhileTypingLimit }),
            ...(config.codeRunLimit === null ? {} : { codeRunLimit: config.codeRunLimit }),
            // Tells the server that this editor asks the user, too.
            runCode: storedAnswers(context),
            // The commands of the server's lenses and actions that this
            // extension carries out.
            commands: ['cryo.openRenderedDiagnostic', 'cryo.showFilledCall', 'cryo.showImplementations'],
        },
        outputChannel: outputChannel,
        middleware: {
            // Emulate hover verbosity: on a type hover, append a "Show/Hide
            // methods" toggle.  When expanded, bypass the standard hover and
            // ask the server for the method-listing variant via the custom
            // `cryo/expandHover` request.
            provideHover: async (document, position, token, next) => {
                // Record what the pointer is over so the toggle keybinding can
                // re-show *this* hover (the caret is usually elsewhere).
                lastHoverPosition = {
                    uri: document.uri.toString(),
                    line: position.line,
                    character: position.character,
                };
                if (!hoverMethodsExpanded) {
                    const base = await next(document, position, token);
                    return appendMethodsHint(base, false);
                }
                // Expanded mode: request the verbose hover from the server.
                try {
                    const params = {
                        textDocument: { uri: document.uri.toString() },
                        position: {
                            line: position.line,
                            character: position.character,
                        },
                    };
                    const resp = await client!.sendRequest<any>(
                        'cryo/expandHover',
                        params,
                        token
                    );
                    if (!resp) {
                        // No verbose result (e.g. not over a symbol) - fall
                        // back to the standard hover.
                        return await next(document, position, token);
                    }
                    const hover = await client!.protocol2CodeConverter.asHover(
                        resp
                    );
                    return appendMethodsHint(hover, true);
                } catch {
                    // Older server without `cryo/expandHover`, or a transient
                    // error - degrade gracefully to the standard hover.
                    const base = await next(document, position, token);
                    return appendMethodsHint(base, false);
                }
            },
        },
        errorHandler: {
            error: (_error, _message, count) => {
                // After 5 errors, shut down
                if (count && count >= 5) {
                    return { action: ErrorAction.Shutdown };
                }
                return { action: ErrorAction.Continue };
            },
            closed: () => {
                // Check if we should auto-restart
                if (canRestart()) {
                    outputChannel.appendLine('Server closed unexpectedly, restarting...');
                    updateStatus('starting');
                    return { action: CloseAction.Restart };
                }

                outputChannel.appendLine(
                    `Server crashed ${MAX_RESTARTS} times in the last minute. Not restarting. Use "Cryo: Restart Language Server" to retry.`
                );
                updateStatus('error');
                return { action: CloseAction.DoNotRestart };
            },
        },
    };

    // Create and start client
    client = new LanguageClient(
        'cryoLanguageServer',
        'CryoLSP',
        serverOptions,
        clientOptions
    );

    // Track state changes for status bar
    client.onDidChangeState((event) => {
        switch (event.newState) {
            case State.Starting:
                updateStatus('starting');
                break;
            case State.Running:
                updateStatus('ready');
                break;
            case State.Stopped:
                // Only set error if we didn't intentionally stop
                if (!restartInProgress) {
                    updateStatus('stopped');
                }
                break;
        }
    });

    try {
        await client.start();
        outputChannel.appendLine('CryoLSP started successfully');
        // Subscribe to inactive-region notifications for this client instance.
        context.subscriptions.push(registerInactiveRegions(client));
        context.subscriptions.push(registerCodeRuns(client, context));
        reportServerVersion(client, serverPath, context, outputChannel);
        updateStatus('ready');
    } catch (error) {
        const message = error instanceof Error ? error.message : String(error);
        outputChannel.appendLine(`Failed to start CryoLSP: ${message}`);
        updateStatus('error');
        client = undefined;
    }
}

/**
 * Compare the version the server reported in `initialize` against the
 * extension's own, and say so out loud when they disagree.
 *
 * The server binary is found by probing seven locations, so the one that
 * actually got launched is frequently not the one the user has in mind - a
 * `cryolsp` left on $PATH by an old install outranks a freshly built tree.
 * Mismatched halves mostly still speak LSP, so the symptom is not a failure
 * to start but subtly wrong results, which is the worst way to find out.
 *
 * The resolved path is included because knowing the versions differ is only
 * half an answer; the user needs to know WHICH binary to replace. This warns
 * rather than refuses: running deliberately mixed versions is normal while
 * developing the server itself.
 */
function reportServerVersion(
    client: LanguageClient,
    serverPath: string,
    context: vscode.ExtensionContext,
    outputChannel: vscode.OutputChannel
): void {
    const clientVersion: string = context.extension.packageJSON.version;
    const serverInfo = client.initializeResult?.serverInfo;

    // A server old enough to omit `serverInfo` predates the handshake
    // entirely, which is itself the staleness this check exists to catch.
    if (!serverInfo?.version) {
        const hint =
            `CryoLSP at ${serverPath} reported no version; it is older than ` +
            `this extension (${clientVersion}) and may be stale.`;
        outputChannel.appendLine(hint);
        vscode.window.showWarningMessage(hint);
        return;
    }

    outputChannel.appendLine(
        `CryoLSP version ${serverInfo.version} (extension ${clientVersion})`
    );

    // The server reports `cryo version`'s string (`1.0.0-alpha.4073+3f9c2a1b`)
    // and the extension is packaged at the release's number, so the two are
    // compared by the release number before any `-` or `+`.
    const releaseNumber = (version: string): string => version.split(/[-+]/)[0];
    if (releaseNumber(serverInfo.version) !== releaseNumber(clientVersion)) {
        const hint =
            `CryoLSP version mismatch: server ${serverInfo.version} at ` +
            `${serverPath}, extension ${clientVersion}. Rebuild the server ` +
            `or set cryo.languageServer.path to the matching binary.`;
        outputChannel.appendLine(hint);
        vscode.window.showWarningMessage(hint);
    }
}

function canRestart(): boolean {
    const now = Date.now();

    // Clean old timestamps outside the window
    restartTimestamps = restartTimestamps.filter(
        (ts) => now - ts < RESTART_WINDOW_MS
    );

    // Check if we've hit the limit
    if (restartTimestamps.length >= MAX_RESTARTS) {
        return false;
    }

    restartTimestamps.push(now);
    return true;
}

async function stopClient(): Promise<void> {
    if (client) {
        restartInProgress = true;
        try {
            await client.stop(2000); // 2 second timeout
        } catch {
            // Ignore stop errors
        }
        restartInProgress = false;
        client = undefined;
    }
}

export async function deactivate(): Promise<void> {
    await stopClient();
    disposeStatusBar();
}
