# Configuration

Options come from three places, and the first one that speaks wins:

1. **A flag you typed** — `--flat`, `--no-emojis`. Every flag that mirrors a
   config key is negatable, so it can switch something off as well as on.
2. **`tidy_imports.yaml`** at the project root, when it exists.
3. **The `tidy_imports:` block** of `pubspec.yaml`.

The two files do not merge: a standalone `tidy_imports.yaml` replaces the
pubspec block entirely. `--ignore-config` reads neither.

## In a monorepo

A package under the project with a config of its own (a `tidy_imports.yaml`
beside its `pubspec.yaml`, or a `tidy_imports:` block in it) has its files
sorted by that config, so a run from the root writes what a run inside the
package (the way melos runs it) writes. A package with no config of its own
follows the root's, and so does one whose `tidy_imports:` key is empty. Flags
you type still win over both.

- Its `ignored_files` match the path from **that package's** root
  (`/lib/skip.dart`), as they do when run inside it. The root's
  `ignored_files` still apply to every file.
- Its `include_files` match the path from that package's root too
  (`^/tool/`), and bring in its files that the root's walk leaves alone.
  A file you name, or pass to `--stdin`, gets them as a root run gives
  them, so a pre-commit hook and root CI agree on it.
- Its problems are reported like the root's, prefixed with the package
  (`Warning: packages/core: unknown option …`), and `--strict-config` refuses
  on them before anything is written. A run reads it only when it covers a
  Dart file of the package or names a file in it, so
  `tidy_imports lib/main.dart` reads none.
  `--ignore-config` reads none of them.
- Its `sort_pubspec` decides whether its own `pubspec.yaml` is sorted; a
  typed `--sort-pubspec` or `--no-sort-pubspec` still wins.
- `--doctor`, `--report` and `--remove-unused` read the root's config only.

## Every option

| Flag | Config key | Default | What it does |
|---|---|---|---|
| `-e`, `--emojis` | `emojis` | off | Emojis in the group comments |
| `--comments` / `--no-comments` | `comments` | **on** | The `// Dart imports:` group comments |
| `--blank-lines` / `--no-blank-lines` | `blank_lines` | **on** | A blank line between groups |
| `--separate-relative-imports` | `separate_relative_imports` | **on** | A blank line before relative project imports, [matching `dart format` 3.13+](lint-agreement.md#dart-format-313) |
| `--sort-exports` | `sort_exports` | off | [Sort `export` directives](output-shape.md#exports) into their own block |
| `--group-by-folder` | `group_project_by_folder` | off | [Break project imports](output-shape.md#grouping-by-folder) by folder |
| `--group-by-folder-depth=<n>` | `group_project_by_folder_depth` | `0` | Folder segments that make a group; above `0` implies `--group-by-folder` |
| `--test-imports` | `test_imports` | off | [Split test doubles](output-shape.md#test-doubles) (`fake_*`, `mock_*`) into their own group |
| — | `test_import_prefixes` | `[fake_, mock_]` | File-name prefixes that make a test double |
| — | `tiers` | `[]` | [Custom groups](output-shape.md#custom-tiers) for internal packages |
| `--flat` | `flat` | off | [One alphabetical run per section](lint-agreement.md#--flat--for-directives_ordering), for `directives_ordering` |
| `--relative-imports` | `relative_imports` | off | [Rewrite own imports as relative](lint-agreement.md#--relative-imports--for-prefer_relative_imports), for `prefer_relative_imports` |
| `--package-imports` | `package_imports` | off | [Rewrite relative imports as `package:`](lint-agreement.md#--package-imports--for-always_use_package_imports), for `always_use_package_imports` |
| `--rewrite-exports` / `--no-rewrite-exports` | `rewrite_exports` | **on** | Those two rewrite the exports `--sort-exports` moves too; off, [an export keeps its URI](lint-agreement.md#exports-kept-as-written---no-rewrite-exports) |
| `--attach-comments` | `attach_comments` | off | [A note above an import moves with it](output-shape.md#a-note-that-belongs-to-an-import) |
| `--remove-duplicates` | `remove_duplicates` | off | [Drop an import written twice](cleanup.md#--remove-duplicates) |
| `--remove-unused` | `remove_unused` | off | [Run `dart fix --code=unused_import` first](cleanup.md#--remove-unused) |
| `--sort-pubspec` | `sort_pubspec` | off | [Sort the dependency sections](cleanup.md#sorting-pubspecyaml) of `pubspec.yaml`, and of each package whose files the run covers |
| — | `include_files` | `[]` | Regexes on the project-relative path: Dart files outside the [directories scanned](getting-started.md#directories-scanned) to sort and report too |
| — | `ignored_files` | `[]` | Regexes on the project-relative path: files never sorted nor reported |
| — | `report_roots` | `[]` | [Extra entry points](import-graph.md#what-counts-as-an-entry-point) for `--report` |
| `--feature-depth=<n>` | `feature_depth` | `1` | [Folders that make a feature](import-graph.md#coupling-between-features) in `--report`, `--map`, `--place`, `--context` and `--suggest-rules`. The config key, not the flag, also orders the files of [`--deps`](import-graph.md#one-file---deps) past `--depth=1` |
| — | `shared_folder` | none | Where `--report` suggests moving [a file several features import](import-graph.md#files-in-another-features-folder), such as `lib/core`: a folder inside a `lib/`, from the project root. `\` reads as `/`, and `.` and empty segments are dropped, so `./lib/core/` is `lib/core` |
| — | `feature_notes` | `{}` | [One line `--map` prints under a feature](import-graph.md#a-map-of-the-project---map), by the feature's path from the project root as the map names it (`lib/features/cart`), read as `shared_folder` is. A line break in a note is a space. A note with no text, or for a feature the map does not show, is a warning, or an error under `--strict-config` |
| — | `forbidden_imports` | `[]` | [Imports `--report` treats as findings](import-graph.md#imports-a-rule-forbids): `from` and `to` regexes on the project-relative path. [`--suggest-rules`](import-graph.md#the-rules-a-project-already-keeps---suggest-rules) proposes them |
| — | `ignored_dependencies` | `[]` | [Dependencies `--report` never flags](import-graph.md#checking-imports-against-pubspecyaml) |

Run modes — these describe one invocation and have no config key. A run
takes one mode, and a mode refuses any option or format it does not take
with one `Error:` line, so nothing is ignored in silence:

| Flag | What it does |
|---|---|
| `--dry-run` | Say what would change; write nothing. With `--doctor` or `--suggest-rules`, only beside `--apply`; with `--setup-agent`, a run without `--apply` writes nothing anyway. `--report`, `--deps`, `--why`, `--context`, `--where`, `--find`, `--uses`, `--place`, `--affected` and `--map` write nothing anyway, and refuse it |
| `--exit-if-changed` | Exit 1 if anything is unsorted — or, with `--report`, on any finding; with `--doctor`, on a conflict, a fight or an `analysis_options.yaml` it cannot read; with `--setup-agent`, when the block of instructions is out of date. Writes nothing |
| `--diff` | With `--dry-run` or `--exit-if-changed`: print a unified diff of each file that would change, `pubspec.yaml` included under `--sort-pubspec` |
| `--doctor` | [Check the configuration against your lints](lint-agreement.md#--doctor) |
| `--apply` | With `--doctor`: write the keys it suggests. With `--suggest-rules`: add the rules to `forbidden_imports`. With `--setup-agent`: write its files. With `--dry-run` too, say what it would write |
| `--report` | [Read the import graph](import-graph.md). Writes nothing |
| `--format=<text\|mermaid\|dot\|json\|sarif\|github\|paths>` | With `--report`: the output format, `github` and `paths` aside. With `--exit-if-changed` or `--dry-run`: `github` [marks each unsorted file in the pull request](ci.md#unsorted-files-marked-in-the-pull-request). With `--affected`: `paths` prints one test per line. With any other run but `--stdin`: `json` prints [one JSON document](ci.md#json-for-scripts-and-agents) instead of the text, and `text` is the default |
| `--short` | With `--report --format=json`: [the short form of the document](import-graph.md#the-short-form---short), without the list of every file, each other list cut to 20 entries with how many there are, and with `--since` only `summary` and `since` |
| `--stdin=<path>` | Read the file at `<path>` from stdin, write it sorted to stdout, write nothing to disk — [for format on save](editors.md#format-on-save) |
| `--where <uri-or-path>` | [The file a `package:` URI names](getting-started.md#finding-a-file-and-the-import-that-reaches-it), or a path's `package:` URI, with its package. Writes nothing |
| `--from <file>` | With `--where`: read a relative URI from `<file>`, or print the import `<file>` needs to reach the path or `package:` URI. With `--find`: print the import `<file>` needs to use the name |
| `--find <name>...` | [Where each public top-level name is declared](getting-started.md#finding-where-a-name-is-declared---find), with its kind, line, the URI to import and what exports it: the project first, then the `dart:` libraries, the packages of your pubspec, and the transitive ones, marked `not in your pubspec`. Exit 1 when one is declared nowhere. Writes nothing |
| `--uses <name>` | [The files that use a public top-level name](import-graph.md#the-files-that-use-a-name---uses): those that mention it and import it from the file that declares it, directly or through a barrel, with the lines, and the tests that reach them. `<path>:<Name>` picks the file when several declare it, which is exit 1. Writes nothing |
| `--add-missing` | With a sort: [import each name `dart analyze` reports as undefined](getting-started.md#adding-the-imports-the-analyzer-finds-missing---add-missing), then sort. The first of these that declares the name decides, and only when exactly one there does: the project files (for one under the `lib/src/` of another package of the project, through the public library that exports the name), the `dart:` libraries, the packages of your pubspec. Never adds a transitive dependency, nor a dev dependency where `--report` would flag the import, as in `lib/`. Lists every other name with the reason. Runs `dart analyze` on the run's files, so the project has to resolve |
| `--place <file-name>` | [The folder for a new file](getting-started.md#where-a-new-file-goes---place), from where the project keeps the files with its suffix (`_repository`, `_page`), with each feature written `*`, and how many of them it holds. Exit 1 when no folder holds 3 of them or more and two in every three. Writes nothing |
| `--feature <folder>` | With `--place`: the full path in that feature, such as `lib/features/cart` |
| `--suggest-rules` | [The `forbidden_imports` rules the project already keeps](import-graph.md#the-rules-a-project-already-keeps---suggest-rules): each pair of layers with no import from one to the other, with the count it rests on, and the YAML that adds them. Writes nothing without `--apply` |
| `--features` | With `--suggest-rules`: pairs of features at `--feature-depth` too |
| `--move <from> <to>` | [Move a Dart file or a folder](getting-started.md#moving-a-file) and rewrite every import, export and part that points at it, then sort the files it touched. With `--dry-run` (and `--diff`), write nothing |
| `--extract <name> <to>` | [Move one top-level declaration](getting-started.md#moving-one-declaration-to-its-own-file---extract) to the new Dart file `<to>`, with the imports it uses, and fix the file it was in, the files that use it and the barrels that export it. `<path>:<Name>` picks the file when several declare it, which is exit 1. With `--dry-run` (and `--diff`), write nothing |
| `--moves <file>` | [Several moves in one run](getting-started.md#several-moves-at-once---moves), all or nothing: one `<from> <to>` pair a line (or a `--move` line `--report` prints), `#` for a comment, `-` for stdin |
| `--deps <path>...` | [One file's neighbourhood](import-graph.md#one-file---deps): the project files and packages it imports, the files that import it, the tests that reach it and its cycle. Writes nothing |
| `--depth=<n\|all>` | With `--deps`: how many steps it follows imports and importers. Default `1`; `all` goes to the end |
| `--why <from> <to>` | [The shortest chain of imports](import-graph.md#how-one-file-reaches-another---why) from a file to another file, or to any file of a folder, with the line of each step. Writes nothing |
| `--context <file>` | [The files worth reading before editing one](import-graph.md#what-to-read-before-editing-a-file---context), in order, each with its size and the reason: imports, importers, tests, then the files that changed with it in git history. Writes nothing |
| `--budget=<bytes>` | With `--context`: how many bytes to read at most, a whole number from 1. A file that does not fit in what is left is marked `cut`. Default: no limit |
| `--affected <path>...` | [The tests a change reaches](import-graph.md#the-tests-a-change-reaches---affected), each with the reason, for the changed files given as paths from the project root. Writes nothing |
| `--since=<git-ref>` | With `--affected`: read the changed files from git instead, everything since the commit `<git-ref>` and `HEAD` share, uncommitted and untracked files included. With `--report`: [only what changed](import-graph.md#what-a-change-adds---since) since that commit, the findings added, those fixed and how each feature's coupling moved; `--exit-if-changed` fails on the added ones alone |
| `--map` | [A short Markdown map of the project](import-graph.md#a-map-of-the-project---map): packages, entry points, features, the most imported files, rules, and how many cycles, dead files, forbidden imports and files no test reaches `--report` finds. Sorts nothing |
| `--write <file>` | With `--map`: put the map between its two marker lines in `<file>`, or at its end; `-` prints it. With `--exit-if-changed`, write nothing and exit 1 when that block is out of date. With `--setup-agent`: the instructions file, `AGENTS.md` by default |
| `--setup-agent` | [Set up an AI agent in one command](agents.md#all-of-it-in-one-command---setup-agent): say what it would write, and with `--apply` write it: the block of instructions in `AGENTS.md` between two marker lines, the hook that sorts each Dart file Claude Code writes in `.claude/settings.json`, and the MCP server in `.mcp.json`. Keeps what the files hold; writes nothing outside the project or through a link |
| `--mcp` | [An MCP server on stdio](ci.md#an-mcp-server---mcp), so an AI agent calls the sort, the check, `--report`, `--deps`, `--why`, `--context`, `--where`, `--find`, `--uses`, `--add-missing`, `--place`, `--map`, `--affected`, `--extract` and `--move` as tools, and can attach the `--map` Markdown as a resource. Takes no other option |
| `--ignore-config` | Ignore `tidy_imports.yaml` and the pubspec block |
| `--strict-config` | Exit 1 on a configuration problem instead of warning |
| `-v`, `--version` | Print the version |
| `-h`, `--help` | Print the help |

## The configuration block

```yaml
# pubspec.yaml
tidy_imports:
  emojis: false
  comments: true
  blank_lines: true
  separate_relative_imports: true
  sort_exports: false
  sort_pubspec: false
  group_project_by_folder: false
  group_project_by_folder_depth: 0
  test_imports: false
  test_import_prefixes: [fake_, mock_]
  flat: false
  relative_imports: false
  package_imports: false
  rewrite_exports: true
  attach_comments: false
  remove_duplicates: false
  remove_unused: false
  include_files:
    - /apps/                 # a whole folder
    - ^/scripts/seed\.dart$  # one file
  ignored_files:
    - /lib/generated/        # a whole folder
    - \.g\.dart$             # build_runner output
    - \.freezed\.dart$
  report_roots:
    - /lib/app/bootstrap\.dart
  feature_depth: 1
  shared_folder: lib/core    # where code several features import goes
  feature_notes:             # one line --map prints under each feature
    lib/features/cart: Shopping cart, checkout and coupons.
  forbidden_imports:
    - from: /domain/         # no file under domain/
      to: /data/             # imports one under data/
  ignored_dependencies:
    - flutter_native_splash
  tiers:
    - name: "Company imports:"
      pattern: "package:acme_"
```

`include_files`, `ignored_files`, `report_roots` and the `from` and `to` of a
`forbidden_imports` rule are regular expressions matched against the path
relative to the project root, leading slash included:
`/lib/src/foo.dart` — the same path positional patterns see. Write forward
slashes on every platform. A sub-package's own `ignored_files` read the path
from its root, [see above](#in-a-monorepo). A `tiers` entry with a blank
`pattern` is skipped with a warning: every import contains it. So is an empty
`test_import_prefixes` entry: every file name starts with it. So is an empty
`ignored_files`, `include_files` or `report_roots` entry: as a regex it matches
every file. So is a `forbidden_imports` rule with an empty `from` or `to`, for
the same reason. A `shared_folder` with nothing but slashes and dots names no
folder. One outside every package's `lib/` (or under a `test/`) holds files
that `lib/` cannot import, and a `lib/` itself holds every feature, so
nothing would be named: each is ignored with a warning too.

`include_files` **adds** to the
[directories scanned](getting-started.md#directories-scanned); it never
replaces or narrows them. Once set, the walk starts at the project root and
still skips links, hidden directories and a package's `build/` output. It
takes every file an entry matches, a sub-package's `tool/` or `example/` too,
which the standard walk leaves alone. So a package `include_files` brings in is
walked whole from the root, while a run inside that package checks only its
standard folders: the two runs can differ. To check a package the same way
from both, list it under the root pubspec's
[`workspace:`](getting-started.md#monorepos-and-pub-workspaces) instead.
`ignored_files` wins over it, and a positional pattern narrows the combined
set. A malformed regex stops the run before anything is written, with or
without `--strict-config`.

## The standalone file

The same options can live in `tidy_imports.yaml` at the project root — handy
for a monorepo with a shared root config — or at the root of a package
[that wants its own](#in-a-monorepo). **The options are the document**, with
no `tidy_imports:` key around them:

```yaml
# tidy_imports.yaml
emojis: false
sort_pubspec: true
ignored_files:
  - \.g\.dart$
```

For autocomplete, hover docs and typos underlined as you type, point the YAML
language server (VS Code's Red Hat YAML extension, IntelliJ / Android Studio)
at the schema with a first line:

```yaml
# yaml-language-server: $schema=https://raw.githubusercontent.com/Franklyn-R-Silva/tidy_imports/main/tidy_imports.schema.json
emojis: false
```

The schema covers the standalone file only; the `tidy_imports:` block in
`pubspec.yaml` is checked when the tool runs.

The wrapper is the pubspec shape, where the block has to be named because it
shares the file with everything else. Written in the standalone file, it used to
put every option one level below where it is read — the file parsed, configured
nothing, and the run fell back to defaults while reporting success. It is now
unwrapped and reported.

## When the configuration is wrong

Every problem with a configuration is a sentence on stderr, never silence and
never a stack trace:

```
Warning: unknown option `sort_export` in the tidy_imports configuration. Did
you mean `sort_exports`? It is being ignored.
Warning: option `emojis` expects a boolean (true or false), but the value is a
String. Using the default.
Warning: unknown key `patern` in the `tiers` entry at position 1. Did you mean
`pattern`? It is being ignored.
Warning: tidy_imports.yaml is not valid YAML — line 2, column 13: Mapping
values are not allowed here. Did you miss a colon earlier? Using the defaults.
Warning: `relative_imports` and `package_imports` are both on, and they
rewrite in opposite directions. Neither is applied — keep the one your lints
ask for (`dart run tidy_imports --doctor` says which).
Warning: `tidy_imports:` in pubspec.yaml is empty, so the defaults apply.
Indent under it the options at the top level of pubspec.yaml, where nothing
reads them: `flat`, `ignored_files`.
```

Each one keeps the run going. Pass **`--strict-config`** to exit 1 instead — it
stops before the first file is touched, which is what you want in CI, where a
warning nobody reads is the same as no warning at all.

To find out whether the configuration agrees with your *lints* — a different
question from whether it parses — run [`--doctor`](lint-agreement.md#--doctor).
