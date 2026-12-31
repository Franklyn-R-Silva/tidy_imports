// Dart imports:
import 'dart:convert';

// Package imports:
import 'package:test/test.dart';

// Project imports:
import 'package:tidy_imports/src/missing.dart';
import 'package:tidy_imports/src/sort.dart';

/// What `--add-missing` reads from `dart analyze` (#297), and where it puts
/// the import lines before the sort files them.
void main() {
  group('undefinedNames', () {
    // lib/b.dart of a project whose lib/a.dart declares every name it uses,
    // and what `dart analyze --format=json` on Dart 3.13.5 said of it.
    const source = r"""
import 'dart:math' as m;

class X extends Foo {}
class Y implements Iface {}
class Z with Mix {}

@marker
void run(Object o) {
  Foo f = Foo();
  var g = const Foo();
  var h = new Foo();
  helper();
  print(marker);
  var l = <Foo>[];
  List<Bar<Foo>> l2 = [];
  if (o is Foo) {}
  print(Foo.s);
  topVar = 2;
  Cb? c;
  print(Color.red);
  print(3.twice);
  print(m.Foo);
  m.Foo? q;
  print([f, g, h, l, l2, c, q]);
}
""";
    const recorded = r"""
{"version":1,"diagnostics":[
{"code":"extends_non_class","severity":"ERROR","type":"COMPILE_TIME_ERROR","location":{"file":"/project/lib/b.dart","range":{"start":{"offset":42,"line":3,"column":17},"end":{"offset":45,"line":3,"column":20}}},"problemMessage":"Classes can only extend other classes."},
{"code":"implements_non_class","severity":"ERROR","type":"COMPILE_TIME_ERROR","location":{"file":"/project/lib/b.dart","range":{"start":{"offset":68,"line":4,"column":20},"end":{"offset":73,"line":4,"column":25}}},"problemMessage":"Classes and mixins can only implement other classes and mixins."},
{"code":"mixin_of_non_class","severity":"ERROR","type":"COMPILE_TIME_ERROR","location":{"file":"/project/lib/b.dart","range":{"start":{"offset":90,"line":5,"column":14},"end":{"offset":93,"line":5,"column":17}}},"problemMessage":"Classes can only mix in mixins and classes."},
{"code":"undefined_annotation","severity":"ERROR","type":"COMPILE_TIME_ERROR","location":{"file":"/project/lib/b.dart","range":{"start":{"offset":98,"line":7,"column":1},"end":{"offset":105,"line":7,"column":8}}},"problemMessage":"Undefined name 'marker' used as an annotation."},
{"code":"undefined_class","severity":"ERROR","type":"COMPILE_TIME_ERROR","location":{"file":"/project/lib/b.dart","range":{"start":{"offset":129,"line":9,"column":3},"end":{"offset":132,"line":9,"column":6}}},"problemMessage":"Undefined class 'Foo'."},
{"code":"undefined_function","severity":"ERROR","type":"COMPILE_TIME_ERROR","location":{"file":"/project/lib/b.dart","range":{"start":{"offset":137,"line":9,"column":11},"end":{"offset":140,"line":9,"column":14}}},"problemMessage":"The function 'Foo' isn't defined."},
{"code":"creation_with_non_type","severity":"ERROR","type":"COMPILE_TIME_ERROR","location":{"file":"/project/lib/b.dart","range":{"start":{"offset":160,"line":10,"column":17},"end":{"offset":163,"line":10,"column":20}}},"problemMessage":"The name 'Foo' isn't a class."},
{"code":"creation_with_non_type","severity":"ERROR","type":"COMPILE_TIME_ERROR","location":{"file":"/project/lib/b.dart","range":{"start":{"offset":181,"line":11,"column":15},"end":{"offset":184,"line":11,"column":18}}},"problemMessage":"The name 'Foo' isn't a class."},
{"code":"undefined_function","severity":"ERROR","type":"COMPILE_TIME_ERROR","location":{"file":"/project/lib/b.dart","range":{"start":{"offset":190,"line":12,"column":3},"end":{"offset":196,"line":12,"column":9}}},"problemMessage":"The function 'helper' isn't defined."},
{"code":"undefined_identifier","severity":"ERROR","type":"COMPILE_TIME_ERROR","location":{"file":"/project/lib/b.dart","range":{"start":{"offset":208,"line":13,"column":9},"end":{"offset":214,"line":13,"column":15}}},"problemMessage":"Undefined name 'marker'."},
{"code":"non_type_as_type_argument","severity":"ERROR","type":"COMPILE_TIME_ERROR","location":{"file":"/project/lib/b.dart","range":{"start":{"offset":228,"line":14,"column":12},"end":{"offset":231,"line":14,"column":15}}},"problemMessage":"The name 'Foo' isn't a type, so it can't be used as a type argument."},
{"code":"non_type_as_type_argument","severity":"ERROR","type":"COMPILE_TIME_ERROR","location":{"file":"/project/lib/b.dart","range":{"start":{"offset":243,"line":15,"column":8},"end":{"offset":246,"line":15,"column":11}}},"problemMessage":"The name 'Bar' isn't a type, so it can't be used as a type argument."},
{"code":"non_type_as_type_argument","severity":"ERROR","type":"COMPILE_TIME_ERROR","location":{"file":"/project/lib/b.dart","range":{"start":{"offset":247,"line":15,"column":12},"end":{"offset":250,"line":15,"column":15}}},"problemMessage":"The name 'Foo' isn't a type, so it can't be used as a type argument."},
{"code":"type_test_with_undefined_name","severity":"ERROR","type":"COMPILE_TIME_ERROR","location":{"file":"/project/lib/b.dart","range":{"start":{"offset":273,"line":16,"column":12},"end":{"offset":276,"line":16,"column":15}}},"problemMessage":"The name 'Foo' isn't defined, so it can't be used in an 'is' expression."},
{"code":"undefined_identifier","severity":"ERROR","type":"COMPILE_TIME_ERROR","location":{"file":"/project/lib/b.dart","range":{"start":{"offset":289,"line":17,"column":9},"end":{"offset":292,"line":17,"column":12}}},"problemMessage":"Undefined name 'Foo'."},
{"code":"undefined_identifier","severity":"ERROR","type":"COMPILE_TIME_ERROR","location":{"file":"/project/lib/b.dart","range":{"start":{"offset":299,"line":18,"column":3},"end":{"offset":305,"line":18,"column":9}}},"problemMessage":"Undefined name 'topVar'."},
{"code":"undefined_class","severity":"ERROR","type":"COMPILE_TIME_ERROR","location":{"file":"/project/lib/b.dart","range":{"start":{"offset":313,"line":19,"column":3},"end":{"offset":315,"line":19,"column":5}}},"problemMessage":"Undefined class 'Cb'."},
{"code":"undefined_identifier","severity":"ERROR","type":"COMPILE_TIME_ERROR","location":{"file":"/project/lib/b.dart","range":{"start":{"offset":328,"line":20,"column":9},"end":{"offset":333,"line":20,"column":14}}},"problemMessage":"Undefined name 'Color'."},
{"code":"undefined_getter","severity":"ERROR","type":"COMPILE_TIME_ERROR","location":{"file":"/project/lib/b.dart","range":{"start":{"offset":350,"line":21,"column":11},"end":{"offset":355,"line":21,"column":16}}},"problemMessage":"The getter 'twice' isn't defined for the type 'int'."},
{"code":"undefined_prefixed_name","severity":"ERROR","type":"COMPILE_TIME_ERROR","location":{"file":"/project/lib/b.dart","range":{"start":{"offset":368,"line":22,"column":11},"end":{"offset":371,"line":22,"column":14}}},"problemMessage":"The name 'Foo' is being referenced through the prefix 'm', but it isn't defined in any of the libraries imported using that prefix."},
{"code":"undefined_class","severity":"ERROR","type":"COMPILE_TIME_ERROR","location":{"file":"/project/lib/b.dart","range":{"start":{"offset":376,"line":23,"column":3},"end":{"offset":381,"line":23,"column":8}}},"problemMessage":"Undefined class 'Foo'."}
]}
""";
    final lines = const LineSplitter().convert(source);

    test('reads each undefined name from its range, once a file', () {
      expect(
        [
          for (final (:file, :name, :line)
              in undefinedNames(recorded, (_) => lines))
            '$file:$line $name',
        ],
        [
          '/project/lib/b.dart:3 Foo',
          '/project/lib/b.dart:4 Iface',
          '/project/lib/b.dart:5 Mix',
          // undefined_annotation's range holds the `@`.
          '/project/lib/b.dart:7 marker',
          '/project/lib/b.dart:12 helper',
          '/project/lib/b.dart:15 Bar',
          '/project/lib/b.dart:18 topVar',
          '/project/lib/b.dart:19 Cb',
          '/project/lib/b.dart:20 Color',
        ],
        reason: 'undefined_getter (an extension member), '
            'undefined_prefixed_name and m.Foo (a prefixed name) are not '
            'missing imports',
      );
    });

    String report(String code, int line, int column, int length) => jsonEncode({
          'version': 1,
          'diagnostics': [
            {
              'code': code,
              'location': {
                'file': 'lib/a.dart',
                'range': {
                  'start': {'offset': 0, 'line': line, 'column': column},
                  'end': {'offset': length, 'line': line, 'column': column},
                },
              },
            },
          ],
        });

    test('takes the codes of analyzer 14.6 and later', () {
      final lines = ['void f() {', '  helper();', '  total = 1;', '}'];
      List<String> names(String code, int line, int length) => [
            for (final found
                in undefinedNames(report(code, line, 3, length), (_) => lines))
              found.name,
          ];
      expect(names('undefined_unqualified_name_read', 2, 6), ['helper']);
      expect(names('undefined_unqualified_name_write', 3, 5), ['total']);
    });

    test('reads the name of an annotation with arguments (#387)', () {
      // What Dart 3.13.5 covers: the whole annotation, arguments included.
      final lines = ['@Marker()', '@ Marker(', '  1,', ')', '@p.Missing()'];
      List<String> names(int line, int length) => [
            for (final found in undefinedNames(
                report('undefined_annotation', line, 1, length), (_) => lines))
              found.name,
          ];
      expect(names(1, 9), ['Marker']);
      expect(names(2, 16), ['Marker'], reason: 'on three lines');
      expect(names(5, 12), isEmpty, reason: 'p is an import prefix');
    });

    test('leaves out a prefixed name, another code and an unreadable file', () {
      final lines = ['  m.Foo? q;'];
      expect(undefinedNames(report('undefined_class', 1, 3, 5), (_) => lines),
          isEmpty);
      expect(undefinedNames(report('undefined_method', 1, 5, 3), (_) => lines),
          isEmpty);
      expect(undefinedNames(report('undefined_class', 1, 5, 3), (_) => null),
          isEmpty);
    });

    test('leaves out a range the file does not have', () {
      final lines = ['Foo f;'];
      for (final (line, column, length) in [
        (2, 1, 3),
        (0, 1, 3),
        (1, 0, 3),
        (1, 5, 3),
        (1, 1, -1),
      ]) {
        expect(
          undefinedNames(
              report('undefined_class', line, column, length), (_) => lines),
          isEmpty,
          reason: '$line:$column+$length',
        );
      }
    });

    test('a report with nothing to say has no names', () {
      expect(undefinedNames('{"version":1,"diagnostics":[]}', (_) => null),
          isEmpty);
    });

    test('reads the report after the line Dart 3.0 to 3.3 print first', () {
      final found = undefinedNames(
          'Analyzing my{app}...\n${report('undefined_class', 1, 1, 3)}',
          (_) => ['Foo? foo;']);
      expect(found.single.name, 'Foo');
      expect(
          undefinedNames(
              'Analyzing my{app}...\nNo issues found!\n', (_) => null),
          isEmpty);
    });

    test('anything but the report is a FormatException', () {
      expect(() => undefinedNames('Analyzing lib...', (_) => null),
          throwsFormatException);
      expect(() => undefinedNames('{"version":1}', (_) => null),
          throwsFormatException);
      expect(() => undefinedNames('[]', (_) => null), throwsFormatException);
    });
  });

  group('addImports', () {
    const line = "import 'package:demo/a.dart';";

    /// [source] with [line] added, then sorted as the CLI sorts it.
    String added(String source) => sortImports(
            addImports(const LineSplitter().convert(source), const [line]),
            'demo')
        .sortedFile;

    test('goes with the other imports, and the sort files it', () {
      expect(
        added("import 'package:demo/z.dart';\nimport 'dart:io';\n\n"
            'void main() {}\n'),
        '''
// Dart imports:
import 'dart:io';

// Project imports:
import 'package:demo/a.dart';
import 'package:demo/z.dart';

void main() {}
''',
      );
    });

    test('goes above the first declaration, under the header', () {
      expect(
        added('// Copyright header.\n\n/// The app.\n@immutable\nclass A {}\n'),
        '''
// Copyright header.

// Project imports:
$line

/// The app.
@immutable
class A {}
''',
      );
    });

    test('goes under the library directive and its annotation', () {
      expect(
        added("@TestOn('vm')\nlibrary;\n\nvoid main() {}\n"),
        '''
@TestOn('vm')
library;

// Project imports:
$line

void main() {}
''',
      );
    });

    test('goes above a part and its ignore line, never under it', () {
      expect(
        added("// ignore: uri_has_not_been_generated\npart 'a.g.dart';\n"),
        startsWith('// Project imports:\n$line\n\n// ignore:'),
      );
    });

    test('goes under a #! line, and in an empty file', () {
      expect(added('#!/usr/bin/env dart\nvoid main() {}\n'),
          startsWith('#!/usr/bin/env dart\n\n// Project imports:\n$line\n'));
      expect(added(''), '// Project imports:\n$line\n');
    });

    test('a blank line inside a /* */ is not where the header ends', () {
      expect(
        addImports(['/*', '', '*/', 'class A {}'], const [line]),
        [line, '/*', '', '*/', 'class A {}'],
      );
    });

    test('a sorted file with the import added sorts to itself', () {
      final once = added('/// The app.\nclass A {}\n');
      expect(sortImports(const LineSplitter().convert(once), 'demo').updated,
          isFalse);
    });
  });
}
