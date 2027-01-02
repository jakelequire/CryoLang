# Cryo Analyzer

Language support for [Cryo](https://github.com/jakelequire/CryoLang) in
Visual Studio Code: syntax highlighting, and the Cryo language server
(`cryolsp`) for diagnostics, navigation and editing.

## Requirements

The extension runs the language server that ships with Cryo. Install Cryo
first:

- Linux: `curl -fsSL https://cryolang.org/install.sh | bash`
- Windows (PowerShell): `irm https://cryolang.org/install.ps1 | iex`

or download an archive from the
[releases](https://github.com/jakelequire/CryoLang/releases). The installers
put `cryo` and `cryolsp` on your `PATH`, which is where the extension finds
the server. Use a server from the same release as the extension: the
extension warns when the two differ.

## Features

- **Diagnostics** as you type, with the compiler's full report one click
  away (the "Show full diagnostic" lens and quick fix).
- **Hover** with types and documentation. On a type, `Shift+Alt+M` lists
  its method signatures too.
- **Go to definition**, **go to type definition**, **go to implementations**,
  **find references**, **highlight** of a name's uses, including into and
  inside the standard library.
- **Rename** of locals, functions, types, fields, methods and modules, in
  every program of the project, its tests too. A trait's method is renamed in
  every implementation, and a module's file and folder get the new name with
  it. Files that have the name and could not be read are listed in a warning.
- **Completion** of names, import paths and the members of any value, typed a
  moment ago or not, and **signature help**.
- **Inlay hints** for inferred types, **semantic highlighting**, and
  **document and workspace symbols**.
- **Format Document**: the layout `cryo fmt` gives a file, and **Format
  Selection** the same for the selected statements.
- **Show Call Hierarchy**: what calls a function, and what it calls.
- **Folding** of blocks, comments, imports and `// #region` to
  `// #endregion`, and **Expand Selection** along the code: a name, the call
  it is in, the statement, the block.
- **Run** above a program's `main` and **Run test** above each test.
- `cryo build`, `cryo test` and `cryo check` as **tasks**, with their errors in
  Problems.
- **`cryoconfig`** files: colours, completion of sections, keys and values, and
  what each is for when you point at it.
- Code under a `![target(...)]` for another OS is dimmed.
- Cryo code blocks are highlighted in the Markdown preview.

## Building, testing and running

**Run** above `main` builds the program and starts it in a terminal, where it
can read what you type. **Run test** above a test runs that one, also when it
is marked `![ignore]`. Neither is shown in a program built for another machine.

**Terminal: Run Task** offers `build` and `test` for the project of the open file
and for the folder you have open, and a `check` of the open file. An error
or a warning that one of them prints is listed in Problems, for files that are
not open too, until you change the file or build the project again. Closing the
terminal, or `Ctrl+C` in it, stops the build and the tests it started.

A task of your own, in `.vscode/tasks.json`:

```json
{
  "type": "cryo",
  "command": "build",
  "project": "apps/server",
  "arguments": ["--release"],
  "group": { "kind": "build", "isDefault": true }
}
```

`command` is `build`, `test` or `check`. `project` is the project's directory,
from the folder you have open, and `file` the file to check, or to build on its
own. The `cryo` that runs is the one that belongs to the language server: the
one beside it, or the one on `PATH`.

## How analysis runs

The server analyses a whole project, standard library included, the way the
compiler builds it. A project is the nearest `cryoconfig` above a file; a
file under none is analysed on its own.

Each project is analysed when its first file is opened and again whenever
one of its files is saved or changes on disk. A project whose analysis
takes at most 3 seconds is also analysed while you type, each time you
pause for 0.4 seconds; a slower one only when you save, since its analysis
would describe text you have already typed past. Most example programs and
libraries of a few dozen modules analyse in about two seconds; a project
that links the compiler takes six seconds or more. The server times each analysis
that runs to the end, so a project's mode follows how long it takes on
your machine. Until an analysis finishes, questions are answered from the
last one, with positions carried over to the text you have typed since.

A line you have not finished, a block you have not closed or an import of a
module that is not there yet leaves the rest of the file, and of the project,
answering. The errors shown are those a build gives. To answer the rest, the
server closes what is open where the indentation says it ends, and reads on
without the line that is wrong. While there is a syntax error, nothing is said
of errors of another kind, as in a build.

## What a macro call becomes

With the cursor on the name of a macro, as in `guard!(...)`, the lightbulb
offers **Show what `guard!` becomes**. It opens the code the compiler puts in
place of the call, beside your file. **Cryo: Show What the Macro Call Becomes**
does the same from anywhere in the call. It is the text `cryo expand` prints
for the call.

A macro with an `#if` or a `#for` becomes what code that runs while compiling
decides, so for a call of one the editor has to be allowed to run that code.

## Code that runs while compiling

What a call such as `#table()`, an `#if` or an `#error` comes to is known
only once its code has run. The editor runs none of a project's code until
you allow it. The first time you save a file of a project that has such code,
the editor asks whether to run it. If you allow it, the code runs after each
save, in a process of its own, and its errors are shown with the others. They
stay, moved along with their lines, until the next save.

The code has 5 seconds in all after each save. Code still running then is
stopped, the editor says which call it was, and what the last whole run found
stays. A build has no such limit. Code run to show what a macro
call becomes has the same 5 seconds.

The answer holds for the folder you have open, and is kept by the editor on
this computer, never in the project: a project you download cannot allow
itself. **Cryo: Choose Whether Compile-Time Code Runs on Save** changes it.
Allow it only for a project you trust, as you would before building it.

## Settings

A change holds at once: the language server is started again with it.

| Setting | Default | What it does |
| --- | --- | --- |
| `cryo.languageServer.enabled` | `true` | Run the language server. |
| `cryo.languageServer.path` | `""` | The `cryolsp` binary to run, when it is not the one found on `PATH` or in `$CRYO_HOME/bin`. |
| `cryo.languageServer.debug` | `false` | Log the compiler's work at debug level, to the "CryoLSP" output channel or the log file. |
| `cryo.languageServer.logFile` | `""` | Write the server's log to this file instead of the output channel. |
| `cryo.languageServer.analyseWhileTypingLimit` | empty (3000) | Analyse a project while you type when its analysis takes at most this many milliseconds; `0` analyses only on save. |
| `cryo.languageServer.codeRunLimit` | empty (5000) | How long a project's compile-time code may run after each save, in milliseconds, once you have allowed it; `0` gives it any time. |

## The status bar

**CryoLSP** in the status bar turns while the open file's project is analysed
and has a tick once it is. A warning sign means the project could not be
analysed; point at it for the reason, such as a mistake in the `cryoconfig`.
For a file that this build leaves out, such as one for another system, it reads
**Not compiled on Windows**, and names the line that leaves it out when you
point at it. The whole file is dimmed, and nothing in it is analysed.
It also says which server runs: its version with the commit, when it was built
and where it is.

When a newer server is put in place of the running one, the extension starts
it by itself. On Windows, where a running program cannot be replaced, it runs a
copy of a server that belongs to a source tree of Cryo, so a build is never
in its way.

## Commands

- **Cryo: Restart Language Server**, **Cryo: Shutdown Language Server**
- **Cryo: Rebuild Language Server**: in a source tree of Cryo, `make lsp` in a
  terminal, and a restart once the new server is in place.
- **Cryo: Show Output**: the server's log.
- **Cryo: Choose Whether Compile-Time Code Runs on Save**: for the folder the
  open file is in.
- **Cryo: Toggle Method Signatures in Hover** (`Shift+Alt+M`)

## Licence

Apache License 2.0, the same as Cryo. See `LICENSE`.
