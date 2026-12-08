// Dart imports:
import 'dart:convert';
import 'dart:math';

/// The lines around the block `--setup-agent` owns in the instructions file
/// (#300).
const agentStart = '<!-- tidy_imports:agent -->';
const agentEnd = '<!-- /tidy_imports:agent -->';

/// The instructions for an agent, as docs/agents.md gives them to paste. A
/// test keeps the two the same.
const agentInstructions = '''
## Dart imports (tidy_imports)

- After editing Dart files, run `dart run tidy_imports <the files you changed>`.
- To move or rename a Dart file or a folder, run
  `dart run tidy_imports --move <from> <to>`. For several at once, write one
  `<from> <to>` pair a line in a file and run `--moves <file>`.
  Never use `mv` or `git mv`: they leave every import of the file broken.
  Add `--dry-run --diff` to see what it would change first.
- To see what a Dart file imports and what imports it, run
  `dart run tidy_imports --deps <file>`. Do not grep for it.
- To run the tests your change reaches, run
  `dart run tidy_imports --affected --since=HEAD --format=paths | xargs -r dart test`
  (`flutter test` in a Flutter app). `--since=HEAD` reads your uncommitted
  changes from git, moved and deleted files included; a list of paths cannot
  name a file that is gone, and then no test runs. Once you have committed,
  use the branch base instead, such as `--since=origin/main`.
- To write an import of a project file, run
  `dart run tidy_imports --where <file> --from <the file you are editing>` and
  use the line it prints.
- Before deleting a Dart file, run `dart run tidy_imports --report`. Delete it
  only if it is listed under the files no entry point reaches.
- `dart run tidy_imports --exit-if-changed` must pass before you finish.
- Add `--format=json` to any of these for one JSON document instead of text.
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

/// [before], the text of a Claude Code `.claude/settings.json` or null when
/// there is none, with [sortHook] added to its `PostToolUse` hooks. Null when
/// one of them runs tidy_imports already: that one is left as it is.
({String text, bool relaid})? addHook(String? before) =>
    _editJson(before, (root) {
      final hooks = root['hooks'] ??= <String, Object?>{};
      if (hooks is! Map<String, Object?>) {
        throw const FormatException('has a "hooks" that is not an object');
      }
      final post = hooks['PostToolUse'] ??= <Object?>[];
      if (post is! List) {
        throw const FormatException(
            'has a "hooks.PostToolUse" that is not a list');
      }
      if (jsonEncode(post).contains('tidy_imports')) return false;
      post.add({
        'matcher': 'Edit|Write',
        'hooks': [
          {'type': 'command', 'command': sortHook},
        ],
      });
      return true;
    });

/// [before], the text of a `.mcp.json` or null when there is none, with an
/// MCP server for tidy_imports in its `mcpServers`. Null when a server there
/// runs tidy_imports already: that one is left as it is.
({String text, bool relaid})? addMcpServer(String? before) =>
    _editJson(before, (root) {
      final servers = root['mcpServers'] ??= <String, Object?>{};
      if (servers is! Map<String, Object?>) {
        throw const FormatException('has a "mcpServers" that is not an object');
      }
      if (jsonEncode(servers).contains('tidy_imports')) return false;
      servers['tidy_imports'] = {
        'command': 'dart',
        'args': ['run', 'tidy_imports', '--mcp'],
      };
      return true;
    });

/// [before], a JSON object or null for a new file, as [add] changes it, or
/// null when [add] has nothing to add. Written back in the file's indent,
/// line ending and final line break; `relaid` says that the rest of the file
/// changes too, being laid out another way (a one-line file, a `1e3`).
({String text, bool relaid})? _editJson(
  String? before,
  bool Function(Map<String, Object?> root) add,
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
  if (!add(root)) return null;
  return (text: encode(), relaid: !kept);
}
