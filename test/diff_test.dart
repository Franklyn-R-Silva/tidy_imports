// Dart imports:
import 'dart:math';

// Package imports:
import 'package:test/test.dart';

// Project imports:
import 'package:tidy_imports/src/diff.dart';

/// [before] with [diff] applied, read the way `patch` reads it: each hunk's
/// header says where it starts, and every line it keeps or removes has to be
/// there.
String apply(String before, String diff) {
  final source =
      RegExp(r'[^\n]*\n|[^\n]+$').allMatches(before).map((m) => m[0]!).toList();
  final out = <String>[];
  var at = 0;
  final lines = diff.split('\n')..removeLast();
  expect(lines.take(2), ['--- a/f', '+++ b/f']);
  for (var i = 2; i < lines.length; i++) {
    final line = lines[i];
    final header =
        RegExp(r'^@@ -(\d+)(?:,(\d+))? \+\d+(?:,\d+)? @@$').firstMatch(line);
    if (header != null) {
      final start = int.parse(header[1]!);
      final count = int.parse(header[2] ?? '1');
      final skipTo = count == 0 ? start : start - 1;
      out.addAll(source.sublist(at, skipTo));
      at = skipTo;
      continue;
    }
    if (line == r'\ No newline at end of file') continue;
    final noNewline =
        i + 1 < lines.length && lines[i + 1] == r'\ No newline at end of file';
    final text = '${line.substring(1)}${noNewline ? '' : '\n'}';
    if (line[0] != '+') expect(source[at++], text, reason: line);
    if (line[0] != '-') out.add(text);
  }
  return [...out, ...source.sublist(at)].join();
}

void main() {
  test('equal texts have no diff', () {
    expect(unifiedDiff('a\nb\n', 'a\nb\n', 'f'), '');
  });

  test('a moved import is one hunk with three lines of context', () {
    const before = '// Dart imports:\n'
        "import 'dart:io';\n"
        "import 'dart:async';\n"
        '\n'
        'void main() {}\n';
    const after = '// Dart imports:\n'
        "import 'dart:async';\n"
        "import 'dart:io';\n"
        '\n'
        'void main() {}\n';

    expect(
      unifiedDiff(before, after, 'lib/main.dart'),
      '--- a/lib/main.dart\n'
      '+++ b/lib/main.dart\n'
      '@@ -1,5 +1,5 @@\n'
      ' // Dart imports:\n'
      "-import 'dart:io';\n"
      " import 'dart:async';\n"
      "+import 'dart:io';\n"
      ' \n'
      ' void main() {}\n',
    );
  });

  test('changes far apart are separate hunks, close ones share one', () {
    final lines = [for (var i = 1; i <= 20; i++) 'l$i\n'];
    String edit(List<int> at) => [
          for (final (i, l) in lines.indexed) at.contains(i + 1) ? 'X\n' : l
        ].join();

    final far = unifiedDiff(lines.join(), edit([2, 15]), 'f');
    expect(RegExp('^@@', multiLine: true).allMatches(far), hasLength(2));
    expect(far, contains('@@ -1,5 +1,5 @@\n l1\n-l2\n+X\n l3\n'));
    expect(far, contains('@@ -12,7 +12,7 @@\n'));

    // Six unchanged lines between: the contexts touch, so one hunk.
    final close = unifiedDiff(lines.join(), edit([2, 9]), 'f');
    expect(close, contains('@@ -1,12 +1,12 @@\n'));
    expect(RegExp('^@@', multiLine: true).allMatches(close), hasLength(1));
  });

  test('a last line without a newline is marked, as git marks it', () {
    final diff = unifiedDiff('b\na\nend', 'a\nb\nend\n', 'f');

    expect(
      diff,
      '--- a/f\n'
      '+++ b/f\n'
      '@@ -1,3 +1,3 @@\n'
      '-b\n'
      ' a\n'
      '-end\n'
      r'\ No newline at end of file'
      '\n'
      '+b\n'
      '+end\n',
    );
  });

  test('CRLF lines keep their \\r, and one that loses it is a change', () {
    final diff = unifiedDiff('b\r\na\r\nc\r\n', 'a\r\nb\r\nc\n', 'f');

    expect(diff, contains('-b\r\n a\r\n'));
    expect(diff, contains('-c\r\n'));
    expect(diff, contains('+c\n'));
  });

  test('an empty side is counted from line 0', () {
    expect(
        unifiedDiff('', 'a\n', 'f'), '--- a/f\n+++ b/f\n@@ -0,0 +1 @@\n+a\n');
    expect(
        unifiedDiff('a\n', '', 'f'), '--- a/f\n+++ b/f\n@@ -1 +0,0 @@\n-a\n');
  });

  test('any pair of texts: the diff applies, and changes no more than needed',
      () {
    final random = Random(77);
    for (var round = 0; round < 500; round++) {
      String text() => [
            for (var i = random.nextInt(12); i > 0; i--)
              '${'abc'[random.nextInt(3)]}${random.nextBool() ? '\n' : '\r\n'}',
            if (random.nextBool()) 'z',
          ].join();
      final before = text(), after = text();
      final diff = unifiedDiff(before, after, 'f');
      if (before == after) {
        expect(diff, '');
        continue;
      }

      expect(apply(before, diff), after, reason: '$before → $after\n$diff');

      // The fewest changed lines is what both have in common, subtracted.
      final a = RegExp(r'[^\n]*\n|[^\n]+$')
          .allMatches(before)
          .map((m) => m[0]!)
          .toList();
      final b = RegExp(r'[^\n]*\n|[^\n]+$')
          .allMatches(after)
          .map((m) => m[0]!)
          .toList();
      final lcs =
          List.generate(a.length + 1, (_) => List.filled(b.length + 1, 0));
      for (var i = a.length - 1; i >= 0; i--) {
        for (var j = b.length - 1; j >= 0; j--) {
          lcs[i][j] = a[i] == b[j]
              ? lcs[i + 1][j + 1] + 1
              : max(lcs[i + 1][j], lcs[i][j + 1]);
        }
      }
      final changed = diff
          .split('\n')
          .skip(2)
          .where((l) => l.startsWith('-') || l.startsWith('+'))
          .length;
      expect(changed, a.length + b.length - 2 * lcs[0][0],
          reason: '$before → $after\n$diff');
    }
  });

  test('a name with a space ends in a tab, as git writes it (#101)', () {
    expect(
      unifiedDiff('a\n', 'b\n', 'lib/my file.dart'),
      startsWith('--- a/lib/my file.dart\t\n+++ b/lib/my file.dart\t\n@@'),
    );
    expect(unifiedDiff('a\n', 'b\n', 'f'), startsWith('--- a/f\n+++ b/f\n'));
  });

  test('a renamed file opens with git\'s rename lines (#106)', () {
    expect(
      unifiedDiff('a\n', 'b\n', 'lib/a.dart', renamedTo: 'lib/b.dart'),
      startsWith('diff --git a/lib/a.dart b/lib/b.dart\n'
          'rename from lib/a.dart\n'
          'rename to lib/b.dart\n'
          '--- a/lib/a.dart\n'
          '+++ b/lib/b.dart\n'
          '@@'),
    );
    // A rename alone is still a change.
    expect(
      unifiedDiff('a\n', 'a\n', 'lib/a.dart', renamedTo: 'lib/b.dart'),
      'diff --git a/lib/a.dart b/lib/b.dart\n'
      'rename from lib/a.dart\n'
      'rename to lib/b.dart\n',
    );
    expect(unifiedDiff('a\n', 'a\n', 'f', renamedTo: 'f'), isEmpty);
  });

  test('past 2,000 edits every line goes out and back in, and still applies',
      () {
    // Every line ending changes, as when the first line decides on CRLF.
    final before = [for (var i = 0; i < 3000; i++) 'line $i\n'].join();
    final after = before.replaceAll('\n', '\r\n');
    final diff = unifiedDiff(before, after, 'f');

    expect(apply(before, diff), after);
    expect(diff.split('\n')[2], '@@ -1,3000 +1,3000 @@');
  });
}
