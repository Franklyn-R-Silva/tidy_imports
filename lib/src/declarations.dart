// Dart imports:
import 'dart:math';

// Project imports:
import 'sort.dart';

/// A public name a file declares at its top level: the [name], its [kind] and
/// the [line] its name is on, from 1.
///
/// The kind is `class` (any modifiers, `mixin class` too), `mixin`, `enum`,
/// `extension`, `extension type`, `typedef`, `function`, `getter`, `setter` or
/// `variable`.
typedef Declaration = ({String name, String kind, int line});

/// The public names the Dart source [lines] declares at its top level, in
/// source order, and whether it is a `part of` another file, whose names are
/// then that file's (#296).
///
/// Read from the text, as the sorter reads directives: comments, strings and
/// every body are skipped by [topLevelCode], so a name in a doc comment, a
/// string, a class or a function is none. No types are read: it says where
/// `User` is declared, never which `User` a piece of code means. A private
/// name, an unnamed `extension` and a directive are not reported. A name
/// declared twice, a getter and its setter, is reported once, the first time.
({List<Declaration> declarations, bool isPart}) topLevelDeclarations(
  List<String> lines,
) {
  final seen = <String>{};
  final statements = topLevelStatements(lines);
  return (
    declarations: [
      for (final statement in statements)
        for (final declaration in statement.names)
          if (!declaration.name.startsWith('_') && seen.add(declaration.name))
            declaration,
    ],
    isPart: statements.any((s) =>
        s.words.length > 1 && s.words[0] == 'part' && s.words[1] == 'of'),
  );
}

/// A place in the source: a line and a column, both from 0.
typedef Place = ({int line, int column});

/// One top-level declaration or directive as [topLevelStatements] reads it:
/// its [words] past its annotations, the [names] it declares, private ones
/// too, and where it begins, annotations included, where the `{` of its body
/// is, if it has one, and where it ends, past its last character.
typedef Statement = ({
  List<String> words,
  List<Declaration> names,
  Place start,
  Place? open,
  Place end,
});

/// Each top-level declaration and directive of [lines], in source order, read
/// as [topLevelDeclarations] says.
List<Statement> topLevelStatements(List<String> lines) {
  final statements = <Statement>[];
  var names = <Declaration>[];
  // The tokens of one declaration, each with its line.
  var statement = <(String, int)>[];
  Place? first;
  Place? open;
  // After an `=` or a `=>`, a `}` closes an expression, not the declaration.
  var expression = false;

  void declare(int at, String kind) {
    if (at < 0 || at >= statement.length) return;
    final (name, line) = statement[at];
    if (_identifier.hasMatch(name)) {
      names.add((name: name, kind: kind, line: line));
    }
  }

  void end(Place last) {
    final words = [for (final (word, _) in statement) word];
    final head = _afterAnnotations(words);
    final start = _afterModifiers(words, head);
    String? at(int i) => i < words.length ? words[i] : null;
    switch (at(start)) {
      case 'import' || 'export' || 'part' || 'library' || null:
        break;
      case 'class' || 'enum':
        declare(start + 1, words[start]);
      case 'mixin' when at(start + 1) == 'class':
        declare(start + 2, 'class');
      case 'mixin':
        declare(start + 1, 'mixin');
      case 'extension':
        // `extension on X` and `extension<T> on X` have no name.
        if (at(start + 1) == 'type' && at(start + 2) != 'on') {
          declare(start + (at(start + 2) == 'const' ? 3 : 2), 'extension type');
        } else if (at(start + 1) != 'on') {
          declare(start + 1, 'extension');
        }
      case 'typedef':
        // `typedef F<T> = …;`, or the old `typedef void F<T>(T x);`.
        var name = words.indexWhere((w) => w == '=' || w == '(', start);
        name = _beforeTypeParameters(words, name < 0 ? words.length : name);
        if (name > start) declare(name, 'typedef');
      default:
        _declareMembers(words, start, declare);
    }
    statements.add((
      words: words.sublist(min(head, words.length)),
      names: names,
      start: first!,
      open: open,
      end: last,
    ));
    names = [];
    statement = [];
    first = open = null;
    expression = false;
  }

  for (final (index, line) in topLevelCode(lines).indexed) {
    for (final match in _token.allMatches(line)) {
      final token = match[0]!;
      statement.add((token, index + 1));
      first ??= (line: index, column: match.start);
      if (token == '=' || token == '=>') expression = true;
      if (token == '{' && !expression) {
        open ??= (line: index, column: match.start);
      }
      if (token == ';' || token == '}' && !expression) {
        end((line: index, column: match.end));
      }
    }
  }
  if (statement.isNotEmpty) {
    end((line: lines.length - 1, column: lines.last.length));
  }
  return statements;
}

/// Declares the function, getter, setter or variables of the top-level
/// declaration [words], read from [start], past its annotations and
/// modifiers.
void _declareMembers(
  List<String> words,
  int start,
  void Function(int, String) declare,
) {
  bool named(int i) => i < words.length && _identifier.hasMatch(words[i]);
  // Up to the body, the initializer or the end.
  var end = start;
  while (
      end < words.length && !const {'=', '=>', '{', ';'}.contains(words[end])) {
    end++;
  }
  for (var i = start; i < end; i++) {
    final accessor = switch (words[i]) {
      'get' when named(i + 1) => 'getter',
      'set' when named(i + 1) && i + 2 < end && words[i + 2] == '(' => 'setter',
      _ => null,
    };
    if (accessor != null) {
      declare(i + 1, accessor);
      return;
    }
  }
  var last = end - 1;
  while (last > start && const {'async', 'sync', '*'}.contains(words[last])) {
    last--;
  }
  // A function's parameters close its head; a variable's name ends it.
  if (last > start && words[last] == ')' && words[last - 1] == '(') {
    final name = _beforeTypeParameters(words, last - 1);
    if (name >= start) declare(name, 'function');
    return;
  }
  // Each name followed by `=`, `,`, `;` or the end: in the type, outside its
  // `<…>`; in the initializers, right after a `,`.
  bool ends(int i) =>
      i >= words.length || const {'=', ',', ';'}.contains(words[i]);
  var angles = 0;
  var initializing = false;
  for (var i = start; i < words.length; i++) {
    final word = words[i];
    if (initializing) {
      if (word == ',' && named(i + 1) && ends(i + 2)) {
        declare(i + 1, 'variable');
      }
    } else if (word == '<') {
      angles++;
    } else if (word == '>') {
      angles--;
    } else if (angles == 0 && word == '=') {
      initializing = true;
    } else if (angles == 0 && named(i) && ends(i + 1)) {
      declare(i, 'variable');
    }
  }
}

/// Where the declaration [words] begins past its annotations: `@a`, `@a.b`,
/// `@A<T>()`, whose arguments [topLevelCode] blanked.
int _afterAnnotations(List<String> words) {
  var i = 0;
  while (i < words.length && words[i] == '@') {
    i += 2;
    while (i + 1 < words.length && words[i] == '.') {
      i += 2;
    }
    if (i < words.length && words[i] == '<') i = _pastTypeArguments(words, i);
    if (i < words.length && words[i] == '(') i += 2;
  }
  return i;
}

/// Where the declaration [words] begins past the modifiers from [start]: each
/// of [_modifiers] that a name follows, so `final base = 1;` keeps `base`.
int _afterModifiers(List<String> words, int start) {
  var i = start;
  while (i + 1 < words.length &&
      _modifiers.contains(words[i]) &&
      _identifier.hasMatch(words[i + 1])) {
    i++;
  }
  return i;
}

const _modifiers = {
  'abstract',
  'augment',
  'base',
  'const',
  'covariant',
  'external',
  'final',
  'interface',
  'late',
  'sealed',
  'static',
  'var',
};

/// The index past the `>` that closes the `<` at [words]`[open]`.
int _pastTypeArguments(List<String> words, int open) {
  var depth = 0;
  for (var i = open; i < words.length; i++) {
    if (words[i] == '<') depth++;
    if (words[i] == '>' && --depth == 0) return i + 1;
  }
  return words.length;
}

/// The index of the name right before [words]`[end]`, past the type
/// parameters `<…>` between them: `f` in `T f<T>(`.
int _beforeTypeParameters(List<String> words, int end) {
  var i = end - 1;
  if (i < 0 || words[i] != '>') return i;
  for (var depth = 0; i >= 0; i--) {
    if (words[i] == '>') depth++;
    if (words[i] == '<' && --depth == 0) return i - 1;
  }
  return -1;
}

final _token = RegExp(r'[\w$]+|=>|\S');
final _identifier = RegExp(r'^[A-Za-z_$][\w$]*$');
