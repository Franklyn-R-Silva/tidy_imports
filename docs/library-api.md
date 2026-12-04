# Using it as a library

Everything the CLI does to the *text* of a file is a pure function you can
call. `bin/tidy_imports.dart` owns all of the argument parsing and console
output; the functions below print nothing and never call `exit()` — they throw,
or they return data. That is what makes them usable from your own script, a
code generator, or an editor extension.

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

## Sorting

| Symbol | What it is |
|---|---|
| `sortImports(lines, packageName, {options, libRelativePath})` | The sorter. Returns `ImportSortData(sortedFile, updated, duplicatesRemoved:, unterminatedAt:)`; `unterminatedAt` is the line of a directive that never ends, and the file then comes back as it was. `libRelativePath` is the file's path under `lib/`, which `relativeImports` and `packageImports` resolve against |
| `SortOptions({…})` | Every sort option on the CLI, as a field, with the CLI's default. `SortOptions.fromConfig(config)` reads them from a `TidyConfig`; `copyWith` changes some. `relativeImports` and `packageImports` together make `sortImports` throw an `ArgumentError` |
| `sortPubspec(String, {onUnsortable})` | The dependency sort, string in and string out. A section where an alias would land above its anchor keeps its order, and `onUnsortable` gets its name |
| `directiveUris(lines)` | Every `import`, `export` and `part` URI, an indented one included — skipping anything inside a string or a `/* */` block |
| `partUris(lines)` | The URI of each `part` directive, `part of` aside, as `directiveUris` reads them |
| `rewriteForMove(lines, file:, from:, to:, packageName:, {packages})` | `--move`: the file's lines with every URI that resolves to `from` aimed at `to` in the form it was written in, and — when `file` is `from` — its other URIs aimed from `to`'s folder |
| `rewriteForMoves(lines, file:, moves:, packageName:, {packages, unreachable})` | `--moves` and a folder `--move`: the same for many files at once, `moves` mapping each old path to its new one, so a URI between two moved files is written once, from the file's new folder to the target's new path. A folder's path in `moves` maps every path under it, one that does not exist yet too. A URI no import can replace (from under `lib/` to outside every `lib/`) is left as written, and its new target goes to `unreachable` |
| `importUri(file, target, packageName:, {packages, package})` | The URI `file` writes to reach `target`, by the rule `--move` and `--where` follow: relative inside the same `lib/` (`package:` when `package` is true), `package:` into another `lib/`, relative to a file outside every `lib/` or where the `package:` URI would name another package's file (two packages with one name). Null from a file under `lib/` to one outside every `lib/`, which no URI reaches |
| `declaresMain(lines)` | Whether the file declares a top-level `main()` |
| `isGenerated(lines)` | Whether the file opens with build_runner's or mockito's generated-code header — the files the CLI leaves alone |
| `onlyExports(lines)` | Whether the file is a barrel: an `export` at least, and no code but `export` and `library` directives. `--report` never suggests moving one |
| `ownsParts(lines)` | Whether the file has a `part` directive (not `part of`), as a freezed or json_serializable model does. `--report` never suggests moving one |

## Configuration

| Symbol | What it is |
|---|---|
| `TidyConfig.load(root, pubspecYaml)`, `.fromYaml(node)`, `.fromStandalone(node)` | The config reader. `TidyConfig.issues` is what was wrong with it, as finished sentences |
| `CustomTier(name, pattern)` | One custom group |
| `ForbiddenImport(from, to)` | One `forbidden_imports` rule, as written |
| `setConfigKeys(source, values, standalone:)` | The line editor behind `--doctor --apply`: sets keys in a pubspec block or a standalone file, keeping comments and CRLF. `null` when the layout is not one it will edit |

## Lints

| Symbol | What it is |
|---|---|
| `readLints(optionsPath, read:, packageDir:)` | The lint rules in force, following `include:`. IO is passed in, so it runs on an in-memory file system as well as a real one |
| `diagnose(lints, config, formatterSeparates:)` | The `--doctor` verdict: a list of `DoctorFinding(kind, message, fix)` |
| `fixesOf(findings)` | The config keys the fights and suggestions would set |
| `importLints` | The three lint names `--doctor` knows about |

## The import graph

| Symbol | What it is |
|---|---|
| `ImportGraph.build(directivesByFile, packageName, {packages})` | The graph behind `--report`: `cycles()`, `cycleWalk()`, `unreachable()`, `unreferenced()`, `fanIn()`, `fanOut()`, `featureOf()`, `features()`, `coupling()`, `forbidden()` |
| `resolveUri(uri, from:, packageName:, packages:)` | One URI to a project-relative path, or `null` when it points outside |
| `toMermaid(graph, nodes:, …)`, `toDot(graph, nodes:, …)` | The drawings |
| `reportJson(graph, …)` | The JSON document, as a map, with `reportSchemaVersion` |
| `reportSarif(graph, root:, cycles:, unreachable:, {forbidden, devOnly, misplaced})` | The findings as a SARIF 2.1.0 log, as a map, for GitHub code scanning |
| `githubError(file, message)` | One GitHub Actions `::error` annotation on line 1 of `file`, escaped |
| `auditDependencies(pubspec, directivesByFile:, …)` | Unused, dev-only and test-only dependencies, as a `DependencyAudit` |
| `isAppPackage(pubspec, files)` | Whether the package is an app (`publish_to: none` or a `lib/main.dart`) — what the audit and the dead-file roots decide from |

## Files

| Symbol | What it is |
|---|---|
| `dartFiles(root, patterns, {extraDirectories, includeFiles, members, wholePackages})` | File discovery — `includeFiles` adds project-relative regex matches to the standard directories, `members` the workspace's packages; a sub-package is walked through its own standard directories alone, or whole with `wholePackages` (the report's discovery); no links followed, hidden and `build/` directories skipped. Throws `FormatException` on a bad pattern |
| `compilePatterns(patterns, label)`, `toPosix(path)` | The pattern and path helpers the CLI uses |
| `filePatterns(root, args)`, `projectRelative(root, arg)` | Positional arguments as the CLI reads them: one naming an existing file matches that file alone, anything else is a regular expression |
| `rewrite(file, text)` | Writes over a file, keeping its byte order mark; a write that fails puts the old bytes back before it throws |
| `walks(root, relative, {includeFiles, members})` | Whether `dartFiles`, given no pattern, finds the file at `relative`, decided from the path alone, so a buffer not saved yet gets its file's answer (`--stdin`, `--move`) |
| `reaches(root, relative)` | Whether the walk can get to `relative` at all: no link, hidden directory or package `build/` on the way (`--move`'s `<to>`) |
| `byteOrderMark(bytes)` | `'\uFEFF'` when the bytes open with a UTF-8 byte order mark, else `''`: the mark `readAsStringSync` drops and `rewrite` puts back |
| `unifiedDiff(before, after, path, {renamedTo})` | The diff behind `--diff`, shaped like `git diff`; empty when nothing changed. `renamedTo` adds git's `rename from` / `rename to` header |
| `standardDirectories`, `reportDirectories` | Where the sorter and the report look |

[`example/example.dart`](../example/example.dart) runs one demonstration per
option and is the fastest way to see the shapes `sortImports` takes.
