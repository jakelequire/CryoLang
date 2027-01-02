import * as fs from 'fs';
import * as path from 'path';
import { ServerFile } from './serverFile';

/**
 * The `cryo` to build with: the one that belongs to the language server that
 * runs, so that both say the same of a program. That is the one in `bin` of a
 * source tree, and the one beside an installed server. Without one, it is what
 * the name finds on `PATH`.
 */
export function cryoProgram(server: ServerFile | undefined): string {
    if (server === undefined) { return 'cryo'; }
    const directory = server.checkout === undefined ? path.dirname(server.built) : path.join(server.checkout, 'bin');
    const beside = path.join(directory, process.platform === 'win32' ? 'cryo.exe' : 'cryo');
    return fs.existsSync(beside) ? beside : 'cryo';
}

/** The directory of the nearest `cryoconfig` at or above `directory`. */
export function projectAbove(directory: string): string | undefined {
    let looked = directory;
    while (!fs.existsSync(path.join(looked, 'cryoconfig'))) {
        const above = path.dirname(looked);
        if (above === looked) { return undefined; }
        looked = above;
    }
    return looked;
}
