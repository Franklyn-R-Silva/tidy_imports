## Unreleased

### Features

* `--find` and `--add-missing` look in the `dart:` libraries and in the
  packages of `.dart_tool/package_config.json` too, and answer with the public
  URI to import, never a file under `src/` (#313). `--find Client --from
  lib/a.dart` gives `import 'package:http/http.dart';`, the project's
  answers first, then `dart:`, the packages your pubspec lists, and the
  transitive ones, marked `not in your pubspec`. `--add-missing` adds a name
  only one `dart:` library or one package of your pubspec declares, after the
  project's own files. Your pubspec is the one of the package the file is in,
  and a name only a dev dependency declares is not added where `--report` would
  flag the import (#418). A name of `dart:ui`, such as `Color`, is given by the
  Flutter library that exports it (#417). It reads files outside the project, only to read, and
  starts no process and uses no network: run `dart pub get` first, or it
  warns and searches the project and the SDK. The MCP tool `find_name` now
  runs in the server's own process and keeps what it read until a file
  changes. In the JSON document, each `find` entry has a new key, `source`
  (`project`, `sdk`, `dependency` or `transitive`), and the error for a name
  declared nowhere says that no project file, `dart:` library or dependency
  declares it, as does the reason `--add-missing` gives for such a name
* `--mcp` sends `instructions` in its `initialize` answer: when to call each
  tool instead of grep, find or mv, so an agent with the server and no
  `AGENTS.md` block knows when to reach for it (#399)
* `--mcp` serves the project map as an MCP resource, `tidy-imports://map`: the
  Markdown `--map` prints, made fresh on each read, so a client can attach it
  without the model calling `project_map` (#308)
* `--why <from> <to>` prints the shortest chain of imports, exports and parts
  from a file to another file, or to any file of a folder (`lib/data/`), with
  the line and the directive of each step (#305): the import to cut for a
  forbidden import or a cycle. No chain is exit 0, and a path the graph does
  not know is an error and exit 1. `--format=json` gives it in `why`, and the
  MCP tool `why` runs it. The block `--setup-agent` writes names it, so run
  `--setup-agent --apply` again after upgrading
* `--uses <name>` lists the files that use a class, a function or another
  public top-level name (#309): those that import it from the file that
  declares it, directly or through a barrel, and mention it outside comments
  and strings, each with the lines that do, and the tests that reach them. A
  name several project files declare is refused with the candidates, and
  `--uses lib/features/cart/failure.dart:Failure` picks one. It reads text, so
  a use through an extension member, a `typedef` alias or a `dynamic` call is
  missed. `--format=json` gives it in `uses`, and the MCP tool `uses` runs it.
  The block `--setup-agent` writes names it, so run `--setup-agent --apply`
  again after upgrading
* `--extract <name> <to>` moves one top-level declaration, with its doc comment
  and annotations, to a file of its own (#312). The new file gets the imports
  the declaration uses, found with `dart fix` (run `dart pub get` first), the
  file it left and each file that used the name through it import the new one,
  and a barrel that exported it exports the new one too, its `show` and `hide`
  respected. A name several project files declare is refused with the
  candidates, as by `--uses`, and `<path>:<Name>` picks one (#403). It is
  refused too when it shares a private name with its file, when the file has
  parts or when `<to>` exists, and a refusal or a failed write leaves the
  project as it was. `--dry-run`, `--diff` and `--format=json` (`extract`,
  `ambiguous`, `candidates`) work, and the MCP tool `extract_declaration` runs
  it, a dry run unless `dry_run` is false. The block `--setup-agent` writes
  names it, so run `--setup-agent --apply` again after upgrading
* `--suggest-rules` proposes the `forbidden_imports` rules the project
  already keeps (#310): each pair of layers (folders named `data`, `domain`,
  `presentation`, `application`, `infrastructure`, `ui` or `bloc`) with 3
  files under `lib/` or more each and no import from one to the other, tests
  included, with the count it rests on, and the YAML that adds them.
  `--features` adds pairs of features at `--feature-depth`, `--apply` writes
  them into the config's list as `--doctor --apply` writes its keys, and
  `--format=json` lists them in `rules`
* `--report` lists the files under `lib/` that no file under a `test/` or
  `integration_test/` reaches, at any depth, and counts them per feature
  (#306). It is information and never fails `--exit-if-changed`: a file a test
  reaches may still be untested, so use `dart test --coverage` for coverage.
  Generated files and `ignored_files` are not listed. The JSON gains
  `untested`, a list, and an `untested` count in each of `metrics.features`.
  `--map`'s Health line gains the count, so a `--map --write` block changes
  once: run `--map --write` again after upgrading
* `--report --format=json` has a `summary`, the counts to chart over time:
  `files`, `cycles`, `unreachable`, `forbidden` and `devOnly` (#314).
  `--report --since` says how the change moves each feature's coupling, such as
  `lib/features/cart: instability 0.40 → 0.75, out 2 → 9`, and in JSON under
  `since.features`, `before` and `after`. It is information and never fails
  `--exit-if-changed`. [A CI recipe](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/ci.md#the-metrics-over-time)
  keeps the numbers of each push to `main`
* `rewrite_exports: false`, or `--no-rewrite-exports` for one run, keeps the
  URI of each `export` as written under `package_imports` and
  `relative_imports` (#424). `sort_exports` still sorts them into their block.
  Neither lint reads exports, and a generated barrel no longer has its URIs
  rewritten after each generation. On by default, so nothing changes without it
* `--deps` and `--affected` list the nearest first (#402). In each list of
  `--deps`, an entry past one step says how far it is and through which file,
  such as `(2, via lib/sort.dart)`, and past `--depth=1` the files of the same
  feature come first at the same distance. `--affected` sorts the tests by the
  length of their chain, under `--format=paths` too. In JSON the lists have the
  new order, and each `deps` entry has a new key, `distance`, from path to
  number of steps. Which files are listed does not change, and the MCP tools
  `file_deps` and `affected_tests` follow
* `--context <file> [--budget=<bytes>]` lists the files worth reading before
  editing one, in order, each with its size and the reason (#311): what it
  imports, what imports it (its own feature first), the tests that reach it,
  and the imports and importers two steps away, generated files left out. A
  file that does not fit in the budget left is marked `cut`, and a smaller one
  after it can still fit. In JSON under `context`, and as the MCP tool
  `context`
* `--context` ends with the files that changed with it in git history (#401),
  which imports do not show: `.arb` files, goldens, `pubspec.yaml`. A file is
  listed when it changed in 2 of the last 200 commits of the file or more, and
  in 30% of them, commits of more than 50 files left out and counted. A
  binary file is marked and not counted in the budget. Outside a repository
  or in a shallow clone (`fetch-depth: 1`) that tier is empty and one line
  says why
* The block `--setup-agent` writes in `AGENTS.md` names `--context`: run
  `--setup-agent --apply` again after upgrading
* `--report` says where to cut an import cycle that crosses features, at
  `--feature-depth` (#307): the direction with the fewest imports, how many go
  the other way, and the file and line of each import to cut. `--since` says it
  for each new cycle, and the message of a SARIF `import-cycle` result names it.
  The JSON gains `cuts`, one entry for each of `cycles`, at the same index:
  `from`, `to` and `directives`, or `null` for a cycle inside one feature;
  `since.new` has its own `cuts`. An import in a generated file is never the cut
* Every `--mcp` tool takes an optional `root`, the folder with the
  `pubspec.yaml` to work on, so an agent in a git worktree or a monorepo says
  which project a call is about (#434). Without it, `sort_imports` wrote to the
  checkout the server started in, not to the worktree. `root` may name the
  server's folder, a worktree of the same repository, or a folder inside one of
  those; any other is refused, with links and `..` resolved first. Each answer
  has a second text that names its folder. Without `root`, a call works on the
  same folder as before
* The package ships an agent skill, `tidy-imports-dart-files` (#437): run
  `dart run skills@ get` (Dart 3.12 or newer) to install it where your agent
  reads skills. It gives the commands of the block `--setup-agent` writes, and
  an agent loads it only when a task touches Dart files.
  [Which one to use](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/agents.md#which-one-to-use)

### Fixes

* The files `flutter_rust_bridge` and Pigeon generate are never sorted, like
  build_runner's and mockito's: their header is now recognized, and
  `--exit-if-changed` passes over them (#436). As with every generated file,
  `--map` leaves their names out and `--extract` refuses them
* Without `--attach-comments`, `--remove-duplicates` settles in one run when
  the kept copy has a one-line `/* */` in front of it and the dropped one an
  annotation: the annotation is written above the comment, not between it and
  the import (#428)
* Without `--attach-comments`, `--remove-duplicates` settles in one run when
  copies have different one-line `/* */` in front of them: the comments are
  written on one line above the import that is kept (#442)
* A cut list says how many it left out and where the rest is, so an agent
  does not take the first items for the whole answer (#404): `--report`'s
  strongest coupling past 5 pairs (`--format=json` lists them all), `--map`'s
  Start here past 10 files (`--report --format=json`) and a feature's main
  names past 5 (its folder). A `--map --write` block with one of those cut
  lists changes once: run `--map --write` again after upgrading.
* `--affected` warns about a changed Dart file that is on disk and that it did
  not read, such as one of a package outside the folders scanned, where it
  said `0 tests` as if it had looked (#425). The warning is in `warnings` in
  JSON, and the exit code stays 0
* An import `--find`, `--where --from`, `--add-missing` or `--move` writes for a
  file with a `'` or a `$` in its path compiles: they are written `%27` and
  `%24`, which Dart decodes
* `--find --from` and `--add-missing` import a name declared under the
  `lib/src/` of another package of the project through a public library of that
  package, where they named the `src/` file, which `implementation_imports`
  reports (#432). A chain of exports is followed, `show` and `hide` respected.
  When no public library exports the name, `--find` gives no import line and
  says so, and `--add-missing` lists the name as not added with that reason.
  Inside one package nothing changes. The MCP tools `find_name` and
  `add_missing_imports` follow
* The MCP tool `import_report` answers at a size an agent can read, where a
  project of 2,000 files gave 630 KB, with `since` too (#435). It leaves out
  `files`, cuts each other list to 20 entries, and says beside a cut list how
  many it has and what gives the rest. With `since`, it answers with `summary`
  and `since` alone. **A client that reads `files` from it, or the whole
  report beside `since`, now passes `"full": true`.** On the command line it is
  the new `--report --format=json --short`; without `--short` that document
  does not change. The server's `instructions` now ask for a file by its path
  before deleting it
* `--add-missing` works on Dart 3.0 to 3.3, where `dart analyze` prints a line
  before its JSON, or no JSON when there is nothing to report; it failed there
  with "gave no report" (#451)
* `--extract`, `--remove-unused` and `--add-missing` no longer fail when the
  Dart SDK cannot send its telemetry, on a network with no IPv6 route: the
  `dart fix` and `dart analyze` they start run with `--suppress-analytics`,
  which leaves your SDK's telemetry setting as it is (#447)

### Docs

* The README shows its `--format=mermaid` example as an image, because pub.dev
  does not render Mermaid and showed the diagram's source (#409)
* [How right the graph is](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/architecture.md#accuracy),
  measured on four public projects with the new `tool/accuracy_bench.dart`
  (#400): every import of a file that exists is linked to it, and `--affected`
  lists 81% to 100% of the tests that past commits changed with the code. Five
  tasks of an agent, with and without the MCP server and its `AGENTS.md` block,
  were all answered right: with them, finding tests and importers cost less, and
  finding a declaration, moving a file and checking if one can go cost more
* The README, the pub.dev description, `--help` and `llms.txt` say what the
  tool does today, AI agents included: a table by job replaces the README's
  Features list, and a new section covers agents (#416, #438)
* The docs no longer present the tool through import_sorter, and its migration
  guide is gone (#438). The original copyright notice stays in `LICENSE`
* The tables of flags say that `--find` and `--add-missing` read `dart:` and
  your dependencies too (#412), and
  [the agent guide](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/agents.md#what-each-command-tells-the-agent)
  covers `--suggest-rules` (#438)

## 3.1.0 (2026-12-10)

3.0.0 gave people and AI coding agents the import graph by file; 3.1.0 gives
it to them by name. `--find` says where a name is declared and the import
that reaches it, `--add-missing` writes the imports `dart analyze` says are
missing, `--map` lists the main names of each feature, `--place` says where a
new file goes, and `--setup-agent` sets an agent up in one command.
`--report --since` reports only what a change adds, so a team with an old
codebase can turn the report on in CI. A bug sweep of 3.0.0 fixes the
sorter's directive reader, the graph, `--move` and the MCP server, and the
graph calls are 3-4x faster. Nothing breaks: every feature is a new flag or a
new config key.

### Features

* `--find <name>...`: the file that declares a public top-level name (a class
  with any modifier, mixin, enum, extension, extension type, typedef,
  function, getter, setter or variable), its `package:` URI, the barrels that
  export it, and with `--from <file>` the import line to write. In JSON under
  `find`, and as the MCP tool `find_name` (#296)
* `--add-missing [<files>]` runs `dart analyze --format=json` and, for each
  undefined name that exactly one project file declares, adds the import
  `--where --from` would write. Any other name is listed with the reason, and
  nothing is written for it. `--dry-run`, `--diff` and `--exit-if-changed`
  work as for a sort. In JSON under `added` and `notAdded`, and as the MCP
  tool `add_missing_imports` (#297)
* `--map` lists up to five main public names under each feature, and the
  feature's one-line note from the new config key `feature_notes`. The JSON
  gains `features` (#301)
* `--place <file name>`: the folder for a new file, from where the project
  keeps the files with the same suffix (`_repository`, `_page`).
  `--feature <folder>` names its feature. It exits 1 when the layout has no
  clear answer. In JSON under `place`, and as the MCP tool `place_file`
  (#302)
* `--report --since=<git-ref>` reports only the findings a change adds to the
  import graph since the commit the ref and `HEAD` share, and lists the ones
  it fixed. `--exit-if-changed` fails only on added findings, SARIF carries
  only those, and the JSON gains `since`. The MCP tool `import_report` takes
  `since` (#298)
* `--setup-agent` shows, as a diff, the agent instructions block for
  `AGENTS.md` (`--write <file>` picks another file), the Claude Code sort hook
  for `.claude/settings.json` and the MCP server for `.mcp.json`. `--apply`
  writes them. It never replaces an entry already there, and
  `--exit-if-changed` fails when the instructions block is out of date (#300)
* The agent hook in `docs/agents.md` runs in the package of the file it
  sorts, the nearest `pubspec.yaml` that lists tidy_imports, so it works from
  a monorepo root (#299)
* Every read-only graph call (`--report`, `--deps`, `--where`, `--affected`,
  `--move --dry-run` and the MCP tools that run them) is 3-4x faster on a
  large project: a file's directives are read only up to its first
  declaration. No cache is needed (#303)
* The library adds `ForbiddenImport.compile()`, `ImportGraph.importers` and
  `LintState.complete` (#341, #350)

### Fixes

* The MCP server died on a request id of `1e400`, and gave back another
  number for an integer past 64 bits. Both are refused, and the server goes
  on (#332)
* An annotation above the first import no longer gets a blank line under it
  that `dart format` takes out again (#333)
* `//  ignore:` (two spaces) and `/// ignore:` above an import stay with it
  (#334)
* `--report` no longer fails an app for a dev dependency imported from its
  `bin/` or `hook/`; one imported from its `lib/` still counts (#335)
* A URI written as adjacent strings (`'package:a/' 'b.dart'`) is read and
  rewritten as one URI (#336)
* `--move` of a folder with a subfolder it cannot list is one `Error:` line,
  not a crash (#337)
* An empty file pattern `""` is an error, not every file (#338)
* `--move --dry-run` refuses a rename the real move would fail (#339)
* `--report --exit-if-changed --format=json` with nothing in scope says why
  it failed in `errors` (#340)
* `--doctor --exit-if-changed` fails when `analysis_options.yaml`, or a file
  it includes, cannot be read or is not valid YAML, or an `include:` does not
  resolve. It passed having read no rule (#341)
* A relative import under `lib/` that climbs above it stops at `lib/`, as
  Dart resolves it, in the graph (#342) and in `--package-imports` (#371)
* After a `library` directive, an annotation on the first import stays on
  that import (#343)
* A percent-encoded import URI is decoded, as Dart reads it (#344)
* A directive with no space before its quote (`import'a.dart';`) is sorted
  and read (#345)
* A valid directive longer than 512 lines is read, not reported as never
  ending (#346)
* A `/* */` in front of an import stays with it through `dart format` (#347)
* `--format=mermaid` warns when the drawing passes Mermaid's 50,000-character
  limit (#348)
* `--add-missing` imports the class of an annotation with arguments, such as
  `@Marker()` (#387)
* `--add-missing` no longer says a file already imports a name when the file
  only exports it (#388)
* `--find --from` and `--add-missing` no longer give an import of a part that
  no library parts (#389)
* The MCP tools `place_file`, `project_map` and `import_report` take
  `feature_depth`, so `place_file` answers on a `lib/features/<name>/`
  project (#391)
* `--map` leaves the names in generated files (freezed, riverpod_generator)
  out of a feature's main names (#392)

### Security

* `--map --write` no longer writes outside the project or through a link
  ([GHSA-wv8f-98j6-6jwj](https://github.com/Franklyn-R-Silva/tidy_imports/security/advisories/GHSA-wv8f-98j6-6jwj))
* `--sort-pubspec` no longer writes through a linked `pubspec.yaml` to a file
  outside the project
  ([GHSA-4mm2-c262-62hp](https://github.com/Franklyn-R-Silva/tidy_imports/security/advisories/GHSA-4mm2-c262-62hp))

### Upgrade notes

* `--map`'s block now lists the main names of each feature, so a CI step
  that runs `--map --write <file> --exit-if-changed` fails until one
  `--map --write <file>` after the upgrade (#301)
* New config key `feature_notes`: a map from a feature's folder to the
  one-line note `--map` shows for it (#301)
* `--report --since` reads the history from git, so a CI checkout needs it,
  such as `fetch-depth: 0` in GitHub Actions (#298)
* With `--attach-comments` off, a one-line `/* note */` right above an import
  now moves with that import instead of going below the block (#347)
* The MCP server answers a request id that is not a string or an integer
  with `Invalid request` and a `null` id (#332)

### Docs and CI

* The README shows the OpenSSF Scorecard badge (#378)
* A `v*` tag is published only when its commit is on `main` and passed the
  tests (#349)
* The coverage gate keeps two files that share a name apart (#351)
* `docs/architecture.md` and `docs/ci.md` say what an MCP tool call costs,
  measured with the new `tool/mcp_bench.dart` (#303)

## 3.0.0 (2026-12-05)

The import graph that `--report` reads becomes a set of tools for people and
AI coding agents. `--deps`, `--where`, `--affected` and `--map` ask it
questions, `--move` takes a folder and `--moves` a batch, `--report` names the
files that live in another feature's folder, every run can answer in JSON,
and `--mcp` serves all of it to an agent. The library API takes a
`SortOptions` and shrinks to what `docs/library-api.md` documents, and a bug
sweep fixes the sorter, the graph, `--move` and the config reader, several of
them for a file left wrong while `--exit-if-changed` passed.

### Breaking changes

* `sortImports` takes its options as one `SortOptions` object, whose defaults
  are the CLI's. Every option is a field of it, `emojis` and `noComments`
  included, which were positional. `exitIfChanged` and `filePath`, inert
  since 1.4.2, are gone, as 2.0.0 announced. `separateRelativeImports` is
  now on by default, as on the command line: pass
  `SortOptions(separateRelativeImports: false)` to keep the 2.x output.
  `SortOptions.fromConfig(config)` reads the options from a `TidyConfig`, and
  `copyWith` changes some. `libRelativePath` is still a named parameter.
  Nothing changes on the command line (#143, #207)

  ```dart
  // 2.x
  sortImports(lines, 'my_app', false, false, false,
      separateRelativeImports: true, sortExports: true);

  // 3.0.0
  sortImports(lines, 'my_app',
      options: const SortOptions(sortExports: true));
  ```

* `package:tidy_imports/tidy_imports.dart` is the only library. The files
  that were libraries of their own (`package:tidy_imports/args.dart`,
  `config.dart`, `config_edit.dart`, `dependencies.dart`, `diff.dart`,
  `doctor.dart`, `files.dart`, `graph.dart`, `graph_export.dart`,
  `pubspec_sort.dart` and `sort.dart`) moved to `lib/src/`. Import the barrel
  instead. It exports exactly what `docs/library-api.md` documents (#328,
  #330)
* The helpers only the CLI used left the public API, with no replacement: the
  file walk (`dartFiles`, `walks`, `projectRelative`, `filePatterns`,
  `compilePatterns`, `filesNamed`, `toPosix`, `byteOrderMark`, `rewrite`,
  `standardDirectories`, `reportDirectories`), `isGenerated`, `declaresMain`,
  `githubError`, `mermaidEdgeLimit`, `drawnEdges`, `ranked`, `isAppPackage`,
  `usedWithoutImport`, `importLints`, `fixesOf`, `setConfigKeys`, and
  everything in the former `lib/args.dart` (`outputHelp`, `outputVersion`). A
  project that needs one keeps its own copy (#328, #330)
* Deleted: `rewriteForMove` (call `rewriteForMoves(lines, file: …, moves:
  {from: to}, packageName: …, packages: …)`), `ImportGraph.unreferenced` (use
  `unreachable`), `ImportGraph.libraryRoot` (`isLibraryFile` still says
  whether a file sits under a `lib/`) and the `includeFrom:` parameter of
  `dartFiles` (#329, #330)
* An `ImportGraph(edges, packages: …)` whose `packages` map has no `''` key
  now counts the root's `lib/` as a library too, so `isLibraryFile`,
  `featureOf`, `features`, `unreachable` and the metrics see the files under
  it. `ImportGraph.build`, and the constructor without `packages:`, always
  had that key and answer as before (#329, #330)
* Indented directives are read. A directive indented with spaces or a tab,
  behind a `/* */` on its line (`/* legacy */ import 'dart:io';`), or on the
  line a longer `/* */` closes on (`*/ import 'dart:io';`) was invisible to
  2.11.0. Now the sort sorts it into its group and writes it at column 0, a
  leading `/* */` kept in front; one after a closing `*/` goes on a line of
  its own, and the comment stays where a comment between imports goes. An
  annotation or an `// ignore:` on such a line moves with its import.
  `--report` counts its edge, so a file only it imports is no longer called
  unreachable, and `--move` rewrites its URI. A file 2.11.0 passed can change
  once, so `--exit-if-changed` fails once: run once without it. An indented
  line that does not read as a directive, such as `  part = 'x';` in a
  function, is still code (#148, #188, #197, #198, #212, #216)
* A run from the root walks each sub-package the way a run inside it does, as
  melos runs it: its standard folders (`lib/`, `bin/`, `test/` and the rest)
  and no others. A sub-package's `tool/`, `web/`, `example/`, `benchmark/`
  and `hook/` files, and the Dart files beside its `pubspec.yaml`, are no
  longer sorted or checked from the root, and `--sort-pubspec` leaves its
  `example/pubspec.yaml` alone. This holds for packages under `packages/`,
  packages nested in a walked folder and `workspace:` members. A member the
  `workspace:` lists inside another package's `example/` is still sorted. To
  keep sorting such a folder, name it in `include_files`: `^/tool/` in the
  package's own config, or `^/packages/core/tool/` in the root's. `--report`
  and `--move` still read every sub-package whole (#152, #190, #324)
* Configs that 2.11.0 read without a word now get a warning on stderr, which
  `--strict-config` turns into an error (exit 1): a key with no value
  (`emojis:`), an unknown key inside a `tiers` or `forbidden_imports` entry
  (`patern:`, with a guess at the key meant), an empty `tidy_imports:` key
  (the warning names the options left at the top level of the pubspec), a
  blank entry in `ignored_files`, `include_files` or `report_roots`, and a
  `forbidden_imports` rule with a blank `from` or `to`. A blank entry matched
  every file; it is now skipped. The JSON Schema rejects all of them. A
  malformed regex in `report_roots` or `forbidden_imports` now stops the sort
  and `--doctor` too, not only `--report`: one `Error:` line, exit 1, nothing
  written. Fix what the warning names (#153, #154, #155, #156, #170, #171,
  #172, #173, #203, #205)
* Option combinations that did nothing and said nothing are refused with one
  `Error:` line and exit 1, before anything is read. Drop the option the
  error names:
  * `--report` or `--doctor` with an option that shapes the sort, typed
    either way (`--report --sort-pubspec`, `--report --no-flat`, `--doctor
    --group-by-folder-depth=2`), and `--doctor` with a file argument;
  * `--report --dry-run`. `--report` writes nothing anyway;
  * `--doctor --dry-run` without `--apply`, with `--exit-if-changed` too.
    `--doctor --apply --dry-run` still shows what `--apply` would write;
  * `--stdin`, `--move` and `--moves` with `--no-sort-pubspec` or
    `--no-remove-unused`, which they already refused without the `--no-`.

  One table of modes now makes every one of these checks, so some refusals
  2.11.0 already made read differently, with the same exit 1. Two modes
  give `--doctor and --report are separate run modes. Pass one of them.` A
  mode names itself when it refuses an option (`--stdin sorts one file from
  stdin to stdout, so it does not take --diff.`), and an option without its
  mode says which modes take it (`--feature-depth only works with --report
  or --map.`). A script should read the exit code, not the sentence (#157,
  #174, #316, #317)
* `--move` refuses more moves, with one `Error:` line, exit 1 and nothing
  written:
  * a `<to>` in another package than `<from>` (a different nearest
    `pubspec.yaml`): the importers would name a package their pubspec does
    not depend on. Move such a file by hand;
  * a `<to>` reached through a link, inside a hidden folder or under a
    package's `build/`, where no run looks for it;
  * a move after which a file under `lib/` would import a file outside every
    `lib/` (`lib/billing/pay.dart` → `tool/token.dart`): no import from
    `lib/` reaches it. An import that was there before the move does not stop
    it;
  * a move that would add an import cycle or an import a `forbidden_imports`
    rule forbids. One that was there before does not stop it;
  * under `--dry-run` too, a file it could not write: the dry run runs the
    real run's write check.

  Pick another `<to>`, or fix the import first and then move (#140, #144,
  #176, #228, #278, #281, #282, #293)
* `--report --format=json` prints the JSON document every other mode now
  prints. Every key of 2.11.0's document is unchanged, and `schemaVersion`
  stays 1. It gains `tool`, `version`, `mode` (`report`), `ok`, `changed`
  (always empty), `warnings` and `errors`, and a refused or failed report now
  prints the document too, where stdout used to be empty. A consumer that
  validates the document strictly has to allow the new keys, and one that
  took empty stdout for a failure reads `ok` (#135, #261, #292)
* Only for anyone who ran an unreleased `main` from git: in `--deps
  --format=json`, `importedBy` is now `importers`, `cycle` is `cycleFiles`,
  and `packages` lists names (`http`, not `package:http`). The MCP tool
  `affected_tests` takes `paths` instead of `files`, and the MCP server
  refuses an argument a tool does not take and a `dry_run` that is not a
  boolean. `--deps`, `--mcp` and the JSON of every mode but `--report` are new
  in 3.0.0, so none of this touches a 2.11.0 user (#262, #264, #270, #292,
  #294, #330)

### Behaviour changes

* Besides the indented directives above, some of the fixes below change what
  a run writes for files that 2.11.0 passed, so `--exit-if-changed` can fail
  once after the upgrade. The cases are a `// ignore_for_file:` between
  imports under `--attach-comments` (#164), a folder and a file named like it
  under `--group-by-folder` (#165), a line with a directive and code or a
  second directive after its `;` (#256), and the files of a sub-package whose
  `tidy_imports:` key is empty, which now follow the root's config instead of
  the defaults (#154). Run once without `--exit-if-changed` to rewrite them
* A file with a directive that never ends, an import missing its `;` or its
  closing quote, is left as it is and reported: `Error: <path>: the directive
  on line 2 never ends, a ; or a quote is missing. It was left as it is.`,
  then `🚨 1 file(s) have a directive that never ends.`, and exit 1. That
  holds under `--exit-if-changed` and `--stdin`, which echoes the buffer
  unchanged. 2.11.0 moved the code up to the next `;` into the import block,
  exited 0, and the next `--exit-if-changed` passed. `sortImports` returns
  the text unchanged and sets `ImportSortData.unterminatedAt` to the line
  (#160, #181, #257, #290)
* A sub-package's own `include_files` applies when the run starts at the
  root, matched from the package's root as a run inside it matches it:
  `include_files: ["^/tool/"]` in `packages/core` sorts
  `packages/core/tool/`. It also applies to a file named on the command line,
  as a pre-commit hook names it, and to `--stdin`. A root `--exit-if-changed`
  can now fail on files that only the package's own run checked (#324, #325,
  #326, #327)
* When a package has an `l10n.yaml`, the files `flutter gen-l10n` writes are
  skipped as generated (reason `generated` in the JSON): the
  `output-localization-file` (`app_localizations.dart` by default) and its
  per-locale files, in `output-dir`, else `arb-dir`, else `lib/l10n`. Flutter
  writes them into the source with no generated header and `flutter pub get`
  writes them back, so the sort and `--exit-if-changed` fought them. Other
  files in that folder are still sorted (#323, #325)
* `--move` of a file to another folder takes the `part` files in its own
  folder along (`user.g.dart`, `user.freezed.dart`), with the same checks, and
  lists them under the move. A part not generated yet is aimed at the new
  folder. After the moves, the folders a move emptied are removed, up to the
  project root; a folder that still holds anything stays (#279, #283, #293)

### Features

* `--format=json` works for every run but `--stdin`. A sort, `--dry-run`,
  `--exit-if-changed`, `--move`, `--doctor`, `--report` and each new mode
  print one JSON document on stdout and nothing else, so a script, an editor
  or an agent need not read the text:

  ```json
  {"schemaVersion": 1, "tool": "tidy_imports", "version": "3.0.0",
   "mode": "check", "ok": false, "changed": [{"path": "lib/b.dart"}],
   "unchanged": 1, "skipped": [{"path": "lib/a.g.dart", "reason": "generated"}],
   "warnings": [], "errors": []}
  ```

  `ok` is true when the run exits 0. `changed` lists what the run wrote, or
  would write, with its `diff` under `--diff`. `warnings` and `errors` hold
  what stderr says, which does not change. A check that finds an unsorted
  file has `ok: false` and no error. `--doctor` lists `mismatches`, `{key,
  found, want, fixable, kind, message}`. `docs/ci.md` has the reference
  (#135, #195, #261, #292)
* `--deps <path>...` lists what a file imports, what imports it and the tests
  that reach it, from the graph `--report` reads. A relative import from
  another folder, a workspace member's `package:` name, a conditional
  import's second target and a `part` all count, where grep misses them. A
  neighbour in an import cycle with the file is marked `↺ cycle`.
  `--depth=<n|all>` (default 1) follows imports and importers further. Tests
  are found at any depth, through helpers too. A path can be a `package:`
  URI, and one the graph does not know is an `Error:` line and exit 1.
  `--format=json`, mode `deps`, gives each path as `{path, imports, packages,
  importers, tests, cycleFiles}` (#136, #221, #260, #262, #266, #294)
* `--where <uri-or-path>` finds the file a `package:` URI names, or the URI
  of a file: `--where package:shop_core/src/cart/cart.dart` prints
  `packages/core/lib/src/cart/cart.dart  (shop_core, member packages/core)`.
  With `--from <file>` it prints the line to paste in that file (`import
  '../../core/user.dart';`), in the form that file's package config asks for
  (`relative_imports`, `package_imports`), else the form the project already
  writes. `<file>` may not exist yet, but it cannot be a folder. A URI that
  names no file is an `Error:` line that names the closest one.
  `--format=json`, mode `where`, gives `{path, uri, package, member,
  directive}` (#137, #224, #232, #235, #236, #241, #247, #249, #250, #251,
  #265, #269, #294)
* `--affected <path>...`, or `--affected --since=<git-ref>`, names the tests a
  change reaches through `import`, `export` or `part`, at any depth, each with
  its reason: `changed`, `imports <file>`, or the shortest chain. `--since`
  asks git for what changed since the merge base with `HEAD`, committed or
  not, untracked files and both sides of a rename included. A changed file
  that is not Dart (`pubspec.yaml`, an asset) selects every test of its
  package, and a test helper that nothing imports selects every test in its
  folder. `--format=paths` prints one test a line for `| xargs -r dart test`:
  only those `dart test` can run from the root, so the tests of another
  package and those under `integration_test/` are left out, with a warning on
  stderr that says where to run them. `--format=json`, mode `affected`, gives
  `{path, because, through}` per test. `docs/ci.md` has a workflow that runs
  the affected tests on a pull request (#141, #226, #259, #271, #294, #295,
  #320, #322)
* `--map` prints a short Markdown map of the project for a person or an agent
  new to it: its packages, entry points, a table of features (files, the
  features each imports, instability), the 10 most imported files, the
  `forbidden_imports` rules, and the counts of cycles, dead files and
  forbidden imports. `--write <file>` keeps it in a file between
  `<!-- tidy_imports:map -->` markers and touches nothing else (`--map
  --write AGENTS.md`), and `--write -` prints it. With `--exit-if-changed`,
  `--write` writes nothing and fails when the block is out of date.
  `--feature-depth` overrides `feature_depth` for the table. `--format=json`,
  mode `map` (#138, #227, #273, #275, #276, #277, #294, #316, #317)
* `--move` takes a folder: every file in it moves, subfolders, assets and
  generated files too, and each Dart file in it is rewritten as one moved file
  is. `--moves <file>`, or `--moves -` for stdin, runs a batch: one `<from>
  <to>` pair a line, blank lines and `#` comments skipped, and the `dart run
  tidy_imports --move …` lines `--report` prints are read as they are. The
  project is read once, each file is rewritten once with its final URIs, and
  every pair is checked before the first rename, so one bad pair writes
  nothing. A path given twice or inside another pair's path, a `<to>` inside
  its `<from>`, and a folder that holds a `pubspec.yaml` are refused.
  `--dry-run`, `--diff` (a git rename for every moved file, so `git apply`
  replays the folder) and `--format=json` work as for one file (#140, #228,
  #280, #284, #285, #293)
* `--report` names the files that live in another feature's folder, with the
  `--move` for each:

  ```
  ┃  ! 2 files live in another feature's code:
  ┃     lib/features/cart/promo_banner.dart   only checkout uses it
  ┃       dart run tidy_imports --move lib/features/cart/promo_banner.dart lib/features/checkout/promo_banner.dart
  ```

  A file belongs elsewhere when no file of its own feature imports it and
  files of exactly one other feature do. It is shared when files of two or
  more other features import it: the new `shared_folder` key (`shared_folder:
  lib/core`, a folder under a `lib/`) says where shared files go, and without
  it the file is only named. A router or DI file that imports several
  features does not count, nor do tests or files directly in `lib/`. No
  `--move` is printed to a path that is taken or outside the file's own
  `lib/`, and a file in a cycle with the folder it would move into is not
  named. Nor are entry points, generated files, barrels, a file whose move
  would break a `forbidden_imports` rule, or one with a part in another
  folder. It is a warning: it never fails `--exit-if-changed`. The JSON gains
  a `misplaced` list of `{path, rule, suggestedPath, importers}`, and SARIF a
  `misplaced-file` rule at level `note`. The common `lib/features/<name>/`
  layout wants `feature_depth: 2` (#139, #231, #239, #242, #246, #248, #254,
  #255, #286, #287, #288, #289, #291, #318, #319, #322)
* `--mcp` starts an MCP server on stdin and stdout, so an AI coding agent
  (Claude Code, Cursor, VS Code, Windsurf, Zed) calls the modes as tools:
  `claude mcp add tidy_imports -- dart run tidy_imports --mcp`. The tools are
  `sort_imports`, `check_imports`, `import_report`, `file_deps`, `where`,
  `project_map`, `affected_tests` and `move_files` (a file, a folder or a
  `moves` batch, as a dry run unless `dry_run` is `false`). Each answers with
  its mode's JSON document, reading the config and the files fresh on every
  call. A tool that writes carries `destructiveHint`, one that reads
  `readOnlyHint`. An argument a tool does not take, a string that holds a NUL
  and a `dry_run` that is not a boolean are errors that name it. `isError` is
  true only when the tool failed, not when a check finds an unsorted file. It
  speaks MCP 2024-11-05, 2025-06-18 and 2025-11-25, with no new dependency
  (#142, #229, #263, #264, #267, #268, #270, #272, #292, #330)
* `--format=text` is accepted by every mode that takes `--format`, `--move`,
  `--moves`, `--map` and `--doctor` included (#316, #317)
* The library exports `importUri` (the URI one file writes to reach another,
  by the rule `--move` and `--where` follow), `rewriteForMoves`, `partUris`
  and `onlyExports`. `ImportSortData.unterminatedAt` is the line of a
  directive that never ends, and `sortPubspec` takes `onUnsortable:` (#137,
  #139, #140, #151, #160, #279)
* Each release from 3.0.0 on carries a signed Sigstore SLSA provenance
  attestation for the archive pub.dev serves. `SECURITY.md` says how to check
  it (#187)

### Fixes

* An `import` line inside a triple-quoted string nested in the `${…}` of
  another, the shape code generators write their templates in, was pulled out
  of the string into the import block. That changed the program and added an
  invalid `import '$uri';`. It stays in the string, for the sort, `--report`
  and `--move` (#161, #183)
* The sort turned a lone `\r` inside a multi-line string into `\n`, which
  changed the string's value. It is kept (#149, #178)
* A doc comment (`///`, `/** */`) between imports ended up right above the
  first declaration, where the analyzer reads it as that declaration's
  documentation. Under `--attach-comments`, a `// ignore_for_file:` between
  imports was attached to an import, under a group header. Both now go above
  the import block, a plain comment between them and the import or not (#164,
  #185, #210, #223)
* An annotation whose line held a raw string ending in a backslash, then a
  comment or a `//` inside a string (`@Foo(r'\') // why (`), stayed behind
  when its import moved, and annotated `main()` (#214, #222)
* A directive followed by code or by a second directive on its line (`import
  'a.dart' as a; class X {}`) is read up to its own `;`. The sort puts the
  code on a line of its own below the block and sorts each directive, and
  `--report`, `--deps` and `--move` see every URI (#256, #290)
* Without `sort_exports`, an export header above an annotation or an attached
  note was dropped, and a `--sort-exports` run added it back, so two configs
  kept rewriting each other's output. It stays as written (#163, #186)
* Blank lines piled up under a comment that sat between imports, and
  `--group-by-folder` split one folder around a sub-folder named like a file
  (`a/models.dart`, `a/models/user.dart`, `a/widgets.dart`). One blank line is
  left, and each folder is one group (#165, #184)
* `--attach-comments` was quadratic in a run of `//` lines below the imports:
  20,000 lines took 19 s, which blocked format on save. It is linear (#162,
  #182)
* `--sort-pubspec` crashed with exit 255 on a pubspec holding a YAML `.inf` or
  `.nan` (#150, #169)
* `--sort-pubspec` failed every run with exit 1 on a valid pubspec where an
  alias would sort above its anchor (`alpha: *v` above `zeta: &v ^1.0.0`), and
  said the file could not be read or written. That section keeps its order,
  with a warning, and the run exits 0. An anchor and its alias in one entry
  sort as usual (#151, #175, #258, #290)
* `part /* owner */ of 'main.dart';`, with a comment between `part` and `of`,
  was read as a `part`, which made a phantom cycle in `--report` (#158, #168)
* A package nested in a walked folder other than `packages/` (`src/server/`,
  `test/fixtures/<pkg>/`) was not in the import graph: `--report` missed its
  cycles and `--move` left its `package:` imports on the old path. It is in
  the graph now, and its imports answer to its own pubspec. Inside a package,
  `package:<its name>/` is its own `lib/`, also when the root or an outer
  package has the same name (#147, #180, #199, #200, #211, #220)
* `--report` missed some entry points: a top-level `main` that is indented,
  on the line a `/* */` closes on, or after a one-line `/* */` (`/* legacy */
  void main() …`). Their files, and what only they import, were reported as
  unreachable. A `main(` at column 0 inside a class body no longer counts
  (#189, #192, #201, #217, #218, #225)
* `--move` across the `lib/` boundary wrote a relative URI that climbs into
  `lib/` (`'../lib/src/testing/fakes.dart'`), which `avoid_relative_lib_imports`
  flags. A file outside a `lib/` reaches it by `package:` (#145, #177)
* In a run inside one package of a monorepo, a moved file's relative URI that
  climbs above that package was left as written, and pointed at nothing. It is
  re-aimed from the new folder (#146, #179)
* A refused `--move` left behind the empty folders it made for `<to>`, so a
  later move there was refused as taken. They are removed (#240, #244)
* `--doctor --apply` exited 0 when it could not read the config file it was
  to fix. It exits 1 (#194, #206)
* The warning for a config that is not valid YAML put a stray `.` after the
  parser's message (`earlier?. Using the defaults.`) (#213, #215)
* The summaries said `Sorted 1 files` and `rewrote 1 file that point at it`.
  A count of one is singular now (#159, #167)

### Docs

* `docs/agents.md`, on using tidy_imports from an AI agent: a block to paste
  into `AGENTS.md` or `CLAUDE.md`, a Claude Code hook that sorts each file the
  agent writes, the MCP setup for Claude Code, Cursor and VS Code, and what
  each command tells the agent (#134, #230, #252, #253, #274, #292)
* `docs/governance.md`, `docs/roadmap.md`, the security requirements and
  assurance case in `docs/security.md`, and the vulnerability process in
  `SECURITY.md`, for the OpenSSF Best Practices Silver level (#187)
* An `include_files` entry takes a package it reaches whole, `tool/` and
  `example/` too. The docs say so and point to `workspace:` for packages that
  should be checked the same from the root and from inside (#191, #219)
* The first `docs/library-api.md` example compiles and keeps a CRLF file's
  line endings, and the `reportSarif` row has the real signature (#237, #238)
* The `--report` example in the README and `docs/import-graph.md` is what the
  binary prints (#243, #245)
* `docs/cleanup.md`'s `--remove-duplicates` example and the list of run modes
  in `docs/getting-started.md` match the CLI (#233, #234)

## 2.11.0 (2026-12-03)

`--move` moves a Dart file and rewrites every import that points at it,
`--report` checks architecture rules, the sort check can print its diff and
mark unsorted files in a pull request, `--stdin` sorts an editor's buffer, and
the packages a pub `workspace:` lists are found wherever they sit. Also fixes
to the sorter, the config reader and `--report`, several of them for a file
left wrong in a way that `--exit-if-changed` passed.

### Behaviour changes

* The packages the root pubspec's `workspace:` lists (Dart 3.6+, read by melos
  7+) are found wherever they sit, not only under `packages/`. Each one is
  sorted as its own package, with its own config and, under `--sort-pubspec`,
  its own pubspec. `--report` resolves it, including an `example/` app the
  list names. A member a run used to skip, such as `apps/mobile`, is now
  checked, so `--exit-if-changed` and `--report --exit-if-changed` can fail
  on it. A member that is also under `packages/` or in `include_files` is
  sorted once. Of pub's glob syntax, only `*` within one folder name is read
  (`apps/*`). An entry that names no package, or one outside the project or
  behind a link, is left out without a warning. Members are looked for only
  in the folders the entries name, so a folder elsewhere that cannot be
  listed, such as a Docker volume, does not fail the run (#79, #98, #103)
* `--report --exit-if-changed` fails when the patterns or `ignored_files` leave
  no file in scope. It prints the report, then `🚨 --exit-if-changed with no
  file in scope. Check the patterns and ignored_files.`, and exits 1. Before,
  a pattern with a typo (`"lib/fetaures/"`) printed check marks and passed,
  as the sort did before #64. Files named one by one that the report leaves
  out still pass, as #91 decided for the sort (#111, #120)
* Three of the fixes below change what a run writes for files that 2.10.1
  passed, so `--exit-if-changed` can fail once after the upgrade. The three
  cases are a group header with a blank line under it (#116), a group header
  written a second time inside its group under `--attach-comments` (#115),
  and, under `--sort-pubspec`, a pubspec with a quoted dependency name
  (#112). Run once without `--exit-if-changed` to rewrite them

### Features

* `forbidden_imports` in the config: a list of `{from, to}` regular
  expressions on the project-relative path with a leading slash, the path
  `ignored_files` sees (`from: /domain/`, `to: /data/`). `--report` lists
  each import, export or `part` from a file matching `from` to a file
  matching `to` (`✖ 1 import breaks a forbidden_imports rule:`, then
  `lib/domain/user.dart → lib/data/user_dto.dart`), draws it red in Mermaid
  and DOT, and fails `--report --exit-if-changed` on it. The JSON gains a
  top-level `forbidden` list of `{from, to}`, empty when no import breaks a
  rule. `schemaVersion` stays 1. A rule without both keys, or with a
  back-reference (`\1`, `\k<name>`, which Dart reads as another character),
  is skipped with a warning, or an error under `--strict-config`, and the
  JSON Schema rejects it. A malformed pattern stops the run with exit 1 (#76,
  #96, #110, #114)
* `--diff`, beside `--dry-run` or `--exit-if-changed`, prints a unified diff
  of each file that would change after the summary, so a failing CI job shows
  the fix without a local run. Under `--sort-pubspec`, `pubspec.yaml` is
  diffed too. The diff shows what a write would change: CRLF, a missing final
  newline (`\ No newline at end of file`) and a byte order mark appear as they
  are. Paths are project-relative with git's `a/` and `b/` prefixes. The
  output applies with `patch -p1` or `git apply`, including a file name with
  a space. `--remove-unused` fixes are not diffed. Without one of the two
  flags, or beside `--report` or `--doctor`, `--diff` is an error (exit 1)
  (#77, #97, #101, #102)
* `--format=github`, beside `--exit-if-changed` or `--dry-run`, keeps the
  usual output and adds a GitHub Actions annotation for each file that needs
  sorting (`::error file=<absolute path>,line=1::Imports are not sorted. Run
  dart run tidy_imports.`). A `pubspec.yaml` that `--sort-pubspec` would
  reorder gets one too. The runner makes the absolute path relative to the
  checkout, so a package checked from a subfolder is marked on the right
  file. With `--dry-run`, the files are marked and the step passes (#78, #99)
* `--report --format=sarif` writes the findings as a SARIF 2.1.0 log for
  `github/codeql-action/upload-sarif`, one result on line 1 of a file for
  each finding. There are four rules: `import-cycle`, `forbidden-import` and
  `dev-only-import` (errors), and `unreachable-file` (a warning). Unused and
  test-only dependencies stay out of the log, as they stay out of the exit
  code. Paths are absolute `file:` URIs, so a package in a subfolder is
  placed right. `docs/ci.md` has a recipe for this and for `--format=github`.
  A `--format` outside its mode is an error: `github` with `--report`,
  `--doctor` or a run that writes, and `sarif` without `--report`.
  `--format=text`, which was an error without `--report`, is now accepted
  (#78, #99)
* `--stdin=<path>` reads a file from stdin and writes it sorted to stdout,
  writing nothing to disk, for an editor's format on save. The path, saved or
  not, picks the package, its config, `lib/` and `ignored_files` as the file
  on disk would, also when it is spelled through a link above the project. A
  file a run would leave alone (outside the scanned folders, ignored,
  generated or already sorted) comes back byte for byte, with exit 0. Input
  that is not UTF-8 comes back unchanged, with `Error: could not read
  <path>` and exit 1. A file argument, `--report`, `--doctor`,
  `--exit-if-changed`, `--diff`, `--format`, or a typed `--sort-pubspec` or
  `--remove-unused` is an error. `sort_pubspec` and `remove_unused` set in
  the config are skipped. `docs/editors.md` has a VS Code recipe (#80, #100,
  #104)
* The library exports what the new flags are built on: `ForbiddenImport`,
  `ImportGraph.forbidden()`, `unifiedDiff`, `reportSarif`, `githubError`,
  `walks`, `byteOrderMark` and `rewriteForMove`. `reportJson`, `toMermaid`
  and `toDot` take `forbidden:`, and `unifiedDiff` takes `renamedTo:` (#96,
  #97, #99, #100, #129)
* `--move <from> <to>` moves a Dart file and rewrites every `import`,
  `export`, `part` and `part of` that points at it, in every file `--report`
  reads, each target of a conditional import included. A URI keeps the form it
  was written in: relative stays relative, `package:` stays `package:`, and a
  file in another package is reached with `package:`. The moved file's own
  relative URIs are rewritten so they still reach the same files, and the
  files it touched are sorted with the run's options. A path outside the
  project, a `<from>` that is not a Dart file the run walks, and a `<to>` that
  exists or does not end in `.dart` are refused with one `Error:` line, exit 1
  and nothing written, and so is a file to rewrite that cannot be written.
  `--dry-run` writes nothing; `--diff` shows each change, the moved file as a
  git rename that `git apply` replays. It moves one file: no folder, no glob,
  no path inside YAML. It does not look for a cycle the move creates;
  `--report` does (#106, #129, #133)

### Bug Fixes

* `filePatterns`, `projectRelative`, `rewrite`, `isGenerated` and
  `isAppPackage` are exported from `package:tidy_imports/tidy_imports.dart`.
  The CLI used them, but a library user had to import them from the
  individual `lib/` files. A test now fails on any public `lib/` name that
  the barrel leaves out (#95, #105)
* A file argument given as an absolute path through a link above the project
  (`$PWD/lib/a.dart`, where `$PWD` is a linked folder) now names that file.
  It was read as a pattern that matched nothing, so `--exit-if-changed`
  failed with `no Dart file to check` and a plain run sorted nothing (#104,
  #100)
* `--doctor` reads `analyzer: errors: <rule>: false` as off, and `ignore` in
  any case (`IGNORE`), as the analyzer does. It reported a fight on a lint
  the analyzer had silenced, `--doctor --exit-if-changed` failed, and
  `--apply` wrote `flat: true`, which nobody needed (#107, #114)
* A `tiers` name ending in whitespace, or a blank one, added one more header
  line on every run once `dart format` had trimmed it, so `--exit-if-changed`
  never passed. The header is now written trimmed, and an untrimmed one that
  an earlier version wrote is still read as the tool's own (#108, #114)
* `--sort-pubspec` sorted a quoted dependency (`"path":`) by its quote
  character, which put it at the top of the section. That is the order the
  `sort_pub_dependencies` lint reports, so a pubspec that passed the lint was
  rewritten into one that fails it. A quoted dependency is now sorted by its
  name (#112, #114)
* An empty `test_import_prefixes` entry made every project import a test
  double, because every file name starts with it. It is now skipped with a
  warning, or an error under `--strict-config`, and the JSON Schema rejects
  it (#113, #114)
* Under `--attach-comments`, a note above a group header took the header
  along, so the header was written a second time inside the group. A note
  above a group header is no longer attached. It goes below the block, as
  `docs/output-shape.md` lists (#115, #119)
* A group header with a blank line under it, which is what deleting the
  group's only import leaves, was not read as the tool's own. It was doubled
  above its import, moved below the block into the code, or left above the
  code, and `--exit-if-changed` passed. It is now dropped, or written once
  above its import (#116, #119)
* An annotation with a `//` note between it and its import stayed behind
  when the import moved. It then annotated whatever followed the block
  (`main()`), or nothing, and the file no longer compiled. The annotation and
  the note now move with the import, with `--attach-comments` on or off. A
  file that an earlier version already broke this way is not repaired (#117,
  #119)
* An annotation separated from its import by a blank line, a `///` line or a
  `/* */` comment stayed behind when the import moved, and annotated `main()`
  or whatever followed the block, with `--exit-if-changed` passing. It now
  moves with the import, and the lines between them are kept as written
  (#121, #122, #131, #132)
* Under `--attach-comments`, a `/* */` note right above an import, on one
  line or several, stayed below the block while a `//` note in the same place
  moved. It now moves the same way. A doc comment (`///`, `/** */`) is still
  never attached (#123, #128)
* `--report` read a `part of` split by a tab, two spaces or a line break
  (`part\tof`, `part  of`, `part` / `of '…'`) as an import of the file that
  owns the part. That showed up as a cycle, a finding that fails `--report
  --exit-if-changed` (#118, #120)

### Docs

* README checked against the CLI; it lists the keys that have no flag (#109)
* The README opens on a banner, with the demo GIF back at the top (#124)

## 2.10.1 (2026-12-01)

The pre-commit hooks sort only the staged files, and a test now guards the
"second run changes the file" class of bug for good.

### Behaviour changes

* The pre-commit hooks (`dart-import-sorter`, `flutter-import-sorter`) run
  `dart run tidy_imports` on the staged `.dart` files instead of the whole
  project, one run at a time. If your `.pre-commit-config.yaml` passes a
  pattern in `args:`, it now adds files instead of narrowing the run: move it
  to `files:`, or set `pass_filenames: false` to keep the whole-project run.
  `sort_pubspec` and `remove_unused` still act on the whole project (#72, #92)
* `--exit-if-changed` passes when every argument names an existing file the
  run leaves out, such as a commit of only `example/` or `tool/` files. A
  pattern that matches nothing still fails, as #64 made it (#91)

### Tests

* A seeded test sorts 1,200 generated import blocks twice and fails if the
  second pass changes anything, the kind of bug #41, #49 and #66 were. It
  prints the input that reproduces a failure (#73)

### CI

* The checkout token is no longer kept in `.git/config`, and the `coverage`
  tool is pinned (#70)

## 2.10.0 (2026-12-01)

Sub-package pubspecs are sorted from the root, `--report` points out a runtime
dependency only tests use, and two fixes from the review of 2.9.0.

### Behaviour changes

* `--sort-pubspec` (or `sort_pubspec: true`) on a run from the root also sorts
  the pubspec of each sub-package whose Dart files the run covers, under
  `packages/` or brought in by `include_files`. A sub-package with a config of
  its own decides by its own `sort_pubspec`, as a run inside it (melos) does; a
  typed `--sort-pubspec` / `--no-sort-pubspec` still wins. A package the run
  does not cover is not read, so a run narrowed to the staged files leaves the
  other packages alone. Each pubspec gets the root one's guards: a sort that
  would change what it says is refused, and the byte order mark and CRLF are
  kept. With `--exit-if-changed`, an unsorted sub-package pubspec now fails
  the check; run once without it to sort them (#74, #84, #85)

### Features

* `--report` warns about a package under `dependencies:` that only `test/`,
  `tool/`, `example/`, `benchmark/` or `integration_test/` import: every
  package that depends on this one downloads and resolves it for nothing. Like
  an unused dependency it is a warning and never fails `--report
  --exit-if-changed`. Apps (`publish_to: none`, or a `lib/main.dart`) are
  skipped. In the JSON it is `dependencies.testOnly`, shaped like `devOnly`;
  `schemaVersion` stays 1 (#75, #86)

### Bug Fixes

* The sort summary counted the generated files #71 leaves alone as checked:
  10 files, 3 of them mocks, printed `Checked 10 files`. It counts the files
  it looked at and names the rest: `Checked 7 files, 0 need sorting, 3
  generated left alone` (#82)
* `--remove-duplicates` with three or more copies carrying different
  annotations or notes put one of them on the kept copy twice. Each annotation
  and each note now moves over once, and a note moves over whole (#83, #87,
  #88)

## 2.9.0 (2026-12-01)

Generated files are left to their generator, and eight fixes from an audit of
the whole tool. One could cost you a file: a write
that failed halfway, on a full disk, left the file empty. Two could let CI pass
on something it never checked: `--exit-if-changed` with a pattern that matched
nothing, and a pattern that matched more than it should because of the folder
the project was cloned into.

### Behaviour changes

* Positional patterns are matched against the path from the project root,
  leading slash included (`/lib/main.dart`), like `ignored_files`,
  `include_files` and `report_roots`. They used to see the absolute path, so
  `dart run tidy_imports test` sorted every file of a project cloned into
  `contest_app/`, and `^/lib/` matched nothing. A pattern written against the
  absolute path stops matching (#65)
* A sub-package with a config of its own (`packages/core/tidy_imports.yaml`, or
  a `tidy_imports:` block in its pubspec) is sorted by it on a run from the
  root, as a run inside the package already did. The two used to undo each
  other. Its `ignored_files` read the path from the sub-package root; a
  sub-package without a config keeps the root one (#63)
* `--exit-if-changed` fails when no Dart file is left to check, as
  `--report --exit-if-changed` already did (#64)
* A scanned directory that is itself a link (`lib/`, `packages/`) is not walked:
  the files it pointed at, outside the project, were sorted and rewritten (#69)

### Features

* A file that opens with build_runner's `// GENERATED CODE - DO NOT MODIFY BY
  HAND` (injectable, auto_route and every other source_gen builder) or
  mockito's `// Mocks generated by Mockito` header is no longer sorted. The
  next `build_runner build` wrote it back, so `--exit-if-changed` failed after
  every regeneration unless `ignored_files` listed it. `--report` still reads
  it (#71)

### Bug Fixes

* A write that fails partway puts the file's old bytes back before reporting
  the error. Opening a file for a write empties it, so a full disk left the
  source file, the pubspec or the config truncated (#62)
* `--remove-duplicates` under `--flat` or `--no-comments` settles in one run.
  An annotation on one copy kept both copies on the first run and dropped one
  on the second; an annotation or a note on a dropped copy now moves onto the
  kept one (#66)
* `--doctor --apply` lets the first line break decide CRLF, as #52 did for
  Dart files and `--sort-pubspec`. One CRLF line turned the whole pubspec CRLF
  (#67)
* A `tiers` entry with a blank `pattern` took every import. It is skipped now,
  with a config issue, and the JSON Schema rejects it (#68)

## 2.8.0 (2026-11-30)

Editor and hook support, a JSON Schema for the config file, and eight fixes.
Two of them could cost you something: a wrapped annotation on an import could
end up on `main()`, and `--sort-pubspec --exit-if-changed` passed on two
pubspec layouts it never sorted.

### Behaviour changes

* An argument that names an existing file matches **that file alone**.
  `dart run tidy_imports lib/main.dart` used to read the path as a regular
  expression and also sort `packages/app/lib/main.dart` and
  `lib/mainxdart.dart`; on Windows, `lib\main.dart` matched nothing. Every other
  argument is still a regular expression (#47)
* `--report` resolves a package that `include_files` brings in (`apps/mobile/`
  with a `pubspec.yaml` of its own), the way it already did under `packages/`.
  Its cycles and dead `lib/src/` files are now reported, so
  `--report --exit-if-changed` can find something new there. Its files also
  leave the root's dependency audit: a root dependency only that package
  imports is now reported as unused, which is a warning, never a failure (#33)
* The first line break decides whether a file is CRLF, as it does for
  `dart format`. One stray CRLF line used to turn a whole LF file into CRLF
  (#52)

### Features

* `--help` ends with where the docs and the issue tracker are (#30)
* `tidy_imports.schema.json`: autocomplete, hover docs and inline errors for
  `tidy_imports.yaml` in any editor with the YAML language server, through a
  `# yaml-language-server: $schema=…` first line. See
  [Configuration](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/configuration.md#the-standalone-file)
  (#32)

### Bug Fixes

* An annotation `dart format` had wrapped over several lines (`@Deprecated(`
  … `)`) above an import that is not the first one stayed behind when the
  import moved, and annotated `main()`, or nothing at all. It moves with its
  import now, as a one-line annotation already did. An annotation never spans
  another directive, so a file that does not compile yet cannot fold one
  import into the annotation of the next (#49)
* `--sort-pubspec` skipped a dependency section indented with four spaces, and
  stopped at a comment written at column 0 inside one; `--exit-if-changed`
  passed on both. The entry indent is read from the section, and a comment at
  any column travels with the entry below it (#50, #51)
* `--doctor` read no language version from an SDK constraint written upper
  bound first (`"<4.0.0 >=3.13.0"`), so it missed a fight with `dart format`
  3.13+ (#53)
* `--sort-pubspec` and `--doctor --apply` dropped a UTF-8 byte order mark from
  the file they rewrote (#54)

### Docs

* [Editors, git hooks and melos](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/editors.md):
  a VS Code task, an Android Studio / IntelliJ external tool, lefthook
  pre-commit jobs and melos workspace scripts (#31)

## 2.7.3 (2026-11-27)

Fixes only.

### Bug Fixes

* Under `--no-comments` or `--flat` there is no header above the import
  block. If the import that sorts first had a comment (`attach_comments`) or an
  annotation attached, the next run read it as the file's own header and moved
  it above the block. So a sorted file changed again, and
  `--exit-if-changed` failed right after `dart run tidy_imports`. These lines
  are now written where the next run reads them: above the block, with a blank
  line under them. An `// ignore:` directly above the import stays with it
  (#41)
* `--doctor` decided whether `dart format` writes a blank line between import
  sections from the SDK it ran on. `dart format` decides it from the package's
  language version, the lower bound of `environment: sdk:`. So on Dart 3.13+,
  every package below language 3.13 got a "fight" that did not exist:
  `--doctor --exit-if-changed` failed CI and `--apply` wrote keys nobody
  needed. The doctor now reads `environment: sdk:` (#43)
* `--doctor` showed an `analysis_options.yaml` found in a parent folder as a
  path with its leading `/` cut off. It shows the full path now

## 2.7.2 (2026-11-26)

No code changes: this release brings the README and docs on `main` to pub.dev.

### Docs

* The README shows the OpenSSF Best Practices badge (passing level)
* Security reports and conduct concerns go to franklyn.dev.mobile@gmail.com,
  or to GitHub's private vulnerability reporting
* The README and `llms.txt` point AI assistants at the up-to-date docs on
  Context7

### Maintenance

* Releases are published to pub.dev by GitHub Actions when the version tag is
  pushed, instead of by hand

## 2.7.1 (2026-11-25)

Fixes, and a README that says when you need the tool — and when you don't.

### Behaviour change

* In a monorepo, a sub-package's own imports move from the Package group to
  the Project group, where a run inside that package always put them. Expect
  a one-time diff in `packages/*/` when you run from the root

### Bug Fixes

* A file under `packages/<name>/` — or under any `include_files` folder with a
  `pubspec.yaml` of its own — was sorted as the root package. Its own
  `package:<name>/` imports went under Package, and a run inside the
  sub-package, the way melos runs it, moved them back under Project: the two
  runs undid each other. Each file is now sorted as the package of the nearest
  `pubspec.yaml` above it, and `--relative-imports` / `--package-imports` work
  inside a sub-package's `lib/` too
* `--sort-pubspec` skipped, without a word, a section whose header carries a
  comment (`dependencies: # runtime`), and `--exit-if-changed` passed
* A directory that cannot be listed ended the run — and `--report` — in a
  `PathAccessException` stack trace. It is one error line and exit 1 now

### Docs

* README: when `dart fix`, your editor's *Organize Imports* or import_sorter is
  already enough, and what this adds; an FAQ in the words people search with
* `llms.txt` indexes the docs for AI assistants; the pub.dev description and
  the Example tab say what the tool does in one read
* Contributing: a five-minute first contribution, lighter issue and PR
  templates, questions go to Discussions

### CI

* Workflows run with a read-only token, actions pinned to a commit SHA, and
  timeouts; `pana` holds the pub.dev score at 160/160; PRs get a dependency
  review; OpenSSF Scorecard runs on `main`

## 2.7.0 (2026-11-03)

### Features

* `include_files` brings Dart files outside the scanned directories — an
  `apps/` folder, a lone script — into the sort and into `--report` (#24).
  Regexes on the project-relative path, like `ignored_files`, which still wins;
  a positional pattern narrows the combined set. Unset, nothing changes.
  Contributed by Francesco Amonini

## 2.6.1 (2026-10-08)

Fixes only. Three of them could cost you something: `--sort-pubspec` could
write a pubspec that no longer parsed, an annotation on an import could end up
on `main()`, and `--remove-unused --exit-if-changed` passed on a project the
next run would change.

### Bug Fixes

* `--sort-pubspec` stopped at a blank line or a comment inside a dependency,
  so the values below it went with the *next* entry — a `git:` block lost its
  `ref:` and the result did not parse. The block now stays whole, and the
  result is parsed back before it is written: a sort that would change what
  the file says is refused with an error, never written
* `--sort-pubspec` reported a sorted pubspec without a final newline as
  unsorted, and turned the last line of a CRLF file into LF when it moved it
* An annotation above an import or export that is not the first one
  (`@Deprecated(…)`) stayed behind when the directive moved, and annotated
  whatever followed the block — `main()`, or nothing, which does not compile.
  It now moves with its directive
* `--attach-comments` was not stable when the commented import sorts first in
  its group: the next run read the note as the file's header and moved it
* `--remove-unused --exit-if-changed` passed when `dart fix` found unused
  imports, since `dart fix --dry-run` exits 0 either way. It fails now. And it
  says, in a warning, that file patterns and `ignored_files` do not narrow it
* A file that could not be written (read-only, locked) ended the run in a
  stack trace with the rest of the project unsorted. It is one error line now,
  the run goes on, and it exits 1. The same goes for `--sort-pubspec` and
  `--doctor --apply`
* A UTF-8 byte order mark was dropped when a file was rewritten
* A pattern after `--` that starts with `-` was ignored by the sort, and made
  `--report` crash
* `group_project_by_folder_depth` below 0 is reported, as the flag already was
* `--exit-if-changed` printed "Checked 0 files" on a clean run; it counts the
  files it checked now. Paths print with `/` on Windows too
* A line of spaces below the directives counted as code
* `--doctor`: `blank_lines: false` is a fight with `dart format` 3.13+, which
  puts the blank lines back — it was treated as the way out of one. Folder
  grouping is no longer told to turn on `separate_relative_imports`, which
  changes nothing under it. A rule written with no value is off, as the
  analyzer reads it. A project on a UNC path (`\\server\share`, `\\wsl$`) has
  its `analysis_options.yaml` read instead of a false all-clear
* `--report`: of two sub-packages with the same name, a `package:` import goes
  to the one the importing file is in. `Future main()` counts as an entry
  point. `--format=json` with nothing to scan still carries `dependencies`

### Docs

* Contributor notes moved to
  [`docs/architecture.md`](https://github.com/Franklyn-R-Silva/tidy_imports/blob/main/docs/architecture.md);
  `CONTRIBUTING.md` points newcomers at issues, Discussions and
  `good first issue`, and lists every source file
* `SECURITY.md` named `1.x` as the supported line

## 2.6.0 (2026-09-25)

The tool stops waiting to be told.

Every option that agrees with a lint was something you had to know to look
for: `--flat` exists because of `directives_ordering`, and nothing said so to
someone who had that lint switched on. `--doctor` reads `analysis_options.yaml`
— the nearest one, following its `include:` chain — and says which options the
lints in force want, which settings fight them, and when two of them contradict
each other. `--doctor --apply` writes the answer into the config.

The same directives it already read on every run now answer two more
questions. `--report` draws the import graph as Mermaid — which GitHub renders
in a README or a pull request — as Graphviz DOT, or as JSON, and adds the most
imported files, the files that import the most, and how the features of `lib/`
couple. And it checks the imports against `pubspec.yaml`: a dependency nothing
imports, and a dev dependency that `lib/` quietly ships to everyone who depends
on the package.

And two ways to write outside the lines. The file walk followed links, so in a
monorepo with a Flutter app under `packages/` the sorter went through
`.plugin_symlinks/` into the pub cache and rewrote plugin sources that belong
to no project. And `--relative-imports` replaced only the first URI on the
first line: an import whose URI sat on the next line kept its `package:` text
but was filed as relative.

### Features

* `--doctor`: checks the configuration against `directives_ordering`,
  `prefer_relative_imports`, `always_use_package_imports` and `dart format`
  3.13+, and names the file each rule came from. Conflicts, fights and
  suggestions; `--apply` writes the fixes into `tidy_imports.yaml` or the
  pubspec block, keeping comments and CRLF, and parses the result back before
  writing. `--doctor --exit-if-changed` fails on a conflict or a fight
* `--package-imports` (`package_imports`): the opposite of
  `--relative-imports`, for `always_use_package_imports`. The two are never
  applied together — a config asking for both gets neither, with a warning
* `--report --format=mermaid|dot|json`: the import graph for a README, a pull
  request, Graphviz or your own tooling. Features are boxed, cycles red, dead
  files dashed; only the artifact goes to stdout. JSON carries a
  `schemaVersion`
* `--report` metrics: most imported files, files that import the most, and
  per-feature coupling — imports in and out, and instability — with the
  heaviest pairs. `feature_depth` / `--feature-depth` sets what a feature is
* `--report` checks imports against `pubspec.yaml`: dependencies nothing
  imports, and packages imported from `lib/`, `bin/` or `hook/` that are only dev
  dependencies. `ignored_dependencies` keeps a font, a generator or a plugin
  out of it

### Bug fixes

* the file walk no longer follows links, and skips hidden directories and a
  package's `build/` — it used to rewrite plugin sources in the pub cache
  through a Flutter app's `.plugin_symlinks/`
* `--relative-imports` rewrites every URI of a directive: one on the line after
  the keyword, and every target of a conditional import
* a block comment after a directive's semicolon — `import 'x.dart'; /* why */`
  — no longer stops it being a directive: it used to slide out of the sorted
  block, and `--report` lost its edge
* a path quoted inside a comment in a directive is never read as a URI: it
  was a phantom graph edge, and counted as a dependency in use
* a double-quoted URI with an apostrophe (`"it's.dart"`) is read whole, not
  cut at the apostrophe
* `lcov.info` is no longer published in the package

### Behaviour change

* `--report --exit-if-changed` can now fail on a dev dependency imported from
  `lib/`, `bin/` or `hook/` — a real defect for every consumer. An unused
  dependency is only a warning and never fails it, since a font, a plugin or a
  generator is used without an import

### Docs

* README rebuilt as a landing page, with the demo GIF on top; the full
  reference moved to `docs/`
* pub.dev shows screenshots, and links the documentation

## 2.5.0 (2026-09-21)

Four ways to lose work, all of them quiet.

`--flat` wrote no blank line anywhere. `dart format` 3.13+ writes one at every
import section boundary, so the formatter added all three and the next `--flat`
run took them away again — the same fight issue #1 settled for the grouped
output, still running in the one mode that had no separator at all. Every run
of either tool produced a diff, forever. `--flat` now writes those lines
itself, and `--no-blank-lines` still gives back the tight run: the lint reads
order, not spacing.

Turning `--attach-comments` back off corrupted the block it had written, and
the corruption was a fixed point. The header above an attached note stopped
being recognised as one, so it stayed behind as body text while a second copy
was written above the import — and the next run read that as already sorted, so
nothing ever repaired the file. One flag dropped from one command line, and the
block never recovered.

A directive whose keyword *ends* the line — `import` with its URI on the next
one, which is legal Dart and which the import graph already read — was not a
directive to the sorter, which matched `import ` with a trailing space. It slid
out of the sorted block: exactly the failure the multi-line scanner exists to
prevent.

And three user errors still arrived as stack traces, in a tool whose stated
design is that each of them is a sentence: a misspelled flag, a `pubspec.yaml`
with no `name:`, and — one release after "a config that says when it failed" —
a config file that does not parse at all.

### Bug fixes

* `--flat` writes a blank line at each section boundary, so it stops undoing
  `dart format` 3.13+ (issue #1, in flat mode)
* turning `--attach-comments` off no longer duplicates the group header and
  orphans the note under it, and the state it used to leave behind is no longer
  read as already sorted
* a directive whose keyword ends the line is sorted like any other
* a misspelled flag is one error line and exit 1, not an `ArgParserException`
  with eight frames of `package:args` under it
* a `pubspec.yaml` that does not parse, or that declares no `name:`, is an
  error naming the problem instead of a `YamlException` or a bare `TypeError`
* a `tidy_imports.yaml` that does not parse is a configuration issue like any
  other — reported with its line and column, then run past on the defaults
* a `pubspec.lock` in an unexpected shape costs plugin-registrant skipping, not
  the run

### Features

* `declaresMain`, `standardDirectories` and `reportDirectories` are exported
  from the package barrel, where every other public symbol already was

### Docs

* README: a contents map, an exit-code table, a section on `--attach-comments`
  — the one option with no prose anywhere — and a "Using it as a library"
  section covering the whole public surface
* README: the `--flat` section no longer claims exports move without
  `--sort-exports`, and says where the blank lines now go
* `tool/check_version_sync.dart` also checks the two version numbers the README
  tells people to copy, which had drifted to `^1.5.0` and `v1.1.0`

## 2.4.0 (2026-09-18)

A configuration could fail without saying anything.

A standalone `tidy_imports.yaml` written in the `pubspec.yaml` shape — every
option wrapped in a `tidy_imports:` key — parsed cleanly, matched no key the
reader looks for, and was replaced by the defaults. No error, no warning: the
run reported success while doing the opposite of what the file said. It was
found on a project whose `ignored_files` was supposed to keep a 555-file
generated SDK out of the scan; the file had been inert for weeks, and the only
symptom was a file count nobody had reason to question.

Unknown keys were the same silence with a smaller blast radius: `sort_export`
for `sort_exports` simply did not exist, and neither did the behaviour asked
for. Values of the wrong type were the opposite failure — `emojis: "yes"` threw
`type 'String' is not a subtype of type 'bool?' in type cast`, which is loud
but names no key, so the one fact needed to fix it was the one left out.

All three now produce a sentence naming the key, and a near miss names the
option it was probably meant to be. The envelope is read rather than refused,
so no existing project breaks on upgrade — it is reported, not obeyed in
silence. `--strict-config` turns every one of them into an error and exits
before the first file is touched, for CI, where a warning nobody reads is the
same as no warning at all.

### Features

* `--strict-config`: exit 1 on a configuration problem instead of warning
* `TidyConfig.issues` carries what was wrong with a config, so `lib/` reports
  it as data and `bin/` stays the only place that prints
* `TidyConfig.fromStandalone` reads a standalone config file, unwrapping the
  `tidy_imports:` envelope and reporting it

### Bug fixes

* a standalone `tidy_imports.yaml` in the pubspec shape configured nothing, in
  silence — it now configures, and says so
* an unknown or misspelled option is named instead of dropped
* a value of the wrong type — including a malformed `tiers` entry, or a file
  that is not a map at all — is reported instead of throwing a bare `TypeError`

### Docs

* `example/example.dart` now runs one demonstration per option — the twelve
  shapes `sortImports` takes, plus `sortPubspec`, the graph behind `--report`,
  the path helpers, and a config being read and criticised

## 2.3.0 (2026-09-18)

`--attach-comments` / `attach_comments:`, off by default, keeps a `//` note
written directly above an import with that import.

Without it the note is not part of the directive, so rebuilding the block
leaves it behind — below the sorted imports, now explaining whatever follows
it, and with the group header above it duplicated. That has been the behaviour
since at least 1.4.0; it surfaced on a 2343-file app where several imports
carry a paragraph explaining why they exist.

It is opt-in because it moves comments that are already in a file, and a
project that has learned to write around the old behaviour should not have its
diff rewritten by an upgrade.

The note above the *first* directive is untouched either way: a licence header,
or one of our own group comments, belongs at the top of the file. A `///` doc
comment is never attached — it documents a declaration, not a directive.

### Features

* `--attach-comments` / `attach_comments:` and the `attachComments` parameter
  on `sortImports`

## 2.2.1 (2026-09-18)

`--report` read a root-relative URI as nothing at all.

`export '/features/login/screens/login_screen.dart';` is how FlutterFlow writes
its barrels, and Dart resolves it against the importing package's `lib/`. 2.2.0
returned null for the whole form — a review verifier had argued Dart has no
root-relative URI, and the argument was wrong. Every file such a barrel exported
lost its incoming edge.

Found on a real 2343-file Flutter app the first time the report ran on one: 63
files listed as unreachable, among them the login screen, the settings screen
and half the order module, all of them reached through one `lib/index.dart`
with 38 root-relative exports. With the form resolved the same list is 7 — and
those seven are genuinely dead.

### Bug Fixes

* `resolveUri`: a leading `/` resolves against the `lib/` of the importing
  file's own package, sub-packages included; outside a `lib/` there is no root
  to resolve against and it stays null

## 2.2.0 (2026-09-18)

A review of `--report` — five reviewers, one lens each, then three adversarial
verifiers per finding — confirmed twenty things wrong with the first version.
Four of them made the report lie in ordinary Flutter projects; this release
fixes all twenty.

**The graph is built from the whole project now.** It used to be built from
the sorter's file set, after positional patterns and `ignored_files` had
trimmed it — so a filtered-out file contributed no edges, and everything it
imported looked dead. Ignore `\.config\.dart$` and every service the
injectable output was the only importer of was reported; run
`--report "lib/features/"` and a cycle crossing that boundary vanished. Patterns
and `ignored_files` now narrow what is *printed*, never what is *read*. That is
also how a cycle inside generated code — `flutter gen-l10n` output is the stock
example — gets out of the way without losing its edges. Importers under
`example/`, `tool/`, `web/` and `benchmark/` are read too; they were never
scanned, so a `lib/` file used only from there was reported.

**Entry points are recognised, not hard-coded.** Only `lib/main.dart` and
`lib/<package>.dart` counted, so every Flutter flavour main, every `lib/` script
with a `main()`, and every public library of a pub package (`package:foo/
testing.dart` — imported by consumers, never by the package itself) was a
permanent finding, and `--report --exit-if-changed` could never pass. Roots now
include `lib/main_*.dart`, any `lib/` file declaring a top-level `main()`
(comments and strings excluded), the plugin registrant, a `report_roots` list
in the config, and — for a library, meaning no `publish_to: none` and no
`lib/main.dart` — every file outside `lib/src/`.

**Cycle arrows follow real edges.** A group was sorted alphabetically and
joined with `→`, which claimed imports no file declares: for `a → c → b → a`
the report printed `a → b → c → a`, and a developer following it to cut the
right import opened the wrong file. Each group is now drawn as a shortest
closed walk along edges that exist, with the rest of the group counted.

**Dead files are the unreachable ones.** In-degree zero was one layer deep: a
dead barrel hid everything it exported, and a pair of dead files importing each
other was reported as a cycle, which reads as "alive". The report now walks
from every entry point and names what is never reached — the barrel *and* its
exports, both halves of the pair.

**Every target of a directive is an edge.** Only the first quoted URI of the
first line counted, so a conditional import's `if (dart.library.io) 'io.dart'`
targets — the standard shape for platform code — had nothing pointing at them.
So did a URI written on the line after `import`, and the second of two
directives on one line. A directive spread over more than 24 lines by the tall
formatter was dropped entirely; the bound is 512 now, and a scan that runs into
the next directive gives up instead of swallowing it.

**Smaller, all real.** Monorepo sub-packages under `packages/` resolve their
own `package:` URIs, so their cycles and dead files are visible. The Flutter
registrant is matched on a normalised path — the old check never matched on
Windows, and the file was sorted and reported there. A file that is not valid
UTF-8 is decoded leniently instead of crashing the report; one that cannot be
read at all is an error line and exit 1, never a silently missing node. A run
that finds no Dart files says so, and fails under `--exit-if-changed`. Failing
under `--exit-if-changed` writes a line to stderr saying why. Tarjan no longer
re-sorts a node's children on every visit, and a hand-built graph with a
target that is not a node no longer throws.

### Fixes

* `--report`: graph built from every scanned file; patterns and `ignored_files`
  narrow the output only
* `--report`: flavour mains, `main()` declarers, library public files, the
  registrant and `report_roots` are entry points
* `--report`: cycle walks follow edges that exist
* `--report`: dead files are those no entry point reaches
* `directiveUris`: every URI of a directive, URIs on the next line, two
  directives on one line, directives longer than 24 lines
* `--report`: sub-packages, the registrant on Windows, invalid UTF-8,
  unreadable files, empty projects, a stderr line on failure
* sorter: an unreadable file is an error line and exit 1, not a stack trace

### Features

* `report_roots:` config key — extra entry points as regexes
* `ImportGraph.cycleWalk`, `ImportGraph.unreachable`, `ImportGraph.libraryRoot`
  and `packages`; `declaresMain` in `lib/sort.dart`
* CI runs the suite on Windows as well

## 2.1.0 (2026-09-18)

`tidy_imports` has always parsed every directive in the project on every run,
then thrown the result away. Those directives are a dependency graph, and
`--report` is what it has to say:

```
┏━━ Reading the import graph of 9 files
┃  ✖ 1 import cycle:
┃     lib/core/api.dart → lib/core/db.dart → lib/features/home.dart → lib/core/api.dart
┃  ! 2 files nothing refers to:
┃     lib/core/legacy_cart.dart
┃     lib/core/old_checkout.dart
┃     (build_runner, reflection and dynamic loading are invisible here — read before deleting)
┗━━ • 3 findings
```

**Import cycles.** Dart permits them, so no tool in the chain mentions them —
yet two files in a cycle cannot be read, tested or moved apart on their own.
The whole loop is named, not one edge of it.

**Files nothing refers to.** Not an unused *import*: a whole file that no
`import`, `export` or `part` anywhere in the project mentions. `part` counts as
a reference, so generated `.g.dart` files are never reported, and entry points
— `lib/main.dart`, `lib/<your_package>.dart`, anything outside `lib/` — are
never reported either.

The report sorts nothing and writes nothing. With `--exit-if-changed` it exits
1 on a finding, so a cycle introduced by a pull request fails the build instead
of settling in.

It sees directives and nothing else: code reached through `build_runner`,
reflection or a runtime path is invisible to it. An unreferenced file is a
question to answer, not an instruction to follow.

### Features

* `--report` — import cycles and unreferenced files, from the same directive
  scanner the sorter uses
* `ImportGraph` and `resolveUri` in `lib/graph.dart`, and `directiveUris` in
  `lib/sort.dart`, are public: the graph is usable without the CLI

## 2.0.0 (2026-09-18)

One default changes, and that is the whole reason for the major version.

**`separate_relative_imports` is now on.** Since Dart 3.13 `dart format` puts a
blank line between the `package:` and relative import sections itself. With this
off, `tidy_imports` took it out and `dart format` put it back — the two tools
undid each other on every run, forever (issue #1). It is a bug fix wearing the
clothes of a preference, so it ships on.

That changes output: a file with both `package:<your_package>/…` and relative
project imports gains a blank line between them, and a CI step on
`--exit-if-changed` fails once until the project is re-sorted. That surprise is
exactly what a major version is for — `^1.6.0` will not pick this up on its own.
`--no-separate-relative-imports`, or `separate_relative_imports: false`, restores
the previous output.

Nothing else changed its default, and everything new below is off until asked
for. The README now has a **What is on by default** section that lists the three
things that are, and how to switch each off.

### Features

* `--flat` / `flat:` drops the groups for one alphabetical run per section —
  `dart:`, then `package:`, then relative, exports in their own block below.
  That is the order the `directives_ordering` lint expects; the default grouping
  trips it, because `package:flutter/…` sits above the other packages and breaks
  alphabetical order among them. Verified against the lint: one violation
  before, none after (import_sorter#58, #28)
* `--relative-imports` / `relative_imports:` rewrites `package:<your_package>/…`
  imports as paths relative to the importing file, which is what
  `prefer_relative_imports` wants. Only under `lib/` — a file in `test/` or
  `bin/` cannot reach `lib/` with a relative URI, so its imports are left alone.
  Prefixes, `show`/`hide` clauses and trailing comments survive the rewrite
  (import_sorter#59)

### Deprecations

* `sortImports`' `exitIfChanged` and `filePath` parameters, inert since 1.4.2,
  outlive this release on purpose: removing them here would have made the
  upgrade two changes instead of one. They go in 3.0.0

## 1.6.0 (2026-09-18)

Two things a sorter can do to your imports besides ordering them, both off by
default. Deleting a line you did not ask to have deleted is how a formatter
loses your trust, so each is opt-in — by flag or by config key.

`--remove-duplicates` / `remove_duplicates:` folds an import written identically
twice into the first one and tells you how many it dropped. It compares text,
with whitespace collapsed, so a directive `dart format` wrapped over two lines
matches its one-line twin. Imports that merely point at the same library are
left alone — a different prefix, a different `show` clause, or a trailing
comment only one of them carries — because folding those changes what the file
means.

`--remove-unused` / `remove_unused:` runs `dart fix --apply --code=unused_import`
over the project first, then sorts, so the gaps it leaves are tidied in the same
pass. It shells out deliberately: deciding an import is unused means resolving
every identifier to the library that declares it, extension methods included,
and the analyzer in your SDK already does that correctly. It needs the Dart SDK
on `PATH` and a project that resolves, and costs an analyzer pass.

`--dry-run` and `--exit-if-changed` stay read-only through both: `dart fix` runs
in its own dry-run mode, and duplicates are counted rather than removed.

### Features

* `--remove-duplicates` and `--remove-unused`, both defaulting to false
* `ImportSortData.duplicatesRemoved` reports what was folded away

### Docs

* the example is a runnable five-part tour instead of sixty lines of comment
* pub points and likes badges

## [1.5.0](https://github.com/Franklyn-R-Silva/tidy_imports/compare/v1.4.1...v1.5.0) (2026-09-18)

A line that only *looks* like a directive is no longer treated as one. An
`import` commented out inside a `/* */` block used to be hoisted out of the
comment and into the sorted block, turning a disabled import back into a live
one. The scanner knew about triple-quoted strings and nothing else; it now
carries real state across lines, nested `/* */` included.

File patterns work as documented. A positional pattern engaged only when one of
them ended in the literal text `dart`, so `tidy_imports "lib/src/"` sorted the
whole project instead of that folder, without saying so — and since patterns
were matched against raw paths, a forward-slash pattern never matched anything
on Windows. Write them with `/` on every platform now.

Flags can switch things off, not only on. Resolution was `config || flag`, so
whatever your `tidy_imports:` block enabled was enabled for every run;
`--no-emojis`, `--comments` and the rest let a single run disagree with the
config file.

### Features

* every config-backed flag is negatable ([b5f8494](https://github.com/Franklyn-R-Silva/tidy_imports/commit/b5f8494d911bc756e10b630747251e63e2e894b5))

### Bug Fixes

* an import inside a comment or a string is no longer moved ([5ee96fd](https://github.com/Franklyn-R-Silva/tidy_imports/commit/5ee96fdf103c5fe53972c1c1ee4ef3bc3b041dd3))
* any positional argument filters, and patterns match on Windows ([5ee96fd](https://github.com/Franklyn-R-Silva/tidy_imports/commit/5ee96fdf103c5fe53972c1c1ee4ef3bc3b041dd3))
* a malformed `ignored_files` entry is reported, not thrown ([5ee96fd](https://github.com/Franklyn-R-Silva/tidy_imports/commit/5ee96fdf103c5fe53972c1c1ee4ef3bc3b041dd3))
* `sortImports` never calls `exit()`; `exitIfChanged` and `filePath` are deprecated and inert ([5ee96fd](https://github.com/Franklyn-R-Silva/tidy_imports/commit/5ee96fdf103c5fe53972c1c1ee4ef3bc3b041dd3))

### Tooling

* releases publish from a `vX.Y.Z` tag over OIDC, and CI now guards changelog order, line coverage and package validity ([17ad384](https://github.com/Franklyn-R-Silva/tidy_imports/commit/17ad384))

## [1.4.1](https://github.com/Franklyn-R-Silva/tidy_imports/compare/v1.4.0...v1.4.1) (2026-09-18)


### Bug Fixes

* stop writing a blank line below the last directive ([7d816f1](https://github.com/Franklyn-R-Silva/tidy_imports/commit/7d816f1ab0301fe57c6c516196aae9f6727867d9)), closes [#6](https://github.com/Franklyn-R-Silva/tidy_imports/issues/6)

## [1.4.0](https://github.com/Franklyn-R-Silva/tidy_imports/compare/v1.3.0...v1.4.0) (2026-08-31)

Directives are now read as directives, not as lines that happen to look like
one. That single change closes three ways an import could silently fall out of
the sorted block, and it is what makes sorting `export` possible at all.

### Features

- **`--sort-exports`** (`sort_exports: true`) — sort `export` directives into
  their own block, placed after the imports, with the same grouping the imports
  get: `// Dart exports:`, `// Flutter exports:`, `// Package exports:`,
  `// Project exports:`. Custom tiers apply too. Opt-in on purpose — on by
  default it would rewrite the barrel file of every existing project.
- **`--group-by-folder-depth=<n>`** (`group_project_by_folder_depth: n`) — cap
  how many folder segments `--group-by-folder` groups by, counted after the
  package root. On its own, `--group-by-folder` breaks a file with 25 project
  imports into a dozen groups of one or two lines; `depth: 1` gives you the
  architecture instead — one `core/` group, one `components/`, one `features/`.
  Any value above `0` switches the grouping on by itself.

### Fixes

- **Multi-line directives are sorted.** A directive had to fit on a single line
  ending in `;` to be recognised at all. An import that `dart format` wrapped
  because of a long `show`/`as` clause failed that test, fell through to the
  "not an import" branch, and was left below the sorted block — in the wrong
  group, or in no group at all. Conditional imports (`if (dart.library.io)`)
  were in the same boat.
- **A trailing line comment no longer ejects its import.**
  `import 'package:app/x.dart'; // reason` is sorted like any other, and the
  comment stays on the line.
- **`// ignore:` travels with the directive below it.** It used to be torn off
  and dropped after the import block, which silently switches the lint
  suppression off. `// ignore_for_file:` is deliberately left where it is: it
  applies to the whole file, not to the line under it.
- **Directives are classified by their URI, not by the raw line text.**
  `import 'package:http/http.dart'; // wraps dart:io sockets` used to land in
  **Dart imports** because the line contained `dart:`. It now lands in
  **Package imports**.

### Tests

- `test/directives_test.dart` — 29 tests over the scanner: wrapped and
  conditional directives, trailing comments, `// ignore:` pragmas, export
  sorting and folder depth, each group carrying an idempotency case.

### Chores

- `lints` 4 → 6, `issue_tracker` in `pubspec.yaml`, and a `.pubignore` that
  keeps `test/`, `tool/` and the release plumbing out of the published tarball
  (29 KB → 22 KB).
- Changelog sections reordered newest-first. 1.2.0 had been sitting above
  1.3.0, so pub.dev was rendering the wrong version as the latest.

## [1.3.0](https://github.com/Franklyn-R-Silva/tidy_imports/compare/v1.2.0...v1.3.0) (2026-08-17)


### Features

* add --separate-relative-imports for dart format 3.13+ interop ([5ebf3f0](https://github.com/Franklyn-R-Silva/tidy_imports/commit/5ebf3f095ac02149ecdcf67810e96076e371f7a6))
* add --separate-relative-imports for dart format 3.13+ interop ([2bd19f9](https://github.com/Franklyn-R-Silva/tidy_imports/commit/2bd19f9b03bdcaa2a139ab1a63968585b57a6417))

## 1.2.0

A dedicated group for test doubles, plus two fixes — one of which prevented
silent file corruption.

### Features
- **`--test-imports`** (`test_imports: true`) — pull project test doubles into
  their own `// Test imports:` group, placed after project imports:

  ```dart
  // Project imports:
  import 'package:myapp/cliente_details_repository.dart';

  // Test imports:
  import 'package:myapp/mock_auth_service.dart';
  import 'fake_cliente_details_repository.dart';
  ```

  A file qualifies when it is a **project** import (relative or
  `package:<your_package>/`) **and** its file name starts with a configured
  prefix. Defaults are `fake_` and `mock_`; override with
  `test_import_prefixes` (a custom list replaces the defaults).
- Third-party packages are never reclassified, so real pub packages that look
  like doubles — `package:fake_async/`, `package:mock_web_server/` — stay in
  **Package imports**. Use a custom tier to group testing libraries such as
  `mockito`.

### Fixes
- **Group comments inside string literals are no longer deleted.** The comment
  stripping pass did not check whether it was inside a triple-quoted string, so
  a line like `// Dart imports:` embedded in a multi-line string was silently
  removed — corrupting fixtures, docs, and code-generation templates. The
  import-parsing branch already guarded against this; the stripping branch now
  does too.
- **Invalid file patterns no longer crash the CLI.** Positional arguments are
  regular expressions; a malformed one (e.g. `"lib/[a-z.dart"`) threw an
  unhandled `FormatException` with a stack trace. Patterns are now compiled up
  front and reported as `Error: invalid file pattern "..."` with exit code 1.

### Tests
- New end-to-end CLI suite (`test/cli_test.dart`) covering file writing,
  `--dry-run` read-only behavior, `--exit-if-changed` exit codes, CRLF
  preservation, `ignored_files`, and running without a `pubspec.lock`. The
  existing suites only exercised the pure functions in `lib/`.

### Docs
- Architecture notes for contributors (now `docs/architecture.md`).
- Corrected the claim that the CLI reads the generated `lib/src/build_info.dart`
  — it does not; `--version` prints the constant in `lib/src/version.dart`.

## 1.1.0

Tagged but never published to pub.dev; its contents ship as part of 1.2.0.

New features and fixes addressing long-standing
[import_sorter](https://github.com/fluttercommunity/import_sorter) issues.

### Features
- **Custom import tiers** (`tiers:` config) — group internal/shared packages
  into their own section between package and project imports (import_sorter#81)
- **`--sort-pubspec`** — alphabetize `dependencies`, `dev_dependencies`, and
  `dependency_overrides`, preserving nested blocks and comments (import_sorter#89)
- **`--group-by-folder`** — separate project imports by subfolder with a blank
  line between folders (import_sorter#69)
- **`--no-blank-lines`** — omit blank lines between import groups (import_sorter#80)
- **Standalone `tidy_imports.yaml`** config file at the project root, taking
  precedence over the `pubspec.yaml` block — handy for monorepos (import_sorter#67)
- Direct CLI command via `executables:` — run `tidy_imports` after
  `dart pub global activate` (import_sorter#82)
- `packages/` directory is now scanned (import_sorter#79)
- pub.dev `topics` for discoverability

### Fixes
- **Monorepo / pub workspaces**: no longer crash when `pubspec.lock` is absent;
  falls back gracefully (import_sorter#85)
- **`--exit-if-changed`** now checks the whole project in one pass and reports
  *every* unsorted file before exiting, instead of aborting on the first one
  (import_sorter#87)
- **pre-commit hooks** fixed: `language: script` never resolved the entry
  command — switched to `language: system` (import_sorter#83)

### Docs & community
- Comprehensive README (comparison table, CI, monorepo, config reference)
- `SECURITY.md`, `CODE_OF_CONDUCT.md`, issue forms, and PR template
- Automated versioning via Release Please

## 1.0.0

Spiritual successor to [import_sorter](https://github.com/fluttercommunity/import_sorter).

### What's new
- Full Dart 3 support (`sdk: ">=3.0.0 <4.0.0"`)
- Correct arg parsing using `ArgResults` properly instead of raw string matching
- Fixed elapsed time display format (`0.12s` instead of `0.123` seconds)
- Fixed duplicate path separator in file output
- Removed debug prints that leaked to stdout in the original package
- Added `src/` directory to the default search paths
- Improved detection of multi-line conditional imports
- Better error messages when `pubspec.yaml` or `pubspec.lock` are missing
- Expanded test suite with multiline-string, `part of`, and `library` edge cases

### Inherited features
- Sort and group imports: Dart / Flutter / Package / Project
- Alphabetical sorting within each group
- Emoji comments (`-e` flag)
- `--no-comments`, `--exit-if-changed`, `--ignore-config` flags
- File filter via positional regex args
- `ignored_files` config in `pubspec.yaml`
- `pre-commit` hook support
