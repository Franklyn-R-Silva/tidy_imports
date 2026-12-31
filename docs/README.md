# tidy_imports documentation

The [README](../README.md) is the tour. These pages are the reference: every
option, every configuration key, and the reasoning behind the defaults.

| Page | What it covers |
|---|---|
| [Getting started](getting-started.md) | Installing, running, choosing files, moving a file, moving one declaration to its own file, finding a file and its import, what is on by default |
| [Configuration](configuration.md) | Every flag and every config key, the standalone file, config diagnostics |
| [Shaping the output](output-shape.md) | The groups, custom tiers, exports, folder grouping, test doubles, notes above imports |
| [Agreeing with your lints](lint-agreement.md) | `--doctor`, `--flat`, `--relative-imports`, `--package-imports`, `dart format` |
| [Cleaning up](cleanup.md) | Duplicate imports, unused imports, sorting `pubspec.yaml` |
| [The import graph](import-graph.md) | `--report`: cycles, forbidden imports, dead files, dependencies, coupling metrics, Mermaid / DOT / JSON / SARIF. `--deps`: one file's imports, importers and tests. `--why`: the chain of imports between two files. `--context`: what to read before editing a file. `--uses`: the files that use a name. `--affected`: the tests a change reaches. `--map`: a short map of the project for `AGENTS.md` |
| [Tricky imports](tricky-imports.md) | Multi-line, conditional, indented and commented directives — and what is never moved |
| [CI](ci.md) | GitHub Actions, exit codes, JSON for scripts and agents, an MCP server for AI agents, pre-commit, a graph in the job summary, unsorted files marked in the pull request, findings in code scanning |
| [Editors, git hooks and melos](editors.md) | A VS Code task and format on save, an Android Studio / IntelliJ external tool, lefthook, melos scripts |
| [Using it from an AI agent](agents.md) | An agent skill to install, `--setup-agent`, a block for the agent's instructions file, a Claude Code hook that sorts each file it writes, what each command tells the agent |
| [Using it as a library](library-api.md) | The pure functions behind the CLI |
| [Coming from import_sorter](migrating-from-import_sorter.md) | What changed, and how to switch |
| [Architecture](architecture.md) | For contributors: how the code is laid out, and the invariants past bugs taught |
| [Security](security.md) | What the tool promises about security, and the assurance case behind it |
| [Governance](governance.md) | Who decides, the roles, and how the project carries on without its maintainer |
| [Roadmap](roadmap.md) | Where the project is going over the next year, and what it will not do |

Something missing or wrong? [Open an issue](https://github.com/Franklyn-R-Silva/tidy_imports/issues)
— a page that says the wrong thing is a bug like any other.
