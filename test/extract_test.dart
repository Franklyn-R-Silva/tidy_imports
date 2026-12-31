// Package imports:
import 'package:test/test.dart';

// Project imports:
import 'package:tidy_imports/src/extract.dart';
import 'package:tidy_imports/src/sort.dart';

/// The text half of `--extract` (#312): taking a declaration out of its file,
/// and following it in the files that import it.
void main() {
  ({String taken, String rest, String? refusal}) extract(
      String source, String name) {
    final (:taken, :rest, :refusal) =
        extractDeclaration(source.split('\n'), name);
    return (taken: taken.join('\n'), rest: rest.join('\n'), refusal: refusal);
  }

  test('takes the comments and annotations, and leaves one blank line', () {
    final result = extract('''
import 'a.dart';

// A header of its own.

/// An item.
///
/// It has a price.
@immutable
@JsonKey(name: 'x')
class Item<T> extends Base<T> {
  final a = '}';
} // Item

/// The page.
class Page {}
''', 'Item');

    expect(result.refusal, isNull);
    expect(result.taken, '''
/// An item.
///
/// It has a price.
@immutable
@JsonKey(name: 'x')
class Item<T> extends Base<T> {
  final a = '}';
} // Item''');
    expect(result.rest, '''
import 'a.dart';

// A header of its own.

/// The page.
class Page {}
''');
  });

  test('takes the first and the last, and one that shares its line', () {
    expect(extract('class A {}\n\nclass B {}\n', 'A').rest, 'class B {}\n');
    expect(extract('class A {}\n\nclass B {}\n', 'B').rest, 'class A {}\n');
    final middle = extract('int a = 1; int b = 2; int c = 3; // c\n', 'b');
    expect(middle.taken.trim(), 'int b = 2;');
    expect(middle.rest, 'int a = 1; int c = 3; // c\n');
  });

  test('a getter and its setter leave together', () {
    final result = extract(
        'int get a => 1;\n\nint b = 0;\n\nset a(int v) {\n  b = v;\n}\n', 'a');

    expect(result.taken, 'int get a => 1;\n\nset a(int v) {\n  b = v;\n}');
    expect(result.rest, 'int b = 0;\n');
  });

  group('refuses', () {
    for (final (what, source, why) in [
      (
        'a private function of the file',
        'void _helper() {}\nclass Item { void a() => _helper(); }\n',
        'private name _helper'
      ),
      (
        'a private name in a string',
        "const _tax = 2;\nclass Item { String get a => '\$_tax'; }\n",
        'private name _tax'
      ),
      (
        'a private member the rest reads',
        'class Item { int _id = 0; }\nint id(Item item) => item._id;\n',
        'private name _id'
      ),
      (
        'a private member it inherits',
        'class Base { int _id = 0; }\nclass Item extends Base { int a() => _id; }\n',
        'private name _id'
      ),
      (
        'a private method it implements',
        'abstract class Base { Base() { _init(); } void _init(); }\n'
            'class Item extends Base { void _init() {} }\n',
        'private name _init'
      ),
      (
        'a private method a subtype overrides',
        'class Item { Item() { _init(); } void _init() {} }\n'
            'class Page extends Item { void _init() {} }\n',
        'private name _init'
      ),
      (
        'a private method it overrides two types up',
        'class Base { void _init() {} void a() => _init(); }\n'
            'class Mid extends Base {}\n'
            'class Item extends Mid { void _init() {} }\n',
        'private name _init'
      ),
      (
        'a private method that implements the one of another supertype',
        'mixin Item { void _init() {} }\n'
            'abstract class Base { void _init(); void a() => _init(); }\n'
            'class Page extends Base with Item {}\n',
        'private name _init'
      ),
      (
        'a member both declare, of either one',
        'class Item { int _id = 0; }\n'
            'class Other { int _id = 1; int a(Item i) => i._id; }\n',
        'private name _id'
      ),
      (
        'a private constructor the rest calls',
        'class Item { Item._(); }\nfinal item = Item._();\n',
        'private name _ '
      ),
      (
        'a member of a private extension',
        'extension on int { int get twice => this * 2; }\n'
            'class Item { int a = 1.twice; }\n',
        'private extension with a member twice'
      ),
      (
        'a subtype of a sealed class',
        'sealed class Shape {}\nclass Item extends Shape {}\n',
        'declares Shape sealed'
      ),
      (
        'a sealed class with a subtype left',
        'sealed class Item {}\nclass Circle implements Item {}\n',
        'declares Item sealed'
      ),
      (
        'one name of several in a statement',
        'int Item = 1, other = 2;\n',
        'in one statement with other'
      ),
    ]) {
      test(what, () {
        final result = extract(source, 'Item');

        expect(result.refusal, contains(why));
        expect(result.taken, isEmpty);
      });
    }
  });

  test('a private name each half declares and uses for itself is fine', () {
    for (final source in [
      'class Item { Item(this._id); final int _id; int a() => this._id; }\n'
          'class Other { int _id = 1; int a() => _id; }\n',
      'class Item { Item._(); static final a = Item._(); }\n'
          'class Other { Other._(); static final a = Other._(); }\n',
      // Two subtypes of one class; a static is not inherited.
      'class Base {}\nclass Item extends Base { int _id = 0; }\n'
          'class Other extends Base { int _id = 1; }\n',
      'class Base { static int _id = 0; }\n'
          'class Item extends Base { static int _id = 1; }\n',
      // No supertype, though a type follows an `=`.
      'final class Item {}\nfinal item = Item();\ntypedef T = Item;\n',
      'final Item = (int _) => 1;\nfinal other = (int _) => 1;\n',
      // A prefix goes with its import; a spread is no member access.
      "import 'a.dart' as _i1;\n_i1.A? Item;\n_i1.A? other;\n",
      'class Item { List _a = []; get b => [..._a]; }\n'
          'class Other { List _a = []; get b => [..._a]; }\n',
      // Dart lets another file extend a base class, and implement an interface.
      'base class Base {}\ninterface class Face {}\n'
          'base class Item extends Base implements Face {}\n',
      // Not a supertype: a type argument.
      'final class Data {}\nclass Item extends State<Data> {}\n',
    ]) {
      expect(extract(source, 'Item').refusal, isNull, reason: source);
    }
  });

  test('neededFrom gives the names used, and every extension', () {
    expect(
        neededFrom(
            'int tax = 1;\nint other = 2; // tax\nextension X on int {}\n'
                .split('\n'),
            ['final a = tax; // other']),
        ['tax', 'X']);
  });

  group('hideName', () {
    for (final (before, after) in [
      ("import 'a.dart';", "import 'a.dart' hide Item;"),
      ('import "a.dart"; // why', 'import "a.dart" hide Item; // why'),
      ("import 'a.dart' hide A, B;", "import 'a.dart' hide A, B, Item;"),
      ("import 'a.dart' show A, Item;", "import 'a.dart' show A;"),
      ("import 'a.dart' show Item;", "import 'a.dart' show Item hide Item;"),
      (
        "import 'a.dart' // why\n    ;",
        "import 'a.dart' // why\n     hide Item;"
      ),
      (
        "import 'b.dart' if (dart.library.io) 'a.dart';",
        "import 'b.dart' if (dart.library.io) 'a.dart' hide Item;"
      ),
      for (final same in [
        "import 'a.dart' show A;",
        "import 'a.dart' hide Item;",
        "import 'a.dart' as a;",
        "import 'b.dart';",
        "part 'a.dart';",
      ])
        (same, same),
      ("export 'a.dart';", "export 'a.dart' hide Item;"),
    ]) {
      test(before, () {
        final hidden =
            hideName(before.split('\n'), 'Item', (uri) => uri == 'a.dart');
        expect(hidden.join('\n'), after);
      });
    }

    test('only from the exports when the file does not use the name', () {
      expect(
          hideName(
              ["import 'a.dart';", "export 'a.dart';"], 'Item', (_) => true,
              imports: false),
          ["import 'a.dart';", "export 'a.dart' hide Item;"]);
    });
  });

  group('followExtracted', () {
    String follow(String source,
        {bool uses = true, List<(int, String)>? refused}) {
      return followExtracted(
        source.split('\n'),
        'Item',
        target: (uri) => uri == 'a.dart' ? 'item.dart' : null,
        uses: (_) => uses,
        refuse: (line, kind) => refused!.add((line, kind)),
      ).join('\n');
    }

    for (final (before, after) in [
      ("import 'a.dart';", "import 'a.dart';\nimport 'item.dart';"),
      ('import "a.dart";', 'import "a.dart";\nimport "item.dart";'),
      (
        "import 'a.dart' as m; // why",
        "import 'a.dart' as m; // why\nimport 'item.dart' as m;"
      ),
      ("import 'a.dart' show Item;", "import 'item.dart' show Item;"),
      (
        "import 'a.dart' show A, Item, B;",
        "import 'a.dart' show A, B;\nimport 'item.dart' show Item;"
      ),
      (
        "export 'a.dart'\n    show\n        A,\n        Item;",
        "export 'a.dart'\n    show\n        A;\nexport 'item.dart' show Item;"
      ),
      (
        "export 'a.dart' hide B;",
        "export 'a.dart' hide B;\nexport 'item.dart';"
      ),
      // What does not pass the name on does not start to.
      ("export 'a.dart' hide Item;", "export 'a.dart';"),
      ("export 'a.dart' hide Item, B;", "export 'a.dart' hide B;"),
      (
        "export 'a.dart' // why\n    hide Item;",
        "export 'a.dart' // why\n    ;"
      ),
      ("export 'a.dart' show B;", "export 'a.dart' show B;"),
      ("import 'b.dart' show Item;", "import 'b.dart' show Item;"),
      // Below code, a directive does not compile.
      (
        "import 'a.dart'; Item? a;",
        "import 'a.dart';\nimport 'item.dart'; Item? a;"
      ),
      (
        "import 'b.dart'; import 'a.dart'; Item? a;",
        "import 'b.dart'; import 'a.dart';\nimport 'item.dart'; Item? a;"
      ),
    ]) {
      test(before, () => expect(follow(before), after));
    }

    test('an import the file does not use the name of stays as it is', () {
      expect(follow("import 'a.dart';", uses: false), "import 'a.dart';");
      expect(follow("export 'a.dart';", uses: false),
          "export 'a.dart';\nexport 'item.dart';");
    });

    test('a conditional and a deferred one are refused, when used', () {
      final refused = <(int, String)>[];
      const source = "import 'b.dart' if (dart.library.io) 'a.dart';\n"
          "import 'a.dart' deferred as d;";

      expect(follow(source, refused: refused), source);
      expect(refused, [(2, 'deferred'), (1, 'conditional')]);
      expect(follow(source, uses: false), source);
    });
  });
}
