// Dart imports:
import 'dart:io';

// Project imports:
import 'package:tidy_imports/src/version.dart';

void outputVersion() {
  stdout.writeln('$packageName $packageVersion');
  exit(0);
}

void outputHelp() {
  const title = r'''
 _   _     _          _
| |_(_) __| |_   _   (_)_ __ ___  _ __   ___  _ __| |_ ___
| __| |/ _` | | | |  | | '_ ` _ \| '_ \ / _ \| '__| __/ __|
| |_| | (_| | |_| |  | | | | | | | |_) | (_) | |  | |_\__ \
 \__|_|\__,_|\__, |  |_|_| |_| |_| .__/ \___/|_|   \__|___/
             |___/                |_|
''';

  stdout.write(title);
  stdout.write(_help);
  exit(0);
}

const _help = '''
Sort Dart and Flutter imports, and use the import graph behind them: find
cycles and dead files, find where a name is declared, move files, pick the
tests a change reaches. For you, your CI and your AI agent.

Usage: dart run tidy_imports [options] [patterns...]

Options
  -e, --emojis                   Add emojis to the group comments.
      --sort-exports             Sort `export` directives into their own block,
                                 written after the imports.
      --sort-pubspec             Also sort the dependency lists in pubspec.yaml,
                                 and in that of each package whose files the
                                 run covers.
      --group-by-folder          Break project imports apart by subfolder.
      --group-by-folder-depth=<n>
                                 Folder segments to group by, counted after the
                                 package root. 0 keeps the whole path. Any value
                                 above 0 enables --group-by-folder on its own.
      --separate-relative-imports
                                 Blank line between `package:` and relative
                                 project imports, matching dart format 3.13+.
                                 ON by default — pass the --no- form to stop it.
                                 Only this and --rewrite-exports start on.
      --test-imports             Give project files named fake_* / mock_* their
                                 own "Test imports:" group, written last.
      --flat                     Drop the groups: one alphabetical run per
                                 section (dart:, package:, relative), which is
                                 the order the `directives_ordering` lint
                                 expects. A blank line marks each section
                                 boundary, where dart format 3.13+ writes one
                                 too; --no-blank-lines gives the tight run
                                 back. Exports move only with --sort-exports.
                                 Off by default.
      --relative-imports         Rewrite package:<your_package>/… imports as
                                 relative paths, matching the
                                 `prefer_relative_imports` lint. Only inside
                                 lib/. Off by default.
      --package-imports          The opposite: rewrite relative imports under
                                 lib/ as package:<your_package>/…, matching
                                 `always_use_package_imports`. Off by default;
                                 never together with --relative-imports.
      --rewrite-exports          Let the two above rewrite the exports that
                                 --sort-exports moves too. ON by default; the
                                 --no- form sorts them with the URI as written,
                                 which neither lint reads.
      --attach-comments          Keep a // or /* */ comment written directly
                                 above an import with that import. Without it
                                 the comment ends up below the sorted block.
                                 The note above the first import is a file
                                 header either way. Off by default.
      --remove-duplicates        Drop an import written identically twice,
                                 keeping the first. Off by default.
      --remove-unused            Run `dart fix --code=unused_import` first, so
                                 unused imports go before the sort. Needs the
                                 Dart SDK on PATH. Off by default.
      --no-comments              Leave out the group comments.
      --no-blank-lines           Leave out the blank lines between groups.
                                 (--blank-lines forces them back on.)

  Each flag above is negatable. Pass the opposite form to override your
  config file for a single run: --no-emojis, --comments, --no-sort-exports.

Run modes
      --doctor                   Read analysis_options.yaml — following its
                                 include: chain — and say whether this
                                 configuration agrees with the lints that read
                                 imports (directives_ordering,
                                 prefer_relative_imports,
                                 always_use_package_imports) and with
                                 dart format. Flags two lints that contradict
                                 each other. Sorts nothing.
      --apply                    With --doctor: write the keys it suggests
                                 into tidy_imports.yaml or the pubspec block.
                                 With --suggest-rules: add the rules to its
                                 forbidden_imports list there.
                                 With --setup-agent: write its files.
                                 With --dry-run too, say what it would write.
      --report                   Read the project's own import graph and say
                                 what it found: files that import each other
                                 and, between features, the cheapest cut,
                                 imports a forbidden_imports rule forbids,
                                 files under lib/ no entry point reaches,
                                 dependencies nothing imports, dev-only
                                 packages imported from lib/, bin/ or hook/,
                                 dependencies only tests and tools import,
                                 files that live in another feature's
                                 folder (with the --move that fixes each),
                                 the most imported files, the files under
                                 lib/ no test reaches and how the features
                                 couple. Sorts nothing, writes nothing.
                                 Patterns and ignored_files narrow what is
                                 printed, never what is read.
      --format=<text|mermaid|dot|json|sarif|github|paths>
                                 With --report: print a Mermaid diagram (GitHub
                                 draws it in a README or a pull request),
                                 Graphviz DOT, JSON, or SARIF for GitHub code
                                 scanning instead of text. Only the artifact
                                 goes to stdout.
                                 With --exit-if-changed or --dry-run: github
                                 adds a GitHub Actions annotation for each file
                                 that needs sorting, so the pull request marks
                                 it.
                                 With --affected: paths prints one test per
                                 line, for xargs: those dart test can run
                                 from the root.
                                 Every run but --stdin takes text, the
                                 default, and json: one JSON document
                                 instead of the text — what changed or would
                                 change, the warnings and the errors — and
                                 nothing else on stdout.
      --short                    With --report --format=json: leave out files,
                                 the list with one entry a file, and cut each
                                 other list to 20 entries, saying how many
                                 there are. With --since too, only summary and
                                 since. What the import_report MCP tool
                                 answers with.
      --feature-depth=<n>        With --report, --map, --place, --context or
                                 --suggest-rules: how many
                                 folders under lib/ make a feature (lib/src/
                                 is looked through). Default 1;
                                 lib/features/<name>/ wants 2.
      --where <uri-or-path>      The project file a package: URI names, with its
                                 package; or, given a path, its package: URI.
      --from <file>              With --where: read a relative URI as written
                                 in <file>, or, given a path or a package:
                                 URI, print the import <file> needs to reach
                                 it, relative or package: as
                                 --relative-imports, --package-imports or else
                                 the project's own imports decide. With
                                 --find: the import <file> needs to use it.
      --find <name>...           Where each public top-level name (class,
                                 mixin, enum, extension, typedef, function,
                                 variable) is declared: in the project files,
                                 then the dart: libraries and the packages
                                 of .dart_tool/package_config.json (dart pub
                                 get), by the public URI to import. With the
                                 line, the package: URI and the files that
                                 export it; a part's under its library. Exit
                                 1 when one is declared nowhere. Writes
                                 nothing.
      --uses <name>              The project files that mention a public
                                 top-level name and import it from the file
                                 that declares it, directly or through a
                                 barrel, each with the lines that do, and the
                                 tests that reach them. Exit 1 when several
                                 project files declare it: pick one with
                                 <path>:<Name>. Reads text, not types. Writes
                                 nothing.
      --add-missing              With a sort: run `dart analyze` on the
                                 files, and import the file that declares
                                 each undefined name, when exactly one does:
                                 a project file, else a dart: library, else
                                 a package of your pubspec. For a file under
                                 the lib/src/ of another package of the
                                 project, import the public library that
                                 exports the name. List the other names with
                                 the reason. Needs a project that resolves
                                 (dart pub get).
      --place <file-name>        The folder for a new file, from where the
                                 project keeps the files with its suffix, the
                                 last _word of the name: each feature's own
                                 folder written * (lib/features/*/data/), and
                                 how many of them it holds. Exit 1 when no
                                 folder holds 3 of them or more and two in
                                 every three. Writes nothing.
      --feature <folder>         With --place: the full path in that feature
                                 (lib/features/cart).
      --suggest-rules            The forbidden_imports rules the project
                                 already keeps: each pair of layers (folders
                                 named data, domain, presentation,
                                 application, infrastructure, ui or bloc)
                                 with 3 files under lib/ or more each and no
                                 import from one to the other, tests
                                 included, with that count, and the YAML that
                                 adds them. Writes nothing without --apply.
      --features                 With --suggest-rules: pairs of features at
                                 --feature-depth too.
      --move <from> <to>         Move the Dart file or the folder <from> to
                                 <to>, both paths from the project root, and
                                 rewrite every import, export and part that
                                 points at a moved file, and the moved files'
                                 own relative ones. A file's parts in its
                                 folder move with it. Then sort the files it
                                 touched. Never writes over a file, and
                                 refuses a move into another package, or one
                                 that adds an import cycle or breaks a
                                 forbidden_imports rule. With
                                 --dry-run (and --diff), it says what would
                                 change and writes nothing.
      --moves <file>             Several moves in one run, all or nothing:
                                 one <from> <to> pair a line, # for a
                                 comment, or a --move line --report prints.
                                 - reads them from stdin.
      --extract <name> <to>      Move one top-level declaration, with its doc
                                 comment and annotations, to the new Dart file
                                 <to>, with the imports it uses. The file it
                                 was in, the files that use it through that
                                 one and the barrels that export it are fixed,
                                 and the files it touched sorted. Exit 1, and
                                 nothing written, when several project files
                                 declare the name (pick one with
                                 <path>:<Name>), when it uses a private name
                                 of its file, when the file has parts or when
                                 <to> exists. Runs `dart fix` to find the
                                 imports it needs (dart pub get). With
                                 --dry-run (and --diff), it writes nothing.
      --deps <path>...           For each Dart file: the project files it
                                 imports and the packages, the files that
                                 import it, the tests that reach it at any
                                 depth, and the cycle it is in. The nearest
                                 first; one past a step says how far it is and
                                 through which file. Paths from the project
                                 root, or package: URIs. Sorts nothing, writes
                                 nothing.
      --depth=<n|all>            With --deps: how many steps it follows the
                                 imports both ways. Default 1.
      --why <from> <to>          The shortest chain of imports, exports and
                                 parts from the file <from> to <to>, a file or
                                 any file of a folder (lib/data/), with the
                                 line and the directive of each step. Paths
                                 from the project root, or package: URIs. No
                                 chain is exit 0. Writes nothing.
      --context <file>           The files worth reading before editing <file>,
                                 in order, each with its size and the reason:
                                 what it imports, what imports it (its own
                                 feature first), the tests that reach it, the
                                 imports and importers two steps away, then
                                 the files git history shows changing with
                                 it, such as .arb files, goldens or
                                 pubspec.yaml. Without generated files.
                                 Writes nothing.
      --budget=<bytes>           With --context: how many bytes to read at
                                 most. A file that does not fit in what is
                                 left is marked cut, and a smaller one after
                                 it can still fit. Default: no limit.
      --affected <path>...       The tests that reach the changed files, paths
                                 from the project root or package: URIs,
                                 through the import graph, each with the
                                 reason, the shortest chain first. A file that
                                 is not Dart selects every test of its
                                 package, and a helper under test/ that
                                 nothing imports every test in that folder.
                                 Writes nothing.
      --since=<git-ref>          With --affected: read the changed files from
                                 git instead, everything since the commit
                                 <git-ref> and HEAD share, the working tree
                                 and new files included. With --report: say
                                 only what changed since that commit, the
                                 findings added, those fixed and how each
                                 feature's coupling moved;
                                 --exit-if-changed fails on added ones alone.
      --map                      Print a short Markdown map of the project:
                                 packages, entry points, features with their
                                 main public names and their feature_notes
                                 line from the config, the most imported
                                 files, forbidden_imports rules and how many
                                 cycles, dead files, forbidden imports and
                                 files no test reaches --report finds. For
                                 people and AI agents new to the code.
      --write <file>             With --map: put the map between its marker
                                 lines in <file>, or at its end; - prints it.
                                 With --exit-if-changed, exit 1 instead when
                                 that block is out of date.
                                 With --setup-agent: the instructions file,
                                 AGENTS.md by default.
      --setup-agent              Say what it would write to set up an AI
                                 agent, and write it with --apply: the block
                                 of instructions in AGENTS.md between its
                                 marker lines, the hook that sorts each Dart
                                 file Claude Code writes in
                                 .claude/settings.json, and the MCP server in
                                 .mcp.json. Keeps what the files hold, and
                                 leaves a hook or a server that runs
                                 tidy_imports as it is. With
                                 --exit-if-changed, exit 1 when the block is
                                 out of date.
      --mcp                      Serve the sort, the check, --report, --deps,
                                 --why, --context, --where, --find, --uses,
                                 --add-missing, --place, --map, --affected,
                                 --extract and --move as MCP tools on stdin
                                 and stdout, for an AI agent.
                                 Each tool answers with its mode's
                                 --format=json document, --report's with
                                 --short. The --map Markdown is a resource
                                 too, tidy-imports://map.
      --dry-run                  Report what would change; write nothing.
                                 With --doctor or --suggest-rules, only
                                 beside --apply.
      --stdin=<path>             Read the file at <path> from stdin and write
                                 it to stdout sorted, for an editor's format
                                 on save. The path, saved or not, picks the
                                 package, lib/ and ignored_files; a file a run
                                 would leave alone comes back unchanged.
                                 Writes nothing to disk.
      --exit-if-changed          Exit 1 if anything is unsorted — or, with
                                 --report, on any finding; with --doctor, on
                                 a conflict or a fight. For CI.
      --diff                     With --dry-run or --exit-if-changed: print
                                 a unified diff of each file that would
                                 change, as `git diff` would after a run.
      --ignore-config            Ignore tidy_imports.yaml and the pubspec block.
      --strict-config            Exit 1 on a configuration problem instead of
                                 warning about it. Either way it is reported:
                                 an unknown or misspelled option, a value of
                                 the wrong type, or a standalone
                                 tidy_imports.yaml written in the pubspec shape
                                 — options wrapped in a `tidy_imports:` key,
                                 which is read from there but does not belong
                                 there. For CI.
  -h, --help                     Show this message.
  -v, --version                  Show the version.

Patterns
  Positional arguments are regular expressions matched against each file's
  path from the project root (/lib/main.dart). Write them with forward
  slashes on every platform. An argument that
  names an existing file matches that file alone. With no pattern, the whole
  project is sorted.

Examples
  dart run tidy_imports
  dart run tidy_imports --dry-run
  dart run tidy_imports lib/main.dart
  dart run tidy_imports "lib/features/"
  dart run tidy_imports --sort-exports --group-by-folder-depth=1
  dart run tidy_imports --report          # cycles, dead files, coupling
  dart run tidy_imports --report --format=mermaid > imports.mmd
  dart run tidy_imports --report --since=origin/main  # what a change adds
  dart run tidy_imports --exit-if-changed --format=github  # in GitHub Actions
  dart run tidy_imports --dry-run --format=json  # for a script or an agent
  dart run tidy_imports --doctor          # which options your lints want
  dart run tidy_imports --doctor --apply  # ...and write them to the config
  dart run tidy_imports --flat            # satisfy directives_ordering
  dart run tidy_imports --remove-unused --remove-duplicates
  dart run tidy_imports --no-emojis
  dart run tidy_imports --stdin=lib/main.dart < lib/main.dart
  dart run tidy_imports --move lib/auth/user.dart lib/core/user.dart
  dart run tidy_imports --move lib/features/auth lib/features/account
  dart run tidy_imports --moves moves.txt --dry-run --diff
  dart run tidy_imports --extract CartItem lib/features/cart/cart_item.dart
  dart run tidy_imports --context lib/main.dart --budget=60000  # what to read
  dart run tidy_imports --affected --since=origin/main  # tests to run
  dart run tidy_imports --why lib/domain/user.dart lib/data/
  dart run tidy_imports --find UserRepository --from lib/main.dart
  dart run tidy_imports --uses UserRepository  # before you change it
  dart run tidy_imports --add-missing lib/main.dart  # imports it forgot
  dart run tidy_imports --place cart_repository.dart --feature lib/features/cart
  dart run tidy_imports --map --write AGENTS.md  # a map for agents
  dart run tidy_imports --setup-agent --apply    # instructions, hook, MCP
  claude mcp add tidy_imports -- dart run tidy_imports --mcp

More
  Docs:   https://github.com/Franklyn-R-Silva/tidy_imports/tree/main/docs
  Issues: https://github.com/Franklyn-R-Silva/tidy_imports/issues
''';
