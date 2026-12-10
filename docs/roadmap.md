# Roadmap

Where tidy_imports intends to go over the next year (December 2026 to
December 2027), and what it means to stay out of. It is a direction, not a
promise; the issue tracker has the detail.

## 3.0.0

Shipped on 2026-12-05; the [CHANGELOG](../CHANGELOG.md) lists every change.
It was tracked in the [3.0.0 milestone](https://github.com/Franklyn-R-Silva/tidy_imports/milestone/22),
with the plan in [#166](https://github.com/Franklyn-R-Silva/tidy_imports/issues/166).
It made the import graph the tool people and AI coding agents use to find,
understand and reorganise Dart files:

- **A bug sweep** of 2.11.0: the sorter, the graph (`--report`, `--move`) and
  the configuration.
- **JSON output for every run** (#135), not only `--report`.
- **Asking the graph:** what a file imports and what imports it (`--deps`,
  #136), the file a `package:` URI names (`--where`, #137), and the tests a
  change reaches (`--affected`, #141).
- **Reorganising:** moving a folder, or several files at once, all or nothing
  (#140), and naming files that live in another feature's folder (#139).
- **For agents:** a short Markdown map of the project (`--map`, #138), an MCP
  server (`--mcp`, #142), and docs on using the tool from an agent (#134).
- **The library API changes** 2.0.0 announced (#143). Nothing changes on the
  command line.

## 3.1.0

Shipped on 2026-12-10; the [CHANGELOG](../CHANGELOG.md) lists every change.
It was tracked in the [3.1.0 milestone](https://github.com/Franklyn-R-Silva/tidy_imports/milestone/23),
with the plan in [#304](https://github.com/Franklyn-R-Silva/tidy_imports/issues/304).
3.0.0 gave people and AI coding agents the import graph by file; 3.1.0 gave
it to them by name:

- **A bug sweep** of 3.0.0: the sorter's directive reader, the graph, `--move`,
  `--doctor` and the MCP server.
- **Names:** where a name is declared and the import that reaches it
  (`--find`, #296), the imports `dart analyze` reports as missing
  (`--add-missing`, #297), each feature's main names and a note from the
  config in `--map` (#301), and the folder for a new file (`--place`, #302).
- **Judging a change:** `--report --since=<git-ref>` reports only the findings
  a change adds, so a project with old findings can turn the report on in CI
  (#298).
- **Setting up the agent:** `--setup-agent` writes the instructions, the sort
  hook and the MCP config (#300), and the hook runs in the package of the file
  it sorts (#299). Every read-only graph call is 3-4x faster, with no cache
  (#303).

## After 3.1.0

- Minor and patch releases driven by the issue tracker.
- Keep up with each new Dart SDK: CI already runs the suite on the beta
  channel, so a change in the language surfaces before it ships.
- Keep the pub.dev score at the maximum and the
  [OpenSSF Best Practices](https://www.bestpractices.dev/projects/17138) badge
  current.

## What it will not do

- **Format code.** Layout belongs to `dart format`; tidy_imports orders
  directives and stays in step with it.
- **Analyse types.** Deciding whether an import is unused needs the analyzer,
  so `--remove-unused` calls `dart fix` instead of guessing from the text.
- **Talk to the network.** No telemetry, no update checks, no downloads; it
  reads and writes the project it runs in, nothing else.
- **Ship its own editor plugin.** Editors call the CLI
  ([Editors, git hooks and melos](editors.md)).
