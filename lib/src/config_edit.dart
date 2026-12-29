// Project imports:
import 'package:tidy_imports/src/config.dart';

/// [source] with each of [values] set as a tidy_imports option, or null when
/// the file is in a shape this editor will not guess at.
///
/// With [standalone] the options are the document itself — a
/// `tidy_imports.yaml` — unless it wraps them in a `tidy_imports:` key, which
/// is then edited in place like the pubspec block. Otherwise [source] is a
/// `pubspec.yaml` and the options live in its `tidy_imports:` block, which is
/// created at the end of the file when there is none.
///
/// An existing key keeps its line and its trailing comment and only has its
/// value replaced; a new key goes after the last line of the block, at the
/// block's own indentation. Everything else is left byte for byte, CRLF line
/// endings included. That is why this edits lines instead of re-serialising
/// the YAML: a pubspec is written by hand, and its comments and order are the
/// author's.
///
/// Null means: a flow-style or scalar block (`tidy_imports: {flat: true}`), a
/// key whose value is a nested block, or indentation made of tabs. The caller
/// is expected to print the snippet instead of writing anything.
String? setConfigKeys(
  String source,
  Map<String, Object> values, {
  required bool standalone,
}) {
  final (lines, crlf, end) = _lines(source);
  final block = _block(lines, end, standalone: standalone);
  if (block == null) return null;
  if (block.first < 0) {
    // No block yet: open one at the end of the pubspec.
    lines.insertAll(end, [
      if (end > 0) '',
      'tidy_imports:',
      for (final entry in values.entries)
        '  ${entry.key}: ${_yaml(entry.value)}',
    ]);
    return _join(lines, crlf);
  }
  final (:indent, :first, last: blockEnd) = block;
  var last = blockEnd;

  for (final entry in values.entries) {
    final key = RegExp(
      '^${RegExp.escape(indent)}${RegExp.escape(entry.key)}\\s*:(.*)\$',
    );
    var replaced = false;
    for (var i = first; i <= last; i++) {
      final match = key.firstMatch(lines[i]);
      if (match == null) continue;
      final rest = match.group(1)!;
      final comment = _trailingComment.firstMatch(rest)?.group(0) ?? '';
      if (rest.substring(0, rest.length - comment.length).trim().isEmpty) {
        return null; // The value is a nested block below this line.
      }
      lines[i] = '$indent${entry.key}: ${_yaml(entry.value)}$comment';
      replaced = true;
      break;
    }
    if (replaced) continue;

    last++;
    lines.insert(last, '$indent${entry.key}: ${_yaml(entry.value)}');
  }

  return _join(lines, crlf);
}

/// [source] with [rules] added at the end of its `forbidden_imports` list
/// (#310), as block entries at the list's own indentation, or null when the
/// file is in a shape this editor will not guess at: what [setConfigKeys]
/// refuses, a list in flow style (`forbidden_imports: []`), or a key with no
/// entry below it. A config with no list gets one after its last option.
/// Every other line is left byte for byte, as [setConfigKeys] leaves it.
String? addForbiddenImports(
  String source,
  List<ForbiddenImport> rules, {
  required bool standalone,
}) {
  final (lines, crlf, end) = _lines(source);
  List<String> entries(String indent) => [
        for (final rule in rules) ...[
          '$indent- from: ${_quoted(rule.from)}',
          '$indent  to: ${_quoted(rule.to)}',
        ],
      ];

  final block = _block(lines, end, standalone: standalone);
  if (block == null) return null;
  if (block.first < 0) {
    lines.insertAll(end, [
      if (end > 0) '',
      'tidy_imports:',
      '  forbidden_imports:',
      ...entries('    '),
    ]);
    return _join(lines, crlf);
  }
  final (:indent, :first, :last) = block;
  final key = RegExp('^${RegExp.escape(indent)}forbidden_imports\\s*:(.*)\$');
  var at = -1;
  for (var i = first; i <= last && at < 0; i++) {
    if (key.hasMatch(lines[i])) at = i;
  }
  if (at < 0) {
    lines.insertAll(
        last + 1, ['${indent}forbidden_imports:', ...entries('$indent  ')]);
    return _join(lines, crlf);
  }
  final value = key.firstMatch(lines[at])!.group(1)!;
  if (value.replaceFirst(_trailingComment, '').trim().isNotEmpty) return null;

  // The entries run from the key down to the first line, neither blank nor a
  // comment, that is not part of one.
  String? item;
  var tail = at;
  for (var i = at + 1; i < end; i++) {
    final trimmed = lines[i].trimLeft();
    if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
    final lead = lines[i].substring(0, lines[i].length - trimmed.length);
    final dash = trimmed == '-' || trimmed.startsWith('- ');
    item ??= dash && lead.length >= indent.length && !lead.contains('\t')
        ? lead
        : null;
    if (item == null) return null;
    if (lead.length <= item.length && !(lead == item && dash)) break;
    tail = i;
  }
  if (item == null) return null;
  lines.insertAll(tail + 1, entries(item));
  return _join(lines, crlf);
}

/// [source] split into lines, whether they end in CRLF, and where the last
/// line that is not blank ends.
(List<String>, bool, int) _lines(String source) {
  // The first line break decides, as for Dart files and the pubspec sort (#52).
  final firstBreak = source.indexOf('\n');
  final crlf = firstBreak > 0 && source[firstBreak - 1] == '\r';
  final lines = (crlf ? source.replaceAll('\r\n', '\n') : source).split('\n');

  // A trailing newline is an empty last element; new lines go above it.
  var end = lines.length;
  while (end > 0 && lines[end - 1].trim().isEmpty) {
    end--;
  }
  return (lines, crlf, end);
}

/// Where the options sit in [lines], whose text ends before [end]: their
/// indentation and their first and last line, with `first` -1 for a pubspec
/// with no `tidy_imports:` block. Null for a flow-style or scalar block
/// (`tidy_imports: {flat: true}`) or indentation made of tabs.
({String indent, int first, int last})? _block(
  List<String> lines,
  int end, {
  required bool standalone,
}) {
  final header = lines.indexWhere(_blockHeader.hasMatch);
  if (standalone && header < 0) return (indent: '', first: 0, last: end - 1);
  if (header < 0) return (indent: '  ', first: -1, last: -1);

  final inline = _blockHeader.firstMatch(lines[header])!.group(1);
  if (inline != null && inline.trim().isNotEmpty) {
    return null; // `tidy_imports: {...}` or a scalar: not a block of lines.
  }
  final first = header + 1;
  var last = -1;
  String? found;
  for (var i = first; i < lines.length; i++) {
    final line = lines[i];
    if (line.trim().isEmpty) continue;
    if (!line.startsWith(' ') && !line.startsWith('\t')) break;
    last = i;
    if (found == null && !line.trimLeft().startsWith('#')) {
      found = line.substring(0, line.length - line.trimLeft().length);
    }
  }
  if (last < 0) last = header;
  final indent = found ?? '  ';
  if (indent.contains('\t')) return null;
  return (indent: indent, first: first, last: last);
}

/// `tidy_imports:` at column 0; group 1 holds whatever follows the colon
/// before any comment.
final _blockHeader = RegExp(r'^tidy_imports\s*:([^#]*)(?:#.*)?$');

/// A ` # comment` at the end of a value.
final _trailingComment = RegExp(r'\s+#.*$');

String _yaml(Object value) =>
    value is String ? '"${value.replaceAll('"', r'\"')}"' : '$value';

/// [value] in single quotes, where YAML reads a backslash as itself.
String _quoted(String value) => "'${value.replaceAll("'", "''")}'";

String _join(List<String> lines, bool crlf) => lines.join(crlf ? '\r\n' : '\n');
