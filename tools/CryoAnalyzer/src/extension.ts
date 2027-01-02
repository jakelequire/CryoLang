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

import { registerBuilds } from './builds';
import { getConfig, resolveServerPath } from './config';
import { registerCryoconfig } from './cryoconfig';
import { cryoProgram } from './cryoPrograms';
import { ProjectStates } from './projectState';
import { REBUILD, rebuildableCheckout, rebuildServer } from './rebuild';
import { prepareServer, ServerFile, watchServer } from './serverFile';
import { createStatusBar, updateStatus, disposeStatusBar, refreshStatus, showServer } from './statusBar';
import { registerCommands } from './commands';
import { chooseCodeRuns, registerCodeRuns, storedAnswers } from './codeRuns';
import { registerDiagnosticView } from './diagnosticView';
import { registerFilledCalls } from './filledCall';
import { extendMarkdownIt, initHighlighter } from './markdownPreview';
import { initInactiveRegions, registerInactiveRegions } from './inactiveRegions';

let client: LanguageClient | undefined;
let outputChannel: vscode.OutputChannel;

/** The server that was started last, and what stops looking for a newer one. */
let server: ServerFile | undefined;
let stopWatching: () => void = () => { };
const projects = new ProjectStates();
/** Whether the user has been told that this server does not fit. */
let toldOfMisfit = false;

/** Starts and stops are carried out one after another: a build can end while
 *  the server is being restarted by hand. */
let changing: Promise<void> = Promise.resolve();
function inTurn(change: () => Promise<void>): Promise<void> {
    changing = changing.then(change, change);
    return changing;
}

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

/** How long the settings stay as they are before the server is started with
 *  them: a number typed into one changes it with each digit. */
const SETTINGS_SETTLED_MS = 1000;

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

    createStatusBar(context, projects);
    context.subscriptions.push({ dispose: () => stopWatching() });

    const restart = (): Promise<void> => inTurn(async () => {
        // Whoever asks for a restart gets one, however often the server
        // has ended by itself.
        restartTimestamps = [];
        await stopClient();
        await startClient(context, restart);
    });

    // Register commands
    registerCommands(
        context,
        outputChannel,
        restart,
        () => inTurn(async () => {
            await stopClient();
            updateStatus('stopped');
        }),
        async () => {
            const checkout = rebuildableCheckout(server?.checkout);
            if (checkout === undefined) {
                vscode.window.showWarningMessage(
                    'A language server can be built only in a source tree of Cryo, and none is open.'
                );
                return;
            }
            if (await rebuildServer(checkout)) { await restart(); }
        }
    );
    vscode.commands.executeCommand(
        'setContext', 'cryo.canRebuildServer', rebuildableCheckout(undefined) !== undefined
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

    registerBuilds(context, () => cryoProgram(server));
    registerCryoconfig(context);

    // The server reads its settings when it starts.
    let settling: NodeJS.Timeout | undefined;
    context.subscriptions.push(
        vscode.workspace.onDidChangeConfiguration((event) => {
            if (!event.affectsConfiguration('cryo.languageServer')) { return; }
            clearTimeout(settling);
            settling = setTimeout(() => {
                outputChannel.appendLine('The settings changed, restarting CryoLSP...');
                void restart();
            }, SETTINGS_SETTLED_MS);
        }),
        { dispose: () => clearTimeout(settling) }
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
    await inTurn(() => startClient(context, restart));

    // Expose the Markdown-preview highlighter. VS Code calls extendMarkdownIt
    // on the preview's markdown-it instance (gated by the
    // `markdown.markdownItPlugins` contribution in package.json).
    return { extendMarkdownIt };
}

async function startClient(context: vscode.ExtensionContext, restart: () => Promise<void>): Promise<void> {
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

    try {
        server = prepareServer(serverPath, path.join(context.globalStorageUri.fsPath, 'servers'));
    } catch (error) {
        outputChannel.appendLine(`Failed to prepare CryoLSP at ${serverPath}: ${error}`);
        updateStatus('error');
        return;
    }
    const started = server;
    outputChannel.appendLine(
        `Starting CryoLSP: ${started.built}` + (started.run === started.built ? '' : ` (as ${started.run})`)
    );
    if (started.checkout !== undefined) {
        vscode.commands.executeCommand('setContext', 'cryo.canRebuildServer', true);
    }
    projects.clear();
    toldOfMisfit = false;
    showServer(started);
    updateStatus('starting');
    stopWatching = watchServer(started, () => {
        outputChannel.appendLine('A newer CryoLSP was built, restarting...');
        void restart();
    });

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
            command: started.run,
            args: args,
            transport: TransportKind.stdio,
            options: { env: started.environment },
        },
        debug: {
            command: started.run,
            args: [...args, '--debug'],
            transport: TransportKind.stdio,
            options: { env: started.environment },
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
            commands: [
                'cryo.openRenderedDiagnostic', 'cryo.showFilledCall', 'cryo.showImplementations',
                'cryo.runProgram', 'cryo.runTest',
            ],
        },
        outputChannel: outputChannel,
        middleware: {
            handleDiagnostics: (uri, diagnostics, next) => {
                if (!projects.heard) {
                    tellOfMisfit(
                        started,
                        'The Cryo language server is older than this extension, and cannot say when it fails to analyse a project.'
                    );
                }
                next(uri, diagnostics);
            },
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

    context.subscriptions.push(projects.register(client, (state) => {
        refreshStatus();
        if (state.library !== undefined) {
            tellOfMisfit(
                started,
                `The Cryo language server cannot read the standard library in ${state.library}: ` +
                `it was built from another version of Cryo. ${state.reason ?? ''}`
            );
        }
    }));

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
        reportServerVersion(client, started, context, outputChannel);
        showServer(started, client.initializeResult?.serverInfo?.version);
        updateStatus('ready');
    } catch (error) {
        const message = error instanceof Error ? error.message : String(error);
        outputChannel.appendLine(`Failed to start CryoLSP: ${message}`);
        updateStatus('error');
        client = undefined;
    }
}

/**
 * Say once for each start that the server does not fit what it has to work
 * with, and offer the way out: in a source tree of Cryo a new one is built.
 */
function tellOfMisfit(server: ServerFile, message: string): void {
    if (toldOfMisfit) { return; }
    toldOfMisfit = true;
    outputChannel.appendLine(`${message} (${server.built})`);
    if (server.checkout === undefined) {
        vscode.window.showWarningMessage(`${message} Install the version of Cryo that fits: the server is ${server.built}.`);
        return;
    }
    vscode.window.showWarningMessage(message, REBUILD).then((picked) => {
        if (picked === REBUILD) { vscode.commands.executeCommand('cryo.rebuildLanguageServer'); }
    });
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
    server: ServerFile,
    context: vscode.ExtensionContext,
    outputChannel: vscode.OutputChannel
): void {
    const clientVersion: string = context.extension.packageJSON.version;
    const serverInfo = client.initializeResult?.serverInfo;

    // A server old enough to omit `serverInfo` predates the handshake
    // entirely, which is itself the staleness this check exists to catch.
    if (!serverInfo?.version) {
        tellOfMisfit(
            server,
            `The Cryo language server reports no version: it is older than this extension (${clientVersion}).`
        );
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
        tellOfMisfit(
            server,
            `The Cryo language server is version ${serverInfo.version}, and this extension ${clientVersion}.`
        );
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
    stopWatching();
    stopWatching = () => { };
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
    await inTurn(stopClient);
    disposeStatusBar();
}
