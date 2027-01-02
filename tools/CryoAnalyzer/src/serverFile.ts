import * as crypto from 'crypto';
import * as fs from 'fs';
import * as path from 'path';

/** The server the extension runs, and what it was made from. */
export interface ServerFile {
    /** The file `resolveServerPath` found: the one a build replaces. */
    built: string;
    /** The file to start: `built`, or a copy of it. */
    run: string;
    /** When `built` was last changed, in milliseconds since 1970. */
    changed: number;
    /** The Cryo source tree `built` belongs to, when it belongs to one. */
    checkout: string | undefined;
    /** The environment to start it in. */
    environment: NodeJS.ProcessEnv;
}

/** How often a server's file is looked at for a newer one. */
const WATCH_INTERVAL_MS = 2000;
/** How long a changed file has to stay as it is before it is started. */
const SETTLED_MS = 1500;

/** The source tree a file is in: the nearest directory above it that has the
 *  language server's own project. */
export function checkoutOf(file: string): string | undefined {
    let directory = path.dirname(file);
    while (true) {
        if (isCheckout(directory)) { return directory; }
        const above = path.dirname(directory);
        if (above === directory) { return undefined; }
        directory = above;
    }
}

export function isCheckout(directory: string): boolean {
    return fs.existsSync(path.join(directory, 'tools', 'CryoLSP', 'cryoconfig'));
}

/**
 * Make the server at `built` ready to start.
 *
 * Windows lets nobody replace a program that runs, so a server of a source
 * tree is started from a copy in `storage`, and a build can put a new one in
 * its place at any time. The copy has no library or DLLs beside it: it is told
 * where those of the original are. An installed server is started where it is.
 */
export function prepareServer(built: string, storage: string): ServerFile {
    const changed = fs.statSync(built).mtimeMs;
    const checkout = checkoutOf(built);
    if (process.platform !== 'win32' || checkout === undefined) {
        return { built, run: built, changed, checkout, environment: process.env };
    }

    const place = crypto.createHash('sha256').update(built.toLowerCase()).digest('hex').slice(0, 8);
    const name = `cryolsp-${place}-${Math.round(changed)}.exe`;
    fs.mkdirSync(storage, { recursive: true });
    for (const old of fs.readdirSync(storage)) {
        // One that another window still runs cannot be deleted, and is when
        // a later start finds it unused.
        if (old !== name) { try { fs.unlinkSync(path.join(storage, old)); } catch { /* in use */ } }
    }
    const run = path.join(storage, name);
    if (!fs.existsSync(run)) {
        // Copied under another name first: a copy cut short is never started.
        const partial = `${run}.${process.pid}`;
        fs.copyFileSync(built, partial);
        try {
            fs.renameSync(partial, run);
        } catch (error) {
            // Another window made the same copy in the meantime.
            if (!fs.existsSync(run)) { throw error; }
        }
    }
    return { built, run, changed, checkout, environment: environmentOf(built, checkout) };
}

function environmentOf(built: string, checkout: string): NodeJS.ProcessEnv {
    const environment: NodeJS.ProcessEnv = { ...process.env };
    // A copy of the environment tells `Path` from `PATH`.
    const key = Object.keys(environment).find((name) => name.toUpperCase() === 'PATH') ?? 'PATH';
    const directory = path.dirname(built);
    environment[key] = [directory, path.join(checkout, 'bin'), environment[key] ?? '']
        .filter((part) => part.length > 0)
        .join(path.delimiter);
    const library = path.join(directory, '..', 'stdlib');
    if (!process.env.CRYO_STDLIB && !process.env.CRYO_HOME && fs.existsSync(path.join(library, 'lib.cryo'))) {
        environment.CRYO_STDLIB = path.normalize(library);
    }
    return environment;
}

/**
 * Call `onNewer` once each time another file is put where `server` was found.
 * A build takes the old one away before the new one is there, so a missing
 * file says nothing. Returns what stops the watching.
 */
export function watchServer(server: ServerFile, onNewer: () => void): () => void {
    let settling: NodeJS.Timeout | undefined;
    let known = server.changed;
    const look = (): void => {
        clearTimeout(settling);
        const seen = changedAt(server.built);
        if (seen === undefined || seen === known) { return; }
        settling = setTimeout(() => {
            if (changedAt(server.built) !== seen) { look(); return; }
            known = seen;
            onNewer();
        }, SETTLED_MS);
    };
    fs.watchFile(server.built, { interval: WATCH_INTERVAL_MS }, look);
    return () => {
        clearTimeout(settling);
        fs.unwatchFile(server.built, look);
    };
}

function changedAt(file: string): number | undefined {
    try { return fs.statSync(file).mtimeMs; } catch { return undefined; }
}
