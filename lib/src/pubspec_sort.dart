/// Alphabetically sorts the dependency sections of a `pubspec.yaml`.
///
/// Sorts `dependencies`, `dev_dependencies`, and `dependency_overrides` by key
/// (case-insensitive). This is a line-based sort: each dependency keeps its
/// nested value lines (e.g. a `git:`/`version:` block) and any comment lines
/// directly above it, so comments and formatting are preserved. See issue
/// import_sorter#89.
///
/// Returns the rewritten YAML. If nothing needs reordering, the content is
/// returned unchanged — byte for byte, so a file without a final newline is
/// not reported as unsorted for the lack of one. A CRLF file — one whose first
/// line ends in CRLF — stays CRLF on every line, including the one that used to
/// be last.
///
/// A section where an alias would land above its anchor keeps its order: the
/// sorted file would not load (#151). [onUnsortable] gets its name.
String sortPubspec(
  String pubspecContent, {
  void Function(String section)? onUnsortable,
}) {
  // The first line break decides, as for Dart files (#52).
  final firstBreak = pubspecContent.indexOf('\n');
  final crlf = firstBreak > 0 && pubspecContent[firstBreak - 1] == '\r';
  final lf = crlf ? pubspecContent.replaceAll('\r\n', '\n') : pubspecContent;
  final sorted = _sortLines(lf, onUnsortable);
  if (sorted == lf) return pubspecContent;
  return crlf ? sorted.replaceAll('\n', '\r\n') : sorted;
}

String _sortLines(
  String pubspecContent,
  void Function(String section)? onUnsortable,
) {
  final lines = pubspecContent.split('\n');
  final output = <String>[];

  var i = 0;
  while (i < lines.length) {
    final line = lines[i];
    // Keep every line outside a section, and the `dependencies:` header itself.
    output.add(line);
    i++;
    final section = _sectionHeader(line);
    if (section == null) continue;

    // The entries' indent is whatever the section uses: pub accepts four
    // spaces as well as two, and a fixed two skipped such a pubspec without a
    // word (#50).
    final indent = _entryIndent(lines, i);
    if (indent == null) continue;

    // Gather entry blocks until the section ends (a line indented less than
    // the entries) or the file ends.
    final blocks = <_Entry>[];
    final pendingComments = <String>[];

    while (i < lines.length) {
      final current = lines[i];

      // A blank line or a comment, at any column, travels with the next entry
      // — unless no entry follows, which ends the section. A comment at column
      // 0 used to end it, and the entries below were never sorted (#51).
      if (_isBlankOrComment(current)) {
        if (_endsSection(lines, i, indent)) break;
        pendingComments.add(current);
        i++;
        continue;
      }

      if (_indentOf(current) < indent) break;

      final key = _entryKey(current, indent);
      if (key != null) {
        // Start of a new entry: collect its continuation lines.
        final blockLines = <String>[...pendingComments, current];
        pendingComments.clear();
        i++;
        // Continuation lines are nested values, indented deeper than the key.
        // A comment aligned with entries is treated as a leading comment of
        // the *next* entry instead — unless more of this entry's values
        // follow it. The same goes for a blank line: stopping at one used to
        // hand the `ref:` below it to the next entry, which carried it off and
        // left a pubspec that no longer parsed.
        while (i < lines.length) {
          if (_isNested(lines[i], indent)) {
            blockLines.add(lines[i]);
            i++;
            continue;
          }
          final resume = _nestedResumesAt(lines, i, indent);
          if (resume == null) break;
          blockLines.addAll(lines.sublist(i, resume));
          i = resume;
        }
        blocks.add(_Entry(key, blockLines));
      } else {
        // Indented but not a recognizable entry key — leave as-is.
        pendingComments.add(current);
        i++;
      }
    }

    final sorted = [...blocks]..sort(
        (a, b) => a.key.toLowerCase().compareTo(b.key.toLowerCase()),
      );
    final resolves = _aliasesResolve(sorted);
    // The original loads, so only a new order can break it.
    if (!resolves) onUnsortable?.call(section);
    for (final block in resolves ? sorted : blocks) {
      output.addAll(block.lines);
    }
    // Re-emit any trailing comments/blank lines that were not attached.
    output.addAll(pendingComments);
  }

  return output.join('\n');
}

/// Whether every alias in [blocks] comes after its anchor, when the anchor is
/// one of theirs. An anchor elsewhere in the file is not this section's to
/// break.
///
/// Walked line by line: an alias under its anchor in the same entry stays
/// under it, and read entry by entry, it made the section unsortable (#258).
bool _aliasesResolve(List<_Entry> blocks) {
  final lines = [
    for (final block in blocks)
      for (final line in block.lines)
        if (!_isBlankOrComment(line)) line,
  ];
  Iterable<String> names(String line, RegExp pattern) =>
      [for (final match in pattern.allMatches(line)) match.group(1)!];
  final anchors = {for (final line in lines) ...names(line, _anchor)};
  final seen = <String>{};
  for (final line in lines) {
    seen.addAll(names(line, _anchor));
    if (names(line, _alias)
        .any((alias) => anchors.contains(alias) && !seen.contains(alias))) {
      return false;
    }
  }
  return true;
}

/// A YAML anchor (`&name`) or alias (`*name`) as a value, its name in group
/// 1. Only after a space, so a `&` inside a git URL's query is not one.
final _anchor = RegExp(r'(?:^|\s)&([^\s,\[\]{}]+)');
final _alias = RegExp(r'(?:^|\s)\*([^\s,\[\]{}]+)');

/// The number of spaces before the first character of [line].
int _indentOf(String line) => line.length - line.trimLeft().length;

bool _isBlankOrComment(String line) {
  final trimmed = line.trim();
  return trimmed.isEmpty || trimmed.startsWith('#');
}

/// The indent of the first entry of the section starting at [index], or null
/// when the section has none.
int? _entryIndent(List<String> lines, int index) {
  for (var j = index; j < lines.length; j++) {
    if (_isBlankOrComment(lines[j])) continue;
    final indent = _indentOf(lines[j]);
    return indent > 0 ? indent : null;
  }
  return null;
}

/// Whether [line] is a nested value of an entry indented by [indent].
bool _isNested(String line, int indent) =>
    line.trim().isNotEmpty && _indentOf(line) > indent;

/// When the blank and comment lines starting at [index] are followed by more
/// nested values, the index of the first of those values; otherwise null.
int? _nestedResumesAt(List<String> lines, int index, int indent) {
  for (var j = index; j < lines.length; j++) {
    if (_isBlankOrComment(lines[j])) continue;
    return j > index && _isNested(lines[j], indent) ? j : null;
  }
  return null;
}

/// Returns the section name if [line] is a sortable top-level section header.
///
/// A comment may follow the colon: `dependencies: # runtime` used to read as no
/// header at all, so the section was skipped without a word and
/// `--exit-if-changed` passed on a pubspec the sort never looked at.
String? _sectionHeader(String line) => _header.firstMatch(line)?.group(1);

/// A top-level dependency section header, its name in group 1.
final _header = RegExp(
  r'^(dependencies|dev_dependencies|dependency_overrides):\s*(?:#.*)?$',
);

/// Extracts the dependency key from an entry line indented by [indent], or
/// null if the line is not a mapping key at that level.
String? _entryKey(String line, int indent) {
  if (_indentOf(line) != indent) return null;
  final trimmed = line.trimLeft();
  if (trimmed.startsWith('#')) return null;
  final colon = trimmed.indexOf(':');
  if (colon <= 0) return null;
  // `"path":` is `path` to YAML and to `sort_pub_dependencies` (#112).
  return trimmed
      .substring(0, colon)
      .trim()
      .replaceAll(RegExp('^["\']|["\']\$'), '');
}

/// Whether the blank and comment lines starting at [index] end the current
/// section: the next line with content is indented less than its entries.
bool _endsSection(List<String> lines, int index, int indent) {
  for (var j = index + 1; j < lines.length; j++) {
    if (_isBlankOrComment(lines[j])) continue;
    return _indentOf(lines[j]) < indent;
  }
  return true;
}

/// A single dependency entry: its sort key plus the raw lines it owns
/// (leading comments, the key line, and any nested value lines).
class _Entry {
  final String key;
  final List<String> lines;

  const _Entry(this.key, this.lines);
}
