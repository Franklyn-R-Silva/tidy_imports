// Dart imports:
import 'dart:convert';

// Package imports:
import 'package:test/test.dart';

// Project imports:
import 'package:tidy_imports/src/libraries.dart';

void main() {
  group('packageRoots (#313)', () {
    test('reads a relative and an absolute rootUri, and the packageUri', () {
      final roots = packageRoots(
        jsonEncode({
          'configVersion': 2,
          'packages': [
            {'name': 'app', 'rootUri': '../', 'packageUri': 'lib/'},
            {'name': 'local', 'rootUri': '../../local', 'packageUri': 'src/'},
            {
              'name': 'http',
              'rootUri': 'file:///cache/hosted/http-1.2.0',
              'packageUri': 'lib/',
            },
            {'name': 'bare', 'rootUri': 'file:///cache/bare/'},
            {'rootUri': 'file:///nameless/'},
            'not a package',
          ],
        }),
        Uri.directory('/work/app/.dart_tool'),
      );

      expect(roots, {
        'app': (root: '/work/app', lib: '/work/app/lib'),
        'local': (root: '/work/local', lib: '/work/local/src'),
        'http': (
          root: '/cache/hosted/http-1.2.0',
          lib: '/cache/hosted/http-1.2.0/lib',
        ),
        'bare': (root: '/cache/bare', lib: '/cache/bare'),
      });
    });

    test('keeps a Windows drive letter, and says a bad file is none', () {
      final roots = packageRoots(
        '{"packages": [{"name": "http", "rootUri": "file:///C:/cache/http", '
        '"packageUri": "lib/"}]}',
        Uri.directory(r'C:\work\app\.dart_tool', windows: true),
        windows: true,
      );

      expect(roots?['http'], (root: 'C:/cache/http', lib: 'C:/cache/http/lib'));
      expect(packageRoots('{', Uri.directory('/a')), isNull);
      expect(packageRoots('{"packages": 1}', Uri.directory('/a')), isNull);
    });
  });

  group('sdkLibraries (#313)', () {
    test('follows an include, as SDK 3.13 writes it', () {
      final libraries = sdkLibraries(jsonEncode({
        'vm_common': {
          'libraries': {
            'async': {'uri': 'async/async.dart'},
            'core': {'uri': 'core/core.dart'},
            'io': {'uri': 'io/io.dart'},
            '_http': {'uri': '_http/http.dart'},
            'vmservice_io': {'uri': '_internal/vm/bin/vmservice_io.dart'},
          },
        },
        'vm': {
          'include': [
            {'target': 'vm_common'},
          ],
          'libraries': {
            'cli': {'uri': 'cli/cli.dart'},
          },
        },
        'dart2js': {
          'libraries': {
            'html': {'uri': 'html/dart2js/html_dart2js.dart'},
          },
        },
      }));

      expect(libraries?.paths, {
        'dart:async': 'async/async.dart',
        'dart:core': 'core/core.dart',
        'dart:io': 'io/io.dart',
        'dart:_http': '_http/http.dart',
        'dart:vmservice_io': '_internal/vm/bin/vmservice_io.dart',
        'dart:cli': 'cli/cli.dart',
      });
      // No private library, none of the VM's own, no dart:core, and no one
      // only the web has.
      expect(libraries?.answers, ['dart:async', 'dart:cli', 'dart:io']);
    });

    test('reads the libraries listed in vm itself, as SDK 3.0 writes it', () {
      final libraries = sdkLibraries(jsonEncode({
        'vm': {
          'libraries': {
            'async': {'uri': 'async/async.dart', 'patches': <String>[]},
            '_internal': {'uri': 'internal/internal.dart'},
          },
        },
      }));

      expect(libraries?.paths.keys, ['dart:async', 'dart:_internal']);
      expect(libraries?.answers, ['dart:async']);
      expect(sdkLibraries('{}'), isNull);
      expect(sdkLibraries('not json'), isNull);
    });
  });

  group('pickLibrary (#313)', () {
    test('the package\'s own library, then the shortest, then the first', () {
      expect(
          pickLibrary('http', [
            'package:http/browser_client.dart',
            'package:http/http.dart',
          ]),
          'package:http/http.dart');
      expect(
          pickLibrary('flutter', [
            'package:flutter/material.dart',
            'package:flutter/widgets.dart',
            'package:flutter/cupertino.dart',
          ]),
          'package:flutter/widgets.dart');
      expect(pickLibrary('x', ['package:x/b.dart', 'package:x/a.dart']),
          'package:x/a.dart');
    });
  });

  group('LibraryReader (#313)', () {
    // A tiny disk: path -> source.
    late Map<String, String> disk;
    late List<String> reads;
    late LibraryReader reader;
    final packages = {'other': '/pkgs/other/lib', 'pkg': '/pkgs/pkg/lib'};

    String? resolve(String from, String uri) => resolveLibrary(uri,
        from: from, packages: packages, sdk: {'dart:async': '/sdk/async.dart'});

    ({String file, int line})? reach(String library, String name) {
      final hit = reader.reach(library, name, resolve);
      return hit == null ? null : (file: hit.file, line: hit.declaration.line);
    }

    setUp(() {
      reads = [];
      disk = {
        '/pkgs/pkg/lib/pkg.dart': "export 'src/a.dart';\n"
            "export 'src/b.dart' show Shown;\n"
            "export 'src/c.dart' hide Hidden;\n"
            "export 'package:other/other.dart';\n"
            "export 'dart:async' show Future;\n"
            'class Own {}\n',
        '/pkgs/pkg/lib/src/a.dart': 'class InA {}\n',
        '/pkgs/pkg/lib/src/b.dart': 'class Shown {}\nclass NotShown {}\n',
        '/pkgs/pkg/lib/src/c.dart': 'class Hidden {}\nclass Free {}\n',
        '/pkgs/other/lib/other.dart': "export 'package:pkg/pkg.dart';\n"
            "part 'src/part.dart';\n",
        '/pkgs/other/lib/src/part.dart': "part of '../other.dart';\n"
            '\n'
            'class InPart {}\n',
        '/sdk/async.dart': 'class Future {}\n',
      };
      reader = LibraryReader(
        read: (path) {
          reads.add(path);
          final source = disk[path];
          return source == null ? null : const LineSplitter().convert(source);
        },
        stamp: (path) => disk[path]?.length,
      );
    });

    test('a name a library exports from src/ is the library\'s', () {
      expect(reach('/pkgs/pkg/lib/pkg.dart', 'InA'),
          (file: '/pkgs/pkg/lib/src/a.dart', line: 1));
      expect(reach('/pkgs/pkg/lib/pkg.dart', 'Own'),
          (file: '/pkgs/pkg/lib/pkg.dart', line: 6));
      expect(reach('/pkgs/pkg/lib/pkg.dart', 'Nowhere'), isNull);
    });

    test('a show and a hide are respected, and a loop of exports is cut', () {
      expect(reach('/pkgs/pkg/lib/pkg.dart', 'Shown'), isNotNull);
      expect(reach('/pkgs/pkg/lib/pkg.dart', 'NotShown'), isNull);
      expect(reach('/pkgs/pkg/lib/pkg.dart', 'Hidden'), isNull);
      expect(reach('/pkgs/pkg/lib/pkg.dart', 'Free'), isNotNull);
      // other.dart exports pkg.dart, which exports other.dart.
      expect(reach('/pkgs/other/lib/other.dart', 'InA'),
          (file: '/pkgs/pkg/lib/src/a.dart', line: 1));
      expect(reach('/pkgs/other/lib/other.dart', 'Nowhere'), isNull);
      // Through an export of the SDK, which shows one name.
      expect(reach('/pkgs/pkg/lib/pkg.dart', 'Future'),
          (file: '/sdk/async.dart', line: 1));
    });

    test('a name declared in a part is its library\'s', () {
      expect(reach('/pkgs/other/lib/other.dart', 'InPart'),
          (file: '/pkgs/other/lib/src/part.dart', line: 3));
      // A part is no library to ask.
      expect(reach('/pkgs/other/lib/src/part.dart', 'InPart'), isNull);
    });

    test('a file is read again only when its stamp changes', () {
      // A name nobody declares walks every file the library reaches.
      reach('/pkgs/pkg/lib/pkg.dart', 'Nowhere');
      final first = reads.length;
      reach('/pkgs/pkg/lib/pkg.dart', 'Nowhere');
      expect(reads.length, first, reason: 'the second look reads nothing new');

      disk['/pkgs/pkg/lib/src/a.dart'] = 'class Renamed {}\n';
      expect(reach('/pkgs/pkg/lib/pkg.dart', 'Renamed'), isNotNull);
      expect(reach('/pkgs/pkg/lib/pkg.dart', 'InA'), isNull);
      expect(reads.where((p) => p == '/pkgs/pkg/lib/src/a.dart'), hasLength(2));
    });

    test('a file whose text lacks the name is read again for another name', () {
      expect(reach('/pkgs/pkg/lib/pkg.dart', 'InA'), isNotNull);
      expect(reads, ['/pkgs/pkg/lib/pkg.dart', '/pkgs/pkg/lib/src/a.dart']);

      expect(reach('/pkgs/pkg/lib/pkg.dart', 'InA'), isNotNull);
      expect(reads, hasLength(2), reason: 'the same name reads nothing');

      // pkg.dart held no `Own` to scan the first time.
      expect(reach('/pkgs/pkg/lib/pkg.dart', 'Own'), isNotNull);
      expect(reads, hasLength(3));
      expect(reads.last, '/pkgs/pkg/lib/pkg.dart');
    });

    test('a name in a comment, not declared, is not found', () {
      disk['/pkgs/pkg/lib/src/a.dart'] = '// Todo: a class Wanted {}\n'
          "const s = 'Wanted';\n"
          'class InA { Wanted w; }\n';
      expect(reach('/pkgs/pkg/lib/pkg.dart', 'Wanted'), isNull);
    });

    test('a file that cannot be read is said, and a missing one is not', () {
      final locked = LibraryReader(read: (_) => null, stamp: (path) => 1);
      expect(locked.reach('/a.dart', 'A', resolve), isNull);
      expect(locked.unreadable, {'/a.dart'});

      final missing = LibraryReader(read: (_) => null, stamp: (path) => null);
      expect(missing.reach('/a.dart', 'A', resolve), isNull);
      expect(missing.unreadable, isEmpty);
    });
  });

  group('resolveLibrary (#313)', () {
    String? resolve(String uri, [String from = '/pkgs/pkg/lib/src/a.dart']) =>
        resolveLibrary(uri,
            from: from,
            packages: {'pkg': '/pkgs/pkg/lib'},
            sdk: {'dart:io': '/sdk/io/io.dart'});

    test('a relative, a package: and a dart: URI', () {
      expect(resolve('b.dart'), '/pkgs/pkg/lib/src/b.dart');
      expect(resolve('../c.dart'), '/pkgs/pkg/lib/c.dart');
      expect(resolve('./x/../d.dart'), '/pkgs/pkg/lib/src/d.dart');
      expect(resolve('package:pkg/e.dart'), '/pkgs/pkg/lib/e.dart');
      expect(resolve('dart:io'), '/sdk/io/io.dart');
    });

    test('what is nowhere is null', () {
      expect(resolve('package:nope/a.dart'), isNull);
      expect(resolve('dart:html'), isNull);
      expect(resolve('https://a.com/a.dart'), isNull);
      expect(resolve('/abs.dart'), isNull);
      expect(resolve('../../../../../../x.dart', '/a.dart'), isNull);
    });
  });
}
