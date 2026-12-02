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

### Unsorted files marked in the pull request

```yaml
      - name: Imports are sorted
        run: dart run tidy_imports --exit-if-changed --format=github
```

`--format=github` keeps the usual output and adds one
[workflow command](https://docs.github.com/en/actions/reference/workflows-and-actions/workflow-commands)
per file that needs sorting, so GitHub shows it as an annotation on that file
instead of leaving it in the job log:

```
::error file=/home/runner/work/app/app/lib/main.dart,line=1::Imports are not sorted. Run dart run tidy_imports.
```

- The path is absolute. The runner reads it relative to the checkout, so a
  package in a subfolder (`working-directory: packages/core`) is marked where
  it is. A `%`, `:`, `,` or line break in it is escaped.
- A `pubspec.yaml` that `--sort-pubspec` would reorder is marked the same way.
- GitHub keeps 10 error annotations per step; the log still names every file.
- With `--dry-run` instead, the files are marked and the step passes.

Anywhere else, `--format=github` is an error: a run that writes has nothing
left to mark, and `--report` and `--doctor` have formats of their own.

### Findings in code scanning

`--report --format=sarif` writes cycles, forbidden imports, dead files and
dev-only imports as a
[SARIF 2.1.0](https://docs.github.com/en/code-security/code-scanning/integrating-with-code-scanning/sarif-support-for-code-scanning)
log. Uploaded, each one becomes an alert under *Security → Code scanning*, and
in the pull request that brings it in:

```yaml
jobs:
  import-graph:
    runs-on: ubuntu-latest
    permissions:
      contents: read
      security-events: write # upload the SARIF to code scanning
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
      - uses: dart-lang/setup-dart@2286a0c042b44434fe26d292bbce8d34f7ec662b # v1.8.2
      - run: dart pub get
      - run: dart run tidy_imports --report --format=sarif > tidy_imports.sarif
      - uses: github/codeql-action/upload-sarif@915412ff23e8b7659517e607487dbeae018f2934 # v4.39.5
        with:
          sarif_file: tidy_imports.sarif
```

- The actions are pinned to a commit SHA: this job's token can write to code
  scanning, and a tag can be moved to other code. Dependabot can keep SHA
  pins up to date.
- The step exits 0 whatever it finds, so the upload always runs. To fail the
  job as well, add `--report --exit-if-changed` as a step after the upload.
- A cycle is reported on the first file of its walk, a forbidden import on
  the importing file, a dead file on itself, a dev-only import on each file
  that imports the package — all on line 1.
  Unused and test-only dependencies are warnings, and stay out of the log.
- Paths are absolute `file:` URIs, and `upload-sarif` makes them relative to
  the checkout (its `checkout_path`), so a package in a subfolder — a
  `working-directory:` step, melos — is marked on the right file.
- A private repository needs GitHub Code Security for code scanning, and
  `actions: read` beside `security-events: write`.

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
