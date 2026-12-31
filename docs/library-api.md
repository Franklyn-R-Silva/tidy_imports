# Using it as a library

Everything the CLI does to the *text* of a file is a pure function you can
call. `bin/tidy_imports.dart` owns all of the argument parsing and console
output; the functions below print nothing and never call `exit()` — they throw,
or they return data. That is what makes them usable from your own script, a
code generator, or an editor extension.

`package:tidy_imports/tidy_imports.dart` is the one library, and the tables
below list everything it exports. The rest of the code lives in `lib/src/`,
for the CLI, and may change in any release.

```dart
import 'dart:io';

import 'package:tidy_imports/tidy_imports.dart';

void main() {
  final source = File('lib/main.dart').readAsStringSync();

  // One entry per line, without the \r of a CRLF file, and without the empty
  // one after the final newline.
  final lines = [
    for (final line in source.split('\n'))
      line.endsWith('\r') ? line.substring(0, line.length - 1) : line,
  ];
  if (lines.last.isEmpty) lines.removeLast();

  // 'my_app' is your package name: what the Project group is decided from.
  // The default options are the CLI's, so this writes what
  // `dart run tidy_imports` writes with no configuration.
  final result = sortImports(lines, 'my_app');

  if (result.updated) print(result.sortedFile);
}
```

`sortImports` works in `\n`, so strip the `\r` yourself, as above: a line
that keeps it comes back with it, and the file mixes both endings. Do not use
`LineSplitter`: it also breaks on a lone `\r` inside a string, and the sort
writes it back as `\n`. `sortedFile` ends every line in `\n`; turn them back
into `\r\n` before you write a CRLF file, as the CLI does.

Options go in a `SortOptions`. Its fields are the CLI's options, and its
defaults are the CLI's defaults:

```dart
sortImports(lines, 'my_app',
    options: const SortOptions(flat: true, removeDuplicates: true));

// What a project's own configuration asks for:
final config = TidyConfig.load(root, pubspecYaml);
sortImports(lines, 'my_app', options: SortOptions.fromConfig(config));
```

## Migrating from 2.x

3.0.0 changes the `sortImports` signature. Nothing changes on the command
line.

```dart
// 2.x
sortImports(source.split('\n'), 'my_app', false, false, false,
    separateRelativeImports: true, sortExports: true);

// 3.0.0
sortImports(source.split('\n'), 'my_app',
    options: const SortOptions(sortExports: true));
```

- The options are fields of `SortOptions`, passed as `options:`. That
  includes `emojis` and `noComments`, which were positional.
- `exitIfChanged` and `filePath` are gone. Both did nothing since 1.4.2.
- `separateRelativeImports` is on by default, as it is in the CLI. Pass
  `SortOptions(separateRelativeImports: false)` to keep the 2.x output.
- `libRelativePath` is still a named parameter of `sortImports`.
- `package:tidy_imports/tidy_imports.dart` is the only library. The files
  that were libraries of their own (`package:tidy_imports/sort.dart` and the
  rest) moved to `lib/src/`: import the barrel instead.
- The helpers only the CLI used left the public API: the file walk
  (`dartFiles`, `walks`, `reaches`, `projectRelative`, `filePatterns`,
  `compilePatterns`, `filesNamed`, `toPosix`, `byteOrderMark`, `rewrite`,
  `standardDirectories`, `reportDirectories`), `isGenerated`,
  `declaresMain`, `githubError`, `mermaidEdgeLimit`, `drawnEdges`, `ranked`,
  `isAppPackage`, `usedWithoutImport`, `importLints`, `fixesOf` and
  `setConfigKeys`.
- `rewriteForMove` is gone: call `rewriteForMoves` with
  `moves: {from: to}`. `ImportGraph.unreferenced` is gone: `unreachable`
  answers the deeper question. `ImportGraph.libraryRoot` is gone too.

## Sorting

| Symbol | What it is |
|---|---|
| `sortImports(lines, packageName, {options, libRelativePath})`, `ImportSortData` | The sorter. Returns `ImportSortData(sortedFile, updated, duplicatesRemoved:, unterminatedAt:)`; `unterminatedAt` is the line of a directive that never ends, and the file then comes back as it was. `libRelativePath` is the file's path under `lib/`, which `relativeImports` and `packageImports` resolve against |
| `SortOptions({…})` | Every sort option on the CLI, as a field, with the CLI's default. `SortOptions.fromConfig(config)` reads them from a `TidyConfig`; `copyWith` changes some. `relativeImports` and `packageImports` together make `sortImports` throw an `ArgumentError` |
| `sortPubspec(String, {onUnsortable})` | The dependency sort, string in and string out. A section where an alias would land above its anchor keeps its order, and `onUnsortable` gets its name |
| `directiveUris(lines)` | Every `import`, `export` and `part` URI, an indented one included — skipping anything inside a string or a `/* */` block |
| `partUris(lines)` | The URI of each `part` directive, `part of` aside, as `directiveUris` reads them |
| `rewriteForMoves(lines, file:, moves:, packageName:, {packages, unreachable})` | `--move` and `--moves`: the file's lines with every URI that resolves to a moved file aimed at its new path, in the form it was written in, and — when `file` moves itself — its other URIs aimed from its new folder. `moves` maps each old path to its new one, so a URI between two moved files is written once, from the file's new folder to the target's new path. A folder's path in `moves` maps every path under it, one that does not exist yet too. A URI no import can replace (from under `lib/` to outside every `lib/`) is left as written, and its new target goes to `unreachable` |
| `importUri(file, target, packageName:, {packages, package})` | The URI `file` writes to reach `target`, by the rule `--move` and `--where` follow: relative inside the same `lib/` (`package:` when `package` is true), `package:` into another `lib/`, relative to a file outside every `lib/` or where the `package:` URI would name another package's file (two packages with one name). Null from a file under `lib/` to one outside every `lib/`, which no URI reaches |
| `onlyExports(lines)` | Whether the file is a barrel: an `export` at least, and no code but `export` and `library` directives. `--report` never suggests moving one |

## Configuration

| Symbol | What it is |
|---|---|
| `TidyConfig.load(root, pubspecYaml)`, `.fromYaml(node)`, `.fromStandalone(node)` | The config reader. `TidyConfig.issues` is what was wrong with it, as finished sentences |
| `CustomTier(name, pattern)` | One custom group |
| `ForbiddenImport(from, to)` | One `forbidden_imports` rule, as written. `compile()` gives the `(RegExp, RegExp)` pair `ImportGraph.forbidden()` takes |

## Lints

| Symbol | What it is |
|---|---|
| `readLints(optionsPath, read:, packageDir:)`, `LintState` | The lint rules in force, following `include:`, with what could not be read (`problems`) and whether every rule was (`complete`). IO is passed in, so it runs on an in-memory file system as well as a real one |
| `diagnose(lints, config, formatterSeparates:)`, `DoctorFinding`, `FindingKind` | The `--doctor` verdict: a list of `DoctorFinding(kind, message, fix)` |

## The import graph

| Symbol | What it is |
|---|---|
| `ImportGraph.build(directivesByFile, packageName, {packages})`, `FeatureMetrics`, `Coupling` | The graph behind `--report`: `cycles()`, `cycleWalk()`, `unreachable()`, `reachable()` (the files a walk from some files gets to), `fanIn()`, `fanOut()`, `featureOf()`, `features()` (a `FeatureMetrics` each), `coupling()` (a `Coupling` each), `forbidden()`, `importers` (the edges reversed) |
| `resolveUri(uri, from:, packageName:, packages:)` | One URI to a project-relative path, or `null` when it points outside |
| `toMermaid(graph, nodes:, …)`, `toDot(graph, nodes:, …)` | The drawings |
| `reportJson(graph, …)`, `reportSchemaVersion` | The JSON document, as a map. `reportSchemaVersion` is its version, and the version of the JSON document every CLI mode writes |
| `reportSarif(graph, root:, cycles:, unreachable:, {forbidden, devOnly, misplaced, cuts})` | The findings as a SARIF 2.1.0 log, as a map, for GitHub code scanning |
| `ImportCut` | The cheapest place to cut one cycle, in the `cuts` of `reportJson` and `reportSarif`, one for each of `cycles` or `null`. The caller fills them; `reportJson` leaves the key out when they are not given |
| `auditDependencies(pubspec, directivesByFile:, …)`, `DependencyAudit` | Unused, dev-only and test-only dependencies, as a `DependencyAudit` |

## Diff and version

| Symbol | What it is |
|---|---|
| `unifiedDiff(before, after, path, {renamedTo, isNew})` | The diff behind `--diff`, shaped like `git diff`; empty when nothing changed. `renamedTo` adds git's `rename from` / `rename to` header, and `isNew` the one of a file git creates |
| `packageName`, `packageVersion` | `tidy_imports` and the version `--version` prints |

[`example/example.dart`](../example/example.dart) runs one demonstration per
option and is the fastest way to see the shapes `sortImports` takes.
