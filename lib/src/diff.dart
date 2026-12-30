// Dart imports:
import 'dart:math';

/// A unified diff from [before] to [after], shaped like `git diff`: a
/// `--- a/[path]` and `+++ b/[path]` header, then `@@` hunks with three lines
/// of context. Empty when the two are equal.
///
/// Lines are compared with their line break, so a line that only gains or
/// loses a `\r` shows up as changed, and a last line without one is marked
/// `\ No newline at end of file`: what the diff shows is what a write would
/// change, byte for byte.
///
/// With [renamedTo] the file also moves there (`--move`): git's `rename from`
/// and `rename to` lines come first, so `git apply` moves it too, and they
/// are the whole diff when the text does not change. With [isNew] there is no
/// file at [path] yet, and `git apply` creates it.
String unifiedDiff(
  String before,
  String after,
  String path, {
  String? renamedTo,
  bool isNew = false,
}) {
  final to = renamedTo ?? path;
  final out = StringBuffer(isNew
      ? 'diff --git a/$path b/$path\nnew file mode 100644\n'
      : to == path
          ? ''
          : 'diff --git a/$path b/$to\nrename from $path\nrename to $to\n');
  if (before == after) return '$out';
  final ops = _edits(_lines(before), _lines(after));
  const context = 3;
  // git ends a name that has a space with a tab; without it `patch` reads the
  // name only up to the space and skips the file (#101).
  String end(String name) => name.contains(' ') ? '\t' : '';
  out.write(isNew ? '--- /dev/null\n' : '--- a/$path${end(path)}\n');
  out.write('+++ b/$to${end(to)}\n');
  int count(int from, int to, String skip) =>
      ops.sublist(from, to).where((op) => op.$1 != skip).length;
  String range(int start, int length) => length == 1
      ? '${start + 1}'
      : '${length == 0 ? start : start + 1},$length';

  var first = ops.indexWhere((op) => op.$1 != ' ');
  while (first != -1) {
    // Changes closer than twice the context share a hunk, as in `diff -u`.
    var last = first;
    for (var i = first + 1;
        i < ops.length && i - last <= 2 * context + 1;
        i++) {
      if (ops[i].$1 != ' ') last = i;
    }
    final start = max(0, first - context);
    final stop = min(ops.length, last + context + 1);
    out.writeln('@@ -${range(count(0, start, '+'), count(start, stop, '+'))} '
        '+${range(count(0, start, '-'), count(start, stop, '-'))} @@');
    for (final (tag, line) in ops.sublist(start, stop)) {
      out.write('$tag$line');
      if (!line.endsWith('\n')) out.write('\n\\ No newline at end of file\n');
    }
    first = ops.indexWhere((op) => op.$1 != ' ', stop);
  }
  return '$out';
}

/// [text] cut after each `\n`, which each line keeps.
List<String> _lines(String text) => [
      for (final match in RegExp(r'[^\n]*\n|[^\n]+$').allMatches(text))
        match[0]!,
    ];

/// The shortest edit script from [a] to [b] — `' '` kept, `'-'` removed, `'+'`
/// added — by Myers' algorithm, deletions first. Time and memory grow with the
/// number of changed lines, not with the size of the file: a file without a
/// final newline changes on its last line too, and a table over every pair of
/// lines between there and the imports could take hundreds of megabytes.
///
/// The trace still grows with the square of the edits, and a file whose line
/// endings all change (CRLF on the first line, LF below) edits every line:
/// past [_maxEdits] the answer is every line out, then every line in.
List<(String, String)> _edits(List<String> a, List<String> b) {
  // trace[d][(k + d) ~/ 2]: how far along `a` diagonal k reaches with d edits.
  final trace = <List<int>>[];
  int reach(int d, int k) => trace[d][(k + d) ~/ 2];
  bool down(int d, int k) =>
      k == -d || (k != d && reach(d - 1, k - 1) < reach(d - 1, k + 1));

  search:
  for (var d = 0;; d++) {
    if (d > _maxEdits) {
      return [
        for (final line in a) ('-', line),
        for (final line in b) ('+', line)
      ];
    }
    final row = List.filled(d + 1, 0);
    trace.add(row);
    for (var k = -d; k <= d; k += 2) {
      var x = d == 0
          ? 0
          : down(d, k)
              ? reach(d - 1, k + 1)
              : reach(d - 1, k - 1) + 1;
      var y = x - k;
      while (x < a.length && y < b.length && a[x] == b[y]) {
        x++;
        y++;
      }
      row[(k + d) ~/ 2] = x;
      if (x >= a.length && y >= b.length) break search;
    }
  }

  final ops = <(String, String)>[];
  var x = a.length, y = b.length;
  for (var d = trace.length - 1; d > 0; d--) {
    final k = x - y;
    final previous = down(d, k) ? k + 1 : k - 1;
    final px = reach(d - 1, previous), py = px - previous;
    while (x > px && y > py) {
      ops.add((' ', a[--x]));
      y--;
    }
    ops.add(x == px ? ('+', b[--y]) : ('-', a[--x]));
  }
  while (x > 0) {
    ops.add((' ', a[--x]));
  }
  return ops.reversed.toList();
}

/// About 2,000,000 trace entries at most, a few megabytes.
const _maxEdits = 2000;
