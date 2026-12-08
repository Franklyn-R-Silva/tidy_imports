// Dart imports:
import 'dart:convert';

// Package imports:
import 'package:test/test.dart';

// Project imports:
import 'package:tidy_imports/src/setup.dart';

void main() {
  group('addHook', () {
    test('writes a new settings file with the hook', () {
      final added = addHook(null)!;

      expect(added.relaid, isFalse);
      expect(added.text, endsWith('}\n'));
      expect(jsonDecode(added.text), {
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

      final added = addHook(before)!;

      expect(added.relaid, isFalse);
      expect(
          added.text,
          startsWith('{\n  "model": "opus",\n  "hooks": {\n'
              '    "PreToolUse": [],\n    "PostToolUse": [\n'));
      // No line break at the end, as the file had none.
      expect(added.text, endsWith('}'));
    });

    test('leaves a hook that runs tidy_imports as it is', () {
      final once = addHook(null)!.text;

      expect(addHook(once), isNull);
      expect(
          addHook('{"hooks": {"PostToolUse": [{"hooks": [{"type": '
              '"command", "command": "dart run tidy_imports"}]}]}}'),
          isNull);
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

      final added = addMcpServer(before)!;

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
      final added = addMcpServer('{"mcpServers": {}}\n')!;

      expect(added.relaid, isTrue);
      expect((jsonDecode(added.text) as Map)['mcpServers'],
          contains('tidy_imports'));
    });

    test('leaves a server that runs tidy_imports as it is', () {
      expect(addMcpServer(addMcpServer(null)!.text), isNull);
      expect(
          addMcpServer('{"mcpServers": {"imports": {"command": "dart", '
              '"args": ["run", "tidy_imports", "--mcp"]}}}'),
          isNull);
    });

    test('refuses an mcpServers that is not an object', () {
      expect(() => addMcpServer('{"mcpServers": []}'),
          throwsA(isA<FormatException>()));
    });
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
