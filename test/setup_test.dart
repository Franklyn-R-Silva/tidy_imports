// Dart imports:
import 'dart:convert';
import 'dart:io';

// Package imports:
import 'package:test/test.dart';

// Project imports:
import 'package:tidy_imports/src/setup.dart';

void main() {
  group('addHook', () {
    test('writes a new settings file with the hook', () {
      final added = addHook(null);

      expect(added.relaid, isFalse);
      expect(added.differs, isNull);
      expect(added.text, endsWith('}\n'));
      expect(jsonDecode(added.text!), {
        'hooks': {
          'PostToolUse': [
            {
              'matcher': 'Edit|Write',
              'hooks': [
                {'type': 'command', 'command': sortHook},
              ],
            },
          ],
        },
      });
    });

    test('adds it beside the other keys and hooks, in their order', () {
      const before = '{\n'
          '  "model": "opus",\n'
          '  "hooks": {\n'
          '    "PreToolUse": []\n'
          '  }\n'
          '}';

      final added = addHook(before);

      expect(added.relaid, isFalse);
      expect(
          added.text,
          startsWith('{\n  "model": "opus",\n  "hooks": {\n'
              '    "PreToolUse": [],\n    "PostToolUse": [\n'));
      // No line break at the end, as the file had none.
      expect(added.text, endsWith('}'));
    });

    test('is up to date when the hook is there', () {
      expect(addHook(addHook(null).text),
          (text: null, relaid: false, differs: null));
    });

    test('leaves another hook that runs tidy_imports, and says so', () {
      // The hook docs/agents.md gave up to 3.0, before #299.
      const old =
          r'''f=$(jq -r '.tool_input.file_path'); case "$f" in *.dart) dart run tidy_imports "$f" ;; esac''';
      final edited = addHook(jsonEncode({
        'hooks': {
          'PostToolUse': [
            {
              'matcher': 'Edit|Write',
              'hooks': [
                {'type': 'command', 'command': old},
              ],
            },
          ],
        },
      }));

      expect(edited.text, isNull);
      expect(
          edited.differs,
          startsWith(
              'has a PostToolUse hook that runs tidy_imports, but not '));
    });

    test('refuses what is not a settings file', () {
      for (final (text, message) in [
        ('{"hooks": ', 'is not valid JSON'),
        ('[]', 'does not hold a JSON object'),
        ('{"hooks": []}', '"hooks" that is not an object'),
        ('{"hooks": {"PostToolUse": {}}}', 'not a list'),
      ]) {
        expect(
            () => addHook(text),
            throwsA(isA<FormatException>()
                .having((e) => e.message, 'message', contains(message))),
            reason: text);
      }
    });
  });

  group('addMcpServer', () {
    test('adds the server beside the others, in the file\'s indent', () {
      const before = '{\r\n'
          '\t"mcpServers": {\r\n'
          '\t\t"other": {\r\n'
          '\t\t\t"command": "other"\r\n'
          '\t\t}\r\n'
          '\t}\r\n'
          '}\r\n';

      final added = addMcpServer(before);

      expect(added.relaid, isFalse);
      expect(
          added.text,
          '{\r\n'
          '\t"mcpServers": {\r\n'
          '\t\t"other": {\r\n'
          '\t\t\t"command": "other"\r\n'
          '\t\t},\r\n'
          '\t\t"tidy_imports": {\r\n'
          '\t\t\t"command": "dart",\r\n'
          '\t\t\t"args": [\r\n'
          '\t\t\t\t"run",\r\n'
          '\t\t\t\t"tidy_imports",\r\n'
          '\t\t\t\t"--mcp"\r\n'
          '\t\t\t]\r\n'
          '\t\t}\r\n'
          '\t}\r\n'
          '}\r\n');
    });

    test('says when the rest of the file is laid out again', () {
      final added = addMcpServer('{"mcpServers": {}}\n');

      expect(added.relaid, isTrue);
      expect((jsonDecode(added.text!) as Map)['mcpServers'],
          contains('tidy_imports'));
    });

    test('is up to date when a server runs dart run tidy_imports --mcp', () {
      const upToDate = (text: null, relaid: false, differs: null);
      expect(addMcpServer(addMcpServer(null).text), upToDate);
      // Under another name, with the keys `claude mcp add` writes.
      expect(
          addMcpServer('{"mcpServers": {"imports": {"type": "stdio", '
              '"command": "dart", "args": ["run", "tidy_imports", "--mcp"], '
              '"env": {}}}}'),
          upToDate);
    });

    test('leaves another server that runs tidy_imports, and says so', () {
      final edited = addMcpServer('{"mcpServers": {"tidy_imports": '
          '{"command": "dart", "args": ["pub", "global", "run", '
          '"tidy_imports", "--mcp"]}}}');

      expect(edited.text, isNull);
      expect(edited.differs, startsWith('has an MCP server that runs '));
    });

    test('refuses an mcpServers that is not an object', () {
      expect(() => addMcpServer('{"mcpServers": []}'),
          throwsA(isA<FormatException>()));
    });
  });

  group('putInstructions', () {
    final block = '$agentStart\n$agentInstructions$agentEnd';

    test('writes the block, then replaces only the block', () {
      expect(putInstructions(null).text, '$block\n');
      expect(putInstructions('# Notes\n').text, '# Notes\n\n$block\n');
      expect(putInstructions('top\n$agentStart\nold\n$agentEnd\nend\n').text,
          'top\n$block\nend\n');
      expect(putInstructions('$block\n'),
          (text: null, relaid: false, differs: null));
    });

    test('leaves a block pasted by hand, and says so', () {
      final pasted = '# Notes\n\n$agentInstructions';

      for (final before in [pasted, '$pasted\n$block\n']) {
        final edited = putInstructions(before);
        expect(edited.text, isNull, reason: before);
        expect(edited.differs,
            startsWith('has a "## Dart imports (tidy_imports)" section '));
      }
    });
  });

  test('the skill gives the commands of the agent block (#437)', () {
    const path = 'skills/tidy-imports-dart-files/SKILL.md';
    // Past the frontmatter.
    final body = File(path).readAsStringSync().split('\n---\n\n').last;

    expect(body, agentInstructions,
        reason: '$path and agentInstructions differ: change both');
  });

  group('putBlock', () {
    const block = '<!-- a -->\nnew\n<!-- /a -->';

    test('replaces only what is between the markers', () {
      expect(
          putBlock('top\n<!-- a -->\nold\n<!-- /a -->\nend\n', block,
              '<!-- a -->', '<!-- /a -->'),
          'top\n$block\nend\n');
    });

    test('adds the block at the end, or makes the file', () {
      expect(putBlock('top', block, '<!-- a -->', '<!-- /a -->'),
          'top\n\n$block\n');
      expect(putBlock('', block, '<!-- a -->', '<!-- /a -->'), '$block\n');
    });

    test('refuses one marker without the other', () {
      expect(
          () => putBlock('<!-- /a -->\n', block, '<!-- a -->', '<!-- /a -->'),
          throwsA(isA<FormatException>()));
    });
  });
}
