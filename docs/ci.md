# CI

## GitHub Actions

A whole workflow, ready to drop into `.github/workflows/imports.yml`:

```yaml
name: imports
on: [push, pull_request]

jobs:
  imports:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7
      - uses: dart-lang/setup-dart@v1
      - run: dart pub get

      - name: Imports are sorted
        run: dart run tidy_imports --exit-if-changed

      - name: The configuration agrees with the lints
        run: dart run tidy_imports --doctor --exit-if-changed

      - name: No import cycles, dead files or dev-only imports
        run: dart run tidy_imports --report --exit-if-changed
```

In a Flutter app, swap the Dart setup for Flutter's: `dart pub get` cannot
resolve `sdk: flutter` without the Flutter SDK. The `dart` it ships runs the
same steps.

```yaml
      - uses: subosito/flutter-action@v2
      - run: flutter pub get
```

`--exit-if-changed` checks the **whole project in one pass** and names
**every** file that needs sorting before exiting with code `1` — one CI run
shows everything to fix, not just the first offender. It never writes files.
Add `--diff` to print, after that list, a unified diff of each file — what a
local run would change, line endings and a missing final newline included — so
the log shows the fix without a checkout.
Add `--strict-config` to fail on a misspelled option instead of warning.

### The import graph in the job summary

GitHub renders Mermaid in the job summary, so a pull request can carry a picture
of the architecture it changed:

```yaml
- name: Import graph
  if: always()
  run: |
    {
      echo '### Import graph'
      echo '```mermaid'
      dart run tidy_imports --report --format=mermaid --feature-depth=2
      echo '```'
    } >> "$GITHUB_STEP_SUMMARY"
```

The diagram goes to stdout and every warning to stderr, so nothing but Mermaid
lands between the fences. For a large project, pass a pattern
(`"lib/features/checkout/"`) to draw the part the pull request touched.

## Exit codes

| Code | When |
|---|---|
| `0` | Nothing to report. Files were sorted, or — in a read-only mode — none needed it |
| `1` | Something you asked to hear about: a file needs sorting under `--exit-if-changed`, or no file matched at all; a finding under `--report --exit-if-changed` (an unused or test-only dependency is only a warning); a conflict or a fight under `--doctor --exit-if-changed`; a configuration problem under `--strict-config`; a file or directory that could not be read; an invalid pattern, flag or value; a missing or nameless `pubspec.yaml` |

Under `--remove-unused` a failing `dart fix` exits with whatever code `dart fix`
returned, so a broken analysis stays distinguishable from an unsorted file.

Every user error is one line on stderr — never a stack trace. If you ever see
one, that is a bug worth
[reporting](https://github.com/Franklyn-R-Silva/tidy_imports/issues).

## pre-commit

```yaml
# .pre-commit-config.yaml
repos:
  - repo: https://github.com/Franklyn-R-Silva/tidy_imports
    rev: 'vX.Y.Z' # the latest release tag
    hooks:
      - id: dart-import-sorter
```

The README carries the current tag, kept in step with each release.

The hook runs `dart run tidy_imports` on the staged Dart files, never in
parallel, from the repository root, which has to hold a `pubspec.yaml` with
`tidy_imports` in its `dev_dependencies`. When it sorts a file, pre-commit
fails the commit; stage the result and commit again.
`flutter-import-sorter` is the same hook under its old name, kept so existing
configs still work.

A staged file outside the [scanned folders](getting-started.md#directories-scanned)
or listed in `ignored_files` is left alone. Add `args: [--exit-if-changed]` to
refuse the commit instead of sorting.

pre-commit puts the staged files after `args:`, and every argument adds files
to the run: `args: ['lib/']` sorts all of `lib/`, plus a staged test file. To
narrow the hook, move the pattern to `files:`, a regex on the path such as
`files: ^lib/.*\.dart$`. Or set `pass_filenames: false` to sort the whole
project on each commit, as the hook did up to 2.10.0, where a pattern in
`args:` narrows the run.

Two config keys reach past the staged files: `sort_pubspec: true` sorts the
root `pubspec.yaml` on every run, so a commit can fail on a pubspec it did not
stage, and `remove_unused: true` runs `dart fix` over the whole project.

lefthook, melos and editor shortcuts are in
[Editors, git hooks and melos](editors.md).
