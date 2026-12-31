# The import graph

`tidy_imports` already parses every directive in your project on every run.
Those directives *are* a dependency graph — `--report` says what it shows. It
sorts nothing and writes nothing. Here, on a small app:

```sh
dart run tidy_imports --report --feature-depth=2
```

```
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
┃  Most imported:
┃     4  lib/core/theme.dart
┃     3  lib/core/api_client.dart
┃     2  lib/core/session.dart
┃     2  lib/features/cart/cart_page.dart
┃     2  lib/features/home/home_page.dart
┃  Imports the most:
┃     3  lib/features/cart/cart_page.dart
┃     3  lib/features/home/home_page.dart
┃     2  lib/features/auth/login_page.dart
┃     2  lib/main.dart
┃     1  lib/core/api_client.dart
┃  2 files no test reaches:
┃     lib/features/home/legacy_banner.dart
┃     lib/main.dart
┃     (a file a test reaches may still be untested — dart test --coverage measures coverage)
┃  Features at feature_depth 2 — files, imports in and out, instability, files no test reaches:
┃     lib                   1 file   in   0  out   2  I 1.00  untested   1
┃     lib/core              3 files  in   7  out   0  I 0.00  untested   0
┃     lib/features/auth     1 file   in   1  out   2  I 0.67  untested   0
┃     lib/features/cart     1 file   in   1  out   3  I 0.75  untested   0
┃     lib/features/home     2 files  in   2  out   4  I 0.67  untested   1
┃  Strongest coupling:
┃     lib/features/auth → lib/core  (2 imports)
┃     lib/features/cart → lib/core  (2 imports)
┃     lib/features/home → lib/core  (2 imports)
┃     lib → lib/core  (1 import)
┃     lib → lib/features/home  (1 import)
┃     (+3 more — --format=json lists them all)
┗━━ • 4 findings, 1 warning
```

Cycles, [forbidden imports](#imports-a-rule-forbids), dead files and dev-only
imports are **findings** — they fail
`--exit-if-changed`. An unused or a test-only dependency is a **warning**: said,
never failed on, since a font or a plugin is used without an import and a
test-only one costs consumers a download, not a build. So is a
[file in another feature's folder](#files-in-another-features-folder). The rest
is information.

## Findings

**Files that import each other.** Dart allows import cycles, so nothing in the
toolchain points them out — but two files in a cycle cannot be read, tested or
moved apart independently. Each group is drawn as a walk along imports that
really exist; when the group is larger than the shortest loop through it, the
rest is counted (`+2 more in this group`).

When a group crosses [features](#metrics) at `--feature-depth`, the report also
says where to start: of the directions from one feature to another inside the
group, the **cheapest cut** is the one with the fewest directives, listed with
file and line. In a tie, an import from a folder into one below it, such as
`lib/app.dart` exporting `src/a.dart`, loses to the import back up; after that,
the first by name wins. Only directives between files of the group count.

Between two features, removing the listed directives ends the cycle across them.
When the group has more features, a cycle can remain through the others, even
one with the same files: the line says so, and you run the report again after
the cut. A direction with an import in a generated file, such as
`injection.config.dart`, is never the cut, since build_runner would write it
back. A cycle inside one feature, or one with generated code in every direction,
names no cut.

**Files no entry point reaches.** Not an unused *import* — a whole file that no
entry point can get to through any chain of `import`, `export` or `part`. That
sees through a dead barrel to the files it exports, and through a pair of dead
files that only import each other.

### Imports a rule forbids

A boundary your team keeps in code review — "`domain/` does not import
`data/`", "a feature does not import another feature", "`lib/` does not import
test helpers" — can be a rule instead:

```yaml
tidy_imports:
  forbidden_imports:
    - from: /domain/
      to: /data/
    - from: ^/lib/features/auth/
      to: ^/lib/features/(?!auth/)
    - from: ^/lib/
      to: ^/test/
```

Every import whose file matches `from` and whose target matches `to` is a
finding:

```
┃  ✖ 1 import breaks a forbidden_imports rule:
┃     lib/domain/user.dart → lib/data/user_dto.dart
```

Both are regular expressions on the project-relative path with a leading
slash (`/lib/domain/user.dart`), the path
[`ignored_files`](configuration.md#the-configuration-block) sees. `import`,
`export` and `part` all count, as everywhere in the graph, and only project
files are in it: a rule cannot forbid a package. A rule cannot refer back to
what `from` matched, so "no feature imports another" is one rule per feature,
as the `auth` one above; a rule with a back-reference (`\1`, `\k<name>`) is
skipped with a warning, since Dart would read it as another character, and the
JSON Schema rejects it. A malformed pattern stops the run with an error, and an
entry without both keys is skipped with a warning. So is one with an empty
`from` or `to`: as a regex it matches every file.

### The rules a project already keeps: `--suggest-rules`

Most boundaries are kept by habit before anyone writes them down, and a habit
breaks the first time someone in a hurry, or an agent, crosses it.
`--suggest-rules` reads the graph and proposes the rules the project already
keeps:

```
$ dart run tidy_imports --suggest-rules
┏━━ Reading the import graph for the boundaries it keeps
┃  /domain/ → /data/
┃     0 imports from 14 files in /domain/ to 9 files in /data/
┃  /domain/ → /presentation/
┃     0 imports from 14 files in /domain/ to 11 files in /presentation/
┗━━ • 2 rules the project already keeps

Add to the tidy_imports: block of pubspec.yaml — or run again with --apply:

tidy_imports:
  forbidden_imports:
    - from: '/domain/'
      to: '/data/'
    - from: '/domain/'
      to: '/presentation/'
```

A layer is a folder named `data`, `domain`, `presentation`, `application`,
`infrastructure`, `ui` or `bloc`, wherever it sits: `/domain/` is
`lib/domain/` and every `lib/features/<name>/domain/` alike. A pair is
suggested when no import goes from the first to the second today, and:

- each holds 3 files under `lib/` or more: two small folders that never
  import each other may only not have needed to yet;
- they share no file, so `presentation/` and a `bloc/` inside it are no pair;
- the config has no rule with that `from` and `to` already.

The imports counted are those the rule would check, tests and tools included,
so no suggestion is broken the day it is written: a test that imports across
two layers keeps that pair out. `--features` adds pairs of features at
`--feature-depth`, `^/lib/features/auth/` → `^/lib/features/cart/`, leaving
out a folder that holds other features (the `lib/` of `main.dart`), whose
pattern would match them all. n features make up to n² rules, so it is off by
default.

Nothing is written without `--apply`, which adds the rules at the end of the
`forbidden_imports` list, or opens one, in `tidy_imports.yaml` or the pubspec
block, keeping comments and line endings, as [`--doctor
--apply`](lint-agreement.md#--doctor) does. A list in flow style
(`forbidden_imports: []`) is not edited: the run prints the YAML to paste
instead. `--apply --dry-run` says what it would write, and `--format=json`
lists the rules in `rules`.

### Files in another feature's folder

A widget written in `lib/features/cart/` because cart needed it first, that
only checkout imports now; or one that `home`, `cart` and `checkout` all
import, shared code stored inside one feature. Moving it meant fixing its
imports by hand, so nobody did. [`--move`](getting-started.md#moving-a-file)
does that part, and the report says which file to move and where:

```
┃  ! 2 files live in another feature's code:
┃     lib/features/cart/promo_banner.dart   only checkout uses it
┃       dart run tidy_imports --move lib/features/cart/promo_banner.dart lib/features/checkout/promo_banner.dart
┃     lib/features/home/price_text.dart     cart, checkout and home use it
┃       dart run tidy_imports --move lib/features/home/price_text.dart lib/core/price_text.dart
```

A feature is a folder at [`feature_depth`](#coupling-between-features), so
the common `lib/features/<name>/` layout needs `feature_depth: 2`. Two rules,
both warnings:

- **Belongs elsewhere.** No file of its own feature imports it, and files of
  exactly one other feature do. The command moves it to the same path under
  that feature.
- **Shared.** Files of two or more other features import it. With
  `shared_folder: lib/core` in the config, the command moves it to the same
  path under that folder, and files already there are left alone. Without
  the key, the file is only named.

When a file already sits at that path, or an earlier line of the report moves
another file there, the file is only named too: `--move` never writes over a
file. So is a file whose path there is outside its own `lib/`, such as a
workspace member's file and the root's `shared_folder`: the move would break
the member's imports.

Only importers inside a feature of the file's own `lib/` count: a test,
`lib/main.dart` or another file directly in `lib/` uses a file wherever it
is, and another package uses it as that package's API. There is no minimum
number of importers. Never named: entry points (and so a library package's
public files), files outside every feature, generated files, `ignored_files`,
a barrel that only exports, and a file whose move would add an import a
[`forbidden_imports`](#imports-a-rule-forbids) rule forbids. A part stays with
its owner, which imports it from its own feature. A file that owns parts, such
as a freezed or json_serializable model, is named, and `--move` takes the
parts in its folder along. One with a part in another folder is never named:
`--move` would leave that part behind.

A file that imports files of two or more other features of its own package,
such as a router or a DI file, wires features together. The shared folder
and other packages do not count as features here. Such a file says nothing
about where they belong, so it is left out: a page that only the router
imports stays where it is, and one that the router and a single page of
another feature import belongs to that page's feature. In the file's own
feature, such an importer still keeps the file there.

Nor is a file in an import cycle with files of the folder it would move into.
Two pages in two features that import each other are each the other's only
user, and moving either one does not break the cycle. The cycle is the
finding to fix, and the report names it already.

### Checking imports against `pubspec.yaml`

**A dependency nothing imports** — a warning. Declared under `dependencies:` and named by
no `import`, `export` or `part` anywhere in the package — tests included, so a
package used only by the tests is not reported here — it is the test-only
warning below. SDK entries
(`flutter: {sdk: flutter}`) and `cupertino_icons` are never reported.

**A dev dependency shipped from `lib/`, `bin/` or `hook/`.** It builds in your own
package, where dev dependencies resolve — which is exactly what makes it easy
to miss. Pub never resolves a package's dev dependencies for the packages that
depend on it, so nobody who depends on yours can build it. Move it to
`dependencies`. In an app (`publish_to: none` or a `lib/main.dart`) only
`lib/` counts: nobody depends on an app, so its `bin/` and `hook/` may use dev
dependencies, but a Flutter release build leaves dev-dependency plugins out.

**A dependency only tests and tools import** — a warning, the mirror case.
Declared under `dependencies:` and imported only from `test/`, `tool/`,
`example/`, `benchmark/` or `integration_test/`. Every package that depends on
yours downloads and resolves it for nothing, and its version constraint narrows
their solve. Move it to `dev_dependencies`. An app (`publish_to: none` or a
`lib/main.dart`) is not checked for it — nobody depends on an app. A package
also imported from anywhere else — `lib/`, `bin/`, `hook/`, `web/`, a top-level
`src/` — is a real dependency; one imported from nowhere is reported unused
instead. The same entries are exempt as for an unused one.

Build hooks under `hook/` run for every package that depends on yours, so they
count as shipped code too. With `flutter: generate: true`, `intl` is never
reported unused: `flutter gen-l10n` writes the code that imports it, into
`lib/l10n/` by default, and a checkout where it has not run yet has none.

A font, a code generator or a platform plugin is used without a Dart import, so
the check cannot see it being used. Keep those out with:

```yaml
tidy_imports:
  ignored_dependencies:
    - flutter_native_splash
```

A directory with a pubspec of its own — a sub-package under `packages/`, one
the root pubspec's `workspace:` lists or `include_files` brings in, one nested
in a folder the run walks (`src/server/`, `test/fixtures/app/`), an
`example/` app — answers to that pubspec,
not this one. A package imported but
declared nowhere is left to the analyzer's `depend_on_referenced_packages`,
which already reports it with a fix.

### What counts as an entry point

Anything you can run or publish, so it is unreferenced by definition:

- `lib/main.dart`, and every `lib/main_*.dart` flavour
- any file under `lib/` that declares a top-level `main()`, indented or not,
  or after a `/* */` on its line (`/* legacy */ void main()`,
  `*/ void main()`);
  a `main()` inside a class or function body does not count, nor does a
  `main();` call that `dart format` puts on a line of its own
- every file outside `lib/` — tests, `bin/`, `tool/`, `example/`, `web/`,
  `benchmark/`, `hook/`
- for a **library** — no `publish_to: none`, no `lib/main.dart` — every file
  outside `lib/src/`: pub convention makes that the public surface consumers
  import
- `lib/<your_package>.dart`, the Flutter plugin registrant, and whatever you
  list under `report_roots`:

```yaml
tidy_imports:
  report_roots:
    - /lib/app/bootstrap\.dart   # regex on the project-relative path
```

A generated `.g.dart` is reached through the `part` directive of its owner, so
it is only ever listed alongside a dead owner.

## Metrics

**Most imported** and **imports the most** are fan-in and fan-out: how many
project files depend on a file, and how many it depends on. The first list is
where a change ripples furthest; the second is where a file knows too much.

### Files no test reaches

A file under `lib/` that no file under a `test/` or `integration_test/` gets to,
through any chain of `import`, `export` or `part`. A change to it passes CI
without a test running, so it is where to add one first. It is
[`--affected`](#the-tests-a-change-reaches---affected) read the other way, and
the test folders of every package count, an `example/` app's included. The
text lists the first ten; `--format=json` lists them all under `untested`.

It is information, never a finding: many projects rightly leave some files
untested, so it does not fail `--exit-if-changed`, and `--since` does not
compare it.

- **Reached is not tested.** The list is a lower bound on what lacks tests, not
  coverage: a test that imports a file may check nothing in it. For coverage,
  use `dart test --coverage`.
- **A file reached only through `main.dart` counts as reached.** One
  integration test that starts the app reaches almost everything, and leaves
  the list almost empty.
- Generated files, those that open with the header a generator writes or that
  `flutter gen-l10n` writes for an `l10n.yaml`, and `ignored_files` are not
  listed.

### Coupling between features

A **feature** is a folder under `lib/`, cut to `feature_depth` folders —
`lib/src/` is looked through, so `lib/src/auth/` and `lib/auth/` both count as
`auth`. For each feature the report counts the imports reaching in from other
features (Ca) and going out to them (Ce), and its **instability**,
Ce / (Ca + Ce):

- `0.00` — everything leans on it and it leans on nothing: a core. Change it
  with care.
- `1.00` — it leans on others and nothing leans on it: a leaf, free to change.

A core that depends on a feature, or two features that lean on each other, is
the coupling worth a second look. **Untested** counts the feature's
[files no test reaches](#files-no-test-reaches). **Strongest coupling** lists the five heaviest
pairs, and says how many more `--format=json` lists.

The common `lib/features/<name>/` layout wants `feature_depth: 2` — at the
default of 1 all of it is one feature called `features`, and the report says so
when a single folder holds most of `lib/`:

```sh
dart run tidy_imports --report --feature-depth=2
```

## Formats

`--format` prints the graph for somewhere other than a terminal. Only the
artifact goes to stdout; warnings go to stderr, so a redirect captures exactly
the file. `--exit-if-changed` keeps its exit code in every format.
`--report --format=json` is the document below: the one every run prints
[for scripts and agents](ci.md#json-for-scripts-and-agents), with the
report's keys added.

| Format | For | Draws |
|---|---|---|
| `text` (default) | You, in a terminal | Findings and metrics |
| `mermaid` | A README, an issue, a pull request — GitHub draws it inline | Files under `lib/`, boxed by feature |
| `dot` | `dot -Tsvg`, for a graph too big for Mermaid | The same drawing, features as clusters |
| `json` | Tooling, dashboards, your own checks | Everything, with a `schemaVersion` |
| `sarif` | GitHub code scanning, or any SARIF viewer | The findings, one result each |

### Mermaid

```sh
dart run tidy_imports --report --format=mermaid --feature-depth=2
```

Paste the output into a ` ```mermaid ` block and GitHub renders it. Edges inside
an import cycle or [forbidden by a rule](#imports-a-rule-forbids) are red,
unreachable files are dashed:

<!-- The README shows this diagram as screenshots/import_graph.png (pub.dev does not
     render Mermaid): re-render it with tool/import_graph.html when this block changes. -->
```mermaid
flowchart LR
  subgraph f0["lib"]
    n7["main.dart"]
  end
  subgraph f1["lib/core"]
    n0["api_client.dart"]
    n1["session.dart"]
    n2["theme.dart"]
  end
  subgraph f2["lib/features/auth"]
    n3["login_page.dart"]
  end
  subgraph f3["lib/features/cart"]
    n4["cart_page.dart"]
  end
  subgraph f4["lib/features/home"]
    n5["home_page.dart"]
    n6["legacy_banner.dart"]
  end
  n0 --> n1
  n1 --> n0
  n3 --> n0
  n3 --> n2
  n4 --> n0
  n4 --> n1
  n4 --> n5
  n5 --> n2
  n5 --> n3
  n5 --> n4
  n6 --> n2
  n7 --> n2
  n7 --> n5
  linkStyle 0,1,6,9 stroke:#d33,stroke-width:2px
  classDef dead stroke-dasharray:4 4,color:#888
  class n6 dead
```

Ids follow path order, so the same graph always prints the same text and a diff
of two reports shows exactly what changed. Mermaid stops drawing past 500
edges or 50,000 characters (long paths reach that first) — the run warns you
on stderr; narrow it with a pattern (`"lib/features/auth/"`) or switch to DOT.

Tests, tools and examples are left out of the drawing, since they would bury
the architecture — but they still count as importers, so a file only a test
uses is not drawn as dead.

### DOT

```sh
dart run tidy_imports --report --format=dot > imports.dot
dot -Tsvg imports.dot -o imports.svg
```

### JSON

```sh
dart run tidy_imports --report --format=json > imports.json
```

```jsonc
{
  "schemaVersion": 1,
  "tool": "tidy_imports",
  "version": "3.1.0",
  "mode": "report",
  "ok": true,           // false when the run exits 1
  "changed": [],
  "package": "shop",
  "featureDepth": 1,
  "summary": { "files": 12, "cycles": 1, "unreachable": 1, "forbidden": 1, "devOnly": 1 },
  "files": [
    {
      "path": "lib/core/api_client.dart",
      "library": true,
      "feature": "lib/core",
      "imports": ["lib/core/session.dart"],
      "importedBy": 3,
      "reachable": true,
      "cycle": 0          // index into "cycles", or null
    }
  ],
  "cycles": [["lib/core/api_client.dart", "lib/core/session.dart"]],
  "cuts": [null],         // the cheapest cut of each cycle, at its index; null when it names none, or
                          // { "from": "lib/home", "to": "lib/cart", "directives": [{ "path": "lib/home/home_page.dart", "line": 4 }] }
  "unreachable": ["lib/features/home/legacy_banner.dart"],
  "forbidden": [{ "from": "lib/features/home/home_page.dart", "to": "lib/features/auth/login_page.dart" }],
  "misplaced": [{
    "path": "lib/features/cart/promo_banner.dart",
    "rule": "elsewhere",           // or "shared"
    "suggestedPath": "lib/features/checkout/promo_banner.dart",  // null: shared with no shared_folder, the path is taken, or outside its lib/
    "importers": ["lib/features/checkout/checkout_page.dart"]
  }],
  "untested": ["lib/features/home/legacy_banner.dart", "lib/main.dart"],  // files no test reaches
  "metrics": {
    "mostImported":  [{ "path": "lib/core/theme.dart", "count": 4 }],
    "mostImporting": [{ "path": "lib/features/home/home_page.dart", "count": 3 }],
    "features": [{ "name": "lib/core", "files": 3, "afferent": 7, "efferent": 0, "instability": 0.0, "untested": 0 }],
    "coupling": [{ "from": "lib/features/auth", "to": "lib/core", "edges": 2 }]
  },
  "dependencies": {
    "unused": ["intl"],
    "devOnly": [{ "package": "mocktail", "files": ["lib/features/home/home_page.dart"] }],
    "testOnly": [{ "package": "fake_async", "files": ["test/cart_test.dart"] }]
  },
  "warnings": [],
  "errors": []
}
```

`summary` counts the lists of the same names, `devOnly` the packages of
`dependencies.devOnly`: the numbers to
[chart over time](ci.md#the-metrics-over-time).

`schemaVersion` changes only when a field changes meaning or goes away; a new
field is not a new version. `tool`, `version`, `mode`, `ok`, `changed`,
`warnings` and `errors` are [the keys every run has](ci.md#json-for-scripts-and-agents).
A refused run, or one that cannot read the graph, still prints the document,
with `ok: false`, the sentence in `errors` and none of the report's keys.

#### The short form: `--short`

The document grows with the project: 630 KB at 2,000 files, more than half of
it `files`. `--short` prints one an AI agent can read, and is what the MCP tool
[`import_report`](ci.md#an-mcp-server---mcp) answers with:

```sh
dart run tidy_imports --report --format=json --short
```

- `files`, one entry for each file, is left out.
- Every other list of the report is cut to 20 entries, inside another list or
  under `metrics` and `since` too. A cut list has its key plus `LeftOut` right
  after it: how many entries are `shown`, the `total`, and what gives the
  `rest`.
- A group of `cycles` is cut to 20 files too, the first by path. `sizes` in
  `cyclesLeftOut` is then how many files each group shown has. A pattern keeps
  the whole group a matching file is in, so that file may not be among the 20.
- With [`--since`](#what-a-change-adds---since), only `summary`, whose
  counts include the findings the project already had, and `since` are left.

```jsonc
"unreachable": ["lib/a.dart", "lib/b.dart"],  // … 20 of them
"unreachableLeftOut": {
  "shown": 20,
  "total": 75,
  "rest": "\"full\": true in import_report, or --report --format=json without --short, lists them all"
}
```

A file that is not in a cut list may still be in the rest. Ask about it by its
path, `--report --format=json --short "lib/a.dart"`, or leave `--short` out.
For a cycle of more than 20 files, only the second lists every file in it.

### SARIF

```sh
dart run tidy_imports --report --format=sarif > tidy_imports.sarif
```

A [SARIF 2.1.0](https://docs.oasis-open.org/sarif/sarif/v2.1.0/sarif-v2.1.0.html)
log of the [findings](#findings), each result under one of five rules:
`import-cycle` (an error, whose message names the [cheapest cut](#findings)),
`forbidden-import` (an error, on the importing
file), `unreachable-file` (a warning), `dev-only-import` (an error) and
`misplaced-file` (a note, one per [file in another feature's
folder](#files-in-another-features-folder)). Unused and test-only dependencies
are warnings and stay out of it. [CI](ci.md#findings-in-code-scanning) uploads it to GitHub
code scanning.

> **Windows PowerShell 5.1** writes `>` redirects as UTF-16. Use
> `| Out-File -Encoding utf8 imports.json`, or PowerShell 7, or Git Bash.

## Narrowing the report

A positional pattern or an `ignored_files` entry narrows what is **printed**,
never what is **read**. The graph is always built from the whole project, so a
file kept alive only by something you filtered out is still alive:

```sh
dart run tidy_imports --report "lib/features/"
```

That is also how a cycle inside generated code gets out of the way without
losing its edges — `flutter gen-l10n` output is the stock example:

```yaml
tidy_imports:
  ignored_files:
    - /lib/l10n/
```

What a pattern narrows, precisely:

| Narrowed to the files in scope | Always the whole package |
|---|---|
| Dead files, dev-only imports, forbidden imports (by the importing file), most imported / imports the most, files no test reaches, the drawn nodes, JSON `files` | Each cycle that touches the scope, listed whole — a cycle cut down to the files in scope is not a cycle any more |
| | Feature metrics (the untested count too) and coupling — a feature's coupling is to everything outside it |
| | Unused and test-only dependencies — they belong to the package, not to a file |

## In CI

```sh
dart run tidy_imports --report --exit-if-changed
```

Exits 1 on any finding — never on a warning — with a line on stderr saying why, so a cycle, a
forbidden import or a dev-only import introduced by a pull request fails the
build instead of settling in. A run that finds no Dart files at all also exits 1 here, and so
does one whose patterns or `ignored_files` leave no file in scope — a typo in a
pattern: a gate that inspected nothing must not pass. Files named one by one
that the report leaves out pass, as they do for the sort. See [CI](ci.md) for putting the Mermaid
graph in the job summary, and the findings in code scanning.

## What a change adds: `--since`

A project with forty old cycles cannot turn on `--report --exit-if-changed`:
it fails until every one is fixed. A reviewer wants to know what *this* pull
request does to the architecture, not every finding the project has had for
years. `--since=<git-ref>` answers both:

```sh
dart run tidy_imports --report --since=origin/main
```

```
┏━━ What this change does to the import graph (since origin/main)
┃  ✖ 1 new import cycle:
┃     lib/features/cart/cart_page.dart → lib/features/home/home_page.dart → lib/features/cart/cart_page.dart
┃     cheapest cut: lib/features/cart → lib/features/home (1 import, against 1 the other way)
┃       lib/features/cart/cart_page.dart:3
┃  ! 1 new dependency between features:
┃     lib/features/cart → lib/features/home
┃  ✔ Fixed: 1 file no entry point reaches
┃     lib/features/home/legacy_banner.dart
┃  2 features whose imports in or out changed:
┃     lib/features/cart: instability 0.40 → 0.50, out 2 → 3
┃     lib/features/home: instability 0.75 → 0.60, in 1 → 2
┗━━ ✖ 1 new finding
```

It reads the project as it was at the commit `<git-ref>` and `HEAD` share —
the branch point, as for [`--affected`](#the-tests-a-change-reaches---affected) —
runs the same report there, and prints only the difference: what the change
added, and, as information, what it fixed. Every kind the report has takes
part: cycles, forbidden imports, files no entry point reaches, dev-only,
unused and test-only dependencies, files in another feature's folder, and new
dependencies between features at `--feature-depth`. The working tree is the
"now": uncommitted and untracked files count.

- **`--exit-if-changed` fails only on an added finding.** The old ones are
  still there, in the full report without `--since`.
- **A finding is the same when it names the same files**: a forbidden import
  its two files, a dead or misplaced file its path, a dependency its package,
  a coupling its two features. A cycle is new unless one cycle at the ref
  already held all its files: one that grew, or merged two, is new; one that
  shrank or split is not. It counts as fixed only when none of its files is in
  a cycle any more.
- **The coupling of each feature it moved is information**: its
  [instability and its imports in and out](#coupling-between-features), before
  and after, only those that differ. It never fails `--exit-if-changed`. A
  feature that is new or gone has no imports on the other side, and `—` is the
  instability of a feature with none. It is of the whole package, whatever the
  pattern.
- **A renamed file's findings are new**, and the old path's are fixed: git's
  rename detection is not read.
- **The rules are today's.** `tidy_imports.yaml` (`forbidden_imports`,
  `report_roots`, `feature_depth`, patterns and `ignored_files`) judges both
  trees, so a new rule does not make the old code's violations new. Each tree
  is checked against its own `pubspec.yaml`.
- **Generated code git ignores** (`*.g.dart`, `injection.config.dart`) was
  never committed, so it is taken from the working tree for both when the
  file that owns or imports it was there at the ref: a cycle through it is
  not new, and the part of a model the change adds is not an old dead file. A
  git submodule's files are taken from the working tree too, so its findings
  are neither new nor fixed.
- `--format=json` keeps every key of the report, the whole project's, and
  adds `since`: `ref`, `commit` and the findings `new` and `fixed`, each with
  the keys `cycles`, `forbidden`, `unreachable`, `misplaced`, `dependencies`
  and `coupling` written as the report writes them. `new` also has `cuts`, one
  for each of its own `cycles`, at the same index. `features` lists each
  feature whose imports in or out changed: `name`, and `before` and `after`,
  each with `afferent`, `efferent` and `instability`, or `null` when the
  feature is not there. [`--short`](#the-short-form---short) keeps only
  `summary` and `since`. `--format=sarif` carries
  only the new ones, so code scanning marks what the pull request added. A
  drawing cannot show a difference: `--format=mermaid` and `dot` are refused.
- Nothing in the repository is written. git lists the tree and prints its
  `.dart` files and pubspecs into a temporary folder, which is deleted before
  the report is printed (a run killed meanwhile can leave it in the system's
  temporary folder); the index, the worktrees and the working tree stay as
  they are. A link, and a path that would leave that folder, are not
  written. A ref git does not have is one `Error:` line and exit 1: a CI
  clone needs `fetch-depth: 0` (see
  [CI](ci.md#only-the-findings-a-pull-request-adds)).

## One file: `--deps`

Before you change or delete a file, `--deps` gives its neighbourhood in the
same graph: what it imports, what imports it, and the tests to run afterwards.
It sorts nothing and writes nothing.

```sh
dart run tidy_imports --deps lib/core/session.dart
```

```
lib/core/session.dart
  imports (2)
    lib/core/api_client.dart    ↺ cycle
    package:shared_preferences
  imported by (3)
    lib/core/api_client.dart      ↺ cycle
    lib/features/auth/login.dart
    test/core/session_test.dart
  tests that reach it (2)
    test/core/session_test.dart
    test/features/auth/login_test.dart  (2, via lib/features/auth/login.dart)
```

- **imports**: the project files it imports, exports or includes as a `part`,
  resolved to paths, then the packages from outside the project it imports,
  by name. `dart:` libraries are left out.
- **imported by**: every project file that imports, exports or parts it.
- **tests that reach it**: the `_test.dart` files under `test/` or
  `integration_test/` (a workspace member's included) that reach it at any
  depth, through helpers too. This is the list to run after changing it.
- `↺ cycle` marks a neighbour in the same [cycle](#findings) as the file.
- **The nearest first.** `(2, via lib/features/auth/login.dart)` marks an entry
  past one step: how many steps away it is, and the file one step nearer, the
  first by path when there are several.

`--depth=<n>` follows imports and importers `n` steps out instead of one, and
`--depth=all` follows them to the end. A package counts as one step past the
file that imports it, so at `--depth=2` the packages are the file's own and
those of the files it imports. Past one step, files at the same distance have
those of the file's own feature first (at
[`feature_depth`](configuration.md)), then go by path:

```
$ dart run tidy_imports --deps lib/core/api_client.dart --depth=all
lib/core/api_client.dart
  imports (2)
    lib/core/session.dart       ↺ cycle
    package:shared_preferences  (2, via lib/core/session.dart)
  imported by (4)
    lib/core/session.dart               ↺ cycle
    lib/features/auth/login.dart        (2, via lib/core/session.dart)
    test/core/session_test.dart         (2, via lib/core/session.dart)
    test/features/auth/login_test.dart  (3, via lib/features/auth/login.dart)
  tests that reach it (2)
    test/core/session_test.dart         (2, via lib/core/session.dart)
    test/features/auth/login_test.dart  (3, via lib/features/auth/login.dart)
```

Give several paths for several answers. A `package:` URI works too, resolved as [`--where`](getting-started.md#finding-a-file-and-the-import-that-reaches-it)
resolves it. A path the graph does not know is one `Error:` line and exit 1.

It reads what `--report` reads: the same files, with the same workspace and
`package:` resolution, so a relative import from another folder, a member
whose package name is not its folder name, the second target of a conditional
import and a `part` all count, where grep misses them.

Under `--format=json` the answer is in
[the JSON document](ci.md#json-for-scripts-and-agents), mode `deps`, one entry
per path:

```json
{
  "path": "lib/core/session.dart",
  "imports": ["lib/core/api_client.dart"],
  "packages": ["shared_preferences"],
  "importers": ["lib/core/api_client.dart", "lib/features/auth/login.dart", "test/core/session_test.dart"],
  "tests": ["test/core/session_test.dart", "test/features/auth/login_test.dart"],
  "distance": {
    "lib/core/api_client.dart": 1,
    "lib/features/auth/login.dart": 1,
    "test/core/session_test.dart": 1,
    "test/features/auth/login_test.dart": 2
  },
  "cycleFiles": ["lib/core/api_client.dart", "lib/core/session.dart"]
}
```

- `packages` names each package bare, as `--where`'s `package` and
  `--report`'s `dependencies` do. Only the text puts `package:` before it, to
  tell it from a file.
- `importers` is the list of files that import it, the name `--report`'s
  `misplaced` entries use too. `--report`'s `importedBy` is a count.
- `distance` says how many steps away each file of `imports`, `importers` and
  `tests` is. A file of a cycle can be in two lists at different distances: it
  gets the shorter one.
- `cycleFiles` is the whole group of files that import each other, or
  `null`. `--report`'s `cycle` is an index into its `cycles`.
- `tests` lists each test by its path from the project root. `--affected`
  names a test the same way, as the `path` of its entry, next to the reason.

## How one file reaches another: `--why`

`--report` says that a file breaks a `forbidden_imports` rule, or that one
feature depends on another. `--why <from> <to>` says how: the shortest chain of
`import`, `export` and `part` directives between the two, in the graph `--deps`
reads. It sorts nothing and writes nothing.

```sh
dart run tidy_imports --why lib/domain/user.dart lib/data/
```

```
lib/domain/user.dart
  → lib/domain/user_mapper.dart   line 3: import 'user_mapper.dart';
  → lib/data/user_dto.dart        line 5: import '../data/user_dto.dart';
```

Each step is the file reached, then the line and the directive that reach it, in
the file above. A directive wrapped over several lines is printed on one,
without its comments.

`<to>` may be a folder: the answer is then the shortest chain to any file in
it. Both are paths from the project root, or `package:` URIs. Only one chain is
printed, so ask again after you cut it.

No chain is exit 0, and the text says so. To enforce a boundary in CI, use a
`forbidden_imports` rule with `--report --exit-if-changed`. A path the graph
does not know is one `Error:` line and exit 1, and so is a `<from>` that is
`<to>` or already in that folder.

Under `--format=json` the answer is in
[the JSON document](ci.md#json-for-scripts-and-agents), mode `why`, with an
empty `chain` when there is none:

```json
{
  "from": "lib/domain/user.dart",
  "to": "lib/data",
  "chain": [
    {"from": "lib/domain/user.dart", "line": 3, "directive": "import 'user_mapper.dart';", "to": "lib/domain/user_mapper.dart"},
    {"from": "lib/domain/user_mapper.dart", "line": 5, "directive": "import '../data/user_dto.dart';", "to": "lib/data/user_dto.dart"}
  ]
}
```

## The files that use a name: `--uses`

Before you rename a class or change its constructor, `--uses` lists the files
that mention it. `--deps` gives every importer of the file, whatever name each
one uses, and a grep for `User` matches comments, `UserCard` and the `User` of
another file.

```sh
dart run tidy_imports --uses User
```

```
User  class  lib/core/user.dart:3
  files that mention it (2)
    lib/core/core.dart
      1: export 'user.dart' show User;
    lib/features/auth/login.dart
      9: final User user;
      14: return User(name);
  tests that reach them (1)
    test/features/auth/login_test.dart
```

A file counts when both are true:

- it gets the name from the file that declares it, through an `import`, directly
  or by the exports of a barrel. A `show` list without the name, or a `hide`
  with it, does not count, and an import `as m` counts through `m.User`;
- it mentions the name as a whole word, outside comments and strings. The code
  in a string's `$name` or `${…}` counts, and so does the name in the `show` of
  its import, or of a barrel's `export`, which a rename has to change too.

A part is read with the imports of its library, and the other files of the
library that declares the name count with no import. The file that declares it is
not listed.

The tests are those that reach one of the files at any depth, as
[`--deps`](#one-file---deps) lists them, and those that mention the name
themselves. A test that reaches only the file you change, and never names what
you change in it, is not one of them: `--affected` lists it once you have made
the change.

**Several files declare the name:** it gives no list, says which files they are
on stderr and exits 1. Pick one with `<path>:<Name>`, where a `package:` URI works
in place of the path:

```sh
dart run tidy_imports --uses lib/features/cart/failure.dart:Failure
```

[`--extract`](getting-started.md#moving-one-declaration-to-its-own-file---extract)
follows the same rule. A name no project file declares, one from `dart:` or a
package included, is exit 1 too. A name no other file mentions is an answer: exit 0 and an empty list.

These are the files that mention the name, not exact references: it reads the
text, not the types. It misses a use through an extension member, a `typedef`
alias or a `dynamic` call, and it counts anything else of the same name in a
file that gets it: a local variable, a parameter, a named argument, or a method
of a class there. For an extension it warns on stderr, since a file that only
calls its members does not name it: `--deps` gives every importer.

Under `--format=json` the answer is in
[the JSON document](ci.md#json-for-scripts-and-agents), mode `uses`. `path` is
the file to import and `declaredIn` the one `line` is in, a part or `path`:

```json
{
  "name": "User",
  "kind": "class",
  "path": "lib/core/user.dart",
  "declaredIn": "lib/core/user.dart",
  "line": 3,
  "files": [
    {"path": "lib/features/auth/login.dart", "lines": [{"line": 9, "text": "final User user;"}]}
  ],
  "tests": ["test/features/auth/login_test.dart"]
}
```

When several files declare it, `uses` is `null`, `ambiguous` is `true` and
`candidates` holds a `{"path", "line", "kind"}` for each.

## What to read before editing a file: `--context`

An agent, or a person new to the code, that reads too little before an edit
writes code that does not fit; one that reads everything
`--deps --depth=all` lists fills its context. `--context` ranks the files
worth reading, each with its size in bytes and the reason, and `--budget`
says how many bytes to spend. It sorts nothing and writes nothing.

```sh
dart run tidy_imports --context lib/core/session.dart --budget=12000
```

```
lib/core/session.dart → 7 files, 11360 of 12000 bytes, 1 cut
  lib/core/api_client.dart             4210  imports
  lib/core/session_store.dart          1480  imported by
  lib/features/auth/login.dart         3120  imported by
  test/core/session_test.dart          1890  test
  lib/core/http.dart                   9034  imports, 2 steps away, cut: 1300 bytes left
  lib/l10n/app_en.arb                   660  changed with it in 5 of 6 commits
  test/core/goldens/session.png       18211  changed with it in 3 of 6 commits, binary
  changed with it: skipped 1 commit of more than 50 files
```

The order is a simple ranking, and each file is listed once, in the first
tier that has it:

1. **imports**: the project files it imports, exports or parts.
2. **imported by**: the files that import it, those in its own feature first
   (`--feature-depth`, as for `--report`), then the others.
3. **test**: the tests that reach it at any depth, the closest first. For a
   file most of the app reaches they can be many, and use up a small budget
   before the tiers below.
4. The **imports**, then the **importers**, two steps away.
5. **changed with it**: the files that git history shows changing with it.

Generated files are left out of every tier, and so are `pubspec.lock`,
`Podfile.lock` and the plugin registrants Flutter writes. For what is further
away, ask [`--deps --depth=all`](#one-file---deps).

**The budget** is in bytes, not tokens, which depend on the model, and it is
for the files listed, not for the file itself. A file larger than what is left
is marked `cut` and not counted, and a smaller one after it can still fit.
Without `--budget` nothing is cut.

**Changed with it.** Imports do not show everything that is edited with a
Dart file: the `.arb` files of a screen, a golden image, `pubspec.yaml`, a test
that reaches the code through a route name. The last tier reads them from one
`git log` of the file:

- it looks at the last 200 commits that touch the file, merges aside, under
  the name it has now: a move or a rename starts its history again;
- a commit that changes more than 50 files (a format run, a rename sweep, a
  release) says nothing about this one: it is skipped, and the output says how
  many were;
- a file is listed when it changed with this one in 2 of the other commits or
  more, and in 30% of them or more, the most often first;
- a file that no longer exists, one outside the project's folder and one that
  is a link, or is reached through one, are left out;
- a text file counts against the budget as any other. A binary one, with a
  NUL in its first 8000 bytes as git tells it, is marked `binary` and not
  counted.

Without history the tier is empty, one line says why, and the run is still
exit 0: outside a git repository, for a file no commit touches under its
name, such as a new one or one just moved, and in a **shallow clone**, whose
history is cut. In CI, `actions/checkout` makes one unless it has
`fetch-depth: 0`.

[`--affected`](#the-tests-a-change-reaches---affected) does not use this tier:
it answers which tests to run from the imports alone.

Under `--format=json` the answer is in
[the JSON document](ci.md#json-for-scripts-and-agents), mode `context`:

```json
{
  "path": "lib/core/session.dart",
  "budget": 12000,
  "used": 11360,
  "files": [
    {
      "path": "lib/core/api_client.dart",
      "size": 4210,
      "reason": "imports",
      "depth": 1,
      "together": null,
      "commits": null,
      "binary": false,
      "cut": false
    },
    {
      "path": "lib/l10n/app_en.arb",
      "size": 660,
      "reason": "changed with it",
      "depth": null,
      "together": 5,
      "commits": 6,
      "binary": false,
      "cut": false
    }
  ],
  "history": {"commits": 6, "skipped": 1, "note": null}
}
```

- `reason` is `imports`, `imported by`, `test` or `changed with it`, and
  `depth` how many steps away the imports are, `null` for the last.
- `together` of `commits` is how often it changed with the file, `null` for
  the import tiers.
- `budget` is `null` without `--budget`.
- `history` counts the commits read and `skipped`, and its `note` says why
  the last tier is empty, or is `null`.

## The tests a change reaches: `--affected`

After a change, `--affected` names the tests to run: those that reach a changed
file through `import`, `export` or `part`, at any depth, in the graph `--deps`
reads. It sorts nothing and writes nothing.

```sh
dart run tidy_imports --affected --since=origin/main
```

```
3 changed files → 3 of 212 tests
  test/main_test.dart                 changed
  test/core/session_test.dart         imports lib/core/session.dart
  test/features/auth/login_test.dart  → lib/features/auth/login.dart → lib/core/session.dart
```

- **The changed files.** `--affected <path>...` takes them as paths from the
  project root, or as `package:` URIs. `--affected --since=<git-ref>` reads
  them from git instead: what changed since the commit `<git-ref>` and `HEAD`
  share, committed or not, and the files git does not track yet. Without a
  repository, or with a ref git does not know, it is one `Error:` line and
  exit 1. So is a ref that starts with `-`, which git would read as an option.
- **The reason.** `changed` for a test that changed itself, `imports` for one
  that imports a changed file, and otherwise the shortest chain of imports
  from the test to a change.
- **The order.** The shortest chain first, in every format: the tests that
  changed, those that import a change, then the ones further away, by path at
  the same length. Those that imports cannot trace come last.
- **Deleted and renamed files.** A rename is a delete and an add. A deleted
  file selects the tests that still reach it through files that did not
  change; an importer that changed is a changed file itself. So every test
  that reached the file at the base ref is found.
- **Files it did not read.** A changed Dart file that is on disk but outside
  what `--deps` reads, such as one of a package in another folder that
  `workspace:` does not list, gets a warning, since its tests may be missing.
  `include_files`, or a run inside that package, reads it. The exit code stays
  0.
- **What imports cannot trace.** A changed file that is not Dart
  (`pubspec.yaml`, `pubspec.lock`, `analysis_options.yaml`, `build.yaml`, an
  asset) selects every test of its package. At the project root that is every
  test, a sub-package's included: a workspace member resolves with the root's
  `pubspec.lock`. A file under `test/` or `integration_test/` that is not a
  test and that nothing imports selects every test in that folder, since a
  test loads it some other way (`flutter test` loads
  `flutter_test_config.dart`) or reads it as a fixture. That holds too when
  such a file imports a changed one. A package inside a test folder is a
  fixture, so its files count as files of the test folder around it. The
  reason names the file.
- **Run it from the root.** Inside a workspace member it sees only that
  member: a change to the root's `pubspec.lock` or to another member selects
  none of its tests.
- A test is a `_test.dart` file under the `test/` or `integration_test/` of
  the root or of any package in the graph, as for `--deps`. A deleted test is
  not run.

`--format=paths` prints the tests alone, one per line, for `xargs`:

```sh
dart run tidy_imports --affected --since=origin/main --format=paths | xargs -r flutter test
```

It prints only those `dart test` can run from the root: the root package's and
its workspace members'. The tests of another package (an `example/` app, a
sub-package the `workspace:` does not list) do not resolve there. They are
left out, and a warning on stderr says how many and in which folders to run
them. So are the tests under an `integration_test/`: `flutter test` refuses
to run them with unit tests, so the warning says to run them apart, with
`flutter test integration_test`. The text and the JSON still list them.

No affected test is exit 0. The text still says so
(`1 changed file → 0 of 212 tests`); `paths` prints nothing, so `xargs -r`
runs nothing. [CI](ci.md#only-the-tests-a-pull-request-reaches) has
a workflow that runs the affected tests on a pull request and every test on
`main`.

Under `--format=json` the answer is in
[the JSON document](ci.md#json-for-scripts-and-agents), mode `affected`, one
entry per test:

```json
{
  "path": "test/features/auth/login_test.dart",
  "because": "lib/core/session.dart",
  "through": ["lib/features/auth/login.dart"]
}
```

`because` is the changed file the test reaches, and `through` the files
between, from the test's side. When imports cannot trace it, `because` is the
file that selected every test, one that is not Dart or a test helper nothing
imports, and `through` is `null`.

It looks at files, not declarations: a test that uses one function of a
changed file runs, whichever function changed.

## A map of the project: `--map`

Someone new to a project, a person or an AI agent, first has to learn its
layout. `--map` prints it as a short Markdown block, read from the graph
`--report` reads. Its size grows with the number of features, not of files.
It sorts nothing.

```sh
dart run tidy_imports --map
```

```markdown
<!-- tidy_imports:map -->
## Project map (tidy_imports)

Packages: `shop` at `.`
Entry points: `lib/main.dart`, `lib/main_dev.dart`

| Feature | Files | Imports | Instability |
|---|---|---|---|
| lib | 2 | lib/features/auth, lib/features/cart | 1.00 |
| lib/core | 14 | — | 0.00 |
| lib/features/auth | 9 | lib/core | 0.40 |
| lib/features/cart | 12 | lib/core, lib/features/auth | 0.71 |

- **lib/core**: API client, session and theme.
  `ApiClient`, `Session`, `AppTheme`, `Json`, `AppColors` (+9 more in lib/core/)
- **lib/features/auth**
  `LoginPage`, `AuthRepository`, `User`
- **lib/features/cart**: Shopping cart, checkout and coupons.
  `CartPage`, `CartRepository`, `CartItem`, `applyCoupon`

Start here (the most imported): `lib/core/api_client.dart` (31), `lib/core/theme.dart` (27), `lib/core/session.dart` (19)

Rules (forbidden_imports, regular expressions on the path):
- files matching `/domain/` may not import files matching `/data/`

Health: 0 cycles · 1 dead file · 0 forbidden imports · 6 files no test reaches. Run `dart run tidy_imports --report` for the details.
<!-- /tidy_imports:map -->
```

- **Packages**: the root package and each sub-package, workspace member or
  `example/` app, with its folder. A package under a `test/` folder is a
  fixture, and is left out.
- **Entry points**: each `main()` under a package's `lib/`, `bin/` or `hook/`,
  and its `lib/<package>.dart`.
- **Features**: each [feature](#coupling-between-features) at `feature_depth`
  (or `--feature-depth`, as for `--report`), its file count, the features it imports (the most imports first) and its
  instability.
- **What each feature holds**, under the table: the feature's note from
  `feature_notes` in the config, and its main public names, at most 5, then
  how many more its folder declares.
  Those are the classes, mixins, enums, extensions, extension types,
  typedefs and functions its files declare at the top level, read as
  [`--find`](getting-started.md#finding-where-a-name-is-declared---find)
  reads them. They are ranked by how many files outside the feature import
  the file that declares them, then by how many import it at all (so behind
  a barrel, the files the feature itself uses most come first), then by
  name. A part's names rank by its library. `main`, private names, names
  with a `$` and every name of a generated file (one that opens with a
  [generator's header](getting-started.md#directories-scanned), as freezed's
  and Pigeon's do) are left out. A feature with neither a note nor
  a name has no line.
- **Start here**: the ten most imported files, then how many more
  `--report --format=json` lists.
- **Rules**: each `forbidden_imports` rule.
- **Health**: the counts `--report` prints with no pattern: cycles, files no
  entry point reaches, imports a rule forbids and
  [files no test reaches](#files-no-test-reaches).

Keep it in the file an agent reads first, such as `AGENTS.md` or `CLAUDE.md`:

```sh
dart run tidy_imports --map --write AGENTS.md
```

`--write <file>` replaces the block between `<!-- tidy_imports:map -->` and
`<!-- /tidy_imports:map -->`, each a line of its own, and touches nothing
outside it. A marker quoted inside a line of text is text. A file without
the block gets it at the end, and a missing file is created. `--write -`
prints the block, as `--map` alone does. A file with only
one of the two lines is one `Error:` and is not written, and so is a file
outside the project or reached through a link. With
`--exit-if-changed` it writes nothing and exits 1 when the block is out of
date, so CI keeps the map true:

```sh
dart run tidy_imports --map --write AGENTS.md --exit-if-changed
```

The note is a line the team or an agent writes in the config; tidy_imports
prints it and never writes it, so the map stays the same on every run:

```yaml
tidy_imports:
  feature_notes:
    lib/features/cart: Shopping cart, checkout and coupons.
    lib/core: API client, session and theme.
```

A note for a feature the map does not show, at the `feature_depth` it reads,
is a warning naming it, or an error under `--strict-config`.

Under `--format=json` the block is the `map` key of
[the JSON document](ci.md#json-for-scripts-and-agents), mode `map`, and
`features` has one `{"name", "files", "names", "note"}` a feature of the
table, `names` empty and `note` `null` when it has none. And
`changed` lists the `--write` file when it changed or, under
`--exit-if-changed`, would change. A block out of date is a finding, not an
error: `errors` stays empty and `ok` is `false`, as for a check.

## What it cannot see

The graph is built from directives, nothing else. Code reached by
`build_runner`, reflection, or a path assembled at runtime is invisible to it,
and so is a package used without an import. An "unreachable" file or an "unused"
dependency is a question to answer, not an instruction to follow. Read before
deleting.

A package with a pubspec of its own — under `packages/`, listed in the root
pubspec's [`workspace:`](getting-started.md#monorepos-and-pub-workspaces), or
brought in by [`include_files`](configuration.md#the-configuration-block) like
`apps/mobile/`, or nested in a folder the run walks, like `src/server/` — is
resolved: its `package:` imports are edges, its cycles are
found and its `lib/src/` files can be reported dead. Inside it, its own name
means its own `lib/`, even when another package, the root or the package
around it included, has the same name (a test fixture). An `example/` app is an
entry point read whole, unless `workspace:` lists it. `--deps`, `--why`, `--context`, `--where`,
`--uses` and `--affected` still resolve its own `package:` imports and count its tests, and
the Packages line of `--map` names it. `--affected --format=paths` leaves its
tests out, which `dart test` at the root cannot run, and says on stderr where
to run them. Its dependencies are not audited against
its own `pubspec.yaml`, only left out of the root's; run `--report` inside it
for that.
