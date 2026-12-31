# Cryo in other editors

The [VS Code extension](../CryoAnalyzer/README.md) is one client of the Cryo
language server. Any editor that speaks the Language Server Protocol can use
the same server.

## The language server

An install puts `cryolsp` on your `PATH`. An editor needs four things to use
it:

| | |
|---|---|
| Command | `cryolsp`, with no arguments; it talks over standard input and output |
| Files | `*.cryo`, language id `cryo` |
| Project root | the folder that holds `cryoconfig` |
| Settings | none are needed |

It gives diagnostics, hover, completion, signature help, definitions,
references, rename, symbols, semantic highlighting, inlay hints, quick fixes
and formatting. The compiler's fixes work in every editor. An action that only
the VS Code extension can carry out is offered nowhere else. If your editor can
watch files, the server asks it to, and so notices a source that changes
outside the editor.

Two limits can be set in the `initializationOptions`, both in milliseconds:

- `analyseWhileTypingLimit`: a project is analysed while you type if its
  analysis takes no longer than this. The default is 3000, and 0 means only
  when you save.
- `codeRunLimit`: how long a project's compile-time code may run after a save.
  The server runs none of it in an editor that does not ask you whether it may.

## Vim

The [`vim`](./vim) folder is a Vim plugin: highlighting, indentation by the
rules of `cryo fmt`, comment settings, and `:make`. It needs Vim 8 or later and
nothing else. Copy or link it into your packages:

```sh
mkdir -p ~/.vim/pack/cryo/start
cp -r tools/editors/vim ~/.vim/pack/cryo/start/cryo
```

`~/.vimrc` has to turn on `filetype plugin indent on` and `syntax on`.

In the project's folder, `:make build` builds it; `:make check %` only checks the
program that the file at hand starts. Errors and warnings go to the quickfix list, so `:copen` lists them and `:cnext` goes to
the next.

Vim has no language client of its own. With one installed as a plugin, give it
the command and the root from the table above.
