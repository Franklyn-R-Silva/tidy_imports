<h1 align="center">
  <img src="https://raw.githubusercontent.com/Franklyn-R-Silva/tidy_imports/main/screenshots/banner.png" alt="tidy_imports" width="860">
</h1>

<p align="center">
  <a href="https://pub.dev/packages/tidy_imports"><img src="https://img.shields.io/pub/v/tidy_imports" alt="pub version"></a>
  <a href="https://pub.dev/packages/tidy_imports/score"><img src="https://img.shields.io/pub/points/tidy_imports?label=pub%20points&color=brightgreen" alt="pub points"></a>
  <a href="https://pub.dev/packages/tidy_imports/score"><img src="https://img.shields.io/pub/likes/tidy_imports" alt="likes"></a>
  <a href="https://dart.dev"><img src="https://img.shields.io/badge/Dart-%3E%3D3.0.0-blue" alt="Dart SDK"></a>
  <a href="https://github.com/Franklyn-R-Silva/tidy_imports/actions/workflows/test.yml"><img src="https://github.com/Franklyn-R-Silva/tidy_imports/actions/workflows/test.yml/badge.svg" alt="CI"></a>
  <a href="https://scorecard.dev/viewer/?uri=github.com/Franklyn-R-Silva/tidy_imports"><img src="https://api.scorecard.dev/projects/github.com/Franklyn-R-Silva/tidy_imports/badge" alt="OpenSSF Scorecard"></a>
  <a href="https://www.bestpractices.dev/projects/17138"><img src="https://www.bestpractices.dev/projects/17138/badge" alt="OpenSSF Best Practices"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-yellow.svg" alt="License: MIT"></a>
</p>

**Sort and group the imports of every Dart and Flutter file with one command,
in the order `dart format` and your lints expect, and fail CI or a commit when
they drift.**

```sh
dart pub add dev:tidy_imports      # or: flutter pub add dev:tidy_imports
dart run tidy_imports
```

<p align="center">
  <img src="https://raw.githubusercontent.com/Franklyn-R-Silva/tidy_imports/main/screenshots/demo.gif" alt="Running dart run tidy_imports in a terminal: the import block of a Flutter file is sorted and grouped in place" width="720">
</p>

Spiritual successor to [import_sorter](https://github.com/fluttercommunity/import_sorter),
rebuilt for Dart 3+ with the same default output, plus bug fixes, new flags,
custom import tiers, `pubspec.yaml` sorting and monorepo support —
[switching](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/migrating-from-import_sorter.md)
is a dependency swap.

<p align="center">
  <a href="#quick-start">Quick start</a> ·
  <a href="#agree-with-your-lints">Lints</a> ·
  <a href="#see-your-architecture">Import graph</a> ·
  <a href="#ci">CI</a> ·
  <a href="#faq">FAQ</a> ·
  <a href="https://github.com/Franklyn-R-Silva/tidy_imports/tree/main/docs">Documentation</a> ·
  <a href="https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/CHANGELOG.md">Changelog</a>
</p>

## Features

- **Sorted and grouped, the same way on every machine** — Dart, Flutter,
  packages, your own project, each under a label. One command;
  `--exit-if-changed` holds the line in CI.
- **Agrees with your toolchain instead of fighting it** — writes the blank line
  `dart format` 3.13+ writes, and [`--doctor`](#agree-with-your-lints) reads your
  `analysis_options.yaml` to tell you which options your lints need.
- **Every lint's shape** — `--flat` for `directives_ordering`,
  `--relative-imports` for `prefer_relative_imports`, `--package-imports` for
  `always_use_package_imports`.
- **A picture of your architecture** — [`--report`](#see-your-architecture)
  finds import cycles, dead files and coupling between features, checks the
  boundaries you set in `forbidden_imports`, names the files that live in
  another feature's folder with the `--move` that fixes each, and draws it all
  as Mermaid, DOT or JSON, or hands the findings to GitHub code scanning as
  SARIF. `--since=origin/main` says only what a pull request adds, so a
  codebase with old findings can still fail CI on new ones.
- **One file's neighbours** — [`--deps`](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/import-graph.md#one-file---deps)
  lists what a file imports, what imports it and the tests that reach it,
  from the resolved graph rather than a grep.
- **How one file reaches another** — [`--why`](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/import-graph.md#how-one-file-reaches-another---why)
  prints the shortest chain of imports from a file to another file or folder,
  with the line to cut for a forbidden import or a cycle.
- **What to read before an edit** — [`--context`](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/import-graph.md#what-to-read-before-editing-a-file---context)
  ranks the files worth reading before you change one, within a budget of
  bytes: its imports, its importers, its tests, and the files git history
  shows changing with it, such as `.arb` files and goldens.
- **Where a name lives** — [`--find`](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/getting-started.md#finding-where-a-name-is-declared---find)
  names the file that declares a class, mixin, enum, extension, typedef,
  function or variable, the barrel that exports it, and the import line to
  paste, without the misses and false hits of a grep.
- **What uses a name** — [`--uses`](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/import-graph.md#the-files-that-use-a-name---uses)
  lists the files that import a class or a function and mention it, with the
  lines, and the tests that reach them.
- **The imports you forgot** — [`--add-missing`](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/getting-started.md#adding-the-imports-the-analyzer-finds-missing---add-missing)
  asks `dart analyze` which names are undefined and imports the one project
  file that declares each, so an agent fixes them all in one run instead of
  one at a time.
- **Where a new file goes** — [`--place`](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/getting-started.md#where-a-new-file-goes---place)
  suggests the folder for `cart_repository.dart` from where the project keeps
  its other `*_repository.dart` files, with the count the answer rests on, and
  says so when the layout has no clear answer.
- **The tests a change reaches** — [`--affected`](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/import-graph.md#the-tests-a-change-reaches---affected)
  names the tests that reach the files you changed, or the files changed
  since a git ref, each with the reason, so CI and agents run those instead of
  the whole suite.
- **A map for whoever reads the code next** — [`--map`](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/import-graph.md#a-map-of-the-project---map)
  writes a short Markdown outline of the project (packages, entry points,
  features with their main public names and a line from your config, the
  files to start from) into `AGENTS.md` or `CLAUDE.md`, and
  `--exit-if-changed` keeps it current in CI.
- **Move a file, keep its imports** — [`--move`](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/getting-started.md#moving-a-file)
  moves a Dart file or a folder and rewrites every import, export and part
  that points at it, as your editor does on rename, for a `git mv`, a script
  or an agent. `--moves` makes many moves in one all-or-nothing run.
- **Split a file, keep its imports** — [`--extract`](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/getting-started.md#moving-one-declaration-to-its-own-file---extract)
  moves one class or function to a file of its own with the imports it uses,
  and fixes every file that used it and every barrel that exported it.
- **Your `pubspec.yaml`, checked against your imports** — dependencies nothing
  imports, dev dependencies your `lib/` quietly ships, and dependencies only
  your tests use.
- **Safe on real files** — wrapped `show` clauses, conditional imports,
  `// ignore:` pragmas, trailing comments, imports inside strings or `/* */`:
  every shape that broke a line-based sorter has a test here.
- **Nothing destructive by default** — removing duplicates or unused imports,
  sorting exports or `pubspec.yaml`: all opt-in, all reported.

## Quick start

```sh
dart pub add dev:tidy_imports      # or: flutter pub add dev:tidy_imports
dart run tidy_imports
```

It belongs in `dev_dependencies` — a tool you run over your source, never one
your app imports:

```yaml
dev_dependencies:
  tidy_imports: ^3.1.0
```

### Before

```dart
import 'package:provider/provider.dart';
import 'widgets/user_card.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:my_app/services/api_client.dart';
import 'package:intl/intl.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'models/user.dart';
```

### After

```dart
// Dart imports:
import 'dart:async';
import 'dart:convert';

// Flutter imports:
import 'package:flutter/material.dart';

// Package imports:
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

// Project imports:
import 'package:my_app/services/api_client.dart';

import 'models/user.dart';
import 'widgets/user_card.dart';
```

Only the directives move. Nothing below them is touched, and nothing is deleted
unless you ask.

Then `dart run tidy_imports --doctor` checks the setup against
[your lints](#agree-with-your-lints) (`--apply` writes what it suggests), and
`dart run tidy_imports --exit-if-changed` in [CI or pre-commit](#ci) keeps the
imports sorted.

## Why tidy_imports?

Nothing in Dart decides what order the imports go in, so they end up in the
order they were typed — an order that gets re-argued in every review, and that
turns two people adding an import to the same file into a merge conflict.
`tidy_imports` picks the rule and applies it identically everywhere, so the list
stops being anybody's decision.

It fills the one gap the Dart toolchain leaves:

| | What ships with Dart | What `tidy_imports` adds |
|---|---|---|
| `dart format` | Whitespace; since 3.13 a blank line between import sections — but it never *reorders* a directive | Orders them, and writes the same blank lines the formatter does |
| Lints | *Report* `directives_ordering`, `prefer_relative_imports`, `always_use_package_imports` | *Fix* them — and `--doctor` says which ones you have on |
| `dart fix` | Removes an unused import | Runs it under `--remove-unused`, then tidies the gap in the same pass |
| — | Nothing groups, labels, or looks at the graph | Group labels, custom tiers, cycles, dead files, coupling, a dependency audit |

### When something else is enough

| You want | Enough on its own | `tidy_imports` adds |
|---|---|---|
| The `directives_ordering` order, once | `dart fix --apply --code=directives_ordering` | Labelled groups with Flutter and your own package set apart — or, under `--flat`, the lint's order plus a check that fails CI (`dart fix --dry-run` exits `0` either way) |
| The file in front of you tidied | Your editor's *Organize Imports*: the lint's order, unused imports dropped | The whole project in one command, with the same result in CI and pre-commit |
| import_sorter's output | import_sorter, last released as 4.6.0 in May 2021 | The same default output, still maintained, plus what the [migration guide](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/migrating-from-import_sorter.md#what-changed) lists |

If the lint's order is all you want and your editor already organizes on save,
you may not need another tool. `tidy_imports` earns its place when one order has
to hold across a team and its CI, when you want the grouped, labelled layout, or
when you want to know what the import graph says.

## Usage

```sh
dart run tidy_imports                      # sort every Dart file in the project
dart run tidy_imports "lib/features/"      # only what matches a regex
dart run tidy_imports --dry-run            # say what would change, write nothing
dart run tidy_imports --exit-if-changed    # CI: fail if anything is unsorted
dart run tidy_imports --doctor             # which options your lints want
dart run tidy_imports --report             # what the imports say about the project
```

Run it from the folder that holds `pubspec.yaml`. Positional arguments are
regular expressions matched against the path from the project root
(`/lib/main.dart`), written with forward slashes on every platform; one that
names an existing file matches that file alone.
→ [Getting started](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/getting-started.md)

## Agree with your lints

Three lints read your imports too, and a sorter that writes what a lint reports
makes the two tools undo each other forever. `--doctor` reads
`analysis_options.yaml` — following its `include:` chain — and says what your
configuration needs:

```
$ dart run tidy_imports --doctor
┏━━ Checking the tidy_imports configuration against analysis_options.yaml
┃  Lints that read imports: directives_ordering, always_use_package_imports
┃  ✖ `directives_ordering` (from analysis_options.yaml) wants one
┃    alphabetical run per section, and the grouped output breaks it […]
┃      → flat: true, sort_exports: true
┃  ! `always_use_package_imports` (from analysis_options.yaml) is on.
┃    `package_imports` rewrites the relative imports under lib/ into the
┃    `package:` form it asks for.
┃      → package_imports: true, relative_imports: false
┗━━ ✖ 1 fight, 1 suggestion
```

`--doctor --apply` writes those keys into your config — keeping its comments and
line endings — and `--doctor --exit-if-changed` fails CI while a fight, or two
lints that contradict each other, is left standing, or while
`analysis_options.yaml` cannot be read.

| Lint | Option |
|---|---|
| `directives_ordering` | `--flat --sort-exports` |
| `prefer_relative_imports` | `--relative-imports` |
| `always_use_package_imports` | `--package-imports` |

→ [Agreeing with your lints](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/lint-agreement.md)

## See your architecture

The directives `tidy_imports` reads on every run *are* your dependency graph.
`--report` says what it shows — and writes nothing. Here, on a small app:

```
$ dart run tidy_imports --report --feature-depth=2
┏━━ Reading the import graph of 9 files
┃  ✖ 2 groups of files that import each other:
┃     lib/core/api_client.dart → lib/core/session.dart → lib/core/api_client.dart
┃     lib/features/cart/cart_page.dart → lib/features/home/home_page.dart → lib/features/cart/cart_page.dart
┃     cheapest cut: lib/features/cart → lib/features/home (1 import, against 1 the other way)
┃       lib/features/cart/cart_page.dart:3
┃  ! 1 file no entry point reaches:
┃     lib/features/home/legacy_banner.dart
┃     (build_runner, reflection and dynamic loading are invisible here — read before deleting)
┃  ! 1 dependency in pubspec.yaml nothing imports:
┃     intl
┃     (a font, a code generator or a platform plugin is used without an import — keep it with ignored_dependencies)
┃  ✖ 1 package imported under lib/, bin/ or hook/ but declared only in dev_dependencies:
┃     mocktail — lib/features/home/home_page.dart
┃     (it builds here, where dev dependencies resolve; nobody who depends on this package can — move it to dependencies)
┃  […]
┗━━ • 4 findings, 1 warning
```

`--format=mermaid` turns the same graph into a diagram GitHub draws in a README
or a pull request — features boxed, cycles in red, dead files dashed
([its text](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/import-graph.md#mermaid)):

<p align="center">
  <img src="https://raw.githubusercontent.com/Franklyn-R-Silva/tidy_imports/main/screenshots/import_graph.png" alt="The --format=mermaid diagram of the small app: features boxed, the two import cycles in red, legacy_banner.dart dashed as unreachable" width="860">
</p>

`--format=dot` feeds Graphviz, `--format=json` your own tooling, and
`--format=sarif` GitHub code scanning.
A boundary such as "`domain/` does not import `data/`" is a rule, and every
import that breaks it a finding:

```yaml
tidy_imports:
  forbidden_imports:
    - from: /domain/
      to: /data/
```

`--suggest-rules` writes down the ones the project already keeps: each pair of
layers (`data`, `domain`, `presentation`, …) with no import between them, and
`--apply` adds them to the config.
`--report --exit-if-changed` fails CI on any finding; add
`--since=origin/main` to fail only on the findings a pull request adds.
→ [The import graph](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/import-graph.md)

## Configuration

Every option is a flag and a key in a `tidy_imports:` block of `pubspec.yaml`
(or a standalone `tidy_imports.yaml`), except the lists, which are keys only. A
flag you type wins over the file, in either direction — every one is negatable.

```yaml
tidy_imports:
  flat: true
  sort_exports: true
  package_imports: true
  include_files:
    - /apps/
  ignored_files:
    - /lib/generated/
  tiers:
    - name: "Company imports:"
      pattern: "package:acme_"
```

A misspelled option, a value of the wrong type or a file that does not parse is
a warning naming the key — never silence — and `--strict-config` makes it fatal.

### Options

| Flag | What it does |
|---|---|
| `--flat` | One alphabetical run per section, for `directives_ordering` |
| `--relative-imports` | Own imports under `lib/` as relative paths, for `prefer_relative_imports` |
| `--package-imports` | Relative imports under `lib/` as `package:`, for `always_use_package_imports` |
| `--sort-exports` | `export` directives in a block of their own |
| `--no-rewrite-exports` | With the two rewrites above, sort the exports but keep each URI as written (rewritten by default) |
| `--group-by-folder`, `--group-by-folder-depth=<n>` | Break the Project group by folder |
| `--test-imports` | `fake_*` / `mock_*` files in a group of their own |
| `--attach-comments` | A note above an import moves with it |
| `--remove-duplicates` | Drop an import written twice |
| `--remove-unused` | Run `dart fix --code=unused_import` first |
| `--add-missing` | Import the project file that declares each name `dart analyze` reports as undefined, when exactly one does, or the public library that exports it from another package's `lib/src/` |
| `--sort-pubspec` | Sort the dependency sections of `pubspec.yaml`, and of each package whose files the run covers |
| `-e`, `--emojis` · `--no-comments` · `--no-blank-lines` | Shape the labels and spacing |
| `--no-separate-relative-imports` | Drop the blank line `dart format` 3.13+ writes (on by default) |
| `--doctor` · `--apply` | Check the config against your lints · write the fixes |
| `--suggest-rules` · `--features` · `--apply` | The `forbidden_imports` rules the project already keeps, between layers · and features · written into the config |
| `--report` · `--format` · `--feature-depth` | Read the import graph · as text, Mermaid, DOT, JSON or SARIF · feature size |
| `--report --format=json --short` | The report's JSON at a size an agent can read: no list of every file, and each other list cut to 20 entries, with how many there are |
| `--report --since=<git-ref>` | Only what changed since a git ref: the findings added, which alone fail `--exit-if-changed`, those fixed, and how each feature's coupling moved |
| `--dry-run` · `--exit-if-changed` · `--diff` | Write nothing · fail when something would change (`--format=github` marks each file in the pull request) · show the change as a diff |
| `--format=json` | Any run but `--stdin`: [one JSON document](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/ci.md#json-for-scripts-and-agents) on stdout instead of the text, for a script or an agent |
| `--stdin=<path>` | Sort the file read from stdin to stdout, for an editor's format on save |
| `--where <uri-or-path>` · `--from <file>` | The file a `package:` URI names, or a path's `package:` URI · the import `<file>` needs to reach it |
| `--find <name>...` · `--from <file>` | The file that declares a public top-level name, its line and the files that export it · the import `<file>` needs to use it |
| `--uses <name>` | The files that mention a top-level name and import it from the file that declares it, with the lines, and the tests that reach them (`<path>:<Name>` when several files declare it) |
| `--place <file-name>` · `--feature <folder>` | The folder for a new file, from where the project keeps the files with its suffix · the full path in that feature |
| `--move <from> <to>` · `--moves <file>` | Move a Dart file or a folder and rewrite every import, export and part that points at it · many moves in one run, one pair a line |
| `--extract <name> <to>` | Move one top-level declaration to a new file, with the imports it uses, and fix the files that use it and the barrels that export it (`<path>:<Name>` when several files declare it) |
| `--deps <path>...` · `--depth` | What a file imports, what imports it and the tests that reach it · how many steps out (`all` to the end) |
| `--why <from> <to>` | The shortest chain of imports from a file to another file or a folder, with the line of each step |
| `--context <file>` · `--budget=<bytes>` | The files worth reading before editing one, in order, with the reason for each · how many bytes to read at most |
| `--affected <path>...` · `--since=<git-ref>` | The tests that reach the changed files · the files changed since a git ref (`--format=paths` for `xargs`) |
| `--map` · `--write <file>` | A short Markdown map of the project · kept between two marker lines in a file |
| `--setup-agent` · `--apply` | What it would write to [set up an AI agent](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/agents.md#all-of-it-in-one-command---setup-agent): the instructions in `AGENTS.md`, the sort hook, the MCP server · write it |
| `--mcp` | An [MCP server](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/ci.md#an-mcp-server---mcp), so an AI agent calls these modes as tools, and is told when to call each; the `--map` Markdown is a resource too |
| `--ignore-config` · `--strict-config` | Skip the config · fail on a config problem |
| `-h`, `--help` · `-v`, `--version` | Show the help · the version |

The lists, with no flag:

| Key | What it holds |
|---|---|
| `include_files` · `ignored_files` | Regexes on the path from the project root: files outside the scanned folders to sort too · files never sorted nor reported |
| `tiers` · `test_import_prefixes` | Groups of your own, between Package and Project imports · the file-name prefixes `--test-imports` looks for |
| `report_roots` · `forbidden_imports` · `ignored_dependencies` · `shared_folder` | For `--report`: extra entry points · imports that are a finding · dependencies it never flags · where code several features import goes |
| `feature_notes` | For `--map`: one line describing each feature, by its path (`lib/features/cart: Shopping cart and checkout.`) |

→ [Every flag and config key](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/configuration.md)

## CI

```yaml
# .github/workflows/imports.yml
name: imports
on: [push, pull_request]
jobs:
  imports:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7
      - uses: dart-lang/setup-dart@v1   # Flutter app: subosito/flutter-action@v2
      - run: dart pub get                # Flutter app: flutter pub get
      - run: dart run tidy_imports --exit-if-changed           # imports are sorted
      - run: dart run tidy_imports --doctor --exit-if-changed  # config agrees with the lints
      - run: dart run tidy_imports --report --exit-if-changed  # no cycles, dead files, dev-only imports
```

Every check reads the whole project and names **every** problem before exiting
`1`, so one run shows everything to fix. Every user error is one line on stderr,
never a stack trace. Add `--format=github` to the sort check and GitHub marks
each unsorted file in the pull request; `--report --format=sarif` sends the
findings to code scanning. A script or an AI agent adds `--format=json` to a
sort, a check, `--move`, `--extract`, `--doctor`, `--deps`, `--why`, `--context`, `--where`, `--find`, `--uses`, `--place`, `--affected`, `--map`, `--setup-agent` or `--suggest-rules`, and reads [one JSON document](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/ci.md#json-for-scripts-and-agents)
instead of the text.

```yaml
# .pre-commit-config.yaml
repos:
  - repo: https://github.com/Franklyn-R-Silva/tidy_imports
    rev: 'v3.1.0'
    hooks:
      - id: dart-import-sorter      # sorts the staged Dart files
```

The hook runs `dart run tidy_imports` with the `dart` on your `PATH`, so
`tidy_imports` has to be in the project's `dev_dependencies`.

→ [CI, exit codes, pull request annotations, and the import graph in your job summary](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/ci.md)

## Documentation

| | |
|---|---|
| [Getting started](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/getting-started.md) | Installing, running, choosing files, moving a file, what is on by default |
| [Configuration](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/configuration.md) | Every flag and config key, the standalone file, diagnostics |
| [Shaping the output](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/output-shape.md) | Groups, custom tiers, exports, folders, test doubles |
| [Agreeing with your lints](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/lint-agreement.md) | `--doctor`, `--flat`, relative and package imports, `dart format` |
| [Cleaning up](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/cleanup.md) | Duplicates, unused imports, `pubspec.yaml` |
| [The import graph](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/import-graph.md) | Cycles, forbidden imports, dead files, dependencies, coupling, Mermaid / DOT / JSON / SARIF |
| [Tricky imports](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/tricky-imports.md) | Multi-line, conditional and commented directives |
| [CI](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/ci.md) | GitHub Actions, exit codes, JSON for scripts and agents, pull request annotations, pre-commit |
| [Editors, git hooks and melos](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/editors.md) | VS Code, format on save, Android Studio / IntelliJ, lefthook, melos |
| [Using it from an AI agent](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/agents.md) | An agent skill to install, a block for `AGENTS.md` / `CLAUDE.md`, a Claude Code hook, what each command tells the agent |
| [Using it as a library](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/library-api.md) | The pure functions behind the CLI |

**How right its answers are:** the [accuracy numbers](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/architecture.md#accuracy) check the graph's imports and `--affected` on four public projects, and compare an agent with and without the MCP server.

**With an AI assistant:** these docs are indexed on [Context7](https://context7.com/franklyn-r-silva/tidy_imports) as `/franklyn-r-silva/tidy_imports`, so an agent with the Context7 MCP (Claude Code, Cursor, VS Code) answers from the current docs instead of guessing flags. Without it, point the agent at [`llms.txt`](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/llms.txt). To have the agent *use* tidy_imports while it works, install the skill the package ships with `dart run skills@ get` (Dart 3.12 or newer): the agent loads it only when a task touches Dart files. Use `--setup-agent` instead for an agent that reads no skills or an older SDK, or to get the sort hook and the MCP server too, and `--mcp` alone for an agent that calls tools rather than commands. See [using it from an AI agent](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/agents.md).

## Coming from import_sorter

The default output is the same — same groups, same labels, same order — so
switching is a dependency swap and a renamed config block. The first run adds
one line import_sorter never wrote: the blank line `dart format` 3.13+ puts
between your `package:` imports and the relative ones.
→ [What changed, and how to switch](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/migrating-from-import_sorter.md)

## FAQ

### How do I sort imports in a Dart or Flutter project?

`dart pub add dev:tidy_imports`, then `dart run tidy_imports` from the folder
that holds `pubspec.yaml`. Every Dart file in `lib/`, `test/`, `bin/` and the
other [standard folders](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/getting-started.md#directories-scanned)
is sorted in place; `--dry-run` shows what would change first.

### What replaces import_sorter?

`tidy_imports` writes the same default output, so switching is a dependency swap
and renaming the `import_sorter:` config block to `tidy_imports:` —
[how to switch](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/migrating-from-import_sorter.md).

### How do I fix `directives_ordering` warnings?

"Sort directive sections alphabetically", "Place 'dart:' imports before other
imports", "Specify exports in a separate section after all imports": the lint
wants one alphabetical run per section, which the grouped layout breaks. Run
with `--flat --sort-exports`, or let `dart run tidy_imports --doctor --apply`
write `flat: true` and `sort_exports: true` into your config.

### Why do `dart format` and my import sorter keep undoing each other?

Since Dart 3.13 the formatter puts a blank line between `package:` and relative
imports, in packages at language 3.13 or later. `tidy_imports` writes that line too, by default, so the two agree —
[details](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/lint-agreement.md#dart-format-313).

### How do I fail CI or a commit when imports are unsorted?

`dart run tidy_imports --exit-if-changed` writes nothing, names every unsorted
file and exits `1`. For pre-commit, the `dart-import-sorter` hook shown under
[CI](#ci) sorts the staged files, and pre-commit fails the commit when it
changes one.

### How do I skip generated files like `*.g.dart`?

Files that open with
[the header](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/getting-started.md#directories-scanned)
build_runner, mockito, flutter_rust_bridge or Pigeon writes are skipped
already, and so are the files `flutter gen-l10n` writes when the package has an
`l10n.yaml` (`app_localizations.dart` and one per locale, by default). A
`*.g.dart` or `*.freezed.dart` part has no imports to sort. For any other
generator, list its files as regular expressions under `ignored_files`:

```yaml
tidy_imports:
  ignored_files:
    - /lib/generated/     # intl_utils
    - \.pb\w*\.dart$      # protoc
```

### How do I move a Dart file without breaking its imports?

`dart run tidy_imports --move lib/old.dart lib/core/old.dart` moves it and
rewrites every import, export and part that points at it, in the form each was
written: relative stays relative, `package:` stays `package:`. `<from>` can be
a folder, and `--moves moves.txt` makes many moves at once, all or nothing.
Add `--dry-run --diff` to see the change first —
[details](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/getting-started.md#moving-a-file).

### Does it remove unused imports?

Only when asked: `--remove-unused` runs `dart fix --apply --code=unused_import`
first, then sorts. By default nothing is deleted.

### Relative imports or `package:` imports?

Whichever your lints ask for: `--relative-imports` for
`prefer_relative_imports`, `--package-imports` for `always_use_package_imports`.
Both rewrite only your own package's imports, and only under `lib/`.

### Does it work in a monorepo or a pub workspace?

Packages under `packages/` and those the root pubspec's `workspace:` lists are
scanned on their own, each through the standard folders under its own root, as
a run inside it would be; a missing `pubspec.lock` is fine, and `include_files`
adds folders kept anywhere else, walked whole from the root —
[details](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/getting-started.md#monorepos-and-pub-workspaces).
Each file is sorted as the package of the nearest `pubspec.yaml` above it, so
inside `packages/core/` a `package:core/…` import is a Project import. A
package with its own `tidy_imports.yaml` or `tidy_imports:` block is sorted by
it, even from the root. `--sort-pubspec` sorts the pubspec of each package
whose files the run covers too.

## Contributing

Pull requests are welcome — see [CONTRIBUTING.md](CONTRIBUTING.md) for the dev
setup, the commit format and the release process.
Start with a
[`good first issue`](https://github.com/Franklyn-R-Silva/tidy_imports/labels/good%20first%20issue);
questions go to
[Discussions Q&A](https://github.com/Franklyn-R-Silva/tidy_imports/discussions/categories/q-a).
[Code of Conduct](CODE_OF_CONDUCT.md) · [Security Policy](SECURITY.md) ·
[Changelog](CHANGELOG.md)

## Credits

Built on the original work by [@gleich](https://github.com/gleich) and the
contributors of [import_sorter](https://github.com/fluttercommunity/import_sorter).

## License

[MIT](LICENSE) © Franklyn R. Silva
