// Package imports:
import 'package:test/test.dart';

// Project imports:
import 'package:tidy_imports/src/declarations.dart';
import 'package:tidy_imports/src/sort.dart';

/// The declaration reader of `--find` (#296), and the export reader that
/// finds its barrels.
void main() {
  /// Each name [source] declares at its top level, as `kind name`.
  List<String> declared(String source) => [
        for (final d in topLevelDeclarations(source.split('\n')).declarations)
          '${d.kind} ${d.name}',
      ];

  test('reads every kind, whatever its modifiers', () {
    expect(
      declared('''
class A {}
abstract class B {}
base class C {}
sealed class D {}
final class E {}
interface class F {}
abstract interface class G {}
mixin class H {}
abstract base mixin class I {}
class J = A with K;
mixin K {}
base mixin L on A {}
enum M { a, b }
enum N<T> implements A { a; const N(); }
extension O on int {}
extension P<T> on List<T> {}
extension type Q(int i) {}
extension type const R._(int i) implements int {}
typedef S = int;
typedef T<X> = Map<String, X>;
typedef void U(int x);
typedef X V<X>(X x);
external class W {}
augment class A {}
'''),
      [
        'class A',
        'class B',
        'class C',
        'class D',
        'class E',
        'class F',
        'class G',
        'class H',
        'class I',
        'class J',
        'mixin K',
        'mixin L',
        'enum M',
        'enum N',
        'extension O',
        'extension P',
        'extension type Q',
        'extension type R',
        'typedef S',
        'typedef T',
        'typedef U',
        'typedef V',
        'class W',
      ],
    );
  });

  test('reads functions, getters, setters and variables', () {
    expect(
      declared('''
void a() {}
Future<void> b() async {}
Stream<int> c() async* {}
Iterable<int> d() sync* {}
T e<T extends Comparable<T>>(T x) => x;
(int, String) f() => (1, '');
void Function(int) g() => print;
h() {}
external int i();
int get j => 1;
String get k {
  return '';
}
set k(String value) {}
set l(int value) {}
var m = 1;
final n = 2, o = 3;
const p = {'a': 1}, q = [1, 2];
late final int r;
int s = 1, t, u = 2;
Map<String, int> v = {}, w = {};
void Function(int, int)? x;
final void Function() y = () {};
final z = <String, int>{}, aa = f<int, int>(1, 2), ab = 1 < 2, ac = 0;
int? ad;
(int, int) ae = (1, 2);
external int af;
var ag, ah;
'''),
      [
        'function a',
        'function b',
        'function c',
        'function d',
        'function e',
        'function f',
        'function g',
        'function h',
        'function i',
        'getter j',
        'getter k',
        'setter l',
        'variable m',
        'variable n',
        'variable o',
        'variable p',
        'variable q',
        'variable r',
        'variable s',
        'variable t',
        'variable u',
        'variable v',
        'variable w',
        'variable x',
        'variable y',
        'variable z',
        'variable aa',
        'variable ab',
        'variable ac',
        'variable ad',
        'variable ae',
        'variable af',
        'variable ag',
        'variable ah',
      ],
    );
  });

  test('a modifier word that is the name is the name', () {
    expect(
      declared('''
final base = 1;
var late = 2;
const sealed = true;
int get = 3;
var set = 4;
void get2() {}
String set3(int x) => '';
'''),
      [
        'variable base',
        'variable late',
        'variable sealed',
        'variable get',
        'variable set',
        'function get2',
        'function set3',
      ],
    );
  });

  test('skips comments, strings and bodies', () {
    expect(
      declared(r"""
// class Comment {}
/// class Doc {}
/* class Block {} /* nested */ class StillBlock {} */
const a = 'class Single {}', b = "}";
const c = r'class Raw \';
const d = '''
class Triple {
''';
const e = r'''
} class RawTriple {
''';
final f = 'x ${{'class': '}'}['class']} class Interpolated {';
class Outer {
  static const inner = 1;
  void method() {
    var local = '{';
  }
  class2() {}
}
void g() {
  int local() => 1;
  final s = '}';
  if (true) {}
}
final h = () {
  return 1;
};
final i = {1: 2}..remove(1);
int j() => {1: 2}[1]!;
class K {}
"""),
      [
        'variable a',
        'variable b',
        'variable c',
        'variable d',
        'variable e',
        'variable f',
        'class Outer',
        'function g',
        'variable h',
        'variable i',
        'function j',
        'class K',
      ],
    );
  });

  test('skips annotations, even with braces and strings in them', () {
    expect(
      declared('''
@immutable
class A {}
@JsonSerializable(explicitToJson: true, name: '}')
class B {}
@Deprecated('use C') @pragma('vm:entry-point')
void c() {}
@foo.Bar({1: 2})
final d = 1;
@Meta<int>()
typedef E = int;
'''),
      ['class A', 'class B', 'function c', 'variable d', 'typedef E'],
    );
  });

  test('skips private names, unnamed extensions and directives', () {
    expect(
      declared('''
library my.lib;
import 'a.dart' show A;
export 'b.dart' hide B;
part 'c.g.dart';
class _Private {}
void _helper() {}
final _a = 1, b = 2;
extension on int {}
extension<T> on List<T> {}
extension type on String {}
'''),
      // The last is an extension named `type`, as Dart 2 allowed.
      ['variable b', 'extension type'],
    );
  });

  test('a #! script line is no code, and a directive declares nothing', () {
    for (final directive in [
      "import 'package:args/args.dart' show ArgParser;",
      "import 'package:path/path.dart' as p;",
      "import 'dart:io';",
      'library;',
    ]) {
      expect(declared('#!/usr/bin/env dart\n$directive\nvoid main() {}\n'),
          ['function main'],
          reason: directive);
    }
  });

  test('a name declared twice is read once: a getter and its setter', () {
    expect(declared('int get a => 1;\nset a(int v) {}\n'), ['getter a']);
  });

  test('gives the line of the name', () {
    final declarations = topLevelDeclarations([
      '/// A user.',
      '@immutable',
      'class',
      '    User {',
      '  final String name;',
      '}',
      '',
      'final a = 1,',
      '    b = 2;',
    ]).declarations;

    expect([for (final d in declarations) (d.name, d.line)],
        [('User', 4), ('a', 8), ('b', 9)]);
  });

  test('says a part is one, and still reads its names', () {
    for (final header in [
      "part of 'user.dart';",
      'part of my.lib;',
      'part /* x */ of "user.dart";',
    ]) {
      final read = topLevelDeclarations(
          [header, '', 'class _\$User {}', 'class UserDto {}']);
      expect(read.isPart, isTrue, reason: header);
      expect(read.declarations.single.name, 'UserDto');
    }
    expect(topLevelDeclarations(["part 'user.g.dart';"]).isPart, isFalse);
  });

  test('an empty or unfinished file declares nothing it does not end', () {
    expect(declared(''), isEmpty);
    expect(declared('class'), isEmpty);
    expect(declared('class A {'), ['class A']);
    expect(declared('void f('), isEmpty);
  });

  group('directiveHead', () {
    test('stops at the last directive, and tells a part from a library', () {
      final lines = [
        '// Copyright',
        "import 'a.dart';",
        "export 'b.dart'",
        '    show B;',
        "part 'c.dart';",
        '',
        'class A {}',
        "export 'late.dart';",
      ];

      final head = directiveHead(lines);
      expect(head.lines, lines.sublist(0, 5));
      expect(head.isPart, isFalse);
      expect(partUris(head.lines), partUris(lines));
      expect(exportUris(head.lines, 'B'), exportUris(lines, 'B'));

      expect(directiveHead(["part of 'a.dart';", 'class A {}']).isPart, isTrue);
      expect(directiveHead(['part of lib.a;']).isPart, isTrue);
      expect(directiveHead(['class A {}']).lines, isEmpty);
    });
  });

  group('mentions (#309)', () {
    final lines = r'''
#!/usr/bin/env User
import 'user.dart' show User;
/* User */ User a = User(); // User
UserCard b; MyUser c; $User d; User$ e;
var f = 'User $User ${g(User)} \$User $UserX';
var g = r'$User' """
User ${{'k': User}}
""";
var h = x.User; var i = [...User]; var j = m.User; var k = m
    .User; var l = n.m.User;
'''
        .split('\n');

    test('reads code only, bare, never a member', () {
      expect(mentions(lines, 'User', {null}), [3, 5, 7, 9]);
      expect(mentions(lines, 'User', {}), isEmpty);
    });

    test('reads the name behind a prefix', () {
      expect(mentions(lines, 'User', {'m'}), [9, 10]);
    });

    test('reads the code after a directive on its line', () {
      expect(mentions(["import 'User.dart'; User a;"], 'User', {null}), [1]);
      expect(mentions(["import 'a.dart' show User;"], 'User', {null}), isEmpty);
    });
  });

  test('directivesGiving gives what lets the name through (#309)', () {
    final giving = directivesGiving(
        '''
import 'a.dart';
import 'b.dart' hide User;
import 'c.dart' show Other;
import 'd.dart'
    if (dart.library.io) 'e.dart'
    deferred as m
    show Other, /* User */
        User;
export 'f.dart' show User;
part 'g.dart';
'''
            .split('\n'),
        'User');

    expect([
      for (final d in giving) (d.uris.join(' '), d.isExport, d.prefix)
    ], [
      ('a.dart', false, null),
      ('d.dart e.dart', false, 'm'),
      ('f.dart', true, null),
    ]);
    expect([
      for (final d in giving) d.lines
    ], [
      isEmpty,
      [8],
      [9],
    ]);
  });

  group('exportUris', () {
    test('the exports that pass a name on', () {
      final lines = [
        "export 'a.dart';",
        "export 'b.dart' show User, Session;",
        "export 'c.dart' show Session;",
        "export 'd.dart' hide User;",
        "export 'e.dart' hide Session;",
        "export 'f.dart' show User hide User;",
        "export 'g.dart' if (dart.library.io) 'h.dart' show User;",
        "// export 'i.dart';",
        "import 'j.dart';",
      ];

      expect(exportUris(lines, 'User'),
          ['a.dart', 'b.dart', 'e.dart', 'g.dart', 'h.dart']);
    });
  });
}
