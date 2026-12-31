// Dart imports:
import 'dart:convert';

/// A name `dart analyze` reports as not in scope in [file], an absolute path
/// as the analyzer gives it, first on [line], from 1.
typedef UndefinedName = ({String file, String name, int line});

/// The diagnostic codes of `dart analyze` that report a name with no prefix
/// that nothing in scope declares (#297): what an import can fix. Both the
/// codes up to analyzer 14.5 and those from 14.6, which replaced
/// `undefined_identifier` and `undefined_function` with the
/// `undefined_unqualified_name_*` pair; 14.5 removed `undefined_annotation`.
///
/// Members (`undefined_getter`, `undefined_method`, …) are not here: their
/// name is an extension's or a type's, which needs types to find.
const undefinedNameCodes = {
  'creation_with_non_type',
  'extends_non_class',
  'implements_non_class',
  'mixin_of_non_class',
  'non_type_as_type_argument',
  'type_test_with_undefined_name',
  'undefined_annotation',
  'undefined_class',
  'undefined_function',
  'undefined_identifier',
  'undefined_unqualified_name_read',
  'undefined_unqualified_name_write',
};

/// The names the document `dart analyze --format=json` printed, [output],
/// reports as undefined, each once per file, in the order of the report.
///
/// Only the diagnostics with a code in [undefinedNameCodes] count, and the
/// name is read from the source at the range of each, [lines] of its file,
/// never from the message, whose wording changes between SDKs. A range that
/// holds anything but one name, such as `p.Name` with an import prefix, is
/// left out: the prefix is imported already. So is one in a file [lines]
/// cannot read, or past its end.
///
/// `No issues found!`, which Dart 3.0 to 3.3 print in place of the document,
/// is no names (#451). Throws a [FormatException] when [output] is neither.
List<UndefinedName> undefinedNames(
  String output,
  List<String>? Function(String file) lines,
) {
  if (output.trimRight().endsWith('\nNo issues found!')) return [];
  // Dart 3.0 to 3.3 print `Analyzing <names>...` on a line before the JSON, and
  // a name can have a `{`: the JSON starts at the first one that opens a line.
  final start = output.startsWith('{') ? 0 : output.indexOf('\n{') + 1;
  final document = jsonDecode(output.substring(start));
  final diagnostics = document is Map ? document['diagnostics'] : null;
  if (diagnostics is! List) {
    throw const FormatException('no "diagnostics" list');
  }
  final found = <UndefinedName>[];
  final seen = <(String, String)>{};
  for (final diagnostic in diagnostics) {
    if (diagnostic is! Map ||
        !undefinedNameCodes.contains(diagnostic['code'])) {
      continue;
    }
    final location = diagnostic['location'];
    if (location is! Map) continue;
    final file = location['file'];
    final range = location['range'];
    final start = range is Map ? range['start'] : null;
    final end = range is Map ? range['end'] : null;
    if (file is! String || start is! Map || end is! Map) continue;
    final (line, column) = (start['line'], start['column']);
    final (from, to) = (start['offset'], end['offset']);
    if (line is! int || column is! int || from is! int || to is! int) continue;
    final source = lines(file);
    if (source == null || line < 1 || line > source.length) continue;
    final text = source[line - 1];
    final at = column - 1;
    if (at < 0 || to < from || at > text.length) continue;
    // `undefined_annotation` covers the `@` and the arguments, which can run
    // onto more lines: `@Name(…)`. The name is what follows the `@`, and
    // `@p.Name`, with an import prefix, is none, as `p.Name` is not.
    // shortcut: `@Name.named()` is left out with it; tell the two apart by
    // the file's import prefixes if a project needs it.
    final span = text.startsWith('@', at)
        ? _annotation.firstMatch(text.substring(at))![1]!
        : (at + to - from > text.length
            ? ''
            : text.substring(at, at + to - from));
    if (!_name.hasMatch(span) || !seen.add((file, span))) continue;
    found.add((file: file, name: span, line: line));
  }
  return found;
}

final _name = RegExp(r'^[A-Za-z_$][\w$]*$');
final _annotation = RegExp(r'^@\s*([\w$.]*)');
