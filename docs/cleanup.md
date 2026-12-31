# Cleaning up

Every option on this page removes or reorders something beyond the import
block, so every one is **off by default**. A sorter that deletes lines uninvited
is a sorter you stop trusting — each has to be asked for, by flag or by config
key.

## `--remove-duplicates`

Drops an import written identically twice, keeping the first occurrence:

```dart
// before                         // after
import 'dart:math';               // Dart imports:
import 'package:demo/z.dart';     import 'dart:math';
import 'dart:math';
                                  // Project imports:
                                  import 'package:demo/z.dart';
```

It compares text with runs of whitespace collapsed, so a directive `dart format`
wrapped over two lines still matches its one-line twin. Anything that *reads*
differently is left alone, because folding it could change what the file means:

| Left alone | Why |
|---|---|
| `import 'z.dart' as a;` and `as b;` | Different prefixes; both are in use |
| `show Foo;` and `show Bar;` | Different combinators |
| `import 'dart:math'; // for max` and the plain form | Dropping one drops what the comment says |
| Copies under different `// ignore:` lines | Each suppresses a lint on the line below it only |

An annotation or a note above the copy it drops is not lost: it moves onto the
copy it keeps, so the file settles in one run. Without `--attach-comments`,
different one-line `/* */` notes are written on one line, `/* a */ /* b */`.

After [`--relative-imports` or `--package-imports`](lint-agreement.md) a
`package:` import and its relative twin are written the same way, so they fold
too.

## `--remove-unused`

Runs `dart fix --apply --code=unused_import` over the project first, then sorts
— so the holes it leaves are tidied in the same pass:

```sh
dart run tidy_imports --remove-unused --remove-duplicates
```

This one shells out on purpose. Deciding that an import is unused means
resolving every identifier in the file to the library that declares it,
extension methods included. The analyzer that ships with your SDK already does
that, correctly; approximating it with text matching would eventually remove an
import that is in use.

It needs the Dart SDK on `PATH` and a project that resolves — run `dart pub get`
first — and it costs a full analyzer pass, which is the other reason it is
opt-in. Under `--dry-run` and `--exit-if-changed` nothing is written: `dart fix`
runs in its own dry-run mode, and `--exit-if-changed` fails when it finds an
unused import, just as it does for a file that needs sorting. `--diff` shows
the sort, not these: `dart fix` lists the files and the fixes it would make.

`dart fix` takes a single directory, so `--remove-unused` always covers the
whole project: file patterns and `ignored_files` narrow the sort, not this. A
run that has either set says so in a warning.

## Sorting `pubspec.yaml`

`--sort-pubspec` (or `sort_pubspec: true`) alphabetizes the `dependencies`,
`dev_dependencies` and `dependency_overrides` sections. Nested declarations
(`git:`, `path:`, `hosted:`) and the comments above an entry travel with it.

```sh
dart run tidy_imports --sort-pubspec
```

In a monorepo the pubspec of each package whose Dart files the run covers —
under `packages/`, listed in the root pubspec's `workspace:`, or brought in by
`include_files` — is sorted too, so a run
from the root and a run inside the package (the way melos runs it) agree. A
package with [a config of its own](configuration.md#in-a-monorepo) follows its
own `sort_pubspec`; the others follow the root's. A package the run leaves out,
by a file pattern or by the root's `ignored_files` (`^/packages/legacy/`), keeps
its pubspec as it is; so does an `example/` app inside a sub-package, whose
files the run does not walk, as a run inside that package does not. `--dry-run` and `--exit-if-changed` report each one by
path and write none.

The result is parsed back before it is written. If the reordered file would say
anything other than the original — a value landing under the wrong dependency —
nothing is written and the run fails with an error instead. A section where a
YAML alias (`*v`) would sort above its anchor (`&v`) is the exception: that file
would not load at all, so the section keeps its order, the run prints a warning
naming it, and it passes.

To check the dependencies *against the imports* — declared and never used,
used from `lib/` while declared only for development, or declared for runtime
while only the tests use them — see
[the import graph](import-graph.md#checking-imports-against-pubspecyaml).
