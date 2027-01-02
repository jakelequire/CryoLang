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

It gives diagnostics, hover, completion, signature help, definitions, type
definitions, implementations, references, call hierarchy, rename, symbols,
semantic highlighting, inlay hints, folding, selection ranges, quick fixes and
formatting, of a file or of selected lines. The compiler's fixes work in every editor. An action that only
the VS Code extension can carry out is offered nowhere else. If your editor can
watch files, the server asks it to, and so notices a source that changes
outside the editor.

An editor that can run a program and a test says so with `"commands":
["cryo.runProgram", "cryo.runTest"]` in the `initializationOptions`, and then
gets a code lens above `main` and above each test. `cryo.runProgram` has two
arguments: what to give `cryo build`, a project's folder or a file, and the
program that is there once it is built. `cryo.runTest` has three: the
project's folder, the test's name for `cryo test --exact`, and whether the test
also needs `--ignored`.

Two limits can be set in the `initializationOptions`, both in milliseconds:

- `analyseWhileTypingLimit`: a project is analysed while you type if its
  analysis takes no longer than this. The default is 3000, and 0 means only
  when you save.
- `codeRunLimit`: how long a project's compile-time code may run after a save.
  The server runs none of it in an editor that does not ask you whether it may.

## Vim and Neovim

The [`vim`](./vim) folder is a plugin for both: highlighting, indentation by the
rules of `cryo fmt`, comment settings, and `:make`. It needs Vim 8 or later and
nothing else. Copy or link it into your packages. For Vim:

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

For Neovim, the packages are in `~/.local/share/nvim/site`, or in
`~/AppData/Local/nvim-data/site` on Windows:

```sh
mkdir -p ~/.local/share/nvim/site/pack/cryo/start
cp -r tools/editors/vim ~/.local/share/nvim/site/pack/cryo/start/cryo
```

Neovim 0.11 or later has a language client, and the plugin tells it how to start
the server. Turn it on in `init.lua`:

```lua
vim.lsp.enable('cryo')
```

`K` then shows what is under the cursor, `grn` renames it, `gra` lists the quick
fixes, and `:lua vim.lsp.buf.format()` formats the file.

## Helix

Add what [`helix/languages.toml`](./helix/languages.toml) holds to your own
`languages.toml`, in `~/.config/helix`, or in `~/AppData/Roaming/helix` on
Windows. A project can have it in its folder `.helix` instead. `hx --health cryo` says
whether Helix finds the server.

Helix colours a file by a grammar of its own kind, and Cryo has none yet: its
files are shown in one colour. Diagnostics, hover, completion, `gd`, rename
(`space r`) and `:format` work.

## Emacs

[`emacs/cryo-mode.el`](./emacs/cryo-mode.el) is a major mode for Emacs 29.1 or later: highlighting,
indentation by the rules of `cryo fmt`, an index of the file, and the
compiler's errors in `M-x compile`. Copy it to a folder of your own, and name
that folder in `init.el`:

```elisp
(add-to-list 'load-path "~/.emacs.d/cryo")
(require 'cryo-mode)
(add-hook 'cryo-mode-hook #'eglot-ensure)
```

The last line starts the language server with each file, through Eglot, which
is part of Emacs. Without it, `M-x eglot` does so when you ask.
