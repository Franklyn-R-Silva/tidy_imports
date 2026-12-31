// Dart imports:
import 'dart:convert';
import 'dart:math';

/// The lines around the block `--setup-agent` owns in the instructions file
/// (#300).
const agentStart = '<!-- tidy_imports:agent -->';
const agentEnd = '<!-- /tidy_imports:agent -->';

/// The instructions for an agent, as docs/agents.md gives them to paste and
/// skills/tidy-imports-dart-files/SKILL.md ships them (#437). Tests keep the
/// three the same.
const agentInstructions = '''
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
''';

/// What `--mcp` sends in its `initialize` answer (#399): [agentInstructions]
/// for the tools, so an agent with the server and no `AGENTS.md` block knows
/// when to call them. A client may put it in every session's context, so it
/// stays short. A test keeps the names in backticks the tools the server
/// lists and their arguments.
const mcpInstructions = '''
tidy_imports knows this Dart project's import graph. For Dart files, use its tools instead of grep, find or mv:
- In a git worktree, or when the server's folder has no pubspec.yaml, give every call `root`: the project's folder (a pub workspace's root, not a member). Each answer names its folder.
- What a file imports and what imports it: `file_deps`.
- How a file reaches another file or folder: `why`.
- What to read before an edit: `context`, with `budget` in bytes.
- Where a top-level name is declared, in the project, dart: or a dependency, and the import that reaches it: `find_name`, with `from` set to the file you are editing. Do not guess a package: URI.
- Before you rename or change a top-level name, the files that use it and their tests: `uses`.
- The import line for a project file: `where`, with `from`.
- To move or rename a Dart file or folder: `move_files`, never mv or git mv. It is a dry run unless `dry_run` is false.
- To split a file, one top-level declaration to a new one: `extract_declaration`. A dry run too.
- The tests a change reaches: `affected_tests` with `since` set to HEAD, or to the branch base once you have committed.
- A name the analyzer says is undefined: `add_missing_imports`.
- Before creating a Dart file: `place_file`. Before deleting one: `import_report` with `patterns` set to it; delete it only if listed under the files no entry point reaches.
- In a project you do not know yet: `project_map` first.
- After editing Dart files: `sort_imports` with `files` set to them. Before you finish, `check_imports` must pass, and `import_report` with the same `since` lists the import cycles, forbidden imports and dead files your change added: fix them.
''';

/// The Claude Code hook of docs/agents.md (#299): it sorts a Dart file the
/// agent wrote from the nearest folder above it whose `pubspec.yaml` lists
/// tidy_imports, and passes when there is none.
const sortHook =
    r'''f=$(jq -r '.tool_input.file_path'); case "$f" in *.dart) d=$f; until [ "$d" = "$(dirname "$d")" ]; do d=$(dirname "$d"); grep -Eqs '^[[:space:]]+tidy_imports:' "$d/pubspec.yaml" && cd "$d" && exec dart run tidy_imports "$f"; done ;; esac; exit 0''';

/// [before], the text of a file, with [block] — its own first and last lines
/// are [start] and [end] — in place of what was between those two lines, or
/// added at its end, as `--map --write` keeps its map. In the file's own line
/// ending, so a CRLF checkout is not stale. Throws a [FormatException] when
/// the file has one of the two lines without the other.
String putBlock(String before, String block, String start, String end) {
  // A marker is a line of its own: one quoted in the file's prose is text,
  // and replacing from there cut into it.
  RegExp line(String marker) =>
      RegExp('^${RegExp.escape(marker)}(?=\\r?\$)', multiLine: true);
  final from = before.indexOf(line(start));
  final to = before.indexOf(line(end), max(from, 0));
  if (from < 0 && line(end).hasMatch(before) || from >= 0 && to < 0) {
    throw FormatException(
        'has one of the $start and $end lines without the other');
  }
  final firstBreak = before.indexOf('\n');
  final nl = firstBreak > 0 && before[firstBreak - 1] == '\r' ? '\r\n' : '\n';
  final text = block.replaceAll('\n', nl);
  return from >= 0
      ? before.replaceRange(from, to + end.length, text)
      : before.isEmpty
          ? '$text$nl'
          : '$before${before.endsWith('\n') ? '' : nl}$nl$text$nl';
}

/// What `--setup-agent` makes of a file: the [text] to write, or null when it
/// leaves the file as it is; whether that text lays out the rest of the file
/// again too ([relaid]: a one-line JSON file, a `1e3`); and, for a file left
/// as it is that is not up to date, what in it [differs].
typedef Edit = ({String? text, bool relaid, String? differs});

/// [before], the text of the instructions file or null when there is none,
/// with [agentInstructions] between the [agentStart] and [agentEnd] lines.
/// A block pasted by hand, with no marker lines, is left as it is: a second
/// one beside it would have the agent read both. Throws a [FormatException]
/// when the file has one of the marker lines without the other.
Edit putInstructions(String? before) {
  final after = putBlock(before ?? '',
      '$agentStart\n$agentInstructions$agentEnd', agentStart, agentEnd);
  final heading =
      RegExp(r'^## Dart imports \(tidy_imports\)\r?$', multiLine: true);
  if (heading.allMatches(after).length > 1) {
    return (
      text: null,
      relaid: false,
      differs: 'has a "## Dart imports (tidy_imports)" section outside the '
          '$agentStart and $agentEnd lines, pasted by hand, so it was left as '
          'it is. Delete that section, or put the two lines around it, and '
          'run again',
    );
  }
  return (text: after == before ? null : after, relaid: false, differs: null);
}

/// [before], the text of a Claude Code `.claude/settings.json` or null when
/// there is none, with [sortHook] added to its `PostToolUse` hooks, unless it
/// is there already. Another hook that runs tidy_imports, such as the one
/// docs/agents.md gave before #299, is left as it is, and [Edit.differs] says
/// so.
Edit addHook(String? before) => _editJson(before, 'a PostToolUse hook', (root) {
      final hooks = root['hooks'] ??= <String, Object?>{};
      if (hooks is! Map<String, Object?>) {
        throw const FormatException('has a "hooks" that is not an object');
      }
      final post = hooks['PostToolUse'] ??= <Object?>[];
      if (post is! List) {
        throw const FormatException(
            'has a "hooks.PostToolUse" that is not a list');
      }
      // A JSON string equal to the hook, quotes included.
      if (jsonEncode(post).contains(jsonEncode(sortHook))) return false;
      if (jsonEncode(post).contains('tidy_imports')) return null;
      post.add({
        'matcher': 'Edit|Write',
        'hooks': [
          {'type': 'command', 'command': sortHook},
        ],
      });
      return true;
    });

/// [before], the text of a `.mcp.json` or null when there is none, with an
/// MCP server for tidy_imports in its `mcpServers`, unless one runs
/// `dart run tidy_imports --mcp` already, whatever its name and other keys.
/// Another server that runs tidy_imports is left as it is, and
/// [Edit.differs] says so.
Edit addMcpServer(String? before) => _editJson(before, 'an MCP server', (root) {
      final servers = root['mcpServers'] ??= <String, Object?>{};
      if (servers is! Map<String, Object?>) {
        throw const FormatException('has a "mcpServers" that is not an object');
      }
      bool current(Object? server) =>
          server is Map &&
          server['command'] == 'dart' &&
          jsonEncode(server['args']) == '["run","tidy_imports","--mcp"]';
      if (servers.values.any(current)) return false;
      if (jsonEncode(servers).contains('tidy_imports')) return null;
      servers['tidy_imports'] = {
        'command': 'dart',
        'args': ['run', 'tidy_imports', '--mcp'],
      };
      return true;
    });

/// [before], a JSON object or null for a new file, as [add] changes it. [add]
/// returns true when it added the entry, false when the entry is there
/// already, and null when [what] that runs tidy_imports is there, but another
/// one. Written back in the file's indent, line ending and final line break.
Edit _editJson(
  String? before,
  String what,
  bool? Function(Map<String, Object?> root) add,
) {
  final Object? root;
  try {
    root = before == null ? <String, Object?>{} : jsonDecode(before);
  } on FormatException catch (e) {
    throw FormatException('is not valid JSON (${e.message})');
  }
  if (root is! Map<String, Object?>) {
    throw const FormatException('does not hold a JSON object');
  }
  final indent =
      RegExp(r'^[ \t]+', multiLine: true).firstMatch(before ?? '')?[0] ?? '  ';
  final nl = before != null && before.contains('\r\n') ? '\r\n' : '\n';
  final last = before == null || before.endsWith('\n') ? nl : '';
  String encode() =>
      '${JsonEncoder.withIndent(indent).convert(root).replaceAll('\n', nl)}$last';

  final kept = before == null || encode() == before;
  return switch (add(root)) {
    true => (text: encode(), relaid: !kept, differs: null),
    false => (text: null, relaid: false, differs: null),
    null => (
        text: null,
        relaid: false,
        differs: 'has $what that runs tidy_imports, but not the one '
            '--setup-agent writes, so it was left as it is. Delete it and run '
            'again to add the current one',
      ),
  };
}
