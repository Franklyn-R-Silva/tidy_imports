// Dart imports:
import 'dart:convert';

// Package imports:
import 'package:test/test.dart';

// Project imports:
import 'package:tidy_imports/src/config.dart';
import 'package:tidy_imports/src/dependencies.dart';
import 'package:tidy_imports/src/graph.dart';
import 'package:tidy_imports/src/graph_export.dart';
import 'package:tidy_imports/src/sort.dart';

void main() {
  group('resolveUri', () {
    test('maps the package to its own lib/', () {
      expect(
        resolveUri('package:app/src/foo.dart',
            from: 'lib/a.dart', packageName: 'app'),
        'lib/src/foo.dart',
      );
    });

    test('walks a relative path from the importing file', () {
      expect(
        resolveUri('../foo.dart',
            from: 'lib/src/p2/bar.dart', packageName: 'app'),
        'lib/src/foo.dart',
      );
    });

    test('resolves a sibling', () {
      expect(
        resolveUri('foo.dart', from: 'lib/src/bar.dart', packageName: 'app'),
        'lib/src/foo.dart',
      );
    });

    test('leaves dart: and other packages outside', () {
      expect(resolveUri('dart:io', from: 'lib/a.dart', packageName: 'app'),
          isNull);
      expect(
        resolveUri('package:http/http.dart',
            from: 'lib/a.dart', packageName: 'app'),
        isNull,
      );
    });

    test('refuses to climb above the project root', () {
      expect(
        resolveUri('../../../etc/passwd',
            from: 'bin/a.dart', packageName: 'app'),
        isNull,
      );
    });

    test('of two sub-packages with one name, takes the importing one', () {
      const packages = {
        'packages/a/example': 'example',
        'packages/b/example': 'example',
      };

      expect(
        resolveUri('package:example/src/helper.dart',
            from: 'packages/b/example/lib/main.dart',
            packageName: 'mono',
            packages: packages),
        'packages/b/example/lib/src/helper.dart',
        reason: 'the first match drew an edge into packages/a that no file '
            'declares, and called b\'s own helper dead',
      );
      expect(
        resolveUri('package:example/src/helper.dart',
            from: 'lib/app.dart', packageName: 'mono', packages: packages),
        'packages/a/example/lib/src/helper.dart',
        reason: 'from outside both, the first one still answers',
      );
    });

    test('a nested package named like the root reads its own lib/ (#199)', () {
      const packages = {'test/fixtures/app': 'app'};
      String? from(String file) => resolveUri('package:app/a.dart',
          from: file, packageName: 'app', packages: packages);

      expect(from('test/fixtures/app/lib/main.dart'),
          'test/fixtures/app/lib/a.dart');
      expect(from('bin/main.dart'), 'lib/a.dart');
      expect(
        rewriteForMoves(["import 'package:app/a.dart';"],
            file: 'test/fixtures/app/lib/main.dart',
            moves: {'lib/a.dart': 'lib/b.dart'},
            packageName: 'app',
            packages: packages),
        ["import 'package:app/a.dart';"],
        reason: "the fixture's own a.dart did not move",
      );
    });

    test(
        'a fixture named like the package it sits in reads its own lib/ (#211)',
        () {
      // The outer package first, as a walk that lists pubspec.yaml before
      // test/ finds them.
      const packages = {
        'packages/foo': 'foo',
        'packages/foo/test/fixtures/foo': 'foo',
      };
      String? from(String file) => resolveUri('package:foo/a.dart',
          from: file, packageName: 'app', packages: packages);

      expect(from('packages/foo/test/fixtures/foo/lib/main.dart'),
          'packages/foo/test/fixtures/foo/lib/a.dart');
      expect(from('packages/foo/lib/main.dart'), 'packages/foo/lib/a.dart');
      expect(from('lib/main.dart'), 'packages/foo/lib/a.dart');
      expect(
        rewriteForMoves(["import 'package:foo/a.dart';"],
            file: 'packages/foo/test/fixtures/foo/lib/main.dart',
            moves: {'packages/foo/lib/a.dart': 'packages/foo/lib/b.dart'},
            packageName: 'app',
            packages: packages),
        ["import 'package:foo/a.dart';"],
        reason: "the fixture's own a.dart did not move",
      );
    });

    test('importUri never writes a package: URI naming the other file (#250)',
        () {
      const packages = {'test/fixtures/app': 'app'};
      String? uri(String file, String target) =>
          importUri(file, target, packageName: 'app', packages: packages);

      // package:app is the root's lib/ here and the fixture's there.
      expect(uri('lib/main.dart', 'test/fixtures/app/lib/util.dart'),
          '../test/fixtures/app/lib/util.dart');
      expect(uri('test/fixtures/app/lib/main.dart', 'lib/util.dart'),
          '../../../../lib/util.dart');
      expect(uri('test/a_test.dart', 'lib/util.dart'), 'package:app/util.dart');
      expect(
          uri('test/fixtures/app/test/a_test.dart',
              'test/fixtures/app/lib/util.dart'),
          'package:app/util.dart');
    });

    test('importUri writes a quote and a dollar escaped, and reads them back',
        () {
      for (final (from, uri) in [
        ('lib/a.dart', 'it%27s/%24b.dart'),
        ('test/a_test.dart', 'package:app/it%27s/%24b.dart'),
      ]) {
        const target = r"lib/it's/$b.dart";
        expect(importUri(from, target, packageName: 'app'), uri);
        expect(resolveUri(uri, from: from, packageName: 'app'), target);
      }
    });

    test('importUri gives no URI from lib/ to a file outside every lib/ (#278)',
        () {
      String? uri(String file, String target) => importUri(file, target,
          packageName: 'app', packages: const {'packages/core': 'core'});

      // Resolved against package:app/billing/pay.dart, ../../tool/ stops at
      // lib/: it names lib/tool/token.dart (#342).
      expect(uri('lib/billing/pay.dart', 'tool/token.dart'), isNull);
      expect(
          uri('packages/core/lib/a.dart', 'packages/core/tool/t.dart'), isNull);
      expect(uri('test/a_test.dart', 'tool/token.dart'), '../tool/token.dart');
      expect(uri('bin/main.dart', 'tool/token.dart'), '../tool/token.dart');
    });
  });

  group('resolveUri edge cases', () {
    String? r(String uri, {String from = 'lib/a.dart'}) =>
        resolveUri(uri, from: from, packageName: 'app');

    test('a leading slash is relative to the package lib/', () {
      // FlutterFlow barrels are written this way, and Dart resolves them
      // against the importing package's root.
      expect(
          r('/features/b.dart', from: 'lib/index.dart'), 'lib/features/b.dart');
      expect(r('/b.dart', from: 'lib/src/deep/a.dart'), 'lib/b.dart');
    });

    test('a leading slash outside any lib/ has no root to resolve against', () {
      expect(r('/b.dart', from: 'test/a_test.dart'), isNull);
    });

    test('a leading slash resolves inside its own sub-package', () {
      expect(
        resolveUri('/b.dart',
            from: 'packages/core/lib/a.dart',
            packageName: 'app',
            packages: {'packages/core': 'core'}),
        'packages/core/lib/b.dart',
      );
    });

    test('dot and empty segments are ignored in both forms', () {
      expect(r('./b.dart'), 'lib/b.dart');
      expect(r('x//b.dart'), 'lib/x/b.dart');
      expect(r('package:app/./b.dart'), 'lib/b.dart');
    });

    test('a package whose name merely starts the same is not ours', () {
      expect(r('package:app_core/b.dart'), isNull);
    });

    test('climbing exactly to the root is nothing', () {
      expect(r('..', from: 'bin/a.dart'), isNull);
    });

    test('a relative uri under lib/ never climbs out of it (#342)', () {
      // As Dart resolves it against package:app/src/a.dart.
      expect(r('../../b.dart', from: 'lib/src/a.dart'), 'lib/b.dart');
      expect(r('../x/../../y.dart', from: 'lib/src/a.dart'), 'lib/y.dart');
      expect(r('/../b.dart', from: 'lib/src/a.dart'), 'lib/b.dart');
      expect(
        resolveUri('../../b.dart',
            from: 'packages/core/lib/a.dart',
            packageName: 'app',
            packages: {'packages/core': 'core'}),
        'packages/core/lib/b.dart',
      );
      expect(r('../../b.dart', from: 'test/src/a_test.dart'), 'b.dart',
          reason: 'outside every lib/, it climbs as written');
    });

    test('a package uri walks .. the same way a relative one does', () {
      expect(r('package:app/../x.dart'), 'x.dart');
    });

    test('resolves a sub-package through its directory', () {
      expect(
        resolveUri('package:core/b.dart',
            from: 'lib/a.dart',
            packageName: 'app',
            packages: {'packages/core': 'core'}),
        'packages/core/lib/b.dart',
      );
    });

    test('a percent-encoded uri is decoded, as Dart reads it (#344)', () {
      expect(r('src/my%20file.dart'), 'lib/src/my file.dart');
      expect(r('package:app/my%20file.dart'), 'lib/my file.dart');
      // A malformed escape, or one that is not UTF-8, is read as written.
      expect(r('my%zz.dart'), 'lib/my%zz.dart');
      expect(r('my%C3%28.dart'), 'lib/my%C3%28.dart');
    });
  });

  group('cycleWalk', () {
    test('follows edges that exist', () {
      final graph = ImportGraph.build({
        'lib/a.dart': ['c.dart'],
        'lib/b.dart': ['a.dart'],
        'lib/c.dart': ['b.dart'],
      }, 'app');

      final walk = graph.cycleWalk(graph.cycles().single);

      expect(walk, ['lib/a.dart', 'lib/c.dart', 'lib/b.dart']);
      for (var i = 0; i < walk.length; i++) {
        final next = walk[(i + 1) % walk.length];
        expect(graph.edges[walk[i]], contains(next),
            reason: '${walk[i]} must really import $next');
      }
    });

    test('takes the shortest way round a bigger group', () {
      final graph = ImportGraph.build({
        'lib/x.dart': ['y.dart', 'z.dart'],
        'lib/y.dart': ['x.dart'],
        'lib/z.dart': ['x.dart'],
      }, 'app');

      expect(
          graph.cycleWalk(graph.cycles().single), ['lib/x.dart', 'lib/y.dart']);
    });
  });

  group('unreachable', () {
    test('sees through a dead barrel', () {
      final graph = ImportGraph.build({
        'lib/main.dart': [],
        'lib/barrel.dart': ['inner.dart'],
        'lib/inner.dart': [],
      }, 'app');

      expect(graph.unreachable(roots: {'lib/main.dart'}),
          ['lib/barrel.dart', 'lib/inner.dart']);
    });

    test('reports a dead pair that only imports itself', () {
      final graph = ImportGraph.build({
        'lib/main.dart': [],
        'lib/p.dart': ['q.dart'],
        'lib/q.dart': ['p.dart'],
      }, 'app');

      expect(graph.unreachable(roots: {'lib/main.dart'}),
          ['lib/p.dart', 'lib/q.dart']);
    });

    test('a file outside lib/ is an entry point by nature', () {
      final graph = ImportGraph.build({
        'test/a_test.dart': ['package:app/only_tested.dart'],
        'lib/only_tested.dart': [],
      }, 'app');

      expect(graph.unreachable(roots: const {}), isEmpty);
    });

    test('knows the lib/ of a sub-package', () {
      final graph = ImportGraph.build(
          {
            'lib/main.dart': [],
            'packages/core/lib/core.dart': [],
            'packages/core/lib/src/dead.dart': [],
          },
          'app',
          packages: {'packages/core': 'core'});

      expect(libraryRoot('packages/core/lib/src/dead.dart', graph.packages),
          'packages/core/lib/');
      expect(
        graph.unreachable(
            roots: {'lib/main.dart', 'packages/core/lib/core.dart'}),
        ['packages/core/lib/src/dead.dart'],
      );
    });
  });

  test('reachable walks to any depth, and holds where it started', () {
    final graph = ImportGraph.build({
      'test/a_test.dart': ['package:app/a.dart'],
      'lib/a.dart': ['b.dart'],
      'lib/b.dart': ['a.dart'],
      'lib/c.dart': ['a.dart'],
    }, 'app');

    expect(graph.reachable(['test/a_test.dart']),
        {'test/a_test.dart', 'lib/a.dart', 'lib/b.dart'});
    expect(graph.reachable(const []), isEmpty);
  });

  group('a graph built by hand', () {
    test('treats a target that is not a node as a leaf', () {
      const graph = ImportGraph({
        'lib/a.dart': {'lib/missing.dart'},
      });

      expect(graph.cycles(), isEmpty);
    });
  });

  group('declaresMain', () {
    test('recognises the usual shapes', () {
      expect(declaresMain(['void main() {}']), isTrue);
      expect(declaresMain(['Future<void> main() async {}']), isTrue);
      expect(declaresMain(['main(List<String> args) {}']), isTrue);
      expect(declaresMain(['dynamic main() {}']), isTrue);
      expect(declaresMain(['Future main() async {}']), isTrue,
          reason: 'a raw Future is an entry point too; missing it called the '
              'file, and everything only it imports, dead');
      expect(declaresMain(['FutureOr main() {}']), isTrue);
    });

    test('ignores a main in a comment, a string, or a class', () {
      expect(declaresMain(['// void main() {}']), isFalse);
      expect(declaresMain(['/*', 'void main() {}', '*/']), isFalse);
      expect(declaresMain(['class A {', '  void main() {}', '}']), isFalse);
      expect(declaresMain(['void mainly() {}']), isFalse);
    });

    test('reads a top-level main at any indent, never one in a body (#189)',
        () {
      expect(declaresMain(['  void main() {}']), isTrue);
      expect(declaresMain(['\tFuture<void> main() async {}']), isTrue);
      expect(declaresMain(['class A {}', '  main() {}']), isTrue);
      expect(declaresMain(["const s = '{';", '  void main() {}']), isTrue,
          reason: 'a brace in a string opens nothing');
      expect(declaresMain(['class A {', 'void main() {}', '}']), isFalse);
      expect(declaresMain(['void run() {', '  main();', '}']), isFalse);
      expect(declaresMain(['final x = run(', '  main(),', ');']), isFalse);
      // A call `dart format` puts on a line of its own, at the top level.
      expect(declaresMain(['void run() =>', '    main();']), isFalse);
      expect(declaresMain(['final x = 1 +', '    main();']), isFalse);
      expect(declaresMain(['int get x => 1;', '  main() {}']), isTrue);
      expect(declaresMain(["@pragma('vm:entry-point')", 'main() {}']), isTrue);
    });

    test('reads a main on the line a /* */ closes on (#201)', () {
      expect(declaresMain(['/*', ' * Entry point.', ' */ void main() => a();']),
          isTrue);
      expect(declaresMain(['/* a /* nested */', '*/ main() {}']), isTrue);
      expect(declaresMain(['/* a', '  void main() {}', '*/']), isFalse);
      expect(declaresMain(['class A {', '/* a', '*/ void main() {}', '}']),
          isFalse);
      expect(declaresMain(["final s = '''", '*/ void main() {}', "''';"]),
          isFalse);
    });

    test('skips a file without the word main, and only such a file (#303)', () {
      expect(
          declaresMain([
            "import 'features/domain/user.dart';",
            'final a = MainAxisAlignment.start;',
            'void domain() {}',
          ]),
          isFalse);
      // A comment next to the word still leaves it a whole word.
      expect(declaresMain(['void/* entry */main() {}']), isTrue);
      expect(declaresMain(['/* x */main/* y */() {}']), isTrue);
      expect(declaresMain(["import 'domain.dart';", '', 'void main() {}']),
          isTrue);
    });

    test('reads a main after a /* */ on its own line (#218)', () {
      expect(declaresMain(['/* legacy */ void main() => a();']), isTrue);
      expect(declaresMain(['/* a */ /* b */ main() {}']), isTrue);
      expect(declaresMain(['void /* x */ main() {}']), isTrue);
      expect(declaresMain(['/* void main() {} */']), isFalse);
      expect(declaresMain(['void run() =>', '    /* x */ main();']), isFalse);
      expect(declaresMain(['class A {', '  /* x */ void main() {}', '}']),
          isFalse);
      // The mask turns a comment after the code into spaces; a bare main
      // under an annotation still starts at column 0 (#189).
      expect(declaresMain(['@pragma("vm:entry-point")', 'main() {} // why']),
          isTrue);
      expect(declaresMain(['@pragma("vm:entry-point")', 'main(/* x */) {}']),
          isTrue);
    });
  });

  group('cycles', () {
    test('finds a two-file cycle', () {
      final graph = ImportGraph.build({
        'lib/a.dart': ['b.dart'],
        'lib/b.dart': ['a.dart'],
        'lib/c.dart': [],
      }, 'app');

      expect(graph.cycles(), [
        ['lib/a.dart', 'lib/b.dart']
      ]);
    });

    test('finds a cycle that goes the long way round', () {
      final graph = ImportGraph.build({
        'lib/a.dart': ['b.dart'],
        'lib/b.dart': ['c.dart'],
        'lib/c.dart': ['a.dart'],
      }, 'app');

      expect(graph.cycles().single, hasLength(3));
    });

    test('a chain with no way back is not a cycle', () {
      final graph = ImportGraph.build({
        'lib/a.dart': ['b.dart'],
        'lib/b.dart': ['c.dart'],
        'lib/c.dart': [],
      }, 'app');

      expect(graph.cycles(), isEmpty);
    });

    test('a file importing itself is not reported as a cycle', () {
      final graph = ImportGraph.build({
        'lib/a.dart': ['a.dart'],
      }, 'app');

      expect(graph.cycles(), isEmpty);
    });

    test('reports two separate cycles separately', () {
      final graph = ImportGraph.build({
        'lib/a.dart': ['b.dart'],
        'lib/b.dart': ['a.dart'],
        'lib/x.dart': ['y.dart'],
        'lib/y.dart': ['x.dart'],
      }, 'app');

      expect(graph.cycles(), hasLength(2));
    });

    test('follows package: uris of the project itself', () {
      final graph = ImportGraph.build({
        'lib/a.dart': ['package:app/b.dart'],
        'lib/b.dart': ['package:app/a.dart'],
      }, 'app');

      expect(graph.cycles(), hasLength(1));
    });
  });

  test('directiveSources gives each directive its line and source (#305)', () {
    final sources = directiveSources([
      "part of 'parent.dart';",
      '',
      '// a note',
      "import 'a.dart' // why",
      "    if (dart.library.io) 'b.dart'",
      '    show A;',
      "/* old */ export 'c.dart'; part 'd.g.dart';",
    ]);

    expect([
      for (final d in sources) (d.line, d.source, d.uris.join(' ')),
    ], [
      (
        4,
        "import 'a.dart' if (dart.library.io) 'b.dart' show A;",
        'a.dart b.dart'
      ),
      (7, "export 'c.dart';", 'c.dart'),
      (7, "part 'd.g.dart';", 'd.g.dart'),
    ]);
  });

  group('cheapestCut', () {
    ImportCut? cut(Map<String, List<String>> sources,
        {int depth = 1, Set<String> generated = const {}}) {
      final graph = ImportGraph.build({
        for (final MapEntry(:key, :value) in sources.entries)
          key: directiveUris(value),
      }, 'app');
      return cheapestCut(graph, graph.cycles().single,
          featureDepth: depth,
          generated: generated,
          directivesOf: (path) => directiveSources(sources[path]!));
    }

    test('names the direction with the fewest directives, and their lines', () {
      final found = cut({
        'lib/cart/a.dart': [
          "import '../home/home.dart';",
          "export '../home/home.dart';",
        ],
        'lib/cart/b.dart': ["import '../home/home.dart';"],
        // In no cycle: nothing in home/ leads to it.
        'lib/cart/c.dart': ["import '../home/home.dart';"],
        'lib/home/home.dart': [
          '// Home.',
          "import 'dart:io';",
          '',
          "import 'package:app/cart/a.dart'",
          "    if (dart.library.io) 'package:app/cart/b.dart';",
        ],
      })!;

      expect((found.from, found.to, found.back), ('lib/home', 'lib/cart', 3));
      expect(found.directives, [(path: 'lib/home/home.dart', line: 4)]);
      expect(
          describeCut(found),
          'cheapest cut: lib/home → lib/cart '
          '(1 import, against 3 the other way)');
    });

    test('a ring of three features has no other way', () {
      final found = cut({
        'lib/a/a.dart': ["import '../b/b.dart';", "export '../b/b.dart';"],
        'lib/b/b.dart': ["import '../c/c.dart';"],
        'lib/c/c.dart': ["import '../a/a.dart';"],
      })!;

      expect(
          describeCut(found),
          'cheapest cut: lib/b → lib/c '
          '(1 import; a cycle can remain, run the report again)');
    });

    test('in a tie, is the import back up and not the public export', () {
      final found = cut({
        'lib/app.dart': ["export 'src/a.dart';"],
        'lib/src/a.dart': ["import 'package:app/app.dart';"],
      })!;

      expect((found.from, found.to, found.back), ('lib/src', 'lib', 1));
      expect(found.directives, [(path: 'lib/src/a.dart', line: 1)]);
    });

    test('is never a direction a generated file imports in', () {
      final sources = {
        'lib/di/di.config.dart': ["import '../cart/cart.dart';"],
        'lib/di/di.dart': ["import 'di.config.dart';"],
        'lib/cart/cart.dart': [
          "import '../di/di.dart';",
          "export '../di/di.dart';",
        ],
      };

      expect(cut(sources)?.from, 'lib/di');
      expect(
          cut(sources, generated: {'lib/di/di.config.dart'})?.from, 'lib/cart');
      expect(
          cut(sources,
              generated: {'lib/di/di.config.dart', 'lib/cart/cart.dart'}),
          isNull);
    });

    test('is null inside one feature, at the depth asked', () {
      final sources = {
        'lib/features/a/a.dart': ["import '../b/b.dart';"],
        'lib/features/b/b.dart': ["import '../a/a.dart';"],
      };

      expect(cut(sources), isNull);
      expect(cut(sources, depth: 2)?.from, 'lib/features/a');
    });
  });

  group('directiveUris', () {
    test('reads import, export and part', () {
      final uris = directiveUris([
        "import 'dart:io';",
        "export 'src/foo.dart';",
        "part 'model.g.dart';",
        '',
        'void main() {}',
      ]);

      expect(uris, ['dart:io', 'src/foo.dart', 'model.g.dart']);
    });

    test('reads a directive with no space before its quote (#345)', () {
      expect(
        directiveUris(
            ["import'dart:io';", 'export"a.dart";', "part'b.g.dart';"]),
        ['dart:io', 'a.dart', 'b.g.dart'],
      );
    });

    test('skips `part of`, which points the other way', () {
      expect(directiveUris(["part of 'parent.dart';"]), isEmpty);
    });

    test('skips `part of` whatever whitespace splits it (#118)', () {
      expect(directiveUris(["part  of 'parent.dart';"]), isEmpty);
      expect(directiveUris(["part\tof 'parent.dart';"]), isEmpty);
      expect(directiveUris(['part', "of 'parent.dart';"]), isEmpty);
    });

    test('skips `part of` with a comment between its words (#158)', () {
      expect(directiveUris(["part /* owner */ of 'parent.dart';"]), isEmpty);
      expect(directiveUris(['part // owner', "of 'parent.dart';"]), isEmpty);
      expect(directiveUris(["part /* of */ 'child.dart';"]), ['child.dart']);
    });

    test('does not read a directive out of a block comment', () {
      final uris = directiveUris([
        "import 'real.dart';",
        '/*',
        "import 'commented_out.dart';",
        '*/',
      ]);

      expect(uris, ['real.dart']);
    });

    test('reads every target of a conditional directive', () {
      final uris = directiveUris([
        "import 'stub.dart'",
        "    if (dart.library.io) 'io.dart'",
        "    if (dart.library.html) 'web.dart';",
      ]);

      expect(uris, ['stub.dart', 'io.dart', 'web.dart']);
    });

    test('reads a uri on the line after the keyword', () {
      expect(directiveUris(['import', "    'src/a.dart';"]), ['src/a.dart']);
    });

    test('reads two directives on one line', () {
      expect(
        directiveUris(["import 'a.dart'; import 'b.dart';"]),
        ['a.dart', 'b.dart'],
      );
    });

    test('does not read a quoted path out of a trailing comment', () {
      expect(
        directiveUris(["import 'a.dart'; // see 'b.dart'"]),
        ['a.dart'],
      );
    });

    test('survives a show clause longer than the old 24-line bound', () {
      final uris = directiveUris([
        "export 'src/big.dart'",
        '    show',
        for (var i = 1; i <= 30; i++) '        A$i,',
        '        Z;',
      ]);

      expect(uris, ['src/big.dart']);
    });

    test('gives up on a directive that runs into the next one', () {
      final uris = directiveUris([
        "import 'broken.dart'",
        "import 'fine.dart';",
      ]);

      expect(uris, ['fine.dart']);
    });

    test('reads an indented directive, or one behind a comment (#148)', () {
      expect(
        directiveUris([
          "  import 'a.dart';",
          "\texport 'b.dart';",
          "/* legacy */ part 'c.dart';",
          "  part of 'd.dart';",
          '  import',
          "      'e.dart';",
        ]),
        ['a.dart', 'b.dart', 'c.dart', 'e.dart'],
      );
    });

    test('does not read a directive out of a string', () {
      const tq = "'''";
      final uris = directiveUris([
        "import 'real.dart';",
        'void main() {',
        '  const s = $tq',
        "import 'inside_string.dart';",
        '$tq;',
        '}',
      ]);

      expect(uris, ['real.dart']);
    });

    test('reads a uri written as adjacent strings as one (#336)', () {
      expect(
        directiveUris([
          "import 'src/' 'b.dart';",
          "import 'c/' /* d */ 'd.dart';",
          "export 'e/'",
          '    "e.dart";',
          "import r'f/' r'f.dart';",
        ]),
        ['src/b.dart', 'c/d.dart', 'e/e.dart', 'f/f.dart'],
      );
    });
  });

  group('rewriteForMoves, one move (#106)', () {
    List<String> move(
      List<String> lines, {
      required String file,
      String from = 'lib/auth/user.dart',
      String to = 'lib/core/user.dart',
      Map<String, String> packages = const {},
    }) =>
        rewriteForMoves(lines,
            file: file,
            moves: {from: to},
            packageName: 'app',
            packages: packages);

    test('rewrites a uri written as adjacent strings as one (#336)', () {
      expect(
        move([
          "import 'auth/' 'user.dart';",
          "import 'package:app/auth/'",
          "    'user.dart' as u; // why",
          "export 'auth/' // the folder",
          "    'user.dart' show User;",
          '',
          'void main() {}',
        ], file: 'lib/main.dart'),
        [
          "import 'core/user.dart';",
          "import 'package:app/core/user.dart' as u; // why",
          "export 'core/user.dart' // the folder",
          '     show User;',
          '',
          'void main() {}',
        ],
      );
    });

    test('an importer keeps the form each URI was written in', () {
      expect(
        move([
          "import 'user.dart' show User; // was 'user.dart'",
          "import 'package:app/auth/user.dart' as u;",
          "export './user.dart';",
          "import 'session.dart';",
          "import 'package:http/http.dart';",
          "import 'dart:io';",
          "/* import 'user.dart'; */",
        ], file: 'lib/auth/login.dart'),
        [
          "import '../core/user.dart' show User; // was 'user.dart'",
          "import 'package:app/core/user.dart' as u;",
          "export '../core/user.dart';",
          "import 'session.dart';",
          "import 'package:http/http.dart';",
          "import 'dart:io';",
          "/* import 'user.dart'; */",
        ],
      );
    });

    test('rewrites an indented import in place (#148)', () {
      expect(
        move([
          "  import 'user.dart';",
          "/* legacy */ export 'user.dart';",
        ], file: 'lib/auth/login.dart'),
        [
          "  import '../core/user.dart';",
          "/* legacy */ export '../core/user.dart';",
        ],
      );
    });

    test('rewrites a directive on the line a /* */ closes on (#197)', () {
      final lines = [
        "/* it's legacy",
        " * 'user.dart' /* nested */",
        "*/ import 'user.dart'; // 'user.dart'",
        '/*',
        "*/ part of 'user.dart';",
      ];
      expect(move(lines, file: 'lib/auth/login.dart'), [
        "/* it's legacy",
        " * 'user.dart' /* nested */",
        "*/ import '../core/user.dart'; // 'user.dart'",
        '/*',
        "*/ part of '../core/user.dart';",
      ]);
      expect(directiveUris(lines), ['user.dart']);
    });

    test('rewrites a directive with code after it on its line (#256)', () {
      expect(
        move([
          "import 'user.dart'; import 'user.dart' as u; void main() => "
              "print('user.dart');",
          "import 'user.dart' as v; class X {}",
        ], file: 'lib/auth/login.dart'),
        [
          "import '../core/user.dart'; import '../core/user.dart' as u; "
              "void main() => print('user.dart');",
          "import '../core/user.dart' as v; class X {}",
        ],
      );
    });

    test('a file outside lib/ reaches lib/ by package:, never ../lib/ (#145)',
        () {
      expect(
        move(["import 'helpers/fakes.dart';"],
            file: 'test/model_test.dart',
            from: 'test/helpers/fakes.dart',
            to: 'lib/src/testing/fakes.dart'),
        ["import 'package:app/src/testing/fakes.dart';"],
      );
      expect(
        move(["import 'model.dart';", "import '../../test/util.dart';"],
            file: 'lib/src/fake.dart',
            from: 'lib/src/fake.dart',
            to: 'test/fake.dart'),
        [
          "import 'package:app/src/model.dart';",
          "import 'package:app/test/util.dart';",
        ],
        reason: "from lib/, Dart stops `..` at lib/: it named lib/test/ (#342)",
      );
    });

    test('rewrites a raw-string URI and keeps its r (#202)', () {
      expect(
        move([
          "import r'user.dart';",
          r"export 'stub.dart' if (dart.library.io) r'package:app/auth/user.dart';",
        ], file: 'lib/auth/login.dart'),
        [
          "import r'../core/user.dart';",
          r"export 'stub.dart' if (dart.library.io) r'package:app/core/user.dart';",
        ],
      );
      expect(
        move(["part r'user.g.dart';"],
            file: 'lib/auth/user.dart',
            from: 'lib/auth/user.dart',
            to: 'lib/core/user.dart'),
        ["part r'../auth/user.g.dart';"],
        reason: "the moved file's own raw URIs follow it",
      );
    });

    test('the moved file re-aims a URI that climbs above the project (#146)',
        () {
      expect(
        move([
          "import '../../b/test/shared.dart';",
          "import '../../../outside.dart';",
        ],
            file: 'test/x_test.dart',
            from: 'test/x_test.dart',
            to: 'test/unit/x_test.dart'),
        [
          "import '../../../b/test/shared.dart';",
          "import '../../../../outside.dart';",
        ],
      );
      expect(
        move(["import '../../b/test/shared.dart';"],
            file: 'test/y_test.dart',
            from: 'test/x_test.dart',
            to: 'test/unit/x_test.dart'),
        ["import '../../b/test/shared.dart';"],
        reason: 'a file that stays where it is keeps it',
      );
    });

    test('every target of a conditional import, and a part of', () {
      expect(
        move([
          "import 'auth/stub.dart'",
          "    if (dart.library.io) 'auth/user.dart'",
          "    if (dart.library.js_interop == 'true') 'auth/user.dart';",
        ], file: 'lib/main.dart'),
        [
          "import 'auth/stub.dart'",
          "    if (dart.library.io) 'core/user.dart'",
          "    if (dart.library.js_interop == 'true') 'core/user.dart';",
        ],
      );
      expect(
        move(["part of 'user.dart';\r", '', 'class X {}'],
            file: 'lib/auth/user.g.dart'),
        ["part of '../core/user.dart';\r", '', 'class X {}'],
      );
    });

    test('the moved file still reaches what it reached', () {
      expect(
        move([
          "import '../shared/json.dart';",
          "import 'session.dart';",
          "import 'package:app/shared/log.dart';",
          "import '/shared/root.dart';",
          "import 'dart:io';",
          "import 'stub.dart' if (dart.library.io == 'true') 'io.dart';",
          "part 'user.g.dart';",
        ], file: 'lib/auth/user.dart', to: 'lib/shared/user.dart'),
        [
          "import 'json.dart';",
          "import '../auth/session.dart';",
          "import 'package:app/shared/log.dart';",
          "import '/shared/root.dart';",
          "import 'dart:io';",
          "import '../auth/stub.dart' if (dart.library.io == 'true') "
              "'../auth/io.dart';",
          "part '../auth/user.g.dart';",
        ],
      );
      expect(
        move(["part of 'user.dart';"],
            file: 'lib/auth/user.g.dart',
            from: 'lib/auth/user.g.dart',
            to: 'lib/core/user.g.dart'),
        ["part of '../auth/user.dart';"],
      );
    });

    test('a package boundary is crossed with package:', () {
      const packages = {'packages/core': 'core'};
      // Into a sub-package: a relative path would name the library twice.
      expect(
        move(["import 'auth/user.dart';"],
            file: 'lib/main.dart',
            to: 'packages/core/lib/user.dart',
            packages: packages),
        ["import 'package:core/user.dart';"],
      );
      // The moved file, now in that package, reaches back with package:.
      expect(
        move(["import '../shared/json.dart';"],
            file: 'lib/auth/user.dart',
            to: 'packages/core/lib/user.dart',
            packages: packages),
        ["import 'package:app/shared/json.dart';"],
      );
      // Out of every lib/, package: has nothing to name it by.
      expect(
        move(["import 'package:app/auth/user.dart';"],
            file: 'test/user_test.dart', to: 'test/fakes/user.dart'),
        ["import 'fakes/user.dart';"],
      );
    });

    test('a URI no import can replace goes to unreachable (#278)', () {
      final lost = <String>[];
      List<String> rewrite(
              List<String> lines, String file, Map<String, String> moves) =>
          rewriteForMoves(lines,
              file: file,
              moves: moves,
              packageName: 'app',
              unreachable: lost.add);

      // An importer under lib/ of a file moved out of every lib/.
      expect(
          rewrite(["import '../auth/token.dart';"], 'lib/billing/pay.dart',
              {'lib/auth/token.dart': 'tool/token.dart'}),
          ["import '../auth/token.dart';"]);
      // A file moved under lib/, with a URI that climbs above the project.
      expect(
          rewrite(["import '../../b/test/shared.dart';"], 'test/x_test.dart',
              {'test/x_test.dart': 'lib/x.dart'}),
          ["import '../../b/test/shared.dart';"]);
      expect(lost, ['tool/token.dart', '../b/test/shared.dart']);
      // From lib/, `..` stops at lib/ (#342): it names lib/tool/env.dart
      // before the move and after it.
      expect(
          rewrite(["import '../tool/env.dart';"], 'lib/main.dart',
              {'lib/main.dart': 'lib/app/main.dart'}),
          ["import '../tool/env.dart';"]);
      expect(lost, hasLength(2));
    });

    test('a folder moves a path under it that is not there yet (#280)', () {
      expect(
        rewriteForMoves(
            [
              "import '../core/json.dart';",
              "part 'user.g.dart';",
            ],
            file: 'lib/auth/user.dart',
            moves: {
              'lib/auth/user.dart': 'lib/account/user.dart',
              'lib/auth': 'lib/account',
            },
            packageName: 'app'),
        ["import '../core/json.dart';", "part 'user.g.dart';"],
      );
      expect(
        rewriteForMoves(["import 'auth/deep/gone.dart';"],
            file: 'lib/main.dart',
            moves: {'lib/auth': 'lib/account'},
            packageName: 'app'),
        ["import 'account/deep/gone.dart';"],
      );
    });
  });

  group('metrics', () {
    // lib/features/auth and lib/features/home both lean on lib/core; home
    // also reaches into auth. test/ imports home, which counts as fan-in but
    // takes no part in feature coupling.
    final graph = ImportGraph.build(
      {
        'lib/core/theme.dart': [],
        'lib/core/api.dart': ['theme.dart'],
        'lib/features/auth/login.dart': [
          'package:app/core/api.dart',
          'package:app/core/theme.dart',
        ],
        'lib/features/home/home.dart': [
          'package:app/core/theme.dart',
          '../auth/login.dart',
        ],
        'lib/src/util.dart': [],
        'lib/main.dart': ['features/home/home.dart', 'src/util.dart'],
        'test/home_test.dart': ['package:app/features/home/home.dart'],
      },
      'app',
    );

    test('fan-in counts every importer, tests included', () {
      final fanIn = graph.fanIn();

      expect(fanIn['lib/core/theme.dart'], 3);
      expect(fanIn['lib/features/home/home.dart'], 2);
      expect(fanIn['lib/main.dart'], 0);
    });

    test('fan-out counts distinct project imports', () {
      expect(graph.fanOut()['lib/features/auth/login.dart'], 2);
      expect(graph.fanOut()['lib/core/theme.dart'], 0);
    });

    test('featureOf cuts the path under lib/ to the depth', () {
      expect(
        graph.featureOf('lib/features/auth/login.dart', 1),
        'lib/features',
      );
      expect(
        graph.featureOf('lib/features/auth/login.dart', 2),
        'lib/features/auth',
      );
      expect(graph.featureOf('lib/main.dart', 1), 'lib');
      expect(graph.featureOf('test/home_test.dart', 1), isNull);
    });

    test('featureOf looks through lib/src/', () {
      expect(graph.featureOf('lib/src/auth/x.dart', 1), 'lib/src/auth');
      expect(graph.featureOf('lib/src/util.dart', 1), 'lib/src');
    });

    test('featureOf names a sub-package feature by its real path', () {
      const monorepo = ImportGraph(
        {'packages/core/lib/net/http.dart': {}},
        packages: {'': 'app', 'packages/core': 'core'},
      );

      expect(
        monorepo.featureOf('packages/core/lib/net/http.dart', 1),
        'packages/core/lib/net',
      );
    });

    test('features count crossing imports as afferent and efferent', () {
      final features = {for (final f in graph.features(2)) f.name: f};

      final core = features['lib/core']!;
      expect(core.files, 2);
      expect(core.afferent, 3, reason: 'auth twice, home once');
      expect(core.efferent, 0);
      expect(core.instability, 0);

      final home = features['lib/features/home']!;
      expect(home.afferent, 1, reason: 'main; the test is not a feature');
      expect(home.efferent, 2);
      expect(home.instability, closeTo(2 / 3, 1e-9));
    });

    test('a feature with no crossing edge has no instability', () {
      const lonely = ImportGraph({'lib/a/x.dart': {}});

      expect(lonely.features(1).single.instability, isNull);
    });

    test('coupling lists feature pairs, heaviest first', () {
      final pairs = graph.coupling(2);

      expect(pairs.first.from, 'lib/features/auth');
      expect(pairs.first.to, 'lib/core');
      expect(pairs.first.edges, 2);
      expect(
        pairs.map((p) => '${p.from}>${p.to}'),
        containsAll([
          'lib/features/home>lib/core',
          'lib/features/home>lib/features/auth',
          'lib>lib/features/home',
          'lib>lib/src',
        ]),
      );
    });
  });

  group('forbidden', () {
    final graph = ImportGraph.build(
      {
        'lib/features/auth/login.dart': [
          '../home/home.dart',
          'session.dart',
          '../../core/api.dart',
        ],
        'lib/features/auth/session.dart': [],
        'lib/features/home/home.dart': ['../auth/login.dart'],
        'lib/core/api.dart': [],
        'test/login_test.dart': ['package:app/features/home/home.dart'],
      },
      'app',
    );

    test('lists every edge from a `from` file to a `to` file', () {
      expect(
        graph.forbidden([
          (RegExp('^/lib/features/auth/'), RegExp('^/lib/features/(?!auth/)')),
        ]),
        [('lib/features/auth/login.dart', 'lib/features/home/home.dart')],
      );
    });

    test('reads the path with a leading slash, as ignored_files does', () {
      expect(
        graph.forbidden([(RegExp('^/test/'), RegExp('^/lib/'))]),
        [('test/login_test.dart', 'lib/features/home/home.dart')],
      );
    });

    test('lists an edge two rules forbid once, in path order', () {
      expect(
        graph.forbidden([
          (RegExp('/features/'), RegExp('/home/')),
          (RegExp('/features/'), RegExp('/features/')),
        ]),
        [
          ('lib/features/auth/login.dart', 'lib/features/auth/session.dart'),
          ('lib/features/auth/login.dart', 'lib/features/home/home.dart'),
          ('lib/features/home/home.dart', 'lib/features/auth/login.dart'),
        ],
      );
    });

    test('forbids nothing without a rule', () {
      expect(graph.forbidden(const []), isEmpty);
    });

    test('takes a ForbiddenImport compiled', () {
      expect(
        graph.forbidden([const ForbiddenImport('^/test/', '^/lib/').compile()]),
        [('test/login_test.dart', 'lib/features/home/home.dart')],
      );
      expect(
        () => const ForbiddenImport('(', '^/lib/').compile(),
        throwsA(isA<FormatException>().having((e) => e.message, 'message',
            startsWith('invalid forbidden_imports pattern "("'))),
      );
    });
  });

  test('importers is the reverse of the edges', () {
    const graph = ImportGraph({
      'a': {'b', 'c'},
      'b': {'c'},
      'c': {},
    });

    expect(graph.importers, {
      'b': {'a'},
      'c': {'a', 'b'},
    });
  });

  group('exports', () {
    final graph = ImportGraph.build(
      {
        'lib/a/x.dart': ['../b/y.dart'],
        'lib/b/y.dart': ['../a/x.dart', 'z.dart'],
        'lib/b/z.dart': [],
        'lib/dead.dart': [],
      },
      'app',
    );
    final nodes = graph.edges.keys;

    test('Mermaid boxes features, reds cycles and dashes dead files', () {
      expect(
        toMermaid(graph, nodes: nodes, unreachable: {'lib/dead.dart'}),
        'flowchart LR\n'
        '  subgraph f0["lib"]\n'
        '    n3["dead.dart"]\n'
        '  end\n'
        '  subgraph f1["lib/a"]\n'
        '    n0["x.dart"]\n'
        '  end\n'
        '  subgraph f2["lib/b"]\n'
        '    n1["y.dart"]\n'
        '    n2["z.dart"]\n'
        '  end\n'
        '  n0 --> n1\n'
        '  n1 --> n0\n'
        '  n1 --> n2\n'
        '  linkStyle 0,1 stroke:#d33,stroke-width:2px\n'
        '  classDef dead stroke-dasharray:4 4,color:#888\n'
        '  class n3 dead\n',
      );
    });

    test('Mermaid draws only the nodes asked for, and their edges', () {
      final drawn = toMermaid(graph, nodes: ['lib/b/y.dart', 'lib/b/z.dart']);

      expect(drawn, contains('n0 --> n1'));
      expect(drawn, isNot(contains('x.dart')));
      expect(drawnEdges(graph, ['lib/b/y.dart', 'lib/b/z.dart']), 1);
    });

    test('Mermaid escapes a quote in a label', () {
      const quoted = ImportGraph({'lib/say "hi".dart': {}});

      expect(
        toMermaid(quoted, nodes: quoted.edges.keys),
        contains('["say #quot;hi#quot;.dart"]'),
      );
    });

    test('DOT clusters features and colours cycle edges', () {
      final dot = toDot(graph, nodes: nodes, unreachable: {'lib/dead.dart'});

      expect(dot, startsWith('digraph imports {\n  rankdir=LR;\n'));
      expect(dot, contains('subgraph "cluster_2" {\n    label="lib/b";\n'));
      expect(
        dot,
        contains(
          '"lib/a/x.dart" -> "lib/b/y.dart" [color="#dd3333", penwidth=2];',
        ),
      );
      expect(dot, contains('"lib/b/y.dart" -> "lib/b/z.dart";'));
      expect(
        dot,
        contains('"lib/dead.dart" [label="dead.dart", '
            'style="rounded,dashed", fontcolor="#888888"];'),
      );
      expect(dot.trimRight(), endsWith('}'));
    });

    test('a forbidden edge is red in Mermaid and DOT', () {
      const forbidden = {('lib/b/y.dart', 'lib/b/z.dart')};

      expect(
        toMermaid(graph, nodes: nodes, forbidden: forbidden),
        contains('  linkStyle 0,1,2 stroke:#d33,stroke-width:2px\n'),
        reason: 'the cycle x <-> y, and y -> z',
      );
      expect(
        toDot(graph, nodes: nodes, forbidden: forbidden),
        contains(
          '"lib/b/y.dart" -> "lib/b/z.dart" [color="#dd3333", penwidth=2];',
        ),
      );
    });

    test('DOT escapes quotes and backslashes', () {
      const odd = ImportGraph({r'lib/a"b\c.dart': {}});

      expect(
        toDot(odd, nodes: odd.edges.keys),
        contains(r'"lib/a\"b\\c.dart"'),
      );
    });

    test('JSON carries files, cycles, metrics and a schema version', () {
      final report = jsonDecode(
        jsonEncode(
          reportJson(
            graph,
            packageName: 'app',
            files: nodes,
            cycles: graph.cycles(),
            unreachable: ['lib/dead.dart'],
          ),
        ),
      ) as Map<String, Object?>;

      expect(report['schemaVersion'], reportSchemaVersion);
      expect(report['package'], 'app');
      expect(report['cycles'], [
        ['lib/a/x.dart', 'lib/b/y.dart'],
      ]);
      // Not [null], which would say the cycle has no cut.
      expect(report.containsKey('cuts'), isFalse);
      expect(report['unreachable'], ['lib/dead.dart']);
      expect(report.containsKey('dependencies'), isFalse);

      final files = (report['files'] as List).cast<Map<String, Object?>>();
      final y = files.firstWhere((f) => f['path'] == 'lib/b/y.dart');
      expect(y['imports'], ['lib/a/x.dart', 'lib/b/z.dart']);
      expect(y['importedBy'], 1);
      expect(y['feature'], 'lib/b');
      expect(y['cycle'], 0);
      expect(
        files.firstWhere((f) => f['path'] == 'lib/b/z.dart')['cycle'],
        isNull,
      );

      final metrics = report['metrics'] as Map<String, Object?>;
      expect(
        (metrics['mostImported'] as List).first,
        {'path': 'lib/a/x.dart', 'count': 1},
      );
      expect(metrics['features'] as List, hasLength(3));
    });

    test('JSON counts its lists in summary (#314)', () {
      final report = reportJson(
        graph,
        packageName: 'app',
        files: nodes,
        cycles: graph.cycles(),
        unreachable: ['lib/dead.dart'],
        forbidden: [
          ('lib/b/y.dart', 'lib/b/z.dart'),
          ('lib/a/x.dart', 'lib/b/y.dart'),
        ],
        dependencies: const DependencyAudit([
          'intl'
        ], {
          'mocktail': ['lib/a/x.dart', 'lib/b/z.dart'],
        }).toJson(),
      );

      expect(report['summary'], {
        'files': nodes.length,
        'cycles': 1,
        'unreachable': 1,
        'forbidden': 2,
        'devOnly': 1,
      });
    });

    group('the short form (#435)', () {
      List<String> paths(int count) => [
            for (var i = 0; i < count; i++) 'lib/$i.dart',
          ];
      // Not a pattern: `features` and `coupling` are of the whole package.
      const rest = '"full": true in import_report, or --report --format=json '
          'without --short, lists them all';

      test('leaves out files, and says what a cut list left out beside it', () {
        final short = shortReport({
          'summary': {'files': 21},
          'files': paths(21),
          'unreachable': paths(shortReportLimit),
          'untested': paths(shortReportLimit + 1),
          'dependencies': {
            'devOnly': [
              {'package': 'mocktail', 'files': paths(30)},
            ],
          },
        });

        // Right after its list; a list that fits says nothing.
        expect(short.keys, [
          'summary',
          'unreachable',
          'untested',
          'untestedLeftOut',
          'dependencies',
        ]);
        expect(short['unreachable'], paths(20));
        expect(short['untested'], paths(20));
        expect(
            short['untestedLeftOut'], {'shown': 20, 'total': 21, 'rest': rest});
        // A list inside an entry of another, its own `files` included.
        expect(short['dependencies'], {
          'devOnly': [
            {
              'package': 'mocktail',
              'files': paths(20),
              'filesLeftOut': {'shown': 20, 'total': 30, 'rest': rest},
            },
          ],
        });
      });

      test('cuts a group of cycles, with how many files it has', () {
        final short = shortReport({
          'cycles': [
            paths(500),
            paths(2),
          ],
          'cuts': [null, null],
        });

        expect(short['cycles'], [paths(20), paths(2)]);
        expect(short['cyclesLeftOut'], {
          'shown': 2,
          'total': 2,
          'sizes': [500, 2],
          'rest': allOf(startsWith(rest), contains('keeps the whole group')),
        });
        expect(short['cuts'], [null, null]);
      });

      test('under since, has only summary and since', () {
        final short = shortReport({
          'schemaVersion': 1,
          'package': 'app',
          'featureDepth': 1,
          'summary': {'cycles': 50},
          'files': paths(3),
          'cycles': [paths(2)],
          'metrics': {'features': <Object>[]},
          'dependencies': {'unused': <Object>[]},
          'since': {
            'new': {'unreachable': paths(21)},
          },
        });

        expect(short, {
          'schemaVersion': 1,
          'package': 'app',
          'featureDepth': 1,
          'summary': {'cycles': 50},
          'since': {
            'new': {
              'unreachable': paths(20),
              'unreachableLeftOut': {'shown': 20, 'total': 21, 'rest': rest},
            },
          },
        });
      });
    });

    test('JSON lists only the files in scope', () {
      final report = reportJson(
        graph,
        packageName: 'app',
        files: ['lib/b/z.dart'],
        cycles: const [],
        unreachable: ['lib/dead.dart'],
        untested: ['lib/b/z.dart', 'lib/b/y.dart'],
      );

      expect(report['summary'],
          {'files': 1, 'cycles': 0, 'unreachable': 0, 'forbidden': 0});

      expect(report['files'] as List, hasLength(1));
      expect(report['unreachable'], isEmpty);
      expect(report['untested'], ['lib/b/z.dart']);
      // A feature's count is of the whole feature, as its other numbers are.
      final features = (report['metrics'] as Map)['features'] as List;
      expect({for (final f in features) f['name']: f['untested']},
          {'lib': 0, 'lib/a': 0, 'lib/b': 2});
    });

    test('SARIF carries a result per finding, each on a rule (#78)', () {
      final log = jsonDecode(
        jsonEncode(
          reportSarif(
            graph,
            root: '/repo/app',
            cycles: graph.cycles(),
            unreachable: ['lib/dead.dart'],
            forbidden: [('lib/b/y.dart', 'lib/b/z.dart')],
            devOnly: {
              'mocktail': ['lib/a/x.dart', 'lib/b/z.dart'],
            },
          ),
        ),
      ) as Map<String, Object?>;

      expect(log['version'], '2.1.0');
      expect(log[r'$schema'], contains('sarif-2.1.0'));
      final run = (log['runs'] as List).single as Map<String, Object?>;
      final driver = (run['tool'] as Map)['driver'] as Map<String, Object?>;
      expect(driver['name'], 'tidy_imports');
      final rules = (driver['rules'] as List).cast<Map<String, Object?>>();
      for (final rule in rules) {
        // What code scanning refuses a rule without.
        expect(rule.keys,
            containsAll(['id', 'shortDescription', 'fullDescription', 'help']));
      }

      final results = (run['results'] as List).cast<Map<String, Object?>>();
      String uri(Map<String, Object?> result) =>
          ((((result['locations'] as List).single as Map)['physicalLocation']
              as Map)['artifactLocation'] as Map)['uri'] as String;
      // Absolute, so upload-sarif places a package in a subfolder right.
      String at(String file) => '${Uri.file('/repo/app/$file')}';
      expect(
        [for (final r in results) '${r['ruleId']} ${uri(r)}'],
        [
          'import-cycle ${at('lib/a/x.dart')}',
          'unreachable-file ${at('lib/dead.dart')}',
          'forbidden-import ${at('lib/b/y.dart')}',
          'dev-only-import ${at('lib/a/x.dart')}',
          'dev-only-import ${at('lib/b/z.dart')}',
        ],
      );
      expect(
        (results.first['message'] as Map)['text'],
        'These files import each other: '
        'lib/a/x.dart → lib/b/y.dart → lib/a/x.dart.',
      );
      expect((results.last['message'] as Map)['text'], startsWith('mocktail '));
      final ids = {for (final rule in rules) rule['id']};
      expect(results.map((r) => r['ruleId']), everyElement(isIn(ids)));
    });

    test('SARIF writes a path as a file URI, escaped', () {
      const odd = ImportGraph({'lib/my file#1.dart': {}});

      final log = reportSarif(
        odd,
        root: '/repo',
        cycles: const [],
        unreachable: ['lib/my file#1.dart'],
      );

      expect(
        jsonEncode(log),
        contains(
            '"artifactLocation":{"uri":"${Uri.file('/repo/lib/my file#1.dart')}"}'),
      );
    });

    test('a GitHub annotation escapes what would end its fields (#78)', () {
      expect(
        githubError('lib/a.dart', 'Imports are not sorted.'),
        '::error file=lib/a.dart,line=1::Imports are not sorted.',
      );
      expect(
        githubError('C:\\p,q\\100%.dart', 'two\r\nlines: 5%, done'),
        '::error file=C%3A\\p%2Cq\\100%25.dart,line=1::'
        'two%0D%0Alines: 5%25, done',
      );
    });

    test('JSON lists forbidden imports, and an empty list without any', () {
      Object? forbiddenOf(Map<String, Object?> report) =>
          (jsonDecode(jsonEncode(report)) as Map)['forbidden'];

      expect(
        forbiddenOf(reportJson(
          graph,
          packageName: 'app',
          files: nodes,
          cycles: const [],
          unreachable: const [],
          forbidden: [('lib/b/y.dart', 'lib/b/z.dart')],
        )),
        [
          {'from': 'lib/b/y.dart', 'to': 'lib/b/z.dart'},
        ],
      );
      expect(
        forbiddenOf(reportJson(
          graph,
          packageName: 'app',
          files: nodes,
          cycles: const [],
          unreachable: const [],
        )),
        isEmpty,
        reason: 'the key is always there, so a consumer need not test for it',
      );
    });
  });
}
