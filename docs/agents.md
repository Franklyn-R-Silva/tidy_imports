# Using tidy_imports from an AI agent

An AI coding agent edits Dart files the way a person does, and makes the
mistakes tidy_imports fixes:

- it leaves the imports of a file it edited unsorted, and `--exit-if-changed`
  fails in CI after it has finished;
- it moves a file with `mv` or `git mv`, then fixes the broken imports one
  `sed` at a time, and misses a relative URI written from another folder or a
  `part of`;
- it greps for a file name to find who imports it, and deletes a file without
  checking whether anything still reaches it.

An agent only reaches for a tool its instructions name. Most projects keep
those instructions in a file the agent reads at the start of a session:
`AGENTS.md`, `CLAUDE.md`, `.cursor/rules/`, `.github/copilot-instructions.md`.
This page gives a skill to install, a block to paste there, a hook that sorts
each file the agent writes, and what each command tells the agent.

## Which one to use

| | What the agent gets | Use it when |
|---|---|---|
| [The skill](#the-skill-in-the-package) | The commands below, loaded only when a task touches Dart files | Your agent reads skills and you have Dart 3.12 or newer. It costs almost nothing in the sessions that do not touch Dart |
| [`--setup-agent`](#all-of-it-in-one-command---setup-agent) | The same commands in `AGENTS.md`, read in every session, with the sort hook and the MCP server | Your agent reads no skills, your SDK is older, or you want the hook and the server too |
| [The MCP server](#as-mcp-tools) | The same answers as tools, with its own instructions | Your agent calls tools rather than commands |

They work together: the skill and the `AGENTS.md` block give the same commands.

## The skill in the package

The package ships an [agent skill](https://dart.dev/tools/pub/package-skills).
With tidy_imports in your `dev_dependencies`, run:

```sh
dart run skills@ get
```

It asks which skills of your dependencies to install, and which agent you use
when the project has no folder of one yet. It puts `tidy-imports-dart-files` in
the folder your agent reads: `.claude/skills/` for Claude Code,
`.agents/skills/` for Codex and others. Run it again after an upgrade of
tidy_imports, for the current text.

Outside a terminal, as when the agent runs it, it cannot ask and installs
nothing. Name both:

```sh
dart run skills@ get --agent claude --skill tidy-imports-dart-files
```

`dart run skills@` needs Dart 3.12. On 3.10 or 3.11, run
`dart pub global activate skills`, then `dart pub global run skills get`.

## All of it in one command: `--setup-agent`

```sh
dart run tidy_imports --setup-agent          # what it would write
dart run tidy_imports --setup-agent --apply  # write it
```

It writes, from the folder that holds `pubspec.yaml`:

- the [block for the agent's instructions](#a-block-for-the-agents-instructions)
  into `AGENTS.md`, between two marker lines (`--write CLAUDE.md` picks
  another file). A run after an upgrade replaces the block in place, and
  leaves the rest of the file as it is;
- the [hook that sorts every file the agent writes](#sort-every-file-the-agent-writes)
  into `.claude/settings.json`;
- the [MCP server](#as-mcp-tools) into `.mcp.json`, Claude Code's project
  file.

Each one goes beside what the file already holds, and a second run changes
nothing. A hook or a server that runs tidy_imports another way, such as the
hook this page gave up to 3.0, is left as it is with a warning: delete it and
run again for the current one. So is a block pasted by hand, with no marker
lines: delete it, or put `<!-- tidy_imports:agent -->` and
`<!-- /tidy_imports:agent -->` around it, and run again.
A JSON file keeps its indent and line ending; when the rest of it would be
laid out another way too, such as a file written on one line, a warning says
so, and the diff shows it. A file that does not parse, or one outside the
project or reached through a link, is an `Error:`, and then nothing is
written. `--dry-run` with `--apply` writes nothing either, and
`--format=json` puts each file and its diff in `changed`.

`--setup-agent --exit-if-changed` writes nothing and fails when the block is
out of date, after an upgrade added a flag, so CI can say so.

## A block for the agent's instructions

Paste it into the instructions file, under its own heading, or let
`--setup-agent` write it:

```markdown
## Dart imports (tidy_imports)

- After editing Dart files, run `dart run tidy_imports <the files you changed>`.
- To move or rename a Dart file or a folder, run
  `dart run tidy_imports --move <from> <to>`. For several at once, write one
  `<from> <to>` pair a line in a file and run `--moves <file>`.
  Never use `mv` or `git mv`: they leave every import of the file broken.
  Add `--dry-run --diff` to see what it would change first.
- To move one class, function or other top-level declaration to a new file, run
  `dart run tidy_imports --extract <Name> <to>`. Do not cut and paste it: every
  import of it would need a fix by hand.
- To see what a Dart file imports and what imports it, run
  `dart run tidy_imports --deps <file>`. Do not grep for it.
- To see how one file reaches another file or folder, such as the chain behind
  a forbidden import, run `dart run tidy_imports --why <from> <to>`.
- Before editing a Dart file you do not know, run
  `dart run tidy_imports --context <file> --budget=60000` and read the files it
  lists, in order, but those marked `cut` or `binary`.
- To run the tests your change reaches, run
  `dart run tidy_imports --affected --since=HEAD --format=paths | xargs -r dart test`
  (`flutter test` in a Flutter app). `--since=HEAD` reads your uncommitted
  changes from git, moved and deleted files included; a list of paths cannot
  name a file that is gone, and then no test runs. Once you have committed,
  use the branch base instead, such as `--since=origin/main`.
- To write an import of a project file, run
  `dart run tidy_imports --where <file> --from <the file you are editing>` and
  use the line it prints.
- To find where a class, function or other top-level name is declared, in the
  project, in `dart:` or in a dependency (run `dart pub get` first), and the
  import that reaches it, run
  `dart run tidy_imports --find <Name> --from <the file you are editing>`.
  Do not grep for it, or guess the `package:` URI.
- Before you rename or change a class, function or other top-level name, run
  `dart run tidy_imports --uses <Name>` for the files that use it and the tests
  that reach them. Do not grep for it. If several files declare it, it lists them: pick
  one with `--uses <path>:<Name>`.
- When the analyzer says a name is undefined, run
  `dart run tidy_imports --add-missing <the files you changed>`. It imports
  each name that one project file, `dart:` library or dependency declares, and
  lists the rest with the reason: fix those by hand.
- Before creating a Dart file, run
  `dart run tidy_imports --place <file name> --feature <its feature folder>`
  and put it where it says. If it exits 1, the layout has no clear answer:
  ask.
- Before deleting a Dart file, run `dart run tidy_imports --report`. Delete it
  only if it is listed under the files no entry point reaches.
- Before you finish, run `dart run tidy_imports --report --since=HEAD`
  (`--since=origin/main` once you have committed) and fix each import cycle,
  forbidden import or dead file it says your change added.
- `dart run tidy_imports --exit-if-changed` must pass before you finish.
- Add `--format=json` to any of these for one JSON document instead of text.
```

Every path is from the folder that holds `pubspec.yaml`, where the commands
run.

`dart run tidy_imports --map --write AGENTS.md` adds a
[short map of the project](import-graph.md#a-map-of-the-project---map) to the
same file, between two marker lines: packages, entry points, features and the
most imported files. Add `--exit-if-changed` in CI to fail when it is out of
date.

## As MCP tools

An agent that speaks the Model Context Protocol can call tidy_imports as
tools instead of through a shell: `sort_imports`, `check_imports`,
`import_report`, `file_deps`, `why`, `context`, `where`, `find_name`, `uses`,
`add_missing_imports`, `place_file`, `project_map`, `affected_tests`,
`extract_declaration` and `move_files`.
The server tells the agent when to call each one, in the `instructions` of
its `initialize` answer. A client that passes them to the model, as Claude
Code does, needs no block in `AGENTS.md`; the block is for agents that run
commands, and for clients that drop the `instructions`. In Claude Code:

```sh
claude mcp add tidy_imports -- dart run tidy_imports --mcp
```

In VS Code, put it in `.vscode/mcp.json`. Its key is `servers`, not the
`mcpServers` of Cursor and Claude Code, and each server needs a `type`:

```json
{
  "servers": {
    "tidy_imports": {
      "type": "stdio",
      "command": "dart",
      "args": ["run", "tidy_imports", "--mcp"]
    }
  }
}
```

The server works on the project in the folder it starts in. In a git worktree
of that repository, or when that folder has no `pubspec.yaml` (the root of some
monorepos), the agent passes `root` to every tool: the project's folder, the
one with its `pubspec.yaml`, absolute or from the folder the server started in.
Without it, `sort_imports` would sort the main checkout's file and leave the
worktree's as it is. For a pub workspace, that is the workspace's root: a call
inside one member sees only that member. Each answer names the folder it is
about, and [any other folder is refused](ci.md#another-folder-root).

The `mcpServers` form, and what each tool runs, are in
[an MCP server](ci.md#an-mcp-server---mcp). `--setup-agent` writes it into
Claude Code's `.mcp.json`; Cursor's `.cursor/mcp.json` and VS Code's file are
yours to add.

### Attach the project map

The server also offers the [project map](import-graph.md#a-map-of-the-project---map)
as an MCP resource, `tidy-imports://map`, which you attach without waiting for
the agent to call `project_map`:

- **Claude Code**: type `@` and pick it from the list, or write
  `@tidy_imports:tidy-imports://map` in the prompt. The part before the first
  `:` is the server's name in your config. With `claude -p` the mention stays
  plain text.
- **VS Code**: **Add Context** > **MCP Resources** in the chat, or
  **MCP: Browse Resources** in the Command Palette to open it.

Another client attaches it its own way, if it supports resources. The map is
made again on each read, so attach it again after a large change.

## Sort every file the agent writes

A hook runs a command after each tool call, so the agent never has to
remember the first line of the block. In Claude Code, put it in
`.claude/settings.json`, or let `--setup-agent` add it there:

```json
{
  "hooks": {
    "PostToolUse": [
      {
        "matcher": "Edit|Write",
        "hooks": [
          {
            "type": "command",
            "command": "f=$(jq -r '.tool_input.file_path'); case \"$f\" in *.dart) d=$f; until [ \"$d\" = \"$(dirname \"$d\")\" ]; do d=$(dirname \"$d\"); grep -Eqs '^[[:space:]]+tidy_imports:' \"$d/pubspec.yaml\" && cd \"$d\" && exec dart run tidy_imports \"$f\"; done ;; esac; exit 0"
          }
        ]
      }
    ]
  }
}
```

The hook reads the path of the file from the tool call (it needs `jq`). For a
Dart file, it walks up from the file to the nearest `pubspec.yaml` that lists
tidy_imports (an indented `tidy_imports:` line, as under `dev_dependencies:`)
and sorts the file from that folder. So it works wherever the agent was
started, a monorepo root with no `pubspec.yaml` included, and in a pub
workspace where only the root lists tidy_imports it runs from the root, which
sorts a member's file as that member. A file with no such `pubspec.yaml` above
it, or one tidy_imports leaves alone, such as a generated file, passes with
exit 0 and is not sorted. Any agent that runs a command after it writes a
file can run the same one. An editor's format on save does the same for the
files a person writes: see [format on save](editors.md#format-on-save).

## What each command tells the agent

| Command | What it answers | When to trust it |
|---|---|---|
| `dart run tidy_imports <files>` | Sorts the imports of those files and writes them | Always. It rewrites only the directives at the top of a file and the notes beside them, and leaves generated files alone |
| `--exit-if-changed` | Exits 1 and names each file that needs sorting. `--diff` prints the fix | Always: it is the CI check |
| [`--move <from> <to>`](getting-started.md#moving-a-file) | Moves the file, or a folder and all it holds, and rewrites every import, export and `part` that points at it, and the moved files' own relative ones. `--moves <file>` makes many moves in one all-or-nothing run | It never writes over a file, and refuses before it writes anything. `--move` and [`--moves`](getting-started.md#several-moves-at-once---moves) refuse a move that would add an import cycle, break a `forbidden_imports` rule or cross into another package |
| [`--extract <name> <to>`](getting-started.md#moving-one-declaration-to-its-own-file---extract) | Moves one top-level declaration to a new file with the imports it uses, and fixes the file it was in, the files that use it and the barrels that export it | It never guesses which declaration you mean: with several files that declare the name it exits 1 and lists them. It refuses, before it writes anything, what would not compile as far as the text shows, such as a private name it shares with its file. It reads no types, so run `dart analyze` after it |
| [`--deps <file>`](import-graph.md#one-file---deps) | What the file imports, what imports it, the tests that reach it, its cycle. `--depth=all` goes to the end | It reads the resolved graph, so relative imports, workspace members and `part`s count. It cannot see a file loaded by reflection or by code generation |
| [`--why <from> <to>`](import-graph.md#how-one-file-reaches-another---why) | The shortest chain of imports from a file to another file or to a folder, with the line of each step | It walks the same graph as `--deps`, and exits 0 when there is no chain. Only one chain: cut it, then ask again |
| [`--context <file>`](import-graph.md#what-to-read-before-editing-a-file---context) | The files worth reading before editing the file, in order, each with its size and the reason: its imports, its importers, the tests that reach it, then the files that changed with it in git history. `--budget=<bytes>` marks as `cut` what does not fit | The import tiers read the graph `--deps` reads. The order is a simple ranking, not a proof that a file matters. `changed with it` is a habit of the history, with its count beside it: it needs a clone that is not shallow |
| [`--affected <path>...`](import-graph.md#the-tests-a-change-reaches---affected) | The tests that reach the changed files, each with the reason. `--since=<git-ref>` reads the changed files from git, `--format=paths` prints one test a line | It walks the same graph as `--deps`. A file that is not Dart, such as `pubspec.yaml`, selects every test of its package. It cannot see a test that reaches a file by reflection or by code generation |
| [`--where <uri-or-path>`](getting-started.md#finding-a-file-and-the-import-that-reaches-it) | The file a `package:` URI names, or a path's `package:` URI. With `--from <file>`, the import line that file needs, in the form the project writes | Always. It resolves URIs the way `--move` rewrites them, workspace members included |
| [`--find <name>...`](getting-started.md#finding-where-a-name-is-declared---find) | Where each public top-level name is declared, in the project, `dart:` or a dependency, with its kind and line, the public URI to import, and with `--from <file>` the import line that file needs | It reads the text, not the types: it finds where `User` is declared, never which `User` a line of code means, and all of them when several files declare one. A part's names are its library's. It does not read members of a class. Dependencies need `dart pub get`, and only their public libraries are read, never `src/` |
| [`--uses <name>`](import-graph.md#the-files-that-use-a-name---uses) | The files that mention a public top-level name and import it from the file that declares it, directly or through a barrel, with the lines, and the tests that reach them | As "files that mention the name", not as exact references: it reads the text, so it misses a use through an extension member, a `typedef` alias or a `dynamic` call, and counts anything else of the same name in those files, such as a local variable or a method. It never guesses which file you mean: with several that declare the name it exits 1 and lists them |
| [`--add-missing [<files>]`](getting-started.md#adding-the-imports-the-analyzer-finds-missing---add-missing) | Runs `dart analyze`, imports the file that declares each undefined name, or, for one under the `lib/src/` of another package of the project, the public library that exports it, and sorts. Lists each name it did not add, with the reason and the candidates | The analyzer says what is missing, so it never adds an import to a file that compiles. It adds one only when exactly one project file declares the name, else exactly one `dart:` library, else exactly one package of your pubspec; a name several declare, one only a transitive package declares, one only a dev dependency declares for a file under `lib/`, one under the `lib/src/` of another package that no public library of it exports, or an extension member is left to the agent. The project has to resolve (`dart pub get`) |
| [`--place <file-name>`](getting-started.md#where-a-new-file-goes---place) | The folder for a new file, from where the project keeps the files with its suffix (`_repository`, `_page`), and how many of them are there. `--feature <folder>` gives the full path | Only as far as its count: it is the project's habit, not a rule. It answers only when one folder holds 3 of those files or more and two in every three, and exits 1 otherwise. `lib/features/<name>/` needs `feature_depth: 2` |
| [`--report`](import-graph.md) | Import cycles, with the [cheapest cut](import-graph.md#findings) of each one between features, imports a `forbidden_imports` rule forbids, files no entry point reaches, dependencies nothing imports, and the [files no test reaches](import-graph.md#files-no-test-reaches). [`--since=<git-ref>`](import-graph.md#what-a-change-adds---since) says only what a change added and fixed, and how it moved each feature's coupling, which is information and not a finding | Cycles and forbidden imports: always. Files no entry point reaches: read them before deleting, since build_runner, reflection and dynamic loading are invisible to it, see [what counts as an entry point](import-graph.md#what-counts-as-an-entry-point). A dependency nothing imports may be a font, a code generator or a plugin used without an import. A file a test reaches may still be untested |
| [`--suggest-rules`](import-graph.md#the-rules-a-project-already-keeps---suggest-rules) | The `forbidden_imports` rules the project already keeps: each pair of layers, such as `domain` and `data`, with no import from one to the other, how many files that rests on, and the YAML to paste. `--features` adds pairs of features, `--apply` writes the rules into the config | The count is exact, tests included. The rule is a habit of the project, not a decision someone made: ask before `--apply`, since each rule fails `--report --exit-if-changed` from then on when an import breaks it |
| [`--map`](import-graph.md#a-map-of-the-project---map) | A short Markdown map of the project, with the main public names of each feature and the line `feature_notes` in the config gives it. `--write AGENTS.md` keeps it between two marker lines in that file | Always. Its Health line counts cycles, dead files, forbidden imports and files no test reaches; `--report` has the details |
| [`--format=json`](ci.md#json-for-scripts-and-agents) | One JSON document on stdout instead of the text, with the same exit code | Always. Read it instead of the text, whose wording changes between releases |

All of them but the sort, `--move`, `--extract`, `--add-missing`,
`--suggest-rules --apply` and `--map --write` write nothing.
