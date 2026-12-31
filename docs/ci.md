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
left to mark, `--report` has formats of its own, and `--doctor` takes only
`json`.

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

### Only the tests a pull request reaches

On a pull request, run only the tests
[`--affected`](import-graph.md#the-tests-a-change-reaches---affected) names; on
`main`, run them all, so what reaches a test some way the graph cannot see is
still caught there.

```yaml
name: tests
on:
  pull_request:
  push:
    branches: [main]

jobs:
  test:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7
        with:
          fetch-depth: 0
      - uses: dart-lang/setup-dart@v1
      - run: dart pub get

      - name: The tests this pull request reaches
        if: github.event_name == 'pull_request'
        shell: bash
        run: dart run tidy_imports --affected --since=origin/${{ github.base_ref }} --format=paths | xargs -r dart test

      - name: Every test
        if: github.event_name != 'pull_request'
        run: dart test
```

- `fetch-depth: 0` fetches the base branch `--since` compares with. The default
  shallow clone has no `origin/main`, and `--since` fails on it.
- `shell: bash` runs the step with `pipefail`, so an `Error:` from `--affected`
  fails it instead of running no test. The default shell does not.
- `xargs -r` runs nothing when no test is affected. In a Flutter app, use
  `flutter test`.
- `--format=paths` names only the tests `dart test` can run from the root: the
  root package's and its workspace members'. A warning names the folders of
  the others, such as an `example/` app's, to run them there. It leaves out
  the integration tests too, which `flutter test` will not run with unit
  tests: run `flutter test integration_test` in a step of its own.

### Only the findings a pull request adds

A project with old cycles or dead files can still hold the line: on a pull
request, [`--report --since`](import-graph.md#what-a-change-adds---since)
fails only on the findings the pull request adds.

```yaml
name: imports
on: [pull_request]

jobs:
  report:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v7
        with:
          fetch-depth: 0
      - uses: dart-lang/setup-dart@v1
      - run: dart pub get

      - name: No new import cycles, dead files or dev-only imports
        run: dart run tidy_imports --report --since=origin/${{ github.base_ref }} --exit-if-changed
```

- `fetch-depth: 0` fetches the base branch and its history. The default
  shallow clone has neither, and `--since` fails with one `Error:` line.
- `--format=sarif` with `--since` writes only the new findings, for
  [code scanning](#findings-in-code-scanning) to mark in the pull request.

### The metrics over time

One report says how the project is today. To see whether it is getting better
or worse, keep the numbers of each push to `main`. This workflow adds one line
to `history.jsonl`, on a branch of its own that it creates the first time:

```yaml
name: import metrics
on:
  push:
    branches: [main]

concurrency: import-metrics # two pushes at once would race for the branch

jobs:
  metrics:
    runs-on: ubuntu-latest
    permissions:
      contents: write # push the import-metrics branch
    steps:
      - uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
      - uses: dart-lang/setup-dart@2286a0c042b44434fe26d292bbce8d34f7ec662b # v1.8.2
      - run: dart pub get
      - run: dart run tidy_imports --report --format=json > "$RUNNER_TEMP/report.json"

      - name: Add this commit to the history
        run: |
          metrics="$RUNNER_TEMP/metrics"
          if git fetch --depth=1 origin import-metrics; then
            git worktree add --detach "$metrics" FETCH_HEAD
          else
            git worktree add --orphan -b import-metrics "$metrics"
          fi
          jq -c --arg commit "$GITHUB_SHA" --arg date "$(git show -s --format=%cI)" \
            '{$date, $commit, summary, features: .metrics.features}' \
            "$RUNNER_TEMP/report.json" >> "$metrics/history.jsonl"
          cd "$metrics"
          git add history.jsonl
          git -c user.name='github-actions[bot]' \
            -c user.email='41898282+github-actions[bot]@users.noreply.github.com' \
            commit -m "Import metrics of $GITHUB_SHA"
          git push origin HEAD:refs/heads/import-metrics
```

To chart it, turn the lines into CSV and open that in a spreadsheet: the
[`summary`](import-graph.md#json) of each commit, or the instability of each
feature:

```sh
git fetch origin import-metrics
git show FETCH_HEAD:history.jsonl > history.jsonl

jq -r '[.date, (.summary | .files, .cycles, .unreachable, .forbidden, .devOnly)] | @csv' history.jsonl > summary.csv
jq -r '.date as $date | .features[] | [$date, .name, .instability] | @csv' history.jsonl > features.csv
```

- The features are the folders at `feature_depth` in the config, `1` by default.
  The `lib/features/<name>/` layout needs
  [`feature_depth: 2`](import-graph.md#coupling-between-features). Set it there,
  not with a flag here, so that `--report --since` on a pull request reads the
  same features.
- The report exits 0 whatever it finds, so a push with findings is kept too.
- GitHub keeps one waiting run per `concurrency` group, so of several pushes in
  a few minutes the ones between can be missing.
- A ruleset that covers every branch has to let the workflow push to
  `import-metrics`. To push nothing, upload `report.json` with
  `actions/upload-artifact` instead: GitHub deletes an artifact after 90 days
  by default.

A pull request shows how it moves each feature with
[`--report --since`](import-graph.md#what-a-change-adds---since).

## Exit codes

| Code | When |
|---|---|
| `0` | Nothing to report. Files were sorted, or — in a read-only mode — none needed it |
| `1` | Something you asked to hear about: a file needs sorting under `--exit-if-changed`, or no file matched at all; a finding under `--report --exit-if-changed` (an unused or test-only dependency is only a warning; with `--since`, only a finding the change added); a conflict or a fight, or an `analysis_options.yaml` it cannot read, under `--doctor --exit-if-changed`; an instructions block out of date under `--setup-agent --exit-if-changed`; a configuration problem under `--strict-config`; a file or directory that could not be read; an invalid pattern, flag or value; `git` failing under `--affected --since` or `--report --since`; a missing or nameless `pubspec.yaml` |

Under `--remove-unused` a failing `dart fix` exits with whatever code `dart fix`
returned, so a broken analysis stays distinguishable from an unsorted file.
Under `--add-missing`, a `dart analyze` that prints no report is an error and
exit 1; its own exit code, 3 when it finds errors, is not.

Every user error is one line on stderr — never a stack trace. An option or a
`--format` the run's mode does not take is one: refused, never ignored, so a
CI step cannot pass on a flag that did nothing. If you ever see a stack trace,
that is a bug worth
[reporting](https://github.com/Franklyn-R-Silva/tidy_imports/issues).

## JSON for scripts and agents

A script, an editor extension or an AI agent should not read the text: its
wording, colours and box drawing change between releases. Add `--format=json`
to a sort, `--dry-run`, `--exit-if-changed`, `--move`, `--extract`, `--doctor`, `--report`,
`--deps`, `--why`, `--context`, `--where`, `--find`, `--uses`, `--place`, `--affected`, `--map`, `--setup-agent` or `--suggest-rules`, and the
run prints one JSON document instead, and nothing else on stdout:

```sh
dart run tidy_imports --exit-if-changed --format=json
```

```json
{
  "schemaVersion": 1,
  "tool": "tidy_imports",
  "version": "3.1.0",
  "mode": "check",
  "ok": false,
  "changed": [
    {
      "path": "lib/b.dart"
    }
  ],
  "unchanged": 1,
  "skipped": [
    {
      "path": "lib/a.g.dart",
      "reason": "generated"
    }
  ],
  "warnings": [],
  "errors": []
}
```

| Key | What it holds |
|---|---|
| `schemaVersion` | `1`. Bumped only when a key changes meaning or goes away; a new key is not a new version |
| `tool`, `version` | `tidy_imports` and the version `--version` prints |
| `mode` | `sort`, `check` (`--exit-if-changed`), `dry-run`, `move`, `extract`, `doctor`, `report`, `deps`, `why`, `context`, `where`, `find`, `uses`, `place`, `affected`, `map`, `setup-agent` or `suggest-rules` |
| `ok` | `true` when the run exits 0. The exit code is the same as without `--format=json` |
| `changed` | Each file the run changed — or, under `--dry-run` and `--exit-if-changed`, would change — as `{"path"}`, with its `"diff"` under `--diff`: a Dart file, a `pubspec.yaml` under `--sort-pubspec`, a file `--move` rewrote, each file `--extract` wrote, the new one first, the config file `--doctor --apply` or `--suggest-rules --apply` wrote, each file `--setup-agent` writes or would write, always with its `"diff"`. Not yet a file only `dart fix` changed under `--remove-unused` |
| `unchanged` | A sort, a check or a dry run: how many Dart files were already sorted |
| `skipped` | A sort, a check or a dry run: each file left alone, as `{"path", "reason"}`. The reason is `generated` |
| `added`, `notAdded` | Under `--add-missing` only. `added`: each name that got an import, `{"path", "line", "name", "target", "directive"}`: the file and line the analyzer reported it on, what the import reaches (a project file, or the `dart:` or `package:` URI) and the import line. `notAdded`: each other name, `{"path", "line", "name", "reason", "candidates"}`, `candidates` what declares it, none or several: the project files, or else the `dart:` or `package:` URIs, or the transitive packages that are not in your `pubspec.yaml`. The files are in `changed` too |
| `where` | `--where`: `{"path", "uri", "package", "member", "directive"}`. `uri` is `null` for a file outside every `lib/`, `member` is `null` for the root package, and `directive` is `null` without `--from`. `changed` is empty |
| `find` | `--find`: one entry per declaration, `{"name", "kind", "path", "declaredIn", "line", "uri", "package", "member", "exportedBy", "directive", "source"}`, the project's first, then the `dart:` libraries', the dependencies' and the transitive ones'. `kind` is `class`, `mixin`, `enum`, `extension`, `extension type`, `typedef`, `function`, `getter`, `setter` or `variable`. `source` is `project`, `sdk`, `dependency` (a package your `pubspec.yaml` lists) or `transitive` (one it does not). `path` is the library that declares the name: the file that owns the part, for a name declared in one. `declaredIn` is the file `line` is in, the part or `path`. `exportedBy` lists the project files that export `path` and let the name through. `uri`, `member` and `directive` are as in `where`; `directive` is also `null` when `--from` is `path` or a part of it, when `path` is a part that no library parts, or when `path` is under the `lib/src/` of another package and no public library of it exports the name (when one does, the line names that library, not `path`), and from another part it is the line for that part's library, with a warning. An entry of `sdk`, `dependency` or `transitive` is the public library that reaches the name, never one under `src/`: `uri` is its `dart:` or `package:` URI, `path` and `declaredIn` are absolute paths with `/` (the library, and the file `line` is in), `exportedBy` lists the URIs of the package's other public libraries that reach it, `package` is the package (`null` for `sdk`), `member` is `null` and `directive` is `import '<uri>';` with `--from`. A name declared nowhere is in `errors`. `changed` is empty |
| `uses` | `--uses`: `{"name", "kind", "path", "declaredIn", "line", "files", "tests"}`, `files` one `{"path", "lines"}` per file and `lines` one `{"line", "text"}` per line that mentions the name, described in [the import graph](import-graph.md#the-files-that-use-a-name---uses). `files` is empty when no other file mentions it, `warnings` says when the name is an extension, whose members are used without it, and `uses` is `null` when the name was refused. `changed` is empty |
| `extract` | `--extract`: `{"name", "kind", "from", "line", "to"}`, the declaration, the file and the line it was in, and its new file. `null` when it was refused. The files are in `changed` |
| `ambiguous`, `candidates` | `--uses` and `--extract`: `true` when several project files declare the name, and each of them as `{"path", "line", "kind"}`; else `false` and empty |
| `place` | `--place`: `{"name", "suffix", "files", "folder", "path", "folders"}`. `suffix` is the last `_word` of `name`, `files` how many project files end in it (those under `test/` and `integration_test/` only for `_test`), and `folders` their folders with how many each holds, the most first, each feature's own folder written `*` (`lib/features/*/data/`) when they are in two or more features. `folder` is the first of them when it holds 3 or more and two in every three, else `null`, with the reason in `errors`. `path` is the full path: `folder` and `name` when `folder` has no `*`, the `--feature` folder in place of the `*` with `--feature`, else `null`. `null` itself when the name was refused. `changed` is empty |
| `rules` | `--suggest-rules`: one entry per rule, `{"from", "to", "kind", "fromFiles", "toFiles"}`. `kind` is `layer` or `feature`, and `fromFiles` and `toFiles` count the files under `lib/` each pattern matches. Empty when there is nothing to suggest. `changed` has the config file under `--apply` |
| `moved` | `--move` and `--moves`: each file that moved, as `{"from", "to"}`, with the rename's `"diff"` under `--diff`. A folder lists every file in it. Empty when the move was refused |
| `package`, `files`, `cycles`, … | `--report`: the report's own keys, [described in the import graph](import-graph.md#json), and which of them [`--short`](import-graph.md#the-short-form---short) leaves out or cuts. `changed` is empty |
| `mismatches` | `--doctor`: one entry per key the configuration should change, `{"key", "found", "want", "fixable", "kind", "message"}`. `found` is the value the configuration reads as now, and `kind` is `fight` or `suggestion`, both fixable with `--apply`. A `conflict` between two lints has no key of ours to set: `key`, `found` and `want` are `null`, and `fixable` is `false` |
| `deps` | `--deps`: one entry per path, `{"path", "imports", "packages", "importers", "tests", "distance", "cycleFiles"}`, described in [the import graph](import-graph.md#one-file---deps). `changed` is empty |
| `why` | `--why`: `{"from", "to", "chain"}`, `chain` one `{"from", "line", "directive", "to"}` per step, described in [the import graph](import-graph.md#how-one-file-reaches-another---why). `chain` is empty when there is none, and `why` is `null` when a path was refused. `changed` is empty |
| `context` | `--context`: `{"path", "budget", "used", "files", "history"}`, described in [the import graph](import-graph.md#what-to-read-before-editing-a-file---context). `null` when the file was refused. `changed` is empty |
| `affected` | `--affected`: one entry per test, `{"path", "because", "through"}`, described in [the import graph](import-graph.md#the-tests-a-change-reaches---affected). Empty when no test is affected. `changed` is empty |
| `map` | `--map`: the Markdown block, [described in the import graph](import-graph.md#a-map-of-the-project---map). `changed` holds the `--write` file when it changed or would change |
| `features` | `--map`: one entry per feature of the map's table, `{"name", "files", "names", "note"}`: its main public names (at most 5, maybe none) and its line from `feature_notes`, or `null` |
| `warnings` | Each warning, as stderr says it without the `Warning:` label. Under `--doctor`, its notes and the problems reading `analysis_options.yaml` too |
| `errors` | Each error, the same way. A file a check finds unsorted is not one: it is in `changed`, and `ok` is `false`. Nor is a map `--map --write --exit-if-changed` finds out of date, or a block `--setup-agent --exit-if-changed` does |

Paths are from the project root, with `/` on every platform. stderr does not
change: warnings and errors still go there too, as under `--report --format`,
so a person watching the run sees them. A command line that does not parse has
no format yet, so its error is on stderr alone.

`--stdin` writes the file to stdout, so it takes no `--format`.

### An MCP server: `--mcp`

AI coding agents (Claude Code, Cursor, VS Code, Windsurf, Zed and others) call
outside tools through the Model Context Protocol. `--mcp` starts an MCP server
on stdin and stdout, for the project in the folder it starts in, or in the
one a call names in [`root`](#another-folder-root):

```sh
claude mcp add tidy_imports -- dart run tidy_imports --mcp
```

```json
{
  "mcpServers": {
    "tidy_imports": {"command": "dart", "args": ["run", "tidy_imports", "--mcp"]}
  }
}
```

The second form is the `mcpServers` file of Cursor (`.cursor/mcp.json`) and
Claude Code (`.mcp.json` at the project root). VS Code's `.vscode/mcp.json`
names the key `servers` and wants `"type": "stdio"`:
[its snippet](agents.md#as-mcp-tools) is with the agent docs.

Its `initialize` answer carries `instructions`: when to call each tool
instead of grep, find or mv, the [agent block](agents.md) written for the
tools. Clients that read them, Claude Code among them, pass them to the
model, so the server is enough without an `AGENTS.md` block.

Each tool runs the matching mode with `--format=json` and answers with its
JSON document, so it reads the config and the files fresh on every call.
`find_name` runs in the server's own process instead, with the same document,
and keeps what it read of the packages and of the SDK until a file changes:

| Tool | Runs | Writes |
|---|---|---|
| `sort_imports` | a sort of `files`, or of the project | yes |
| `check_imports` | `--exit-if-changed --diff` on `files`, or on the project | no |
| `import_report` | `--report --short`, or without `--short` when `full` is true, narrowed by `patterns`, `--since` the git ref `since`, and `--feature-depth` from `feature_depth` | no |
| `file_deps` | `--deps` on `paths`, with `depth`: a whole number or `"all"` | no |
| `why` | `--why` from the file `from` to the file or folder `to` | no |
| `context` | `--context` on `path`, with `--budget` from `budget` and `--feature-depth` from `feature_depth` | no |
| `where` | `--where` on `query`, with `from` | no |
| `find_name` | `--find` on `names`, with `from`, in the server's own process | no |
| `uses` | `--uses` on `name`, a name or `<path>:<Name>` | no |
| `add_missing_imports` | `--add-missing` on `files`, or on the project | yes |
| `place_file` | `--place` on `name`, with `--feature` from `feature` and `--feature-depth` from `feature_depth` | no |
| `project_map` | `--map`, with `--feature-depth` from `feature_depth`: the Markdown under `map`, each feature's names and note under `features` | no |
| `affected_tests` | `--affected` on `paths`, or `--since` the git ref `since` | no |
| `extract_declaration` | `--extract` of `name`, a name or `<path>:<Name>`, to the new file `to`; `dry_run` is true unless set to false, and adds `--diff` | yes |
| `move_files` | `--move` of a file or a folder from `from` to `to`, or one `--moves` run of the `[from, to]` pairs in `moves`, all or nothing; `dry_run` is true unless set to false, and adds `--diff` | yes |

`files` and `patterns` hold regular expressions on the path from the project
root, as the command line's positional arguments do (a path is one too).
`paths` holds plain paths or `package:` URIs, never read as a pattern.

`import_report` answers with [the short form](import-graph.md#the-short-form---short)
of the report, since the whole document of a project of thousands of files is
megabytes, more than an agent can read. It leaves out `files`, what each file
imports, and cuts every other list to 20 entries. A cut list has its key plus
`LeftOut` after it, with how many are `shown` of the `total`. Given `since`, it
answers with `summary` and `since` alone, without the findings the project
already had. Two arguments give the rest: `patterns` asks about some files, and
`"full": true` gives the whole document, `files` included.

#### Another folder: `root`

Every tool takes an optional `root`: the folder that holds the `pubspec.yaml`
to work on, absolute or from the folder the server started in. Every other
path of the call is from it. Pass it in two cases:

- **A git worktree**: `{"root": "../wt", "files": ["lib/main.dart"]}` sorts the
  worktree's file. Without `root`, the call sorts the one of the checkout the
  server started in.
- **A monorepo**, when the server started at a root with no `pubspec.yaml`:
  `{"root": "apps/shop", "paths": ["lib/main.dart"]}`. In a pub workspace,
  leave `root` out, or name the workspace's root: a call inside one member sees
  only that member, not what the others import from it.

`root` may name the folder the server started in, a worktree of the same
repository (as `git worktree list` gives them), or a folder inside one of
those. Any other is refused, and so is one that a link or a `..` leads to:
the tools that write go no further than that. With no git, only the server's
own folder and what is inside it are allowed, and the refusal says why git
could not list the worktrees.

After its document, each answer has a second text, `Folder: <path>`: the
folder it is about. When that folder has no `pubspec.yaml`, the text also tells
the agent to pass `root`. An answer that refuses `root` has only the reason.
The `tidy-imports://map` resource takes no `root`: for another folder, call
`project_map`.

A tool that writes is marked `destructiveHint`, and one that only reads
`readOnlyHint`, so the client can ask before a write. Each input schema has
`additionalProperties: false`, and an argument a tool does not take is an
error that names it, never dropped. So is a string that holds a NUL
character, which the system would cut short. `isError` is true when the
tool failed: the document's `errors` is not empty, an argument is wrong, or
the program cannot be started again. A check that finds an unsorted file did
not fail: its document has `ok: false`, the file in `changed`, and `isError`
is false. The server speaks JSON-RPC 2.0, one message per line, with the
`initialize` handshake of MCP 2024-11-05, 2025-06-18 and 2025-11-25. A client
that asks for 2025-03-26, which requires JSON-RPC batches, is answered with
2025-11-25. A message without `"jsonrpc": "2.0"`, a batch, or a request whose
`id` is neither a string nor an integer (`null`, `1.5`, or one past 64 bits)
is an `Invalid request` error. Protocol messages are the whole
of stdout; what the modes say on stderr goes to stderr.

The server also lists one MCP resource, `tidy-imports://map`: the Markdown
`--map` prints, as `text/markdown`. A resource is a document the client
attaches to the conversation, so the agent gets the map without calling
`project_map`. Each read runs `--map` again, so the map is never stale. An
unknown URI is a JSON-RPC error (`-32002`), and so is a map that cannot be
made (`-32603`, with the reason). A configuration warning goes to stderr only;
`project_map` also has it under `warnings`. The server takes no subscription and sends
no `listChanged`. [Attach the map](agents.md#attach-the-project-map) says how
in Claude Code and VS Code.

A tool call costs what its command costs, because it runs that command.
Nothing is kept between calls, so a repeated call takes as long as the first,
and every read-only tool reads every Dart file again: its time grows with the
size of the source. On a Ryzen 7 5800H laptop a read-only tool takes about
0.35 s on 2,000 files of a usual size and 1.5-2 s on 10,000; `project_map`,
which also reads what each file under `lib/` declares, takes about three
times that. `check_imports` on a few files stays under 0.1 s, and memory
under 80 MB.
[The architecture notes](architecture.md) have the numbers and the script
that measures them.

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
