import * as vscode from 'vscode';
import table from '../language/cryoconfig-keys.json';

interface Key {
    about: string;
    /** The values it can have, when those are a few. */
    values?: string[];
    /** Whether its value is a list. */
    list?: boolean;
}

interface Section {
    about: string;
    keys: Record<string, Key>;
}

/** Each section of a `cryoconfig` by its header, with `<name>` where the
 *  project writes a name of its own. */
const SECTIONS = table as Record<string, Section>;

const HEADER = /^\s*(\[\[?[^\]]*\]\]?)/;
const KEY = /^\s*([\w-]+)\s*=/;

/** The names of a `cryoconfig`: completion of its sections, keys and values,
 *  and what each is for when it is pointed at. */
export function registerCryoconfig(context: vscode.ExtensionContext): void {
    const files: vscode.DocumentSelector = { language: 'cryoconfig' };
    context.subscriptions.push(
        vscode.languages.registerCompletionItemProvider(files, { provideCompletionItems: complete }, '[', '=', '"'),
        vscode.languages.registerHoverProvider(files, { provideHover: describe })
    );
}

function complete(document: vscode.TextDocument, position: vscode.Position): vscode.CompletionItem[] {
    const before = document.lineAt(position.line).text.slice(0, position.character);
    if (before.includes('#')) { return []; }
    if (/^\s*\[*[\w.-]*$/.test(before) && before.trimStart().startsWith('[')) { return headers(document, position); }

    const section = sectionAt(document, position.line);
    const value = /^\s*([\w-]+)\s*=\s*("?)[\w-]*$/.exec(before);
    if (value !== null) {
        const values = section?.keys[value[1]]?.values ?? [];
        const isQuoted = value[2] === '"';
        return values.map((text) => {
            const item = new vscode.CompletionItem(text, vscode.CompletionItemKind.EnumMember);
            item.insertText = isQuoted || isTruth(text) ? text : `"${text}"`;
            return item;
        });
    }
    if (!/^\s*[\w-]*$/.test(before)) { return []; }
    return [...keys(document, position, section), ...headers(document, position)];
}

/** The keys of `section` that it does not have yet. */
function keys(document: vscode.TextDocument, position: vscode.Position, section: Section | undefined): vscode.CompletionItem[] {
    const written = new Set<string>();
    const isHeader = (line: number): boolean => HEADER.test(document.lineAt(line).text);
    for (let line = position.line - 1; line >= 0 && !isHeader(line); line--) { addKey(written, document.lineAt(line).text); }
    for (let line = position.line + 1; line < document.lineCount && !isHeader(line); line++) { addKey(written, document.lineAt(line).text); }
    return Object.entries(section?.keys ?? {}).filter(([name]) => !written.has(name)).map(([name, key]) => {
        const item = new vscode.CompletionItem(name, vscode.CompletionItemKind.Property);
        item.documentation = new vscode.MarkdownString(key.about);
        item.insertText = new vscode.SnippetString(`${name} = ${placeholder(key)}`);
        return item;
    });
}

function placeholder(key: Key): string {
    if (key.list === true) { return '["$1"]$0'; }
    if (key.values === undefined) { return '"$1"$0'; }
    const choice = `\${1|${key.values.join(',')}|}`;
    return key.values.every(isTruth) ? choice : `"${choice}"`;
}

function isTruth(text: string): boolean { return text === 'true' || text === 'false'; }

function addKey(written: Set<string>, line: string): void {
    const key = KEY.exec(line);
    if (key !== null) { written.add(key[1]); }
}

function headers(document: vscode.TextDocument, position: vscode.Position): vscode.CompletionItem[] {
    const line = document.lineAt(position.line).text;
    const start = line.length - line.trimStart().length;
    // The bracket that closes one is there already when the editor wrote it.
    const end = line.length - /\]*\s*$/.exec(line)![0].length;
    const typed = new vscode.Range(position.line, start, position.line, end < position.character ? position.character : line.trimEnd().length);
    return Object.entries(SECTIONS).map(([header, section]) => {
        const item = new vscode.CompletionItem(header, vscode.CompletionItemKind.Module);
        item.documentation = new vscode.MarkdownString(section.about);
        item.filterText = header;
        item.insertText = new vscode.SnippetString(header.replace(/<(\w+)>/, '${1:$1}'));
        item.range = typed;
        // After the keys of the section the line is in.
        item.sortText = `~${header.replace(/[[\]]/g, '')}`;
        return item;
    });
}

function describe(document: vscode.TextDocument, position: vscode.Position): vscode.Hover | undefined {
    const text = document.lineAt(position.line).text;
    const header = HEADER.exec(text);
    if (header !== null) {
        const section = sectionAt(document, position.line);
        const isAtHeader = position.character <= header[0].length;
        return section === undefined || !isAtHeader ? undefined : new vscode.Hover(new vscode.MarkdownString(section.about));
    }
    const key = KEY.exec(text);
    if (key === null) { return undefined; }
    const start = text.indexOf(key[1]);
    const place = new vscode.Range(position.line, start, position.line, start + key[1].length);
    const found = place.contains(position) ? sectionAt(document, position.line)?.keys[key[1]] : undefined;
    if (found === undefined) { return undefined; }
    const about = new vscode.MarkdownString(found.about);
    if (found.values !== undefined) { about.appendMarkdown(`\n\n${found.values.map((value) => `\`${value}\``).join(', ')}`); }
    return new vscode.Hover(about, place);
}

/** The section that `line` is in, a header's own line included. */
function sectionAt(document: vscode.TextDocument, line: number): Section | undefined {
    for (let above = line; above >= 0; above--) {
        const header = HEADER.exec(document.lineAt(above).text);
        if (header !== null) { return sectionOf(header[1]); }
    }
    return undefined;
}

function sectionOf(header: string): Section | undefined {
    if (Object.hasOwn(SECTIONS, header)) { return SECTIONS[header]; }
    const named = Object.keys(SECTIONS).filter((one) => one.includes('<')).find((one) => {
        const [before, after] = one.split(/<\w+>/);
        const name = header.slice(before.length, header.length - after.length);
        return header.startsWith(before) && header.endsWith(after) && name.length > 0 && !name.includes('.');
    });
    return named === undefined ? undefined : SECTIONS[named];
}
