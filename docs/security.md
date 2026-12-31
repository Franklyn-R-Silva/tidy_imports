# Security

What you can and cannot expect from tidy_imports in terms of security, and
the argument (the *assurance case*) for why those expectations hold. To report
a vulnerability, see [SECURITY.md](../SECURITY.md).

## What you can expect

These are the tool's security requirements. A way to break one is a
vulnerability; please report it.

1. **It stays inside the project.** It reads and writes only files under the
   directory it runs in, besides the temporary copy `--report --since` makes
   of the tree at the ref and the one-file folder `--extract` gives `dart fix`.
   A path argument that resolves outside it is
   refused, and file discovery does not follow links out of it. Under
   `--mcp`, a call's `root` picks the directory: the one the server started
   in, a worktree of its git repository, or a folder inside one of those, and
   no other ([boundary 8](#trust-boundaries)). The one
   exception reads and never writes: `--find`, `--uses`, `--extract` and `--add-missing` read Dart
   files of the packages `.dart_tool/package_config.json` points at (the pub
   cache, a package by path) and of the Dart SDK, to say what they declare.
   They list a package's `lib/` without following links, and follow an
   `export` only to a file under one of those folders.
2. **It writes only what it says.** Sorted Dart files, with the imports
   `--add-missing` adds; `pubspec.yaml` with `--sort-pubspec`; the
   configuration with `--doctor --apply`; files moved and the imports pointing
   at them with `--move` and `--moves`; a declaration's old and new file and
   the files that use it with `--extract`; the map block in the `--write` file
   with `--map`; the instructions block in `AGENTS.md` (or the `--write`
   file), `.claude/settings.json` and `.mcp.json` with
   `--setup-agent --apply`. `--dry-run` and `--exit-if-changed` write nothing.
3. **A failed write does not lose the file.** When a write fails partway (a
   full disk), the original bytes are put back.
4. **It runs no code from the project.** Dart files, `pubspec.yaml`,
   `tidy_imports.yaml` and `analysis_options.yaml` are read as text and YAML
   data, never evaluated.
5. **It does not use the network** and handles no credentials: no telemetry,
   no update checks, no downloads. The `dart fix` and `dart analyze` it starts
   run with `--suppress-analytics`, so the SDK sends no telemetry for them; your
   SDK's telemetry setting is not changed.
6. **Releases are signed.** Every version published after 2.11.0 has a signed
   provenance attestation you can check (see
   [Verifying a release](../SECURITY.md#verifying-a-release)).

## What you cannot expect

- **It is not a sandbox.** It runs with your permissions, like any developer
  tool.
- **`--remove-unused` and `--add-missing` run the Dart SDK on the project.**
  They call `dart fix --code=unused_import` and `dart analyze --format=json`,
  and the analyzer honours the project's `analysis_options.yaml`, including
  analyzer plugins it enables. On a project you do not trust, leave those
  flags off.
- **Edits are not transactional across files.** `--extract` puts back what it
  wrote when a write fails, but a run that stops halfway
  (killed, or a disk that fills) leaves some files sorted and some not. Keep
  the project under version control.
- **Pathological input can be slow.** A huge or crafted file is not guaranteed
  to be processed in bounded time.
- **Only the latest release gets security fixes** ([SECURITY.md](../SECURITY.md)).

## Assurance case

### Threat model

What is worth protecting:

- the files of the project tidy_imports runs on, and anything else on the
  machine or CI runner it runs on;
- the `GITHUB_TOKEN` and other secrets of a CI job that runs it;
- the integrity of the package people install from pub.dev.

Who might attack, and how:

- **Someone who controls the project's content**, such as a pull request from
  a fork that CI sorts or checks: crafted Dart files, file names, links and
  configuration that try to make the tool write elsewhere, run code, or inject
  commands into the CI log.
- **Someone who compromises a dependency or a GitHub Action**, to get code into
  the package or into the release pipeline.
- **Someone who wants to publish a version that is not built from this
  repository.**

### Trust boundaries

| # | Boundary | What crosses it |
|---|---|---|
| 1 | Project files → tool | Dart sources, file and directory names, links, `pubspec.yaml`, `pubspec.lock`, `tidy_imports.yaml`, `analysis_options.yaml`, stdin. All untrusted. For `--find`, `--uses`, `--extract` and `--add-missing`, the Dart sources of the packages in `.dart_tool/package_config.json` and of the SDK too, read as text and never run: a package's `export` is followed only to a file under the folders those two name, and a link in a package's `lib/` is not. |
| 2 | Command line → tool | Flags and path arguments. Trusted as the user's intent, but paths are still checked against the project root. |
| 3 | Tool → file system | Writes and renames, confined to the project, and `--report --since`'s copy of the tree at the ref, in a new temporary folder it deletes before it prints (a killed run can leave it). So does `--extract`, with the declaration, its imports and a package config in it. |
| 4 | Tool → subprocesses | `dart fix`, only with `--remove-unused`, on the project, and with `--extract`, on its temporary folder, whose `analysis_options.yaml` is empty, so the project's analyzer plugins do not run. `dart analyze --format=json`, only with `--add-missing`, on the run's files. The tool itself, once for each `--mcp` call but `find_name`, which runs in the server's own process, and for each read of the `tidy-imports://map` resource (boundary 8); the child runs in the folder of the call's `root`. `git`, only with `--affected --since`, `--report --since`, `--context`, and an `--mcp` call whose `root` is outside the server's folder, for which it runs `git worktree list --porcelain` in the server's folder, and `git rev-parse --git-common-dir` there and in the folders it lists; a ref that starts with `-` is refused. `--context` runs `git rev-parse` and one `git log`, with its file after `--` and `--literal-pathspecs`, so it is read as neither an option nor a pattern; of the names git prints it only reads the size and the first bytes of regular files in the project, never through a link. `--report --since` reads the tree at the ref with `git ls-tree` and `git cat-file --batch` and writes nothing into the repository, its index or its worktrees; of the tree it copies only regular `.dart` files and pubspecs, never a link, and skips a path with `\` or `:`, or with a folder that is empty or starts with `.` (`..` among them), so nothing is written outside its folder; a test builds such a commit with `git mktree`. Arguments are passed as a list, never through a shell. |
| 5 | Tool → CI log | `--format=github` annotations and `--report --format=sarif`, read by GitHub. |
| 6 | Repository → pub.dev | `publish.yml` on a `v*` tag of a commit on `main` whose tests pass, through an OIDC token. |
| 7 | Third-party code → package and pipeline | Three runtime dependencies (`args`, `tint`, `yaml`), dev dependencies, GitHub Actions. |
| 8 | MCP client → tool | `--mcp` reads JSON-RPC on stdin from an AI agent. Each call runs the tool again as a child process, but `find_name`'s, which runs in the server's own process and so starts none. A read of the one resource, `tidy-imports://map`, runs `--map` the same way; any other URI is refused, and none is read as a path. Paths and patterns go after `--` or are bound with `=` (`--where=<query>`), so they are never read as flags. A string with a NUL, an argument the tool does not take, and a `dry_run` that is not a boolean are refused. `move_files` and `extract_declaration` write only when `dry_run` is `false`, and the tools that write say so with `destructiveHint`. The checks of boundaries 2 and 3 apply to every call, from the folder of its `root`. `root` may name the folder the server started in, a worktree of the same repository as `git worktree list` gives them, or a folder inside one of those. A listed folder that is no longer of the repository, such as one deleted and cloned over, does not count. It is compared as a real path, with links and `..` resolved, and that path is the one used, so a link in the project does not lead out of it. Any other folder is refused before anything in it is read or written, and with no git, or outside a repository, only the server's folder and what is inside it are allowed. So a client that allows the tools that write allows them in every worktree of the repository. Each answer names its folder. |

### Secure design principles

Following Saltzer and Schroeder:

- **Economy of mechanism.** `lib/` is pure functions over strings; only
  `bin/tidy_imports.dart` touches files, the console and processes, so the
  code that can do harm is small and in one place. Three runtime
  dependencies.
- **Fail-safe defaults.** The check modes write nothing; deleting an import is
  opt-in; a path outside the project is refused rather than followed; an
  unknown configuration key is reported, never silently obeyed.
- **Complete mediation.** Every path argument (files, `--stdin`, `--move`,
  `--extract`, `--write`) goes through `projectRelative`, which normalises `..` and
  refuses what lands outside the root; every directory walk goes through
  `_readDir`, which does not follow links and skips a linked `lib/` (#69);
  and `rewrite` never writes through a link. That root is the folder the tool
  runs in, or the `root` of an `--mcp` call, which goes through `_callRoot`: it
  resolves links and `..`, and refuses a folder outside the server's and its
  repository's worktrees (#434).
- **Open design.** All code and CI are public; no security depends on a
  secret.
- **Separation of privilege.** A change needs a pull request with green
  required checks; a release needs a tag, the `pub.dev` environment, and
  pub.dev's own check that the upload comes from this repository.
- **Least privilege.** Workflows get a read-only token by default and each job
  asks only for what it uses; the tool asks for no network access and runs no
  shell.
- **Least common mechanism.** It is a local process with no server, daemon or
  shared state.
- **Psychological acceptability.** `--dry-run` and `--diff` show what would
  change before anything is written.

### Common weaknesses countered

| Weakness | How it is countered |
|---|---|
| Path traversal (CWE-22) and link following (CWE-59) | `projectRelative`, `_readDir`, `rewrite` and `_callRoot` above; `test/cli_test.dart` covers linked directories (#69, #104) and, since 3.1.0, a write through a link or outside the project by `--map --write`, `--sort-pubspec` and `--doctor --apply`, and an `--mcp` `root` that names another project, by its path, a `..`, a link or a worktree's old folder (#434); `test/graph_test.dart` covers import URIs that climb above the root. |
| OS command injection (CWE-78) | Each subprocess of boundary 4 is a fixed program with an argument list; no shell. The only text from the project in the arguments is the file paths `--add-missing` hands to `dart analyze` and the one `--context` hands to `git log`; a git ref may not start with `-`. |
| Code injection (CWE-94) and unsafe deserialisation (CWE-502) | Configuration is parsed by `package:yaml` into plain data; nothing is evaluated; no `dart:mirrors`. |
| Workflow command injection in CI logs (CWE-74) | `--format=github` escapes `%`, `\r`, `\n`, `:` and `,` in GitHub workflow commands (`lib/src/graph_export.dart`); SARIF and JSON go through `jsonEncode`. |
| Memory safety (CWE-119, CWE-416, CWE-787) | Dart is memory-safe, and the package uses no `dart:ffi`. |
| Data loss on a failed write (CWE-460) | `rewrite` restores the original bytes when a write fails (#62). |
| Vulnerable dependencies (CWE-1395) | Few dependencies; Dependabot alerts and monthly updates; `dependency review` blocks a pull request that adds a known-vulnerable package or action. |
| Untrusted code in the pipeline (CWE-829) | Every action pinned to a commit SHA; OpenSSF Scorecard weekly; CodeQL on the workflows; OIDC publishing with no stored token; a signed provenance attestation on every release. |

### Evidence

- The test suite, including `test/cli_test.dart`, which runs the real binary
  on temporary projects; line coverage of `lib/` is held at 85% or more in CI.
- `dart analyze --fatal-infos` with the `package:lints` recommended set, on
  every pull request.
- [OpenSSF Scorecard](https://scorecard.dev/viewer/?uri=github.com/Franklyn-R-Silva/tidy_imports)
  and CodeQL results in the repository's code scanning.
- The [architecture notes](architecture.md), which record the bug behind each
  of these invariants.

New features update this page when they add a boundary, as the MCP server
did in 3.0.0 (boundary 8).
