# Contributing to tidy_imports

Thanks for stopping by. tidy_imports has one maintainer, so every bug report,
question and pull request helps, and none of them has to be perfect: a
two-line issue with a sample file is enough to start.

- **Something broke, or you want a feature?**
  [Open an issue](https://github.com/Franklyn-R-Silva/tidy_imports/issues/new/choose).
  Only "what happened" and one checkbox are required.
- **A question, or not sure it is a bug?** Ask in
  [Discussions](https://github.com/Franklyn-R-Silva/tidy_imports/discussions/categories/q-a).
- **Want to write code or docs?** Pick an issue labelled
  [`good first issue`](https://github.com/Franklyn-R-Silva/tidy_imports/labels/good%20first%20issue)
  or [`help wanted`](https://github.com/Franklyn-R-Silva/tidy_imports/labels/help%20wanted),
  and leave a comment saying you are on it so nobody duplicates the work. An
  idea of your own is welcome too.
- **A small fix you'll make yourself?** No issue needed: open the pull request
  directly and describe the problem in it.
- **A new feature or a change to the public API?** Open an issue first, so we
  can agree on the approach before you spend the time.

Issues and pull requests usually get a first reply within a few days. Please be
kind ([Code of Conduct](CODE_OF_CONDUCT.md)), and report security problems
[privately](SECURITY.md), not in an issue.

## Your first contribution in 5 minutes

You need Git and the **Dart SDK 3.8 or newer** (Flutter 3.32 or newer ships
it). The package supports Dart 3.0, but its dev dependency `lints` needs 3.8 to
resolve, so `dart pub get` fails on an older SDK.

```sh
# Fork the repository on GitHub, then:
git clone https://github.com/<your-user>/tidy_imports.git
cd tidy_imports
dart pub get

# A fast check that the setup works: pure functions, no subprocesses
dart test test/sort_test.dart

# Your working copy of the tool, run on this repository, writing nothing
dart run bin/tidy_imports.dart --dry-run

git checkout -b fix/short-description
```

Make the change, add a test next to similar ones (see [Tests](#tests)), push
the branch and open a pull request. That's it: CI runs every other check.

### Before you push

These three catch nearly everything CI does (the full list is in
[What CI checks](#what-ci-checks)). The full suite takes a couple of minutes,
since the CLI tests spawn the real binary.

```sh
dart format .                          # auto-format
dart analyze --fatal-infos             # static analysis; infos fail the build
dart test                              # the whole suite
```

Note `--fatal-infos`: a lint *info* fails CI, not just a warning.

The coding style is [Effective Dart](https://dart.dev/effective-dart), as
`dart format` and the `package:lints` recommended set in
`analysis_options.yaml` apply it; CI enforces both on every pull request.

### After you open the pull request

- **First PR here?** GitHub holds the CI run until the maintainer approves it.
  That is GitHub's default for forks, not a judgement on your change.
- **CI goes red and you don't know why?** Say so in the PR. Help is part of the
  review.
- **No version bump, no changelog entry needed.** Both are written when a
  release is cut, and you are credited there.
- **`main` moved under you?** The branch has to be up to date before merging;
  the *Update branch* button on the PR does it, and either of us can press it.
- With *Allow edits by maintainers* checked, small fixups (a doc line, a test
  name) can be pushed onto your branch instead of going back and forth.
- Draft PRs are welcome when you want feedback early.

## Changing the code

Before changing `lib/` or `bin/`, read [`docs/architecture.md`](docs/architecture.md):
it explains how the pieces fit, and most of it is an invariant a past bug taught.

### Where things live

```
bin/
  tidy_imports.dart       # CLI entry point: the only code that touches files or the console
lib/
  tidy_imports.dart       # The one public library: exports what docs/library-api.md documents
  src/
    sort.dart             # Core import-sorting logic (+ custom tiers)
    files.dart            # File discovery
    args.dart             # Help output
    config.dart           # Config loading (pubspec.yaml / tidy_imports.yaml)
    config_edit.dart      # Line editor behind --doctor --apply
    pubspec_sort.dart     # pubspec.yaml dependency sorting
    diff.dart             # Unified diff behind --diff
    graph.dart            # Import graph: cycles, dead files, metrics (--report)
    graph_export.dart     # Mermaid / DOT / JSON / SARIF rendering of the graph; GitHub annotations
    dependencies.dart     # pubspec.yaml audit: unused, dev-only and test-only dependencies
    doctor.dart           # --doctor: the config against analysis_options.yaml
    declarations.dart     # What a file declares at its top level, read from the text
    extract.dart          # Taking one declaration out of its file, for --extract
    context.dart          # Which files --context lists, and in what order
    edit_distance.dart    # The closest name, for a misspelled key or path
    version.dart          # Version constant (bumped by hand, checked by CI)
skills/                   # The agent skill users install; its text is agentInstructions in setup.dart
test/                     # See "Tests" below
tool/
  check_version_sync.dart # CI: every place a version is written agrees
  check_coverage.dart     # CI: line coverage of lib/ stays above the floor
  mcp_bench.dart          # What each --mcp tool call costs on a generated project
  accuracy_bench.dart     # Whether the graph and --affected are right, on public projects
docs/
  architecture.md         # How it fits together, and why — read before changing lib/
```

### Tests

**New behaviour and every bug fix come with a test.** A bug fix's test fails
without the fix. A pull request that changes `lib/` or `bin/` without one is
not merged, unless the change cannot be tested and the review says why.

Where a test goes depends on what you touched:

- `test/sort_test.dart` — core grouping and ordering
- `test/directives_test.dart` — directive shapes, comments, strings, exports
- `test/features_test.dart` — custom tiers, config loading, pubspec sorting
- `test/graph_test.dart` — the import graph and its exports
- `test/extract_test.dart` — taking a declaration out of a file, for `--extract`
- `test/context_test.dart` — the order of `--context`, and what changed with a file
- `test/dependencies_test.dart` — the dependency audit
- `test/doctor_test.dart` — `--doctor` and `--apply`
- `test/diff_test.dart` — the unified diff behind `--diff`
- `test/cli_test.dart` — anything only the binary does: writing files, exit
  codes, flags, config discovery. It spawns the real binary on a temp project.

### Adding an option

An option lives in six places, and a missing one is a bug a user meets:

1. the parser in `bin/tidy_imports.dart` — negatable if it mirrors a config key;
2. the `_help` text in `lib/src/args.dart`;
3. `TidyConfig` in `lib/src/config.dart`, **and** its key in `_knownKeys`, or a
   valid config starts warning (the test
   `every option the reader supports passes without a word` catches it);
4. the table in [`docs/configuration.md`](docs/configuration.md);
5. the options table in the README;
6. `tidy_imports.schema.json`, which editors validate the standalone file
   against (a test fails when it drifts from the reader).

### Documentation

The README is the package's landing page on pub.dev: a tour that links out. The
reference lives in [`docs/`](docs/README.md), read on GitHub and left out of the
package. Links from the README into `docs/`, and its images, are absolute GitHub
URLs, since the same file renders on pub.dev.

### Commit messages

This project uses **Conventional Commits**: they keep the history readable and
make the next version bump obvious at a glance. Don't let it block you; a
title can be fixed before merge.

| Prefix | When to use | Version effect |
|---|---|---|
| `feat: ...` | New feature | minor bump |
| `fix: ...` | Bug fix | patch bump |
| `feat!: ...` | Breaking change | major bump |
| `docs: ...` | Documentation only | no bump |
| `test: ...` | Adding/fixing tests | no bump |
| `refactor: ...` | Refactor without behavior change | no bump |
| `chore: ...` | Maintenance, CI, tooling | no bump |

```
feat: add --dry-run flag to preview changes without writing
fix: handle files with only a BOM character correctly
docs: add example of Flutter pre-commit hook setup
feat!: rename --no-comments to --skip-comments
```

For a breaking change you can also use the `BREAKING CHANGE:` footer.

### What CI checks

`main` is protected: every change arrives through a PR, and a PR cannot be
merged until CI is green.

| Check | What it runs |
|---|---|
| `check` | format, `analyze --fatal-infos`, version sync, `pub publish --dry-run`, `skills_lint` on `skills/` |
| `test (stable)` | the suite, plus line coverage of `lib/` at 85% or above |
| `test (beta)` | the suite on the next SDK |
| `min SDK (3.0.0)` | that the package still resolves and runs on the oldest SDK `pubspec.yaml` claims |

Those four are required by the branch ruleset. These also run on every PR and
are expected green:

| Check | What it runs |
|---|---|
| `test (stable) on windows` | the suite on Windows, where path-separator bugs show up |
| `pana` | pub.dev's scorer; fails on any pub point below the maximum (160/160) |
| `dependency review` | fails if the PR adds a pub package or action with a known vulnerability |
| `CodeQL` | GitHub's code scanning of the workflows (injection, excess permissions); Dart itself is not a CodeQL language |

Actions in `.github/workflows/` are pinned to a full commit SHA with the version
as a trailing comment (`uses: owner/action@<sha> # vX.Y.Z`); Dependabot keeps
both up to date. A tag can be moved to point at other code; a SHA cannot.
The `coverage` and `skills_lint` tools in `test.yml` are pinned too, but
Dependabot does not see them, so they are bumped by hand.

## For maintainers

### Release process

Releases are cut by hand. One commit moves the version everywhere it is
written, and CI refuses the push if any of them lags behind:

1. Pick the version from the commits since the last tag — `feat:` means a minor
   bump, `fix:` a patch, `feat!:` a major.
2. In a single commit, set:
   - `version:` in `pubspec.yaml`
   - `packageVersion` in `lib/src/version.dart`
   - a new section at the **top** of `CHANGELOG.md`, newest first, crediting
     outside contributors
   - the two lines the README hands people to copy: `tidy_imports: ^x.y.z`
     and the pre-commit `rev: 'vx.y.z'`
   - every `tidy_imports: ^x.y.z` in `docs/` (the melos example)
3. Check it locally before pushing — this is the same gate CI runs:

```sh
dart run tool/check_version_sync.dart
dart pub publish --dry-run
```

4. Merge it, then push the tag:

```sh
git tag v1.5.1
git push origin v1.5.1
```

5. The tag publishes. [`publish.yml`](.github/workflows/publish.yml) first
   checks that the tagged commit is on `main` and runs the tests on it; a tag
   anywhere else, or one whose tests fail, publishes nothing. Then it runs
   dart-lang's official publish workflow: a dry run, then the upload with a
   short-lived OIDC token. pub.dev only accepts it from this repository, for a
   `v{{version}}` tag that matches `pubspec.yaml`, from the `pub.dev`
   environment, which only `v*` tags can use. No secret is stored. Manual
   publishing is off on the package's pub.dev admin page, so do not run
   `dart pub publish` by hand. Its `attest` job then signs the archive pub.dev
   serves ([Verifying a release](SECURITY.md#verifying-a-release)); if that
   job fails, re-run it, or the version ships unsigned.
6. Create the GitHub Release for the tag with the CHANGELOG section
   (`gh release create v1.5.1 --notes-file <section>`). Publishing it also
   triggers the Context7 refresh.

### Dependency updates

Dependabot opens PRs monthly for GitHub Actions and for the pub dependencies,
each ecosystem grouped into a single PR. Action updates wait seven days after a
release, so a hijacked one is usually pulled before it reaches a PR. They go
through the same checks as anything else.
