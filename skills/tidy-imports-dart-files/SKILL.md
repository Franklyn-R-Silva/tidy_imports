---
name: tidy-imports-dart-files
description: Move, rename, split, create or delete Dart files, fix, add or sort their imports, find where a class or function is declared or used, and pick the tests a change reaches. Use it in a project with tidy_imports in its pubspec.yaml, before mv, git mv or grep on Dart files, and after editing one.
---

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
