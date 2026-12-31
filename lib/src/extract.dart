// Project imports:
import 'declarations.dart';
import 'sort.dart';

/// What taking a declaration out of its file gives: the lines [taken], its doc
/// comment and annotations with them, and the [rest] of the file, or [refusal],
/// why it cannot leave: a sentence that goes after the file's name.
typedef Extraction = ({
  List<String> taken,
  List<String> rest,
  String? refusal,
});

/// Takes the public top-level [name] out of the Dart source [lines], for
/// `--extract` (#312). A getter and its setter leave together.
///
/// It is refused when the two halves need one library: a private name one half
/// has and the other uses or overrides, a member of a private extension, or a
/// supertype Dart closes to other libraries (`sealed`, `final`, `base`,
/// `interface`). No type is read, so a private member that both halves declare
/// is refused when a use of it could mean either.
Extraction extractDeclaration(List<String> lines, String name) {
  Extraction refuse(String why) =>
      (taken: const [], rest: const [], refusal: why);
  final statements = topLevelStatements(lines);
  final mine = [
    for (final statement in statements)
      if (statement.names.any((d) => d.name == name)) statement,
  ];
  final others = [
    for (final statement in statements)
      if (!mine.contains(statement)) statement,
  ];
  final along = {
    for (final statement in mine)
      for (final d in statement.names)
        if (d.name != name) d.name,
  };
  if (along.isNotEmpty) {
    return refuse('declares $name in one statement with ${along.join(', ')}, '
        'and --extract moves one declaration. Split the statement first');
  }

  final taken = <String>[];
  final rest = [...lines];
  for (final statement in mine.reversed) {
    final (:from, :to) = _span(lines, statements, statement);
    final cut = [
      for (var i = from.line; i <= to.line; i++)
        lines[i].substring(
            i == from.line ? from.column : 0, i == to.line ? to.column : null),
    ];
    taken.insertAll(0, [...cut, if (taken.isNotEmpty) '']);
    final left = lines[from.line].substring(0, from.column) +
        lines[to.line].substring(to.column);
    rest.replaceRange(from.line, to.line + 1, [if (left.isNotEmpty) left]);
    // One blank line where the two around it meet, and none at the end.
    if (left.isEmpty) {
      bool blank(int i) => i < rest.length && rest[i].trim().isEmpty;
      while (blank(from.line) && (from.line == 0 || blank(from.line - 1))) {
        rest.removeAt(from.line);
      }
    }
  }
  final shared = _sharedPrivate(taken, mine, rest, others, lines) ??
      _closedType(mine, others);
  return shared != null
      ? refuse(shared)
      : (taken: taken, rest: rest, refusal: null);
}

/// The public names [lines] declare that [code] mentions, and every extension
/// they declare, whose members are used without its name: what a file split
/// from this one may import from it.
List<String> neededFrom(List<String> lines, List<String> code) => [
      for (final d in topLevelDeclarations(lines).declarations)
        if (d.kind == 'extension' || mentions(code, d.name, {null}).isNotEmpty)
          d.name,
    ];

/// Where [statement] is cut out of [lines]: its whole lines, from the comments
/// right above it to the comment after its end, unless another statement is on
/// one of them.
({Place from, Place to}) _span(
  List<String> lines,
  List<Statement> statements,
  Statement statement,
) {
  final at = statements.indexOf(statement);
  final before = at == 0 ? null : statements[at - 1].end;
  final after = at + 1 == statements.length ? null : statements[at + 1].start;
  final end = statement.end;
  return (
    from: before?.line == statement.start.line
        ? before!
        : (
            line: commentsAbove(lines, statement.start.line,
                before == null ? 0 : before.line + 1),
            column: 0
          ),
    to: after?.line == end.line
        ? end
        : (line: end.line, column: lines[end.line].length),
  );
}

/// Why the private names of the two halves of [lines], [taken] and [rest],
/// keep them in one library, or null when they do not. [mine] and [others] are
/// their statements.
String? _sharedPrivate(
  List<String> taken,
  List<Statement> mine,
  List<String> rest,
  List<Statement> others,
  List<String> lines,
) {
  // An import's prefix is copied with the import.
  final prefixes = {
    for (final statement in others)
      if (statement.words.firstOrNull == 'import')
        for (final (i, word) in statement.words.indexed)
          if (i > 0 && statement.words[i - 1] == 'as') word,
  };
  final here = _privateUses(taken, _declaredIn(lines, mine));
  final there = _privateUses(rest, _declaredIn(lines, others));
  // One of these overrides the other half's, or is overridden by it.
  final inherited = {
    for (final statement in _family(mine, others))
      ..._members(lines, statement, statics: false),
  };
  for (final name in here.keys) {
    if (prefixes.contains(name) || !there.containsKey(name)) continue;
    if (!here[name]! || !there[name]! || inherited.contains(name)) {
      return 'has the private name $name on both sides of the cut, and a '
          'private name is seen only in its own file. Make it public, or move '
          'it by hand';
    }
  }

  // The members of an extension no other file can name.
  final words = _words(taken);
  for (final statement in others) {
    if (statement.words.firstOrNull != 'extension' ||
        statement.names.any((d) => !d.name.startsWith('_'))) {
      continue;
    }
    for (final member in _members(lines, statement)) {
      for (var i = 1; i < words.length; i++) {
        if (words[i] == member && words[i - 1] == '.') {
          return 'has a private extension with a member $member, which the '
              'declaration may use, and no other file sees it. Name the '
              'extension, or move it by hand';
        }
      }
    }
  }
  return null;
}

/// The types of [others] whose members meet those of [mine] in one class: a
/// supertype or a subtype of it, at any depth, or another supertype of one of
/// its subtypes. Two subtypes of one class are not.
List<Statement> _family(List<Statement> mine, List<Statement> others) {
  final types = {
    for (final statement in [...mine, ...others])
      for (final d in statement.names) d.name: statement,
  };
  final family = <Statement?>{};
  for (final name in types.keys) {
    final line = [name];
    for (var i = 0; i < line.length; i++) {
      line.addAll([
        for (final type in _supertypes(types[line[i]]?.words ?? const []).keys)
          if (!line.contains(type)) type,
      ]);
    }
    final statements = line.map((type) => types[type]).toSet();
    if (mine.any(statements.contains)) family.addAll(statements);
  }
  return [
    for (final statement in others)
      if (family.contains(statement)) statement,
  ];
}

/// The names [statements] of [lines] declare: [top], at the top level, and
/// [members], in the body of a class, an enum or an extension.
({Set<String> top, Set<String> members}) _declaredIn(
  List<String> lines,
  List<Statement> statements,
) =>
    (
      top: {
        for (final statement in statements)
          for (final d in statement.names) d.name,
      },
      members: {
        for (final statement in statements) ..._members(lines, statement),
      },
    );

/// The names the body of [statement] declares, none for a function's, and its
/// `static` ones, which no subtype inherits, only with [statics].
Set<String> _members(
  List<String> lines,
  Statement statement, {
  bool statics = true,
}) {
  const types = {'class', 'mixin', 'enum', 'extension', 'extension type'};
  final open = statement.open;
  final kind = statement.names.firstOrNull?.kind;
  // An unnamed extension declares no name.
  if (open == null ||
      !types.contains(kind) && statement.words.firstOrNull != 'extension') {
    return const {};
  }
  final end = statement.end;
  final body = [
    for (var i = open.line; i <= end.line; i++)
      lines[i].substring(i == open.line ? open.column + 1 : 0,
          i == end.line ? end.column - 1 : null),
  ];
  return {
    for (final member in topLevelStatements(body))
      if (statics || member.words.firstOrNull != 'static')
        for (final d in member.names) d.name,
  };
}

/// Each private name the code of [half] holds, and whether every use of it is
/// surely of the one [declared] there: a bare name, or one after `this.`, that
/// the half declares, or one after a type it declares (`Cart._()`).
Map<String, bool> _privateUses(
  List<String> half,
  ({Set<String> top, Set<String> members}) declared,
) {
  final uses = <String, bool>{};
  final words = _words(half);
  for (final (i, word) in words.indexed) {
    if (!word.startsWith('_')) continue;
    final member = i > 1 && words[i - 1] == '.';
    // `_` and `__` alone are parameters nobody reads.
    if (!member && word.replaceAll('_', '').isEmpty) continue;
    final own = member && words[i - 2] != 'this'
        ? declared.top.contains(words[i - 2])
        : declared.top.contains(word) || declared.members.contains(word);
    uses[word] = own && (uses[word] ?? true);
  }
  return uses;
}

/// The words and signs in the code of [lines], a spread as one, so that it is
/// no member access.
List<String> _words(List<String> lines) => [
      for (final match
          in RegExp(r'[\w$]+|\.\.\.|\S').allMatches(allCode(lines).join('\n')))
        match[0]!,
    ];

/// Why a type of one half cannot be a supertype in the other, as it is now
/// between [mine] and [others], or null when none is.
String? _closedType(List<Statement> mine, List<Statement> others) {
  for (final (types, subtypes) in [(mine, others), (others, mine)]) {
    for (final type in types) {
      final keyword = type.words.indexWhere({'class', 'mixin'}.contains);
      if (keyword < 1 || type.names.isEmpty) continue;
      final modifiers = type.words.take(keyword).toSet();
      final name = type.names.first.name;
      for (final subtype in subtypes) {
        final clause = _supertypes(subtype.words)[name];
        if (clause == null) continue;
        final closed = [
          if (modifiers.contains('sealed')) 'sealed',
          if (modifiers.contains('final')) 'final',
          if (modifiers.contains('interface') && clause == 'extends')
            'interface',
          if (modifiers.contains('base') && clause == 'implements') 'base',
        ];
        if (closed.isNotEmpty) {
          return 'declares $name ${closed.first}, and '
              '${subtype.names.firstOrNull?.name ?? 'an extension'} has it in '
              'its $clause clause, which Dart allows only in one file. Move '
              'them by hand';
        }
      }
    }
  }
  return null;
}

/// The types a class, a mixin or an enum, read as [words], names in its header
/// outside every `<…>`, each with its clause: `extends`, `with`, `implements`
/// or `on`. None for any other declaration, such as `final item = Item();`.
Map<String, String> _supertypes(List<String> words) {
  if (words.firstOrNull == 'extension' ||
      !words.any(const {'class', 'mixin', 'enum'}.contains)) {
    return const {};
  }
  final types = <String, String>{};
  String? clause;
  var angles = 0;
  for (final word in words) {
    if (word == '{' || word == '(' || word == ';') break;
    if (word == '<') angles++;
    if (word == '>') angles--;
    if (angles > 0) continue;
    if (const {'extends', 'with', 'implements', 'on'}.contains(word)) {
      clause = word;
    } else if (word == '=') {
      clause = 'extends';
    } else if (clause != null) {
      types[word] = clause;
    }
  }
  return types;
}
